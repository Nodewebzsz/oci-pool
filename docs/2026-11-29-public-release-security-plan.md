# OCI Pool 开源发布安全加固实施计划

**目标**　用户按 README 部署并公开 Web 入口后，管理连接、VNC 和监控写入具备明确的访问控制。现有用户能升级面板和探针，Web 与 Mac 的相关界面兼容现有设计系统。

**实现顺序**　WebSocket 与 CORS → VNC → 探针鉴权和升级 → 部署文档及发布验收。前三项分别具备合并和验证边界，公开发布需通过全套验收。

**范围**　Java 后端、React Modern UI、SwiftUI Mac 客户端、探针脚本、Docker 和单机部署。用户界面范围为 Web 与 Mac。可选 IP 白名单、IAM 密钥列表和吊销、Vault 数据迁移列入后续阶段。

## 1. WebSocket 与 HTTP 跨域

涉及 `oci-server/src/main/java/com/nodewebzsz/ociserver/config/SaTokenConfig.java`、同目录下的 `MetricsConfig.java`、`config/socket/*WebSocketConfig.java`、`oci-server/src/main/resources/application.yml` 和两个环境的 Nginx 配置。

- [ ] 记录 6 个管理 WebSocket 的现有客户端、会话传递方式和代理入口。覆盖 SSH、控制台、救援、实时监控、日志和 AI 对话。
- [ ] 增加统一的握手校验，要求有效的 Sa-Token 会话。浏览器请求按协议、主机和端口比对面板来源，确需跨域的部署通过精确来源名单配置。Mac 原生连接可以省略 `Origin`，仍必须通过会话校验。反代场景使用显式配置的面板来源或经过现有可信代理边界验证的外部地址。
- [ ] 删除全局任意来源的带凭据 CORS 配置。默认使用同源请求，显式配置的跨域来源仅开放需要的 API、方法和请求头。复核会话 Cookie 的 `HttpOnly`、HTTPS 下的 `Secure` 及 `SameSite` 行为，保留 OAuth 回调和 Mac 远程登录的正常路径。
- [ ] 在 `oci-server/src/test/java/com/nodewebzsz/ociserver/config/socket/` 添加握手集成回归，覆盖 6 个端点。有效会话的同源请求和 Mac 原生请求可以升级，缺失或过期会话返回 401，来源未获允许时返回 403。验证经生产反代的 HTTPS 请求、开发环境代理、OAuth 回调和登录退出。

## 2. VNC 会话与代理

涉及 `oci-server/src/main/java/com/nodewebzsz/ociserver/config/socket/WebsockifyConfig.java`、`oci-server/src/main/java/com/nodewebzsz/ociserver/config/socker/ConsoleWebSocketHandler.java`、`deploy/nginx.conf`、`deploy/nginx.dev.conf`、Modern UI 的 `src/instance-actions.jsx` 和 `oci-pool-mac/OciPool/Features/Instances/InstanceConsoleView.swift`。

- [ ] 保留现有 OCI 控制台与 SSH 隧道建立流程。Websockify 移除静态文件参数，仅监听后端所在环境的回环地址。通过 Spring Boot 上的固定 VNC WebSocket 入口转发二进制帧，Nginx 与单机入口统一访问后端固定端口。
- [ ] 在已鉴权的控制通道签发短时、一次性票据。票据绑定对应的控制会话和服务器内部的 VNC 目标，在升级前作原子校验及兑换。浏览器来源沿用阶段 1 策略。刷新或断线后通过有效的控制会话重新获取票据。控制会话关闭或退出时撤销未使用票据并清理关联连接和进程。转发限制帧大小和待发送队列，并在任一侧断开后回收两侧连接。
- [ ] 服务端返回统一的 `vncUrl`，Web 和 Mac 从该字段接入，统一处理会话过期与重连。移除由客户端拼接动态端口的分支，以及日志、界面诊断信息中的完整票据 URL。若 noVNC 通过查询参数传票据，该入口的访问日志仅记录路径及必要的状态字段。
- [ ] 验收有效会话可显示画面且支持键鼠和重连。错误、过期、已使用或已撤销的票据无法建立连接。验证两个并发控制台的会话隔离、退出后的资源清理，以及 Docker、单机反代和 Mac 本地后端的正常连接。旧版本 Mac 客户端的升级顺序列入发布说明。

## 3. 监控探针鉴权与迁移

涉及 `oci-server/src/main/java/com/nodewebzsz/ociserver/controller/MonitorApiController.java`、同目录下的 `ApiController.java`、`oci-monitor/src/main/java/com/nodewebzsz/ocimonitor/service/MonitorCoreService.java` 和 `MonitorDeployService.java`、`oci-monitor/src/main/resources/scripts/monitor_agent.sh`、`oci-server/src/main/resources/monitor.sh` 和 `monitor2.sh`。沿用 `NetworkQualityCredential` 及其校验流程的存储和轮换方式，资源监控与网络质量使用各自的授权范围。

- [ ] 盘点一键安装、脚本下载及手动安装对应的上报入口，核对 `/api/monitor/report` 和 `/api/metrics/reportMetrics` 的真实调用者。核实仍受支持的脚本后，为两条仍启用的写入路径实现相应的探针鉴权。下载脚本经面板授权签发限时安装凭据，安装凭据和长期上报凭据分别验证。
- [ ] 在安装或重装时签发绑定实例的随机上报凭据，服务端仅保存摘要和生命周期状态。脚本将凭据写入仅服务账户可读的配置，通过 `Authorization: Bearer` 上报。服务端在指标入库、WebSocket 广播和发送告警之前校验凭据及实例归属。卸载后撤销凭据。重装时先确认新探针有效上报，再撤销旧凭据。
- [ ] 新装和升级后的后端默认拒绝匿名写入。已有部署在维护窗口升级后端并通过面板重新下发已认证探针，以每台探针的首次认证上报作为迁移完成凭据。升级说明明确这段时间可能暂停探针数据与告警。界面依据服务端返回的凭据状态和最后一次认证上报显示「待升级」「等待首次上报」或「已验证」，并复用已有安装或重装操作。
- [ ] 验收缺失、错误、已撤销及实例不匹配的凭据均在写入或广播前被拒绝。验证旧库升级、新装、升级失败后重试、卸载撤销、重装轮换，以及网络质量探针不受影响。对仍受支持的脚本执行 `bash -n` 并验证实际安装及 systemd 服务重启。

## 4. Web 与 Mac 界面兼容

Web 以 Modern UI 的 `src/appearance.js`、`styles/classic.css`、现有组件与 `src/i18n.jsx` 为接入点。VNC 状态在 `src/instance-actions.jsx` 中维护，探针状态走 `src/page-misc.jsx` 和 `src/services-system.js`。Mac 复用 `oci-pool-mac/OciPool/Supporting/AppDesignStyle.swift`、`AppTheme.swift` 和 `L(...)`，调整实例控制台及 `Features/Vps/` 的现有视图、模型和服务。

| 平台 | 必验外观 | 行为验收 |
|---|---|---|
| Web | Claude 浅色、Claude 深色、经典浅色、经典深色，另测跟随系统时切换外观 | VNC 连接、过期、重试及关闭，探针升级、成功和失败。检查窄屏换行、键盘焦点、关闭对话框后焦点恢复。 |
| Mac | Claude 浅色、Claude 深色、经典浅色、经典深色，另测跟随系统时切换外观 | 同样的状态和操作。验证本地后端与远程后端，沿用原生菜单、窗口和焦点行为。 |

- [ ] 复用现有语义化颜色、组件、排版及交互反馈，新增色值通过各端主题资源管理。状态同时用文字或图标表达，错误提示给出可执行的下一步。新增文案走项目现有的中英文本地化。
- [ ] 两端使用同一业务状态和错误含义，视图根据现有设计系统渲染。视觉检查覆盖加载中、成功、可重试失败、失效后重新登录、操作禁用和确认状态。切换风格或深浅色后，进行中的操作及已选实例保持一致。
- [ ] 编译 Web 实际使用的 `dist/`，并通过 Docker 开发入口检查。按项目 `AGENTS.md` 构建 Mac Debug 和隔离 bundle ID 预览版，逐项完成外观矩阵。每个实际修改的界面留存截图和功能验收结果。

## 5. 发布验收

- [ ] 更新 `README.md`、`README.en.md` 和涉及的部署模板。说明公网入口、TLS、可信代理、跨域配置、探针迁移、Mac 客户端升级顺序和恢复方式。沿租户导入到落盘检查私钥与数据库的实际存储方式，逐项校正文档对静态加密、数据目录及备份的描述。
- [ ] 从全新数据目录按公开文档部署一次，再从旧数据备份升级一次。验收 Web 与 Mac 登录、SSH、VNC、监控状态和告警，以及现有租户、密钥、配置在升级后的可用性。记录旧版到新版的恢复步骤，验证在隔离环境恢复备份。
- [ ] 运行下列构建和静态检查。服务集成测试通过，两个 Compose 配置可解析，Web 产物更新，Mac 构建通过才进入发布流程。

```bash
mvn -pl oci-server -am test
bash -n oci-monitor/src/main/resources/scripts/monitor_agent.sh
bash -n oci-server/src/main/resources/monitor.sh
bash -n oci-server/src/main/resources/monitor2.sh
npm --prefix oci-server/modern-ui-build run build
docker compose -f deploy/docker-compose.dev.yml config -q
docker compose -f deploy/docker-compose.pull.yml config -q
xcodebuild -project oci-pool-mac/OciPool.xcodeproj -scheme OciPool \
  -configuration Debug -derivedDataPath oci-pool-mac/.build/ui-dev \
  CODE_SIGN_ALLOWED=NO build
```

- [ ] 发布前确认默认安装拒绝匿名管理握手、无效 VNC 会话凭据及未认证的监控写入，同时通过 Web、Mac 的正常使用路径和四种外观验收。

## 后续阶段

- **应用内 IP 白名单**　作为可选部署能力，支持 CIDR、可信代理和管理员恢复。首发文档先覆盖反代、防火墙和 VPN 入口限制。
- **IAM API 密钥管理**　先做只读列表，再加入明确的删除确认和当前密钥防误删。覆盖无删除权限及密钥更新期间的场景。
- **Vault 静态加密**　独立规划旧数据迁移、加密备份、恢复验证及无人值守重启。评估数据库文件和磁盘上的凭据文件两类数据。
