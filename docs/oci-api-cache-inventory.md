# OCI 缓存调用盘点

盘点以现有 HTTP 路由、后台入口和实际调用路径为准。直接 SDK 导入只能定位候选文件，工具类中的请求还要追到调用方。Web、Mac、iOS 与 Windows 共用下述接口时，后端的键与失效策略相同。

## 业务入口与调用链

| 入口 | 加载器或已有数据源 | 键与失效 | 实时查询保留范围 |
| --- | --- | --- | --- |
| `/tenants/region-summary`、`/tenants/subscribed-regions-data`、`/tenants/unsubscribed-regions` | `TenantController` → `OciRegionSubscriptionUtils` → `Identity.listRegions`、`listRegionSubscriptions` | 区域字典按 realm，订阅按 tenancy 与有效凭证。订阅写入受理后暂停旧快照，状态确认后恢复缓存。 | `/tenants/check-subscription-status` 与订阅轮询继续查 OCI。 |
| `/tenants/quota`、`/tenants/quota/always-free-summary` | `OciLimitsUtils` → Identity AD 元数据和 Limits 配额、用量 | 以区域、有效凭证隔离；分页另含 service、page、pageSize。实例、卷、预留 IP 和同步的成功事件失效。 | 启动前实时容量和可用配额判断保留。 |
| 块存储、配额和开机准备的 AD 查询 | `OciBlockStorageService`、`OciLimitsUtils`、`OracleCloudService`、`OciComputerUtils` → 同一个 `listAvailabilityDomainsCached` | tenancy、实际区域、凭证和 compartment 相同时复用。删除或变更凭证失效。 | `OciUtils.checkAllDomainsIsShapeEnabled` 的测活继续直查。开机 SDK 的容量报告、机型探测和本次启动仍实时执行。 |
| `POST /tenants/querySystemImages` | `BootInstanceServiceImpl` → `OciImageUtils` → Compute 平台镜像分页 | realm、区域、shape、架构，租户授权在命中前执行。手动刷新。 | 自定义镜像和具体启动操作的选择保持原有授权逻辑。 |
| `POST /cost/query` | `CloudBusinessServiceImpl` → `OciCostServiceImpl` → `CostUtils.queryCost` 的 Usage API 分页 | tenancy、有效凭证、云类型、日期范围。显式刷新或凭证变化失效。 | `DynamicDailyTask` 的 `queryCurrentMonthCostSimple` 是月度汇总，查询分组与面板逐日明细不同，仍按计划直查。 |
| `/ai/models`、`/system/ai/modelsByTenant`、`/system/aiModels` | `OciAiChatUtils` → GenAI `listModels`，完整快照；`OciAiClientManager` 另复用 SDK client 连接 | tenancy、区域、有效凭证。权限变化、凭证切换或用户刷新清理模型快照。 | AI 对话、推理、工具执行实时调用。 |
| `/api/oci/network/overview`、`/api/oci/network/vcn-detail`、`/tenants/security-rules` | `OciNetworkService`、`SecurityRuleServiceImpl` → VCN、路由、安全列表、网关、预留 IP | 缓存依租户、区域、凭证与具体资源。网络写入后清理相应域。 | `OracleCloudNetworkServiceImpl.loadNetWork` 读取 `InstanceCloudNetWork` 快照，仍直接向云端验证 VCN 和子网。 |
| `/oci/vnic/loadData`、`/oci/vnic/refresh` | `VnicManagementController` → `VnicManagementUtils` → VNIC、附件与地址 | 由实际实例反查租户，按区域、凭证、实例和 compartment 隔离。地址、VNIC 和实例变更失效。 | 连通性检查和换地址写入实时执行。 |
| `/api/oci/block-storage/overview` | `OciBlockStorageService` → 卷、附件、实例、备份、AD | 按区域与有效凭证。写成功后失效；异步写监视状态，跨区备份复制按目标区。 | 修改配置、挂载、备份和状态检查保持实时。 |
| `/oci/storage/buckets`、`/oci-pool/open-api/v1/storage/buckets` | `OciObjectStorageController`、`OpenApiController` → `OciObjectStorageUtil`，另缓存 namespace | 区域、凭证、分页、入口区分。增删和更新桶触发区域失效。 | 对象页面、上传、下载、PAR、预签名、分片写入及相关返回数据实时处理。Open API 每次校验 token 与租户权限。 |
| `/api/oci/container-registry/overview`、`/api/oci/container-registry/images` | `OciContainerRegistryService` → Artifacts | 区域、凭证、compartment 与仓库。仓库、镜像与配置变更清理。 | `/api/oci/container-registry/image/detail` 保持直接查询。 |
| `/tenants/oracle-users*`、`/tenants/oracle-policies`、密码策略、MFA 状态 | `TenantController`、`OciUserCredentialsService`、`OciUserApiKeyService` 与 `TenantServiceImpl` | 按实际主区凭证、授权范围与用户子键。IAM 和 MFA 写成功，或凭证变更后失效。 | 密钥或令牌的创建响应和审计日志不入缓存。 |
| 实例列表与显式资源同步 | `OracleInstanceServiceImpl.getInstancePageByTenantId` 从 `instance_detail` 读取；`/tenants/syncOci`、`/tenants/updateTenant`、队列由 `CloudInstanceServiceFactory` 派发 | 本地数据库快照由同步提交更新，成功后驱逐受影响的 OCI 读缓存。 | 资源同步、真实状态检查、终止与启停走 OCI。 |
| `/tenants/mysql-info`、`/tenants/sync-mysql`、`/tenants/sync-single-mysql` | `DbConfigServiceImpl` 查询本地 `DbConfig` 或通过 `OciDbUtils` 同步 | 查询本地持久化数据。显式同步后提交更新。 | 同步、创建、绑定 IP 和凭证更新实时。 |
| 公网 IP 段与按 CIDR 换 IP | `OciIpRangeServiceImpl` → 12 小时内存 → `system_kv_store` → Oracle 公共 JSON | 单份全局快照，抓取时间随负载持久化。内存清除保留数据库。过期远端失败保留上次成功快照。 | 云端公网 IP 实际分配、释放与状态检查保持实时。 |
| 审计、邮件、流量、运行命令、SSH/控制台及同类工具入口 | `TenantServiceImpl.queryAuditLogs`、`EmailServiceImpl`、`InstanceTrafficServiceImpl`、`OciRunCommandService`、`OciConsoleUtils` | 各功能沿用实时请求或业务表历史记录。 | 签名连接、访问凭证、基于时间区间的审计查询和操作结果不纳入缓存引擎。本地历史记录照常读写。 |

## 可复跑的本地基线

执行 `mvn -pl oci-server -am -Dtest=OciRegionCacheProfileTest -Dsurefire.failIfNoSpecifiedTests=false test`。该测试通过实际区域缓存加载链路使用可计数的模拟 OCI Identity 客户端。顺序为 60 次清缓存读、300 次热读、1 次模拟写成功后的读。另有独立 429 用例验证重试与随后命中。

`OciApiCacheManager.statsByDomain()` 提供按域的命中、未命中、等待合并、强刷合并、加载、失败、拒绝写入和加载总耗时。加载数是缓存加载器调用次数。一个加载器可能发多次 OCI RPC，因此用基线测试或 OCI 侧数据统计请求数与 429。进程内耗时按 P95 报告，真实部署的网络延迟和限流需另行实测。

定时账单、VCN 重建与 MySQL 同步的保留策略来自调用链检查，真实云端多步场景仍需按原计划验收。
