# 公开部署与安全升级

[English](#public-deployment-and-security-upgrade) · [中文 README](../README.md)

## 公网入口

- 使用带有效证书的 HTTPS 入口，Web 和 Mac 远程模式均使用同一公开 URL。首次对外开放前，通过回环入口初始化管理员并验证登录。手动 Compose 或直接运行 JAR 时，可设置随机 `ADMIN_PASSWORD` 或在本机注册首个管理员。
- Compose 默认将后端和 Web 入口绑定到回环地址。建议将 TLS 代理与 Compose 部署在同一主机，代理连接 `127.0.0.1:9857`。若现有部署由另一台主机代理，初始化管理员后将 `OCI_WEB_PORT_BIND` 设为代理可达的指定接口 IP，并用防火墙将该端口的来源限制为代理。保持后端 `OCI_PORT_BIND=127.0.0.1`。
- 单机脚本默认绑定 `OCI_PORT_BIND=127.0.0.1`。手动启动 JAR 时使用 `--server.address=127.0.0.1`。同机 TLS 代理连接 `127.0.0.1:9856`。
- HTTPS 设置 `PANEL_COOKIE_SECURE=true`。Cookie 使用 `HttpOnly` 和 `SameSite=Lax`。本地 HTTP 预览使用 `false`。Docker 在部署目录的 `.env` 设置这些变量，单机脚本也可从部署目录的 `.env` 读取，直接启动 JAR 时通过环境注入。部署目录的 `.env` 权限应为 `0600`。
- 保留外部 `Host`（含非默认端口），在可信代理上覆盖来自客户端的转发头。`CLIENT_IP_TRUSTED_PROXIES` 填写可信代理实际连接后端的 IP 或所用专用网络 CIDR，逗号分隔。Docker 中后端通常直接看到的是内部 Web 容器。若代理链传递客户端 IP，信任范围应覆盖链路中的受控代理，公网入口重置客户端提供的 `X-Forwarded-For`，内层代理再追加各跳。
- 浏览器默认同源访问。TLS 在外层结束、内层仍以 HTTP 转发时，请显式设置 `PANEL_ALLOWED_ORIGINS=https://panel.example.com`。确有额外 Web 来源时以逗号追加，每项是精确的 `http(s)://主机[:端口]`，不含路径、尾斜杠、通配符或查询串。
- 普通请求、`/ws/` 和精确路径 `/log/ws` 走同一固定端口。删除旧的 `/websockify/{port}` 动态端口规则和对应放行规则。Websockify 现在在后端所在环境的回环地址监听。各级代理对精确路径 `/ws/vnc` 的访问日志仅记录路径和必要状态字段，以免记录查询串中的票据。示例对这个精确路径禁用错误日志，避免上游出错时记录含票据的请求 URI。VPN 或防火墙可限制管理入口。使用远程探针时，请确保实例仍能通过 HTTPS 到达上报接口。

下面的 Nginx 示例放在 `http` 配置块内。替换域名和证书路径。单机部署将上游端口改为后端监听端口。改完先执行 `nginx -t` 再重载。

[跳到 Nginx 示例](#nginx-example)

## 备份与升级

1. 安排维护窗口，记录当前镜像版本或 JAR、Mac 版本、代理配置及现有探针列表。备份升级前的探针脚本和配置，手动探针也保留其工作目录中的流量统计。应先准备与新后端匹配的 Mac 安装包。远程后端切换后，升级 Mac 再使用 VNC。内置后端模式升级完整 Mac 安装包，确认实际启动的 JAR，留意 `~/.ocipool/server.jar` 覆盖文件。
2. 停止会写入数据库的服务再备份。Docker 使用 `docker compose stop`，备份部署目录的完整 `data/`、`redis-data/`、`.env`、Compose 配置和实际使用的代理配置。单机运行 `./oci-pool.sh stop`，备份 `data/`、`.env`、当前 JAR 和自定义配置。Mac 本机模式退出客户端并确认本地后端已退出，备份整个 `~/.ocipool/`。Mac 远程模式的数据以所连接的后端为准。
3. H2 本身只覆盖一部分备份。Docker 和单机默认数据库为 `data/vps_db.mv.db`，普通或备份导入的 PEM 在 `data/upload/`，受限 API 管理的 PEM 在 `data/upload/managed-oci/`，控制台密钥在 `data/upload/console-keys/`。Docker 将宿主 `data/` 挂载到 `/oci-pool/data`。Mac 内置后端使用 `~/.ocipool/vps_db.mv.db` 和 `~/.ocipool/upload/`。若自定义了 `baseFile.filePath` 或数据库引用了其他密钥路径，备份相关目录并保留恢复后的可访问路径。默认 H2 文件与 PEM 均无应用层静态加密，`DB_PASSWORD` 用于数据库登录。备份应加密保管，限制数据目录、密钥和 `.env` 的访问权限。租户导出的文件也可能包含私钥。
4. 更新后端和代理。Docker 同时更新应用和 Web 镜像及 Compose 配置，沿用原有数据和 `DB_PASSWORD`。`update.sh` 保留已有的 `docker-compose.pull.yml`，请先将新版模板中的环境变量和端口映射合并到现用文件，再运行 `./update.sh`。单机运行 `./oci-pool.sh update` 更新 JAR。探针安装前将 `OCI_MONITOR_PUBLIC_URL` 设为从被监控实例可达的 HTTPS 地址，例如 `https://panel.example.com`。
5. 在 Web「探针网络质量」的「VPS 探针节点」或 Mac 的 VPS 列表，逐台使用现有的探针安装或升级操作。它通过 SSH 重新部署探针。旧的匿名资源上报自后端更新起会被拒绝，资源数据和依赖它的告警可能暂停，直到每台实例完成首次认证上报。以界面上的「已验证」及最后一次认证上报时间为准。仍在「等待首次上报」时先确认 VPS 的服务状态与 HTTPS 连通性，再重试安装。对已认证探针重装时，服务器在新凭据首次成功上报后切换。网络质量凭据有独立授权范围。

## 手动安装

使用已登录的面板管理会话发送 `POST /api/monitor/install-token?vpsId=<实例数据库ID>&format=agent`，从响应 `data.token` 取得十分钟内可用一次的安装凭据。随后向 `POST /api/monitor/download` 发送 `Authorization: Bearer <安装凭据>`。安装凭据和上报凭据都应通过 HTTPS 传输。

- `format=agent` 返回安装脚本。在目标 systemd Linux VPS 上以 root 执行下载的脚本，随后删除含凭据的下载文件。上报配置保存在 `/etc/vps-agent/monitor.conf`，权限为 root 专用的 `0600`。用 `systemctl is-active vps-agent.service` 检查服务，然后在面板检查首次认证上报。
- `format=legacy` 返回 `serverId`、`reportUrl` 和 `credential`。把对应版本的 `monitor.sh` 或 `monitor2.sh` 放到原工作目录，用同一脚本执行 `restart` 并按提示输入三个字段。保留原目录以沿用流量统计。资源探针均使用实例专属 Bearer 凭据。重新申请安装凭据可重试已过期或已兑换的下载。

手动停止或移除探针后，用已登录的面板管理会话发送 `POST /api/monitor/revoke?vpsId=<实例数据库ID>` 撤销资源上报凭据及安装凭据。

## 部署验收与恢复

- 用全新目录部署一次，再用旧版的备份在隔离环境恢复并升级一次。使用独立端口和测试实例，避免测试环境同时执行生产 OCI 作业或通知。在 Web 和 Mac 验证登录与退出、SSH、VNC 画面及键鼠、控制台重连、资源探针首次认证上报及测试告警；升级环境还要核对原有租户、私钥可用性和配置。探针重启后仍应继续上报。
- 验证匿名管理 WebSocket、未获允许的浏览器来源、无效或已用的 VNC 票据和未经认证的资源上报均被拒绝。资源上报入口包括 `POST /api/monitor/report` 和 `POST /api/metrics/reportMetrics`。确认代理访问日志没有票据，旧动态端口路径已失效。
- 回滚时暂停访问，停止新后端，先把升级后的数据和配置另存一份。在隔离环境以原版本后端、代理和匹配的 Mac 客户端恢复升级前备份，保持原数据库密码、文件权限和密钥路径，验证成功后再切换入口。需要一起回滚探针时，恢复与旧后端匹配的脚本、配置和服务，重新确认指标。若旧版接受匿名指标，将回滚部署限制在私网、VPN 或防火墙允许的来源内。保留两份数据，以便核对维护窗口内的新增记录。

---

# Public Deployment and Security Upgrade

[中文](#公开部署与安全升级) · [English README](../README.en.md)

## Public Entry Point

- Use an HTTPS entry point with a valid certificate and use that URL for Web and Mac Remote. Initialize the administrator through the loopback entry point and verify sign-in before opening public access. For manual Compose or JAR deployments, set a random `ADMIN_PASSWORD` or register the first administrator locally.
- Compose binds the backend and Web entry points to loopback by default. Prefer a TLS proxy on the same host, pointing at `127.0.0.1:9857`. If an existing deployment uses a proxy on another host, set `OCI_WEB_PORT_BIND` to the intended interface IP reachable by that proxy after initializing the administrator. Restrict the upstream port to the proxy at the firewall. Keep `OCI_PORT_BIND=127.0.0.1` for the backend.
- The single-host installer defaults to `OCI_PORT_BIND=127.0.0.1`. For a manual JAR launch, pass `--server.address=127.0.0.1`. A local TLS proxy can connect to `127.0.0.1:9856`.
- Set `PANEL_COOKIE_SECURE=true` for HTTPS. The session cookie uses `HttpOnly` and `SameSite=Lax`. Use `false` for a local HTTP preview. Set these variables in the deployment directory’s `.env` for Docker or the standalone installer, or export them when launching the JAR directly. Keep the deployment `.env` at mode `0600`.
- Preserve the external `Host` header, including its nondefault port, and overwrite client-supplied forwarding headers at the trusted proxy. Set `CLIENT_IP_TRUSTED_PROXIES` to the actual proxy IPs or dedicated proxy network CIDRs, comma-separated. The app usually sees the internal Web container as its immediate peer in Docker. When forwarding client IPs through a chain, the public edge should replace client-supplied `X-Forwarded-For`. Internal proxies can then append their hops. Include only controlled proxies in the trusted chain.
- Browsers use the same origin by default. If TLS terminates at an outer proxy and the inner proxy uses HTTP, set `PANEL_ALLOWED_ORIGINS=https://panel.example.com` explicitly. Add any other required browser origins as comma-separated entries in the form `http(s)://host[:port]`. Omit paths, trailing slashes, wildcards, and queries.
- Forward normal requests, `/ws/`, and the exact `/log/ws` path to the same fixed port. Remove the old `/websockify/{port}` proxy and any corresponding firewall exceptions. Websockify listens on loopback in the backend environment. On every proxy, record only the path and necessary metadata for the exact `/ws/vnc` route so its ticket stays out of access logs. The example disables error logging for that exact path to keep upstream failures from logging the request URI and ticket. Restrict management access with a VPN or firewall where practical. Ensure monitored hosts can reach the report endpoints over HTTPS.

### Nginx Example

Place this example in the `http` block. Replace the domain and certificate paths. For a standalone deployment, change the upstream port to the JAR’s listening port. Run `nginx -t` before reloading.

```nginx
map $http_upgrade $panel_connection_upgrade {
    default upgrade;
    ''      close;
}

log_format panel_vnc '$remote_addr $request_method $uri $status '
                     '$body_bytes_sent $request_time';

server {
    listen 443 ssl;
    server_name panel.example.com;
    ssl_certificate /etc/nginx/tls/panel.fullchain.pem;
    ssl_certificate_key /etc/nginx/tls/panel.key;

    proxy_http_version 1.1;
    proxy_set_header Host $http_host;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection $panel_connection_upgrade;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $remote_addr;
    proxy_set_header X-Forwarded-Proto $scheme;

    location = /ws/vnc {
        access_log /var/log/nginx/panel-vnc.access.log panel_vnc;
        error_log /dev/null;
        proxy_pass http://127.0.0.1:9857;
        proxy_read_timeout 1h;
    }

    location /ws/ {
        proxy_pass http://127.0.0.1:9857;
        proxy_read_timeout 1h;
    }

    location = /log/ws {
        proxy_pass http://127.0.0.1:9857;
        proxy_read_timeout 1h;
    }

    location / {
        proxy_pass http://127.0.0.1:9857;
        proxy_buffering off;
    }
}
```

## Backup and Upgrade

1. Schedule a maintenance window. Record the current image versions or JAR, Mac version, proxy configuration, and probe inventory. Back up the old probe scripts and configurations. For manually installed probes, retain the traffic statistics in their working directory. Have the matching Mac installer ready. After upgrading a remote server, update the Mac app before using VNC. For the embedded backend, update the full Mac app and confirm which JAR it starts, including any `~/.ocipool/server.jar` override.
2. Stop database writers before copying data. For Docker, run `docker compose stop` and back up the entire `data/`, `redis-data/`, `.env`, Compose files and proxy configuration from the deployment. For the standalone installer, run `./oci-pool.sh stop` and back up `data/`, `.env`, the current JAR, and custom configuration. For Mac local mode, quit the app, verify its backend has exited, and back up all of `~/.ocipool/`. Mac Remote uses the connected backend’s data.
3. Back up the database and keys together. Docker and standalone deployments default to `data/vps_db.mv.db`. Imported PEM files are under `data/upload/`, managed restricted API keys under `data/upload/managed-oci/`, and console keys under `data/upload/console-keys/`. Docker mounts the host’s `data/` at `/oci-pool/data`. The Mac embedded backend uses `~/.ocipool/vps_db.mv.db` and `~/.ocipool/upload/`. Include any custom `baseFile.filePath` or other referenced key location and preserve the paths the restored service needs. The default H2 file and PEM files have no application-level encryption at rest. `DB_PASSWORD` is for database login. Encrypt backups and restrict access to the data, keys, and `.env`. Tenant exports can also contain private keys.
4. Update the backend and proxy together. For Docker, update both the app and Web images and the Compose configuration. `update.sh` keeps any existing `docker-compose.pull.yml`. Merge the new environment variables and port mappings into your existing file before running `./update.sh`. For standalone deployments, update the JAR with `./oci-pool.sh update`. Retain the existing data and `DB_PASSWORD`. Before reinstalling probes, set `OCI_MONITOR_PUBLIC_URL` to an HTTPS URL reachable from the monitored instances, such as `https://panel.example.com`.
5. From VPS Probe Agents in the Web Probe Network Quality view or from the Mac VPS list, use the existing probe install or upgrade action for each instance. This redeploys the probes over SSH. The upgraded backend rejects old anonymous resource reports, so resource data and its alerts may pause until each instance sends its first authenticated report. Confirm the verified status and look for a recent authenticated report. If it is still awaiting the first report, check service health and HTTPS reachability from the instance before retrying. When reinstalling an already authenticated probe, the server switches credentials after the first accepted report with the replacement credential. Network quality has its own credential scope.

## Manual Installation

With an authenticated panel management session, send `POST /api/monitor/install-token?vpsId=<instance database ID>&format=agent`. Read `data.token` from the response. The installation token is single-use and expires after ten minutes. Redeem it with `POST /api/monitor/download` and `Authorization: Bearer <installation token>`. Use HTTPS for installation and reporting credentials.

- `format=agent` returns a shell script. Run it as root on the target Linux VPS with systemd, then remove the downloaded file containing the credential. The report configuration lives in `/etc/vps-agent/monitor.conf`, with mode `0600` and root ownership. Check `systemctl is-active vps-agent.service` and then verify the first authenticated report in the panel.
- `format=legacy` returns `serverId`, `reportUrl`, and `credential`. Put the matching release’s `monitor.sh` or `monitor2.sh` in its original working directory, run the same script with `restart`, and enter those values when prompted. Retain the working directory to keep traffic statistics. Both formats report with an instance-scoped Bearer credential. Request a new installation token if the previous one expired or was redeemed.

After manually stopping or removing a probe, use an authenticated panel management session to send `POST /api/monitor/revoke?vpsId=<instance database ID>`. This revokes resource-reporting and installation credentials for that instance.

## Deployment Checks and Recovery

- Deploy once from an empty data directory and upgrade a restored copy of the old deployment in an isolated environment. Use separate ports and test instances so production OCI jobs and notifications run only in production. On Web and Mac, check sign-in and sign-out, SSH, VNC display and input, console reconnection, the first authenticated probe report, and a test alert. After the upgrade, also verify the original tenants, keys, and settings. Check that reports resume after restarting a probe.
- Verify that anonymous management WebSockets, unapproved browser origins, invalid or previously used VNC tickets, and unauthenticated resource reports are rejected. Resource-report endpoints include `POST /api/monitor/report` and `POST /api/metrics/reportMetrics`. Check that proxy access logs omit tickets and the old dynamic route is unavailable.
- To roll back, pause public access, stop the upgraded backend, and save a separate copy of the upgraded data and configuration. Restore the pre-upgrade backup with the original backend, proxy, and matching Mac client in isolation. Keep the database password, file permissions, and key paths. Verify the restore before switching traffic. For a probe rollback, restore the matching old scripts, configurations, and services, then verify metrics. If the old backend accepts anonymous metrics, confine the rollback deployment to a private network, VPN, or firewall-restricted sources. Keep both snapshots so you can account for records created during the maintenance window.
