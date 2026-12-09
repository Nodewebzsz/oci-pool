import Foundation

/// 离线演示与模拟器验收标准数据集（与 20 屏 Stitch 终稿原型完全对齐）
enum DemoDataCatalog {
    static let defaultServerURL = "https://oci.example.com"

    static let dashboardStats = DashboardStats(
        totalApiCalls: 14,
        totalBootInstances: 18,
        totalAttempts: 4820,
        successfulAttempts: 16,
        successRate: 98,
        failCounts: 312
    )

    static let systemMetrics = SystemMetrics(
        cpuUsage: 24.5,
        cpuPhysicalCount: 4,
        cpuModel: "Ampere A1",
        memoryUsage: 42.8,
        totalMemoryMB: 8192,
        usedMemoryMB: 3502,
        diskUsage: 35.5,
        diskTotalBytes: 80 * 1024 * 1024 * 1024,
        diskUsedBytes: 28.4 * 1024 * 1024 * 1024,
        uploadSpeedKBps: 1228.8,
        downloadSpeedKBps: 4915.2,
        systemUptimeSeconds: 14 * 86400 + 6 * 3600,
        timestamp: "2026-12-01 10:42:15"
    )

    static let tenantPortrait = TenantPortrait(
        activeCount: 12,
        invalidCount: 2,
        upgradedCount: 5,
        freeCount: 7,
        corporateCount: 3,
        personalCount: 9,
        oldHalfYearCount: 9,
        oldOneYearCount: 4,
        multiRegionCount: 7
    )

    static let instances: [InstanceItem] = [
        InstanceItem(
            id: "101",
            instanceId: "ocid1.instance.oc1.ap-tokyo-1.anxhwljr4q629vk0a7kqwa",
            displayName: "tokyo-arm-prod-01",
            regionCode: "ap-tokyo-1",
            regionFlag: "🇯🇵",
            availabilityDomain: "AD-1",
            tenantName: "主账号-东京01",
            shape: "VM.Standard.A1.Flex",
            architecture: "ARM64",
            state: "RUNNING",
            ocpus: 4,
            memoryInGBs: 24,
            bootVolumeSizeInGBs: 100,
            vpusPerGB: 10,
            publicIp: "138.2.45.142",
            ipv6Address: "2603:c020:4:8100::a18f",
            timeCreated: "2024-03-12 14:20",
            ipQualityScore: 96,
            probeLatencyMs: 34
        ),
        InstanceItem(
            id: "102",
            instanceId: "ocid1.instance.oc1.ap-singapore-1.sg28910a94k1m8",
            displayName: "singapore-gateway-02",
            regionCode: "ap-singapore-1",
            regionFlag: "🇸🇬",
            availabilityDomain: "AD-1",
            tenantName: "新加坡备用",
            shape: "VM.Standard.A1.Flex",
            architecture: "ARM64",
            state: "RUNNING",
            ocpus: 2,
            memoryInGBs: 12,
            bootVolumeSizeInGBs: 50,
            vpusPerGB: 10,
            publicIp: "140.238.112.45",
            ipv6Address: "2603:c022:1::a4",
            timeCreated: "2024-04-05 09:15",
            ipQualityScore: 92,
            probeLatencyMs: 42
        ),
        InstanceItem(
            id: "103",
            instanceId: "ocid1.instance.oc1.eu-frankfurt-1.eu74102k89p2z1",
            displayName: "frankfurt-amd-test",
            regionCode: "eu-frankfurt-1",
            regionFlag: "🇩🇪",
            availabilityDomain: "AD-2",
            tenantName: "法兰克福测试",
            shape: "VM.Standard.E2.1.Micro",
            architecture: "x86_64",
            state: "STOPPED",
            ocpus: 1,
            memoryInGBs: 1,
            bootVolumeSizeInGBs: 47,
            vpusPerGB: 10,
            publicIp: "130.61.189.88",
            ipv6Address: "",
            timeCreated: "2023-11-20 18:32",
            ipQualityScore: 88,
            probeLatencyMs: 0
        ),
        InstanceItem(
            id: "104",
            instanceId: "ocid1.instance.oc1.us-sanjose-1.us90218p44n7q3",
            displayName: "sanjose-arm-backup",
            regionCode: "us-sanjose-1",
            regionFlag: "🇺🇸",
            availabilityDomain: "AD-1",
            tenantName: "美西热备池",
            shape: "VM.Standard.A1.Flex",
            architecture: "ARM64",
            state: "RUNNING",
            ocpus: 2,
            memoryInGBs: 12,
            bootVolumeSizeInGBs: 45,
            vpusPerGB: 10,
            publicIp: "129.146.72.204",
            ipv6Address: "2603:c020:4:9012::b2",
            timeCreated: "2024-05-18 11:04",
            ipQualityScore: 94,
            probeLatencyMs: 118
        )
    ]

    static let bootTasks: [BootTaskItem] = [
        BootTaskItem(
            id: 1,
            tenantName: "主账号-东京01",
            taskName: "主力抢机任务-ARM4C",
            regionCode: "ap-tokyo-1",
            regionFlag: "🇯🇵",
            availabilityDomains: "AD-1, AD-2",
            architecture: "ARM64 Ampere",
            specSummary: "VM.Standard.A1.Flex · 4C · 24G · 100G NVMe",
            status: .running,
            yesterdayAttempts: 210,
            todayAttempts: 186,
            failCount: 184,
            successCount: 1,
            loopIntervalSeconds: 45,
            schedulePolicy: "轮询间隔 45s · 策略: 全天执行 00:00–24:00 · 智能指数退避",
            warningNote: nil
        ),
        BootTaskItem(
            id: 2,
            tenantName: "新加坡备用",
            taskName: "备用网关节点",
            regionCode: "ap-singapore-1",
            regionFlag: "🇸🇬",
            availabilityDomains: "AD-1",
            architecture: "ARM64",
            specSummary: "VM.Standard.A1.Flex · 2C · 12G · 50G NVMe",
            status: .backoff,
            yesterdayAttempts: 98,
            todayAttempts: 42,
            failCount: 42,
            successCount: 0,
            loopIntervalSeconds: 120,
            schedulePolicy: "轮询间隔 120s (动态) · 策略: 凌晨时段 01:00–08:00",
            warningNote: "Out of host capacity: 触发甲骨文官方库存熔断，阶梯智能退避至 120s 周期 (第 42 次探测)"
        ),
        BootTaskItem(
            id: 3,
            tenantName: "首尔测试号",
            taskName: "AMD免费微型保活",
            regionCode: "ap-seoul-1",
            regionFlag: "🇰🇷",
            availabilityDomains: "AD-1",
            architecture: "AMD x86",
            specSummary: "VM.Standard.E2.1.Micro · 1C · 1G · 47G NVMe",
            status: .queued,
            yesterdayAttempts: 0,
            todayAttempts: 0,
            failCount: 0,
            successCount: 0,
            loopIntervalSeconds: 60,
            schedulePolicy: "计划: 白天时段 09:00–18:00",
            warningNote: nil
        )
    ]

    static let openLogs: [OpenLogEntry] = [
        OpenLogEntry(timestamp: "10:42:15", level: .success, source: "ap-tokyo-1", message: "[主账号-东京01] VM.Standard.A1.Flex (4C/24G) 开机成功！弹性公网 IP 140.238.112.45 已绑定，正在推送 Telegram 通知"),
        OpenLogEntry(timestamp: "10:41:58", level: .info, source: "ap-tokyo-1", message: "提交 LaunchInstance 请求 · 可用域 AD-1 · 引导卷 100GB · 代理节点 hk-res-01 (38ms)"),
        OpenLogEntry(timestamp: "10:41:32", level: .warn, source: "ap-singapore-1", message: "Out of host capacity (500 InternalError) · 命中智能避让，退避间隔自动阶梯升至 120s (第 42 次探测)"),
        OpenLogEntry(timestamp: "10:40:49", level: .info, source: "ap-seoul-1", message: "轮询调度器唤醒任务 #18 · 目标规格 VM.Standard.E2.1.Micro (1C/1G) · 检查子网与镜像 OCID 通过"),
        OpenLogEntry(timestamp: "10:39:14", level: .error, source: "us-phoenix-1", message: "NotAuthenticated (HTTP 401) · 租户 [美西凤凰城旧号] API 签名校验失败，已自动暂停该租户抢机任务并发送告警"),
        OpenLogEntry(timestamp: "10:38:05", level: .info, source: "ap-tokyo-1", message: "SSE 守护进程心跳正常 · 当前活跃抢机任务 5 个 · 住宅代理池可用 5/6"),
        OpenLogEntry(timestamp: "10:37:20", level: .warn, source: "ap-tokyo-1", message: "TooManyRequests (HTTP 429) · 自动切换出口代理 sg-res-02 并追加 15s 抖动冷却")
    ]

    static let tenants: [TenantItem] = [
        TenantItem(
            id: 1,
            name: "主账号-东京01",
            email: "oracle_prod_jp@example.com",
            regionCode: "ap-tokyo-1",
            regionFlag: "🇯🇵",
            isHomeRegion: true,
            isActive: true,
            latencyMs: 32,
            proxyBound: true,
            accountTypeLabel: "免费号 · 个人",
            activeDays: 248,
            subscribedRegionCount: 2,
            activeTaskCount: 2,
            armOcpuUsed: 4,
            armOcpuLimit: 4,
            bootVolumeUsedGB: 150,
            bootVolumeLimitGB: 200,
            estimatedMonthlyUSD: 0.00,
            instanceCount: 4,
            instanceSummary: "4 台 (2 ARM + 2 Micro)",
            publicIpSummary: "弹性公网 IP: 3/4 已分配",
            errorMessage: nil,
            tenancyName: "tokyo-master-01",
            customAlias: "主账号-东京01"
        ),
        TenantItem(
            id: 2,
            name: "新加坡备用",
            email: "oracle_sg_backup@example.com",
            regionCode: "ap-singapore-1",
            regionFlag: "🇸🇬",
            isHomeRegion: true,
            isActive: true,
            latencyMs: 42,
            proxyBound: true,
            accountTypeLabel: "升级号 · 企业主体",
            activeDays: 410,
            subscribedRegionCount: 2,
            activeTaskCount: 1,
            armOcpuUsed: 2,
            armOcpuLimit: 4,
            bootVolumeUsedGB: 100,
            bootVolumeLimitGB: 200,
            estimatedMonthlyUSD: 0.00,
            instanceCount: 3,
            instanceSummary: "3 台实例",
            publicIpSummary: "零账单保活",
            errorMessage: nil,
            tenancyName: "sg-backup-02",
            customAlias: "新加坡备用"
        ),
        TenantItem(
            id: 3,
            name: "法兰克福测试",
            email: "oci_eu_lab@example.com",
            regionCode: "eu-frankfurt-1",
            regionFlag: "🇩🇪",
            isHomeRegion: true,
            isActive: true,
            latencyMs: 128,
            proxyBound: false,
            accountTypeLabel: "免费号 · 个人主体",
            activeDays: 92,
            subscribedRegionCount: 1,
            activeTaskCount: 1,
            armOcpuUsed: 0,
            armOcpuLimit: 4,
            bootVolumeUsedGB: 47,
            bootVolumeLimitGB: 200,
            estimatedMonthlyUSD: 0.00,
            instanceCount: 1,
            instanceSummary: "1 台实例 (E2.1.Micro 保活)",
            publicIpSummary: "抢机就绪",
            errorMessage: nil,
            tenancyName: "eu-frankfurt-lab",
            customAlias: "法兰克福测试"
        ),
        TenantItem(
            id: 4,
            name: "美西凤凰城旧号",
            email: "us_legacy_phx@example.com",
            regionCode: "us-phoenix-1",
            regionFlag: "🇺🇸",
            isHomeRegion: true,
            isActive: false,
            latencyMs: 0,
            proxyBound: false,
            accountTypeLabel: "API 401 异常 · 签名失效",
            activeDays: 620,
            subscribedRegionCount: 1,
            activeTaskCount: 0,
            armOcpuUsed: 0,
            armOcpuLimit: 4,
            bootVolumeUsedGB: 0,
            bootVolumeLimitGB: 200,
            estimatedMonthlyUSD: 0.00,
            instanceCount: 0,
            instanceSummary: "0 台运行 · 签名受限",
            publicIpSummary: "API 私钥失效或租户已停用",
            errorMessage: "API 私钥失效或租户已停用",
            tenancyName: "us-phx-legacy",
            customAlias: "美西凤凰城旧号"
        )
    ]

    static let aiModels: [AiModelToggleItem] = [
        AiModelToggleItem(id: "meta.llama-3.3-70b-instruct", vendor: "Meta", contextLabel: "OCI GenAI · 上下文 128K", enabled: true),
        AiModelToggleItem(id: "cohere.command-r-plus", vendor: "Cohere", contextLabel: "OCI GenAI · 上下文 128K", enabled: true),
        AiModelToggleItem(id: "xai.grok-3-mini", vendor: "xAI", contextLabel: "OCI GenAI · 上下文 128K", enabled: false)
    ]

    static let aiMessages: [AiMessageItem] = [
        AiMessageItem(isUser: true, content: "OCI 东京区开 A1.Flex 一直报 Out of host capacity 和 429 限频，有什么稳妥的参数建议？", latencyText: nil),
        AiMessageItem(
            isUser: false,
            content: "建议从配额、间隔与出口三方面排查：\n1. 核对免费额度：Always Free 的 ARM 总上限为 4 OCPU / 24 GB，先确认当前租户已有实例未占满；\n2. 降低 429 限频：将轮询间隔设为 30s–60s，开启阶梯退避避免触发 API 限流；\n3. 切换可用域或绑定代理：在 AD-1 / AD-2 间轮询，并为高频租户绑定独立代理池出口。",
            latencyText: "流式输出完成 · 1.6s"
        )
    ]

    static let proxyNodes: [ProxyNodeItem] = [
        ProxyNodeItem(id: "hk-res-01", name: "hk-res-01 · 香港住宅", protocolType: "SOCKS5", endpoint: "103.84.***.12:1080", latencyMs: 38, boundTenants: 4, modeLabel: "强制代理", isOnline: true),
        ProxyNodeItem(id: "sg-res-02", name: "sg-res-02 · 新加坡出口", protocolType: "HTTP", endpoint: "45.142.***.88:8080", latencyMs: 44, boundTenants: 3, modeLabel: "强制代理", isOnline: true),
        ProxyNodeItem(id: "jp-isp-03", name: "jp-isp-03 · 东京原生", protocolType: "SOCKS5", endpoint: "154.21.***.64:1080", latencyMs: 52, boundTenants: 2, modeLabel: "按需回退", isOnline: true),
        ProxyNodeItem(id: "us-west-04", name: "us-west-04 · 圣何塞备用", protocolType: "HTTP", endpoint: "198.51.***.29:3128", latencyMs: nil, boundTenants: 1, modeLabel: "按需回退", isOnline: false)
    ]

    static let regionHealths: [RegionHealthItem] = [
        RegionHealthItem(id: "ap-tokyo-1", flag: "🇯🇵", name: "东京", code: "ap-tokyo-1", area: "亚太", latencyMs: 34, hasStockToday: true),
        RegionHealthItem(id: "ap-singapore-1", flag: "🇸🇬", name: "新加坡", code: "ap-singapore-1", area: "亚太", latencyMs: 42, hasStockToday: true),
        RegionHealthItem(id: "ap-seoul-1", flag: "🇰🇷", name: "首尔", code: "ap-seoul-1", area: "亚太", latencyMs: 51, hasStockToday: false),
        RegionHealthItem(id: "us-sanjose-1", flag: "🇺🇸", name: "圣何塞", code: "us-sanjose-1", area: "北美", latencyMs: 118, hasStockToday: false),
        RegionHealthItem(id: "eu-frankfurt-1", flag: "🇩🇪", name: "法兰克福", code: "eu-frankfurt-1", area: "欧洲", latencyMs: 168, hasStockToday: true)
    ]

    static let networkProbes: [NetworkProbeItem] = [
        NetworkProbeItem(id: "p1", instanceName: "tokyo-arm-prod-01", ip: "138.2.45.142", protocols: "ICMP · TCP", latencyMs: 34, packetLossText: "丢包 0.0%", jitterText: "抖动 1.8ms", trend: [39, 37, 36, 41, 35, 34, 34]),
        NetworkProbeItem(id: "p2", instanceName: "singapore-gateway-02", ip: "140.238.112.45", protocols: "TCP · HTTP", latencyMs: 42, packetLossText: "丢包 0.0%", jitterText: "抖动 2.4ms", trend: [46, 44, 43, 45, 42, 43, 42])
    ]

    static let dnsRecords: [DnsRecordItem] = [
        DnsRecordItem(id: "r1", recordType: "A", host: "api.example.com", value: "138.2.45.142", proxied: true, ttl: "Auto", linkedTarget: "tokyo-arm-prod-01"),
        DnsRecordItem(id: "r2", recordType: "A", host: "sg.example.com", value: "140.238.112.45", proxied: true, ttl: "Auto", linkedTarget: "singapore-gateway-02"),
        DnsRecordItem(id: "r3", recordType: "AAAA", host: "v6.example.com", value: "2603:c022:1::a4", proxied: false, ttl: "1 min", linkedTarget: "原生 IPv6"),
        DnsRecordItem(id: "r4", recordType: "CNAME", host: "cdn.example.com", value: "eo.dnsv1.com", proxied: false, ttl: "Auto", linkedTarget: "EdgeOne 加速")
    ]

    static let storageVolumes: [StorageVolumeItem] = [
        StorageVolumeItem(id: "v1", name: "boot-tokyo-arm-01", kindLabel: "引导卷", sizeGB: 100, attachedInstance: "tokyo-arm-prod-01", vpu: 10),
        StorageVolumeItem(id: "v2", name: "data-backup-vol-01", kindLabel: "块存储卷", sizeGB: 50, attachedInstance: "singapore-gateway-02", vpu: 20)
    ]

    static let notifyChannels: [NotifyChannelItem] = [
        NotifyChannelItem(id: "tg", name: "Telegram Bot", subtitle: "@ocipool_notify_bot · ChatID 528***19", eventsLabel: "已订阅: 开机成功 · 异常告警 · 登录码", systemImage: "paperplane.fill", enabled: true),
        NotifyChannelItem(id: "bark", name: "Bark (iOS 原生推送)", subtitle: "https://api.day.app · DeviceKey 已配置", eventsLabel: "已订阅: 开机成功 · 异常告警 · 登录码", systemImage: "iphone.radiowaves.left.and.right", enabled: true),
        NotifyChannelItem(id: "dingtalk", name: "钉钉自定义机器人", subtitle: "Webhook + 加签 Secret 已启用", eventsLabel: "已订阅: 开机成功 · 异常告警 · 登录码", systemImage: "bell.badge.fill", enabled: true),
        NotifyChannelItem(id: "feishu", name: "飞书自定义机器人", subtitle: "未配置 Webhook 地址", eventsLabel: "尚未启用推送事件", systemImage: "bubble.left.fill", enabled: false)
    ]

    static let mfaVault: [MfaVaultItem] = [
        MfaVaultItem(id: "m1", title: "OCI 主账号-东京01", issuer: "oracle-cloud", secretBase32: "JBSWY3DPEHPK3PXP"),
        MfaVaultItem(id: "m2", title: "Cloudflare 控制台", issuer: "cloudflare.com", secretBase32: "GEZDGNBVGY3TQOJQ"),
        MfaVaultItem(id: "m3", title: "OCI-Pool 管理员", issuer: "mfa-oci-pool", secretBase32: "MFRGGZDFMZTWQ2LK")
    ]

    static let memos: [MemoItem] = [
        MemoItem(id: "memo1", title: "东京区 DD 救援脚本与 SSH 指纹", preview: "Ubuntu 24.04 ARM64 最小化镜像校验 SHA256 与常用防火墙放行命令速查备忘...", updatedAt: "昨天更新", pinned: true),
        MemoItem(id: "memo2", title: "Always Free 跨区额度分配清单", preview: "东京 4C/24G 主力 + 新加坡 2C/12G 网关 + 法兰克福 E2.1.Micro 保活节点配置记录...", updatedAt: "3 天前", pinned: false)
    ]

    static let apiTokens: [ApiTokenItem] = [
        ApiTokenItem(id: "t1", name: "ios-mobile-prod", createdAt: "2026-10-12", expiryLabel: "永不过期", maskedToken: "ocip_live_9f3a••••••••7c2e", fullToken: "ocip_live_9f3a81e04b2d99a18e447c2e", enabled: true)
    ]

    static let systemLogs: [OpenLogEntry] = [
        OpenLogEntry(timestamp: "10:42:10", level: .info, source: "[SaTokenAuth]", message: "管理员 admin 通过 TOTP 双因素校验 · 签发移动端会话令牌 (TTL 30d)"),
        OpenLogEntry(timestamp: "10:40:00", level: .info, source: "[HealthCron]", message: "多租户定时巡检完成 · 12 有效 / 2 失效 · 耗时 1.82s"),
        OpenLogEntry(timestamp: "10:35:18", level: .warn, source: "[ProxyPool]", message: "节点 us-west-04 连续 3 次探活超时，已自动隔离并切换备用出口"),
        OpenLogEntry(timestamp: "10:12:04", level: .info, source: "[SqliteBackup]", message: "本地数据库自动快照校验通过 · 体积 18.4 MB")
    ]

    static func demoIpReputation(for ip: String) -> IpReputationSnapshot {
        IpReputationSnapshot(
            ip: ip.isEmpty ? "138.2.45.142" : ip,
            score: 92,
            scoreLevel: "极佳",
            ipType: "机房 IP",
            isNative: true,
            nativeLabel: "原生日本",
            countryCode: "JP",
            countryName: "日本",
            city: "Tokyo",
            asn: "AS31898",
            org: "Oracle Corporation",
            abuseScore: 0,
            riskLevel: "极低风险",
            riskEvaluated: true,
            isDatacenter: true,
            isProxy: false,
            isVpn: false,
            isTor: false,
            isAbuser: false,
            provider: "ipapi.is",
            cached: false,
            checkedAt: "刚刚",
            loaded: true
        )
    }

    static let systemMessages: [SystemMessageItem] = [
        SystemMessageItem(id: 101, businessId: "boot-18", messageType: "BOOT_SUCCESS", subject: "抢机成功 · 东京 AP-TOKYO-1", content: "主账号-东京01 成功创建 VM.Standard.A1.Flex (4 OCPU / 24 GB)，公网 IP 140.238.112.45 已自动绑定。", isRead: false, timeText: "今天 10:42"),
        SystemMessageItem(id: 102, businessId: "tenant-4", messageType: "ALERT", subject: "租户签名校验失败 (API 401)", content: "美西凤凰城旧号 (us-phoenix-1) 巡检返回 401 NotAuthenticated，已自动暂停关联抢机任务。", isRead: false, timeText: "今天 09:18"),
        SystemMessageItem(id: 103, businessId: "traffic-2", messageType: "WARNING", subject: "流量阈值提醒 · 新加坡备用", content: "本月累计出站流量已达 7.8 TB（免费额度 10 TB），建议核查高负载实例出站带宽。", isRead: false, timeText: "昨天 22:05"),
        SystemMessageItem(id: 104, businessId: "audit-1", messageType: "SYSTEM", subject: "全局安全巡检完成", content: "14 个主租户 API 密钥均通过双向验证，未发现异常登录或 IP 封禁记录。", isRead: true, timeText: "昨天 18:00"),
        SystemMessageItem(id: 105, businessId: "vol-1", messageType: "INFO", subject: "引导卷扩容与调优完成", content: "实例 tokyo-arm-prod-01 引导卷已在线调整至 100 GB · VPU 20（更高性能档位）。", isRead: true, timeText: "11-29 14:30")
    ]

    static let tenantRegions: [TenantRegionRecord] = [
        TenantRegionRecord(id: 1, regionCode: "ap-tokyo-1", regionName: "日本东京", regionFlag: "🇯🇵", isHomeRegion: true, status: "READY", instanceCount: 3, activeTaskCount: 1, armSummary: "ARM 4C/24G"),
        TenantRegionRecord(id: 102, regionCode: "ap-chuncheon-1", regionName: "韩国春川", regionFlag: "🇰🇷", isHomeRegion: false, status: "READY", instanceCount: 1, activeTaskCount: 0, armSummary: "AMD 1C/1G")
    ]

    static let unsubscribedRegions: [UnsubscribedRegionRecord] = [
        UnsubscribedRegionRecord(regionCode: "ap-singapore-1", regionKey: "SIN", regionName: "新加坡", regionFlag: "🇸🇬", areaLabel: "Asia Pacific"),
        UnsubscribedRegionRecord(regionCode: "ap-osaka-1", regionKey: "KIX", regionName: "日本大阪", regionFlag: "🇯🇵", areaLabel: "Asia Pacific"),
        UnsubscribedRegionRecord(regionCode: "eu-frankfurt-1", regionKey: "FRA", regionName: "德国法兰克福", regionFlag: "🇩🇪", areaLabel: "Europe"),
        UnsubscribedRegionRecord(regionCode: "us-sanjose-1", regionKey: "SJC", regionName: "美国圣何塞", regionFlag: "🇺🇸", areaLabel: "North America")
    ]

    static let securityRules: [SecurityRuleRecord] = [
        SecurityRuleRecord(id: "sr-1", direction: "ingress", protocolName: "TCP", sourceCidr: "0.0.0.0/0", ports: "22", icmpType: "", description: "SSH 远程运维管理端口", warning: nil),
        SecurityRuleRecord(id: "sr-2", direction: "ingress", protocolName: "TCP", sourceCidr: "0.0.0.0/0", ports: "443", icmpType: "", description: "HTTPS 业务反代入口", warning: nil),
        SecurityRuleRecord(id: "sr-3", direction: "ingress", protocolName: "UDP", sourceCidr: "0.0.0.0/0", ports: "51820", icmpType: "", description: "WireGuard 节点隧道端口", warning: nil),
        SecurityRuleRecord(id: "sr-4", direction: "ingress", protocolName: "TCP", sourceCidr: "10.0.0.0/16", ports: "8000-8080", icmpType: "", description: "内网微服务调试端口段", warning: nil),
        SecurityRuleRecord(id: "sr-5", direction: "egress", protocolName: "ALL", sourceCidr: "0.0.0.0/0", ports: "ALL", icmpType: "", description: "默认出站全部放行", warning: nil)
    ]

    static func demoVnicFullData(for instance: InstanceItem) -> InstanceVnicFullData {
        InstanceVnicFullData(
            vnics: [
                VnicAttachmentDetailItem(
                    vnicId: "ocid1.vnic.oc1.primary.demo01",
                    displayName: "primary-vnic-0",
                    isPrimary: true,
                    privateIp: "10.0.0.18",
                    publicIp: instance.publicIp.isEmpty ? "138.2.45.142" : instance.publicIp,
                    subnetId: "ocid1.subnet.oc1.public.tokyo",
                    lifecycleState: "AVAILABLE",
                    ipv6Addresses: instance.hasIpv6 ? [instance.ipv6Address, "2603:c020:4:8100::b24c"] : ["2603:c020:4:8100::a18f"]
                ),
                VnicAttachmentDetailItem(
                    vnicId: "ocid1.vnic.oc1.secondary.demo02",
                    displayName: "secondary-vnic-01",
                    isPrimary: false,
                    privateIp: "10.0.0.42",
                    publicIp: "140.238.19.84",
                    subnetId: "ocid1.subnet.oc1.public.tokyo",
                    lifecycleState: "AVAILABLE",
                    ipv6Addresses: ["2603:c020:4:8100::c901"]
                )
            ],
            totalVnicCount: 2,
            totalIpv4Count: 2,
            totalIpv6Count: 3,
            defaultSubnetId: "ocid1.subnet.oc1.public.tokyo",
            loaded: true
        )
    }

    static let iamUsers: [OciIamUserRecord] = [
        OciIamUserRecord(id: "ocid1.user.oc1..admin01", name: "oci-admin@example.com", description: "Administrators", email: "oci-admin@example.com", domain: "Default", lifecycleState: "ACTIVE", isInactive: false, canUseConsolePassword: true, canUseApiKeys: true, canUseAuthTokens: true, canUseCustomerSecretKeys: true, canManage: false, canResetPassword: false, canDelete: false, isCurrentPanelUser: true),
        OciIamUserRecord(id: "ocid1.user.oc1..bot02", name: "ops-readonly-bot", description: "只读巡检子账号", email: "bot@example.com", domain: "Default", lifecycleState: "ACTIVE", isInactive: false, canUseConsolePassword: false, canUseApiKeys: true, canUseAuthTokens: false, canUseCustomerSecretKeys: false, canManage: true, canResetPassword: true, canDelete: true, isCurrentPanelUser: false),
        OciIamUserRecord(id: "ocid1.user.oc1..old03", name: "legacy-deploy", description: "已停用历史部署账号", email: "", domain: "Default", lifecycleState: "INACTIVE", isInactive: true, canUseConsolePassword: false, canUseApiKeys: true, canUseAuthTokens: false, canUseCustomerSecretKeys: false, canManage: true, canResetPassword: true, canDelete: true, isCurrentPanelUser: false)
    ]

    static let iamApiKeys: [OciUserApiKeyRecord] = [
        OciUserApiKeyRecord(keyId: "key-1", fingerprint: "7b:4e:19:c0:88:2a:f9:01:4c:a3:f1", lifecycleState: "ACTIVE", timeCreated: "2025-04-12", isCurrentPanelKey: true, deletable: false, protectedReason: "当前面板正在使用此 API 密钥，禁止吊销"),
        OciUserApiKeyRecord(keyId: "key-2", fingerprint: "d2:9a:04:e8:51:c7:3b:20:9e:11:8c", lifecycleState: "ACTIVE", timeCreated: "2026-08-19", isCurrentPanelKey: false, deletable: true, protectedReason: "")
    ]
}
