import Foundation

/// 后端通用响应壳（覆盖 `{"success": true, "data": ...}`、`{"code": 200, "data": ...}` 等格式）
struct APIEnvelope<T: Decodable>: Decodable {
    let success: Bool?
    let code: Int?
    let message: String?
    let msg: String?
    let data: T?

    var isOK: Bool {
        if let success { return success }
        if let code { return code == 200 || code == 0 }
        return true
    }

    var errorMessage: String {
        if let message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return message }
        if let msg, !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return msg }
        return "后端返回异常"
    }
}

/// 后端认证返回结构（对应 `/perform_login`）
struct LoginResponse: Decodable, Sendable {
    let success: Bool?
    let redirectUrl: String?
    let message: String?
}

/// 后端二步验证开关（对应 `/api/config/message-enabled` 与 `/api/config/mfa-enabled`）
struct LoginFactorConfig: Equatable, Sendable {
    var messageEnabled: Bool
    var mfaEnabled: Bool

    var requiresSecondFactor: Bool { messageEnabled || mfaEnabled }
}

/// 后端连通探测结果
struct EndpointProbeResult: Equatable, Sendable {
    let reachable: Bool
    let latencyMs: Int
    let isHTTPS: Bool
    let message: String
}

/// 宽松 JSON 解析工具（兼容 Spring Boot 数字/字符串混用、LocalDateTime 数组与 APIEnvelope 拆壳）
enum JSONParse {
    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func array(_ data: Data) -> [[String: Any]]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
    }

    /// 校验后端通用返回体是否成功，并拆出 `data` 字段（如无 `data` 壳则返回原 JSON）
    static func unwrapData(_ raw: Data, fallbackMessage: String = "请求失败") throws -> Data {
        if let obj = object(raw) {
            if let ok = obj["success"] as? Bool, !ok {
                let msg = nonEmptyString(obj["message"]) ?? nonEmptyString(obj["msg"]) ?? fallbackMessage
                throw APIError.serverMessage(msg)
            }
            if let status = obj["status"] as? String, status.lowercased() == "error" {
                let msg = nonEmptyString(obj["message"]) ?? nonEmptyString(obj["msg"]) ?? fallbackMessage
                throw APIError.serverMessage(msg)
            }
            if let code = obj["code"] as? Int, code != 200 && code != 0 {
                let msg = nonEmptyString(obj["message"]) ?? nonEmptyString(obj["msg"]) ?? fallbackMessage
                throw APIError.serverMessage(msg)
            }
            if let inner = obj["data"], !(inner is NSNull) {
                if JSONSerialization.isValidJSONObject(inner) {
                    return try JSONSerialization.data(withJSONObject: inner)
                }
            }
        }
        return raw
    }

    /// 校验写操作返回体是否成功，返回服务端提示消息
    @discardableResult
    static func ensureSuccess(_ raw: Data, fallback: String = "操作成功") throws -> String {
        guard let obj = object(raw) else { return fallback }
        let msg = nonEmptyString(obj["message"]) ?? nonEmptyString(obj["msg"]) ?? fallback
        if let ok = obj["success"] as? Bool, !ok {
            throw APIError.serverMessage(msg)
        }
        if let status = obj["status"] as? String, status.lowercased() == "error" {
            throw APIError.serverMessage(msg)
        }
        if let code = obj["code"] as? Int, code != 200 && code != 0 {
            throw APIError.serverMessage(msg)
        }
        return msg
    }

    static func decodeEnvelope<T: Decodable>(_ type: T.Type, from raw: Data) throws -> T {
        let unwrapped = try unwrapData(raw)
        if let decoded = try? JSONDecoder().decode(T.self, from: unwrapped) {
            return decoded
        }
        return try JSONDecoder().decode(T.self, from: raw)
    }

    static func string(_ any: Any?) -> String {
        guard let any else { return "" }
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        if any is NSNull { return "" }
        return "\(any)"
    }

    static func nonEmptyString(_ any: Any?) -> String? {
        let s = string(any).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    static func int64(_ any: Any?) -> Int64 {
        guard let any else { return 0 }
        if let n = any as? Int64 { return n }
        if let n = any as? Int { return Int64(n) }
        if let n = any as? Double { return Int64(n) }
        if let n = any as? NSNumber { return n.int64Value }
        if let s = any as? String, let v = Int64(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return v }
        return 0
    }

    static func int(_ any: Any?) -> Int { Int(int64(any)) }

    static func double(_ any: Any?) -> Double {
        guard let any else { return 0 }
        if let n = any as? Double { return n }
        if let n = any as? Int { return Double(n) }
        if let n = any as? Int64 { return Double(n) }
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String, let v = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return v }
        return 0
    }

    static func bool(_ any: Any?) -> Bool {
        if let b = any as? Bool { return b }
        if let n = any as? NSNumber { return n.boolValue }
        if let s = any as? String {
            let l = s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            return l == "true" || l == "1" || l == "yes"
        }
        return false
    }

    static func dateString(_ any: Any?) -> String {
        if let s = any as? String, !s.isEmpty {
            return s.replacingOccurrences(of: "T", with: " ")
        }
        if let arr = any as? [Any], arr.count >= 5 {
            let y = int(arr[0]), m = int(arr[1]), d = int(arr[2])
            let h = int(arr[3]), mi = int(arr[4])
            let s = arr.count > 5 ? int(arr[5]) : 0
            return String(format: "%04d-%02d-%02d %02d:%02d:%02d", y, m, d, h, mi, s)
        }
        return ""
    }
}

/// OCI-Pool iOS 核心 HTTP 客户端（对齐 Mac 端 `satoken` Cookie 会话管理与全量 REST 动词，可注入 URLSession 便于单测）
final class APIClient {
    static let shared = APIClient()

    private let session: URLSession
    let cookieStorage: HTTPCookieStorage

    init(session: URLSession? = nil, cookieStorage: HTTPCookieStorage = .shared) {
        self.cookieStorage = cookieStorage
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.httpCookieStorage = cookieStorage
            config.httpShouldSetCookies = true
            config.httpCookieAcceptPolicy = .always
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 120
            self.session = URLSession(configuration: config)
        }
    }

    // MARK: - URL 构建

    func makeURL(_ baseURL: String, path: String, query: [String: String] = [:]) throws -> URL {
        let root = RemoteServerStore.normalizeURL(baseURL)
        guard !root.isEmpty else { throw APIError.invalidURL }
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        guard var comps = URLComponents(string: root + normalizedPath) else {
            throw APIError.invalidURL
        }
        if !query.isEmpty {
            comps.queryItems = query.sorted(by: { $0.key < $1.key }).map {
                URLQueryItem(name: $0.key, value: $0.value)
            }
        }
        guard let url = comps.url, let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else {
            throw APIError.invalidURL
        }
        return url
    }

    // MARK: - 基础 REST 动词（GET / POST / PUT / DELETE / Form / Array / Download）

    func getJSON(
        _ baseURL: String,
        path: String,
        query: [String: String] = [:],
        longTimeout: Bool = false
    ) async throws -> Data {
        let url = try makeURL(baseURL, path: path, query: query)
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        if longTimeout { req.timeoutInterval = 180 }
        return try await performChecked(req)
    }

    func postJSON(
        _ baseURL: String,
        path: String,
        query: [String: String] = [:],
        body: [String: Any]? = nil,
        longTimeout: Bool = false
    ) async throws -> Data {
        let url = try makeURL(baseURL, path: path, query: query)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        if longTimeout { req.timeoutInterval = 180 }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        } else {
            req.httpBody = Data("{}".utf8)
        }
        return try await performChecked(req)
    }

    func postJSONArray(
        _ baseURL: String,
        path: String,
        items: [[String: Any]],
        longTimeout: Bool = false
    ) async throws -> Data {
        let url = try makeURL(baseURL, path: path)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        if longTimeout { req.timeoutInterval = 180 }
        req.httpBody = try JSONSerialization.data(withJSONObject: items)
        return try await performChecked(req)
    }

    func putJSON(
        _ baseURL: String,
        path: String,
        query: [String: String] = [:],
        body: [String: Any]
    ) async throws -> Data {
        let url = try makeURL(baseURL, path: path, query: query)
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await performChecked(req)
    }

    func deleteJSON(
        _ baseURL: String,
        path: String,
        query: [String: String] = [:]
    ) async throws -> Data {
        let url = try makeURL(baseURL, path: path, query: query)
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        return try await performChecked(req)
    }

    func postFormRaw(
        _ baseURL: String,
        path: String,
        fields: [String: String]
    ) async throws -> (Data, HTTPURLResponse) {
        let url = try makeURL(baseURL, path: path)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        req.httpBody = Self.encodeForm(fields)
        return try await performRaw(req)
    }

    func postForm(
        _ baseURL: String,
        path: String,
        fields: [String: String]
    ) async throws -> Data {
        let (data, http) = try await postFormRaw(baseURL, path: path, fields: fields)
        if http.statusCode == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.serverMessage(Self.extractErrorMessage(data: data, status: http.statusCode))
        }
        return data
    }

    func download(
        _ baseURL: String,
        path: String,
        query: [String: String] = [:],
        headers: [String: String] = [:]
    ) async throws -> (Data, String?) {
        let url = try makeURL(baseURL, path: path, query: query)
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        req.timeoutInterval = 180
        let (data, http) = try await performRaw(req)
        if http.statusCode == 401 { throw APIError.unauthorized }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.serverMessage(Self.extractErrorMessage(data: data, status: http.statusCode))
        }
        let disposition = http.value(forHTTPHeaderField: "Content-Disposition")
        return (data, disposition)
    }

    func postMultipart(
        _ baseURL: String,
        path: String,
        fields: [String: String],
        fileFieldName: String,
        fileName: String,
        fileData: Data,
        mimeType: String = "application/octet-stream"
    ) async throws -> Data {
        let url = try makeURL(baseURL, path: path)
        let boundary = "OciPoolBoundary-\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        req.timeoutInterval = 180

        var body = Data()
        for (k, v) in fields.sorted(by: { $0.key < $1.key }) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(k)\"\r\n\r\n".utf8))
            body.append(Data("\(v)\r\n".utf8))
        }
        let safeFileName = fileName.replacingOccurrences(of: "\"", with: "_")
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(fileFieldName)\"; filename=\"\(safeFileName)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(fileData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        req.httpBody = body

        return try await performChecked(req)
    }

    func getHTML(_ baseURL: String, path: String) async throws -> String {
        let url = try makeURL(baseURL, path: path)
        var req = URLRequest(url: url)
        req.setValue("text/html", forHTTPHeaderField: "Accept")
        let (data, http) = try await performRaw(req)
        guard (200..<400).contains(http.statusCode) else {
            throw APIError.serverMessage("HTTP \(http.statusCode)")
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    // MARK: - 端点探测与认证接口

    /// 探测远程/自建后端服务可达性与往返延迟
    func probeEndpoint(baseURL: String) async -> EndpointProbeResult {
        guard let url = try? makeURL(baseURL, path: "/login") else {
            return EndpointProbeResult(reachable: false, latencyMs: 0, isHTTPS: false, message: "服务地址格式不正确")
        }
        let isHTTPS = url.scheme?.lowercased() == "https"
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 8
        let start = Date()
        do {
            let (_, resp) = try await session.data(for: req)
            let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))
            guard let http = resp as? HTTPURLResponse, (200..<500).contains(http.statusCode) else {
                return EndpointProbeResult(reachable: false, latencyMs: ms, isHTTPS: isHTTPS, message: "后端响应异常")
            }
            return EndpointProbeResult(reachable: true, latencyMs: ms, isHTTPS: isHTTPS, message: "已连通 · \(ms)ms")
        } catch {
            return EndpointProbeResult(reachable: false, latencyMs: 0, isHTTPS: isHTTPS, message: "无法连接：\(error.localizedDescription)")
        }
    }

    /// 校验当前 `satoken` Cookie 会话是否仍有效（对齐 Mac 端 `validateSessionDetailed`）
    enum SessionValidationResult: Equatable, Sendable {
        case valid
        case unauthorized
        case unreachable
    }

    func validateSession(baseURL: String) async -> SessionValidationResult {
        do {
            _ = try await getJSON(baseURL, path: "/boot/dashboard-stats")
            return .valid
        } catch let err as APIError {
            if case .unauthorized = err { return .unauthorized }
            return .unreachable
        } catch {
            return .unreachable
        }
    }

    func fetchLoginFactorConfig(baseURL: String) async -> LoginFactorConfig {
        async let msg = fetchBool(baseURL, path: "/api/config/message-enabled")
        async let mfa = fetchBool(baseURL, path: "/api/config/mfa-enabled")
        return await LoginFactorConfig(messageEnabled: msg, mfaEnabled: mfa)
    }

    func performLogin(
        baseURL: String,
        username: String,
        password: String,
        verificationCode: String? = nil,
        mfaCode: String? = nil,
        rememberMe: Bool = true
    ) async throws -> LoginResponse {
        var fields = [
            "username": username,
            "password": password,
            "remember-me": rememberMe ? "true" : "false"
        ]
        if let code = verificationCode, !code.isEmpty { fields["verificationCode"] = code }
        if let code = mfaCode, !code.isEmpty { fields["mfaCode"] = code }

        let (data, http) = try await postFormRaw(baseURL, path: "/perform_login", fields: fields)
        if http.statusCode == 401 {
            let decoded = try? JSONDecoder().decode(LoginResponse.self, from: data)
            throw APIError.serverMessage(decoded?.message ?? "用户名或密码错误")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.serverMessage(Self.extractErrorMessage(data: data, status: http.statusCode))
        }
        if data.isEmpty {
            return LoginResponse(success: true, redirectUrl: nil, message: nil)
        }
        let decoded = try JSONDecoder().decode(LoginResponse.self, from: data)
        if decoded.success == false {
            throw APIError.serverMessage(decoded.message ?? "登录失败")
        }
        return decoded
    }

    func sendLoginVerificationCode(baseURL: String, username: String) async throws {
        _ = try await postJSON(baseURL, path: "/api/send-verification-code", body: ["username": username])
    }

    func registerFirstUser(baseURL: String, username: String, password: String) async throws {
        _ = try await postJSON(baseURL, path: "/api/register-first-user", body: ["username": username, "password": password])
    }

    func sendResetCode(baseURL: String, username: String) async throws -> String {
        let raw = try await postJSON(baseURL, path: "/api/send-reset-code", body: ["username": username])
        return try JSONParse.ensureSuccess(raw, fallback: "重置验证码已发送")
    }

    func verifyResetCode(baseURL: String, username: String, code: String) async throws -> String {
        let raw = try await postJSON(baseURL, path: "/api/verify-reset-code", body: [
            "username": username,
            "verificationCode": code
        ])
        let inner = try JSONParse.unwrapData(raw, fallbackMessage: "验证码校验失败")
        let obj = JSONParse.object(inner) ?? [:]
        guard let token = JSONParse.nonEmptyString(obj["resetToken"]) else {
            throw APIError.serverMessage("服务端未返回重置凭证")
        }
        return token
    }

    func resetPassword(baseURL: String, username: String, resetToken: String) async throws -> String {
        let raw = try await postJSON(baseURL, path: "/api/reset-password", body: [
            "username": username,
            "resetToken": resetToken
        ])
        return try JSONParse.ensureSuccess(raw, fallback: "密码重置成功，请查看通知终端或服务器日志")
    }

    /// 探测远程 `/login` 页面是否处于首次部署未初始化态
    func checkNeedsInitialSetup(baseURL: String) async -> Bool {
        guard let html = try? await getHTML(baseURL, path: "/login") else { return false }
        return html.contains("register-first-user") && html.contains("isFirstRegister = true")
    }

    func performLogout(baseURL: String) async {
        _ = try? await postJSON(baseURL, path: "/perform_logout", body: nil)
        clearCookies(for: baseURL)
    }

    // MARK: - Cookie 与 30 天免登会话支持（对齐 Mac 端）

    func cookieHeader(for baseURL: String) -> String? {
        guard let url = try? makeURL(baseURL, path: "/"),
              let cookies = cookieStorage.cookies(for: url),
              !cookies.isEmpty else { return nil }
        return HTTPCookie.requestHeaderFields(with: cookies)["Cookie"]
    }

    func saTokenCookie(for baseURL: String) -> HTTPCookie? {
        guard let url = try? makeURL(baseURL, path: "/"),
              let cookies = cookieStorage.cookies(for: url) else { return nil }
        return cookies.first(where: { $0.name.lowercased() == "satoken" })
    }

    func restoreSaTokenCookie(_ token: String, expiresAt: Date, for baseURL: String) {
        guard let url = try? makeURL(baseURL, path: "/"),
              let host = url.host else { return }
        var props: [HTTPCookiePropertyKey: Any] = [
            .domain: host,
            .path: "/",
            .name: "satoken",
            .value: token,
            .expires: expiresAt
        ]
        if url.scheme?.lowercased() == "https" {
            props[.secure] = true
        }
        if let cookie = HTTPCookie(properties: props) {
            cookieStorage.setCookie(cookie)
        }
    }

    func clearCookies(for baseURL: String) {
        guard let host = (try? makeURL(baseURL, path: "/"))?.host,
              let cookies = cookieStorage.cookies else { return }
        for cookie in cookies where cookie.domain.contains(host) || host.contains(cookie.domain) {
            cookieStorage.deleteCookie(cookie)
        }
    }

    // MARK: - 内部工具

    private func fetchBool(_ baseURL: String, path: String) async -> Bool {
        guard let data = try? await getJSON(baseURL, path: path) else { return false }
        if let v = try? JSONDecoder().decode(Bool.self, from: data) { return v }
        if let obj = JSONParse.object(data) {
            if let v = obj["data"] as? Bool { return v }
            if let v = obj["enabled"] as? Bool { return v }
        }
        return false
    }

    private func performRaw(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIError.invalidResponse
            }
            return (data, http)
        } catch let err as APIError {
            throw err
        } catch {
            throw APIError.network(error.localizedDescription)
        }
    }

    private func performChecked(_ request: URLRequest) async throws -> Data {
        let (data, http) = try await performRaw(request)
        if http.statusCode == 401 {
            throw APIError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.serverMessage(Self.extractErrorMessage(data: data, status: http.statusCode))
        }
        return data
    }

    static func encodeForm(_ fields: [String: String]) -> Data {
        var comps = URLComponents()
        comps.queryItems = fields.sorted(by: { $0.key < $1.key }).map {
            URLQueryItem(name: $0.key, value: $0.value)
        }
        // URL 查询允许字面量 +，但表单解码会将它当作空格，必须单独转义。
        return Data((comps.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
    }

    static func extractErrorMessage(data: Data, status: Int) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["message", "msg", "error"] {
                if let val = obj[key] as? String, !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return val
                }
            }
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !raw.isEmpty && raw.count < 200 {
            return raw
        }
        return "请求失败 (HTTP \(status))"
    }
}
