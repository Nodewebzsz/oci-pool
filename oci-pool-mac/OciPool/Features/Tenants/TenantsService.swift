import Foundation

/// Network layer for `/tenants/*` (and related social/email). No UI.
/// Session: sa-token via shared `HTTPCookieStorage` (same as Dashboard/Regions).
struct TenantsService {
    let baseURL: String
    private let client = APIClient.shared

    // MARK: - List

    func list(page: Int, size: Int, keyword: String?, cloudType: Int, emailEnable: Int?) async throws -> TenantsListResponse {
        var q: [String: String] = [
            "page": "\(page)",
            "size": "\(size)",
            "cloudType": "\(cloudType)"
        ]
        if let keyword = keyword, !keyword.isEmpty { q["keyword"] = keyword }
        if let emailEnable = emailEnable { q["emailEnable"] = "\(emailEnable)" }
        let url = try client.makeURL(baseURL, path: "/tenants/list/json", query: q)
        let raw = try await client.getJSON(url)
        return try JSONDecoder().decode(TenantsListResponse.self, from: raw)
    }

    // MARK: - CRUD

    func delete(tenantId: Int64) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/deleteApi", query: ["tenantId": "\(tenantId)"])
        let raw = try await client.getJSON(url)
        if let r = try? JSONDecoder().decode(TenantBoolMessage.self, from: raw), !r.success {
            throw APIError.serverMessage(r.message.isEmpty ? "删除失败" : r.message)
        }
    }

    /// OCI 同步：后端可能较慢（区域/资源拉取），使用长超时（约 200s，对齐 Web 3 分钟进度窗）
    func syncOci(tenantId: Int64) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/syncOci", query: ["tenantId": "\(tenantId)"])
        let raw = try await client.getJSON(url, longTimeout: true)
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] {
            let status = (obj["status"] as? String ?? "").lowercased()
            if status == "error" {
                let msg = (obj["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                throw APIError.serverMessage(msg.isEmpty ? "同步失败" : msg)
            }
        }
    }

    func saveTenant(fields: [String: String], keyFileURL: URL) async throws {
        // 对齐 Web 端统一走 /tenants/import 接口，享受统一的健康探测、封号即时拦截与数据一致性
        let keyContent = (try? String(contentsOf: keyFileURL, encoding: .utf8)) ?? ""
        let tenancy = fields["tenancy"] ?? ""
        let customName = (fields["userName"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let hashed = tenancy.utf8.reduce(7) { ($0 * 31 + Int($1)) & 0x7fffffff }
        let id = (hashed % 900000000) + 100000000

        var record: [String: Any] = [
            "id": id,
            "tenant_id": tenancy,
            "user_name": fields["tenantId"] ?? "",
            "fingerprint": fields["fingerprint"] ?? "",
            "tenancy": tenancy,
            "region": fields["region"] ?? "",
            "cloud_type": 1,
            "tenancy_name": customName.isEmpty ? (fields["region"] ?? "oci-tenant") : customName,
            "key_file_content": keyContent
        ]
        if !customName.isEmpty {
            record["custom_name"] = customName
        }

        let payload: [[String: Any]] = [record]
        let url = try client.makeURL(baseURL, path: "/tenants/import")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (resp, http) = try await client.data(for: req)
        guard (200..<300).contains(http.statusCode) else {
            let msg = String(data: resp, encoding: .utf8) ?? "导入失败"
            throw APIError.serverMessage(msg)
        }
    }

    func updateCustomName(tenantId: Int64, defName: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/updateCustomName")
        let raw = try await client.postJSON(url, body: ["tenantId": "\(tenantId)", "defName": defName])
        try throwIfApiFailed(raw)
    }

    func updateAccountCost(tenantId: Int64, cost: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/updateAccountCost")
        let raw = try await client.postJSON(url, body: ["tenantId": "\(tenantId)", "accountCost": cost])
        try throwIfApiFailed(raw)
    }

    func permissionCatalog() async throws -> [OciPermissionItem] {
        let url = try client.makeURL(baseURL, path: "/tenants/permissions/catalog")
        let raw = try await client.getJSON(url)
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let dataArr = obj["data"] as? [[String: Any]],
           let arrData = try? JSONSerialization.data(withJSONObject: dataArr),
           let items = try? JSONDecoder().decode([OciPermissionItem].self, from: arrData),
           !items.isEmpty {
            return items
        }
        return OciPermissionCatalogData.fallbackItems
    }

    func saveRestrictedTenant(fields: [String: String], keyFileURL: URL) async throws -> String {
        let url = try client.makeURL(baseURL, path: "/tenants/restricted/save")
        let raw = try await client.postMultipart(url, fields: fields, fileFieldName: "keyFileStr", fileURL: keyFileURL)
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] {
            let ok = (obj["success"] as? Bool) ?? false
            if !ok {
                let msg = (obj["message"] as? String) ?? "受限权限配置失败"
                throw APIError.serverMessage(msg)
            }
            if let data = obj["data"] as? [String: Any], let msg = data["message"] as? String, !msg.isEmpty {
                return msg
            }
            if let msg = obj["message"] as? String, !msg.isEmpty {
                return msg
            }
        }
        try throwIfApiFailed(raw)
        return "受限权限配置成功"
    }

    // MARK: - Users

    func listUsers(tenantId: Int64, refresh: Bool = false) async throws -> [TenantOracleUser] {
        var query = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users", query: query)
        let raw = try await client.getJSON(url)
        return (try? JSONDecoder().decode([TenantOracleUser].self, from: raw)) ?? []
    }

    func groups(tenantId: Int64) async throws -> [TenantOciGroup] {
        let url = try client.makeURL(baseURL, path: "/tenants/groups")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId])
        return (try? JSONDecoder().decode([TenantOciGroup].self, from: raw)) ?? []
    }

    func createUser(tenantId: Int64, username: String, email: String, groupId: String) async throws -> [String: String] {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users")
        var body: [String: Any] = ["tenantId": tenantId, "username": username, "email": email]
        if !groupId.isEmpty { body["groupId"] = groupId }
        let raw = try await client.postJSON(url, body: body)
        let obj = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] ?? [:]
        var out: [String: String] = [:]
        for (k, v) in obj { out[k] = "\(v)" }
        return out
    }

    func resetPassword(tenantId: Int64, userId: String) async throws -> TenantApiEnvelope {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/resetPassword")
        let raw = try await client.postJSON(url, body: ["tenantId": "\(tenantId)", "userId": userId])
        return try JSONDecoder().decode(TenantApiEnvelope.self, from: raw)
    }

    func deleteUser(tenantId: Int64, userId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/deleteUser")
        let raw = try await client.postJSON(url, body: ["tenantId": "\(tenantId)", "userId": userId])
        try throwIfApiFailed(raw)
    }

    func updateUserState(tenantId: Int64, userId: String, active: Bool) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/state")
        let raw = try await client.postJSON(url, body: [
            "tenantId": "\(tenantId)",
            "userId": userId,
            "active": active
        ])
        try throwIfApiFailed(raw)
    }

    func listUserApiKeys(tenantId: Int64, userId: String, refresh: Bool = false) async throws -> [TenantOciUserApiKey] {
        var query = ["tenantId": "\(tenantId)", "userId": userId]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/api-keys", query: query)
        let raw = try await client.getJSON(url)
        try throwIfApiFailed(raw)
        if let env = try? JSONDecoder().decode(TenantApiEnvelope.self, from: raw),
           let data = env.data {
            let listData = try JSONSerialization.data(withJSONObject: jsonObject(data))
            return (try? JSONDecoder().decode([TenantOciUserApiKey].self, from: listData)) ?? []
        }
        return (try? JSONDecoder().decode([TenantOciUserApiKey].self, from: raw)) ?? []
    }

    func deleteUserApiKey(tenantId: Int64, userId: String, fingerprint: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/api-keys/delete")
        let raw = try await client.postJSON(url, body: [
            "tenantId": "\(tenantId)",
            "userId": userId,
            "fingerprint": fingerprint
        ])
        try throwIfApiFailed(raw)
    }

    func createUserApiKey(tenantId: Int64, userId: String, publicKeyPem: String?) async throws -> [String: Any] {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/api-keys/create")
        var body: [String: Any] = ["tenantId": "\(tenantId)", "userId": userId]
        if let pem = publicKeyPem, !pem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["publicKeyPem"] = pem
        }
        let raw = try await client.postJSON(url, body: body)
        try throwIfApiFailed(raw)
        return parseEnvelopeDict(raw)
    }

    func getUserCredentials(tenantId: Int64, userId: String, refresh: Bool = false) async throws -> TenantUserCredentialsSummary {
        var query = ["tenantId": "\(tenantId)", "userId": userId]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/credentials", query: query)
        let raw = try await client.getJSON(url)
        try throwIfApiFailed(raw)
        let d = parseEnvelopeDict(raw)
        var out = TenantUserCredentialsSummary()
        out.userId = Self.str(d["userId"])
        out.userName = Self.str(d["userName"])
        out.currentPanelUser = (d["currentPanelUser"] as? Bool) ?? false
        out.canManage = (d["canManage"] as? Bool) ?? true
        out.region = Self.str(d["region"])
        out.objectStorageNamespace = Self.str(d["objectStorageNamespace"])
        out.s3Endpoint = Self.str(d["s3Endpoint"])
        out.ocirHost = Self.str(d["ocirHost"])
        if let n = d["maxSecretKeys"] as? Int { out.maxSecretKeys = n }
        if let n = d["maxAuthTokens"] as? Int { out.maxAuthTokens = n }
        if let arr = d["secretKeys"] as? [[String: Any]] {
            out.secretKeys = arr.map { row in
                TenantSecretKeyItem(
                    id: Self.str(row["id"]),
                    displayName: Self.str(row["displayName"]),
                    lifecycleState: Self.str(row["lifecycleState"]),
                    timeCreated: Self.fmtDate(row["timeCreated"])
                )
            }
        }
        if let arr = d["authTokens"] as? [[String: Any]] {
            out.authTokens = arr.map { row in
                TenantAuthTokenItem(
                    id: Self.str(row["id"]),
                    description: Self.str(row["description"]),
                    lifecycleState: Self.str(row["lifecycleState"]),
                    timeCreated: Self.fmtDate(row["timeCreated"])
                )
            }
        }
        if let caps = d["capabilities"] as? [String: Any] {
            out.capabilities = TenantUserCapabilities(
                canUseConsolePassword: (caps["canUseConsolePassword"] as? Bool) ?? true,
                canUseApiKeys: (caps["canUseApiKeys"] as? Bool) ?? true,
                canUseAuthTokens: (caps["canUseAuthTokens"] as? Bool) ?? true,
                canUseCustomerSecretKeys: (caps["canUseCustomerSecretKeys"] as? Bool) ?? true,
                canUseSmtpCredentials: (caps["canUseSmtpCredentials"] as? Bool) ?? false
            )
        }
        return out
    }

    func createCustomerSecretKey(tenantId: Int64, userId: String, displayName: String) async throws -> [String: Any] {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/secret-keys/create")
        let raw = try await client.postJSON(url, body: [
            "tenantId": "\(tenantId)",
            "userId": userId,
            "displayName": displayName
        ])
        try throwIfApiFailed(raw)
        return parseEnvelopeDict(raw)
    }

    func deleteCustomerSecretKey(tenantId: Int64, userId: String, keyId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/secret-keys/delete")
        let raw = try await client.postJSON(url, body: [
            "tenantId": "\(tenantId)",
            "userId": userId,
            "keyId": keyId
        ])
        try throwIfApiFailed(raw)
    }

    func createAuthToken(tenantId: Int64, userId: String, description: String) async throws -> [String: Any] {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/auth-tokens/create")
        let raw = try await client.postJSON(url, body: [
            "tenantId": "\(tenantId)",
            "userId": userId,
            "description": description
        ])
        try throwIfApiFailed(raw)
        return parseEnvelopeDict(raw)
    }

    func deleteAuthToken(tenantId: Int64, userId: String, tokenId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/auth-tokens/delete")
        let raw = try await client.postJSON(url, body: [
            "tenantId": "\(tenantId)",
            "userId": userId,
            "tokenId": tokenId
        ])
        try throwIfApiFailed(raw)
    }

    func updateUserCapabilities(tenantId: Int64, userId: String, caps: TenantUserCapabilities) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/capabilities")
        let raw = try await client.postJSON(url, body: [
            "tenantId": "\(tenantId)",
            "userId": userId,
            "canUseConsolePassword": caps.canUseConsolePassword,
            "canUseApiKeys": caps.canUseApiKeys,
            "canUseAuthTokens": caps.canUseAuthTokens,
            "canUseCustomerSecretKeys": caps.canUseCustomerSecretKeys,
            "canUseSmtpCredentials": caps.canUseSmtpCredentials
        ])
        try throwIfApiFailed(raw)
    }

    func listPoliciesAudit(tenantId: Int64, refresh: Bool = false) async throws -> TenantPoliciesAuditResult {
        var query = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-policies", query: query)
        let raw = try await client.getJSON(url)
        try throwIfApiFailed(raw)
        let d = parseEnvelopeDict(raw)
        var out = TenantPoliciesAuditResult()
        out.totalPolicies = (d["totalPolicies"] as? Int) ?? 0
        out.totalStatements = (d["totalStatements"] as? Int) ?? 0
        out.highRiskCount = (d["highRiskCount"] as? Int) ?? 0
        out.mediumRiskCount = (d["mediumRiskCount"] as? Int) ?? 0
        if let arr = d["policies"] as? [[String: Any]] {
            out.policies = arr.map { row in
                let stmts = ((row["statements"] as? [[String: Any]]) ?? []).map { s in
                    TenantPolicyStatementAudit(statement: Self.str(s["statement"]), risk: Self.str(s["risk"]))
                }
                return TenantPolicyAuditRow(
                    id: Self.str(row["id"]),
                    name: Self.str(row["name"]),
                    description: Self.str(row["description"]),
                    compartmentName: Self.str(row["compartmentName"]),
                    risk: Self.str(row["risk"]),
                    highRiskCount: (row["highRiskCount"] as? Int) ?? 0,
                    statements: stmts
                )
            }
        }
        return out
    }

    private func parseEnvelopeDict(_ raw: Data) -> [String: Any] {
        guard let root = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else { return [:] }
        if let data = root["data"] as? [String: Any] { return data }
        return root
    }

    private static func str(_ any: Any?) -> String {
        guard let any = any, !(any is NSNull) else { return "" }
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return "\(any)"
    }

    private static func fmtDate(_ any: Any?) -> String {
        if let ms = any as? Double {
            let d = Date(timeIntervalSince1970: ms > 10_000_000_000 ? ms / 1000.0 : ms)
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"
            return f.string(from: d)
        }
        let s = str(any)
        if s.count >= 16 { return String(s.prefix(16)).replacingOccurrences(of: "T", with: " ") }
        return s.isEmpty ? "—" : s
    }

    func getPasswordPolicy(tenantId: Int64, refresh: Bool = false) async throws -> [TenantPasswordPolicy] {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/getPasspolicy")
        var body: [String: Any] = ["tenantId": tenantId]
        if refresh { body["refresh"] = true }
        let raw = try await client.postJSON(url, body: body)
        try throwIfApiFailed(raw)
        if let env = try? JSONDecoder().decode(TenantApiEnvelope.self, from: raw),
           let data = env.data {
            let listData = try JSONSerialization.data(withJSONObject: jsonObject(data))
            return (try? JSONDecoder().decode([TenantPasswordPolicy].self, from: listData)) ?? []
        }
        return (try? JSONDecoder().decode([TenantPasswordPolicy].self, from: raw)) ?? []
    }

    func updatePasswordPolicy(tenantId: Int64, enable: Bool, days: Int) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/oracle-users/password-policy")
        let raw = try await client.postJSON(url, body: [
            "tenantId": tenantId,
            "enablePasswordExpiry": enable,
            "expiryDays": days
        ])
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let ok = obj["success"] as? Bool, !ok {
            throw APIError.serverMessage((obj["message"] as? String) ?? "更新密码策略失败")
        }
    }

    // MARK: - MFA / Notification

    func mfaStatus(tenantId: Int64, refresh: Bool = false) async throws -> [String: Any] {
        var query = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/mfa/status", query: query)
        let raw = try await client.getJSON(url)
        return (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]) ?? [:]
    }

    func toggleEmailMFA(tenantId: Int64, enable: Bool) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/mfa/email")
        let raw = try await client.postJSON(url, body: ["tenantId": "\(tenantId)", "enableEmail": enable])
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let ok = obj["success"] as? Bool, !ok {
            throw APIError.serverMessage((obj["message"] as? String) ?? "MFA 操作失败")
        }
    }

    func resetAccountFactor(tenantId: Int64) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/resetAccountFactor", query: ["tenantId": "\(tenantId)"])
        // Controller uses @RequestParam — POST with query
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        let (data, http) = try await client.data(for: req)
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.serverMessage(String(data: data, encoding: .utf8) ?? "重置失败")
        }
        try throwIfApiFailed(data)
    }

    func notificationRecipients(tenantId: Int64) async throws -> [String] {
        let url = try client.makeURL(baseURL, path: "/tenants/notification/recipients")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId])
        let obj = (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]) ?? [:]
        if let emails = obj["emails"] as? [String] { return emails }
        if let emails = obj["recipients"] as? [String] { return emails }
        if let data = obj["data"] as? [String: Any], let emails = data["emails"] as? [String] { return emails }
        return []
    }

    func updateNotificationRecipients(tenantId: Int64, emails: [String]) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/notification/update")
        let raw = try await client.postJSON(url, body: ["tenantId": "\(tenantId)", "emails": emails])
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let ok = obj["success"] as? Bool, !ok {
            throw APIError.serverMessage((obj["message"] as? String) ?? "更新失败")
        }
    }

    // MARK: - Traffic / Audit / Volumes

    func trafficAlert(tenantId: Int64) async throws -> TenantTrafficAlert {
        let url = try client.makeURL(baseURL, path: "/tenants/traffic-alert/\(tenantId)")
        let raw = try await client.getJSON(url)
        return try JSONDecoder().decode(TenantTrafficAlert.self, from: raw)
    }

    func saveTrafficAlert(tenantId: Int64, threshold: Double, autoShutdown: Bool, stats: Bool) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/traffic-alert")
        let raw = try await client.postJSON(url, body: [
            "tenantId": tenantId,
            "threshold": threshold,
            "autoShutdown": autoShutdown,
            "statisticsEnabled": stats,
            "enabled": true
        ])
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let ok = obj["success"] as? Bool, !ok {
            throw APIError.serverMessage((obj["message"] as? String) ?? "保存失败")
        }
    }

    /// 审计日志分页。后端：`ApiResponse.data` = `OciPageResult{ data, nextPageToken, mock }`。
    func auditLogs(tenantId: Int64, start: String?, end: String?, pageToken: String?) async throws -> TenantAuditLogPage {
        let url = try client.makeURL(baseURL, path: "/tenants/audit/log")
        var body: [String: Any] = ["tenantId": "\(tenantId)"]
        if let start = start, !start.isEmpty { body["startDate"] = start }
        if let end = end, !end.isEmpty { body["endDate"] = end }
        if let pageToken = pageToken, !pageToken.isEmpty { body["pageToken"] = pageToken }
        // 无日期时按最近 1 天（与后端默认一致）
        if body["startDate"] == nil { body["days"] = 1 }
        let raw = try await client.postJSON(url, body: body)
        if let env = try? JSONDecoder().decode(TenantApiEnvelope.self, from: raw) {
            if !env.ok, env.success == false {
                throw APIError.serverMessage(env.text.isEmpty ? "审计日志查询失败" : env.text)
            }
            if let data = env.data {
                let pageObj = jsonObject(data)
                if let list = tryDecodeAuditList(pageObj) {
                    return TenantAuditLogPage(items: list, nextPageToken: extractNextPageToken(pageObj))
                }
                if let dict = pageObj as? [String: Any] {
                    // OciPageResult: { data: [...], nextPageToken, mock }
                    let nested = dict["data"] ?? dict["items"] ?? dict["logs"] ?? dict["content"]
                    if let nested = nested, let list = tryDecodeAuditList(nested) {
                        return TenantAuditLogPage(
                            items: list,
                            nextPageToken: extractNextPageToken(dict),
                            mock: (dict["mock"] as? Bool) ?? false
                        )
                    }
                }
            }
        }
        if let list = try? JSONDecoder().decode([TenantAuditLogEntry].self, from: raw) {
            return TenantAuditLogPage(items: list, nextPageToken: nil)
        }
        return TenantAuditLogPage()
    }

    private func tryDecodeAuditList(_ any: Any) -> [TenantAuditLogEntry]? {
        guard let data = try? JSONSerialization.data(withJSONObject: any) else { return nil }
        return try? JSONDecoder().decode([TenantAuditLogEntry].self, from: data)
    }

    private func extractNextPageToken(_ any: Any) -> String? {
        guard let dict = any as? [String: Any] else { return nil }
        if let s = dict["nextPageToken"] as? String, !s.isEmpty { return s }
        return nil
    }

    func bootVolumes(tenantId: Int64) async throws -> [TenantBootVolume] {
        let url = try client.makeURL(baseURL, path: "/tenants/boot-volumes", query: ["tenantId": "\(tenantId)"])
        let raw = try await client.getJSON(url)
        return (try? JSONDecoder().decode([TenantBootVolume].self, from: raw)) ?? []
    }

    func updateBootVolume(tenantId: Int64, volumeId: String, name: String?, vpus: Int64?) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/update-volumes/\(volumeId)")
        var body: [String: Any] = ["tenantId": tenantId]
        if let name = name { body["displayName"] = name }
        if let vpus = vpus { body["vpusPerGB"] = vpus }
        let raw = try await client.putJSON(url, body: body)
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let ok = obj["success"] as? Bool, !ok {
            throw APIError.serverMessage((obj["message"] as? String) ?? "更新失败")
        }
    }

    func deleteBootVolume(tenantId: Int64, volumeId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/delete-volume/\(volumeId)")
        let raw = try await client.deleteJSON(url, body: ["tenantId": tenantId])
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let ok = obj["success"] as? Bool, !ok {
            throw APIError.serverMessage((obj["message"] as? String) ?? "删除失败")
        }
    }

    // MARK: - Email / Social / Quota

    func emailTenantGet(tenantId: Int64) async throws -> [String: Any] {
        let url = try client.makeURL(baseURL, path: "/email/tenant/get")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId])
        return (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]) ?? [:]
    }

    func enableEmail(tenantId: Int64, domain: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/email/enable")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId, "emailDomain": domain])
        try throwIfApiFailed(raw)
    }

    func disableEmail(tenantId: Int64) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/email/disable")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId])
        try throwIfApiFailed(raw)
    }

    func testEmail(tenantId: Int64, testEmail: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/email/test")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId, "testEmail": testEmail])
        try throwIfApiFailed(raw)
    }

    func emailStatus(tenantId: Int64) async throws -> TenantApiEnvelope {
        let url = try client.makeURL(baseURL, path: "/tenants/email/status", query: ["tenantId": "\(tenantId)"])
        let raw = try await client.getJSON(url)
        return try JSONDecoder().decode(TenantApiEnvelope.self, from: raw)
    }

    func socialTypes() async throws -> [String] {
        let url = try client.makeURL(baseURL, path: "/social/availableLoginTypes")
        let raw = try await client.postJSON(url, body: [:])
        if let env = try? JSONDecoder().decode(TenantApiEnvelope.self, from: raw),
           let data = env.data, case .array(let arr) = data {
            return arr.compactMap { $0.stringValue }
        }
        if let arr = try? JSONDecoder().decode([String].self, from: raw) { return arr }
        return []
    }

    func socialList(tenantId: Int64) async throws -> [TenantSocialItem] {
        let url = try client.makeURL(baseURL, path: "/social/list")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId])
        if let env = try? JSONDecoder().decode(TenantApiEnvelope.self, from: raw), let data = env.data {
            let d = try JSONSerialization.data(withJSONObject: jsonObject(data))
            return (try? JSONDecoder().decode([TenantSocialItem].self, from: d)) ?? []
        }
        return (try? JSONDecoder().decode([TenantSocialItem].self, from: raw)) ?? []
    }

    func socialAdd(_ item: TenantSocialItem) async throws {
        let url = try client.makeURL(baseURL, path: "/social/add")
        let raw = try await client.postJSON(url, body: socialBody(item))
        try throwIfApiFailed(raw)
    }

    func socialUpdate(_ item: TenantSocialItem) async throws {
        let url = try client.makeURL(baseURL, path: "/social/update")
        let raw = try await client.postJSON(url, body: socialBody(item))
        try throwIfApiFailed(raw)
    }

    func socialEnable(_ item: TenantSocialItem) async throws {
        let url = try client.makeURL(baseURL, path: "/social/enable")
        let raw = try await client.postJSON(url, body: socialBody(item))
        try throwIfApiFailed(raw)
    }

    func socialDisable(_ item: TenantSocialItem) async throws {
        let url = try client.makeURL(baseURL, path: "/social/disable")
        let raw = try await client.postJSON(url, body: socialBody(item))
        try throwIfApiFailed(raw)
    }

    func listRegions(parentId: Int64) async throws -> [TenantRegionOption] {
        let url = try client.makeURL(baseURL, path: "/tenants/listRegions", query: ["parentId": "\(parentId)"])
        let raw = try await client.getJSON(url)
        return (try? JSONDecoder().decode([TenantRegionOption].self, from: raw)) ?? []
    }

    /// 租户详情区域行（对齐 Web `/tenants/regionList`，含 openBootFlag / apiSynced / supportAI）
    func regionListDetail(tenantId: Int64) async throws -> [TenantItem] {
        let url = try client.makeURL(baseURL, path: "/tenants/regionList/json", query: ["tenantId": "\(tenantId)"])
        let raw = try await client.getJSON(url)
        return (try? JSONDecoder().decode([TenantItem].self, from: raw)) ?? []
    }

    // MARK: - Security rules / MySQL（租户详情页）

    func securityRules(tenantId: Int64, type: String, refresh: Bool = false) async throws -> [TenantSecurityRule] {
        var query = ["tenantId": "\(tenantId)", "type": type]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/security-rules", query: query)
        let raw = try await client.getJSON(url)
        return (try? JSONDecoder().decode([TenantSecurityRule].self, from: raw)) ?? []
    }

    func addSecurityRule(tenantId: Int64, type: String, protocolValue: String, source: String, ports: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/security-rules")
        let body: [String: Any] = [
            "tenantId": "\(tenantId)",
            "type": type,
            "protocol": protocolValue,
            "source": source,
            "ports": ports
        ]
        let raw = try await client.postJSON(url, body: body)
        try throwIfApiFailed(raw)
    }

    func deleteSecurityRule(compositeId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/security-rules/\(compositeId)")
        let raw = try await client.deleteJSON(url)
        try throwIfApiFailed(raw)
    }

    func mysqlInfo(tenantId: Int64) async throws -> [TenantMysqlInstance] {
        let url = try client.makeURL(baseURL, path: "/tenants/mysql-info", query: ["tenantId": "\(tenantId)"])
        let raw = try await client.getJSON(url)
        if let env = try? JSONDecoder().decode(TenantApiEnvelope.self, from: raw), let data = env.data {
            let d = try JSONSerialization.data(withJSONObject: jsonObject(data))
            return (try? JSONDecoder().decode([TenantMysqlInstance].self, from: d)) ?? []
        }
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let arr = obj["data"] as? [[String: Any]] {
            let d = try JSONSerialization.data(withJSONObject: arr)
            return (try? JSONDecoder().decode([TenantMysqlInstance].self, from: d)) ?? []
        }
        return (try? JSONDecoder().decode([TenantMysqlInstance].self, from: raw)) ?? []
    }

    func syncMysql(tenantId: Int64) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/sync-mysql", query: ["tenantId": "\(tenantId)"])
        let raw = try await client.postJSON(url, body: [:])
        try throwIfApiFailed(raw)
    }

    /// Web: `POST /tenants/mysql-create` (form)
    func createMysql(tenantId: Int64) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/mysql-create")
        let (data, http) = try await client.postForm(url, fields: ["tenantId": "\(tenantId)"])
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.serverMessage(String(data: data, encoding: .utf8) ?? "创建失败")
        }
        try throwIfMysqlApiFailed(data)
    }

    /// Web: `POST /tenants/sync-single-mysql?id=`
    func syncSingleMysql(id: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/sync-single-mysql", query: ["id": id])
        let raw = try await client.postJSON(url, body: [:])
        try throwIfMysqlApiFailed(raw)
    }

    /// Web: `POST /tenants/bind-public-ip?id=`
    func bindMysqlPublicIp(id: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/bind-public-ip", query: ["id": id])
        let raw = try await client.postJSON(url, body: [:])
        try throwIfMysqlApiFailed(raw)
    }

    /// Web: `POST /tenants/mysql-action` JSON `{ tenantId, id, action }`
    func mysqlAction(tenantId: Int64, id: String, action: String) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/mysql-action")
        let raw = try await client.postJSON(url, body: [
            "tenantId": "\(tenantId)",
            "id": id,
            "action": action
        ])
        try throwIfMysqlApiFailed(raw)
    }

    /// Web: `POST /tenants/mysql-reset-auth` form
    func resetMysqlAuth(id: String, tenantId: Int64) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/mysql-reset-auth")
        let (data, http) = try await client.postForm(url, fields: [
            "id": id,
            "tenantId": "\(tenantId)"
        ])
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.serverMessage(String(data: data, encoding: .utf8) ?? "重置密码失败")
        }
        try throwIfMysqlApiFailed(data)
    }

    /// MySQL APIs often return `{ success, message, code }` without always failing HTTP.
    private func throwIfMysqlApiFailed(_ data: Data) throws {
        if let env = try? JSONDecoder().decode(TenantApiEnvelope.self, from: data) {
            if env.success != nil || env.code != nil, !env.ok {
                throw APIError.serverMessage(env.text.isEmpty ? "操作失败" : env.text)
            }
            return
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let ok = obj["success"] as? Bool, !ok {
                throw APIError.serverMessage((obj["message"] as? String) ?? "操作失败")
            }
            if let code = obj["code"] as? Int, code != 200, code != 0 {
                throw APIError.serverMessage((obj["message"] as? String) ?? "操作失败")
            }
        }
    }

    func quotaCache(body: [String: Any]? = nil, clear: Bool = false) async throws -> QuotaCacheStats {
        let path = "/api/system/quota-cache" + (clear ? "/clear" : "")
        let url = try client.makeURL(baseURL, path: path)
        let raw: Data
        if let body = body {
            raw = try await client.postJSON(url, body: body)
        } else {
            raw = try await client.getJSON(url)
        }
        return try JSONDecoder().decode(QuotaCacheStats.self, from: raw)
    }

    func quota(tenantId: Int64, service: String, page: Int, pageSize: Int, refresh: Bool = false) async throws -> [String: Any] {
        var query: [String: String] = [
            "tenantId": "\(tenantId)",
            "serviceName": service,
            "page": "\(page)",
            "pageSize": "\(pageSize)"
        ]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/quota", query: query)
        let raw = try await client.getJSON(url)
        return (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]) ?? [:]
    }

    /// 独立汇总 Always Free 核心占用（ARM A1 + 块存储），不随明细分页改变
    func alwaysFreeQuotaSummary(tenantId: Int64, refresh: Bool = false) async throws -> TenantAlwaysFreeSummary {
        var query: [String: String] = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/quota/always-free-summary", query: query)
        let raw = try await client.getJSON(url)
        guard let dict = (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]) else {
            throw APIError.serverMessage("配额汇总响应无效")
        }
        let summary = TenantAlwaysFreeSummary.parse(dict)
        if summary.status == "error" || !summary.error.isEmpty {
            throw APIError.serverMessage(summary.error.isEmpty ? "获取 Always Free 汇总失败" : summary.error)
        }
        return summary
    }

    // MARK: - Export / Import

    func sendExportCode() async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/verify/sendExportCode")
        _ = try await client.postJSON(url, body: [:])
    }

    func exportAll(code: String) async throws -> (Data, String?) {
        let url = try client.makeURL(baseURL, path: "/tenants/export")
        return try await client.download(url, headers: ["X-Verify-Code": code])
    }

    func exportTenant(id: Int64, code: String) async throws -> (Data, String?) {
        let url = try client.makeURL(baseURL, path: "/tenants/exportByTenant", query: ["id": "\(id)"])
        return try await client.download(url, headers: ["X-Verify-Code": code])
    }

    func importJSON(_ data: Data) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/import")
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw APIError.serverMessage("JSON 格式应为对象数组")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        req.httpBody = try JSONSerialization.data(withJSONObject: obj)
        let (resp, http) = try await client.data(for: req)
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.serverMessage(String(data: resp, encoding: .utf8) ?? "导入失败")
        }
    }

    // MARK: - Region detail / subscribe / boot / cost / traffic / AI

    func regionSummary(tenantId: Int64, refresh: Bool = false) async throws -> [String: Any] {
        var query: [String: String] = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/region-summary", query: query)
        let raw = try await client.getJSON(url)
        return (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]) ?? [:]
    }

    func subscribedRegions(tenantId: Int64, refresh: Bool = false) async throws -> [TenantSubscribedRegion] {
        var query: [String: String] = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/subscribed-regions-data", query: query)
        let raw = try await client.getJSON(url)
        return (try? JSONDecoder().decode([TenantSubscribedRegion].self, from: raw)) ?? []
    }

    func unsubscribedRegions(tenantId: Int64, refresh: Bool = false) async throws -> [TenantUnsubscribedRegion] {
        var query: [String: String] = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/tenants/unsubscribed-regions", query: query)
        let raw = try await client.getJSON(url)
        return (try? JSONDecoder().decode([TenantUnsubscribedRegion].self, from: raw)) ?? []
    }

    func subscribeRegions(tenantId: Int64, regionKeys: [String]) async throws -> String {
        let url = try client.makeURL(baseURL, path: "/tenants/subscribe-regions")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId, "regionKeys": regionKeys])
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] {
            if let ok = obj["success"] as? Bool, !ok {
                throw APIError.serverMessage((obj["message"] as? String) ?? (obj["error"] as? String) ?? "订阅失败")
            }
            return (obj["message"] as? String) ?? "订阅完成"
        }
        return "订阅完成"
    }

    func querySystemImages(tenantId: Int64, shapeType: String, refresh: Bool = false) async throws -> [TenantImageInfo] {
        let url = try client.makeURL(baseURL, path: "/tenants/querySystemImages")
        var body: [String: Any] = ["tenantId": "\(tenantId)", "shapeType": shapeType]
        if refresh { body["refresh"] = true }
        let raw = try await client.postJSON(url, body: body, longTimeout: true)
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let ok = obj["success"] as? Bool, !ok {
            throw APIError.serverMessage((obj["message"] as? String) ?? "获取镜像失败")
        }
        if let env = try? JSONDecoder().decode(TenantApiEnvelope.self, from: raw), let data = env.data {
            let d = try JSONSerialization.data(withJSONObject: jsonObject(data))
            return (try? JSONDecoder().decode([TenantImageInfo].self, from: d)) ?? []
        }
        return (try? JSONDecoder().decode([TenantImageInfo].self, from: raw)) ?? []
    }

    func saveBootInstance(fields: [String: String]) async throws {
        let url = try client.makeURL(baseURL, path: "/tenants/boot/save")
        let (data, http) = try await client.postForm(url, fields: fields)
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.serverMessage(String(data: data, encoding: .utf8) ?? "保存失败")
        }
        try throwIfApiFailed(data)
    }

    /// Web: `POST /cost/query` → `ApiResponse.data` = `[CloudCostItem]`
    func queryCost(tenantId: Int64, start: String, end: String, refresh: Bool = false) async throws -> [TenantCostItem] {
        let url = try client.makeURL(baseURL, path: "/cost/query")
        var body: [String: Any] = [
            "tenantId": "\(tenantId)",
            "startDate": start,
            "endDate": end
        ]
        if refresh { body["refresh"] = true }
        let raw = try await client.postJSON(url, body: body)
        if let env = try? JSONDecoder().decode(TenantApiEnvelope.self, from: raw) {
            if !env.ok, env.success == false {
                throw APIError.serverMessage(env.text.isEmpty ? "费用查询失败" : env.text)
            }
            if let data = env.data {
                let obj = jsonObject(data)
                if let list = tryDecodeCostList(obj) { return list }
            }
        }
        return (try? JSONDecoder().decode([TenantCostItem].self, from: raw)) ?? []
    }

    private func tryDecodeCostList(_ any: Any) -> [TenantCostItem]? {
        guard let data = try? JSONSerialization.data(withJSONObject: any) else { return nil }
        return try? JSONDecoder().decode([TenantCostItem].self, from: data)
    }

    /// Web: `POST /monitor/api/instances/traffic` — tenantIds are string IDs (same as web checkboxes).
    func instanceTraffic(tenantIds: [String], start: String, end: String, period: String) async throws -> [TenantTrafficRow] {
        let url = try client.makeURL(baseURL, path: "/monitor/api/instances/traffic")
        let raw = try await client.postJSON(url, body: [
            "tenantIds": tenantIds,
            "startDate": start,
            "endDate": end,
            "period": period
        ])
        return (try? JSONDecoder().decode([TenantTrafficRow].self, from: raw)) ?? []
    }

    /// Web: `GET /monitor/api/traffic/alert?tenantId=` — returns threshold in GB (default 10240 = 10 TB).
    func monitorTrafficThreshold(tenantId: Int64) async throws -> Double {
        let url = try client.makeURL(baseURL, path: "/monitor/api/traffic/alert", query: ["tenantId": "\(tenantId)"])
        let raw = try await client.getJSON(url)
        let obj = (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]) ?? [:]
        // ApiResponse: { success, data: { threshold, ... } }
        if let data = obj["data"] as? [String: Any] {
            if let t = data["threshold"] as? Double { return t }
            if let n = data["threshold"] as? NSNumber { return n.doubleValue }
            if let i = data["threshold"] as? Int { return Double(i) }
        }
        return 10240
    }

    func aiModels(tenantId: Int64) async throws -> [TenantAiModel] {
        let url = try client.makeURL(baseURL, path: "/ai/models", query: ["tenantId": "\(tenantId)"])
        let raw = try await client.getJSON(url)
        let obj = (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]) ?? [:]
        if let ok = obj["success"] as? Bool, !ok {
            throw APIError.serverMessage((obj["message"] as? String) ?? "获取模型失败")
        }
        let list = (obj["models"] as? [[String: Any]]) ?? []
        return list.compactMap { m in
            guard let id = m["id"] as? String else { return nil }
            return TenantAiModel(
                id: id,
                displayName: (m["displayName"] as? String) ?? id,
                version: (m["version"] as? String) ?? ""
            )
        }
    }

    /// 获取原 API 私钥与标准配置（用于前置离线备份）
    func getRestrictedApiBackupKey(tenantId: Int64) async throws -> RestrictedApiBackupData {
        let url = try client.makeURL(baseURL, path: "/tenants/restricted-api/backup-key", query: ["tenantId": "\(tenantId)"])
        let data = try await client.getJSON(url)
        struct Envelope: Decodable {
            let success: Bool?
            let code: Int?
            let msg: String?
            let message: String?
            let data: RestrictedApiBackupData?
        }
        let env = try JSONDecoder().decode(Envelope.self, from: data)
        if env.success == true, let d = env.data {
            return d
        }
        let msg = env.msg ?? env.message ?? "获取备份凭证失败"
        throw APIError.serverMessage(msg)
    }

    // MARK: - SSE helpers (update / account check) — macOS 11 safe (no URLSession.bytes)

    /// Consume SSE until complete/error. `onEvent` may be called off-main.
    func streamSSE(
        path: String,
        query: [String: String] = [:],
        onEvent: @escaping (String, String) -> Void
    ) async throws {
        let url = try client.makeURL(baseURL, path: path, query: query)
        var req = URLRequest(url: url)
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        req.timeoutInterval = 600
        try await TenantSSEClient.shared.stream(request: req, onEvent: onEvent)
    }

    // MARK: - Private

    private func socialBody(_ item: TenantSocialItem) -> [String: Any] {
        var b: [String: Any] = [
            "tenantId": item.tenantId,
            "clientId": item.clientId,
            "clientSecret": item.clientSecret,
            "socialTypeStr": item.socialTypeStr,
            "thirdLoginAddress": item.thirdLoginAddress,
            "redirectUrl": item.redirectUrl,
            "socialStatus": item.socialStatus,
            "cloudType": item.cloudType
        ]
        if item.id > 0 { b["id"] = item.id }
        return b
    }

    private func throwIfApiFailed(_ raw: Data) throws {
        if let env = try? JSONDecoder().decode(TenantApiEnvelope.self, from: raw), !env.ok {
            throw APIError.serverMessage(env.text)
        }
        if let r = try? JSONDecoder().decode(TenantBoolMessage.self, from: raw), !r.success, !r.message.isEmpty {
            // some endpoints only have success when true
            if r.message.lowercased().contains("fail") || r.message.contains("失败") {
                throw APIError.serverMessage(r.message)
            }
        }
    }

    private func jsonObject(_ j: AnyCodableJSON) -> Any {
        switch j {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let n): return n
        case .string(let s): return s
        case .array(let a): return a.map { jsonObject($0) }
        case .object(let o):
            var d: [String: Any] = [:]
            for (k, v) in o { d[k] = jsonObject(v) }
            return d
        }
    }

}
