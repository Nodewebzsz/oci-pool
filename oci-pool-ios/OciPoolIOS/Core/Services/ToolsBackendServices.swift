import Foundation

// MARK: - 13. AI 对话与模型配置服务（/ai/models, /system/telegramAiConfigs, /system/updateTelegramAiConfig）

struct AiBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func fetchModels(tenantId: Int64, refresh: Bool = false) async throws -> [AiModelToggleItem] {
        var query = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(baseURL, path: "/ai/models", query: query)
        let obj = JSONParse.object(raw) ?? [:]
        if let ok = obj["success"] as? Bool, !ok {
            throw APIError.serverMessage(JSONParse.nonEmptyString(obj["message"]) ?? "获取 AI 模型失败")
        }
        let list = (obj["models"] as? [[String: Any]]) ?? []
        return list.compactMap { m in
            guard let id = JSONParse.nonEmptyString(m["id"]) else { return nil }
            let name = JSONParse.nonEmptyString(m["displayName"]) ?? id
            let version = JSONParse.string(m["version"])
            return AiModelToggleItem(
                id: id,
                vendor: name,
                contextLabel: version.isEmpty ? "OCI GenAI" : "v\(version)",
                enabled: true
            )
        }
    }

    func fetchTelegramAiConfigs() async throws -> [AiModelToggleItem] {
        let raw = try await client.getJSON(baseURL, path: "/system/telegramAiConfigs")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取 AI 配置失败")
        let list = JSONParse.array(inner) ?? []
        return list.compactMap { m in
            let modelId = JSONParse.nonEmptyString(m["modelId"]) ?? JSONParse.nonEmptyString(m["modelName"])
            guard let id = modelId else { return nil }
            let vendor = JSONParse.nonEmptyString(m["modelName"]) ?? JSONParse.nonEmptyString(m["tenantName"]) ?? "OCI GenAI"
            return AiModelToggleItem(
                id: id,
                vendor: vendor,
                contextLabel: JSONParse.nonEmptyString(m["tenantName"]) ?? "Telegram AI",
                enabled: JSONParse.bool(m["enabled"] ?? m["enable"])
            )
        }
    }

    func toggleTelegramAiConfig(modelId: String, enabled: Bool) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/system/updateTelegramAiConfig", body: [
            "modelId": modelId,
            "enabled": enabled
        ])
        return try JSONParse.ensureSuccess(raw, fallback: enabled ? "模型已启用" : "模型已停用")
    }
}

// MARK: - 14. 代理池与区域监控服务（/vpnProxy/*, /resource/arm-data, /resource/my-regions）

struct ProxyRegionsBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func fetchProxies(pageNum: Int = 1, pageSize: Int = 50) async throws -> [ProxyNodeItem] {
        let raw = try await client.postJSON(baseURL, path: "/vpnProxy/pageList", body: [
            "pageNum": pageNum,
            "pageSize": pageSize
        ])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取代理列表失败")
        let list: [[String: Any]]
        if let obj = JSONParse.object(inner) {
            list = (obj["content"] as? [[String: Any]])
                ?? (obj["records"] as? [[String: Any]])
                ?? (obj["list"] as? [[String: Any]])
                ?? []
        } else {
            list = JSONParse.array(inner) ?? []
        }
        return list.map { m in
            let id = JSONParse.nonEmptyString(m["id"]) ?? UUID().uuidString
            let proto = (JSONParse.nonEmptyString(m["proxyType"] ?? m["type"] ?? m["protocol"]) ?? "SOCKS5").uppercased()
            let host = JSONParse.string(m["proxyHost"] ?? m["host"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let port = JSONParse.string(m["proxyPort"] ?? m["port"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let endpoint = port.isEmpty ? host : (host.isEmpty ? "" : "\(host):\(port)")

            let customName = JSONParse.string(m["customName"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackName = JSONParse.nonEmptyString(m["name"] ?? m["remark"])
                ?? (endpoint.isEmpty ? "代理 #\(id)" : "\(proto) \(endpoint)")
            let displayName = customName.isEmpty ? fallbackName : customName

            // 对齐 Mac `ProxyConfigJSON.parseItem`：优先解析 availableStatus（1=可用，0=不可用）
            let availableStatus: Int
            if let v = m["availableStatus"], !(v is NSNull) {
                availableStatus = Self.optionalInt(v) ?? 1
            } else if let v = m["enabled"], !(v is NSNull) {
                availableStatus = JSONParse.bool(v) ? 1 : 0
            } else if let v = m["status"], !(v is NSNull) {
                availableStatus = Self.optionalInt(v) ?? 1
            } else {
                availableStatus = 1
            }

            let lastCheckError = JSONParse.string(m["lastCheckError"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let isOnline = (availableStatus == 1) && lastCheckError.isEmpty

            // 仅在检测无误且存在 lastLatencyMs 时显示延迟
            let rawLatencyVal = m["lastLatencyMs"] ?? m["latencyMs"] ?? m["latency"]
            let latencyMs: Int?
            if lastCheckError.isEmpty, let parsed = Self.optionalInt(rawLatencyVal), parsed >= 0 {
                latencyMs = parsed
            } else {
                latencyMs = nil
            }

            // 多租户绑定对齐 Mac：tenantIds / tenantId / tenantName
            var boundIds: [Int64] = []
            if let arr = m["tenantIds"] as? [Any] {
                boundIds = arr.compactMap { v -> Int64? in
                    let n = JSONParse.int64(v)
                    return n > 0 ? n : nil
                }
            } else if let tid = m["tenantId"], JSONParse.int64(tid) > 0 {
                boundIds = [JSONParse.int64(tid)]
            }
            let boundCount = !boundIds.isEmpty ? boundIds.count : JSONParse.int(m["boundTenantCount"] ?? m["tenantCount"])
            let tenantName = JSONParse.string(m["tenantName"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let tenantLabel: String
            if boundCount == 0 {
                tenantLabel = "全局共享"
            } else if !tenantName.isEmpty {
                tenantLabel = tenantName
            } else if boundCount == 1, let firstId = boundIds.first {
                tenantLabel = "租户 #\(firstId)"
            } else {
                tenantLabel = "\(boundCount) 个租户"
            }

            let force = JSONParse.bool(m["forceProxy"])
            let location = JSONParse.string(m["location"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let lastExitIp = JSONParse.string(m["lastExitIp"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let lastCheckedAt = Self.formatCheckedAt(m["lastCheckedAt"])
            let username = JSONParse.string(m["proxyUsername"] ?? m["username"])

            return ProxyNodeItem(
                id: id,
                name: displayName,
                protocolType: proto,
                endpoint: endpoint,
                latencyMs: latencyMs,
                boundTenants: boundCount,
                modeLabel: force ? "强制代理" : "常规代理",
                isOnline: isOnline,
                customName: customName,
                proxyUsername: username,
                tenantLabel: tenantLabel,
                location: location,
                lastExitIp: lastExitIp,
                lastCheckedAt: lastCheckedAt,
                lastCheckError: lastCheckError,
                availableStatus: availableStatus
            )
        }
    }

    private static func optionalInt(_ v: Any?) -> Int? {
        if v == nil || v is NSNull { return nil }
        if let i = v as? Int { return i }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String, let i = Int(s.trimmingCharacters(in: .whitespaces)) { return i }
        return nil
    }

    /// 兼容后端 "2026-12-01T05:18:00" 字符串与 Jackson LocalDateTime 数组 `[2026,12,1,5,18,0]`
    private static func formatCheckedAt(_ raw: Any?) -> String {
        if let s = raw as? String, !s.isEmpty {
            let norm = s.replacingOccurrences(of: "T", with: " ")
            if norm.count >= 16 {
                return String(norm.dropFirst(5).prefix(11)) // MM-dd HH:mm
            }
            return norm
        }
        if let arr = raw as? [Any], arr.count >= 5 {
            let parts = arr.prefix(5).map { JSONParse.int($0) }
            return String(format: "%02d-%02d %02d:%02d", parts[1], parts[2], parts[3], parts[4])
        }
        return ""
    }

    func testProxy(id: Int64) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/vpnProxy/testConnection", body: ["id": id], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "代理节点连通正常")
    }

    func testAllProxies() async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/vpnProxy/testAll", body: [:], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "已完成全量代理测活")
    }

    /// 对齐 Mac `ProxyConfigService.saveOrUpdate` → `POST /vpnProxy/saveOrUpdate`
    func saveOrUpdateProxy(
        id: Int64? = nil,
        customName: String,
        proxyType: String,
        host: String,
        port: Int,
        username: String,
        password: String,
        availableStatus: Int = 1,
        forceProxy: Bool = false
    ) async throws -> String {
        var body: [String: Any] = [
            "proxyType": proxyType,
            "proxyHost": host,
            "proxyPort": port,
            "availableStatus": availableStatus,
            "forceProxy": forceProxy ? 1 : 0,
            "customName": customName,
            "proxyUsername": username,
            "tenantIds": []
        ]
        if let id { body["id"] = id }
        if !password.isEmpty { body["proxyPassword"] = password }
        let raw = try await client.postJSON(baseURL, path: "/vpnProxy/saveOrUpdate", body: body)
        return try JSONParse.ensureSuccess(raw, fallback: "代理节点已保存")
    }

    func fetchRegionHealths() async throws -> [RegionHealthItem] {
        let raw = try await client.getJSON(baseURL, path: "/resource/arm-data")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取区域放货监控失败")
        let obj = JSONParse.object(inner) ?? [:]
        let records = (obj["armRecords"] as? [[String: Any]]) ?? []
        let regionMap = (obj["regionMap"] as? [String: String]) ?? [:]

        return records.map { r in
            let code = JSONParse.nonEmptyString(r["regionCode"] ?? r["region"]) ?? "unknown"
            let name = regionMap[code] ?? JSONParse.nonEmptyString(r["regionName"]) ?? code
            let isOpen = JSONParse.bool(r["isOpen"] ?? r["open"])
            let count = JSONParse.int(r["openCount"])
            return RegionHealthItem(
                id: code,
                flag: InstanceItem.flag(for: code),
                name: name,
                code: code,
                area: Self.continent(for: code),
                latencyMs: max(0, JSONParse.int(r["latencyMs"])),
                hasStockToday: isOpen || count > 0
            )
        }
    }

    private static func continent(for code: String) -> String {
        let c = code.lowercased()
        if c.hasPrefix("ap-") { return "亚太" }
        if c.hasPrefix("eu-") || c.hasPrefix("uk-") || c.hasPrefix("il-") { return "欧洲" }
        if c.hasPrefix("us-") || c.hasPrefix("ca-") || c.hasPrefix("mx-") { return "北美" }
        if c.hasPrefix("sa-") { return "南美" }
        if c.hasPrefix("me-") { return "中东" }
        if c.hasPrefix("af-") { return "非洲" }
        return "全球"
    }
}

// MARK: - 15. 网络质量与 VPS 探针服务（/api/network-quality/*, /oci/vnic/loadData, /vps/instances/*）

struct InstanceVnicSummary: Equatable, Sendable {
    var primaryName: String = ""
    var privateIp: String = ""
    var totalVnicCount: Int = 0
    var activeVnicCount: Int = 0
    var totalIpv6Count: Int = 0
    var loaded: Bool = false
}

struct InstanceProbeTaskMetric: Identifiable, Equatable, Sendable {
    var id: String
    var taskName: String
    var protocolType: String // ICMP / TCP / HTTP
    var target: String
    var revision: String
    var currentMs: Double?
    var avgMs: Double?
    var jitterMs: Double?
    var lossPercent: Double?
    var availabilityPercent: Double?
    var historyPoints: [Double]
    var sampleCount: Int
}

struct InstanceProbeSnapshot: Equatable, Sendable {
    var agentStatus: String = "not_installed" // online / offline / upgrade_required / not_installed
    var agentVersion: String = ""
    var agentInstanceId: String = ""
    var metricsByProto: [String: InstanceProbeTaskMetric] = [:]
    var loaded: Bool = false

    var agentStatusLabel: String {
        switch agentStatus {
        case "online": return "探针在线"
        case "offline": return "探针离线"
        case "upgrade_required": return "探针待升级"
        default: return "未安装探针"
        }
    }
}

struct NetworkVpsBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func fetchOverview() async throws -> [NetworkProbeItem] {
        let raw = try await client.getJSON(baseURL, path: "/api/network-quality/overview")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取网络质量概览失败")
        let obj = JSONParse.object(inner) ?? [:]

        // 优先对齐 Mac `NetworkQualityJSON.parseOverview`（agents + tasks + latest）
        if let agents = obj["agents"] as? [[String: Any]], !agents.isEmpty {
            let tasks = (obj["tasks"] as? [[String: Any]]) ?? []
            let latest = (obj["latest"] as? [[String: Any]]) ?? []
            return agents.enumerated().map { idx, a in
                let aid = JSONParse.nonEmptyString(a["id"] ?? a["instanceId"]) ?? "agent-\(idx)"
                let ociId = JSONParse.string(a["instanceId"])
                let name = JSONParse.nonEmptyString(a["displayName"]) ?? "节点 #\(idx + 1)"
                let ip = JSONParse.nonEmptyString(a["publicIps"]) ?? "—"
                let relatedTasks = tasks.filter { t in
                    let ids = (t["instanceIds"] as? [Any])?.map { JSONParse.string($0) } ?? []
                    return ids.contains(aid) || (!ociId.isEmpty && ids.contains(ociId))
                }
                let protos = Array(Set(relatedTasks.compactMap { JSONParse.nonEmptyString($0["type"])?.uppercased() })).sorted()
                let relatedSamples = latest.filter { s in
                    let sid = JSONParse.string(s["instanceId"])
                    return sid == aid || (!ociId.isEmpty && sid == ociId)
                }
                let validRtts = relatedSamples.compactMap { s -> Double? in
                    let v = JSONParse.double(s["avgMs"])
                    return v > 0 ? v : nil
                }
                let avgRtt = validRtts.isEmpty ? 0 : Int((validRtts.reduce(0, +) / Double(validRtts.count)).rounded())
                let totalAttempts = relatedSamples.reduce(0) { $0 + JSONParse.int($1["attempts"]) }
                let totalSucc = relatedSamples.reduce(0) { $0 + JSONParse.int($1["successful"]) }
                let loss = totalAttempts > 0 ? max(0, Double(totalAttempts - totalSucc) * 100.0 / Double(totalAttempts)) : 0
                let minMs = relatedSamples.compactMap { s -> Double? in let v = JSONParse.double(s["minMs"]); return v > 0 ? v : nil }.min() ?? 0
                let maxMs = relatedSamples.compactMap { s -> Double? in let v = JSONParse.double(s["maxMs"]); return v > 0 ? v : nil }.max() ?? 0
                let jitter = (maxMs > minMs && minMs > 0) ? (maxMs - minMs) / 2.0 : 0
                let trend = validRtts.count >= 2 ? validRtts : (avgRtt > 0 ? [Double(avgRtt), Double(avgRtt)] : [0, 0])
                return NetworkProbeItem(
                    id: aid,
                    instanceName: name,
                    ip: ip,
                    protocols: protos.isEmpty ? (JSONParse.nonEmptyString(a["qualityStatus"]) ?? "未配置") : protos.joined(separator: "/"),
                    latencyMs: avgRtt,
                    packetLossText: String(format: "%.1f%%", loss),
                    jitterText: String(format: "±%.1fms", jitter),
                    trend: trend
                )
            }
        }

        // 兼容旧扁平返回格式
        let items = (obj["instances"] as? [[String: Any]])
            ?? (obj["items"] as? [[String: Any]])
            ?? (obj["tasks"] as? [[String: Any]])
            ?? JSONParse.array(inner)
            ?? []
        return items.enumerated().map { idx, m in
            let name = JSONParse.nonEmptyString(m["displayName"] ?? m["instanceName"] ?? m["name"]) ?? "节点 #\(idx + 1)"
            let ip = JSONParse.nonEmptyString(m["publicIp"] ?? m["ip"] ?? m["target"]) ?? "—"
            let proto = JSONParse.nonEmptyString(m["protocol"] ?? m["protocols"]) ?? "ICMP/TCP"
            let rtt = JSONParse.int(m["avgRttMs"] ?? m["latencyMs"] ?? m["avgLatency"])
            let loss = JSONParse.double(m["packetLossRate"] ?? m["lossRate"])
            let jitter = JSONParse.double(m["jitterMs"] ?? m["jitter"])
            let points = (m["history"] as? [NSNumber])?.map(\.doubleValue)
                ?? (rtt > 0 ? [Double(rtt), Double(rtt)] : [0, 0])
            return NetworkProbeItem(
                id: JSONParse.nonEmptyString(m["id"] ?? m["instanceId"]) ?? "probe-\(idx)",
                instanceName: name,
                ip: ip,
                protocols: proto,
                latencyMs: rtt,
                packetLossText: String(format: "%.1f%%", loss),
                jitterText: String(format: "%.1fms", jitter),
                trend: points
            )
        }
    }

    /// 加载单实例真实 VNIC 摘要（`GET /oci/vnic/loadData?instanceId=...`）
    func fetchInstanceVnicSummary(ociInstanceId: String, refresh: Bool = false) async throws -> InstanceVnicSummary {
        guard !ociInstanceId.isEmpty else { return InstanceVnicSummary(loaded: true) }
        var query = ["instanceId": ociInstanceId]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(baseURL, path: "/oci/vnic/loadData", query: query, longTimeout: true)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取 VNIC 信息失败")
        let obj = JSONParse.object(inner) ?? [:]
        let list = (obj["vnicList"] as? [[String: Any]]) ?? []
        let stats = (obj["statistics"] as? [String: Any]) ?? [:]
        let primary = list.first(where: { JSONParse.bool($0["isPrimary"]) }) ?? list.first
        let primaryName = primary.flatMap { JSONParse.nonEmptyString($0["vnicDisplayName"] ?? $0["vnicId"]) } ?? ""
        let privateIp = primary.flatMap { JSONParse.nonEmptyString($0["privateIp"]) } ?? ""
        let totalVnic = JSONParse.int(stats["totalVnicCount"]) > 0 ? JSONParse.int(stats["totalVnicCount"]) : list.count
        let activeVnic = JSONParse.int(stats["activeVnicCount"]) > 0 ? JSONParse.int(stats["activeVnicCount"]) : list.count
        let totalIpv6 = JSONParse.int(stats["totalIpv6Count"])
        return InstanceVnicSummary(
            primaryName: primaryName,
            privateIp: privateIp,
            totalVnicCount: totalVnic,
            activeVnicCount: activeVnic,
            totalIpv6Count: totalIpv6,
            loaded: true
        )
    }

    /// 加载单实例真实网络探针状态与 7 天历史曲线（`/api/network-quality/overview` + `/api/network-quality/history`）
    func fetchInstanceProbeSnapshot(localId: String, ociInstanceId: String, displayName: String, publicIp: String) async throws -> InstanceProbeSnapshot {
        let raw = try await client.getJSON(baseURL, path: "/api/network-quality/overview")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取网络探针概览失败")
        let obj = JSONParse.object(inner) ?? [:]
        let agents = (obj["agents"] as? [[String: Any]]) ?? []
        let tasks = (obj["tasks"] as? [[String: Any]]) ?? []
        let latest = (obj["latest"] as? [[String: Any]]) ?? []

        let matchedAgent = agents.first { a in
            let aid = JSONParse.string(a["id"])
            let instId = JSONParse.string(a["instanceId"])
            let dName = JSONParse.string(a["displayName"])
            let ips = JSONParse.string(a["publicIps"])
            return (!localId.isEmpty && (aid == localId || instId == localId))
                || (!ociInstanceId.isEmpty && (aid == ociInstanceId || instId == ociInstanceId))
                || (!publicIp.isEmpty && ips.contains(publicIp))
                || (!displayName.isEmpty && dName == displayName)
        }

        var snapshot = InstanceProbeSnapshot(loaded: true)
        guard let agent = matchedAgent else {
            return snapshot
        }

        let agentId = JSONParse.nonEmptyString(agent["id"] ?? agent["instanceId"]) ?? localId
        let agentInstId = JSONParse.nonEmptyString(agent["instanceId"] ?? agent["id"]) ?? agentId
        snapshot.agentStatus = JSONParse.nonEmptyString(agent["qualityStatus"]) ?? "not_installed"
        snapshot.agentVersion = JSONParse.string(agent["version"])
        snapshot.agentInstanceId = agentInstId

        let matchedIds = Set([agentId, agentInstId, localId, ociInstanceId].filter { !$0.isEmpty })

        // 每个协议（ICMP / TCP / HTTP）挑选该实例的首条启用任务并拉取 7 天（168h）真实历史曲线
        for proto in ["ICMP", "TCP", "HTTP"] {
            let task = tasks.first { t in
                let tType = JSONParse.string(t["type"]).uppercased()
                guard tType == proto else { return false }
                let ids = (t["instanceIds"] as? [Any])?.map { JSONParse.string($0) } ?? []
                return !matchedIds.isDisjoint(with: Set(ids))
            }
            guard let t = task, let taskId = JSONParse.nonEmptyString(t["id"]) else { continue }
            let taskName = JSONParse.nonEmptyString(t["name"]) ?? proto
            let target = JSONParse.string(t["target"])
            let latestSample = latest.first { s in
                JSONParse.string(s["taskId"]) == taskId && matchedIds.contains(JSONParse.string(s["instanceId"]))
            }
            let revision = latestSample.flatMap { JSONParse.nonEmptyString($0["revision"]) }
                ?? JSONParse.nonEmptyString(t["version"])
                ?? "1"
            let sampleInstanceId = latestSample.flatMap { JSONParse.nonEmptyString($0["instanceId"]) } ?? agentId

            var points: [Double] = []
            var avgMs: Double? = latestSample.flatMap { let v = JSONParse.double($0["avgMs"]); return v > 0 ? v : nil }
            var currentMs: Double? = avgMs
            var jitterMs: Double? = nil
            var lossPercent: Double? = nil
            var availabilityPercent: Double? = nil
            var count = 0

            if let histRaw = try? await client.getJSON(baseURL, path: "/api/network-quality/history", query: [
                "instanceId": sampleInstanceId,
                "taskId": taskId,
                "revision": revision,
                "hours": "168"
            ]),
               let histInner = try? JSONParse.unwrapData(histRaw, fallbackMessage: ""),
               let histObj = JSONParse.object(histInner) {
                let rawPoints = (histObj["points"] as? [[String: Any]]) ?? []
                points = rawPoints.compactMap { p in
                    let v = JSONParse.double(p["avgMs"])
                    return v > 0 ? v : nil
                }
                if let last = points.last { currentMs = last }
                if let stats = histObj["stats"] as? [String: Any] {
                    count = JSONParse.int(stats["count"])
                    let sAvg = JSONParse.double(stats["avgMs"])
                    if sAvg > 0 { avgMs = sAvg }
                    let sMin = JSONParse.double(stats["minMs"])
                    let sMax = JSONParse.double(stats["maxMs"])
                    if sMax >= sMin && sMin > 0 { jitterMs = (sMax - sMin) / 2.0 }
                    if stats["lossPercent"] != nil && !(stats["lossPercent"] is NSNull) {
                        lossPercent = JSONParse.double(stats["lossPercent"])
                    }
                    let succCount = JSONParse.int(stats["successCount"])
                    if count > 0 {
                        availabilityPercent = Double(succCount) * 100.0 / Double(count)
                    }
                }
            }

            if points.count == 1, let single = points.first {
                points = [single, single]
            } else if points.isEmpty, let cur = currentMs {
                points = [cur, cur]
            }

            snapshot.metricsByProto[proto] = InstanceProbeTaskMetric(
                id: taskId,
                taskName: taskName,
                protocolType: proto,
                target: target,
                revision: revision,
                currentMs: currentMs,
                avgMs: avgMs,
                jitterMs: jitterMs,
                lossPercent: lossPercent,
                availabilityPercent: availabilityPercent,
                historyPoints: points,
                sampleCount: max(count, points.count)
            )
        }

        return snapshot
    }

    func runProbeTaskNow(taskId: String, instanceId: String) async throws -> String {
        let encoded = taskId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? taskId
        let raw = try await client.postJSON(baseURL, path: "/api/network-quality/tasks/\(encoded)/run", body: [
            "instanceId": instanceId
        ], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "已下发即时网络探针任务")
    }

    func triggerManualPing() async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/vps/instances/ping", body: [:])
        return try JSONParse.ensureSuccess(raw, fallback: "已发起全量 VPS 探活检测")
    }

    // MARK: IP 质量检测与三网探测 VPS（对齐 Mac `IpQualityService`：/api/system/ipSettingsConfigs 等）

    struct CarrierVpsConfig: Identifiable, Equatable, Sendable {
        var id: String { type }
        var type: String // telecom / unicom / mobile
        var title: String
        var subtitle: String
        var enabled: Bool = false
        var serverIp: String = ""
        var username: String = "root"
        var password: String = ""
        var sshPort: Int = 22
    }

    struct IpReputationConfigSnapshot: Equatable, Sendable {
        var preferredProvider: String = "auto"
        var ipapiIsConfigured: Bool = false
        var ipapiIsMasked: String = ""
        var ipapiIsSource: String = "none"
        var abuseIpDbConfigured: Bool = false
        var abuseIpDbMasked: String = ""
        var abuseIpDbSource: String = "none"
        var ipqsConfigured: Bool = false
        var ipqsMasked: String = ""
        var ipqsSource: String = "none"
        var proxyCheckConfigured: Bool = false
        var proxyCheckMasked: String = ""
        var proxyCheckSource: String = "none"

        var configuredCount: Int {
            [ipapiIsConfigured, abuseIpDbConfigured, ipqsConfigured, proxyCheckConfigured].filter { $0 }.count
        }
    }

    struct IpQualityConfigSnapshot: Equatable, Sendable {
        var ipCheckEnabled: Bool = false
        var checkIntervalHours: Int = 1
        var ipReputation: IpReputationConfigSnapshot = IpReputationConfigSnapshot()
        var nodes: [CarrierVpsConfig] = []
        var loaded: Bool = false
    }

    static func parseIpReputationConfig(_ d: [String: Any]?) -> IpReputationConfigSnapshot {
        var rep = IpReputationConfigSnapshot()
        guard let d else { return rep }
        let p = JSONParse.string(d["preferredProvider"])
        rep.preferredProvider = p.isEmpty ? "auto" : p
        rep.ipapiIsConfigured = JSONParse.bool(d["ipapiIsConfigured"])
        rep.ipapiIsMasked = JSONParse.string(d["ipapiIsMasked"])
        let ipapiSrc = JSONParse.string(d["ipapiIsSource"])
        rep.ipapiIsSource = ipapiSrc.isEmpty ? "none" : ipapiSrc
        rep.abuseIpDbConfigured = JSONParse.bool(d["abuseIpDbConfigured"])
        rep.abuseIpDbMasked = JSONParse.string(d["abuseIpDbMasked"])
        let abuseSrc = JSONParse.string(d["abuseIpDbSource"])
        rep.abuseIpDbSource = abuseSrc.isEmpty ? "none" : abuseSrc
        rep.ipqsConfigured = JSONParse.bool(d["ipqsConfigured"])
        rep.ipqsMasked = JSONParse.string(d["ipqsMasked"])
        let ipqsSrc = JSONParse.string(d["ipqsSource"])
        rep.ipqsSource = ipqsSrc.isEmpty ? "none" : ipqsSrc
        rep.proxyCheckConfigured = JSONParse.bool(d["proxyCheckConfigured"])
        rep.proxyCheckMasked = JSONParse.string(d["proxyCheckMasked"])
        let pcSrc = JSONParse.string(d["proxyCheckSource"])
        rep.proxyCheckSource = pcSrc.isEmpty ? "none" : pcSrc
        return rep
    }

    func fetchIpQualityConfigs() async throws -> IpQualityConfigSnapshot {
        let raw = try await client.getJSON(baseURL, path: "/api/system/ipSettingsConfigs")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "读取 IP 检测配置失败")
        let root = JSONParse.object(inner) ?? [:]
        var snap = IpQualityConfigSnapshot(loaded: true)
        if let ipCheck = root["ipCheck"] as? [String: Any] {
            snap.ipCheckEnabled = JSONParse.bool(ipCheck["enabled"])
            snap.checkIntervalHours = max(1, min(24, JSONParse.int(ipCheck["checkInterval"])))
        }
        snap.ipReputation = Self.parseIpReputationConfig(root["ipReputation"] as? [String: Any])
        let specs: [(String, String, String)] = [
            ("telecom", "电信 VPS", "China Telecom · SSH 探测节点"),
            ("unicom", "联通 VPS", "China Unicom · SSH 探测节点"),
            ("mobile", "移动 VPS", "China Mobile · SSH 探测节点")
        ]
        snap.nodes = specs.map { key, title, sub in
            let d = (root[key] as? [String: Any]) ?? [:]
            let user = JSONParse.string(d["username"])
            let port = JSONParse.int(d["sshPort"])
            return CarrierVpsConfig(
                type: key,
                title: title,
                subtitle: sub,
                enabled: JSONParse.bool(d["enabled"]),
                serverIp: JSONParse.string(d["serverIp"]),
                username: user.isEmpty ? "root" : user,
                password: JSONParse.string(d["password"]),
                sshPort: port > 0 ? port : 22
            )
        }
        return snap
    }

    func updateIpCheckConfig(enabled: Bool, checkInterval: Int) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/api/system/updateIpCheckConfig", body: [
            "enabled": enabled,
            "checkInterval": checkInterval
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "IP 定时检测配置已保存")
    }

    func updateIpReputationConfig(
        preferredProvider: String,
        ipapiIsKey: String, clearIpapiIsKey: Bool,
        abuseIpDbKey: String, clearAbuseIpDbKey: Bool,
        ipqsKey: String, clearIpqsKey: Bool,
        proxyCheckKey: String, clearProxyCheckKey: Bool
    ) async throws -> (message: String, config: IpReputationConfigSnapshot?) {
        let raw = try await client.postJSON(baseURL, path: "/api/system/updateIpReputationConfig", body: [
            "preferredProvider": preferredProvider,
            "ipapiIsKey": ipapiIsKey,
            "clearIpapiIsKey": clearIpapiIsKey,
            "abuseIpDbKey": abuseIpDbKey,
            "clearAbuseIpDbKey": clearAbuseIpDbKey,
            "ipqsKey": ipqsKey,
            "clearIpqsKey": clearIpqsKey,
            "proxyCheckKey": proxyCheckKey,
            "clearProxyCheckKey": clearProxyCheckKey
        ])
        let msg = try JSONParse.ensureSuccess(raw, fallback: "IP 纯净度数据源与 API Key 已保存并刷新缓存")
        let dataObj = (JSONParse.object(raw)?["data"] as? [String: Any])
        return (msg, dataObj.map { Self.parseIpReputationConfig($0) })
    }

    func saveCarrierVps(_ node: CarrierVpsConfig) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/system/vps/saveConfig", body: [
            "type": node.type,
            "enabled": node.enabled,
            "serverIp": node.serverIp,
            "username": node.username,
            "password": node.password,
            "sshPort": node.sshPort
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "\(node.title) 配置已保存")
    }

    func testCarrierVps(_ node: CarrierVpsConfig) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/system/vps/testConnection", body: [
            "type": node.type,
            "enabled": node.enabled,
            "serverIp": node.serverIp,
            "username": node.username,
            "password": node.password,
            "sshPort": node.sshPort
        ], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "\(node.title) SSH 连接成功")
    }
}

// MARK: - 16. 域名与 CDN 服务（/dns/cloudflare/api/*, /dns/edgeone/api/*）

struct DomainCdnBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    private static func cleanComment(_ raw: Any?, fallback: String) -> String {
        let s = JSONParse.string(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s.lowercased() == "null" || s == "<null>" {
            return fallback
        }
        return s
    }

    // MARK: Cloudflare Zones & Records

    func fetchCloudflareZones() async throws -> [DnsZoneItem] {
        let zonesRaw = try await client.getJSON(baseURL, path: "/dns/cloudflare/api/zones")
        let zonesInner = try JSONParse.unwrapData(zonesRaw, fallbackMessage: "获取 Cloudflare 站点失败")
        let zones = JSONParse.array(zonesInner)
            ?? (JSONParse.object(zonesInner)?["zones"] as? [[String: Any]])
            ?? []
        return zones.compactMap { z in
            guard let id = JSONParse.nonEmptyString(z["id"] ?? z["zoneId"]) else { return nil }
            let name = JSONParse.nonEmptyString(z["name"] ?? z["domainName"]) ?? id
            let status = JSONParse.nonEmptyString(z["status"]) ?? "active"
            return DnsZoneItem(id: id, name: name, status: status)
        }
    }

    func fetchCloudflareRecords(zoneId: String) async throws -> [DnsRecordItem] {
        let recRaw = try await client.getJSON(baseURL, path: "/dns/cloudflare/api/zones/\(zoneId)/records", query: [
            "page": "1",
            "size": "100"
        ])
        let recInner = try JSONParse.unwrapData(recRaw, fallbackMessage: "获取 DNS 记录失败")
        let list: [[String: Any]]
        if let obj = JSONParse.object(recInner) {
            list = (obj["content"] as? [[String: Any]])
                ?? (obj["records"] as? [[String: Any]])
                ?? (obj["items"] as? [[String: Any]])
                ?? []
        } else {
            list = JSONParse.array(recInner) ?? []
        }
        return list.enumerated().map { idx, m in
            DnsRecordItem(
                id: JSONParse.nonEmptyString(m["id"] ?? m["recordId"]) ?? "cf-\(idx)",
                recordType: JSONParse.nonEmptyString(m["type"] ?? m["recordType"]) ?? "A",
                host: JSONParse.nonEmptyString(m["name"] ?? m["recordName"]) ?? "@",
                value: JSONParse.string(m["content"] ?? m["value"]),
                proxied: JSONParse.bool(m["proxied"]),
                ttl: JSONParse.int(m["ttl"]) <= 1 ? "Auto" : "\(JSONParse.int(m["ttl"]))s",
                linkedTarget: Self.cleanComment(m["comment"] ?? m["remark"], fallback: "Cloudflare DNS")
            )
        }
    }

    func fetchCloudflareRecordsWithZone(preferredZoneId: String? = nil) async throws -> (zones: [DnsZoneItem], zoneId: String, zoneName: String, records: [DnsRecordItem]) {
        let zones = try await fetchCloudflareZones()
        guard let target = zones.first(where: { $0.id == preferredZoneId }) ?? zones.first else {
            return ([], "", "", [])
        }
        let items = try await fetchCloudflareRecords(zoneId: target.id)
        return (zones, target.id, target.name, items)
    }

    func fetchCloudflareRecords() async throws -> [DnsRecordItem] {
        try await fetchCloudflareRecordsWithZone().records
    }

    /// 对齐 Mac `CloudflareService.createRecord` → `POST /dns/cloudflare/api/records`
    func createCloudflareRecord(zoneId: String, type: String, name: String, content: String, ttl: Int, proxied: Bool) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/dns/cloudflare/api/records", body: [
            "zoneId": zoneId,
            "type": type,
            "name": name,
            "content": content,
            "ttl": ttl,
            "proxied": proxied
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "DNS 记录已创建")
    }

    /// 对齐 Mac `CloudflareService.updateRecord` → `PUT /dns/cloudflare/api/records/{id}`
    func updateCloudflareRecord(recordId: String, zoneId: String, type: String, name: String, content: String, ttl: Int, proxied: Bool) async throws -> String {
        let raw = try await client.putJSON(baseURL, path: "/dns/cloudflare/api/records/\(recordId)", body: [
            "zoneId": zoneId,
            "recordType": type,
            "recordName": name,
            "content": content,
            "ttl": ttl,
            "proxied": proxied
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "DNS 记录已更新")
    }

    /// 对齐 Mac `CloudflareService.deleteRecord` → `DELETE /dns/cloudflare/api/records/{id}?zoneId=...`
    func deleteCloudflareRecord(recordId: String, zoneId: String) async throws -> String {
        let raw = try await client.deleteJSON(baseURL, path: "/dns/cloudflare/api/records/\(recordId)", query: ["zoneId": zoneId])
        return try JSONParse.ensureSuccess(raw, fallback: "DNS 记录已删除")
    }

    /// 对齐 Mac `CloudflareService.syncZone` → `POST /dns/cloudflare/api/zones/{zoneId}/sync`
    func syncCloudflareZone(zoneId: String, domainName: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/dns/cloudflare/api/zones/\(zoneId)/sync", body: ["domainName": domainName])
        return try JSONParse.ensureSuccess(raw, fallback: "已完成 Cloudflare 站点解析同步")
    }

    // MARK: EdgeOne Zones & Records

    func fetchEdgeOneZones() async throws -> [DnsZoneItem] {
        let zonesRaw = try await client.getJSON(baseURL, path: "/dns/edgeone/api/zones")
        let zonesInner = try JSONParse.unwrapData(zonesRaw, fallbackMessage: "获取 EdgeOne 站点失败")
        let zones = JSONParse.array(zonesInner)
            ?? (JSONParse.object(zonesInner)?["zones"] as? [[String: Any]])
            ?? []
        return zones.compactMap { z in
            guard let id = JSONParse.nonEmptyString(z["zoneId"] ?? z["id"]) else { return nil }
            let name = JSONParse.nonEmptyString(z["zoneName"] ?? z["name"] ?? z["domainName"]) ?? id
            let status = JSONParse.nonEmptyString(z["status"] ?? z["activeStatus"]) ?? "active"
            return DnsZoneItem(id: id, name: name, status: status)
        }
    }

    func fetchEdgeOneRecords(zoneId: String) async throws -> [DnsRecordItem] {
        let recRaw = try await client.getJSON(baseURL, path: "/dns/edgeone/api/records", query: [
            "zoneId": zoneId,
            "type": "dns"
        ])
        let recInner = try JSONParse.unwrapData(recRaw, fallbackMessage: "获取 EdgeOne 记录失败")
        let list: [[String: Any]]
        if let obj = JSONParse.object(recInner) {
            list = (obj["records"] as? [[String: Any]])
                ?? (obj["content"] as? [[String: Any]])
                ?? (obj["items"] as? [[String: Any]])
                ?? []
        } else {
            list = JSONParse.array(recInner) ?? []
        }
        return list.enumerated().map { idx, m in
            let ttlVal = JSONParse.int(m["ttl"])
            return DnsRecordItem(
                id: JSONParse.nonEmptyString(m["recordId"] ?? m["id"]) ?? "eo-\(idx)",
                recordType: JSONParse.nonEmptyString(m["type"] ?? m["recordType"]) ?? "A",
                host: JSONParse.nonEmptyString(m["name"] ?? m["recordName"]) ?? "@",
                value: JSONParse.string(m["content"] ?? m["value"]),
                proxied: JSONParse.bool(m["proxied"] ?? m["acceleration"]),
                ttl: ttlVal <= 1 ? "Auto" : "\(ttlVal)s",
                linkedTarget: Self.cleanComment(m["comment"] ?? m["location"], fallback: "EdgeOne DNS")
            )
        }
    }

    func fetchEdgeOneRecordsWithZone(preferredZoneId: String? = nil) async throws -> (zones: [DnsZoneItem], zoneId: String, zoneName: String, records: [DnsRecordItem]) {
        let zones = try await fetchEdgeOneZones()
        guard let target = zones.first(where: { $0.id == preferredZoneId }) ?? zones.first else {
            return ([], "", "", [])
        }
        let items = try await fetchEdgeOneRecords(zoneId: target.id)
        return (zones, target.id, target.name, items)
    }

    func fetchEdgeOneRecords() async throws -> [DnsRecordItem] {
        try await fetchEdgeOneRecordsWithZone().records
    }

    func createEdgeOneRecord(zoneId: String, type: String, name: String, content: String, ttl: Int) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/dns/edgeone/api/records", body: [
            "zoneId": zoneId,
            "type": type,
            "name": name,
            "content": content,
            "ttl": max(60, ttl)
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "EdgeOne DNS 记录已创建")
    }

    func updateEdgeOneRecord(recordId: String, zoneId: String, type: String, name: String, content: String, ttl: Int) async throws -> String {
        let raw = try await client.putJSON(baseURL, path: "/dns/edgeone/api/records/\(recordId)", body: [
            "zoneId": zoneId,
            "recordType": type,
            "recordName": name,
            "content": content,
            "ttl": max(60, ttl)
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "EdgeOne DNS 记录已更新")
    }

    func deleteEdgeOneRecord(recordId: String) async throws -> String {
        let raw = try await client.deleteJSON(baseURL, path: "/dns/edgeone/api/records/\(recordId)")
        return try JSONParse.ensureSuccess(raw, fallback: "EdgeOne DNS 记录已删除")
    }

    func syncEdgeOneZone(zoneId: String, domainName: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/dns/edgeone/api/zones/\(zoneId)/sync", body: ["domainName": domainName])
        return try JSONParse.ensureSuccess(raw, fallback: "已完成 EdgeOne 站点解析同步")
    }

    // MARK: 密钥配置（对齐 Mac `KeyConfigService`：/api/system/domainProviderConfigs 等）

    func fetchProviderConfigs() async throws -> DomainProviderConfigModel {
        let raw = try await client.getJSON(baseURL, path: "/api/system/domainProviderConfigs")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "读取域名商密钥配置失败")
        let root = JSONParse.object(inner) ?? [:]
        var out = DomainProviderConfigModel()
        if let cf = root["cloudflare"] as? [String: Any] {
            out.cfEnabled = JSONParse.bool(cf["enabled"])
            out.cfApiToken = JSONParse.string(cf["apiToken"])
            out.cfEmail = JSONParse.string(cf["email"])
            out.cfZoneId = JSONParse.string(cf["zoneId"])
        }
        if let eo = root["edgeone"] as? [String: Any] ?? root["edgeOne"] as? [String: Any] {
            out.eoEnabled = JSONParse.bool(eo["enabled"])
            out.eoSecretId = JSONParse.string(eo["secretId"])
            out.eoSecretKey = JSONParse.string(eo["secretKey"])
            let r = JSONParse.string(eo["region"])
            out.eoRegion = r.isEmpty ? "ap-guangzhou" : r
        }
        return out
    }

    func updateCloudflareConfig(enabled: Bool, apiToken: String, email: String, zoneId: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/api/system/updateCloudflareConfig", body: [
            "enabled": enabled,
            "apiToken": apiToken,
            "email": email,
            "zoneId": zoneId
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "Cloudflare 配置已保存")
    }

    func testCloudflareConfig(enabled: Bool, apiToken: String, email: String, zoneId: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/api/system/testCloudflareConnection", body: [
            "enabled": enabled,
            "apiToken": apiToken,
            "email": email,
            "zoneId": zoneId
        ], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "Cloudflare API 连接正常")
    }

    func updateEdgeOneConfig(enabled: Bool, secretId: String, secretKey: String, region: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/api/system/updateEdgeOneConfig", body: [
            "enabled": enabled,
            "secretId": secretId,
            "secretKey": secretKey,
            "region": region
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "EdgeOne 配置已保存")
    }

    func testEdgeOneConfig(enabled: Bool, secretId: String, secretKey: String, region: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/api/system/testEdgeOneConnection", body: [
            "enabled": enabled,
            "secretId": secretId,
            "secretKey": secretKey,
            "region": region
        ], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "EdgeOne API 连接正常")
    }
}

// MARK: - 17. 存储 / 镜像仓库 / 邮件服务（/api/oci/block-storage/overview, /oci/storage/buckets, /api/oci/container-registry/overview, /email/tenant/list）

struct StorageRegistryMailBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func fetchBlockVolumes(tenantId: Int64, refresh: Bool = false) async throws -> [StorageVolumeItem] {
        var query = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(baseURL, path: "/api/oci/block-storage/overview", query: query, longTimeout: true)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取块存储卷失败")
        let obj = JSONParse.object(inner) ?? [:]
        var results: [StorageVolumeItem] = []

        if let bootVols = obj["bootVolumes"] as? [[String: Any]] {
            for (idx, v) in bootVols.enumerated() {
                results.append(StorageVolumeItem(
                    id: JSONParse.nonEmptyString(v["id"]) ?? "boot-\(idx)",
                    name: JSONParse.nonEmptyString(v["displayName"]) ?? "Boot Volume",
                    kindLabel: "引导卷",
                    sizeGB: JSONParse.int(v["sizeInGBs"]),
                    attachedInstance: JSONParse.nonEmptyString(v["attachedInstanceName"]) ?? "已挂载",
                    vpu: JSONParse.int(v["vpusPerGB"])
                ))
            }
        }
        if let blockVols = obj["volumes"] as? [[String: Any]] ?? obj["blockVolumes"] as? [[String: Any]] {
            for (idx, v) in blockVols.enumerated() {
                results.append(StorageVolumeItem(
                    id: JSONParse.nonEmptyString(v["id"]) ?? "vol-\(idx)",
                    name: JSONParse.nonEmptyString(v["displayName"]) ?? "Block Volume",
                    kindLabel: "数据块卷",
                    sizeGB: JSONParse.int(v["sizeInGBs"]),
                    attachedInstance: JSONParse.nonEmptyString(v["attachedInstanceName"]) ?? "未挂载",
                    vpu: JSONParse.int(v["vpusPerGB"])
                ))
            }
        }
        return results
    }

    func fetchBuckets(tenantId: Int64, refresh: Bool = false) async throws -> [String] {
        var query = ["tenantId": "\(tenantId)", "limit": "20"]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(baseURL, path: "/oci/storage/buckets", query: query)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取存储桶失败")
        let arr = (JSONParse.object(inner)?["items"] as? [[String: Any]]) ?? JSONParse.array(inner) ?? []
        return arr.compactMap { JSONParse.nonEmptyString($0["name"]) }
    }

    /// 对齐 Mac `BlockStorageService.updateVolume` → `/api/oci/block-storage/(boot-volume|volume)/update`
    func updateVolume(tenantId: Int64, volumeId: String, isBoot: Bool, displayName: String, sizeInGBs: Int64, vpusPerGB: Int) async throws -> String {
        let path = isBoot ? "/api/oci/block-storage/boot-volume/update" : "/api/oci/block-storage/volume/update"
        let idKey = isBoot ? "bootVolumeId" : "volumeId"
        var body: [String: Any] = [
            "tenantId": tenantId,
            idKey: volumeId,
            "sizeInGBs": sizeInGBs,
            "vpusPerGB": vpusPerGB
        ]
        if !displayName.isEmpty { body["displayName"] = displayName }
        let raw = try await client.postJSON(baseURL, path: path, body: body, longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "卷容量与 VPU 配置已更新")
    }

    /// 对齐 Mac `BlockStorageService.createBackup` → `/api/oci/block-storage/(boot-backup|volume-backup)/create`
    func createBackup(tenantId: Int64, volumeId: String, isBoot: Bool, displayName: String, type: String) async throws -> String {
        let path = isBoot ? "/api/oci/block-storage/boot-backup/create" : "/api/oci/block-storage/volume-backup/create"
        let idKey = isBoot ? "bootVolumeId" : "volumeId"
        var body: [String: Any] = [
            "tenantId": tenantId,
            idKey: volumeId,
            "type": type
        ]
        if !displayName.isEmpty { body["displayName"] = displayName }
        let raw = try await client.postJSON(baseURL, path: path, body: body, longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "快照备份任务已提交")
    }

    // MARK: - 对象存储详情 / 对象列表 / PAR（对齐 Mac `StorageService`）

    struct StorageObjectModel: Identifiable, Equatable, Sendable {
        var id: String { name }
        var name: String
        var sizeBytes: Int64
        var timeModified: String
    }

    struct StorageParModel: Identifiable, Equatable, Sendable {
        var id: String
        var name: String
        var accessType: String
        var objectName: String
        var timeExpires: String
    }

    func fetchNamespace(tenantId: Int64) async throws -> String {
        let raw = try await client.getJSON(baseURL, path: "/oci/storage/namespace", query: ["tenantId": "\(tenantId)"])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取命名空间失败")
        if let obj = JSONParse.object(inner), let ns = JSONParse.nonEmptyString(obj["namespace"]) {
            return ns
        }
        if let s = String(data: inner, encoding: .utf8)?.trimmingCharacters(in: CharacterSet(charactersIn: "\" \n\r")), !s.isEmpty {
            return s
        }
        throw APIError.serverMessage("获取命名空间失败")
    }

    func listObjects(tenantId: Int64, namespace: String, bucketName: String, prefix: String = "", limit: Int = 50) async throws -> [StorageObjectModel] {
        var q: [String: String] = [
            "tenantId": "\(tenantId)",
            "namespace": namespace,
            "bucketName": bucketName,
            "limit": "\(limit)"
        ]
        if !prefix.isEmpty { q["prefix"] = prefix }
        let raw = try await client.getJSON(baseURL, path: "/oci/storage/objects", query: q)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取对象列表失败")
        let arr = (JSONParse.object(inner)?["items"] as? [[String: Any]])
            ?? (JSONParse.object(inner)?["objects"] as? [[String: Any]])
            ?? JSONParse.array(inner)
            ?? []
        return arr.compactMap { m in
            guard let name = JSONParse.nonEmptyString(m["name"]) else { return nil }
            return StorageObjectModel(
                name: name,
                sizeBytes: JSONParse.int64(m["size"]),
                timeModified: JSONParse.dateString(m["timeModified"] ?? m["timeCreated"])
            )
        }
    }

    func listPars(tenantId: Int64, namespace: String, bucketName: String) async throws -> [StorageParModel] {
        let raw = try await client.getJSON(baseURL, path: "/oci/storage/par/list", query: [
            "tenantId": "\(tenantId)",
            "namespace": namespace,
            "bucketName": bucketName
        ])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取预认证请求失败")
        let arr = (JSONParse.object(inner)?["items"] as? [[String: Any]]) ?? JSONParse.array(inner) ?? []
        return arr.enumerated().map { idx, m in
            StorageParModel(
                id: JSONParse.nonEmptyString(m["id"]) ?? "par-\(idx)",
                name: JSONParse.nonEmptyString(m["name"]) ?? "PAR #\(idx + 1)",
                accessType: JSONParse.nonEmptyString(m["accessType"]) ?? "AnyObjectRead",
                objectName: JSONParse.string(m["objectName"]),
                timeExpires: JSONParse.dateString(m["timeExpires"])
            )
        }
    }

    func presignedURL(tenantId: Int64, namespace: String, bucketName: String, objectName: String, validitySeconds: Int64 = 3600) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/storage/object/presigned", body: [
            "tenantId": tenantId,
            "namespace": namespace,
            "bucketName": bucketName,
            "objectName": objectName,
            "validitySeconds": validitySeconds
        ])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "生成预签名链接失败")
        if let obj = JSONParse.object(inner), let u = JSONParse.nonEmptyString(obj["url"] ?? obj["accessUri"]) {
            return u
        }
        throw APIError.serverMessage("未返回有效的预签名链接")
    }

    func createPar(tenantId: Int64, namespace: String, bucketName: String, name: String, accessType: String, validitySeconds: Int64 = 86400) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/oci/storage/par/create", body: [
            "tenantId": tenantId,
            "namespace": namespace,
            "bucketName": bucketName,
            "name": name,
            "accessType": accessType,
            "validitySeconds": validitySeconds
        ])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "创建预认证请求失败")
        if let obj = JSONParse.object(inner), let u = JSONParse.nonEmptyString(obj["fullUrl"] ?? obj["accessUri"] ?? obj["url"]) {
            return u
        }
        return try JSONParse.ensureSuccess(raw, fallback: "已创建预认证请求 (PAR)")
    }

    // MARK: - 容器镜像仓库 OCIR（对齐 Mac `RegistryService` → `/api/oci/container-registry/*`）

    struct RegistryRepoModel: Identifiable, Equatable, Sendable {
        var id: String
        var displayName: String
        var namespace: String
        var isPublic: Bool
        var isImmutable: Bool
        var imageCount: Int
        var layersSizeInBytes: Int64
        var timeCreated: String
        var fullPath: String
    }

    struct RegistryOverviewModel: Equatable, Sendable {
        var region: String = ""
        var registryEndpoint: String = ""
        var namespace: String = ""
        var repositoryCount: Int = 0
        var publicCount: Int = 0
        var privateCount: Int = 0
        var imageCount: Int = 0
        var freeLimitGBs: Int = 500
        var repositories: [RegistryRepoModel] = []
    }

    struct RegistryImageModel: Identifiable, Equatable, Sendable {
        var id: String
        var displayName: String
        var version: String
        var digest: String
        var timeCreated: String
        var pullReference: String
    }

    func fetchRegistryOverview(tenantId: Int64, refresh: Bool = false) async throws -> RegistryOverviewModel {
        var query = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(baseURL, path: "/api/oci/container-registry/overview", query: query, longTimeout: true)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "加载容器镜像仓库总览失败")
        let d = JSONParse.object(inner) ?? [:]
        let summary = (d["summary"] as? [String: Any]) ?? [:]
        let repos = ((d["repositories"] as? [[String: Any]]) ?? []).enumerated().map { idx, r in
            RegistryRepoModel(
                id: JSONParse.nonEmptyString(r["id"]) ?? "repo-\(idx)",
                displayName: JSONParse.nonEmptyString(r["displayName"]) ?? "repository-\(idx)",
                namespace: JSONParse.string(r["namespace"]),
                isPublic: JSONParse.bool(r["isPublic"]),
                isImmutable: JSONParse.bool(r["isImmutable"]),
                imageCount: JSONParse.int(r["imageCount"]),
                layersSizeInBytes: JSONParse.int64(r["layersSizeInBytes"]),
                timeCreated: JSONParse.dateString(r["timeCreated"]),
                fullPath: JSONParse.string(r["fullPath"])
            )
        }
        return RegistryOverviewModel(
            region: JSONParse.string(d["region"]),
            registryEndpoint: JSONParse.string(d["registryEndpoint"]),
            namespace: JSONParse.string(d["namespace"]),
            repositoryCount: max(JSONParse.int(summary["repositoryCount"]), repos.count),
            publicCount: JSONParse.int(summary["publicCount"]),
            privateCount: JSONParse.int(summary["privateCount"]),
            imageCount: JSONParse.int(summary["imageCount"]),
            freeLimitGBs: max(500, JSONParse.int(summary["freeLimitGBs"])),
            repositories: repos
        )
    }

    func listRegistryImages(tenantId: Int64, repositoryId: String, repositoryName: String, namespace: String, refresh: Bool = false) async throws -> [RegistryImageModel] {
        var q: [String: String] = ["tenantId": "\(tenantId)"]
        if !repositoryId.isEmpty { q["repositoryId"] = repositoryId }
        if !repositoryName.isEmpty { q["repositoryName"] = repositoryName }
        if !namespace.isEmpty { q["namespace"] = namespace }
        if refresh { q["refresh"] = "true" }
        let raw = try await client.getJSON(baseURL, path: "/api/oci/container-registry/images", query: q, longTimeout: true)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "加载容器镜像列表失败")
        let arr = (JSONParse.object(inner)?["items"] as? [[String: Any]]) ?? JSONParse.array(inner) ?? []
        return arr.enumerated().map { idx, m in
            RegistryImageModel(
                id: JSONParse.nonEmptyString(m["id"]) ?? "img-\(idx)",
                displayName: JSONParse.nonEmptyString(m["displayName"]) ?? repositoryName,
                version: JSONParse.nonEmptyString(m["version"]) ?? "latest",
                digest: JSONParse.string(m["digest"]),
                timeCreated: JSONParse.dateString(m["timeCreated"]),
                pullReference: JSONParse.string(m["pullReference"])
            )
        }
    }

    // MARK: - OCI 邮件服务（对齐 Mac `EmailService` → `/email/tenant/list`, `/email/receive/list`, `/email/body/list`）

    struct EmailTenantConfigModel: Identifiable, Equatable, Sendable {
        var id: Int64
        var tenantId: Int64
        var tenantName: String
        var domainName: String
        var senderEmail: String
        var active: Bool
        var dailyEmailLimit: Int64
        var todaySentCount: Int64
    }

    struct EmailContactModel: Identifiable, Equatable, Sendable {
        var id: Int64
        var name: String
        var email: String
    }

    struct EmailRecordModel: Identifiable, Equatable, Sendable {
        var id: String
        var title: String
        var senderEmail: String
        var receiveTotal: Int64
        var receiveSuccessTotal: Int64
        var receiveFailTotal: Int64
        var createTime: String
    }

    private func extractPageContent(_ raw: Data) -> [[String: Any]] {
        if let root = JSONParse.object(raw) {
            if let arr = root["content"] as? [[String: Any]] { return arr }
            if let data = root["data"] as? [String: Any] {
                if let arr = data["content"] as? [[String: Any]] { return arr }
                if let arr = data["records"] as? [[String: Any]] { return arr }
                if let arr = data["list"] as? [[String: Any]] { return arr }
            }
            if let arr = root["data"] as? [[String: Any]] { return arr }
        }
        return JSONParse.array(raw) ?? []
    }

    func fetchEnabledEmailConfigs() async throws -> [EmailTenantConfigModel] {
        let raw = try await client.postJSON(baseURL, path: "/email/tenant/list", body: [
            "pageNum": 1,
            "pageSize": 50,
            "sort": "createdTime",
            "order": "desc"
        ])
        return extractPageContent(raw).enumerated().map { idx, m in
            EmailTenantConfigModel(
                id: JSONParse.int64(m["id"]) > 0 ? JSONParse.int64(m["id"]) : Int64(idx + 1),
                tenantId: JSONParse.int64(m["tenantId"]),
                tenantName: JSONParse.nonEmptyString(m["tenantName"] ?? m["tenancyName"]) ?? "租户 #\(JSONParse.int64(m["tenantId"]))",
                domainName: JSONParse.string(m["domainName"] ?? m["emailDomain"]),
                senderEmail: JSONParse.string(m["senderEmail"] ?? m["fromEmail"]),
                active: m["active"] == nil ? true : JSONParse.bool(m["active"]),
                dailyEmailLimit: max(1, JSONParse.int64(m["dailyEmailLimit"])),
                todaySentCount: JSONParse.int64(m["todaySentCount"])
            )
        }
    }

    func fetchEmailContacts() async throws -> [EmailContactModel] {
        let raw = try await client.postJSON(baseURL, path: "/email/receive/list", body: [
            "pageNum": 1,
            "pageSize": 50,
            "sort": "createTime",
            "order": "desc"
        ])
        return extractPageContent(raw).enumerated().map { idx, m in
            EmailContactModel(
                id: JSONParse.int64(m["id"]) > 0 ? JSONParse.int64(m["id"]) : Int64(idx + 1),
                name: JSONParse.nonEmptyString(m["name"]) ?? "收件人 #\(idx + 1)",
                email: JSONParse.string(m["email"])
            )
        }
    }

    func fetchEmailRecords() async throws -> [EmailRecordModel] {
        let raw = try await client.postJSON(baseURL, path: "/email/body/list", body: [
            "pageNum": 1,
            "pageSize": 20,
            "sort": "createTime",
            "order": "desc"
        ])
        return extractPageContent(raw).enumerated().map { idx, m in
            EmailRecordModel(
                id: JSONParse.nonEmptyString(m["emailBodyId"] ?? m["id"]) ?? "mail-\(idx)",
                title: JSONParse.nonEmptyString(m["title"]) ?? "无主题邮件",
                senderEmail: JSONParse.string(m["senderEmail"]),
                receiveTotal: JSONParse.int64(m["receiveTotal"]),
                receiveSuccessTotal: JSONParse.int64(m["receiveSuccessTotal"]),
                receiveFailTotal: JSONParse.int64(m["receiveFailTotal"]),
                createTime: JSONParse.dateString(m["createTime"])
            )
        }
    }
}

// MARK: - 18. 通知与安全设置服务（/api/system/notifyConfigs, /api/system/test*, /api/security/ip-whitelist）

struct NotifySecurityBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func fetchNotifyChannels() async throws -> [NotifyChannelItem] {
        let raw = try await client.getJSON(baseURL, path: "/api/system/notifyConfigs")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取通知配置失败")
        let obj = JSONParse.object(inner) ?? [:]

        let tgEnabled = JSONParse.bool((obj["telegram"] as? [String: Any])?["enabled"] ?? obj["tgEnabled"])
        let barkEnabled = JSONParse.bool((obj["bark"] as? [String: Any])?["enabled"] ?? obj["barkEnabled"])
        let dingEnabled = JSONParse.bool((obj["dingTalk"] as? [String: Any])?["enabled"] ?? obj["dingTalkEnabled"])
        let feishuEnabled = JSONParse.bool((obj["feishu"] as? [String: Any])?["enabled"] ?? obj["feishuEnabled"])

        return [
            NotifyChannelItem(id: "telegram", name: "Telegram Bot", subtitle: "双向指令 · 抢机成功与登录验证码", eventsLabel: "开机 / 告警 / 验证码", systemImage: "paperplane.fill", enabled: tgEnabled),
            NotifyChannelItem(id: "bark", name: "Bark iOS 推送", subtitle: "原生 APNs 即时触达", eventsLabel: "开机成功 / 异常掉线", systemImage: "bell.badge.fill", enabled: barkEnabled),
            NotifyChannelItem(id: "dingtalk", name: "钉钉群机器人", subtitle: "Webhook 加签推送", eventsLabel: "巡检摘要 / 故障告警", systemImage: "message.fill", enabled: dingEnabled),
            NotifyChannelItem(id: "feishu", name: "飞书群机器人", subtitle: "卡片消息通知", eventsLabel: "运维审计 / 账单告警", systemImage: "bird.fill", enabled: feishuEnabled)
        ]
    }

    struct NotifyChannelDetail: Equatable, Sendable {
        var id: String // telegram / bark / dingtalk / feishu
        var enabled: Bool = false
        // Telegram
        var botToken: String = ""
        var chatId: String = ""
        var chatName: String = ""
        // Bark
        var barkUrl: String = "https://api.day.app"
        var deviceKey: String = ""
        // DingTalk / Feishu
        var webhook: String = ""
        var secret: String = ""
    }

    func fetchNotifyDetails() async throws -> [String: NotifyChannelDetail] {
        let raw = try await client.getJSON(baseURL, path: "/api/system/notifyConfigs")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取通知详情配置失败")
        let obj = JSONParse.object(inner) ?? [:]
        let tg = (obj["telegram"] as? [String: Any]) ?? [:]
        let bark = (obj["bark"] as? [String: Any]) ?? [:]
        let ding = (obj["dingTalk"] as? [String: Any]) ?? (obj["dingtalk"] as? [String: Any]) ?? [:]
        let feishu = (obj["feishu"] as? [String: Any]) ?? [:]

        let barkURLStr = JSONParse.string(bark["url"])
        let tgToken = JSONParse.nonEmptyString(tg["botToken"] ?? tg["token"] ?? obj["tgBotToken"]) ?? ""
        let tgChatId = JSONParse.nonEmptyString(tg["chatId"] ?? tg["chat_id"] ?? obj["tgChatId"]) ?? ""
        let tgChatName = JSONParse.nonEmptyString(tg["chatName"] ?? tg["chat_name"] ?? obj["tgChatName"]) ?? ""
        return [
            "telegram": NotifyChannelDetail(
                id: "telegram",
                enabled: JSONParse.bool(tg["enabled"] ?? obj["tgEnabled"]),
                botToken: tgToken,
                chatId: tgChatId,
                chatName: tgChatName
            ),
            "bark": NotifyChannelDetail(
                id: "bark",
                enabled: JSONParse.bool(bark["enabled"]),
                barkUrl: barkURLStr.isEmpty ? "https://api.day.app" : barkURLStr,
                deviceKey: JSONParse.string(bark["deviceKey"])
            ),
            "dingtalk": NotifyChannelDetail(
                id: "dingtalk",
                enabled: JSONParse.bool(ding["enabled"]),
                webhook: JSONParse.string(ding["webhook"]),
                secret: JSONParse.string(ding["secret"])
            ),
            "feishu": NotifyChannelDetail(
                id: "feishu",
                enabled: JSONParse.bool(feishu["enabled"]),
                webhook: JSONParse.string(feishu["webhook"]),
                secret: JSONParse.string(feishu["secret"])
            )
        ]
    }

    func saveNotifyDetail(_ detail: NotifyChannelDetail) async throws -> String {
        switch detail.id {
        case "telegram":
            let raw = try await client.postJSON(baseURL, path: "/api/system/updateTelegramConfig", body: [
                "enabled": detail.enabled,
                "botToken": detail.botToken,
                "chatId": detail.chatId,
                "chatName": detail.chatName
            ])
            return try JSONParse.ensureSuccess(raw, fallback: "Telegram 配置已保存")
        case "bark":
            let raw = try await client.postJSON(baseURL, path: "/api/system/updateBarkConfig", body: [
                "enabled": detail.enabled,
                "url": detail.barkUrl,
                "deviceKey": detail.deviceKey
            ])
            return try JSONParse.ensureSuccess(raw, fallback: "Bark 配置已保存")
        case "dingtalk":
            let raw = try await client.postJSON(baseURL, path: "/api/system/updateDingTalkConfig", body: [
                "enabled": detail.enabled,
                "webhook": detail.webhook,
                "secret": detail.secret
            ])
            return try JSONParse.ensureSuccess(raw, fallback: "钉钉配置已保存")
        case "feishu":
            let raw = try await client.postJSON(baseURL, path: "/api/system/updateFeishuConfig", body: [
                "enabled": detail.enabled,
                "webhook": detail.webhook,
                "secret": detail.secret
            ])
            return try JSONParse.ensureSuccess(raw, fallback: "飞书配置已保存")
        default:
            throw APIError.serverMessage("未知通知渠道：\(detail.id)")
        }
    }

    func testChannel(_ id: String) async throws -> String {
        let path: String
        switch id {
        case "telegram": path = "/api/system/testTgTalk"
        case "bark": path = "/api/system/testBark"
        case "dingtalk": path = "/api/system/testDingTalk"
        case "feishu": path = "/api/system/testFeishu"
        default: path = "/api/system/testTgTalk"
        }
        let raw = try await client.postJSON(baseURL, path: path, body: [:])
        return try JSONParse.ensureSuccess(raw, fallback: "测试消息已发送")
    }

    func fetchIpWhitelistSummary() async throws -> String {
        let detail = try await fetchIpWhitelistDetail()
        return detail.enabled
            ? "IP 白名单已启用（共 \(detail.entries.count) 条规则）"
            : "IP 白名单未启用（已存 \(detail.entries.count) 条）"
    }

    struct SecurityOverviewModel: Equatable, Sendable {
        var currentUsername: String = ""
        var mfaEnabled: Bool = false
        var mfaIssuer: String = "OCI-Pool Verify"
        var channelNotifyEnabled: Bool = false
        var turnstileEnabled: Bool = false
    }

    struct TelegramRecoveryModel: Equatable, Sendable {
        var telegramEnabled: Bool = false
        var telegramPrivateChatValid: Bool = false
        var boundChatIdMasked: String = ""
        var hasActiveCode: Bool = false
        var issuedAt: String = ""
        var rateLimited: Bool = false
        var remainingLockSeconds: Int = 0
    }

    struct IpWhitelistEntryModel: Identifiable, Equatable, Sendable {
        var cidr: String
        var remark: String
        var createdAt: String
        var id: String { cidr }
    }

    struct IpWhitelistBlockedModel: Identifiable, Equatable, Sendable {
        var id: String
        var ip: String
        var method: String
        var path: String
        var blockedAt: String
    }

    struct IpWhitelistDetailModel: Equatable, Sendable {
        var enabled: Bool = false
        var effectiveEnabled: Bool = false
        var allowLoopback: Bool = true
        var currentIp: String = ""
        var currentIpAllowed: Bool = false
        var entries: [IpWhitelistEntryModel] = []
        var blockedTotal: Int = 0
        var recentBlocked: [IpWhitelistBlockedModel] = []
    }

    struct IpBanItemModel: Identifiable, Equatable, Sendable {
        var id: String
        var ipAddress: String
        var source: String
        var reason: String
        var status: Int
        var createTime: String
        var isActive: Bool { status == 1 }
    }

    /// 对齐 Mac `SecuritySettingsService.fetchConfigs` → `GET /api/system/securitySettingsConfigs`
    func fetchSecurityOverview() async throws -> SecurityOverviewModel {
        let raw = try await client.getJSON(baseURL, path: "/api/system/securitySettingsConfigs")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "读取安全设置失败")
        let obj = JSONParse.object(inner) ?? [:]
        let mfa = (obj["mfa"] as? [String: Any]) ?? [:]
        let turnstile = (obj["turnstile"] as? [String: Any]) ?? [:]
        let issuer = JSONParse.string(mfa["issuer"])
        return SecurityOverviewModel(
            currentUsername: JSONParse.string(obj["currentUsername"]),
            mfaEnabled: JSONParse.bool(mfa["enabled"]),
            mfaIssuer: issuer.isEmpty ? "OCI-Pool Verify" : issuer,
            channelNotifyEnabled: JSONParse.bool(obj["channelNotifyEnabled"]),
            turnstileEnabled: JSONParse.bool(turnstile["enabled"])
        )
    }

    /// 对齐 Mac `SecuritySettingsService.updateMfa` → `POST /api/system/updateMfaConfig`
    func updateMfa(enabled: Bool, issuer: String = "OCI-Pool Verify") async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/api/system/updateMfaConfig", body: [
            "enabled": enabled,
            "issuer": issuer.isEmpty ? "OCI-Pool Verify" : issuer
        ])
        return try JSONParse.ensureSuccess(raw, fallback: enabled ? "已开启 TOTP 双因素认证" : "已关闭 TOTP 双因素认证")
    }

    /// 对齐 Mac `SecuritySettingsService.fetchTelegramRecoveryStatus` → `GET /api/security/telegram-recovery/status`
    func fetchTelegramRecoveryStatus() async throws -> TelegramRecoveryModel {
        let raw = try await client.getJSON(baseURL, path: "/api/security/telegram-recovery/status")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "读取 Telegram 登录恢复状态失败")
        let obj = JSONParse.object(inner) ?? [:]
        return TelegramRecoveryModel(
            telegramEnabled: JSONParse.bool(obj["telegramEnabled"]),
            telegramPrivateChatValid: JSONParse.bool(obj["telegramPrivateChatValid"]),
            boundChatIdMasked: JSONParse.string(obj["boundChatIdMasked"]),
            hasActiveCode: JSONParse.bool(obj["hasActiveCode"]),
            issuedAt: JSONParse.dateString(obj["issuedAt"]),
            rateLimited: JSONParse.bool(obj["rateLimited"]),
            remainingLockSeconds: JSONParse.int(obj["remainingLockSeconds"])
        )
    }

    /// 对齐 Mac `SecuritySettingsService.fetchIpWhitelist` → `GET /api/security/ip-whitelist`
    func fetchIpWhitelistDetail() async throws -> IpWhitelistDetailModel {
        let raw = try await client.getJSON(baseURL, path: "/api/security/ip-whitelist")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取 IP 白名单失败")
        let obj = JSONParse.object(inner) ?? [:]
        return Self.parseIpWhitelistDetail(obj)
    }

    /// 对齐 Mac `SecuritySettingsService.saveIpWhitelist` → `POST /api/security/ip-whitelist/save`
    func saveIpWhitelist(enabled: Bool, allowLoopback: Bool, entries: [IpWhitelistEntryModel]) async throws -> IpWhitelistDetailModel {
        let payloadEntries: [[String: Any]] = entries.map {
            ["cidr": $0.cidr, "remark": $0.remark, "createdAt": $0.createdAt]
        }
        let raw = try await client.postJSON(baseURL, path: "/api/security/ip-whitelist/save", body: [
            "enabled": enabled,
            "allowLoopback": allowLoopback,
            "entries": payloadEntries
        ])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "保存 IP 白名单失败")
        return Self.parseIpWhitelistDetail(JSONParse.object(inner) ?? [:])
    }

    /// 对齐 Mac `SecuritySettingsService.addCurrentIpToWhitelist` → `POST /api/security/ip-whitelist/add-current`
    func addCurrentIpToWhitelist(remark: String = "iOS 当前访问 IP") async throws -> IpWhitelistDetailModel {
        let raw = try await client.postJSON(baseURL, path: "/api/security/ip-whitelist/add-current", body: ["remark": remark])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "加入当前 IP 失败")
        return Self.parseIpWhitelistDetail(JSONParse.object(inner) ?? [:])
    }

    /// 对齐 Mac `SecuritySettingsService.fetchIpBans` → `GET /api/system/ip-bans`
    func fetchIpBans(page: Int = 1, size: Int = 20) async throws -> [IpBanItemModel] {
        let raw = try await client.getJSON(baseURL, path: "/api/system/ip-bans", query: ["page": "\(page)", "size": "\(size)"])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取 IP 封禁列表失败")
        let obj = JSONParse.object(inner) ?? [:]
        let items = (obj["items"] as? [[String: Any]]) ?? []
        return items.enumerated().map { idx, row in
            IpBanItemModel(
                id: JSONParse.nonEmptyString(row["id"]) ?? "ban-\(idx)",
                ipAddress: JSONParse.string(row["ipAddress"]),
                source: JSONParse.string(row["source"]),
                reason: JSONParse.string(row["reason"]),
                status: JSONParse.int(row["status"]),
                createTime: JSONParse.dateString(row["createTime"])
            )
        }
    }

    /// 对齐 Mac `SecuritySettingsService.unbanIp` → `POST /api/system/ip-bans/{id}/unban`
    func unbanIp(id: String) async throws -> String {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let raw = try await client.postJSON(baseURL, path: "/api/system/ip-bans/\(encoded)/unban", body: [:])
        return try JSONParse.ensureSuccess(raw, fallback: "已解除封禁")
    }

    private static func parseIpWhitelistDetail(_ obj: [String: Any]) -> IpWhitelistDetailModel {
        let rawEntries = (obj["entries"] as? [[String: Any]]) ?? []
        let entries = rawEntries.map { row in
            IpWhitelistEntryModel(
                cidr: JSONParse.string(row["cidr"]),
                remark: JSONParse.string(row["remark"]),
                createdAt: JSONParse.dateString(row["createdAt"])
            )
        }
        let rawBlocked = (obj["recentBlocked"] as? [[String: Any]]) ?? []
        let blocked = rawBlocked.enumerated().map { idx, row in
            IpWhitelistBlockedModel(
                id: "blk-\(idx)-\(JSONParse.string(row["ip"]))",
                ip: JSONParse.string(row["ip"]),
                method: JSONParse.string(row["method"]),
                path: JSONParse.string(row["path"]),
                blockedAt: JSONParse.dateString(row["blockedAt"])
            )
        }
        return IpWhitelistDetailModel(
            enabled: JSONParse.bool(obj["enabled"]),
            effectiveEnabled: JSONParse.bool(obj["effectiveEnabled"]),
            allowLoopback: obj["allowLoopback"] == nil ? true : JSONParse.bool(obj["allowLoopback"]),
            currentIp: JSONParse.string(obj["currentIp"]),
            currentIpAllowed: JSONParse.bool(obj["currentIpAllowed"]),
            entries: entries,
            blockedTotal: JSONParse.int(obj["blockedTotal"]),
            recentBlocked: blocked
        )
    }
}

// MARK: - 19. MFA 密钥库、备忘录与迁移服务（/api/mfa/keys, /api/memos, /migration/exportEncrypted）

struct MfaMemoMigrationBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func fetchMfaKeys() async throws -> [MfaVaultItem] {
        let raw = try await client.getJSON(baseURL, path: "/api/mfa/keys")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取 MFA 密钥库失败")
        let arr = JSONParse.array(inner) ?? (JSONParse.object(inner)?["keys"] as? [[String: Any]]) ?? []
        return arr.enumerated().map { idx, m in
            let title = JSONParse.nonEmptyString(m["keyName"] ?? m["name"] ?? m["title"]) ?? "MFA #\(idx + 1)"
            return MfaVaultItem(
                id: JSONParse.nonEmptyString(m["id"]) ?? title,
                title: title,
                issuer: JSONParse.nonEmptyString(m["issuer"]) ?? "Oracle Cloud",
                secretBase32: JSONParse.nonEmptyString(m["secretKey"] ?? m["secret"]) ?? ""
            )
        }
    }

    func saveMfaKey(keyName: String, secretKey: String, issuer: String) async throws -> String {
        let raw = try await client.postForm(baseURL, path: "/save-secret", fields: [
            "keyName": keyName,
            "secretKey": secretKey,
            "issuer": issuer
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "MFA 密钥已安全保存")
    }

    func fetchMemos() async throws -> [MemoItem] {
        let raw = try await client.getJSON(baseURL, path: "/api/memos")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取备忘录失败")
        let arr = JSONParse.array(inner) ?? []
        return arr.enumerated().map { idx, m in
            let summary = JSONParse.string(m["summary"])
            let content = JSONParse.string(m["content"])
            let previewText = !summary.isEmpty ? summary : content
            return MemoItem(
                id: JSONParse.nonEmptyString(m["id"]) ?? "memo-\(idx)",
                title: JSONParse.nonEmptyString(m["title"]) ?? "未命名笔记",
                preview: previewText,
                updatedAt: JSONParse.dateString(m["updatedAt"] ?? m["updateTime"] ?? m["createdAt"]),
                pinned: JSONParse.bool(m["pinned"]),
                summary: summary,
                content: content.isEmpty ? summary : content
            )
        }
    }

    func createMemo(title: String, summary: String, content: String) async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/api/memos", body: [
            "title": title,
            "summary": summary,
            "content": content
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "备忘录已创建")
    }

    /// 对齐 Mac `MemoService.update` → `PUT /api/memos/{id}`
    func updateMemo(id: String, title: String, summary: String, content: String) async throws -> String {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let raw = try await client.putJSON(baseURL, path: "/api/memos/\(encoded)", body: [
            "title": title,
            "summary": summary,
            "content": content
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "备忘录已更新")
    }

    /// 对齐 Mac `MemoService.delete` → `DELETE /api/memos/{id}`
    func deleteMemo(id: String) async throws -> String {
        let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let raw = try await client.deleteJSON(baseURL, path: "/api/memos/\(encoded)")
        return try JSONParse.ensureSuccess(raw, fallback: "备忘录已删除")
    }

    func exportEncryptedMigration() async throws -> Int {
        let (data, _) = try await client.download(baseURL, path: "/migration/exportEncrypted")
        return data.count
    }

    /// 对齐 Mac `MigrationService.importEncrypted` → `POST /migration/importEncrypted`
    func importEncryptedMigration(fileName: String, fileData: Data, masterKey: String?) async throws -> String {
        var fields: [String: String] = [:]
        if let key = masterKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            fields["masterKey"] = key
        }
        let raw = try await client.postMultipart(
            baseURL,
            path: "/migration/importEncrypted",
            fields: fields,
            fileFieldName: "file",
            fileName: fileName,
            fileData: fileData
        )
        return try JSONParse.ensureSuccess(raw, fallback: "加密迁移归档导入成功")
    }
}

// MARK: - 20. API Token 与系统日志服务（/api/system/apiTokenConfigs, /api/system/generateApiToken, /api/system/openApiSpec, /api/version/check, /system/logs/json）

struct ApiTokenSysLogsBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    struct OpenApiEndpointItem: Identifiable, Equatable, Sendable {
        var id: String { "\(method) \(path)" }
        var method: String
        var path: String
        var summary: String
        var group: String
        var sampleBody: String?
    }

    struct OpenApiSpecSnapshot: Equatable, Sendable {
        var title: String
        var version: String
        var endpoints: [OpenApiEndpointItem]
        var prettyJSON: String
    }

    struct VersionCheckResult: Equatable, Sendable {
        var currentVersion: String
        var latestVersion: String
        var deployType: String
        var needUpdate: Bool
    }

    /// 对齐服务端 `ApiDocsController`: `GET /api/system/openApiSpec`
    func fetchOpenApiSpec() async throws -> OpenApiSpecSnapshot {
        let raw = try await client.getJSON(baseURL, path: "/api/system/openApiSpec")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取 OpenAPI 规范失败")
        let obj = JSONParse.object(inner) ?? [:]
        let info = (obj["info"] as? [String: Any]) ?? [:]
        let rawEndpoints = (obj["endpoints"] as? [[String: Any]]) ?? []
        let endpoints = rawEndpoints.map { ep in
            OpenApiEndpointItem(
                method: JSONParse.nonEmptyString(ep["method"]) ?? "GET",
                path: JSONParse.nonEmptyString(ep["path"]) ?? "/",
                summary: JSONParse.nonEmptyString(ep["summary"]) ?? "",
                group: JSONParse.nonEmptyString(ep["group"]) ?? "API",
                sampleBody: JSONParse.nonEmptyString(ep["sampleBody"])
            )
        }
        let pretty: String
        if let prettyData = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: prettyData, encoding: .utf8) {
            pretty = str
        } else {
            pretty = String(data: inner, encoding: .utf8) ?? "{}"
        }
        return OpenApiSpecSnapshot(
            title: JSONParse.nonEmptyString(info["title"]) ?? "OCI Pool Manager Open API",
            version: JSONParse.nonEmptyString(info["version"]) ?? "1.0.0",
            endpoints: endpoints,
            prettyJSON: pretty
        )
    }

    /// 对齐服务端 `VersionController`: `GET /api/version/check`
    func checkServerVersion() async throws -> VersionCheckResult {
        let raw = try await client.getJSON(baseURL, path: "/api/version/check")
        let obj = JSONParse.object(raw) ?? [:]
        return VersionCheckResult(
            currentVersion: JSONParse.nonEmptyString(obj["currentVersion"]) ?? "",
            latestVersion: JSONParse.nonEmptyString(obj["latestVersion"]) ?? "",
            deployType: JSONParse.nonEmptyString(obj["deployType"]) ?? "jar",
            needUpdate: JSONParse.bool(obj["needUpdate"])
        )
    }

    func fetchApiTokens() async throws -> [ApiTokenItem] {
        let raw = try await client.getJSON(baseURL, path: "/api/system/apiTokenConfigs")
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "获取 API Token 配置失败")
        let obj = JSONParse.object(inner) ?? [:]
        let enabled = JSONParse.bool(obj["enabled"] ?? obj["hasToken"])
        let preview = JSONParse.nonEmptyString(obj["maskedToken"] ?? obj["tokenPreview"] ?? obj["token"]) ?? ""
        guard enabled || !preview.isEmpty else { return [] }
        return [
            ApiTokenItem(
                id: "primary-openapi-token",
                name: JSONParse.nonEmptyString(obj["name"] ?? obj["remark"]) ?? "OpenAPI v1 主令牌",
                createdAt: JSONParse.dateString(obj["createdAt"] ?? obj["updatedAt"]),
                expiryLabel: JSONParse.nonEmptyString(obj["expireTime"] ?? obj["expiresAt"]) ?? "有效",
                maskedToken: preview.isEmpty ? "oci_pat_••••••••" : preview,
                fullToken: JSONParse.string(obj["token"]),
                enabled: enabled
            )
        ]
    }

    func generateApiToken(remark: String = "iOS Client Token") async throws -> ApiTokenItem {
        let raw = try await client.postJSON(baseURL, path: "/api/system/generateApiToken", body: [
            "enabled": true,
            "remark": remark
        ])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "生成 API Token 失败")
        let obj = JSONParse.object(inner) ?? [:]
        let full = JSONParse.nonEmptyString(obj["token"] ?? obj["apiToken"]) ?? ""
        let masked = full.count > 12 ? "\(full.prefix(8))••••\(full.suffix(4))" : full
        return ApiTokenItem(
            id: UUID().uuidString,
            name: remark,
            createdAt: "刚刚",
            expiryLabel: "有效",
            maskedToken: masked,
            fullToken: full,
            enabled: true
        )
    }

    func fetchSystemLogs(lines: Int = 200) async throws -> [OpenLogEntry] {
        let raw = try await client.getJSON(baseURL, path: "/system/logs/json", query: ["lines": "\(lines)"])
        let rawLines = DashboardBackendService.extractLines(from: raw)
        return rawLines.map { DashboardBackendService.parseLogLine($0) }
    }
}
