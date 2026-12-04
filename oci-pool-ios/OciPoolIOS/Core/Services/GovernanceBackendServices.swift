import Foundation

// MARK: - F0：方案 B 统一 IP 纯净度体检服务（GET /api/oci/ip-reputation）

struct IpReputationBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func inspectIp(_ ip: String, refresh: Bool = false) async throws -> IpReputationSnapshot {
        let raw = try await client.getJSON(
            baseURL,
            path: "/api/oci/ip-reputation",
            query: ["ip": ip, "refresh": refresh ? "true" : "false"]
        )
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "查询 IP 纯净度失败")
        guard let d = JSONParse.object(inner) else {
            throw APIError.decoding("IP 纯净度响应格式异常")
        }
        return Self.parseSnapshot(d)
    }

    static func parseSnapshot(_ d: [String: Any]) -> IpReputationSnapshot {
        let isNativeVal: Bool?
        if let b = d["isNative"] as? Bool {
            isNativeVal = b
        } else if let n = d["isNative"] as? NSNumber {
            isNativeVal = n.boolValue
        } else {
            isNativeVal = nil
        }

        let optionalInt: (Any?) -> Int? = { raw in
            guard let raw, !(raw is NSNull) else { return nil }
            if let i = raw as? Int { return i }
            if let n = raw as? NSNumber { return n.intValue }
            if let s = raw as? String, let parsed = Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return parsed
            }
            return nil
        }

        let scoreVal = optionalInt(d["score"])
        let abuseVal = optionalInt(d["abuseScore"])
        let riskEvaluatedVal: Bool
        if let b = d["riskEvaluated"] as? Bool {
            riskEvaluatedVal = b
        } else if let n = d["riskEvaluated"] as? NSNumber {
            riskEvaluatedVal = n.boolValue
        } else {
            // 兼容旧版响应：仅当 score 与 abuseScore 均显式提供时才视为已评估风险
            riskEvaluatedVal = (scoreVal != nil && abuseVal != nil)
        }

        return IpReputationSnapshot(
            ip: JSONParse.string(d["ip"]),
            score: riskEvaluatedVal ? scoreVal : nil,
            scoreLevel: JSONParse.nonEmptyString(d["scoreLevel"]) ?? (riskEvaluatedVal ? "良好" : "风险受限"),
            ipType: JSONParse.nonEmptyString(d["ipType"]) ?? "未知属性",
            isNative: isNativeVal,
            nativeLabel: JSONParse.nonEmptyString(d["nativeLabel"]) ?? JSONParse.string(d["countryName"]),
            countryCode: JSONParse.string(d["countryCode"]),
            countryName: JSONParse.string(d["countryName"]),
            city: JSONParse.string(d["city"]),
            asn: JSONParse.string(d["asn"]),
            org: JSONParse.string(d["org"]),
            abuseScore: riskEvaluatedVal ? abuseVal : nil,
            riskLevel: JSONParse.nonEmptyString(d["riskLevel"]) ?? (riskEvaluatedVal ? "低风险" : "风险未知"),
            riskEvaluated: riskEvaluatedVal,
            isDatacenter: JSONParse.bool(d["datacenter"] ?? d["isDatacenter"]),
            isProxy: JSONParse.bool(d["proxy"] ?? d["isProxy"]),
            isVpn: JSONParse.bool(d["vpn"] ?? d["isVpn"]),
            isTor: JSONParse.bool(d["tor"] ?? d["isTor"]),
            isAbuser: JSONParse.bool(d["abuser"] ?? d["isAbuser"]),
            provider: JSONParse.string(d["provider"]),
            cached: JSONParse.bool(d["cached"]),
            checkedAt: JSONParse.string(d["checkedAt"]),
            loaded: true
        )
    }
}

// MARK: - F1：站内消息中心服务（/sysMessage/*）

struct SystemMessageBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func countUnread() async throws -> Int {
        let raw = try await client.postJSON(baseURL, path: "/sysMessage/countUnread", body: [:])
        if let root = JSONParse.object(raw) {
            if let data = root["data"] {
                if let n = data as? NSNumber { return n.intValue }
                if let obj = data as? [String: Any] {
                    return JSONParse.int(obj["count"] ?? obj["unreadCount"] ?? obj["total"])
                }
            }
            return JSONParse.int(root["count"] ?? root["unreadCount"])
        }
        return 0
    }

    func listPage(page: Int = 1, size: Int = 50) async throws -> SystemMessagePageResult {
        let body: [String: Any] = ["currentPage": page, "pageSize": size]
        let raw = try await client.postJSON(baseURL, path: "/sysMessage/list", body: body)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "拉取站内消息失败")
        if let obj = JSONParse.object(inner), let content = obj["content"] as? [[String: Any]] {
            let totalElements = JSONParse.int(obj["totalElements"])
            let totalPages = max(1, JSONParse.int(obj["totalPages"]))
            return SystemMessagePageResult(
                items: content.map(Self.parseMessage),
                totalElements: max(totalElements, content.count),
                totalPages: totalPages
            )
        }
        if let arr = JSONParse.array(inner) {
            return SystemMessagePageResult(items: arr.map(Self.parseMessage), totalElements: arr.count, totalPages: 1)
        }
        return SystemMessagePageResult(items: [], totalElements: 0, totalPages: 1)
    }

    func list(page: Int = 1, size: Int = 50) async throws -> [SystemMessageItem] {
        try await listPage(page: page, size: size).items
    }

    /// 后端 SystemMessageServiceImpl.getMessage 按 businessId 查库并置已读
    func getDetail(businessId: String) async throws -> SystemMessageItem {
        let clean = businessId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            throw APIError.serverMessage("缺少消息业务标识 businessId，无法读取详情")
        }
        let raw = try await client.postJSON(baseURL, path: "/sysMessage/get", body: ["businessId": clean])
        if let root = JSONParse.object(raw), let data = root["data"], data is NSNull {
            throw APIError.serverMessage("服务端未找到对应消息记录")
        }
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "读取消息详情失败")
        guard let obj = JSONParse.object(inner), !obj.isEmpty else {
            throw APIError.decoding("消息详情格式异常")
        }
        return Self.parseMessage(obj)
    }

    func markAllRead() async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/sysMessage/read", body: [:])
        return try JSONParse.ensureSuccess(raw, fallback: "已全部标记为已读")
    }

    /// 后端 /sysMessage/del 按 businessId 删除；若缺失 businessId 则回退 /sysMessage/delBatch 按数字 ids 删除
    func delete(businessId: String, id: Int64) async throws -> String {
        let clean = businessId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            let raw = try await client.postJSON(baseURL, path: "/sysMessage/del", body: ["businessId": clean])
            return try JSONParse.ensureSuccess(raw, fallback: "消息已删除")
        }
        let raw = try await client.postJSON(baseURL, path: "/sysMessage/delBatch", body: ["ids": [id]])
        return try JSONParse.ensureSuccess(raw, fallback: "消息已删除")
    }

    func clearAll() async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/sysMessage/clear", body: [:])
        return try JSONParse.ensureSuccess(raw, fallback: "已清空全部消息")
    }

    static func parseMessage(_ m: [String: Any]) -> SystemMessageItem {
        let id = JSONParse.int64(m["id"])
        let subject = JSONParse.nonEmptyString(m["subject"])
            ?? JSONParse.nonEmptyString(m["title"])
            ?? "系统通知 #\(id)"
        let content = JSONParse.string(m["content"])
        let readStatus = JSONParse.int(m["readStatus"])
        let typeStr = JSONParse.nonEmptyString(m["messageType"]) ?? "SYSTEM"
        let timeStr = JSONParse.nonEmptyString(JSONParse.dateString(m["createTime"]))
            ?? JSONParse.nonEmptyString(JSONParse.dateString(m["updateTime"]))
            ?? "刚刚"
        return SystemMessageItem(
            id: id,
            businessId: JSONParse.string(m["businessId"]),
            messageType: typeStr,
            subject: subject,
            content: content,
            isRead: readStatus == 1,
            timeText: timeStr
        )
    }
}

// MARK: - F4：实例完整 VNIC 附属网卡管理服务（/oci/vnic/*）

struct VnicDetailBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    func loadData(ociInstanceId: String) async throws -> InstanceVnicFullData {
        let raw = try await client.getJSON(baseURL, path: "/oci/vnic/loadData", query: ["instanceId": ociInstanceId], longTimeout: true)
        return try Self.parseFullData(raw)
    }

    func refreshData(ociInstanceId: String) async throws -> InstanceVnicFullData {
        let raw = try await client.getJSON(baseURL, path: "/oci/vnic/refresh", query: ["instanceId": ociInstanceId], longTimeout: true)
        return try Self.parseFullData(raw)
    }

    /// 后端 VnicManagementController.createVnic 必填四参：instanceId, subnetId, vnicCount, ipv6CountPerVnic
    func createSecondaryVnic(ociInstanceId: String, subnetId: String, count: Int, ipv6CountPerVnic: Int = 1) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/oci/vnic/create",
            body: [
                "instanceId": ociInstanceId,
                "subnetId": subnetId,
                "vnicCount": max(1, count),
                "ipv6CountPerVnic": max(0, ipv6CountPerVnic)
            ],
            longTimeout: true
        )
        return try JSONParse.ensureSuccess(raw, fallback: "附属 VNIC 创建成功")
    }

    func deleteVnic(ociInstanceId: String, vnicId: String) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/oci/vnic/delete",
            body: ["instanceId": ociInstanceId, "vnicId": vnicId],
            longTimeout: true
        )
        return try JSONParse.ensureSuccess(raw, fallback: "附属 VNIC 已卸载删除")
    }

    func createIpv6(ociInstanceId: String, vnicId: String, count: Int = 1) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/oci/vnic/createIpv6",
            body: ["instanceId": ociInstanceId, "vnicId": vnicId, "ipv6Count": max(1, count)],
            longTimeout: true
        )
        return try JSONParse.ensureSuccess(raw, fallback: "IPv6 地址已分配")
    }

    func deleteIpv6(ociInstanceId: String, vnicId: String, ipv6Address: String) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/oci/vnic/deleteIpv6",
            body: ["instanceId": ociInstanceId, "vnicId": vnicId, "ipv6Address": ipv6Address],
            longTimeout: true
        )
        return try JSONParse.ensureSuccess(raw, fallback: "IPv6 地址已删除")
    }

    func deleteAllSecondary(ociInstanceId: String) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/oci/vnic/deleteAllSecondary",
            body: ["instanceId": ociInstanceId],
            longTimeout: true
        )
        return try JSONParse.ensureSuccess(raw, fallback: "已清理全部附属 VNIC")
    }

    static func parseFullData(_ raw: Data) throws -> InstanceVnicFullData {
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "加载 VNIC 数据失败")
        guard let root = JSONParse.object(inner) else {
            return InstanceVnicFullData(loaded: true)
        }
        let vnicArr = (root["vnicList"] as? [[String: Any]]) ?? []
        let items: [VnicAttachmentDetailItem] = vnicArr.compactMap { v in
            let vnicId = JSONParse.nonEmptyString(v["vnicId"]) ?? JSONParse.string(v["id"])
            guard !vnicId.isEmpty else { return nil }
            let ipv6s = (v["ipv6Addresses"] as? [String]) ?? []
            let state: String = {
                if let s = v["lifecycleState"] as? String, !s.isEmpty { return s }
                if let obj = v["lifecycleState"] as? [String: Any], let val = obj["value"] as? String { return val }
                return "AVAILABLE"
            }()
            return VnicAttachmentDetailItem(
                vnicId: vnicId,
                displayName: JSONParse.nonEmptyString(v["vnicDisplayName"]) ?? JSONParse.nonEmptyString(v["displayName"]) ?? "vnic",
                isPrimary: JSONParse.bool(v["isPrimary"]),
                privateIp: JSONParse.string(v["privateIp"]),
                publicIp: JSONParse.string(v["publicIp"]),
                subnetId: JSONParse.string(v["subnetId"]),
                lifecycleState: state,
                ipv6Addresses: ipv6s
            )
        }.sorted { a, b in
            if a.isPrimary != b.isPrimary { return a.isPrimary }
            return a.displayName < b.displayName
        }

        let defaultSubnet = items.first(where: \.isPrimary)?.subnetId ?? items.first?.subnetId ?? ""
        let ipv4Count = items.filter { !$0.publicIp.isEmpty }.count
        let ipv6Count = items.reduce(0) { $0 + $1.ipv6Addresses.count }
        return InstanceVnicFullData(
            vnics: items,
            totalVnicCount: items.count,
            totalIpv4Count: ipv4Count,
            totalIpv6Count: ipv6Count,
            defaultSubnetId: defaultSubnet,
            loaded: true
        )
    }
}

// MARK: - F2 / F3 / F5 / F6：租户深度治理服务（区域订阅 / 安全规则 / IAM 密钥 / 维护导出）

struct TenantGovernanceBackendService {
    let baseURL: String
    let client: APIClient

    init(baseURL: String, client: APIClient = .shared) {
        self.baseURL = baseURL
        self.client = client
    }

    // MARK: F2 · 区域与订阅

    func fetchTenantRegions(tenantId: Int64) async throws -> [TenantRegionRecord] {
        let raw = try await client.getJSON(baseURL, path: "/tenants/regionList/json", query: ["tenantId": "\(tenantId)"])
        let arr: [[String: Any]]
        if let direct = JSONParse.array(raw) {
            arr = direct
        } else if let inner = try? JSONParse.unwrapData(raw), let a = JSONParse.array(inner) {
            arr = a
        } else {
            arr = []
        }
        return arr.map { m in
            // 后端 TenantServiceImpl.regionList 会将 region 替换为中文名，此处规范还原标准区域代码，避免标题与次行重复显示中文
            let rawRegion = JSONParse.nonEmptyString(m["region"]) ?? ""
            let rawCode = JSONParse.nonEmptyString(m["regionEn"]) ?? rawRegion
            let code = InstanceItem.canonicalRegionCode(from: rawCode.isEmpty ? "default" : rawCode)
            let name = JSONParse.nonEmptyString(m["regionNameCh"])
                ?? JSONParse.nonEmptyString(m["regionName"])
                ?? (rawRegion.isEmpty ? code : rawRegion)
            return TenantRegionRecord(
                id: JSONParse.int64(m["id"]),
                regionCode: code,
                regionName: name,
                regionFlag: InstanceItem.flag(for: code),
                isHomeRegion: JSONParse.bool(m["isHomeRegion"]),
                status: JSONParse.nonEmptyString(m["status"]) ?? "READY",
                instanceCount: JSONParse.int(m["instanceCount"]),
                activeTaskCount: JSONParse.bool(m["openBootFlag"]) ? 1 : 0,
                armSummary: JSONParse.nonEmptyString(m["accountTypeName"]) ?? "云区域"
            )
        }
    }

    func fetchRegionSummary(tenantId: Int64, refresh: Bool = false) async throws -> TenantRegionSummaryModel {
        var query: [String: String] = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(baseURL, path: "/tenants/region-summary", query: query, longTimeout: true)
        guard let obj = JSONParse.object(raw) else { return TenantRegionSummaryModel() }
        return TenantRegionSummaryModel(
            totalRegions: JSONParse.int(obj["totalRegions"]),
            subscribedRegions: JSONParse.int(obj["subscribedRegions"]),
            unsubscribedRegions: JSONParse.int(obj["unsubscribedRegions"])
        )
    }

    func fetchUnsubscribedRegions(tenantId: Int64, refresh: Bool = false) async throws -> [UnsubscribedRegionRecord] {
        var query: [String: String] = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(baseURL, path: "/tenants/unsubscribed-regions", query: query, longTimeout: true)
        guard let arr = JSONParse.array(raw) else { throw APIError.invalidResponse }
        return try arr.map { m in
            // 后端返回 {key: "SIN", name: "ap-singapore-1", cnName: "新加坡"}
            let code = JSONParse.nonEmptyString(m["name"]) ?? JSONParse.nonEmptyString(m["regionName"]) ?? ""
            guard !code.isEmpty else { throw APIError.invalidResponse }
            let key = JSONParse.nonEmptyString(m["key"]) ?? JSONParse.nonEmptyString(m["regionKey"]) ?? code
            let cn = JSONParse.nonEmptyString(m["cnName"])
                ?? JSONParse.nonEmptyString(m["regionNameCh"])
                ?? JSONParse.nonEmptyString(m["displayName"])
                ?? code
            return UnsubscribedRegionRecord(
                regionCode: code,
                regionKey: key,
                regionName: cn,
                regionFlag: InstanceItem.flag(for: code),
                areaLabel: JSONParse.nonEmptyString(m["area"]) ?? "OCI Region"
            )
        }
    }

    /// 后端 TenantController.subscribeToRegions 读取 tenantId 与 regionKeys（如 ["SIN", "NRT"]）
    func subscribeRegions(tenantId: Int64, regionKeys: [String]) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/tenants/subscribe-regions",
            body: ["tenantId": tenantId, "regionKeys": regionKeys],
            longTimeout: true
        )
        if let obj = JSONParse.object(raw), let err = JSONParse.nonEmptyString(obj["error"]) {
            throw APIError.serverMessage(err)
        }
        return try JSONParse.ensureSuccess(raw, fallback: "区域订阅请求已提交")
    }

    // MARK: F3 · 安全组 / 防火墙规则

    /// 后端 TenantController.getSecurityRules 必填 @RequestParam tenantId 与 type ("ingress" | "egress")
    func fetchSecurityRules(tenantId: Int64, type: String, refresh: Bool = false) async throws -> [SecurityRuleRecord] {
        var query = ["tenantId": "\(tenantId)", "type": type]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(
            baseURL,
            path: "/tenants/security-rules",
            query: query,
            longTimeout: true
        )
        let arr: [[String: Any]]
        if let direct = JSONParse.array(raw) {
            arr = direct
        } else if let obj = JSONParse.object(raw), let list = obj["data"] as? [[String: Any]] {
            arr = list
        } else if let obj = JSONParse.object(raw), let list = obj["rules"] as? [[String: Any]] {
            arr = list
        } else {
            arr = []
        }
        return arr.enumerated().map { idx, m in
            let rid = JSONParse.nonEmptyString(m["id"]) ?? "\(type)-rule-\(idx)"
            let rawDir = (JSONParse.nonEmptyString(m["type"]) ?? type).lowercased()
            let dir: String = (rawDir == "出站" || rawDir == "egress") ? "egress" : "ingress"
            let rawProto = JSONParse.nonEmptyString(m["protocol"]) ?? "6"
            let protoName: String = {
                switch rawProto.uppercased() {
                case "6", "TCP": return "TCP"
                case "17", "UDP": return "UDP"
                case "1", "ICMP": return "ICMP"
                case "ALL", "ALL PROTOCOLS": return "ALL"
                default: return rawProto.uppercased()
                }
            }()
            return SecurityRuleRecord(
                id: rid,
                direction: dir,
                protocolName: protoName,
                sourceCidr: JSONParse.nonEmptyString(m["source"]) ?? "0.0.0.0/0",
                ports: JSONParse.nonEmptyString(m["ports"]) ?? "ALL",
                icmpType: JSONParse.string(m["icmpType"]),
                description: JSONParse.nonEmptyString(m["description"]) ?? "\(protoName) \(JSONParse.nonEmptyString(m["ports"]) ?? "ALL")",
                warning: JSONParse.nonEmptyString(m["warning"])
            )
        }
    }

    /// 后端返回 SecurityRuleDTO，若触发危险规则兜底检测则包含 warning 字段
    func addSecurityRule(
        tenantId: Int64,
        direction: String,
        protocolCode: String,
        sourceCidr: String,
        ports: String,
        icmpType: String = ""
    ) async throws -> (message: String, warning: String?) {
        var body: [String: Any] = [
            "tenantId": tenantId,
            "type": direction,
            "protocol": protocolCode,
            "source": sourceCidr,
            "ports": ports
        ]
        if !icmpType.isEmpty { body["icmpType"] = icmpType }
        let raw = try await client.postJSON(baseURL, path: "/tenants/security-rules", body: body, longTimeout: true)
        let msg = try JSONParse.ensureSuccess(raw, fallback: "安全规则已添加生效")
        let warning = JSONParse.object(raw).flatMap { JSONParse.nonEmptyString($0["warning"]) }
        return (msg, warning)
    }

    func deleteSecurityRule(ruleId: String, tenantId: Int64) async throws -> String {
        let encoded = ruleId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ruleId
        let raw = try await client.deleteJSON(baseURL, path: "/tenants/security-rules/\(encoded)", query: ["tenantId": "\(tenantId)"])
        return try JSONParse.ensureSuccess(raw, fallback: "安全规则已删除")
    }

    // MARK: F5 · IAM 用户与 API 密钥

    /// 对齐后端 UserRes.java：username, lifecycleState, userId, email, domain, active, canManage, canResetPassword, canDelete, currentPanelUser
    /// 同时接受 panelUserOcid（来自 Tenant.tenantId），确保即便旧版后端非托管模式未返回 currentPanelUser 也能准确保护当前面板用户
    func fetchOracleUsers(tenantId: Int64, panelUserOcid: String = "", refresh: Bool = false) async throws -> [OciIamUserRecord] {
        var query = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(baseURL, path: "/tenants/oracle-users", query: query, longTimeout: true)
        let arr: [[String: Any]]
        if let direct = JSONParse.array(raw) {
            arr = direct
        } else if let inner = try? JSONParse.unwrapData(raw), let a = JSONParse.array(inner) {
            arr = a
        } else if let obj = JSONParse.object(raw), let content = obj["content"] as? [[String: Any]] {
            arr = content
        } else {
            arr = []
        }
        let cleanPanelOcid = panelUserOcid.trimmingCharacters(in: .whitespacesAndNewlines)
        return arr.compactMap { m in
            let id = JSONParse.nonEmptyString(m["id"]) ?? JSONParse.nonEmptyString(m["userId"]) ?? ""
            guard !id.isEmpty else { return nil }
            let userIdField = JSONParse.nonEmptyString(m["userId"]) ?? id
            let caps = m["capabilities"] as? [String: Any] ?? [:]
            let state = (JSONParse.nonEmptyString(m["lifecycleState"]) ?? "ACTIVE").uppercased()
            let activeFlag: Bool? = (m["active"] as? Bool) ?? (m["active"] as? NSNumber)?.boolValue
            let inactive = (activeFlag == false) || JSONParse.bool(m["isInactive"]) || state == "INACTIVE"
            let rawCanManage = JSONParse.bool(m["canManage"])
            let rawCanReset = JSONParse.bool(m["canResetPassword"])
            let rawCanDelete = JSONParse.bool(m["canDelete"])
            let explicitCurrent = JSONParse.bool(m["currentPanelUser"] ?? m["isCurrentUser"])
            let matchedPanelOcid = !cleanPanelOcid.isEmpty && (id == cleanPanelOcid || userIdField == cleanPanelOcid)
            let hasExplicitPermFields = (m["canManage"] != nil || m["canResetPassword"] != nil || m["canDelete"] != nil)
            let isProtected = explicitCurrent || matchedPanelOcid || (hasExplicitPermFields && !rawCanManage && !rawCanReset && !rawCanDelete)
            let displayName = JSONParse.nonEmptyString(m["username"])
                ?? JSONParse.nonEmptyString(m["name"])
                ?? id
            let domain = JSONParse.nonEmptyString(m["domain"]) ?? "Default"
            return OciIamUserRecord(
                id: id,
                name: displayName,
                description: JSONParse.nonEmptyString(m["description"]) ?? "域: \(domain)",
                email: JSONParse.string(m["email"]),
                domain: domain,
                lifecycleState: state,
                isInactive: inactive,
                canUseConsolePassword: JSONParse.bool(caps["canUseConsolePassword"]),
                canUseApiKeys: caps["canUseApiKeys"] != nil ? JSONParse.bool(caps["canUseApiKeys"]) : true,
                canUseAuthTokens: JSONParse.bool(caps["canUseAuthTokens"]),
                canUseCustomerSecretKeys: JSONParse.bool(caps["canUseCustomerSecretKeys"]),
                canManage: isProtected ? false : rawCanManage,
                canResetPassword: isProtected ? false : rawCanReset,
                canDelete: isProtected ? false : rawCanDelete,
                isCurrentPanelUser: isProtected
            )
        }
    }

    /// 后端 POST /tenants/oracle-users 返回 {"username":..., "email":..., "password":...}
    func createOracleUser(tenantId: Int64, username: String, email: String) async throws -> (password: String?, message: String) {
        let raw = try await client.postJSON(
            baseURL,
            path: "/tenants/oracle-users",
            body: ["tenantId": "\(tenantId)", "username": username, "email": email],
            longTimeout: true
        )
        let msg = try JSONParse.ensureSuccess(raw, fallback: "IAM 用户已创建")
        let pwd = JSONParse.object(raw).flatMap { JSONParse.nonEmptyString($0["password"]) }
        return (pwd, msg)
    }

    func updateOracleUserState(tenantId: Int64, userId: String, active: Bool) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/tenants/oracle-users/state",
            body: ["tenantId": "\(tenantId)", "userId": userId, "active": active],
            longTimeout: true
        )
        return try JSONParse.ensureSuccess(raw, fallback: active ? "用户已启用" : "用户已禁用")
    }

    func resetOracleUserPassword(tenantId: Int64, userId: String, userName: String) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/tenants/oracle-users/resetPassword",
            body: ["tenantId": "\(tenantId)", "userId": userId, "userName": userName],
            longTimeout: true
        )
        if let obj = JSONParse.object(raw) {
            if let data = obj["data"] as? String, !data.isEmpty { return data }
            if let data = obj["data"] as? [String: Any], let pwd = JSONParse.nonEmptyString(data["password"]) { return pwd }
        }
        return try JSONParse.ensureSuccess(raw, fallback: "控制台密码已重置")
    }

    func deleteOracleUser(tenantId: Int64, userId: String) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/tenants/oracle-users/deleteUser",
            body: ["tenantId": "\(tenantId)", "userId": userId],
            longTimeout: true
        )
        return try JSONParse.ensureSuccess(raw, fallback: "IAM 用户已删除")
    }

    func fetchUserApiKeys(tenantId: Int64, userId: String, refresh: Bool = false) async throws -> [OciUserApiKeyRecord] {
        var query = ["tenantId": "\(tenantId)", "userId": userId]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(
            baseURL,
            path: "/tenants/oracle-users/api-keys",
            query: query,
            longTimeout: true
        )
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "查询 API 密钥失败")
        let arr: [[String: Any]]
        if let a = JSONParse.array(inner) {
            arr = a
        } else if let obj = JSONParse.object(inner), let keys = obj["keys"] as? [[String: Any]] {
            arr = keys
        } else {
            arr = []
        }
        return arr.compactMap { m in
            let fp = JSONParse.nonEmptyString(m["fingerprint"]) ?? ""
            guard !fp.isEmpty else { return nil }
            let isCurrent = JSONParse.bool(m["currentPanelKey"] ?? m["isCurrentPanelKey"] ?? m["inUse"])
            let deletable: Bool
            if m["deletable"] != nil {
                deletable = JSONParse.bool(m["deletable"]) && !isCurrent
            } else {
                deletable = !isCurrent
            }
            return OciUserApiKeyRecord(
                keyId: JSONParse.nonEmptyString(m["keyId"]) ?? fp,
                fingerprint: fp,
                lifecycleState: JSONParse.nonEmptyString(m["lifecycleState"]) ?? "ACTIVE",
                timeCreated: JSONParse.dateString(m["timeCreated"]),
                isCurrentPanelKey: isCurrent,
                deletable: deletable,
                protectedReason: JSONParse.string(m["protectedReason"])
            )
        }
    }

    /// 返回新生成的私钥 PEM（若服务端生成），仅一次性展示禁止缓存
    func createUserApiKey(tenantId: Int64, userId: String, publicKeyPem: String? = nil) async throws -> (fingerprint: String, privateKeyPem: String?, message: String) {
        var body: [String: Any] = ["tenantId": "\(tenantId)", "userId": userId]
        if let pem = publicKeyPem, !pem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["publicKeyPem"] = pem
        }
        let raw = try await client.postJSON(baseURL, path: "/tenants/oracle-users/api-keys/create", body: body, longTimeout: true)
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "创建 API 密钥失败")
        let obj = JSONParse.object(inner) ?? [:]
        let fp = JSONParse.string(obj["fingerprint"])
        let priv = JSONParse.nonEmptyString(obj["privateKeyPem"] ?? obj["privateKey"])
        let msg = JSONParse.nonEmptyString(obj["message"]) ?? "新 API 密钥已生成"
        return (fp, priv, msg)
    }

    func deleteUserApiKey(tenantId: Int64, userId: String, fingerprint: String) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/tenants/oracle-users/api-keys/delete",
            body: ["tenantId": "\(tenantId)", "userId": userId, "fingerprint": fingerprint],
            longTimeout: true
        )
        return try JSONParse.ensureSuccess(raw, fallback: "API 密钥已吊销")
    }

    func fetchUserCredentialsSummary(tenantId: Int64, userId: String, refresh: Bool = false) async throws -> OciUserCredentialsSnapshot {
        var query = ["tenantId": "\(tenantId)", "userId": userId]
        if refresh { query["refresh"] = "true" }
        let raw = try await client.getJSON(
            baseURL,
            path: "/tenants/oracle-users/credentials",
            query: query,
            longTimeout: true
        )
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "查询用户凭据汇总失败")
        let obj = JSONParse.object(inner) ?? [:]
        let secrets = (obj["customerSecretKeys"] as? [[String: Any]]) ?? (obj["secretKeys"] as? [[String: Any]]) ?? []
        let tokens = (obj["authTokens"] as? [[String: Any]]) ?? []
        let caps = obj["capabilities"] as? [String: Any] ?? [:]
        return OciUserCredentialsSnapshot(
            secretKeysCount: secrets.count,
            authTokensCount: tokens.count,
            canUseConsole: JSONParse.bool(caps["canUseConsolePassword"]),
            canUseApiKeys: JSONParse.bool(caps["canUseApiKeys"]),
            summaryNote: "S3 Secret Keys \(secrets.count) · Auth Tokens \(tokens.count)"
        )
    }

    // MARK: F6 · 租户维护动作（改名 / 探活 / 验证码安全导出 / 删除）

    /// 后端 UpdateCustomNameRequest 读取 tenantId 与 defName
    func updateCustomName(tenantId: Int64, customName: String) async throws -> String {
        let raw = try await client.postJSON(
            baseURL,
            path: "/tenants/updateCustomName",
            body: ["tenantId": "\(tenantId)", "defName": customName]
        )
        return try JSONParse.ensureSuccess(raw, fallback: "租户别名已更新")
    }

    func checkAccountStatus(tenantId: Int64) async throws -> String {
        let raw = try await client.getJSON(baseURL, path: "/tenants/checkStatus", query: ["tenantId": "\(tenantId)"], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "租户账号状态检测正常")
    }

    func syncTenantInstances(tenantId: Int64) async throws -> String {
        let raw = try await client.getJSON(baseURL, path: "/tenants/syncOci", query: ["tenantId": "\(tenantId)"], longTimeout: true)
        return try JSONParse.ensureSuccess(raw, fallback: "已同步租户云端实例列表")
    }

    func sendExportVerificationCode() async throws -> String {
        let raw = try await client.postJSON(baseURL, path: "/tenants/verify/sendExportCode", body: [:])
        return try JSONParse.ensureSuccess(raw, fallback: "导出验证码已发送至管理员通道")
    }

    /// 后端 TenantController.exportByTenant 从 Header "X-Verify-Code" 读取验证码，id 放在 query
    func exportTenantConfig(tenantId: Int64, verifyCode: String) async throws -> (data: Data, fileName: String) {
        let (data, disposition) = try await client.download(
            baseURL,
            path: "/tenants/exportByTenant",
            query: ["id": "\(tenantId)"],
            headers: ["X-Verify-Code": verifyCode]
        )
        let name = Self.extractFilename(from: disposition) ?? "oci-tenant-\(tenantId).json"
        return (data, name)
    }

    /// 从 Content-Disposition 响应头安全解析真实文件名（兼容 filename="..." 与 filename*=UTF-8''...）
    static func extractFilename(from header: String?) -> String? {
        guard let raw = header?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        // 优先匹配 filename*=UTF-8''xxx
        if let range = raw.range(of: "filename*=", options: .caseInsensitive) {
            let tail = raw[range.upperBound...].split(separator: ";").first.map(String.init) ?? ""
            let cleaned = tail
                .replacingOccurrences(of: "UTF-8''", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            if let decoded = cleaned.removingPercentEncoding, !decoded.isEmpty {
                return decoded
            }
        }
        // 回退匹配 filename="xxx" 或 filename=xxx
        if let range = raw.range(of: "filename=", options: .caseInsensitive) {
            let tail = raw[range.upperBound...].split(separator: ";").first.map(String.init) ?? ""
            let cleaned = tail.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            if !cleaned.isEmpty { return cleaned }
        }
        if !raw.contains(";") && !raw.contains("=") {
            return raw
        }
        return nil
    }

    func deleteTenant(tenantId: Int64) async throws -> String {
        let raw = try await client.getJSON(baseURL, path: "/tenants/deleteApi", query: ["tenantId": "\(tenantId)"])
        return try JSONParse.ensureSuccess(raw, fallback: "租户已删除")
    }
}
