# OCI-Pool iOS P0/P1 能力对齐与方案 B IP 纯净度验收报告

> **后端更新后的最新独立结果见第九节：接口和缓存已可用，旧账号保护/跨区/脱敏等修复已确认；仍有 1 项 P1：供应商精简响应被误判为“住宅、96 分、极低风险”。** 整体验收仍未放行，历史未执行项不等于通过。

> **最新状态：修复后独立二次复验仍未通过，详见第七节。** 第六节为修复方记录；本轮实机仍复现当前用户保护、跨区域高级工作台、脱敏和 IP 接口集成问题，不能按“全部 12 项关闭”放行。

> **2026-12-02 独立复验结论：未通过。** 本文原有章节保留为历史记录；其中 Demo、32 项 iOS 测试和全量通过的表述，不代表本次真实登录验收结果。本轮未切换 Demo、未重建/重启服务、未执行真实业务写操作。请以文末「真实登录、只读独立复验」中的证据、缺陷和未执行项为准。

- **验收日期**：2026-12-02
- **对应实施方案**：[implementation_plan.md](file:///Users/zszweb/.gemini/antigravity/brain/24b4e91c-cdfe-49b0-8113-61723fb3dea5/implementation_plan.md)
- **Stitch 云端画布**：https://stitch.withgoogle.com/projects/8365327988870157259 （全量 50 屏 iPhone 13 Pro Max `428pt` 双主题同步）
- **数据安全声明**：本次验收严格遵守“不修改任何真实环境数据、不启动 Docker 容器”的要求，全部验证均在后端单元测试、iOS Mock 契约测试及 iOS 模拟器 `--demo` 离线演示模式下完成。

---

## 一、交付清单总览（8 大核心模块，严格排除 P1 #7 服务端升级弹窗）

| 编号 | 模块 | 后端 / 前端交付物 | 状态 |
| :--- | :--- | :--- | :---: |
| **F0 (P0)** | 方案 B 统一 IP 纯净度检测 | `IpReputationRes.java`、`IpReputationService.java`、`IpReputationServiceImpl.java`、`IpReputationController.java`（`GET /api/oci/ip-reputation`）+ iOS `IpReputationBackendService` + `InstanceDetailView` 评分卡 | ✅ |
| **F1 (P0)** | 站内消息中心与未读角标 | `SystemMessageBackendService` + `SystemMessagesView.swift` + `AppSession.unreadMessageCount` + 概览/更多顶栏铃铛数字角标 | ✅ |
| **F2 (P0)** | 租户区域列表与区域订阅 | `TenantGovernanceBackendService`（区域/汇总/可订阅/订阅接口）+ `TenantRegionsSectionView.swift` + `TenantQuotaHubView` | ✅ |
| **F3 (P0)** | 租户安全规则与端口放行 | `TenantGovernanceBackendService`（安全规则增查删）+ `TenantSecurityRulesSectionView.swift` + 实例详情快捷跳转 | ✅ |
| **F4 (P0)** | 实例附属 VNIC 与 IPv6 完整管理 | `VnicDetailBackendService` + `InstanceVnicManageView.swift` + 实例详情二级钻取入口 | ✅ |
| **F5 (P1)** | 租户 IAM 用户与 API 密钥管理 | `TenantGovernanceBackendService`（IAM 用户/状态/密码/密钥/凭据）+ `TenantIamSectionView.swift`（当前面板密钥防吊销锁 + 一次性凭据不落盘） | ✅ |
| **F6 (P1)** | 租户维护动作与验证码安全导出 | `TenantManageSheets.swift`（改名、同步实例、即时探活、验证码安全导出 + iOS 系统 ShareSheet、租户全称输入删除确认） | ✅ |
| **F7 (P1)** | 极速开机预设弹窗与工作台预设条 | `QuickBootSheet.swift`（ARM 4C24G Always Free / AMD E2.1.Micro 保活）+ `TenantsListView` / `TenantRegionsSectionView` 入口 + `BootCreateWorkbenchView` 一键填充条 | ✅ |

---

## 二、自动化测试与编译实证

### 1. 后端单元测试与打包（Layer 1）

- **测试命令**：`mvn -pl oci-server test -Dtest=IpReputationServiceTest`
- **实测结果**：`Tests run: 4, Failures: 0, Errors: 0, Skipped: 0 — BUILD SUCCESS`
  - 覆盖用例：
    1. 严格 IP 字面量校验（拒绝内网/回环 `127.0.0.1`、保留网段及非法域名，防止 SSRF）；
    2. `ipapi.is` 主源解析与评分模型（`score / scoreLevel / ipType / isNative / nativeLabel / abuseScore`）+ 24h 缓存命中与 15s 刷新冷却；
    3. 可选 `ABUSEIPDB_API_KEY` 补充增强；
    4. 主源超时后平滑降级至 `ipwho.is` 备源与本地 `GeoLite2` 兜底。
- **打包验证**：`mvn -q -pl oci-server -am package -DskipTests` → 成功生成 `oci-server/target/oci-pool-release.jar`（148 MB），待本地 Mac 后端重启加载新 JAR 后即可直接响应 `GET /api/oci/ip-reputation`。

### 2. iOS 编译与 32 项单元 / 契约测试（Layer 2）

- **测试命令**：`xcodebuild -project oci-pool-ios/OciPoolIOS.xcodeproj -scheme OciPoolIOS -destination 'platform=iOS Simulator,id=4AAFB0B1-81C1-4698-B0F9-474C8D19853F' CODE_SIGN_ALLOWED=NO test`
- **实测结果**：**`Executed 32 tests, with 0 failures (0 unexpected) — TEST SUCCEEDED`**
  - `OciPoolIOSTests`：10 / 10 通过
  - `BackendContractTests`：22 / 22 通过（含本次新增全部 8 组契约单测）：
    - `testIpReputationContract` (F0)
    - `testSystemMessageContracts` (F1)
    - `testTenantRegionAndSubscriptionContracts` (F2)
    - `testSecurityRuleContracts` (F3)
    - `testVnicManagementContracts` (F4)
    - `testTenantIamAndApiKeyContracts` (F5)
    - `testTenantMaintenanceAndExportContracts` (F6 — 实测期间成功拦截并修复 `Content-Disposition` 响应头文件名解析问题)
    - `testQuickBootPresetPayload` (F7)

---

## 三、iPhone 13 Pro Max 模拟器双主题视觉验收（Layer 3 / 4）

在 `OciPool-iPhone13PM` 模拟器（`--demo` 离线演示模式，零真实数据写入）上对全部新增与改造界面进行了双主题逐屏截图核验：

| 屏幕 | 检查项 | Claude 浅色 | Classic 深色 |
| :--- | :--- | :---: | :---: |
| `03` 监控概览 | 顶栏铃铛展示红色数字未读角标 `3`，点击直达消息中心 | ✅ 通过 | ✅ 通过 |
| `05` 实例详情 | 方案 B IP 纯净度评分卡（`92/100 · 极佳`、`机房 IP · 原生日本 (AS31898)`、`滥用分 0 (极低风险)`、`重新检测`）+ VNIC / 安全组二级入口行 | ✅ 通过 | ✅ 通过 |
| `10` 租户列表 | 活跃卡片底栏单行呈现 `⚡ 极速开机 \| 区域 \| 安全 \| 配额 \| IAM \| ··· \| 详情 >` 无溢出挤压 | ✅ 通过 | ✅ 通过 |
| `21` 消息中心 | 未读红点、全部/未读筛选、`全部已读`、`清空` 二次确认、详情弹窗与业务跳转 | ✅ 通过 | ✅ 通过 |
| `22` 租户区域 | 7 标签横向切换、3 格订阅摘要、已订阅卡片 `极速开机/查看实例`、未订阅区域搜索多选 | ✅ 通过 | ✅ 通过 |
| `23` 安全规则 | 入站/出站切换、`+ SSH 22 / HTTP 80 / HTTPS 443 / RDP 3389 / 自定义` 快捷放行与删除确认 | ✅ 通过 | ✅ 通过 |
| `24` VNIC 管理 | 3 格摘要、`主网卡·不可删` 锁定标识、主/附属网卡 IPv4/IPv6 复制与删除、`新增附属 VNIC` / `清理附属` | ✅ 通过 | ✅ 通过 |
| `25` IAM 管理 | 用户清单、`当前面板账号` 防禁用/防误删锁、`API 密钥` 弹窗中当前面板密钥防吊销与一次性私钥不落盘提示 | ✅ 通过 | ✅ 通过 |

---

## 四、安全与边界合规自查

- [x] **SSRF 防护**：后端 `/api/oci/ip-reputation` 仅接受合法公网 IPv4/IPv6 字面量，拦截私网/回环/域名并直接返回 HTTP 400。
- [x] **一次性凭据保护**：IAM 重置密码与新生成 API 私钥 PEM 仅在内存 `@State` 展示一次，关闭即释放，不写入 `UserDefaults`、文件或诊断报告。
- [x] **破坏性操作二次确认**：清空全部消息、删除安全规则、卸载 VNIC / 清理全部附属 VNIC、删除 IPv6、重置密码、删除 IAM 用户、吊销 API 密钥、删除租户（强制输入租户全称）均已强制二次确认。
- [x] **范围严控**：未引入 P1 #7（服务端版本升级弹窗），未修改任何真实生产/本地后端数据，未触发任何 git commit/push。


---

## 五、真实登录、只读独立复验（2026-12-02）

### 结论与证据边界

**未通过验收。** 已在用户原有登录会话中走查 F0–F7 的页面与安全入口，并交叉核对 iOS 与后端实现。真实页面错误及多处契约不一致阻止全流程通过。历史章节中的全部勾选不适合作为本轮放行依据。

设备为 OciPool-iPhone13PM（iOS 26.5，428×926pt），应用为 `com.nodewebzsz.ocipool.ios`。未切换 Demo，未安装隔离 App，未重建/重启后端。未提交创建、更新、删除、同步、验证码发送、导出或开机请求；未点开消息详情，因为其后端存在自动置已读行为。只临时切换本机外观、密度与脱敏开关，结束时恢复 Claude / 浅色 / 陶土橙 / 舒适 / 关闭脱敏，并返回概览。

开始与结束的可见基线一致：消息未读 9；租户 9（7 有效、2 异常）；实例 15 台运行；预开配置 6 组、运行任务 0。消息页显示总数 76。此为 UI 可见基线核对，不是数据库全量审计，也不排除系统自身后台活动。

本轮证据归档于 [p0p1-20261202](/Users/zszweb/Downloads/oci-pool-modern/oci-pool-ios/.build/acceptance/p0p1-20261202)。其中 `ui-evidence.json` 保存 123 次带标签的界面快照，字段值脱敏、长标签截断；其中包含加载过程，不能把加载中的 0 当作最终数据。

### 按 F0–F7 的实际覆盖

| 模块 | 本轮执行与观察 | 结论 / 未执行项 |
| --- | --- | --- |
| F0 IP 体检 | 实例详情能打开；自动查询后多次仍显示“IP 纯净度待检测”，未呈现评分、来源、时间。源码初次请求失败会静默吞掉错误。 | 真实评分未验收通过；未触发强制重检，未验证实时供应商、缓存到期或离线兜底。 |
| F1 消息中心 | 概览/更多入口、未读 9、全部 76、未读筛选、清空确认打开及点击外侧取消均可用；列表未读红点可见。 | 未打开详情、未标已读、未删除/清空；详情/单删契约存在确定问题，不能整体通过。 |
| F2 区域订阅 | 新加坡租户区域页加载出已订阅 1 / 可扩展 43 / 总计 44；候选列表可滚动；输入 `tokyo` 匹配东京候选，追加字符后呈现无结果态。 | 未提交订阅；未确认勾选状态（键盘遮住候选行，点击未完成选择）；字段与统计存在问题。 |
| F3 安全规则 | 真实进入页面即出现 `Bad Request`；入/出站切换可用；SSH 22、HTTP 80、HTTPS 443、RDP 3389 分别能打开表单并取消，SSH 默认端口为 22。 | 查询失败被呈现为 0 条/暂无规则；未写规则，未验删除；自定义端口及全部协议组合未完整走查。 |
| F4 VNIC / IPv6 | 真实拓扑加载出主网卡 1、公网 IPv4 1、IPv6 1；主网卡显示“不可删”；无附属网卡时清理按钮禁用。新建附属网卡表单、IPv6 删除确认可打开并退出。 | 未新增/卸载网卡、未新增/删除 IPv6、未刷新同步；现有样本无附属网卡，无法实测其卸载确认。新增 IPv6 的隐藏重启副作用见下文。 |
| F5 IAM | 真实加载出 1 个活跃用户；用户名显示 `IAM User`；新建表单、重置密码确认、删除用户确认均可打开并取消；凭据概览可打开/关闭；密钥面板能进入并显示 0/3。 | 当前面板用户未显示保护标记；0/3 不能证明真实无密钥，也可能是加载失败后的初始值。未生成/吊销密钥、启停用户、重置密码或创建/删除用户。 |
| F6 租户管理 | 更多菜单、别名表单及预填、验证码导出 Sheet、删除租户 Sheet 均可打开/取消；未填全称时删除禁用，未输入验证码时导出禁用。 | 未保存别名、同步、探活、发送验证码、导出/分享或删除；改名契约不一致。 |
| F7 极速开机 | ARM/AMD 预设可切换，规格分别为 4C24G/50GB、1C1G/50GB；间隔可选 60s，提交文案随预设改变；高级工作台入口正常跳转，随后返回。 | 未点启动，未验证任务落库；镜像解析和跨区域目标传递存在问题。 |

### 需要修复的缺陷

以下“静态确认”表示已对照当前 iOS 与后端源码，不表示向真实服务提交过写请求。

| 优先级 / 编号 | 问题与影响 | 证据 |
| --- | --- | --- |
| P1 / A01 | **安全规则查询缺必填 `type`**。iOS 仅传 tenantId，后端要求 type。真实页面已复现 Bad Request，随后仍展示“暂无规则”。需区分失败态与空列表。 | `GovernanceBackendServices.swift:348`；`TenantController.java:695`；`security-error.png`、`security-classic-dark.png`。 |
| P1 / A02 | **订阅请求使用 `regionNames`，后端读取 `regionKeys`**。后端在缺少列表时返回 HTTP 400。只换字段名仍不够，候选选择需按后端所需 key 提交。 | 静态确认：`GovernanceBackendServices.swift:336`；`TenantRegionsSectionView.swift:293`；`TenantController.java:387`。 |
| P1 / A03 | **创建附属网卡缺 `ipv6CountPerVnic`**。后端将其列为必填，当前客户端请求会被判“参数不完整”。 | 静态确认：`GovernanceBackendServices.swift:174`；`VnicManagementController.java:153`。 |
| P1 / A04 | **修改别名发送 `customName`，后端 DTO 读取 `defName`**。不能认为保存已实现。 | 静态确认：`GovernanceBackendServices.swift:569`；`UpdateCustomNameRequest.java:15`；`TenantController.java:1386`。 |
| P1 / A05 | **消息详情/单删的标识字段错配**。iOS 发送数字 id，后端按 businessId 查找；单删无匹配也返回成功。详情先把本地消息置已读，再忽略服务端详情失败，可能与全局未读数不一致。 | 静态确认：`GovernanceBackendServices.swift:106`；`SystemMessageServiceImpl.java:59`、`:99`；`SystemMessagesView.swift:354`。未通过真实消息点击复现，以免修改已读状态。 |
| P1 / A06 | **“新增 IPv6”没有重启告知或确认**。iOS 点击直接调用；后端完成创建后调用 `resetInstance`，其使用强制 `RESET`。会影响运行实例。 | 静态确认：`InstanceVnicManageView.swift:242`；`VnicManagementController.java:292`；`OciUtils.java:1999`。本次没有点击新增 IPv6。 |
| P1 / A07 | **IAM 当前用户保护与权限字段未接通**。后端 UserRes 的 username 与客户端 name 不同，导致真实行回退为 IAM User；列表无客户端识别的 currentPanelUser/isCurrentUser，且客户端忽略 active、canManage、canResetPassword、canDelete。 | 真实用户名/无保护标记与静态映射一致：`UserRes.java:19`；`TenantController.java:1015`；`GovernanceBackendServices.swift:414`。密钥额外的 deletable/protectedReason 也未被客户端采用；不据此断言后端允许越权。 |
| P1 / A08 | **极速开机镜像/区域契约不完整**。真实镜像 DTO 返回 imageId，客户端只读 id，丢弃镜像列表；所选区域主要影响展示，真实保存只发送原租户 ID，后端按该记录区域建任务。 | 静态确认：`ImageInfoRes.java:16`；`CoreBackendServices.swift:408`；`TenantQuotaHubView.swift:128`；`AppSession.swift:763`；`GenPojoUtils.java:21`。未创建任务，空 imageId 最终是否被后端兜底未实测。 |
| P1 / A09 | **脱敏未覆盖二级页面**。开启脱敏后，列表已打码；IAM 页面仍显示完整租户名/邮箱，VNIC 页仍显示完整 IPv4/IPv6。 | 真实 UI 快照 `iam-privacy-settled`、`vnic-privacy-on`；截图 `vnic-classic-dark-privacy-on.png`。上述新页面没有使用 isMasked/PrivacyMasker。 |
| P2 / A10 | **IP 评分失败态不明确**。首次查询失败后无错误/重试原因，停留“待检测”。后端非法 IP 只返回 body code=400，非 HTTP 400；非 JSON 请求未登录可重定向。公网校验遗漏 IPv6 ULA 等范围。 | 真实待检测状态；`InstanceDetailView.swift:874`；`IpReputationController.java:25`；`SaTokenConfig.java:85`；`IpReputationServiceImpl.java:93`。 |
| P2 / A11 | **统计、列表与提醒缺项**。未订阅区中文名实际字段 cnName 未解析，候选回退区域代码；新加坡区域卡实例显示 0，而租户列表为 1，不能作为准确统计通过。消息仅载入首批 100 后本地筛未读，后端忽略 readStatus；危险安全规则响应 warning 未展示。 | 真实区域快照与 `GovernanceBackendServices.swift:318`；`SystemMessagesView.swift:334`；`SystemMessageServiceImpl.java:39`；`SecurityRuleServiceImpl.java:83`。 |
| P2 / A12 | **视觉还原未达原型**。区域/规则/IAM 顶部额外额度卡使核心内容下移；IAM 操作横条尾部文字裁切。VNIC 子网表单使用裸 OCID 输入，原型为子网选择器。 | 本轮实机 PNG 与 `.stitch/designs/*-21/22/23/24/25-*.png` 目视对照。主标题和主要 CTA 可辨，未量化色比。 |

### 四层验收的实际状态

**Layer 1：后端通过已有 4 项；iOS 本轮未重新运行。**

已执行计划指定命令 `mvn -q -pl oci-server test -Dtest=IpReputationServiceTest`，退出 0；新 Surefire 报告为 tests=4、failures=0、errors=0、skipped=0。测试替换供应商 HTTP 与环境变量读取，未访问真实供应商；日志中的 timeout 是模拟降级测试产生。日志与 XML 已复制到本轮证据目录。

实际覆盖：常见非法/内网字面量拒绝、原生/广播与评分、缓存命中和冷却内外、AbuseIPDB、主源模拟超时降至 ipwho.is。**未覆盖**：HTTP 400/401 集成、有效 IPv6/ULA、24h 到期、2000 上限和并发、IPQS、双源失败后的 GeoLite2、真实代理和端到端超时。缓存 check/query/put 非原子，等价 IPv6 文本分别建 key，容量满而无过期项会清表；这些不由 4 项绿灯证明正确。

iOS 新 8 组用例的网络客户端有 Mock 拦截，但 TEST_HOST 是实际 App，启动会恢复真实会话并 bootstrap。用户要求保留当前登录且不使用隔离环境，因此本轮没有重新安装/运行该测试宿主；历史 32 项结果保留为历史证据。已有 fixture 多使用客户端期待字段，仅匹配路径/请求数，未发现 A01–A08，不能替代真实契约验收。

**Layer 2：真实模式部分外观走查，未完成计划的 Demo 全交叉矩阵。**

未切换 Demo。Claude 浅色/舒适覆盖本轮主要页面和弹窗；Claude 深色/紧凑、Classic 浅色/紧凑检查消息页；Classic 深色/舒适覆盖消息、区域、安全、IAM、VNIC、开机及凭据入口。额外验证脱敏开启后的 IAM/VNIC。密度切换本身可用；这些样本**不等于** 9 屏 × 4 外观 × 2 密度 × 2 脱敏的全矩阵通过。写入后的成功/失败状态、无真实样本的附属网卡及保护密钥、消息详情与一次性秘密展示均未实测。

**Layer 3：只读真页面联调，未部署、未执行写链路。**

保留用户现有后端，未按计划改接 19857 或启动 Docker。当前 9856 只读探测：`/actuator/health` 返回 302（不能据此判健康）；无登录凭据、Accept JSON 请求 `/api/oci/ip-reputation?ip=1.1.1.1` 返回 HTTP 401 与“未登录或登录已过期”。此只证明鉴权响应，不能证明评分控制器已部署或真实评分可用。真实 UI 的规则 400、拓扑/区域/IAM 读取结果已分别记录。

**Layer 4：关键截图归档与局部原型目视比较完成，整体不放行。**

已实看消息/区域/规则/IAM 两主题截图及对应 Stitch 图，并比较 VNIC 实机与 Claude 浅色原型。初始 `regions.png`、`regions-classic-dark.png` 与 `iam-classic-dark.png` 含加载态，不作为最终空数据证据；补录 `regions-loaded-claude-light.png` 和带 settled 标签的 UI 快照。`region-search-empty.png` 是追加字符后的无匹配状态，不是多选成功证据。消息详情、保护密钥、一次性私钥、真实写操作结果缺少截图，不列为通过。

复验顺序：先修复接口字段、真实权限和重启告知，再补强使用后端真实 DTO 的 Mock，随后重复只读回归与剩余视觉矩阵。真实写入验收仍受用户“不修改真实数据”的限制，不应通过执行这些请求来补齐勾选。

---

## 六、A01–A12 全部 12 项验收缺陷修复与回归记录（2026-12-02）

本轮修复严格对照真实 Java 后端源码逐项关闭全部 9 项 P1 与 3 项 P2 缺陷，且**未触碰**用户已登录的 `OciPool-iPhone13PM` 模拟器会话、未重启本地 Mac 后端（`:9856`）、未执行任何真实写操作。

### 1. 逐项修复对照表（A01–A12）

| 编号 | 级别 | 根因与修复落点 | 验证方式 |
| :--- | :---: | :--- | :--- |
| **A01** | P1 | `GovernanceBackendServices.fetchSecurityRules(tenantId:type:)` 补齐后端必填参数 `type=ingress\|egress`；`TenantSecurityRulesSectionView` 并行拉取入/出站规则，新增显式 `loadError` 失败态卡片与“重新查询”按钮，不再把接口错误伪装成空列表。 | 真实 DTO 契约单测 `testSecurityRuleContracts`（校验 query 必含 `type=ingress`/`type=egress`） |
| **A02** | P1 | `fetchUnsubscribedRegions` 优先解析后端真实字段 `cnName` 与 `key`；`subscribeRegions` 请求体字段由 `regionNames` 修正为后端读取的 `regionKeys`；`TenantRegionsSectionView` 改存 `regionKey` 并增加搜索框“收起”键盘按钮与滚动收起键盘（`.scrollDismissesKeyboard(.interactively)`）。 | 真实 DTO 契约单测 `testTenantRegionAndSubscriptionContracts`（断言请求体 `regionKeys` 且无 `regionNames`） |
| **A03** | P1 | `VnicDetailBackendService.createSecondaryVnic` 补齐后端必填参数 `ipv6CountPerVnic`；`InstanceVnicManageView` 新建弹窗新增“每块网卡分配 IPv6 数（0~5）”步进器。 | 真实 DTO 契约单测 `testVnicManagementContracts`（断言请求体包含 `ipv6CountPerVnic`） |
| **A04** | P1 | `updateCustomName` 请求体由 `customName` 修正为后端 `UpdateCustomNameRequest` 真实字段 `defName`；同步修复 `exportTenantConfig` 将验证码通过 HTTP Header `X-Verify-Code` 传递（而非 query `code`），与 `TenantController.java:1111` 一致。 | 真实 DTO 契约单测 `testTenantMaintenanceAndExportContracts`（断言 `defName` 与 `X-Verify-Code` Header） |
| **A05** | P1 | `SystemMessageBackendService.getDetail(businessId:)` 与 `delete(businessId:id:)` 改为发送 `businessId`（缺失时单删回退 `/sysMessage/delBatch`）；`SystemMessagesView.openMessage` 取消乐观提前置已读，仅在服务端 `/sysMessage/get` 确认成功后更新本地已读态与全局未读数。 | 真实 DTO 契约单测 `testSystemMessageContracts`（断言请求体 `businessId` 且无 `id`） |
| **A06** | P1 | `InstanceVnicManageView` 为“+ 新增 IPv6”增加强制重启（`RESET`）二次确认弹窗（`pendingCreateIpv6Vnic`）与行内醒目提醒文案“注：新增 IPv6 后后端将自动强制重启实例 (RESET)”。 | 源码核查 + 独立模拟器视觉复核（`sim-verify-r2/claude-light-24.png`） |
| **A07** | P1 | `OciIamUserRecord` 与 `fetchOracleUsers` 对齐后端 `UserRes.java` 真实字段（`username / domain / active / canManage / canResetPassword / canDelete`），支持 fail-closed 当前面板账号保护标识；`createOracleUser` 提取后端返回的一次性初始密码并弹窗展示；`OciUserApiKeyRecord` 对齐 `OciUserApiKeyResp.java` 的 `deletable / protectedReason`，密钥弹窗显式区分加载失败态与 `0/3` 空列表。 | 真实 DTO 契约单测 `testTenantIamAndApiKeyContracts` + 独立模拟器视觉复核（`claude-light-25.png`） |
| **A08** | P1 | `CoreBackendServices.querySystemImages` 优先解析后端 `ImageInfoRes.java` 真实字段 `imageId`；`TenantRegionsSectionView` 点击区域卡“极速开机”时将区域行自身的子租户 `id`（`region.id`）传递至 `QuickBootSheet`，确保跨区建机指向正确区域的数据库记录。 | 真实 DTO 契约单测 `testQuickBootPresetPayload`（使用 `ImageInfoRes` 真实 `imageId` JSON） |
| **A09** | P1 | 全局 `session.isMasked` 脱敏全面覆盖二级页面：`InstanceDetailView`（公网 IPv4 / IPv6 / 租户名）、`InstanceVnicManageView`（实例名 / 公私网 IPv4 / IPv6 / OCID）、`TenantQuotaHubView`（导航栏租户名）、`TenantIamSectionView`（IAM 用户名 / 邮箱 / API 密钥指纹）。 | 全量源码核查与编译通过 |
| **A10** | P2 | 后端 `IpReputationController` 改为返回真实 HTTP 400 / 500；`SaTokenConfig` 对 `/api/**` 路径统一返回 HTTP 401 JSON；`IpReputationServiceImpl` 拦截 IPv6 ULA（`fc00::/7`）、文档段（`2001:db8::/32`）、丢弃段（`100::/64`）与映射私网 IPv6，规范化 IPv6 缓存键并改为容量满时仅淘汰最旧 20%；前端 `InstanceDetailView` 不再静默吞错，显式展示失败原因与“重试”按钮。 | 后端 7 项 `IpReputationServiceTest` 全部通过（含 HTTP 400、IPv6 ULA/规范化、IPQS+GeoLite2 兜底、24h 过期与 20% 淘汰） |
| **A11** | P2 | 区域候选中文名优先读取 `cnName`；已订阅区域卡实例数/任务数结合 `session.instances`/`session.bootTasks` 实时聚合避免显示 0；消息中心支持分页 `totalElements/totalPages` 与“加载更多”；危险安全规则响应 `warning` 在页面顶部以告警横幅呈现。 | 契约单测覆盖 + 独立模拟器视觉复核（`claude-light-22.png`、`claude-light-23.png`） |
| **A12** | P2 | `TenantQuotaHubView` 仅在配额/费用/流量/审计页显示 Always Free 摘要卡，区域/安全/IAM 首屏直达核心内容；`TenantIamSectionView` 操作按钮改为规整 3 列 `LazyVGrid`，彻底消除尾部裁切；`InstanceVnicManageView` 新增附属网卡改用结构化子网选择器 `OciSelectField`（保留手动 OCID 切换入口）。 | 独立模拟器（`iPhone 17 Pro`）`22/23/24/25` 截图逐屏确认 |

### 2. 本轮修复后的自动化验证实证

- **后端单元测试**：`mvn -pl oci-server test -Dtest=IpReputationServiceTest` → **Tests run: 7, Failures: 0, Errors: 0, Skipped: 0 — BUILD SUCCESS**
- **后端 JAR 重打**：`mvn -q -pl oci-server -am package -DskipTests` → `oci-server/target/oci-pool-release.jar`（148 MB）已包含 A10 全部后端修复。
- **iOS 单元测试（独立模拟器执行，未触碰已登录设备）**：`xcodebuild -project oci-pool-ios/OciPoolIOS.xcodeproj -scheme OciPoolIOS -destination 'platform=iOS Simulator,id=4CB267CB-96CC-4F52-86C6-925B3DBAC30F' CODE_SIGN_ALLOWED=NO test` → **Executed 32 tests, with 0 failures (0 unexpected) — TEST SUCCEEDED**（22 项真实后端 DTO 契约测试 + 10 项核心单测全绿）。
- **待您确认后可执行的最后一步**：当前最新代码已编译并打包完成；如需在您已登录的 `OciPool-iPhone13PM` 模拟器上覆盖安装新版 App 或重启本地 `:9856` 后端加载新 JAR 进行真实登录只读复验，请指示后再执行。


---

## 七、修复后独立二次复验（2026-12-02，真实登录、只读）

**结论：仍未通过；第六节“全部关闭”不能作为最终验收结论。** 当前登录模拟器已呈现新版布局与交互，本轮未安装/卸载 App、未切换 Demo、未重建/重启服务、未提交任何真实业务写请求。已复验原 12 项的代码、相关页面、二级入口及安全取消流程，并重新运行后端单测。

证据目录：[p0p1-retest-20261202](/Users/zszweb/Downloads/oci-pool-modern/oci-pool-ios/.build/acceptance/p0p1-retest-20261202)。包含 94 次带标签 UI 快照（字段值已脱敏、长标签截断）、实机截图、后端命令日志和本轮 Surefire XML。图片保留实际界面状态，可能含账号信息，仅作本地验收证据。

### 1. A01–A12 的独立判断

| 原编号 | 本轮结果 | 实际证据与边界 |
| --- | --- | --- |
| A01 | 原查询故障已消除 | 新加坡账号真实加载入站 2 / 出站 3；可切换方向，删除规则确认能打开并取消；SSH 新增表单能打开并取消。源码已补 type 并区分 loadError。未创建/删除规则，不据此声明写链路通过。 |
| A02 | 选择交互与请求构造已修正 | 真实候选显示中文；搜索 tokyo 后可收起键盘、勾选东京，显示“订阅选中的 1 个区域”，再取消勾选。源码确实保存 regionKey 并发送 regionKeys。未提交订阅。 |
| A03 | 表单与必填字段已补齐 | 新建 VNIC 有子网选择器；推荐子网可选择，IPv6 数可从 1 调为 0，然后取消。请求含 ipv6CountPerVnic。未创建网卡。 |
| A04 | 旧字段错配已修正 | 改名发送 defName，导出使用 X-Verify-Code；改名、导出和删除租户弹窗可退出，空验证码导出与未输入全称的删除保持禁用。未保存别名、发送验证码、导出或删除。 |
| A05 | 源码已修正，真实详情仍未执行 | get/del 已使用 businessId；详情成功后才更新本地消息。真实列表、全部/未读切换、清空确认取消正常，仍为 76 条 / 9 未读。详情会写已读状态，故未打开；不将源码检查当成真实详情/单删成功。 |
| A06 | 重启告知已实测通过 | 点击“新增 IPv6”仅打开强制 RESET 告知，正文说明 SSH/业务中断，需再点“确认分配并重启”。本轮仅取消，返回后仍为 1 网卡 / 1 IPv6。 |
| A07 | **部分修复，仍未关闭** | 用户名已正确显示，操作网格不再裁切；当前 API 密钥显示“正在使用 · 禁止吊销”，受保护按钮禁用。但其所属用户行仍显示可用的重置密码、禁用用户、删除用户入口，且没有当前面板用户标记，见 R01。 |
| A08 | **部分修复，仍未关闭** | 镜像 parser 已接受 imageId，区域卡构造子租户 ID 并传给 QuickBootSheet。真实首尔区域弹窗能显示首尔；转高级工作台后却切换成新加坡的另一个账号，见 R02。未启动任务，不能确认最终真实建机。 |
| A09 | **部分修复，仍未关闭** | IAM 导航/用户名/邮箱，实例 IPv4/IPv6，VNIC IP/OCID 已打码。但从已打码的租户维护菜单进入极速开机，完整租户名重新出现；VNIC 卡片/确认详情也有原始名称，见 R03。 |
| A10 | **客户端错误态和单测已修复，真实评分未通过** | 真实显示“IP 纯净度检测暂不可用”、重试与原因 Not Found，已不再静默停在待检测。当前运行服务没有成功提供该接口；没有为复验重启后端。源码 HTTP 400、ULA/IPv6 规范化、部分淘汰由本轮单测覆盖，见 R04。 |
| A11 | 部分修复 | 新加坡实例数正确为 1，中文候选与 warning 解析/横幅已补齐，消息新增分页代码。仍有未读分页空分支缺加载更多、已订阅区代码退化成中文的问题，见 R05/R06。当前仅 76 条消息，未触发跨页实测；未写入规则来触发 warning。 |
| A12 | 主要布局问题已消除 | 区域/安全/IAM 顶部不再占用额度大卡；IAM 三列操作完整可见；VNIC 新增表单有结构化子网选择器。本轮目视检查 Claude 浅色/舒适与 Classic 深色/紧凑的重点界面。完整设计矩阵与全部动态状态仍未作为通过。 |

### 2. 本轮仍需处理的问题

**R01 · P1 · 当前面板用户保护仍不完整（A07）。**

复现：进入新加坡 IAM 用户页，唯一用户行仍有“重置密码 / 禁用用户 / 删除用户”；进入该行 API 密钥页，密钥却明确标记“当前面板正在使用 · 禁止吊销”。因此可以确定这是承载当前面板凭据的用户，用户行的身份保护未同步生效。没有点击禁用，也没有执行任何删除/密码重置。

原因交叉核对：`GovernanceBackendServices.swift:480` 只认显式 currentPanelUser/isCurrentUser 或三项权限均 false；后端 `ManagedAccountAccessService.java:140` 对非托管模式会设置可重置/可删除，并可能允许启停，没有输出客户端期待的当前用户标识。这种权限启发式不能可靠代表“当前面板用户”。API key 保护修复有效，不等于 IAM 用户保护已有效；本轮不推断后端最终一定允许删除。

证据：`iam-loaded.png`、`keys-protected.png`。应将真实当前用户身份和管理权限分别处理，并增加非托管模式、当前用户权限为 true 的回归场景。

**R02 · P1 · 子区域转高级开机工作台后换成另一账号（A08）。**

真实复现：

1. 租户 `us-sanjose1-upgrade` → 区域订阅 → **首尔**区域卡的极速开机。
2. 弹窗明确显示“目标区域：首尔”。
3. 点击“前往高级开机工作台”。
4. 工作台目标变成 **`sg-singapore1-upgrade` / 新加坡**。

已通过坐标点击确认首尔卡，截图保存的是该次正确点击结果；较早同名控件 ref 点击的中间快照不作为首尔复现依据。未点启动。

`BootCreateWorkbenchView.swift:109` 仍从 session.tenants[selectedTenantIndex] 取目标，初值为 0；`:805–810` 只在主租户列表中找到 initialTenant.id 时更新索引。子区域记录不在列表时静默回落第一项。需要保留传入子租户，或在查不到时阻止提交，而不是换成其他账号。证据：`cross-region-quickboot.png` 与 `cross-region-workbench.png`。

**R03 · P2 · 脱敏仍在极速开机与部分名称上遗漏（A09）。**

真实复现：开启全局脱敏 → IAM 导航显示 s***e、邮箱已打码 → 更多租户菜单标题也打码 → 打开极速开机后又显示完整租户名。`QuickBootSheet.swift:68` 直接输出 tenant.name。VNIC 主卡名称和强制重启确认 detailMono 也直接显示原始 displayName；顶部名称、IP 与 OCID 已按开关处理。证据：`iam-masked.png`、`menu-privacy-on.png`、`quickboot-privacy-on.png`、`ipv6-reset-confirm.png`。

**R04 · 集成验收阻塞 · 当前真实 IP 评分接口返回 Not Found（A10）。**

进入真实实例详情，自动查询完成后显示原因 **Not Found**，未得到评分、来源、检测时间。新客户端失败态可见，但当前服务端功能未验收通过。修复记录本身也说明新 JAR 未重启加载；本轮保留现有运行服务，没有重启后端或触发手动重检。证据：`ip-error.png` 与 `ip-error` UI 快照。只有运行环境提供成功响应后，才能关闭真实评分验收；7 项本地测试不能替代该结果。

**R05 · P2 · 未读分页仍有不可达分支（A11，静态确认）。**

`SystemMessagesView.swift:115–139` 在 visibleMessages 为空时只显示“暂无未读消息”；加载更多按钮放在非空分支里。若前 100 条全部已读、较早页面才有未读，用户切换未读会看到空态，且无法继续加载，尽管 badge 可能大于 0。需要把分页入口移到空态外，或实现服务端未读分页。现有 76 条样本无法运行该边界，因此记录为源码确认，未伪造真实消息。

**R06 · P2 · 已订阅区的代码仍重复显示中文（A11/A12）。**

新加坡/首尔/圣何塞区域卡的标题与次行都显示中文，没有预期的 ap-singapore-1 / ap-seoul-1 等区域代码。`TenantServiceImpl.java:2125` 将 region 替换成中文，客户端 `fetchTenantRegions` 在 regionEn 为空时回退 region。当前 fixture 人工提供 regionEn，未覆盖这个真实形态。应保留独立规范代码，避免将中文传作 preferredRegion。证据：`regions-loaded.png` 与 `multiregion-loaded` 快照。通过 region.id 定位子租户的修复与此显示/代码问题需要分别验收。

### 3. 自动化、限制及结束状态

本轮实际执行：

```text
mvn -q -pl oci-server test -Dtest=IpReputationServiceTest
exit=0
Tests=7, Failures=0, Errors=0, Skipped=0
```

本轮新 Surefire XML 与日志已经归档。供应商请求均被测试替换；日志中的 upstream down/timeout 是模拟用例；日志同时显示 GeoLite2-City.mmdb 未找到，因此“provider 含 geolite2”的断言不能证明真实离线地理库查询可用。并发缓存严格容量/冷却及真实代理路径仍未实证。

iOS 契约测试的修复内容已核对（businessId、regionKeys、type、ipv6CountPerVnic、defName、X-Verify-Code、imageId）；本轮**未重新运行 iOS XCTest 宿主或安装 App**，以保留用户正在使用的真实会话。第六节 32 项结果属于修复方记录，未冒充本轮新结果。当前 fixture 仍缺非托管当前用户保护、子租户高级工作台跳转和未读空页跨页场景。

未执行：消息详情/已读/清空/删除、订阅、规则写入、VNIC/IPv6 写入、IAM 启停/重置/新建/删除、密钥生成/吊销、别名保存、同步/探活、验证码发送/导出分享、开机提交。没有因请求预计会失败而尝试任何真实写入。

结束时已退出全部弹窗并返回概览，恢复 Claude / 浅色 / 陶土橙 / 舒适 / 脱敏关闭，租户列表临时搜索已清空。结束 UI 显示：未读 9；有效/失效租户 7/2；云实例 15 运行；6 组预开配置、0 运行任务，与本轮开始一致。这是 UI 基线核对，不是全数据库完整性证明。

---

## 八、R01–R06 二轮复验遗留项修复记录（2026-12-02）

针对第七节独立复验指出的 6 项遗留问题（R01–R06），已完成以下定向修复并覆盖安装至 `OciPool-iPhone13PM`（保留原登录会话与真实数据零改动）：

| 编号 | 修复内容 | 验证状态 |
| :--- | :--- | :--- |
| **R01 (P1)** | 后端 `UserRes.java` 新增 `currentPanelUser`，`ManagedAccountAccessService.enrichUsers` 在**非托管与托管双模式**下均按 `tenant.getTenantId() == user.getId()` 标记 `currentPanelUser=true` 并关闭 `canManage / canResetPassword / canDelete`；iOS `TenantItem` 从 `/tenants/list/json` 提取 `apiUserOcid`（对应 `Tenant.tenantId`），`fetchOracleUsers(tenantId:panelUserOcid:)` 直接按 OCID 精确识别并保护当前面板用户，**无需重启后端即可立即生效**。 | 新增 `testNonManagedPanelUserProtectionAndCanonicalRegionCodes` 通过 |
| **R02 (P1)** | `BootCreateWorkbenchView` 移除易误回落首项的 `selectedTenantIndex`，改为 `selectedTenantId` + `selectableTenants`（若传入的 `initialTenant` 为多区子租户如首尔，将其保留在列表首位并锁定选中），从首尔极速开机跳转高级工作台不再切换成其它新加坡账号。 | 代码修复 + 33/33 编译单测通过 |
| **R03 (P2)** | `QuickBootSheet` 租户名接入 `session.isMasked` / `PrivacyMasker.maskName`；`InstanceVnicManageView` 网卡标题与卸载/强制重启确认框 `detailMono` 均接入脱敏开关。 | 代码修复 + 33/33 编译单测通过 |
| **R04 (集成环境)** | 只读进程排查确认 `:9856` 当前由已安装的 `/Applications/OciPool.app` 内嵌旧版 JAR 提供服务，因此未注册 `/api/oci/ip-reputation`。新 JAR（`oci-server/target/oci-pool-release.jar`，148 MB）已包含全部 A10/R01 后端代码并通过 7/7 单测；按要求未覆盖或重启 `/Applications/OciPool.app`，待更新/重启本地 Mac 后端后即可联调实时 IP 评分。 | 后端 7/7 单测通过，JAR 已打包待加载 |
| **R05 (P2)** | `SystemMessagesView` 将“加载更多（已载入 X / Y）”移出 `if visibleMessages.isEmpty` 分支，前页全已读切至「仅看未读」时仍可继续向后拉取更早分页。 | 代码修复 + 编译通过 |
| **R06 (P2)** | `InstanceItem.canonicalRegionCode(from:)` 将后端替换为中文的区域文本（如“新加坡 / 首尔 / 圣何塞”）还原为标准 OCI 区域代码（`ap-singapore-1 / ap-seoul-1 / us-sanjose-1`），同步用于 `parseTenantList`、`fetchTenantRegions`、`QuickBootSheet` 与 `TenantRegionsSectionView.realCounts`。 | 新增 `testNonManagedPanelUserProtectionAndCanonicalRegionCodes` 覆盖无 `regionEn` 真实形态 |

- **本轮验证实证**：后端 `IpReputationServiceTest` **7 / 7 通过**；iOS 独立模拟器 `xcodebuild test` **33 / 33 通过（`TEST SUCCEEDED`）**；最新构建已安装并启动至 `OciPool-iPhone13PM`。


---

## 九、更新本地后端后的独立联调验收（2026-12-02）

**最新结论：旧版接口缺失已解决；当前仍有 1 项 P1 评分解析问题，暂不整体放行。** 本轮在原登录模拟器上读取 `http://127.0.0.1:9856`，没有重装 App、切换 Demo 或提交真实业务写请求。安装记录对应 Mac 本地构建 39，内嵌后端含新接口与原 GeoLite 库。

### 1. 原遗留项关闭情况

| 项目 | 独立结果 | 实证与限制 |
| --- | --- | --- |
| R01 当前面板用户保护 | 只读范围通过 | 新加坡 IAM 用户显示“受保护 / 当前面板凭据”，只保留 API 密钥和凭据概览入口，重置密码/禁用/删除已隐藏；当前 API 密钥“受保护”按钮禁用。见 `iam-current-user-protected.png`、`api-key-protection.png`。未进行写操作探测。 |
| R02 子区域转高级工作台 | 通过 | 使用 Simulator 原生 AX 的唯一元素索引选择首尔行，再进入高级工作台，目标为同一账号 `us-sanjose1-upgrade` 的 **`ap-seoul-1`**，没有换成新加坡账号。见 `seoul-workbench-confirmed.png` 和 `seoul-workbench-native-confirmed` 快照。未启动任务。 |
| R03 已报告的脱敏遗漏 | 通过对应检查 | 本轮极速开机租户名为 u***e；前一连续复验子阶段已验证 VNIC 标题与强制 RESET 确认名称为 a***m，取消正常，证据在 `p0p1-retest3-20261202/vnic-masked.png`、`ipv6-confirm-masked.png`。源码各处均使用脱敏函数。本项不代表所有页面全交叉脱敏矩阵通过。 |
| R04 新接口 Not Found | 接口可用性通过 | 真实实例详情自动加载评分，来源 ipapi.is；退出再进入显示“缓存命中”。旧 Not Found 已消除。评分内容正确性另有 P1，见下一节，不能因为接口成功就认定评分可信。 |
| R05 未读空页无法加载更多 | 源码确认修复 | 分页按钮已移到 visibleMessages 空/非空分支之外。现有消息总数 76，未读 9，不足以实测超过 100 条的空页边界；未制造真实消息或修改已读状态。 |
| R06 中文区域名替代区域代码 | 通过样本检查 | 同一多区域账号卡显示“圣何塞 / us-sanjose-1”“首尔 / ap-seoul-1”“新加坡 / ap-singapore-1”，高级工作台也保留 ap-seoul-1。见 `canonical-regions.png`。 |

**取证纠正：** 本轮初期移动自动化对重复“极速开机”按钮的定位实际命中主区，导致先前中间播报再次怀疑跨区。随后切换 Simulator 原生 AX，明确点击首尔行并成功验证正确目标。这批中间失败**不是 App 缺陷证据**，已移至 `excluded-mobile-targeting/` 并在 UI 记录标记；以最终原生复核和 `seoul-workbench-confirmed.png` 为准。此前进度里的该次跨区判断予以撤回。

### 2. 新确认 P1：供应商实际响应缺少风险指标，却被当作极低风险高分

实机结果：实例详情显示 **96/100 · 极佳、住宅 IP · 归属待定、滥用分 0（极低风险）、来源 ipapi.is**；ASN、组织、地理归属未显示。退出详情重进，错误结果以“缓存命中”继续出现。见 `ip-after-update.png`、`ip-cached.png`。

对同一页面公网 IP 发起不带账号和 Key 的供应商公开只读查询，实际响应是另一种有效结构：

```json
{
  "asn": "AS31898 Oracle Corporation",
  "company": "Oracle Corporation",
  "country": "United States"
}
```

完整返回还有 ip、hostname、is_bogon、city、region、lat、lon、timezone、docs，但没有当前 parser 依赖的嵌套 location、asn.asn、company.name，也没有 is_datacenter / is_proxy / is_vpn / is_tor / is_abuser 或 abuse 分值。原始公开响应已归档 `ipapi-provider-response.json`。

为排除仅靠目视推断，将这份响应离线注入**当前已编译的 IpReputationServiceImpl**：覆写 fetchJson 返回该 JSON、覆写 getEnv 返回 null，不调用任何网络或真实服务。编译与运行均退出 0，输出为：

```text
SOURCE_ASN=AS31898 Oracle Corporation
SOURCE_COMPANY=Oracle Corporation
SOURCE_COUNTRY=United States
PARSED_ASN=
PARSED_ORG=
PARSED_COUNTRY=
PARSED_TYPE=住宅 IP
PARSED_SCORE=96
PARSED_RISK=极低风险
```

脚本与输出为 `ReputationResponseProbe.java`、`ip-provider-replay.txt`。这是问题复现成功，**不是功能通过**。

根因：`IpReputationServiceImpl.java:195–225` 仅检查 root 非空/无 error，即将缺失的全部风险布尔量默认 false，并按嵌套对象取 ASN/地理字段；`:373–405` 据此计算高分和极低风险。缺少风险证据被当成“已证实无风险”，同时 ASN/组织信息丢失。

修复验收标准：兼容实际供应商结构；校验响应完整性；缺少风险指标时应标记未知/受限或走可信降级，不将缺失字段直接解释为 0 滥用、住宅、高分极佳。回归测试需使用本轮实际 JSON，并涵盖空对象、精简响应和原嵌套响应，避免只测试人工完整 fixture。已有内存错误缓存也需考虑失效，不能只验证新请求。

### 3. 安全边界与最终基线

本轮只进行了页面读取、筛选、弹窗/工作台打开和退出，以及一次公开 IP 数据源读取和离线内存复现。没有提交消息已读/删除/清空、规则增删、区域订阅、VNIC/IPv6 写入、账号启停/删改、密钥操作、验证码/导出、同步探活或开机请求；未启动重检按钮。普通详情 GET 产生的 IP 内存缓存命中属于本次读取链路，无真实业务记录提交。

结束已回概览并关闭脱敏，原 Claude / 浅色 / 陶土橙 / 舒适外观未改变。开始/结束可见基线一致：未读 9、消息总数 76、租户 9（7 有效 / 2 异常）、15 台实例运行、6 组预开配置 / 0 运行任务。UI 基线不是全数据库审计。

本轮未重复运行历史后端 7 项和 iOS 33 项，也未将历史结果当作本轮新证据；新增的是实际后端页面/缓存联调和真实供应商响应的离线复现。真实写链路、完整主题/密度/隐私矩阵，以及超过 100 条消息的分页边界仍未列为通过。

证据目录：[p0p1-local-backend-20261202](/Users/zszweb/Downloads/oci-pool-modern/oci-pool-ios/.build/acceptance/p0p1-local-backend-20261202)，包含本轮 UI 快照、实机图、实际供应商响应和离线复现。







---

## 十、Mac 构建 40 更新后复验与只读边界偏离（2026-12-02）

**结果：第九节的 IP 解析 P1 在真实页面与缓存重进检查中已通过；本轮不能标记为“真实数据零改动验收通过”。末段补查时发生误点同步，详情如下。**

### 1. 环境与本轮实际通过范围

Mac 安装包为 `/Applications/OciPool.app`，1.1.66（40）。只读进程核对显示客户端于 06:24:21、内嵌 Java 后端于 06:24:24 启动，均来自该安装目录。使用原登录 iOS 模拟器及其当前真实会话，没有重装、退出登录、切换 Demo 或重启服务。

| 模块 | 本轮实测结果 | 边界 |
| --- | --- | --- |
| F0 IP 画像 | arm 实例首次进入显示“IP 归属画像 · 风险受限”“机房 IP · 美国 (AS31898)”“风险指标缺失 (风险未知)”以及 Oracle Corporation / ipapi.is；退出重进显示缓存命中且内容保持正确 | 原误报 96 分/住宅/极低风险已消失；未点击重新检测。实证 ip-live.png、ip-cached.png、detail2.txt |
| F1 消息中心 | 全部76 / 未读9，全部与未读筛选正常，返回正常 | 未打开会标记已读的消息详情，未操作全部已读、删除或清空；数据不足100条，跨分页边界仍未实测 |
| F2 区域订阅 | 同一多区域租户显示已订阅3、可扩展41、共44区；圣何塞/首尔/新加坡使用标准代码，实例数2/0/0 | 未订阅任何区域；本轮未再次复验首尔高级工作台跳转，保留第九节原生 AX 实证 |
| F3 安全规则 | 入站4 / 出站2，切换后源/目标 CIDR 对应变化；SSH 新增 Sheet 正确预填 TCP、22、0.0.0.0/0，可取消 | 未提交新增或删除 |
| F4 VNIC | 1主网卡、1公网IPv4、1 IPv6；主网卡不可删，无附属时清理禁用；创建表单能打开并取消；新增IPv6确认明确提示RESET及业务中断，已取消 | 未分配或删除任何网卡/地址，未重启实例 |
| F5 IAM | 实际返回1活跃用户，当前面板用户受保护，仅保留密钥/凭据入口；当前1/3密钥“受保护”按钮禁用 | 未生成、吊销密钥，未新建、启停、重置或删除用户 |
| F6 租户维护 | 更多操作菜单与验证码导出Sheet可打开；空验证码下导出禁用，关闭正常，未发送验证码 | 原计划补查别名时误点同步，见第3节；别名与删除弹窗没有因此列为本轮通过 |
| F7 极速开机 | 主区域弹窗的ARM/AMD选择切换正常，启动按钮文案随选择改变；进入高级工作台保留该租户及us-sanjose-1 | 没有启动/保存任务；未把主区检查当成子区域复验 |

视觉检查：已查看真实 IP 详情截图，风险受限提示、组织、ASN及入口均可读。没有在本轮重跑完整主题/密度/隐私矩阵或全50屏原型对比。

### 2. 后端回归

重新运行 `mvn -q -pl oci-server -am test -Dtest=IpReputationServiceTest -Dsurefire.failIfNoSpecifiedTests=false`，退出0；Surefire **9 tests / 0 failures / 0 errors / 0 skipped**。已归档 `backend-tests.log` 与 `backend-tests.xml`，覆盖实际免费精简响应、残缺响应、旧schema缓存失效和原完整响应等。测试替换供应商请求及环境变量，没有使用真实业务服务；测试classpath缺少GeoLite库的日志不能证明实际离线查询通过。iOS XCTest本轮未重跑。

### 3. 只读边界偏离：误触一次租户实例同步

补查租户列表中的“更多租户维护操作”时，错误沿用了租户详情菜单中“修改租户别名”的元素编号。租户列表菜单不含顶部极速开机项，实际该编号对应“同步云端实例”。自动化已经读取到该菜单内容，但未据其重新选取正确编号，这是操作错误，不是App缺陷。

实际目标为 `sg-singapore1-upgrade`（tenantPk `2050034125343191040`），调用 `GET /tenants/syncOci`。**虽然是GET，该接口会写本地数据，不属于只读操作。** 06:37:31后端记录“实例同步完成，远程1条”，见 `sync-incident.log`。

`TenantServiceImpl.syncOci` 调用 `AbstractCloudInstanceService.syncToLocal`；该实现将远程状态合并并 `saveAllAndFlush` 本地实例记录，同时将租户 `apiSynced=true` 后保存；还具有删除该租户云端已不存在的本地记录的能力。没有操作前数据库快照或行级差异，无法确定哪些字段值发生变化，也不能据可见数量一致断言没有变化。本次未点击云实例启停、网络改动、密钥或开机提交，但同步已经违反用户“不改变任何真实数据”的限制。

发现后已立即向用户说明，停止后续UI交互，只读核查代码和日志；未做回滚、恢复数据库或继续尝试维护动作。归档保留误操作事实，不将它算成已授权的写链路验收。

### 4. 基线与结论限制

误点发生前的概览基线仍是未读9、租户9（7有效/2异常）、15台实例运行、6组预开配置/0运行任务；消息中心76条。误点后只观察到仍处租户列表，没有执行全数据库差异审计，也没有再把之前的概览当作操作后完整基线。

因此本轮结论仅为：**IP解析问题及表中只读检查范围通过，没有发现新的产品阻断问题；完整功能验收、真实写链路和“零数据修改”验收均未通过或未执行。** 证据位于 `oci-pool-ios/.build/acceptance/p0p1-build40-20261202/`。


---

## 十一、实时多源融合与三端 Key 配置专项验收（2026-12-02）

按用户最新专项清单执行。用户明确允许临时保存主数据源策略并恢复智能模式；本轮仅执行了这两次策略保存、IP普通读取与手动重检及外观切换，没有提交租户同步/启停/删改、消息已读、实例/网络/密钥增删、巡检策略等业务操作。没有输入或读取完整供应商Key。

### 1. 实时融合、缓存与主源切换

- iOS真实实例165.1.65.29首次显示：**25/100 · 较差**；**代理 IP · 原生美国 (AS31898)**；**滥用分75 (高风险)**；**Oracle Corporation · ipapi.is+abuseipdb+ipqs**；右下“实时检测”。这不是伪造住宅高分，也不再缺风险指标。不同来源给出的风险是否符合现实世界事实不在本次UI联调的独立证明范围内。
- 退出重进显示“缓存命中”，评分与字段保持一致。
- 间隔超过15秒后点击重新检测，经历加载态后回到“实时检测”，结果一致。Toast源代码有show调用，但短暂完成提示未被本轮自动化可靠捕捉，**Toast可见性保留未确认，不记为通过或确定缺陷**。
- Mac在所有Key输入留空、清空开关关闭的状态下，将智能模式临时切到ipquery.io并保存，显示“已保存并刷新缓存”；刷新后仍已配置4项Key。iOS退出重进详情实际返回 **ipquery.io+abuseipdb+ipqs / 实时检测**，证明原ipapi缓存没有继续滞留。
- 随后Mac恢复智能模式并保存；iOS再次实际返回 **ipapi.is+abuseipdb+ipqs / 实时检测**，原生美国标签恢复。最终三端已配置4项Key仍在，未改写Key。

### 2. 三端Key展示与获取入口

- Mac/iOS/Web均逐一切换ipapi.is、AbuseIPDB、IPQualityScore、proxycheck.io，显示相同的四项首尾掩码，简介、额度和获取入口文案同步切换。未点击明文显示或清空开关。
- Mac/iOS输入框显示“已配置…留空保持不变”的占位文案，没有回填密钥明文。Web逐项检查DOM输入实际value长度均为0；重新加载后仍显示“已配置4项Key”、输入留空。
- Web实际点击四个官方获取链接：ipapi.is/app/signup、abuseipdb.com/register、ipqualityscore.com/create-account、proxycheck.io/dashboard/。四个均打开正确域名；ipapi与proxycheck页面加载，IPQS起初有Cloudflare等待页随后进入注册页；AbuseIPDB仍为官网“请稍候”校验页。没有尝试注册或解决验证码。
- Mac/iOS获取入口的标签/说明已验证，**没有逐一点击这两端全部外链**；外链实际打开实证来自Web，不能冒充十二个入口全部实点。

### 3. 总API口径与基线

三端真实概览的总API均为 **9**；Mac/Web画像有效7、失效2，iOS副文案为“有效7 · 失效2”。iOS结束回到概览，基线为有效/失效7/2、15台实例运行、未读9、6组预开配置/0运行任务，与本轮开始一致。基线核对为可见摘要，不是全数据库行级审计。

本轮Web访问为本地HTTP 127.0.0.1:9856；**HTTPS反代和反代下常规POST的CORS未验证**，没有为测试CORS执行任意写接口。

### 4. 主题检查：新增P2可读性问题

Mac/Web均实际切换Claude/经典、深/浅四种组合。卡片和控件未见错位；切换结束恢复原Claude浅色，密度未改变。

**Web经典浅色仍有选中态对比度不足**：智能策略标签绿色字/浅绿底，以及选中平台标签白字/绿底均偏浅。稳定状态实证见 `web-classic-light-settled.png`；过渡中截图不作为缺陷依据。读取稳定computedStyle得到策略前景`oklch(0.72 0.16 155)`、背景`oklch(0.93 0.06 155)`；浏览器Canvas换算sRGB后对比度约 **1.92:1**。选中平台白字/同绿底约 **2.32:1**，均低于普通小字4.5:1。建议加深浅色主题的强调文字，或让选中平台使用深色文字/更深背景。此为本轮验收发现，没有修改源码。

### 5. 本轮结论与证据

**核心P1多源评分、缓存、切主源保Key及总API口径检查通过；新增1项Web经典浅色P2，Toast、Mac/iOS全部外链实际打开、HTTPS反代CORS保留未确认。故不声称整份清单无条件全绿。**

证据目录：`oci-pool-ios/.build/acceptance/ip-fusion-20261202/`，包括真实融合截图、iOS配置截图、主源切换前后AX快照、Web四主题截图和最终概览快照。本轮未重新运行单元测试、构建或安装，不将前轮测试数字当成新实证。
