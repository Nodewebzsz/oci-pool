import Foundation

// MARK: - 系统监控（概览）：/boot/dashboard-stats、/boot/stats、/boot/tenant-portrait

struct DashboardStats: Decodable, Equatable, Sendable {
    var totalApiCalls: Int64 = 0
    var totalBootInstances: Int64 = 0
    var totalAttempts: Int64 = 0
    var successfulAttempts: Int64 = 0
    var successRate: Int64 = 0
    var failCounts: Int64 = 0

    enum CodingKeys: String, CodingKey {
        case totalApiCalls, totalBootInstances, totalAttempts, successfulAttempts, successRate, failCounts
    }

    init(
        totalApiCalls: Int64 = 0,
        totalBootInstances: Int64 = 0,
        totalAttempts: Int64 = 0,
        successfulAttempts: Int64 = 0,
        successRate: Int64 = 0,
        failCounts: Int64 = 0
    ) {
        self.totalApiCalls = totalApiCalls
        self.totalBootInstances = totalBootInstances
        self.totalAttempts = totalAttempts
        self.successfulAttempts = successfulAttempts
        self.successRate = successRate
        self.failCounts = failCounts
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totalApiCalls = Self.i64(c, .totalApiCalls)
        totalBootInstances = Self.i64(c, .totalBootInstances)
        totalAttempts = Self.i64(c, .totalAttempts)
        successfulAttempts = Self.i64(c, .successfulAttempts)
        successRate = Self.i64(c, .successRate)
        failCounts = Self.i64(c, .failCounts)
    }

    private static func i64(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> Int64 {
        if let v = try? c.decode(Int64.self, forKey: k) { return v }
        if let v = try? c.decode(Int.self, forKey: k) { return Int64(v) }
        if let v = try? c.decode(Double.self, forKey: k) { return Int64(v) }
        if let s = try? c.decode(String.self, forKey: k), let v = Int64(s) { return v }
        return 0
    }
}

struct SystemMetrics: Decodable, Equatable, Sendable {
    var cpuUsage: Double = 0
    var cpuPhysicalCount: Int = 0
    var cpuModel: String = ""
    var memoryUsage: Double = 0
    var totalMemoryMB: Double = 0
    var usedMemoryMB: Double = 0
    var diskUsage: Double = 0
    var diskTotalBytes: Double = 0
    var diskUsedBytes: Double = 0
    var uploadSpeedKBps: Double = 0
    var downloadSpeedKBps: Double = 0
    var systemUptimeSeconds: Double = 0
    var timestamp: String = ""

    enum CodingKeys: String, CodingKey {
        case cpuUsage, cpuPhysicalCount, cpuModel, memoryUsage
        case totalMemory, usedMemory, diskUsage, diskTotal, diskUsed
        case uploadSpeed, downloadSpeed, systemUptime, timestamp
    }

    init(
        cpuUsage: Double = 0,
        cpuPhysicalCount: Int = 4,
        cpuModel: String = "Ampere A1",
        memoryUsage: Double = 0,
        totalMemoryMB: Double = 8192,
        usedMemoryMB: Double = 3502,
        diskUsage: Double = 0,
        diskTotalBytes: Double = 80 * 1024 * 1024 * 1024,
        diskUsedBytes: Double = 28.4 * 1024 * 1024 * 1024,
        uploadSpeedKBps: Double = 1228.8,
        downloadSpeedKBps: Double = 4915.2,
        systemUptimeSeconds: Double = 14 * 86400 + 6 * 3600,
        timestamp: String = ""
    ) {
        self.cpuUsage = cpuUsage
        self.cpuPhysicalCount = cpuPhysicalCount
        self.cpuModel = cpuModel
        self.memoryUsage = memoryUsage
        self.totalMemoryMB = totalMemoryMB
        self.usedMemoryMB = usedMemoryMB
        self.diskUsage = diskUsage
        self.diskTotalBytes = diskTotalBytes
        self.diskUsedBytes = diskUsedBytes
        self.uploadSpeedKBps = uploadSpeedKBps
        self.downloadSpeedKBps = downloadSpeedKBps
        self.systemUptimeSeconds = systemUptimeSeconds
        self.timestamp = timestamp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cpuUsage = Self.dbl(c, .cpuUsage)
        cpuPhysicalCount = Int(Self.dbl(c, .cpuPhysicalCount))
        cpuModel = (try? c.decode(String.self, forKey: .cpuModel)) ?? ""
        memoryUsage = Self.dbl(c, .memoryUsage)
        totalMemoryMB = Self.dbl(c, .totalMemory)
        usedMemoryMB = Self.dbl(c, .usedMemory)
        diskUsage = Self.dbl(c, .diskUsage)
        diskTotalBytes = Self.dbl(c, .diskTotal)
        diskUsedBytes = Self.dbl(c, .diskUsed)
        uploadSpeedKBps = Self.dbl(c, .uploadSpeed)
        downloadSpeedKBps = Self.dbl(c, .downloadSpeed)
        systemUptimeSeconds = Self.dbl(c, .systemUptime)
        if let s = try? c.decode(String.self, forKey: .timestamp) {
            timestamp = s
        } else if let arr = try? c.decode([Int].self, forKey: .timestamp), arr.count >= 6 {
            timestamp = String(format: "%04d-%02d-%02d %02d:%02d:%02d", arr[0], arr[1], arr[2], arr[3], arr[4], arr[5])
        } else {
            timestamp = ""
        }
    }

    var uptimeText: String {
        let sec = Int(systemUptimeSeconds)
        let d = sec / 86400
        let h = (sec % 86400) / 3600
        return d > 0 ? "运行 \(d)d \(h)h" : "运行 \(h)h"
    }

    var memoryDetailText: String {
        String(format: "%.2f / %.2f GB", usedMemoryMB / 1024.0, totalMemoryMB / 1024.0)
    }

    var diskDetailText: String {
        let gb = 1024.0 * 1024.0 * 1024.0
        return String(format: "%.1f / %.0f GB", diskUsedBytes / gb, diskTotalBytes / gb)
    }

    /// 对齐 Mac `DashboardFormat.speed`：后端单位为 KB/s，低于 1024 显示 KB/s，高于等于 1024 显示 MB/s
    static func formatSpeed(kbps: Double) -> String {
        let val = max(0, kbps)
        if val < 1024.0 {
            return String(format: "%.1f KB/s", val)
        }
        return String(format: "%.2f MB/s", val / 1024.0)
    }

    var uploadSpeedText: String { Self.formatSpeed(kbps: uploadSpeedKBps) }
    var downloadSpeedText: String { Self.formatSpeed(kbps: downloadSpeedKBps) }

    private static func dbl(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> Double {
        if let v = try? c.decode(Double.self, forKey: k) { return v }
        if let v = try? c.decode(Int64.self, forKey: k) { return Double(v) }
        if let v = try? c.decode(Int.self, forKey: k) { return Double(v) }
        return 0
    }
}

struct TenantPortrait: Decodable, Equatable, Sendable {
    var totalMainTenants: Int = 0
    var activeCount: Int = 0
    var invalidCount: Int = 0
    var upgradedCount: Int = 0
    var freeCount: Int = 0
    var corporateCount: Int = 0
    var personalCount: Int = 0
    var oldHalfYearCount: Int = 0
    var oldOneYearCount: Int = 0
    var multiRegionCount: Int = 0

    enum CodingKeys: String, CodingKey {
        case totalMainTenants, activeCount, invalidCount, inactiveCount
        case upgradedCount, freeCount, corporateCount, personalCount
        case oldHalfYearCount, overHalfYearCount, oldOneYearCount, overOneYearCount
        case multiRegionCount
    }

    init(
        activeCount: Int = 0,
        invalidCount: Int = 0,
        upgradedCount: Int = 0,
        freeCount: Int = 0,
        corporateCount: Int = 0,
        personalCount: Int = 0,
        oldHalfYearCount: Int = 0,
        oldOneYearCount: Int = 0,
        multiRegionCount: Int = 0
    ) {
        self.totalMainTenants = activeCount + invalidCount
        self.activeCount = activeCount
        self.invalidCount = invalidCount
        self.upgradedCount = upgradedCount
        self.freeCount = freeCount
        self.corporateCount = corporateCount
        self.personalCount = personalCount
        self.oldHalfYearCount = oldHalfYearCount
        self.oldOneYearCount = oldOneYearCount
        self.multiRegionCount = multiRegionCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let total = Self.i(c, .totalMainTenants)
        let inactive = Self.i(c, .inactiveCount) ?? Self.i(c, .invalidCount) ?? 0
        let explicitActive = Self.i(c, .activeCount)

        totalMainTenants = total ?? (explicitActive ?? 0)
        invalidCount = inactive
        // 真实后端 /boot/tenant-portrait 中 totalMainTenants 即有效主账号数，inactiveCount 为失效数（互不重叠）
        if let explicitActive {
            activeCount = explicitActive
        } else if let total {
            activeCount = max(0, total)
        } else {
            activeCount = 0
        }

        upgradedCount = Self.i(c, .upgradedCount) ?? 0
        freeCount = Self.i(c, .freeCount) ?? 0
        corporateCount = Self.i(c, .corporateCount) ?? 0
        personalCount = Self.i(c, .personalCount) ?? 0
        oldHalfYearCount = Self.i(c, .overHalfYearCount) ?? Self.i(c, .oldHalfYearCount) ?? 0
        oldOneYearCount = Self.i(c, .overOneYearCount) ?? Self.i(c, .oldOneYearCount) ?? 0
        multiRegionCount = Self.i(c, .multiRegionCount) ?? 0
    }

    private static func i(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> Int? {
        if let v = try? c.decode(Int.self, forKey: k) { return v }
        if let v = try? c.decode(Int64.self, forKey: k) { return Int(v) }
        if let v = try? c.decode(Double.self, forKey: k) { return Int(v) }
        return nil
    }

    var totalValid: Int { max(1, activeCount) }
    var upgradedPercent: Double { Double(upgradedCount) / Double(totalValid) * 100 }
    var oldHalfYearPercent: Double { Double(oldHalfYearCount) / Double(totalValid) * 100 }
    var multiRegionPercent: Double { Double(multiRegionCount) / Double(totalValid) * 100 }
}

// MARK: - 实例列表与详情（/oci/list/json）

struct InstanceItem: Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var instanceId: String
    var displayName: String
    var regionCode: String
    var regionFlag: String
    var availabilityDomain: String
    var tenantName: String
    var shape: String
    var architecture: String
    var state: String
    var ocpus: Int
    var memoryInGBs: Int
    var bootVolumeSizeInGBs: Int
    var vpusPerGB: Int
    var publicIp: String
    var ipv6Address: String
    var timeCreated: String
    var ipQualityScore: Int
    var probeLatencyMs: Int
    var tenantId: Int64 = 0
    var bootVolumeId: String = ""
    var remark: String = ""

    var isRunning: Bool { state.uppercased() == "RUNNING" }
    var hasIpv6: Bool {
        let s = ipv6Address.trimmingCharacters(in: .whitespacesAndNewlines)
        return !s.isEmpty && s != "—" && s != "-"
    }

    static func decodeList(from data: Data) throws -> [InstanceItem] {
        let content: [[String: Any]]
        if let root = JSONParse.object(data), let arr = root["content"] as? [[String: Any]] {
            content = arr
        } else if let root = JSONParse.object(data), let inner = root["data"] as? [String: Any], let arr = inner["content"] as? [[String: Any]] {
            content = arr
        } else if let arr = JSONParse.array(data) {
            content = arr
        } else {
            throw APIError.decoding("实例列表格式无效")
        }

        return content.map { m in
            let reg = JSONParse.nonEmptyString(m["regionCode"])
                ?? JSONParse.nonEmptyString(m["regionName"])
                ?? "unknown"
            let shape = JSONParse.nonEmptyString(m["shape"]) ?? "VM.Standard.A1.Flex"
            let arch = JSONParse.nonEmptyString(m["architecture"]) ?? (shape.contains("A1") ? "ARM64" : "x86_64")
            return InstanceItem(
                id: JSONParse.nonEmptyString(m["id"]) ?? UUID().uuidString,
                instanceId: JSONParse.string(m["instanceId"]),
                displayName: JSONParse.nonEmptyString(m["displayName"]) ?? "instance",
                regionCode: reg,
                regionFlag: Self.flag(for: reg),
                availabilityDomain: JSONParse.nonEmptyString(m["availabilityDomain"]) ?? "AD-1",
                tenantName: JSONParse.nonEmptyString(m["tenancyName"])
                    ?? JSONParse.nonEmptyString(m["userName"])
                    ?? "默认租户",
                shape: shape,
                architecture: arch,
                state: JSONParse.nonEmptyString(m["state"]) ?? "RUNNING",
                ocpus: max(1, JSONParse.int(m["ocpus"])),
                memoryInGBs: max(1, JSONParse.int(m["memoryInGBs"])),
                bootVolumeSizeInGBs: max(0, JSONParse.int(m["bootVolumeSizeInGBs"])),
                vpusPerGB: JSONParse.int(m["vpusPerGB"]),
                publicIp: JSONParse.string(m["publicIps"]),
                ipv6Address: JSONParse.string(m["ipv6Addresses"]),
                timeCreated: JSONParse.nonEmptyString(m["createTime"])
                    ?? JSONParse.nonEmptyString(m["timeCreated"])
                    ?? "—",
                ipQualityScore: max(0, JSONParse.int(m["ipQualityScore"])),
                probeLatencyMs: max(0, JSONParse.int(m["latencyMs"])),
                tenantId: JSONParse.int64(m["tenantId"]),
                bootVolumeId: JSONParse.string(m["bootVolumeId"]),
                remark: JSONParse.string(m["remark"])
            )
        }
    }

    static func flag(for region: String) -> String {
        let r = region.lowercased()
        if r.contains("tokyo") || r.contains("osaka") || region.contains("东京") || region.contains("大阪") { return "🇯🇵" }
        if r.contains("singapore") || region.contains("新加坡") { return "🇸🇬" }
        if r.contains("seoul") || r.contains("chuncheon") || region.contains("首尔") || region.contains("春川") { return "🇰🇷" }
        if r.contains("frankfurt") || region.contains("法兰克福") { return "🇩🇪" }
        if r.contains("us-") || region.contains("圣何塞") || region.contains("凤凰城") || region.contains("阿什本") || region.contains("芝加哥") || region.contains("美") { return "🇺🇸" }
        if r.contains("uk-") || region.contains("伦敦") || region.contains("纽波特") { return "🇬🇧" }
        if r.contains("ca-") || region.contains("多伦多") || region.contains("蒙特利尔") { return "🇨🇦" }
        if r.contains("sa-") || region.contains("圣保罗") || region.contains("圣地亚哥") { return "🇧🇷" }
        if r.contains("ap-sydney") || r.contains("ap-melbourne") || region.contains("悉尼") || region.contains("墨尔本") { return "🇦🇺" }
        if r.contains("eu-paris") || r.contains("eu-marseille") || region.contains("巴黎") || region.contains("马赛") { return "🇫🇷" }
        if r.contains("eu-amsterdam") || region.contains("阿姆斯特丹") { return "🇳🇱" }
        if r.contains("eu-milan") || region.contains("米兰") || region.contains("都灵") { return "🇮🇹" }
        if r.contains("eu-madrid") || region.contains("马德里") { return "🇪🇸" }
        if r.contains("eu-zurich") || region.contains("苏黎世") { return "🇨🇭" }
        if r.contains("eu-stockholm") || region.contains("斯德哥尔摩") { return "🇸🇪" }
        if r.contains("ap-mumbai") || r.contains("ap-hyderabad") || region.contains("孟买") || region.contains("海得拉巴") { return "🇮🇳" }
        if r.contains("me-dubai") || r.contains("me-abudhabi") || region.contains("迪拜") || region.contains("阿布扎比") { return "🇦🇪" }
        return "🌐"
    }

    /// 将后端可能替换为中文名的区域文本还原为标准 OCI 区域代码（如 "新加坡" -> "ap-singapore-1"）
    static func canonicalRegionCode(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let lower = trimmed.lowercased()
        // 已经是标准 OCI 区域代码（如 ap-singapore-1 / us-sanjose-1 / eu-frankfurt-1 / uk-london-1）
        if lower.range(of: #"^[a-z]{2}-[a-z0-9]+-\d+$"#, options: .regularExpression) != nil {
            return lower
        }
        let cnMap: [(keyword: String, code: String)] = [
            ("新加坡", "ap-singapore-1"),
            ("首尔", "ap-seoul-1"),
            ("春川", "ap-chuncheon-1"),
            ("东京", "ap-tokyo-1"),
            ("大阪", "ap-osaka-1"),
            ("圣何塞", "us-sanjose-1"),
            ("凤凰城", "us-phoenix-1"),
            ("阿什本", "us-ashburn-1"),
            ("芝加哥", "us-chicago-1"),
            ("法兰克福", "eu-frankfurt-1"),
            ("阿姆斯特丹", "eu-amsterdam-1"),
            ("伦敦", "uk-london-1"),
            ("纽波特", "uk-cardiff-1"),
            ("加的夫", "uk-cardiff-1"),
            ("苏黎世", "eu-zurich-1"),
            ("斯德哥尔摩", "eu-stockholm-1"),
            ("巴黎", "eu-paris-1"),
            ("马赛", "eu-marseille-1"),
            ("米兰", "eu-milan-1"),
            ("马德里", "eu-madrid-1"),
            ("多伦多", "ca-toronto-1"),
            ("蒙特利尔", "ca-montreal-1"),
            ("悉尼", "ap-sydney-1"),
            ("墨尔本", "ap-melbourne-1"),
            ("孟买", "ap-mumbai-1"),
            ("海得拉巴", "ap-hyderabad-1"),
            ("圣保罗", "sa-saopaulo-1"),
            ("维涅杜", "sa-vinhedo-1"),
            ("圣地亚哥", "sa-santiago-1"),
            ("波哥大", "sa-bogota-1"),
            ("迪拜", "me-dubai-1"),
            ("阿布扎比", "me-abudhabi-1"),
            ("吉达", "me-jeddah-1"),
            ("耶路撒冷", "il-jerusalem-1"),
            ("约翰内斯堡", "af-johannesburg-1"),
            ("克雷塔罗", "mx-queretaro-1"),
            ("蒙特雷", "mx-monterrey-1")
        ]
        for pair in cnMap where trimmed.contains(pair.keyword) {
            return pair.code
        }
        return trimmed
    }
}

// MARK: - 抢机任务（/boot/fullBootList/json）

enum BootTaskStatus: String, Sendable {
    case running = "运行中"
    case backoff = "容量避让中"
    case queued = "排队等待"
    case done = "已完成"
}

struct BootTaskItem: Identifiable, Equatable, Hashable, Sendable {
    var id: Int64
    var tenantName: String
    var taskName: String
    var regionCode: String
    var regionFlag: String
    var availabilityDomains: String
    var architecture: String
    var specSummary: String
    var status: BootTaskStatus
    var yesterdayAttempts: Int
    var todayAttempts: Int
    var failCount: Int
    var successCount: Int
    var loopIntervalSeconds: Int
    var schedulePolicy: String
    var warningNote: String?
    // 编辑既有任务所需的真实后端字段（对接 /boot/updateBoot）
    var tenantId: Int64 = 0
    var ocpu: Int = 4
    var memoryGB: Int = 24
    var diskGB: Int = 100
    var dayGap: String = ""
    var rootPassword: String = ""

    var isRunning: Bool { status == .running || status == .backoff }
}

// MARK: - 实时开机日志（/system/openLogs/json & /system/streamLogs）

enum LogLevel: String, CaseIterable, Sendable {
    case all = "全部"
    case success = "SUCCESS"
    case warn = "WARN"
    case error = "ERROR"
    case info = "INFO"
}

struct OpenLogEntry: Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var timestamp: String
    var level: LogLevel
    var source: String
    var message: String
}

// MARK: - 租户管理（/tenants/list/json）

struct TenantItem: Identifiable, Equatable, Hashable, Sendable {
    var id: Int64
    var name: String
    var email: String
    var regionCode: String
    var regionFlag: String
    var isHomeRegion: Bool
    var isActive: Bool
    var latencyMs: Int
    var proxyBound: Bool
    var accountTypeLabel: String
    var activeDays: Int
    var subscribedRegionCount: Int
    var activeTaskCount: Int
    var armOcpuUsed: Int
    var armOcpuLimit: Int
    var bootVolumeUsedGB: Int
    var bootVolumeLimitGB: Int
    var estimatedMonthlyUSD: Double
    var instanceCount: Int
    var instanceSummary: String
    var publicIpSummary: String
    var errorMessage: String?
    /// 当前租户在面板中绑定的 OCI API 用户 OCID（对应后端 Tenant.tenantId，用于 IAM 页准确识别并保护当前面板用户）
    var apiUserOcid: String = ""
    /// 真实 OCI 云端租户名（对应后端 Tenant.tenancyName，受全局隐私脱敏开关控制）
    var tenancyName: String = ""
    /// 面板自定义备注别名（对应后端 CloudTenancy.defName，对齐 Web/macOS 保持可读不遮挡）
    var customAlias: String = ""

    /// 解析后的真实租户名：优先 `tenancyName`，未传入时回退 `name`
    var resolvedTenancyName: String {
        let trimmed = tenancyName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? name : trimmed
    }

    /// 独立于真实租户名的面板自定义备注别名（未设置或与真实租户名相同时返回空串）
    var distinctCustomAlias: String {
        let alias = customAlias.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !alias.isEmpty, alias != resolvedTenancyName else { return "" }
        return alias
    }

    /// 租户主展示标题：
    /// - 设置了独立自定义别名时始终展示备注别名（对齐 Web/macOS「自定义名称」列，避免脱敏后无法区分账号）；
    /// - 未设置独立自定义别名时直接展示真实租户名，并随隐私脱敏开关切换。
    func primaryDisplayTitle(isMasked: Bool) -> String {
        if !distinctCustomAlias.isEmpty {
            return distinctCustomAlias
        }
        return isMasked ? PrivacyMasker.maskName(resolvedTenancyName) : resolvedTenancyName
    }

    /// 租户卡片第二行（区域代码左侧）身份展示文案：
    /// - 存在独立自定义别名时展示真实 OCI 租户名（随隐私开关在脱敏与完整明文间切换）；
    /// - 未设置独立自定义别名（主标题已是真实租户名）时，若有真实邮箱则展示邮箱（随隐私开关切换），否则返回 nil 避免重复。
    func secondaryIdentityText(isMasked: Bool) -> String? {
        if !distinctCustomAlias.isEmpty {
            return isMasked ? PrivacyMasker.maskName(resolvedTenancyName) : resolvedTenancyName
        }
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedEmail.contains("@") {
            return isMasked ? PrivacyMasker.maskEmail(trimmedEmail) : trimmedEmail
        }
        return nil
    }
}

// MARK: - 二级工具模块数据模型（覆盖全部 27 项真实后端模块）

struct AiMessageItem: Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var isUser: Bool
    var content: String
    var latencyText: String?
}

struct AiModelToggleItem: Identifiable, Equatable, Sendable {
    var id: String
    var vendor: String
    var contextLabel: String
    var enabled: Bool
}

struct ProxyNodeItem: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var protocolType: String
    var endpoint: String
    var latencyMs: Int?
    var boundTenants: Int
    var modeLabel: String
    var isOnline: Bool
    var customName: String = ""
    var proxyUsername: String = ""
    var tenantLabel: String = ""
    var location: String = ""
    var lastExitIp: String = ""
    var lastCheckedAt: String = ""
    var lastCheckError: String = ""
    var availableStatus: Int = 1
}

struct RegionHealthItem: Identifiable, Equatable, Sendable {
    var id: String
    var flag: String
    var name: String
    var code: String
    var area: String
    var latencyMs: Int
    var hasStockToday: Bool
}

struct NetworkProbeItem: Identifiable, Equatable, Sendable {
    var id: String
    var instanceName: String
    var ip: String
    var protocols: String
    var latencyMs: Int
    var packetLossText: String
    var jitterText: String
    var trend: [Double]
}

struct DnsZoneItem: Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var name: String
    var status: String = "active"
}

struct DomainProviderConfigModel: Equatable, Sendable {
    var cfEnabled: Bool = false
    var cfApiToken: String = ""
    var cfEmail: String = ""
    var cfZoneId: String = ""
    var eoEnabled: Bool = false
    var eoSecretId: String = ""
    var eoSecretKey: String = ""
    var eoRegion: String = "ap-guangzhou"
}

struct DnsRecordItem: Identifiable, Equatable, Sendable {
    var id: String
    var recordType: String
    var host: String
    var value: String
    var proxied: Bool
    var ttl: String
    var linkedTarget: String
}

struct StorageVolumeItem: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var kindLabel: String
    var sizeGB: Int
    var attachedInstance: String
    var vpu: Int
}

struct NotifyChannelItem: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var subtitle: String
    var eventsLabel: String
    var systemImage: String
    var enabled: Bool
}

struct MfaVaultItem: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var issuer: String
    var secretBase32: String
}

struct MemoItem: Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var title: String
    var preview: String
    var updatedAt: String
    var pinned: Bool
    var summary: String = ""
    var content: String = ""
}

struct ApiTokenItem: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var createdAt: String
    var expiryLabel: String
    var maskedToken: String
    var fullToken: String
    var enabled: Bool
}

// MARK: - 方案 B：公网 IP 纯净度体检模型（/api/oci/ip-reputation）

struct IpReputationSnapshot: Equatable, Sendable {
    var ip: String = ""
    var score: Int? = nil
    var scoreLevel: String = ""
    var ipType: String = ""
    var isNative: Bool? = nil
    var nativeLabel: String = ""
    var countryCode: String = ""
    var countryName: String = ""
    var city: String = ""
    var asn: String = ""
    var org: String = ""
    var abuseScore: Int? = nil
    var riskLevel: String = ""
    var riskEvaluated: Bool = false
    var isDatacenter: Bool = false
    var isProxy: Bool = false
    var isVpn: Bool = false
    var isTor: Bool = false
    var isAbuser: Bool = false
    var provider: String = ""
    var cached: Bool = false
    var checkedAt: String = ""
    var loaded: Bool = false
}

// MARK: - F1：站内消息中心模型（/sysMessage/*）

struct SystemMessageItem: Identifiable, Equatable, Hashable, Sendable {
    var id: Int64
    var businessId: String
    var messageType: String
    var subject: String
    var content: String
    var isRead: Bool
    var timeText: String
}

struct SystemMessagePageResult: Equatable, Sendable {
    var items: [SystemMessageItem]
    var totalElements: Int
    var totalPages: Int
}

// MARK: - F2：租户区域与订阅管理模型（/tenants/regionList/json, /subscribed-regions-data, /unsubscribed-regions）

struct TenantRegionRecord: Identifiable, Equatable, Hashable, Sendable {
    var id: Int64
    var regionCode: String
    var regionName: String
    var regionFlag: String
    var isHomeRegion: Bool
    var status: String
    var instanceCount: Int
    var activeTaskCount: Int
    var armSummary: String
}

struct UnsubscribedRegionRecord: Identifiable, Equatable, Hashable, Sendable {
    var id: String { regionCode }
    var regionCode: String
    var regionKey: String
    var regionName: String
    var regionFlag: String
    var areaLabel: String
}

struct TenantRegionSummaryModel: Equatable, Sendable {
    var totalRegions: Int = 0
    var subscribedRegions: Int = 0
    var unsubscribedRegions: Int = 0
}

// MARK: - F3：租户安全规则与端口放行模型（/tenants/security-rules）

struct SecurityRuleRecord: Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var direction: String // "ingress" | "egress"
    var protocolName: String // "TCP" | "UDP" | "ICMP" | "ALL"
    var sourceCidr: String
    var ports: String
    var icmpType: String
    var description: String
    var warning: String?
}

// MARK: - F4：实例完整 VNIC 附属网卡管理模型（/oci/vnic/*）

struct VnicAttachmentDetailItem: Identifiable, Equatable, Hashable, Sendable {
    var id: String { vnicId }
    var vnicId: String
    var displayName: String
    var isPrimary: Bool
    var privateIp: String
    var publicIp: String
    var subnetId: String
    var lifecycleState: String
    var ipv6Addresses: [String]
}

struct InstanceVnicFullData: Equatable, Sendable {
    var vnics: [VnicAttachmentDetailItem] = []
    var totalVnicCount: Int = 0
    var totalIpv4Count: Int = 0
    var totalIpv6Count: Int = 0
    var defaultSubnetId: String = ""
    var loaded: Bool = false
}

// MARK: - F5：租户 IAM 用户与 API 密钥模型（/tenants/oracle-users*）

struct OciIamUserRecord: Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var name: String
    var description: String
    var email: String
    var domain: String = "Default"
    var lifecycleState: String
    var isInactive: Bool
    var canUseConsolePassword: Bool
    var canUseApiKeys: Bool
    var canUseAuthTokens: Bool
    var canUseCustomerSecretKeys: Bool
    var canManage: Bool = false
    var canResetPassword: Bool = false
    var canDelete: Bool = false
    var isCurrentPanelUser: Bool
}

struct OciUserApiKeyRecord: Identifiable, Equatable, Hashable, Sendable {
    var id: String { fingerprint }
    var keyId: String
    var fingerprint: String
    var lifecycleState: String
    var timeCreated: String
    var isCurrentPanelKey: Bool
    var deletable: Bool = true
    var protectedReason: String = ""
}

struct OciUserCredentialsSnapshot: Equatable, Sendable {
    var secretKeysCount: Int = 0
    var authTokensCount: Int = 0
    var canUseConsole: Bool = false
    var canUseApiKeys: Bool = false
    var summaryNote: String = ""
}
