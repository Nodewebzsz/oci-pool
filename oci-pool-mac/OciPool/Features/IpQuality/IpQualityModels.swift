import Foundation

// MARK: - DTOs (align `/api/system/ipSettingsConfigs`)

struct IpCheckConfigDTO: Equatable {
    var enabled: Bool = false
    var checkInterval: Int = 1
}

struct IpReputationConfigDTO: Equatable {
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

enum IpReputationProviderMode: String, CaseIterable, Identifiable {
    case auto
    case ipapi_is
    case ipquery
    case proxycheck

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "智能模式（推荐）"
        case .ipapi_is: return "ipapi.is 优先"
        case .ipquery: return "ipquery.io（免 Key）"
        case .proxycheck: return "proxycheck.io 优先"
        }
    }

    var summary: String {
        switch self {
        case .auto: return "已填 ipapi.is Key 优先完整版（含原生/广播判定）；未填 Key 自动切换免 Key 的 ipquery.io → proxycheck.io 获取真实风险分。"
        case .ipapi_is: return "优先请求 ipapi.is；配置免费 Key（1,000 次/天）可获得完整风险布尔值、abuser_score 及原生/广播 IP 判定。"
        case .ipquery: return "无需注册和 Key，直接返回 datacenter / proxy / vpn / tor 与 risk_score，适合零配置开箱即用。"
        case .proxycheck: return "专注代理/VPN 与高风险检测（免 Key 100 次/天，填写免费 Key 提升至 1,000 次/天）。"
        }
    }
}

enum IpReputationKeyProvider: String, CaseIterable, Identifiable {
    case ipapi_is
    case abuseipdb
    case ipqs
    case proxycheck

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ipapi_is: return "ipapi.is"
        case .abuseipdb: return "AbuseIPDB"
        case .ipqs: return "IPQualityScore"
        case .proxycheck: return "proxycheck.io"
        }
    }

    var role: String {
        switch self {
        case .ipapi_is: return "推荐主数据源"
        case .abuseipdb: return "权威滥用分叠加"
        case .ipqs: return "欺诈与代理叠加"
        case .proxycheck: return "备用风险源提额"
        }
    }

    var quota: String {
        switch self {
        case .ipapi_is: return "免费 1,000 次/天"
        case .abuseipdb: return "免费 1,000 次/天"
        case .ipqs: return "免费套餐（月额度）"
        case .proxycheck: return "免 Key 100 次/天 · 免费 Key 1,000 次/天"
        }
    }

    var summary: String {
        switch self {
        case .ipapi_is: return "配置后可解锁完整风险指标（机房/代理/VPN/Tor/滥用分）以及「原生 IP / 广播 IP」精准识别。"
        case .abuseipdb: return "在主数据源结果之上叠加社区权威滥用举报置信度（0~100），取最高风险值并参与综合扣分。"
        case .ipqs: return "叠加权威欺诈分（fraud_score）与 Proxy / VPN / Tor 识别，适合需要高精度风控的场景。"
        case .proxycheck: return "当选择 proxycheck.io 主源或作为降级备用时，填写免费 Key 可将日额度从 100 次提升到 1,000 次。"
        }
    }

    var guide: String {
        switch self {
        case .ipapi_is: return "注册登录后在 Dashboard 页面即可直接复制 API Key（环境变量 IPAPI_IS_KEY）。"
        case .abuseipdb: return "注册登录后进入 Account → API → Create Key 生成密钥（环境变量 ABUSEIPDB_API_KEY）。"
        case .ipqs: return "注册登录后在 Proxy Detection API 控制台复制 Private Key（环境变量 IPQS_API_KEY）。"
        case .proxycheck: return "注册登录 Dashboard 即可查看默认 API Key（环境变量 PROXYCHECK_API_KEY）。"
        }
    }

    var signupURL: String {
        switch self {
        case .ipapi_is: return "https://ipapi.is/app/signup"
        case .abuseipdb: return "https://www.abuseipdb.com/register"
        case .ipqs: return "https://www.ipqualityscore.com/create-account"
        case .proxycheck: return "https://proxycheck.io/dashboard/"
        }
    }

    var signupLabel: String {
        switch self {
        case .ipapi_is: return "前往 ipapi.is 注册获取免费 Key"
        case .abuseipdb: return "前往 AbuseIPDB 创建 API Key"
        case .ipqs: return "前往 IPQualityScore 获取 Private Key"
        case .proxycheck: return "前往 proxycheck.io 控制台获取 Key"
        }
    }
}

struct VPSConfigDTO: Equatable {
    var type: String = ""
    var enabled: Bool = false
    var serverIp: String = ""
    var username: String = "root"
    var password: String = ""
    var sshPort: Int = 22
}

struct IpQualityConfigs: Equatable {
    var ipCheck: IpCheckConfigDTO = IpCheckConfigDTO()
    var ipReputation: IpReputationConfigDTO = IpReputationConfigDTO()
    var telecom: VPSConfigDTO = VPSConfigDTO(type: "telecom")
    var unicom: VPSConfigDTO = VPSConfigDTO(type: "unicom")
    var mobile: VPSConfigDTO = VPSConfigDTO(type: "mobile")
}

enum IpCarrier: String, CaseIterable, Identifiable {
    case telecom
    case unicom
    case mobile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .telecom: return "电信 VPS"
        case .unicom: return "联通 VPS"
        case .mobile: return "移动 VPS"
        }
    }

    var subtitle: String {
        switch self {
        case .telecom: return "China Telecom · SSH 探测节点"
        case .unicom: return "China Unicom · SSH 探测节点"
        case .mobile: return "China Mobile · SSH 探测节点"
        }
    }

    var systemImage: String {
        switch self {
        case .telecom: return "antenna.radiowaves.left.and.right"
        case .unicom: return "network"
        case .mobile: return "iphone.radiowaves.left.and.right"
        }
    }
}

enum IpQualityJSON {
    static func parseConfigs(_ data: Data) throws -> IpQualityConfigs {
        guard let root = obj(data) else {
            throw APIError.serverMessage("配置解析失败")
        }
        let payload = (root["data"] as? [String: Any]) ?? root
        if let success = root["success"] as? Bool, success == false {
            throw APIError.serverMessage((root["message"] as? String) ?? "加载配置失败")
        }
        var out = IpQualityConfigs()
        if let d = payload["ipCheck"] as? [String: Any] {
            out.ipCheck.enabled = bool(d["enabled"])
            out.ipCheck.checkInterval = max(1, min(24, int(d["checkInterval"], fallback: 1)))
        }
        out.ipReputation = parseReputation(payload["ipReputation"] as? [String: Any])
        out.telecom = parseVPS(payload["telecom"] as? [String: Any], type: "telecom")
        out.unicom = parseVPS(payload["unicom"] as? [String: Any], type: "unicom")
        out.mobile = parseVPS(payload["mobile"] as? [String: Any], type: "mobile")
        return out
    }

    static func parseReputation(_ d: [String: Any]?) -> IpReputationConfigDTO {
        var r = IpReputationConfigDTO()
        guard let d = d else { return r }
        let p = str(d["preferredProvider"])
        r.preferredProvider = p.isEmpty ? "auto" : p
        r.ipapiIsConfigured = bool(d["ipapiIsConfigured"])
        r.ipapiIsMasked = str(d["ipapiIsMasked"])
        r.ipapiIsSource = str(d["ipapiIsSource"]).isEmpty ? "none" : str(d["ipapiIsSource"])
        r.abuseIpDbConfigured = bool(d["abuseIpDbConfigured"])
        r.abuseIpDbMasked = str(d["abuseIpDbMasked"])
        r.abuseIpDbSource = str(d["abuseIpDbSource"]).isEmpty ? "none" : str(d["abuseIpDbSource"])
        r.ipqsConfigured = bool(d["ipqsConfigured"])
        r.ipqsMasked = str(d["ipqsMasked"])
        r.ipqsSource = str(d["ipqsSource"]).isEmpty ? "none" : str(d["ipqsSource"])
        r.proxyCheckConfigured = bool(d["proxyCheckConfigured"])
        r.proxyCheckMasked = str(d["proxyCheckMasked"])
        r.proxyCheckSource = str(d["proxyCheckSource"]).isEmpty ? "none" : str(d["proxyCheckSource"])
        return r
    }

    static func parseVPS(_ d: [String: Any]?, type: String) -> VPSConfigDTO {
        var v = VPSConfigDTO(type: type)
        guard let d = d else { return v }
        v.enabled = bool(d["enabled"])
        v.serverIp = str(d["serverIp"])
        v.username = str(d["username"]).isEmpty ? "root" : str(d["username"])
        v.password = str(d["password"])
        v.sshPort = int(d["sshPort"], fallback: 22)
        if v.sshPort <= 0 { v.sshPort = 22 }
        return v
    }

    static func ensureOK(_ data: Data, fallback: String) throws {
        if data.isEmpty { return }
        if let root = obj(data) {
            if let success = root["success"] as? Bool {
                if !success {
                    throw APIError.serverMessage((root["message"] as? String) ?? fallback)
                }
                return
            }
            if let ok = root["ok"] as? Bool, !ok {
                throw APIError.serverMessage((root["message"] as? String) ?? fallback)
            }
        }
    }

    static func parseTestResult(_ data: Data) throws -> String {
        if data.isEmpty { return "连接成功" }
        guard let root = obj(data) else { return "连接成功" }
        if let success = root["success"] as? Bool {
            let msg = str(root["message"]).isEmpty
                ? (success ? "SSH 连接成功" : "SSH 连接失败")
                : str(root["message"])
            if !success { throw APIError.serverMessage(msg) }
            return msg
        }
        return "连接成功"
    }

    // MARK: helpers

    static func obj(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }

    static func int(_ v: Any?, fallback: Int = 0) -> Int {
        if let i = v as? Int { return i }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String, let i = Int(s) { return i }
        return fallback
    }

    static func bool(_ v: Any?) -> Bool {
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
        if let s = v as? String {
            return s == "1" || s.lowercased() == "true"
        }
        return false
    }
}
