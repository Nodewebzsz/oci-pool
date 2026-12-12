<div align="center">

# OCI-Pool

**基于 API 集成的 Oracle Cloud 实例创建与管理系统(基于 OCI-Start 的二次开发分支)**

[![Stars](https://img.shields.io/github/stars/Nodewebzsz/oci-pool?style=flat-square&logo=github&color=yellow)](https://github.com/Nodewebzsz/oci-pool/stargazers)
[![License](https://img.shields.io/github/license/Nodewebzsz/oci-pool?style=flat-square&color=blue)](LICENSE)
[![Issues](https://img.shields.io/github/issues/Nodewebzsz/oci-pool?style=flat-square&color=orange)](https://github.com/Nodewebzsz/oci-pool/issues)
[![Java](https://img.shields.io/badge/Java-8+-ED8B00?style=flat-square&logo=java&logoColor=white)](https://www.java.com)
[![Docker](https://img.shields.io/badge/Docker-Ready-2496ED?style=flat-square&logo=docker&logoColor=white)](https://www.docker.com)

[English](./README.en.md) · [快速开始](#快速开始) · [部署](#部署) · [配置](#配置) · [截图](#截图)

</div>

---

> ⚠️ **使用须知**
> 本项目完全开源,请各位开发者遵守基本操守。**严禁** 修改功能后引导他人部署以盗取账号信息。勿以恶小而为之,勿以善小而不为。

---

## 关于本项目与致谢

本项目是基于开源项目 **[doubleDimple/oci-start](https://github.com/doubleDimple/oci-start)** 的**二次开发分支**。在保留原项目核心能力的基础上，重构提供了现代化的 Web 交互界面（React 18 SPA）、跨平台桌面原生客户端（macOS / Windows）以及更完备的公网生产部署安全加固与易用性改进。

### 🙏 致敬原作者（Acknowledgments）

在此，向原项目作者 **[@doubleDimple](https://github.com/doubleDimple)** 及其团队致以最诚挚的感谢与崇高的开源敬意！

- 🌟 **卓越的基石**：原项目 `oci-start` 在 Oracle Cloud (OCI) API 深度集成、底层 SDK 封装、多租户轮询抢机调度以及复杂网络架构适配上倾注了大量心血，攻克了诸多云平台底层难题，为云上资源自动化运维探索出了一条极具开创性的优秀路径。
- 🤝 **开源精神的传承**：正是因为原作者无私的代码开源与前瞻性的设计思想，才使得本项目（OCI-Pool）的孵化与演进成为可能。本项目立足于上游坚实的底座，专注在现代化双端体验、公网安全加固与零心智自动化运维上做出探索与延伸。
- ⭐ **饮水思源**：如果您觉得本项目对您有所帮助，**强烈建议您首先前往原项目仓库为原作者点亮一颗珍贵的 Star ⭐ 支持原创与开源探索者！**

> 💡 **原项目仓库**：<https://github.com/doubleDimple/oci-start>  
> 📦 **本项目 Releases**：<https://github.com/Nodewebzsz/oci-pool/releases>  
> 📌 *注：本分支会持续跟踪上游更新，但因前端架构与桌面客户端深度重构，不保证与原项目功能完全同步。若需体验上游纯正原生特性，推荐优先体验原项目。*

---

## 界面速览

<div align="center">
  <a href="screenshots/dashboard.png"><img width="49%" alt="系统监控总览" src="screenshots/dashboard.png" /></a>
  <a href="screenshots/regions.png"><img width="49%" alt="OCI 区域放货概览" src="screenshots/regions.png" /></a>
</div>

一键开机预设、区域放货和多渠道通知等更多界面见[截图](#截图)。截图中的租户、实例和网络信息均已脱敏。

---

## 功能特性

OCI-Pool 提供完整的 Oracle Cloud (OCI) 资源生命周期管理、自动化抢机与智能运维能力，涵盖从资源开通、配置、网络调优到监控预警的全流程。

```
┌────────────────────────────────────────────────────────────────────────────┐
│                             OCI-Pool 全景功能矩阵                           │
├───────────────────┬───────────────────┬───────────────────┬────────────────┤
│   🚀 开机与抢机    │   🖥️ 实例与运维   │   🏢 租户与大盘   │  🛡️ 安全与防护  │
│ • 独立整页开机工作台│ • 启停/同步/终止  │ • 多租户/多区域中枢│ • 私钥 100% 本地化│
│ • ARM 1:6 黄金配比│ • 原生 VNC/CloudShell│ • 实时配额与成本分析│ • TOTP MFA 双因素 │
│ • 场景快捷时段胶囊 │ • 一键救援模式(Rescue)│ • 区域健康与时延测速│ • 消息验证自适应 │
│ • 智能避让与重试引擎│ • IPv4/IPv6/弹性IP│ • 一键切换受限 API │ • 代理池多节点防封│
├───────────────────┴───────────────────┴───────────────────┴────────────────┤
│   📢 开放生态与通知                    🤖 AI 运维助手     💻 现代双端架构   │
│ • TG/钉钉/Bark/企微/邮件/Webhook      • OCI 故障智能诊断  • React 18 Modern UI │
│ • Cloudflare/EdgeOne DNS 自动绑定      • 开机配置优化建议  • macOS/Win 原生客户端 │
└────────────────────────────────────────────────────────────────────────────┘
```

### 1. ⚡ 独立开机工作台与智能抢机引擎
- **独立整页开机工作台**（`/tenants/:id/boot-create`）：深度整合多区域联动、真实可用镜像动态探测与版本语义化倒序排列；镜像 OCID 只读防误改并支持一键复制。
- **规格匹配的官方镜像**：按所选实例规格筛选 OCI 官方镜像，按系统版本保留最新可用构建，包含 Oracle Autonomous Linux；同版本优先展示完整版本。
- **免费层防呆与风控守卫**：内置 ARM 1:6 黄金配比校验（1 OCPU : 6GB 内存）、免费额度超限智能预警、API 开机风控二次确认弹窗，杜绝误操作产生扣费。
- **场景化时段调度**：支持抢机时段快捷胶囊（全天无休、日间模式、夜间防封等）+ 起止防呆联动下拉 + 实时大白话反馈条，直观易用。
- **自动化抢机引擎**：支持多租户、多区域、多规格全并发异步轮询；内置容量不足（Out of capacity）智能避让与阶梯重试退避机制，大幅提升抢机成功率。
- **任务状态与容量守卫**：启动前检查区域容量；已完成的任务不可再次启动，Web 列表操作会校验当前任务状态。

### 2. 🖥️ 实例全生命周期与高级运维
- **全生命周期管控**：支持实例秒级启动、停止、重启、终止及批量状态异步同步。
- **原生 VNC / CloudShell 直连**：通过面板的固定 WebSocket 入口连接远程终端与救援控制台，无需实例公网 IP。
- **急救与故障恢复**：一键触发系统救援模式（Rescue Mode），支持网络引导挂载与离线系统修复。
- **弹性网络与质量检测**：支持一键创建/解绑附属 VNIC、IPv4 / IPv6 灵活切换；内置原生 IP 质量检测（纯净度/流媒体解锁/欺诈分），支持坏 IP 自动释放换新。
- **VPS 探针网络质量**：为实例配置 ICMP、TCP、HTTP 探测任务，持续采样并查看最近 7 天的历史趋势；Web 和 Mac 均提供网络质量页面。
- **实时资源监控**：Web 资源监控通过 `/ws/monitor` 接收实例遥测，Mac 客户端同步提供资源监控视图。
- **存储与对象存储**：支持在线扩容引导卷与性能 VPU 弹性无缝调节；集成 OCI 对象存储（Object Storage）文件便捷管理。

### 3. 🏢 多租户全景大盘与精细化运营
- **统一多租户中枢**：多租户 API 统一汇聚管理，支持别名、健康探测与分组标签管理。
- **租户画像**：汇总主账号的实例、区域等资源分布，并兼容历史数据中的主账号记录。
- **资源配额与成本分析**：租户配额（Quota）实时查询探测、ARM / AMD 免费额度占用大盘，以及历史成本与计费趋势预测（Cost & Usage）。
- **多区域管理与测速**：一键订阅新区域、全区域可用性实时探测、跨区域网络延迟对比测速与最优调度。
- **安全管理与权限下发**：支持一键切换为受限 API（仅保留开机与运维必要权限，隔离高危接口）、API 密钥轮换与证书换绑、安全规则组可视化配置、Admin 用户查询与权限管理。
- **自定义 OCI 账号权限**：在 Web 和 Mac 端按需选择专用账号权限，并限定密码重置的用户或用户管理的用户组范围。
- **密码策略管理**：弹窗中查看全部密码策略及其强度、优先级和可编辑状态，支持调整密码过期策略。

### 4. 🛡️ 数据存储与多因子防护
- **由部署方保管租户凭据**：后端将 API 私钥保存为 PEM 文件，H2 保存租户配置和密钥路径。Web 与 Mac 远程模式在导入时将密钥发送到所连接的后端。默认存储未启用应用层静态加密。
- **自适应多因子认证 (MFA)**：支持 Google Authenticator (TOTP 动态密码) 与消息二次验证（Telegram / 钉钉 / Bark 自适应二阶段验证，开箱即用）。
- **代理池防封与隔离**：Web 和 Mac 均提供独立代理池工作台，支持 HTTP / SOCKS5 节点、延迟与健康状态检测、租户绑定；OCI SDK 请求经绑定代理转发，代理不可用时不会悄悄改走直连。
- **登录与封禁治理**：支持客户端真实 IP 识别、登录失败防爆破、IP 封禁记录查看及手动封禁/解封；敏感数据导出使用 8 位字母数字验证码并限制连续错误尝试。
- **会话持久化回退**：Redis 不可用时，服务端自动尝试使用数据库保存登录会话；Mac 客户端可选择记住登录状态 30 天。

### 5. 📢 全渠道智能通知与生态联动
- **多通道即时推送**：支持 Telegram Bot、钉钉群机器人、Bark (iOS)、企业微信、邮件 (SMTP) 以及自定义 Webhook，抢机成功、实例异常或配额告警秒级触达。
- **自动化 DNS 联动**：深度集成 Cloudflare 与腾讯云 EdgeOne API，实例开机或更换 IP 成功后，自动同步更新域名 A / AAAA 解析记录。
- **开放 API**：提供标准化 API 接口与登录后可查看的 API 文档页，便于集成外部自动化脚本与第三方运维系统。

### 6. 🤖 内置 AI 运维助手
- **AI 智能对话**：内置 AI 对话中枢（支持 OpenAI、Claude、DeepSeek 等大模型接入）。
- **错误码与故障自愈诊断**：智能识别 OCI API 报错（如 `Out of host capacity`、API 限流、公钥指纹不匹配等）并给出修复建议。

### 7. 💻 现代双端架构与极致体验
- **Modern Web SPA**：基于 React 18 打造的现代化控制台，支持暗黑/明亮主题自适应与全键盘快捷操作，彻底摆脱传统老旧模板。
- **跨平台原生客户端 (macOS / Windows)**：提供桌面客户端；Mac 端支持中文与英文即时切换，并与 Web 端共用 Claude / 经典及深浅色视觉风格。

---

## 快速开始

### iOS 自签安装与源码构建

Release 提供 `OciPool-iOS-版本号-unsigned.ipa`，为 **iOS 17+ 真机 Release 未签名包**。下载后通过 AltStore、SideStore 或 Sideloadly 等支持当前系统的工具，用自己的 Apple ID 或开发者证书重新签名安装。无需项目作者的证书；账号能力、安装有效期和续签要求由 Apple 及所用工具决定。此 IPA 无法直接点击安装，也不是模拟器包或 App Store 分发包。

当前版本没有小组件、App Group 或 iCloud 容器，只提供一个自签包。覆盖升级时应保持签名身份及最终 Bundle ID 一致，避免生成独立应用或失去原钥匙串会话的访问权限。

在安装完整 Xcode 的 Mac 上，从仓库根目录执行（Python 3.9+，无需登录 Apple 开发者账号）：

```bash
# 默认读取根目录 VERSION，构建号使用当前 Git 提交数量
python3 scripts/package_ios.py

# 可指定版本、构建号与输出目录
python3 scripts/package_ios.py 1.1.67 --build-number 100 --output-dir dist
```

脚本复用 `oci-pool-ios/.build/ipa/DerivedData`，通过构建参数注入版本号，不修改 Xcode 工程；验证真机平台、版本与 ZIP 完整性，在副本中移除旧签名和描述文件，成功后才替换目标 IPA。构建失败会返回非零状态，保留原有 IPA。输出 SHA-256，可与 Release 中的 `SHA256SUMS.txt` 核对。

源码 ZIP 或浅克隆不具备完整 Git 历史时，请显式传入 `--build-number`；后续升级使用递增构建号。

`bash scripts/release_local.sh` 会在发布提交的隔离 worktree 内同时构建 JAR、DMG、IPA，校验后上传草稿 Release，再正式发布；GitHub Actions 的备用 Release 工作流也包含同样的 IPA 构建和校验步骤。

三端版本统一以根目录 `VERSION` 为准。`tools/bump-version.sh` 在自增版本时同步服务端配置、Mac 工程与 iOS 工程，CI 会一并提交这些配置。可运行 `python3 tools/sync-version.py --check` 检查版本是否一致，或运行 `python3 tools/sync-version.py` 修正配置。Web 展示实际运行的服务端版本；Mac / iOS 展示安装包自身版本，连接的服务端版本单独标注。

### 环境要求

| 组件 | 版本 |
|------|------|
| Java | 17 或更高（脚本部署会自动检测并尝试安装 `openjdk-17-jdk`） |
| 系统 | Linux (推荐 Debian / Ubuntu) |
| Docker | 可选,用于容器化部署 |

Debian / Ubuntu 安装 JDK 17:

```bash
sudo apt update
sudo apt install openjdk-17-jdk
```

---

## 部署

提供两种部署方式,任选其一。

### 方式一:脚本部署(本地)

无需 Docker,在一台装有 JDK 的 Linux/macOS 机器上直接运行服务端 jar。脚本会自动检测/安装 JDK 17 与 Redis,并从 GitHub Release 下载最新的 `oci-pool-release.jar`(或使用源码本地构建)。

```bash
# 1. 创建工作目录
mkdir -p oci-pool && cd oci-pool

# 2. 下载部署脚本
wget -O oci-pool.sh https://raw.githubusercontent.com/Nodewebzsz/oci-pool/master/deploy/oci-pool.sh
chmod +x oci-pool.sh

# 3. 一键安装并启动
./oci-pool.sh start
```

常用命令:

```bash
./oci-pool.sh start              # 启动
./oci-pool.sh stop               # 停止
./oci-pool.sh restart            # 重启
./oci-pool.sh status             # 查看状态
./oci-pool.sh update             # 升级(拉取源码重打包/重新下载 release jar)
./oci-pool.sh reset-password     # 一键重置管理员密码(保留原有数据，可传用户名或 --logs)
./oci-pool.sh uninstall          # 卸载(停止并清理 data/logs/jar，保留 .env)
./oci-pool.sh uninstall --purge  # 彻底卸载(额外清理 .env 与 .env.example)
```

首次启动时，脚本会自动补齐 `.env`、生成 24 位数据库密码 `DB_PASSWORD` 与 16 位初始管理员密码 `ADMIN_PASSWORD`，并在终端打印管理入口与初始凭据（也可在 `.env` 查看）。单机脚本默认以 `OCI_PORT_BIND=127.0.0.1` 启动。在部署主机上通过 `http://127.0.0.1:9856` 登录。远程访问应经 [HTTPS 入口](#nginx-反向代理)，并在防火墙限制后端端口。默认端口可通过环境变量覆盖。

```bash
OCI_PORT=9860 ./oci-pool.sh start
```

> 若部署目录残留了旧版数据库 `data/vps_db.mv.db`，启动时会提示 `[已保留数据库中原密码]`；若忘记旧密码，请参考下方「[常见问题：忘记管理员密码 / 重装提示「已保留数据库中原密码」](#常见问题忘记管理员密码--重装提示已保留数据库中原密码)」。

> 新版本脚本会自动检测/安装 Redis,如本机已部署 Redis 请先评估冲突。

### 方式二:Docker Compose 部署(推荐,VPS 公网)

需要 Docker 与 Docker Compose v2（全新机器未安装时，`install.sh` 脚本会自动尝试为您安装并启动）。

#### 一键安装(下载脚本)

```bash
mkdir -p oci-pool && cd oci-pool
wget -O install.sh https://raw.githubusercontent.com/Nodewebzsz/oci-pool/master/deploy/install.sh
wget -O update.sh  https://raw.githubusercontent.com/Nodewebzsz/oci-pool/master/deploy/update.sh
chmod +x install.sh update.sh
./install.sh
```

脚本会自动拉取 `zszken/oci-pool` 最新镜像并启动 Redis + 应用,无需在服务器上编译。首次安装会自动生成 24 位 `DB_PASSWORD` 与 16 位 `ADMIN_PASSWORD` 并打印在终端。在部署主机上访问 `http://127.0.0.1:9857`（包含 VNC 的 Nginx 统一入口）并以管理员账号登录。Compose 默认将 `9857` 和 `9856` 绑定到回环地址。先在本机完成管理员初始化，再开放 [HTTPS 入口](#nginx-反向代理)。

#### 端口与环境变量

在部署目录编辑安装脚本生成的 `.env`。手动使用 Compose 时从 `.env.example` 创建并保护 `.env`（权限 `0600`），在首次对外开放前设置随机 `ADMIN_PASSWORD` 或在回环入口注册首个管理员，并登录确认。

| 变量 | 默认 | 说明 |
| --- | --- | --- |
| `OCI_PORT` | `9856` | 后端应用宿主端口 |
| `OCI_PORT_BIND` | `127.0.0.1` | 后端绑定地址 |
| `OCI_WEB_PORT` | `9857` | Nginx 入口宿主端口 |
| `OCI_WEB_PORT_BIND` | `127.0.0.1` | Nginx 入口绑定地址。远端 TLS 代理使用其可达的指定接口 IP |
| `TZ` | `Asia/Shanghai` | 容器时区（默认北京时间 UTC+8；海外服务器或境外用户可设为 `America/New_York`、`UTC` 等） |
| `MODERN_UI_ENABLED` | `true` | 是否启用 React Modern UI |
| `DB_PASSWORD` | 自动生成 24 位强密码 | H2 登录密码，升级时保留原值 |

临时覆盖:

```bash
OCI_PORT=9860 ./install.sh
```

#### 日常运维

安装脚本已自动创建软链接，可直接使用原生 Docker Compose 命令：

```bash
cd oci-pool
docker compose ps       # 查看容器状态
docker compose logs -f  # 实时查看日志
docker compose restart  # 重启服务
docker compose down     # 停止(保留 data/ logs/ redis-data/ 数据)
./update.sh             # 更新到最新镜像
./reset-password.sh     # 一键重置管理员密码(保留数据，可传用户名或 --logs)
```

#### 更新

升级前备份数据并安排探针迁移窗口。更新顺序、验收和恢复步骤见 [公开部署与安全升级指南](./docs/public-deployment-upgrade.md#公开部署与安全升级)。

```bash
cd oci-pool && ./update.sh
```

#### 卸载

```bash
cd oci-pool && ./uninstall.sh          # 停止并删除 data/ logs/ redis-data/ 数据文件夹（保留 .env）
cd oci-pool && ./uninstall.sh --purge  # 彻底清理（额外删除 .env 与 .env.example）
```

#### 本地/源码构建(可选)

克隆整个仓库后在 `deploy/`,会同时构建 Nginx 统一入口(含 VNC WebSocket):

```bash
cd deploy
docker compose build
docker compose up -d
```

- 应用入口:`http://localhost:9856/`
- 统一入口(Nginx 反代,含 VNC WebSocket):`http://localhost:9857/`
- 健康检查:`http://localhost:9856/actuator/health`

> `deploy/docker-compose.yml` 是**源码构建**用的(本地/开发);`deploy/docker-compose.pull.yml` 是 **VPS 生产拉镜像**用的。`install.sh`/`update.sh` 被单独下载时默认走拉镜像模式。

---

## 配置

### 基础配置

直接启动 JAR 时可显式绑定回环地址。初始化并验证管理员账号后，再通过反向代理对外提供服务。

```bash
java -jar oci-server/target/oci-pool-release.jar --server.address=127.0.0.1
```

后端默认端口为 `9856`，可通过 `--server.port` 修改。

### 环境变量

服务端从环境变量读取以下敏感配置,真实值不写入仓库。Docker 部署请在 `deploy/.env` 中填写(参考 `.env.example`);本地脚本部署请 `export` 或在启动环境里注入。

| 变量 | 说明 |
| --- | --- |
| `DB_PASSWORD` | H2 登录密码。升级及恢复时保留与现有数据库配套的密码 |
| `PANEL_COOKIE_SECURE` | HTTPS 入口设为 `true`。仅本地 HTTP 使用默认值 `false` |
| `PANEL_ALLOWED_ORIGINS` | 默认留空。用逗号分隔精确的 HTTP(S) 来源，包含非默认端口；例如 `https://panel.example.com,https://admin.example.com:8443` |
| `CLIENT_IP_TRUSTED_PROXIES` | 能向后端设置可信转发头的代理 IP 或 CIDR，使用逗号分隔 |

示例 `deploy/.env`:

```bash
DB_PASSWORD=your-own-h2-pass
```

> Telegram 通知的 Bot Token / Chat ID / Chat Name 在「通知通道」页面维护，已存入数据库 `system_config`，无需在此配置环境变量。

### Nginx 反向代理

公网入口应使用 HTTPS。反代保留原始 `Host`（含端口），把普通请求、`/ws/` 和精确路径 `/log/ws` 转到同一固定上游。`/ws/vnc` 使用一次性票据，各级代理的访问日志只记录路径等必要字段。请移除旧的 `/websockify/{port}` 转发。Nginx 示例、可信代理配置和现有探针迁移步骤见 [公开部署与安全升级指南](./docs/public-deployment-upgrade.md#公开部署与安全升级)。

#### 常见问题：忘记管理员密码 / 重装提示「已保留数据库中原密码」

> **原理一句话**：管理员密码使用 BCrypt 单向加密存放在本地数据库 `data/vps_db.mv.db` 中，**无法从日志或数据库直接反查原密码**；如果重装时保留了旧库，终端会提示 `[已保留数据库中原密码]`。请按下面 3 种情况对应处理：

1. **刚安装完还没改过密码，只是忘了抄写初始密码**
   - 进入部署目录查看 `.env` 文件中的 `ADMIN_PASSWORD=` 行即可（如果里面是空的，说明之前已登录修改过或保留了旧库，请看第 2 步）：
     ```bash
     grep '^ADMIN_PASSWORD=' .env
     ```
2. **想保留现有甲骨文账号数据，把密码重置为新的（推荐，即使没配 Telegram / Bark 等通知也能用）**
   - **方法一（最简单，服务器一行命令自动重置并打印新密码，如开过 MFA 会同步关闭）**：
     - 脚本部署（进入 `oci-pool` 目录执行）：
       ```bash
       ./oci-pool.sh reset-password
       ```
     - Docker 部署（进入 `oci-pool` 目录执行；若旧版本目录尚未下载该脚本，先 `curl -fsSL -o reset-password.sh https://raw.githubusercontent.com/Nodewebzsz/oci-pool/master/deploy/reset-password.sh && chmod +x reset-password.sh`）：
       ```bash
       ./reset-password.sh
       ```
     - *提示*：默认重置用户名为 `admin`；如果当初注册时改过用户名，在命令末尾加上用户名即可，例如 `./oci-pool.sh reset-password myadmin`。
   - **方法二（网页点「忘记密码」+ 查日志）**：
     1. 打开登录页点击 **忘记密码?**，输入管理员用户名（默认 `admin`）提交；
     2. 如已配置 Telegram / Bark / 钉钉 / 飞书会自动收到推送；**未配置任何通知**时，在服务器执行命令获取 6 位验证码：
        - 脚本部署：`./oci-pool.sh reset-password --logs`（或 `grep "密码重置验证码" logs/application.log`）
        - Docker 部署：`./reset-password.sh --logs`（或 `docker compose logs app | grep "密码重置验证码"`）
     3. 网页校验验证码并点击 **重置密码** 后，再用上面的 `--logs` 命令（或 `grep "重置成功" logs/application.log`）读取系统生成的 12 位新密码，返回登录即可。
3. **里面没有重要数据，只想彻底清空重装并生成新密码**
   - **一定要加 `--purge`**（普通 `uninstall` 会保留 `.env`），并在部署目录执行：
     - 脚本部署：
       ```bash
       ./oci-pool.sh uninstall --purge && ./oci-pool.sh start
       ```
     - Docker 部署：
       ```bash
       ./uninstall.sh --purge && ./install.sh
       ```

#### 常见问题：客户端 Remote 模式下「开机日志」一直显示「连接中…」

* **原因**：开机日志采用 SSE（Server-Sent Events）流式长连接。反向代理（如 Nginx / NPM）默认开启了**代理缓冲（proxy_buffering）**，将服务端的实时流数据卡在内存缓冲区中，导致客户端迟迟无法收到响应头。
* **快速解决**：
  * **Nginx Proxy Manager (NPM) 用户**：
    1. 代理详情页：**关闭「缓存资源 (Cache Assets)」**，保持开启「Websockets 支持」；
    2. 高级配置 ⚙️（Custom Nginx Configuration）：填入以下 5 行防缓冲指令并保存：
       ```nginx
       proxy_buffering off;
       proxy_cache off;
       chunked_transfer_encoding on;
       proxy_read_timeout 86400s;
       proxy_send_timeout 86400s;
       ```
       *(注：开启 Websockets 支持后已内置 http 1.1，切勿在此重复写入 `proxy_http_version`，避免触发 Nginx 冲突报错)*。
  * **原生 Nginx 配置文件用户**：在对应的 `location /` 或 `/system/streamLogs` 中加入上述 5 行 `proxy_buffering off;` 等指令即可。

---

## 截图

<div align="center">

### 系统监控
<img width="900" alt="系统监控" src="screenshots/dashboard.png" />

### 一键开机预设
<img width="900" alt="一键开机预设方案" src="screenshots/grab.png" />

### OCI 区域放货概览
<img width="900" alt="OCI 区域放货概览" src="screenshots/regions.png" />

### 实例管理
<img width="900" alt="实例管理" src="screenshots/instances.png" />

### 租户管理
<img width="900" alt="租户管理" src="screenshots/tenants.png" />

### 系统设置
<img width="900" alt="系统设置" src="screenshots/system-config.png" />

<details>
<summary><b>查看更多截图</b></summary>

<br>

<img width="900" alt="IP 质量数据源配置" src="screenshots/ip-quality.png" />
<img width="900" alt="多渠道通知管理" src="screenshots/notifications.png" />

</details>

</div>

---

## 贡献

欢迎提交 Issue 与 Pull Request。提交前请阅读 [CONTRIBUTING.md](./CONTRIBUTING.md) 了解开发流程、分支规范与 Commit 约定。

<a href="https://github.com/Nodewebzsz/oci-pool/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=Nodewebzsz/oci-pool" />
</a>

---



## 捐赠

感谢每一位支持本项目的捐赠者。捐赠二维码可在程序"关于"页面查看,捐赠后如需上榜请联系维护者。

<details>
<summary><b>捐赠记录(展开查看)</b></summary>

<br>

| 捐赠者 | 金额 / 物品 | 日期 |
|:------|:-----------|:-----|


</details>

---

## Star History

<a href="https://www.star-history.com/?repos=nodewebzsz%2Foci-pool&type=date&legend=top-left">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=nodewebzsz/oci-pool&type=date&theme=dark&legend=top-left" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=nodewebzsz/oci-pool&type=date&legend=top-left" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=nodewebzsz/oci-pool&type=date&legend=top-left" />
 </picture>
</a>

---

## 免责声明

- 本项目及相关脚本**仅用于测试、学习与研究**,严禁用于商业用途。
- 不保证内容的合法性、准确性、完整性与有效性,使用前请自行判断。
- 使用者需先遵守所在地区法律法规,一切使用后果由使用者自行承担。
- 维护者对脚本可能引发的任何问题(包括但不限于数据损失)**概不负责**。
- 如任何单位或个人认为本项目侵犯其权利,请提供身份与权属证明,核实后将及时删除相关内容。
- 任何方式查看本项目或使用相关脚本的行为,均视为已仔细阅读并接受本声明。
- 维护者保留随时变更或补充本声明的权利。
- 下载后请于 **24 小时内** 完全删除相关内容。

---

<div align="center">

**Made with care by [@nodewebzsz](https://github.com/nodewebzsz)**

如果这个项目对你有帮助,欢迎点一个 Star ⭐

</div>
