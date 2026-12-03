import Foundation

/// 通用 SSE 流式客户端（基于 URLSession.bytes，支持 `/system/streamLogs`、`/tenants/checkAccountsStream`、`/oci/instance/quickDD`）
final class OciSSEClient {
    private var streamTask: Task<Void, Never>?
    private let session: URLSession

    init(session: URLSession? = nil, cookieStorage: HTTPCookieStorage = .shared) {
        if let session {
            self.session = session
            return
        }
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = cookieStorage
        cfg.httpShouldSetCookies = true
        cfg.httpCookieAcceptPolicy = .always
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 0
        cfg.timeoutIntervalForResource = 0
        self.session = URLSession(configuration: cfg)
    }

    /// 持续监听 SSE 流，自动解析 `event:` 与 `data:` 帧
    func start(
        baseURL: String,
        path: String,
        query: [String: String] = [:],
        body: [String: String]? = nil,
        apiClient: APIClient = .shared,
        onOpen: @escaping @MainActor () -> Void,
        onEvent: @escaping @MainActor (_ event: String, _ data: String) -> Void,
        onClose: @escaping @MainActor (_ error: Error?) -> Void
    ) {
        stop()
        streamTask = Task { [weak self] in
            guard let self else { return }
            do {
                let url = try apiClient.makeURL(baseURL, path: path, query: query)
                var req = URLRequest(url: url)
                req.httpMethod = body == nil ? "GET" : "POST"
                if let body {
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.httpBody = try JSONSerialization.data(withJSONObject: body)
                }
                req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
                req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
                if let cookie = apiClient.cookieHeader(for: baseURL), !cookie.isEmpty {
                    req.setValue(cookie, forHTTPHeaderField: "Cookie")
                }
                req.timeoutInterval = 0

                let (bytes, response) = try await self.session.bytes(for: req)
                if let http = response as? HTTPURLResponse {
                    if http.statusCode == 401 {
                        await onClose(APIError.unauthorized)
                        return
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        await onClose(APIError.serverMessage("SSE 连接失败 (HTTP \(http.statusCode))"))
                        return
                    }
                }
                await onOpen()

                var currentEvent = "message"
                var dataLines: [String] = []

                func consumeLine(_ rawLine: String) async {
                    let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                    if line.isEmpty {
                        if !dataLines.isEmpty {
                            let ev = currentEvent
                            let payload = dataLines.joined(separator: "\n")
                            await onEvent(ev, payload)
                            currentEvent = "message"
                            dataLines.removeAll(keepingCapacity: true)
                        }
                        return
                    }
                    if line.hasPrefix(":") { return }
                    if line.hasPrefix("event:") {
                        currentEvent = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                    } else if line.hasPrefix("data:") {
                        let d = String(line.dropFirst(5))
                        dataLines.append(d.hasPrefix(" ") ? String(d.dropFirst()) : d)
                    } else {
                        // 某些服务端日志行未带 data: 前缀时直接作为日志行透传
                        await onEvent(currentEvent, line)
                    }
                }

                // AsyncBytes.lines 会跳过空行；SSE 依赖空行分隔事件，需保留原始边界。
                var lineBuffer = Data()
                for try await byte in bytes {
                    if Task.isCancelled { break }
                    if byte == 10 {
                        await consumeLine(String(decoding: lineBuffer, as: UTF8.self))
                        lineBuffer.removeAll(keepingCapacity: true)
                    } else {
                        lineBuffer.append(byte)
                    }
                }
                if !lineBuffer.isEmpty {
                    await consumeLine(String(decoding: lineBuffer, as: UTF8.self))
                }

                if !dataLines.isEmpty {
                    await onEvent(currentEvent, dataLines.joined(separator: "\n"))
                }
                await onClose(nil)
            } catch is CancellationError {
                await onClose(nil)
            } catch {
                if (error as NSError).code == NSURLErrorCancelled {
                    await onClose(nil)
                } else {
                    await onClose(error)
                }
            }
        }
    }

    func stop() {
        streamTask?.cancel()
        streamTask = nil
    }
}

/// WebSocket 地址构造器（对齐 Mac 端 `NativeWSURL`：`http://` → `ws://`，`https://` → `wss://`）
enum OciWebSocketURL {
    static func make(baseHTTP: String, path: String) throws -> URL {
        var s = RemoteServerStore.normalizeURL(baseHTTP)
        guard !s.isEmpty else { throw APIError.invalidURL }
        if s.hasPrefix("https://") {
            s = "wss://" + s.dropFirst("https://".count)
        } else if s.hasPrefix("http://") {
            s = "ws://" + s.dropFirst("http://".count)
        } else if !s.hasPrefix("ws://") && !s.hasPrefix("wss://") {
            s = "wss://" + s
        }
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        guard let url = URL(string: s + normalizedPath) else {
            throw APIError.serverMessage("无效的 WebSocket 地址")
        }
        return url
    }
}

/// 原生 WebSocket 客户端（对齐 Mac 端 `NativeWSClient`，用于 `/ws/ssh`、`/ws/aiChat`、`/ws/console`）
final class OciWebSocketClient {
    enum State: Equatable, Sendable {
        case idle
        case connecting
        case open
        case closed(String?)
    }

    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?

    var onState: (@MainActor (State) -> Void)?
    var onText: (@MainActor (String) -> Void)?

    func connect(baseURL: String, path: String, apiClient: APIClient = .shared) {
        disconnect(silent: true)
        Task { @MainActor in onState?(.connecting) }

        do {
            let url = try OciWebSocketURL.make(baseHTTP: baseURL, path: path)
            var req = URLRequest(url: url)
            if let cookie = apiClient.cookieHeader(for: baseURL), !cookie.isEmpty {
                req.setValue(cookie, forHTTPHeaderField: "Cookie")
            }

            let config = URLSessionConfiguration.default
            config.httpCookieStorage = apiClient.cookieStorage
            config.httpShouldSetCookies = true
            config.httpCookieAcceptPolicy = .always
            config.timeoutIntervalForRequest = 60
            config.timeoutIntervalForResource = 3600

            let urlSession = URLSession(configuration: config)
            let wsTask = urlSession.webSocketTask(with: req)
            self.session = urlSession
            self.task = wsTask
            wsTask.resume()

            Task { @MainActor in onState?(.open) }

            receiveTask = Task { [weak self] in
                guard let self else { return }
                while !Task.isCancelled {
                    do {
                        let message = try await wsTask.receive()
                        switch message {
                        case .string(let text):
                            await self.onText?(text)
                        case .data(let data):
                            if let text = String(data: data, encoding: .utf8) {
                                await self.onText?(text)
                            }
                        @unknown default:
                            break
                        }
                    } catch {
                        if !Task.isCancelled {
                            let reason = wsTask.closeReason.flatMap { String(data: $0, encoding: .utf8) }
                                ?? error.localizedDescription
                            await self.onState?(.closed(reason))
                        }
                        break
                    }
                }
            }
        } catch {
            Task { @MainActor in onState?(.closed(error.localizedDescription)) }
        }
    }

    func sendText(_ text: String) {
        task?.send(.string(text)) { _ in }
    }

    func sendJSON(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return }
        sendText(text)
    }

    func disconnect(reason: String? = nil, silent: Bool = false) {
        receiveTask?.cancel()
        receiveTask = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        if !silent {
            Task { @MainActor in onState?(.closed(reason)) }
        }
    }
}
