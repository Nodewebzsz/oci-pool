# OCI-Pool iOS 原型与真实 Web / Mac 后端接口对齐规范

- **基准设备**：iPhone 13 Pro Max（逻辑分辨率 `428 × 926pt`，@3x 物理 `1284 × 2778px`，顶部刘海屏安全区 `47pt`，绝不使用灵动岛，底部 Home Indicator 安全区 `34pt`）
- **应用版本**：`v1.1.65`（同步仓库根目录 `VERSION`）
- **设计系统**：Claude 浅色（`#f5f0e8` / `#faf9f5` / `#cc785c`）× 经典深色（`#060a0d` / `#0d1216` / `#35c177`）

## 8 屏真实后端映射与校准清单

| # | 页面 | 对应 Web / Mac 模块与接口 | 必须呈现的真实字段/交互 | 清理的虚构/偏差内容 |
| :--- | :--- | :--- | :--- | :--- |
| 1 | 登录与后端连接 | `LoginView` / `page-auth.jsx`<br>`POST /perform_login`, `GET /api/config/{message,mfa}-enabled`, `POST /api/send-verification-code`, `POST /api/register-first-user` | 远程服务器地址 + 连通探测、管理员账号/密码、记住登录状态、自适应二步验证说明（提交后按服务端开关自动切入 TOTP 或 TG/钉钉/Bark 验证码）、首次注册/忘记密码、顶部语言切换与界面风格 | 移除 `OCI.NODE.AP-TOKYO-1`、移除「私钥载入」、移除平铺 6 格 OTP、移除灵动岛、移除右上角「演示预览」胶囊并改为「语言切换 + 界面风格」、版本改为 `v1.1.65` |
| 2 | 系统监控（概览） | `DashboardView.swift` / `page-monitor.jsx`<br>`GET /boot/dashboard-stats`, `/boot/stats`, `/boot/tenant-portrait`, `/system/openLogs/json` | **5 项真实 KPI**（总 API 数、总 BOOT 实例数、总抢机次数、抢机成功次数、抢机失败次数）；**号池主账号画像**（升级号占比、企业/个人主体、老号率 ≥180天、多区号占比 ≥2区）；4 项宿主机指标（CPU/内存/磁盘/实时网络吞吐 + 运行时长）；实时开机日志 | 彻底移除虚构的「跨洋多活通道态势 Direct Connect」卡片 |
| 3 | 实例列表 | `InstancesView.swift` / `page-instances.jsx`<br>`GET /oci/list/json`, `/tenants/listParentTenants`, `/tenants/listRegions` | 级联筛选（父租户 → 区域）、搜索栏、脱敏眼睛开关、状态统计（全部/运行中/已停止）、实例规格（Shape/OCPU/内存/引导卷/VPU）、公网 IPv4 复制、IPv6 状态、快捷操作（启停/终端/网络/详情） | 去除无对应接口的虚假状态文案 |
| 4 | 实例详情 | `InstancesService.swift` / `InstancesView.swift`<br>`/oci/startInstance`, `/oci/stopInstance`, `/oci/sendVerificationCode`, `/oci/terminateInstance`, `/oci/instance/quickDD2`, VNIC/SSH/VNC/RunCommand/探针 | 生命周期启停与改名；6 大真实运维动作（终端连接 SSH、控制终端 VNC、远程命令 RunCommand、网络管理 VNIC/换IP、引导卷扩容/VPU、系统重置/救援 DD）；弹性 IP 与 IP 质量检测；7 天网络探针（ICMP/TCP/HTTP）；高危终止需验证码确认说明 | 移除虚构的「上海 CN2/BGP」与「Netflix/Disney+」固定文案，改为真实探针与 IP 质量检测字段 |
| 5 | 抢机任务（预开列表） | `BootView.swift` / `BootModels.swift`<br>`/boot/fullBootList`, `/boot/batchStart`, `/boot/batchStop`, `/boot/startBoot`, `/boot/stopBoot`, `/boot/manualBoot` | 批量启停、实时日志、新建任务；状态统计；任务卡片展示租户+备注、区域、架构、规格、运行状态（运行中/无任务）、昨日/今日尝试、成功/失败计数、轮询间隔与时段策略；支持手动开机/启停/配置/日志 | 修复经典深色顶栏误写为 `Instances` 的错误 |
| 6 | 新建开机工作台 | `TenantBootCreateView.swift` / `page-tenant-boot-create.jsx` | 目标租户与可用区、架构（ARM/AMD）与 Shape（`VM.Standard.A1.Flex` / `E2.1.Micro` / `E4.Flex`）、OCPU(1~80)/内存(1~512GB)/引导卷(50~32768GB) + ARM 1:6 黄金配比与 Always Free 守护、官方镜像与只读 OCID、Root 密码/SSH 公钥、场景时段胶囊、**美元估算 `$0.00 / 月`** | 修复 Claude 浅色版误写 `¥0.00` 为美元 `$0.00 / 月` |
| 7 | 租户管理 | `TenantsView.swift` / `page-tenants.jsx` | 搜索、脱敏眼睛、API 导入、批量检测、导出/导入；卡片展示租户名/备注、主区域、代理护盾徽章、升级/免费与企业/个人类型、存活账龄、多区数、任务数；5 个真实整页子入口（发起开机、账号配额、费用统计、实例流量、审计日志） | 修复经典深色异常徽章暗红字对比度问题 |
| 8 | 更多与设置 | `layout.jsx` / `AppearanceOptionsView.swift` | AI 运维助手入口；外观设置（**Claude 风格** / **经典风格**、浅色/深色/跟随系统、6 色强调色、舒适/紧凑密度、**界面语言（简体中文 / English）**）；云资源扩展（区域测速/网络质量/块存储/对象存储/容器镜像/邮件/VPS）、代理与域名（代理池/CF/EO）、我的工具与安全（通知渠道/备忘录/迁移/MFA备份/TOTP+消息验证码安全设置/API Token/系统日志）；版本 `v1.1.65` | 修复「经典黑客」为「经典风格」，移除虚构的 `WebAuthn 硬件密钥` 与 `v2.4`，增强深色模式下 6 颗强调色圆点辨识度 |

## 新增 P0 / P1 屏（21~25）与存量入口对齐清单

| # | 页面 | 对应 Web / 后端接口 | 必须呈现的真实字段/交互 | 存量屏联动入口 |
| :--- | :--- | :--- | :--- | :--- |
| 21 | 站内消息中心 | `POST /sysMessage/countUnread`, `/list`, `/get`, `/read`, `/del`, `/delBatch`, `/clear` | 顶栏未读计数胶囊 + 「全部已读」；「全部/未读」分段筛选 + 「清空全部」；抢机成功/401告警/流量提醒/安全巡检/存储变更卡片流；底部消息详情透视卡（租户/区域/规格/IP复制/删除/直达实例详情） | `02-monitor` 顶栏铃铛角标 `3` |
| 22 | 租户区域与订阅管理（含极速开机弹窗） | `GET /tenants/regionList/json`, `/subscribed-regions-data`, `/region-summary`, `/unsubscribed-regions`, `POST /tenants/subscribe-regions`, `POST /tenants/boot/save` | 7 项租户治理子 Tab；已订阅/可订阅/总可用区 3 格统计；已订阅区域卡（主区域徽章、实例数、任务数、`极速开机`、`查看实例`）；未订阅区域搜索与勾选批量订阅；底部「ARM 免费满配 / AMD 保活 Micro」极速开机预设弹窗与「进入完整工作台自定义」入口 | `07-tenants` 卡片「极速开机」「区域」按钮、`13-tenant-quota` 顶栏子 Tab |
| 23 | 安全规则与端口放行 | `GET /tenants/security-rules`, `POST /tenants/security-rules`, `DELETE /tenants/security-rules/{id}` | 入站/出站规则分段切换；快捷放行预设胶囊（SSH 22 / HTTP 80 / HTTPS 443 / RDP 3389 / 全放行）；规则列表（协议、端口/段、CIDR、有状态、描述、删除）；底部「新增入站放行规则」表单（带 `0.0.0.0/0` 安全提示） | `04-instance-detail` 弹性网络卡片、`07-tenants` 卡片「安全」、`13-tenant-quota` 子 Tab |
| 24 | 实例 VNIC 附属网卡管理 | `GET /oci/vnic/loadData`, `/refresh`, `POST /oci/vnic/create`, `/delete`, `/createIpv6`, `/deleteIpv6`, `/deleteAllSecondary` | VNIC 总数/IPv4/IPv6 3 格概览 + 「新增附属 VNIC」与「清理附属」；主网卡（不可删、换 IP、IPv6 子列表增删）；附属网卡（增删 IPv6、卸载删除此 VNIC）；底部「创建附属 VNIC」子网与数量选择卡片 | `04-instance-detail` 弹性网络卡片下钻入口 |
| 25 | 租户 IAM 用户与 API 密钥管理 | `GET /tenants/oracle-users`, `POST /oracle-users`, `/state`, `/resetPassword`, `/deleteUser`, `GET /oracle-users/api-keys`, `POST /api-keys/create`, `/api-keys/delete`, `GET /oracle-users/credentials` | IAM 用户汇总条与卡片（当前面板账号标识、状态、能力徽章、API 密钥/重置密码/凭据概览/启停/删除）；底部「API 密钥管理」抽屉（当前面板使用中密钥强制锁定禁吊销、一键吊销、新建密钥私钥一次性展示且禁缓存提示） | `07-tenants` 卡片「IAM」与「···」维护菜单、`13-tenant-quota` 顶栏「···」维护菜单与子 Tab |
