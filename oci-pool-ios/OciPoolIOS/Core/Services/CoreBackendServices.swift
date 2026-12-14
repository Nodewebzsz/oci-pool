import Foundation

// MARK: - 实时后端扩展模型（SSH / RunCommand / 镜像 / 租户配额与费用审计）

struct InstanceSSHConfig: Equatable, Sendable {
    var username: String = "root"
    var host: String = ""
    var port: String = "22"
    var password: String = ""
}

struct RunCommandExecutionItem: Identifiable, Equatable, Sendable {
    var id: String { commandId }
    var commandId: String
    var instanceId: String
    var displayName: String
    var deliveryState: String
    var lifecycleState: String
    var timeCreated: String
    var timeUpdated: String
    var exitCode: Int?
    var message: String
    var outputText: String

    var isRunning: Bool {
        let s = lifecycleState.uppercased()
        return s == "ACCEPTED" || s == "IN_PROGRESS"
    }
}

struct SystemImageOption: Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var displayName: String
    var operatingSystem: String
    var operatingSystemVersion: String
}

struct TenantQuotaRecord: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var serviceName: String
    var used: Double
    var limit: Double
    var available: Double
    var found = true
    var stale = false

    var ratio: Double {
        guard limit > 0 else { return 0 }
        return min(1.0, max(0, used / limit))
    }
}

struct TenantQuotaPage: Sendable {
    let items: [TenantQuotaRecord]
    let source: String?
    var cacheMode: QuotaCacheMode?
    let cachedAt: Int64
    let stale: Bool
    let partial: Bool
    let refreshing: Bool
    let ociCalls: Int?
}

enum QuotaCacheMode: String, Decodable, CaseIterable, Sendable {
    case economical, smart, realtime
}

struct QuotaCacheSettings: Decodable, Equatable, Sendable {
    let mode: QuotaCacheMode
    let catalogDays: Int
    let usageMinutes: Int

    var isValid: Bool {
        (1...365).contains(catalogDays) && (1...525600).contains(usageMinutes)
    }
}

struct QuotaCacheStats: Decodable, Sendable {
    let settings: QuotaCacheSettings
    let snapshots: Int
    let bytes: Int64
    let lastSync: Int64
    let ociCalls: Int
}

enum QuotaCacheScope: Sendable {
    case tenant(Int64)
    case all
}

struct TenantCostRecord: Identifiable, Equatable, Sendable {
    var id: String
    var service: String
    var amount: Double
    var currency: String
    var startTime: String
}

struct TenantAuditLogRecord: Identifiable, Equatable, Sendable {
    var id: String
    var eventTime: String
    var eventName: String
    var source: String
    var status: String
    var principalName: String
}

// MARK: - 1. 系统监控服务（/boot/dashboard-stats, /boot/stats, /boot/tenant-portrait, /system/openLogs/json）

struct DashboardBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func fetchDashboardStats() async throws -> DashboardStats {
        let raw = try await client.getJSON(baseURL, path: "/boot/dashboard-stats")
        return try JSONParse.decodeEnvelope(DashboardStats.self, from: raw)
    }

    func fetchSystemMetrics() async throws -> SystemMetrics {
        let raw = try await client.getJSON(baseURL, path: "/boot/stats")
        return try JSONParse.decodeEnvelope(SystemMetrics.self, from: raw)
    }

    func fetchTenantPortrait() async throws -> TenantPortrait {
        let raw = try await client.getJSON(baseURL, path: "/boot/tenant-portrait")
        return try JSONParse.decodeEnvelope(TenantPortrait.self, from: raw)
    }

    func fetchOpenLogLines(lines: Int = 200) async throws -> [OpenLogEntry] {
        let raw = try await client.getJSON(baseURL, path: "/system/openLogs/json", query: ["lines": "\(lines)"])
        let rawLines = Self.extractLines(from: raw)
        return rawLines.map { Self.parseLogLine($0) }
    }

    static func extractLines(from raw: Data) -> [String] {
        if let obj = JSONParse.object(raw) {
            if let arr = obj["lines"] as? [String] { return arr }
            if let arr = obj["data"] as? [String] { return arr }
            if let inner = obj["data"] as? [String: Any], let arr = inner["lines"] as? [String] { return arr }
        }
        if let arr = try? JSONDecoder().decode([String].self, from: raw) {
            return arr
        }
        return []
    }

    /// 解析后端单行开机/系统日志为结构化条目（对齐 Web `appendBootLogLine` 与 Mac `ActivityLog.parse`，同步清洗 ANSI 转义色码）
    static func parseLogLine(_ rawLine: String) -> OpenLogEntry {
        var text = rawLine.replacingOccurrences(
            of: "\u{001B}\\[[0-9;?]*[A-Za-z]",
            with: "",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: "\\[(?:\\d+;)*\\d+m",
            with: "",
            options: .regularExpression
        )
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var level: LogLevel = .info

        let lower = text.lowercased()
        if lower.contains("[success]") || lower.contains("开机成功") || lower.contains("succeed") {
            level = .success
            text = text.replacingOccurrences(of: "[success]", with: "", options: .caseInsensitive)
        } else if lower.contains("[error]") || lower.contains(" error ") || lower.contains("失败") || lower.contains("exception") {
            level = .error
            text = text.replacingOccurrences(of: "[error]", with: "", options: .caseInsensitive)
        } else if lower.contains("[warn]") || lower.contains(" warn ") || lower.contains("out of host capacity") || lower.contains("429") || lower.contains("toomanyrequests") {
            level = .warn
            text = text.replacingOccurrences(of: "[warn]", with: "", options: .caseInsensitive)
        }

        // 提取 HH:mm:ss 时间戳
        var timestamp = Self.currentClock()
        if let range = text.range(of: #"\d{2}:\d{2}:\d{2}"#, options: .regularExpression) {
            timestamp = String(text[range])
        }

        var source = "oci-server"
        if let bracket = text.range(of: #"\[([^\]]+)\]"#, options: .regularExpression) {
            let candidate = String(text[bracket]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            if !candidate.isEmpty && candidate.count <= 28 {
                source = candidate
            }
        }

        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return OpenLogEntry(
            timestamp: timestamp,
            level: level,
            source: source,
            message: cleaned.isEmpty ? rawLine : cleaned
        )
    }

    private static func currentClock() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date())
    }
}

// MARK: - 2. 实例、SSH 配置与 RunCommand 服务（/oci/*, /api/oci/run-command/*）

struct InstancesBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func list(page: Int = 0, size: Int = 200, tenantId: String? = nil) async throws -> [InstanceItem] {
        var q: [String: String] = ["page": "\(page)", "size": "\(size)"]
        if let tenantId, !tenantId.isEmpty { q["tenantId"] = tenantId }
        let raw = try await client.getJSON(baseURL, path: "/oci/list/json", query: q)
        return try InstanceItem.decodeList(from: raw)
    }

    func startInstance(localId: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/startInstance", body: ["instanceId": localId])
        return try JSONParse.ensureSuccess(raw, fallback: "实例启动指令已下发")
    }

    func stopInstance(localId: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/stopInstance", body: ["instanceId": localId])
        return try JSONParse.ensureSuccess(raw, fallback: "实例停止指令已下发")
    }

    /// 真实后端 `OciController.java:298` 为 `GET /oci/changeIp?tenantId=<Long>`（也兼容 `POST /oci/changeSpecIp`）
    func changeIp(localId: String) async throws -> String {
        guard let idNum = Int64(localId) else {
            throw APIError.serverMessage("实例 ID 无效，无法换 IP")
        }
        let raw = try await client.getJSON(baseURL, path: "/oci/changeIp", query: ["tenantId": "\(idNum)"], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "公网 IP 切换成功")
    }

    func changeSpecIp(localId: String, cidrRanges: [String] = []) async throws -> String {
        guard let idNum = Int64(localId) else {
            throw APIError.serverMessage("实例 ID 无效")
        }
        let raw = try await client.postJSON(
            baseURL,
            path: "/oci/changeSpecIp",
            body: ["tenantId": idNum, "cidrRanges": cidrRanges],
            longTimeout: true
        )
        return try JSONParse.ensureSuccess(raw, fallback: "弹性公网 IP 切换成功")
    }

    func enableIpv6(localId: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/enableIpv6", body: ["tenantId": localId], longTimeout: true)
        let msg = try JSONParse.ensureSuccess(raw, fallback: "IPv6 已开启")
        if let obj = JSONParse.object(raw),
           let details = obj["details"] as? [String: Any],
           let ip = JSONParse.nonEmptyString(details["ipv6Address"]) {
            return "\(msg)：\(ip)"
        }
        return msg
    }

    func updateName(localId: String, newName: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/updateName", body: [
            "instanceId": localId,
            "newName": newName
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "实例名称已更新")
    }

    func updateConfig(localId: String, cpu: Int, memory: Int) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/updateConfig", body: [
            "instanceId": localId,
            "cpu": cpu,
            "memory": memory
        ], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "实例规格配置已更新")
    }

    func updateBootVolume(localId: String, sizeGB: Int64) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/updateBootVolume", body: [
            "instanceId": localId,
            "bootVolumeSize": sizeGB,
            "expand": true
        ], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "引导卷容量已更新")
    }

    func updateVpu(bootVolumeId: String, tenantId: String, instanceDetailId: String, vpus: Int) async throws -> String {
        guard !bootVolumeId.isEmpty else {
            throw APIError.serverMessage("引导卷 ID 为空，请先同步租户实例信息")
        }
        var body: [String: Any] = ["vpusPerGB": vpus, "tenantId": tenantId]
        if let idNum = Int64(instanceDetailId) {
            body["instanceDetailId"] = idNum
        }
        let raw = try await client.putJSON(baseURL, path: "/tenants/update-volumes/\(bootVolumeId)", body: body)
        return try JSONParse.ensureSuccess(raw, fallback: "引导卷 VPU 性能档位已更新")
    }

    func sendTerminateCode(localId: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/sendVerificationCode", body: ["instanceId": localId])
        return try JSONParse.ensureSuccess(raw, fallback: "销毁验证码已发送")
    }

    func terminateInstance(localId: String, code: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/terminateInstance", body: [
            "instanceId": localId,
            "verificationCode": code
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "实例销毁请求已提交")
    }

    // MARK: - SSH 凭据与 RunCommand

    func loadSSHConfig(localId: String) async throws -> InstanceSSHConfig {
        let raw = try await client.getJSON(baseURL, path: "/oci/ssh/config/\(localId)")
        guard let obj = JSONParse.object(raw),
              let ok = obj["success"] as? Bool, ok,
              let data = obj["data"] as? [String: Any] else {
            return InstanceSSHConfig()
        }
        var cfg = InstanceSSHConfig()
        cfg.username = JSONParse.nonEmptyString(data["username"]) ?? "root"
        cfg.host = JSONParse.string(data["host"])
        cfg.port = JSONParse.nonEmptyString(data["port"]) ?? "22"
        cfg.password = JSONParse.nonEmptyString(data["sshPassword"]) ?? JSONParse.string(data["password"])
        return cfg
    }

    func saveSSHConfig(localId: String, username: String, port: String, password: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/ssh/config", body: [
            "instanceId": localId,
            "username": username,
            "port": port,
            "password": password
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "SSH 配置已保存")
    }

    func listRunCommandExecutions(instanceId: String, limit: Int = 20) async throws -> [RunCommandExecutionItem] {
        let raw = try await client.getJSON(baseURL, path: "/api/oci/run-command/executions", query: [
            "instanceId": instanceId,
            "limit": "\(limit)"
        ])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "查询远程命令历史失败")
        let obj = JSONParse.object(inner) ?? [:]
        let arr = obj["executions"] as? [[String: Any]] ?? []
        return arr.map(Self.parseRunCommand)
    }

    func executeRunCommand(instanceId: String, displayName: String, scriptText: String, timeoutSeconds: Int = 300) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/api/oci/run-command/execute", body: [
            "instanceId": instanceId,
            "displayName": displayName,
            "scriptText": scriptText,
            "timeoutSeconds": timeoutSeconds
        ])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "下发远程命令失败")
        let obj = JSONParse.object(inner) ?? [:]
        return JSONParse.string(obj["commandId"])
    }

    func getRunCommandExecution(instanceId: String, commandId: String) async throws -> RunCommandExecutionItem {
        let raw = try await client.getJSON(baseURL, path: "/api/oci/run-command/execution", query: [
            "instanceId": instanceId,
            "commandId": commandId
        ])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "查询命令输出失败")
        return Self.parseRunCommand(JSONParse.object(inner) ?? [:])
    }

    private static func parseRunCommand(_ d: [String: Any]) -> RunCommandExecutionItem {
        RunCommandExecutionItem(
            commandId: JSONParse.string(d["commandId"]),
            instanceId: JSONParse.string(d["instanceId"]),
            displayName: JSONParse.nonEmptyString(d["displayName"]) ?? "run-command",
            deliveryState: JSONParse.string(d["deliveryState"]),
            lifecycleState: JSONParse.string(d["lifecycleState"]),
            timeCreated: JSONParse.dateString(d["timeCreated"]),
            timeUpdated: JSONParse.dateString(d["timeUpdated"]),
            exitCode: (d["exitCode"] as? NSNumber)?.intValue,
            message: JSONParse.string(d["message"]),
            outputText: JSONParse.string(d["outputText"])
        )
    }
}

// MARK: - 3. 抢机任务与新建开机服务（/boot/*, /tenants/querySystemImages, /tenants/boot/save）

struct BootBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func list(page: Int = 0, size: Int = 100, tenantId: String? = nil) async throws -> [BootTaskItem] {
        var q: [String: String] = ["page": "\(page)", "size": "\(size)"]
        if let tenantId, !tenantId.isEmpty { q["tenantId"] = tenantId }
        let raw = try await client.getJSON(baseURL, path: "/boot/fullBootList/json", query: q)
        return Self.parseBootList(raw)
    }

    /// 真实后端 `OpenBootController.java:139`：`GET /boot/startBoot?bootId=<Long>`
    func startBoot(bootId: Int64) async throws -> String {
        let raw = try await client.getJSON(baseURL, path: "/boot/startBoot", query: ["bootId": "\(bootId)"])
        return try JSONParse.ensureSuccess(raw, fallback: "已启动抢机任务")
    }

    /// 真实后端 `OpenBootController.java:242`：`GET /boot/stopBoot?bootId=<Long>`
    func stopBoot(bootId: Int64) async throws -> String {
        let raw = try await client.getJSON(baseURL, path: "/boot/stopBoot", query: ["bootId": "\(bootId)"])
        return try JSONParse.ensureSuccess(raw, fallback: "已停止抢机任务")
    }

    /// 真实后端 `OpenBootController.java:215`：`GET /boot/manualBoot?bootId=<Long>`
    func manualBoot(bootId: Int64) async throws -> String {
        let raw = try await client.getJSON(baseURL, path: "/boot/manualBoot", query: ["bootId": "\(bootId)"])
        return try JSONParse.ensureSuccess(raw, fallback: "已触发手动探测开机")
    }

    func deleteBoot(bootId: Int64) async throws -> String {
        let raw = try await client.getJSON(baseURL, path: "/boot/deleteBoot", query: ["bootId": "\(bootId)"])
        return try JSONParse.ensureSuccess(raw, fallback: "已删除抢机任务")
    }

    func batchStart() async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/boot/batchStart")
        return try JSONParse.ensureSuccess(raw, fallback: "已批量启动抢机任务")
    }

    func batchStop() async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/boot/batchStop")
        return try JSONParse.ensureSuccess(raw, fallback: "已批量停止抢机任务")
    }

    func querySystemImages(tenantId: Int64, shapeType: String, refresh: Bool = false) async throws -> [SystemImageOption] {
        var body: [String: Any] = ["tenantId": "\(tenantId)", "shapeType": shapeType]
        if refresh { body["refresh"] = true }
        let raw = try await client.postJSON(
            baseURL,
            path: "/tenants/querySystemImages",
            body: body,
            longTimeout: true
        )
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "查询系统镜像失败")
        let arr = JSONParse.array(inner) ?? []
        return arr.compactMap { m in
            // 后端 ImageInfoRes 返回 imageId 字段，同时兼容 id 字段
            let id = JSONParse.nonEmptyString(m["imageId"]) ?? JSONParse.nonEmptyString(m["id"]) ?? ""
            guard !id.isEmpty else { return nil }
            let os = JSONParse.nonEmptyString(m["operatingSystem"]) ?? "Canonical Ubuntu"
            let ver = JSONParse.nonEmptyString(m["operatingSystemVersion"]) ?? "24.04"
            let name = JSONParse.nonEmptyString(m["displayName"]) ?? "\(os) \(ver)"
            return SystemImageOption(id: id, displayName: name, operatingSystem: os, operatingSystemVersion: ver)
        }
    }

    /// 真实后端新建抢机配置：`POST /tenants/boot/save` (`application/x-www-form-urlencoded`)
    func saveBootInstance(fields: [String: String]) async throws -> String {
        let raw = try await client.postForm(baseURL, path: "/tenants/boot/save", fields: fields)
        return try JSONParse.ensureSuccess(raw, fallback: "抢机配置已创建")
    }

    /// 真实后端编辑既有抢机任务配置（对齐 Mac `BootService.updateBoot`）：`POST /boot/updateBoot`
    func updateBoot(
        id: Int64,
        ocpu: Int,
        memory: Int,
        disk: Int,
        loopTime: Int,
        rootPassword: String,
        dayGap: String
    ) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/boot/updateBoot", body: [
            "id": "\(id)",
            "ocpu": ocpu,
            "memory": memory,
            "disk": disk,
            "loopTime": loopTime,
            "rootPassword": rootPassword,
            "dayGap": dayGap
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "抢机任务配置已更新")
    }

    static func parseBootList(_ raw: Data) -> [BootTaskItem] {
        let content: [[String: Any]]
        if let root = JSONParse.object(raw), let arr = root["content"] as? [[String: Any]] {
            content = arr
        } else if let root = JSONParse.object(raw), let data = root["data"] as? [String: Any], let arr = data["content"] as? [[String: Any]] {
            content = arr
        } else if let arr = JSONParse.array(raw) {
            content = arr
        } else {
            return []
        }

        return content.map { m in
            let id = JSONParse.int64(m["id"])
            let tenantName = JSONParse.nonEmptyString(m["tenancyName"])
                ?? JSONParse.nonEmptyString(m["defName"])
                ?? JSONParse.nonEmptyString(m["userName"])
                ?? "租户 #\(JSONParse.int64(m["tenantId"]))"
            let region = JSONParse.nonEmptyString(m["regionName"])
                ?? JSONParse.nonEmptyString(m["region"])
                ?? "default"
            let arch = JSONParse.nonEmptyString(m["architecture"]) ?? "ARM"
            let ocpu = max(1, JSONParse.int(m["ocpu"]))
            let memory = max(1, JSONParse.int(m["memory"]))
            let disk = max(47, JSONParse.int(m["disk"]))
            let loop = max(10, JSONParse.int(m["loopTime"]))
            let dayGap = JSONParse.string(m["dayGap"])
            let range = DayGapRange.parse(dayGap)
            let policyLabel = range.allDay ? "全天执行 00:00–24:00" : String(format: "%02d:00–%02d:00", range.startHour, range.endHour)

            let rawStatus = JSONParse.int(m["status"])
            let executing = JSONParse.int(m["executingCount"])
            let success = JSONParse.int(m["successCount"])
            let fail = JSONParse.int(m["failCount"])
            let status: BootTaskStatus
            if rawStatus == 2 || (executing == 0 && success > 0 && rawStatus != 1) {
                status = .done
            } else if rawStatus == 1 || executing > 0 {
                status = fail > 100 ? .backoff : .running
            } else {
                status = .queued
            }

            let isArm = arch.uppercased().contains("ARM")
            let shapeStr = isArm ? "VM.Standard.A1.Flex" : "VM.Standard.E2.1.Micro"
            return BootTaskItem(
                id: id,
                tenantName: tenantName,
                taskName: "\(isArm ? "A1.Flex" : "E2.Micro")-\(ocpu)C\(memory)G",
                regionCode: region,
                regionFlag: InstanceItem.flag(for: region),
                availabilityDomains: "自动轮询",
                architecture: isArm ? "ARM64 Ampere" : "AMD x86",
                specSummary: "\(shapeStr) · \(ocpu)C · \(memory)G · \(disk)G NVMe",
                status: status,
                yesterdayAttempts: JSONParse.int(m["yesterdayAttemptCount"]),
                todayAttempts: JSONParse.int(m["currentAttemptCount"]),
                failCount: fail,
                successCount: success,
                loopIntervalSeconds: loop,
                schedulePolicy: "轮询间隔 \(loop)s · 策略: \(policyLabel)",
                warningNote: status == .backoff ? "近期失败 \(fail) 次，已自动启用退避轮询保护" : nil,
                tenantId: JSONParse.int64(m["tenantId"]),
                ocpu: ocpu,
                memoryGB: memory,
                diskGB: disk,
                dayGap: dayGap,
                rootPassword: JSONParse.string(m["rootPassword"])
            )
        }
    }
}

// MARK: - 4. 租户管理与配额/费用/流量/审计服务（/tenants/*, /cost/query, /monitor/api/*）

struct TenantsBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func list(page: Int = 0, size: Int = 200, keyword: String? = nil, cloudType: Int = 1) async throws -> [TenantItem] {
        var q: [String: String] = ["page": "\(page)", "size": "\(size)", "cloudType": "\(cloudType)"]
        if let keyword, !keyword.isEmpty { q["keyword"] = keyword }
        let raw = try await client.getJSON(baseURL, path: "/tenants/list/json", query: q)
        return Self.parseTenantList(raw)
    }

    func syncOci(tenantId: Int64) async throws -> String {
        let raw = try await client.getJSON(baseURL, path: "/tenants/syncOci", query: ["tenantId": "\(tenantId)"], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "租户资源同步已完成")
    }

    /// 对齐 Web & Mac：走 `POST /tenants/import`（数组 JSON）
    func importTenant(
        customName: String,
        userOCID: String,
        fingerprint: String,
        tenancyOCID: String,
        region: String,
        privateKeyPEM: String
    ) async throws -> String {
        let hashed = tenancyOCID.utf8.reduce(7) { ($0 * 31 + Int($1)) & 0x7fffffff }
        let id = (hashed % 900_000_000) + 100_000_000
        var record: [String: Any] = [
            "id": id,
            "tenant_id": tenancyOCID,
            "user_name": userOCID,
            "fingerprint": fingerprint,
            "tenancy": tenancyOCID,
            "region": region,
            "cloud_type": 1,
            "tenancy_name": customName.isEmpty ? region : customName,
            "key_file_content": privateKeyPEM
        ]
        if !customName.isEmpty {
            record["custom_name"] = customName
        }
        let raw = try await client.postJSONArray(baseURL, path: "/tenants/import", items: [record], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "租户 API 密钥已导入并校验通过")
    }

    func fetchQuota(tenantId: Int64, service: String = "compute", refresh: Bool = false) async throws -> [TenantQuotaRecord] {
        try await fetchQuotaPage(tenantId: tenantId, service: service, refresh: refresh).items
    }

    func fetchQuotaPage(tenantId: Int64, service: String = "compute", refresh: Bool = false) async throws -> TenantQuotaPage {
        var query: [String: String] = [
            "tenantId": "\(tenantId)",
            "serviceName": service,
            "page": "0",
            "pageSize": "50"
        ]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(baseURL, path: "/tenants/quota", query: query, longTimeout: true)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "查询配额失败")
        let obj = JSONParse.object(inner) ?? [:]
        if let message = JSONParse.nonEmptyString(obj["error"]) {
            throw APIError.serverMessage(message)
        }
        guard let items = obj["items"] as? [[String: Any]]
            ?? obj["quotas"] as? [[String: Any]]
            ?? JSONParse.array(inner) else { throw APIError.invalidResponse }
        let records = items.enumerated().map { idx, m in
            let limit = JSONParse.double(m["total"] ?? m["limitValue"] ?? m["value"] ?? m["limit"])
            let used = JSONParse.double(m["used"])
            let avail = JSONParse.double(m["available"])
            return TenantQuotaRecord(
                id: JSONParse.nonEmptyString(m["name"]) ?? "quota-\(idx)",
                name: JSONParse.nonEmptyString(m["description"]) ?? JSONParse.nonEmptyString(m["name"]) ?? "Service Limit",
                serviceName: JSONParse.nonEmptyString(m["serviceName"]) ?? service,
                used: used,
                limit: limit,
                available: m["available"] == nil ? max(0, limit - used) : avail,
                found: m["found"] == nil || JSONParse.bool(m["found"]),
                stale: JSONParse.bool(m["stale"])
            )
        }
        return TenantQuotaPage(
            items: records,
            source: JSONParse.nonEmptyString(obj["source"]) ?? (JSONParse.bool(obj["cached"]) ? "DATABASE" : nil),
            cacheMode: QuotaCacheMode(rawValue: JSONParse.string(obj["cacheMode"])),
            cachedAt: JSONParse.int64(obj["cachedAt"]),
            stale: JSONParse.bool(obj["stale"]) || records.contains(where: \.stale),
            partial: JSONParse.bool(obj["partial"]) || records.contains { !$0.found },
            refreshing: JSONParse.bool(obj["refreshing"]),
            ociCalls: obj["ociCalls"] as? Int
        )
    }

    private static let quotaCachePath = "/api/system/quota-cache"

    func fetchQuotaCache() async throws -> QuotaCacheStats {
        let raw = try await client.getJSON(baseURL, path: Self.quotaCachePath)
        return try JSONParse.decodeEnvelope(QuotaCacheStats.self, from: raw)
    }

    func saveQuotaCache(_ settings: QuotaCacheSettings) async throws -> QuotaCacheStats {
        guard settings.isValid else { throw APIError.serverMessage("请检查缓存有效期") }
        let raw = try await client.postJSON(baseURL, path: Self.quotaCachePath, body: [
            "mode": settings.mode.rawValue,
            "catalogDays": settings.catalogDays,
            "usageMinutes": settings.usageMinutes
        ])
        return try JSONParse.decodeEnvelope(QuotaCacheStats.self, from: raw)
    }

    func clearQuotaCache(_ scope: QuotaCacheScope) async throws -> QuotaCacheStats {
        let body: [String: Any]
        switch scope {
        case .tenant(let id): body = ["tenantId": String(id)]
        case .all: body = ["all": true]
        }
        let raw = try await client.postJSON(baseURL, path: Self.quotaCachePath + "/clear", body: body)
        return try JSONParse.decodeEnvelope(QuotaCacheStats.self, from: raw)
    }

    func fetchCost(tenantId: Int64, startDate: String, endDate: String, refresh: Bool = false) async throws -> [TenantCostRecord] {
        var body: [String: Any] = [
            "tenantId": "\(tenantId)",
            "startDate": startDate,
            "endDate": endDate
        ]
        if refresh { body["refresh"] = true }
        let raw = try await client.postJSON(baseURL, path: "/cost/query", body: body, longTimeout: true)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "费用查询失败")
        let arr = JSONParse.array(inner) ?? []
        return arr.enumerated().map { idx, m in
            TenantCostRecord(
                id: "\(idx)-\(JSONParse.string(m["service"]))",
                service: JSONParse.nonEmptyString(m["service"]) ?? JSONParse.nonEmptyString(m["skuName"]) ?? "OCI Usage",
                amount: JSONParse.double(m["computedAmount"] ?? m["amount"]),
                currency: JSONParse.nonEmptyString(m["currency"]) ?? "USD",
                startTime: JSONParse.dateString(m["timeUsageStarted"] ?? m["startTime"])
            )
        }
    }

    func fetchAuditLogs(tenantId: Int64, days: Int = 7) async throws -> [TenantAuditLogRecord] {
        let raw = try await client.postJSON(baseURL, path: "/tenants/audit/log", body: [
            "tenantId": "\(tenantId)",
            "days": days
        ], longTimeout: true)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "审计日志查询失败")
        let obj = JSONParse.object(inner) ?? [:]
        let arr = (obj["data"] as? [[String: Any]]) ?? (obj["items"] as? [[String: Any]]) ?? JSONParse.array(inner) ?? []
        return arr.enumerated().map { idx, m in
            TenantAuditLogRecord(
                id: JSONParse.nonEmptyString(m["eventId"]) ?? "audit-\(idx)",
                eventTime: JSONParse.dateString(m["eventTime"]),
                eventName: JSONParse.nonEmptyString(m["eventName"]) ?? JSONParse.nonEmptyString(m["eventType"]) ?? "AuditEvent",
                source: JSONParse.nonEmptyString(m["source"]) ?? "oci-audit",
                status: JSONParse.nonEmptyString(m["status"]) ?? "200",
                principalName: JSONParse.nonEmptyString(m["principalName"]) ?? "—"
            )
        }
    }

    struct TenantTrafficItem: Identifiable, Equatable, Sendable {
        var id: String
        var displayName: String
        var region: String
        var publicIp: String
        var state: String
        var ingressBytes: Double
        var egressBytes: Double
        var totalBytes: Double

        var egressGB: Double { egressBytes / (1024.0 * 1024.0 * 1024.0) }
        var ingressGB: Double { ingressBytes / (1024.0 * 1024.0 * 1024.0) }
        var totalGB: Double { totalBytes / (1024.0 * 1024.0 * 1024.0) }
    }

    struct TenantTrafficTrend: Equatable, Sendable {
        var labels: [String]
        var egressGBPoints: [Double]
        var ingressGBPoints: [Double]

        var averageDailyEgressGB: Double {
            guard !egressGBPoints.isEmpty else { return 0 }
            return egressGBPoints.reduce(0, +) / Double(egressGBPoints.count)
        }
    }

    /// 对齐服务端 `TrafficStatisticsController`: `POST /monitor/api/instances/traffic`
    func fetchTraffic(tenantId: Int64, startDate: String, endDate: String) async throws -> [TenantTrafficItem] {
        let raw = try await client.postJSON(baseURL, path: "/monitor/api/instances/traffic", body: [
            "tenantIds": [tenantId],
            "startDate": startDate,
            "endDate": endDate,
            "period": "DAILY"
        ], longTimeout: true)
        let arr: [[String: Any]]
        if let direct = JSONParse.array(raw) {
            arr = direct
        } else {
            let inner = try JSONParse.unwrapData(raw, fallbackMessage: "查询实例流量失败")
            arr = JSONParse.array(inner) ?? []
        }
        return arr.enumerated().map { idx, m in
            let ingress = JSONParse.double(m["ingressBytes"])
            let egress = JSONParse.double(m["egressBytes"])
            let total = JSONParse.double(m["totalBytes"])
            return TenantTrafficItem(
                id: JSONParse.nonEmptyString(m["instanceId"]) ?? "traffic-\(idx)",
                displayName: JSONParse.nonEmptyString(m["displayName"]) ?? JSONParse.nonEmptyString(m["instanceName"]) ?? "实例 #\(idx + 1)",
                region: JSONParse.nonEmptyString(m["region"]) ?? "—",
                publicIp: JSONParse.nonEmptyString(m["publicIp"]) ?? JSONParse.nonEmptyString(m["publicIps"]) ?? "—",
                state: JSONParse.nonEmptyString(m["state"]) ?? "RUNNING",
                ingressBytes: ingress,
                egressBytes: egress,
                totalBytes: total > 0 ? total : (ingress + egress)
            )
        }
    }

    /// 对齐服务端 `TrafficStatisticsController`: `POST /monitor/api/instances/traffic/trend`
    func fetchTrafficTrend(tenantId: Int64, startDate: String, endDate: String) async throws -> TenantTrafficTrend {
        let raw = try await client.postJSON(baseURL, path: "/monitor/api/instances/traffic/trend", body: [
            "tenantIds": [tenantId],
            "startDate": startDate,
            "endDate": endDate
        ], longTimeout: true)
        let obj: [String: Any]
        if let root = JSONParse.object(raw), root["data"] == nil {
            obj = root
        } else {
            let inner = try JSONParse.unwrapData(raw, fallbackMessage: "查询流量趋势失败")
            obj = JSONParse.object(inner) ?? [:]
        }
        let labels = (obj["dates"] as? [String])
            ?? (obj["labels"] as? [String])
            ?? (obj["timePoints"] as? [String])
            ?? []
        let rawEgress = (obj["egressData"] as? [Any])
            ?? (obj["egressBytes"] as? [Any])
            ?? (obj["egress"] as? [Any])
            ?? []
        let rawIngress = (obj["ingressData"] as? [Any])
            ?? (obj["ingressBytes"] as? [Any])
            ?? (obj["ingress"] as? [Any])
            ?? []
        func normalizeGB(_ values: [Any]) -> [Double] {
            values.map { v in
                let d = JSONParse.double(v)
                return d > 10_000 ? d / (1024.0 * 1024.0 * 1024.0) : d
            }
        }
        return TenantTrafficTrend(
            labels: labels,
            egressGBPoints: normalizeGB(rawEgress),
            ingressGBPoints: normalizeGB(rawIngress)
        )
    }

    static func parseTenantList(_ raw: Data) -> [TenantItem] {
        let content: [[String: Any]]
        if let root = JSONParse.object(raw), let arr = root["content"] as? [[String: Any]] {
            content = arr
        } else if let root = JSONParse.object(raw), let data = root["data"] as? [String: Any], let arr = data["content"] as? [[String: Any]] {
            content = arr
        } else if let arr = JSONParse.array(raw) {
            content = arr
        } else {
            return []
        }

        return content.map { m in
            let id = JSONParse.int64(m["id"])
            let userName = JSONParse.nonEmptyString(m["userName"]) ?? ""
            let idStr = JSONParse.nonEmptyString(m["idStr"]) ?? ""
            let apiUserOcid = JSONParse.nonEmptyString(m["tenantId"]) ?? ""

            // NOTE: 严格对齐 Web tenant-row.js 与 macOS TenantsModels：
            // 真实租户名优先取非 OCID 的 tenancyName，避免被自定义备注名 defName 覆盖丢失
            let tenancyCandidates = [
                JSONParse.nonEmptyString(m["tenancyName"]),
                JSONParse.nonEmptyString(m["userName"]),
                JSONParse.nonEmptyString(m["defName"])
            ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            let resolvedTenancy = tenancyCandidates.first(where: { !$0.isEmpty && !$0.hasPrefix("ocid1.") })
                ?? (!userName.isEmpty ? userName : "租户 #\(id)")

            // 仅当 defName 非空、非 OCID 且不是后端历史回填的 userName/tenantId/id 时，视为有效自定义备注别名
            let rawAlias = JSONParse.nonEmptyString(m["defName"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let aliasFallbacks = Set([userName, apiUserOcid, idStr, "\(id)"].filter { !$0.isEmpty })
            let resolvedAlias: String
            if rawAlias.isEmpty || rawAlias.hasPrefix("ocid1.") || aliasFallbacks.contains(rawAlias) {
                resolvedAlias = ""
            } else {
                resolvedAlias = rawAlias
            }

            let displayName = !resolvedAlias.isEmpty ? resolvedAlias : resolvedTenancy
            let rawRegion = JSONParse.nonEmptyString(m["regionEn"])
                ?? JSONParse.nonEmptyString(m["region"])
                ?? "ap-tokyo-1"
            let region = InstanceItem.canonicalRegionCode(from: rawRegion)

            // NOTE: 仅保留包含 "@" 的真实邮箱（支持回退读取 registerDetail.emailAddress），
            // 严禁把不含 "@" 的 userName 混入 email 字段导致列表永远脱敏成 "***"
            let registerEmail = JSONParse.nonEmptyString((m["registerDetail"] as? [String: Any])?["emailAddress"])
            let emailCandidate = (JSONParse.nonEmptyString(m["emailAddress"]) ?? registerEmail ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedEmail = emailCandidate.contains("@") ? emailCandidate : ""

            let isActive = m["isActive"] != nil ? JSONParse.bool(m["isActive"]) : (m["active"] != nil ? JSONParse.bool(m["active"]) : true)
            let isHome = m["isHomeRegion"] != nil ? JSONParse.bool(m["isHomeRegion"]) : true
            let children = m["children"] as? [[String: Any]] ?? []
            let accountType = JSONParse.nonEmptyString(m["accountTypeName"])
                ?? JSONParse.nonEmptyString(m["accountType"])
                ?? "免费号"
            let activeDays = JSONParse.int(m["activeDays"])
            let cost = JSONParse.double(m["accountCost"])

            return TenantItem(
                id: id,
                name: displayName,
                email: resolvedEmail,
                regionCode: region,
                regionFlag: InstanceItem.flag(for: region),
                isHomeRegion: isHome,
                isActive: isActive,
                latencyMs: 0,
                proxyBound: JSONParse.bool(m["proxyBound"]),
                accountTypeLabel: accountType,
                activeDays: activeDays,
                subscribedRegionCount: max(1, children.count + 1),
                activeTaskCount: JSONParse.bool(m["openBootFlag"]) ? 1 : 0,
                armOcpuUsed: 0,
                armOcpuLimit: 4,
                bootVolumeUsedGB: 0,
                bootVolumeLimitGB: 200,
                estimatedMonthlyUSD: cost,
                instanceCount: 0,
                instanceSummary: isActive ? "API 鉴权正常" : "API 鉴权异常",
                publicIpSummary: JSONParse.bool(m["apiSynced"]) ? "资源已同步" : "待同步资源",
                errorMessage: isActive ? nil : "API 私钥失效或租户已停用",
                apiUserOcid: apiUserOcid,
                tenancyName: resolvedTenancy,
                customAlias: resolvedAlias
            )
        }
    }
}
