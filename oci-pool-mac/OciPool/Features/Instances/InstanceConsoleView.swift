import SwiftUI
import AppKit
import WebKit

// MARK: - ViewModel

@MainActor
final class InstanceConsoleViewModel: ObservableObject {
    let item: InstanceItem
    private let session: AppSession
    private let ws = NativeWSClient()
    private var heartbeatTimer: Timer?
    private var connectionAttempt = 0
    /// 合并高频 SSH 日志，避免主线程被 @Published 刷爆导致按钮假死
    private var pendingLogLines: [String] = []
    private var logFlushScheduled = false

    @Published var statusText = "未连接"
    @Published var isConnected = false
    @Published var isConnecting = false
    @Published var logLines: [String] = []
    @Published var connectionCommand = ""
    // Kept in memory and passed to the same-origin WebView after its page loads.
    @Published var vncPath: String?
    private(set) var canvasAttempt = 0
    @Published var canvasConnected = false
    @Published var canRetryDisplay = false
    @Published var needsSignIn = false
    var canvasPageURL: URL? {
        try? APIClient.shared.makeURL(session.serverURL, path: "/modern-ui/vnc-canvas.html")
    }
    @Published var errorText: String?
    @Published var canvasStatus: String = ""
    /// websockify 缺失/启动失败时展示一键安装
    @Published var needsWebsockifyInstall = false
    @Published var isInstallingWebsockify = false

    init(item: InstanceItem, session: AppSession = .shared) {
        self.item = item
        self.session = session
        wireWS()
    }

    private func wireWS() {
        ws.onState = { [weak self] state in
            guard let self = self else { return }
            // NativeWSClient 已 hop 到主线程；直接更新，避免 Task 并发捕获编译问题
            switch state {
            case .connecting:
                self.isConnecting = true
                self.statusText = "WebSocket 连接中…"
            case .closed(let reason):
                self.stopHeartbeat()
                let wasActive = self.isConnected || self.isConnecting
                self.isConnected = false
                self.isConnecting = false
                self.clearDisplay()
                guard wasActive, reason != nil else { return }
                if reason == "session_expired" {
                    self.requireSignIn()
                } else {
                    self.statusText = L("控制通道已断开，请重试。", en: "The console connection closed. Try again.")
                    self.errorText = self.statusText
                    self.checkLoginAfterDisconnect()
                }
            default:
                break
            }
        }
        ws.onText = { [weak self] text in
            self?.handleWSMessage(text)
        }
    }

    func connect() {
        guard !item.id.isEmpty else {
            errorText = "实例 ID 无效"
            return
        }
        let tenantId = item.tenantIdStr.isEmpty ? "\(item.tenantId)" : item.tenantIdStr
        guard !tenantId.isEmpty, tenantId != "0" else {
            errorText = "缺少租户 ID"
            return
        }
        connectionAttempt += 1
        let attempt = connectionAttempt
        errorText = nil
        needsSignIn = false
        needsWebsockifyInstall = false
        clearDisplay()
        isConnecting = true
        statusText = "正在创建控制台连接…"
        appendLog("▶ 创建 VNC 控制台连接…")

        do {
            let url = try NativeWSURL.make(baseHTTP: session.serverURL, path: "/ws/console")
            ws.connect(url: url)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self = self, self.connectionAttempt == attempt, self.isConnecting else { return }
                self.ws.sendJSON([
                    "type": "create_connection",
                    "data": [
                        "instanceId": self.item.id,
                        "tenantId": tenantId,
                        "displayName": self.item.publicIps.isEmpty ? self.item.displayName : self.item.publicIps,
                        "connectionType": "vnc"
                    ]
                ])
                self.startHeartbeat()
            }
        } catch {
            isConnecting = false
            errorText = error.localizedDescription
            statusText = "连接失败"
        }
    }

    func disconnect() {
        connectionAttempt += 1
        stopHeartbeat()
        if isConnected || isConnecting {
            ws.sendJSON(["type": "disconnect"])
        }
        ws.disconnect(reason: nil)
        isConnected = false
        isConnecting = false
        statusText = "已断开"
        clearDisplay()
        appendLog("■ 已断开控制台")
    }

    func retryDisplay() {
        guard canRetryDisplay, isConnected else { return }
        clearDisplay()
        errorText = nil
        isConnecting = true
        statusText = L("正在连接 VNC 画面…", en: "Connecting to the VNC display…")
        ws.sendJSON(["type": "refresh_vnc"])
    }

    func signInAgain() {
        session.forceLogout()
    }

    private func checkLoginAfterDisconnect() {
        let attempt = connectionAttempt
        let baseURL = session.serverURL
        Task { [weak self] in
            let result = await APIClient.shared.validateSessionDetailed(baseURL: baseURL)
            guard let self = self, self.connectionAttempt == attempt, self.session.serverURL == baseURL else { return }
            if result == .unauthorized { self.requireSignIn() }
        }
    }

    private func requireSignIn() {
        needsSignIn = true
        statusText = L("登录已过期，请重新登录。", en: "Your session has expired. Sign in again.")
        errorText = statusText
    }

    private func clearDisplay() {
        vncPath = nil
        canvasConnected = false
        canvasStatus = ""
        canRetryDisplay = false
    }

    func reboot() {
        guard AppAlert.confirm(title: "重新引导", message: "将对 \(item.displayName) 执行重引导（heavy restart）？") else { return }
        Task {
            do {
                let client = APIClient.shared
                let url = try client.makeURL(session.serverURL, path: "/oci/console/heavyNewRestart")
                let raw = try await client.postJSON(url, body: [
                    "instanceId": item.instanceId.isEmpty ? item.id : item.instanceId,
                    "tenantId": item.tenantIdStr.isEmpty ? "\(item.tenantId)" : item.tenantIdStr
                ])
                let r = InstanceJSON.successMessage(raw, fallback: "重引导请求已发送")
                if r.ok {
                    ToastCenter.shared.success(r.message)
                    appendLog("✅ \(r.message)")
                } else {
                    ToastCenter.shared.error(r.message)
                }
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func copyCommand() {
        let c = connectionCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.isEmpty else {
            ToastCenter.shared.error("暂无连接命令")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(c, forType: .string)
        ToastCenter.shared.success("连接命令已复制")
    }

    /// 一键安装 websockify（oci-pool-mac 本机优先用 Process 安装；连远程后端时走服务端 API）
    func installWebsockify() {
        guard !isInstallingWebsockify else { return }
        isInstallingWebsockify = true
        errorText = nil
        let local = AppSession.isLocalServerURL(session.serverURL)
        appendLog(local
            ? "▶ 正在本机安装 websockify（Mac 本地 pip/brew，约 1–2 分钟）…"
            : "▶ 正在通过服务端安装 websockify…")
        Task {
            let result: (ok: Bool, message: String, log: String, binary: String)
            if local {
                result = await Self.installWebsockifyOnMac()
            } else {
                result = await installWebsockifyViaBackend()
            }
            for line in result.log.split(separator: "\n", omittingEmptySubsequences: false) {
                let s = String(line)
                if !s.isEmpty { appendLog("   \(s)") }
            }
            if result.ok {
                needsWebsockifyInstall = false
                let msg = result.message.isEmpty ? "websockify 安装成功" : result.message
                ToastCenter.shared.success(msg)
                appendLog("✅ \(msg)" + (result.binary.isEmpty ? "" : " (\(result.binary))"))
                appendLog("   请重新「创建 VNC 连接」以加载画面")
                if isConnected || isConnecting {
                    disconnect()
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    connect()
                }
            } else {
                needsWebsockifyInstall = true
                let err = result.message.isEmpty ? "websockify 安装失败" : result.message
                errorText = err
                ToastCenter.shared.error(err)
                appendLog("❌ \(err)")
            }
            isInstallingWebsockify = false
        }
    }

    private func installWebsockifyViaBackend() async -> (ok: Bool, message: String, log: String, binary: String) {
        do {
            let client = APIClient.shared
            let url = try client.makeURL(session.serverURL, path: "/oci/console/websockify/install")
            let raw = try await client.postJSON(url, body: [:], longTimeout: true)
            let obj = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] ?? [:]
            let ok = (obj["success"] as? Bool) == true || (obj["installed"] as? Bool) == true
            return (
                ok,
                InstanceJSON.string(obj["message"]),
                InstanceJSON.string(obj["log"]),
                InstanceJSON.string(obj["binary"])
            )
        } catch {
            return (false, error.localizedDescription, "", "")
        }
    }

    /// Mac 本机安装：用登录 shell 的 PATH，避免 App 沙盒/精简 PATH 找不到 pip
    private nonisolated static func installWebsockifyOnMac() async -> (ok: Bool, message: String, log: String, binary: String) {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                // 已装则直接成功
                if let bin = Self.resolveWebsockifyOnMac() {
                    cont.resume(returning: (true, "websockify 已安装", "", bin))
                    return
                }

                let scripts: [(label: String, cmd: String)] = [
                    ("python3 -m pip install --user websockify",
                     "python3 -m pip install --user websockify"),
                    ("pip3 install --user websockify",
                     "pip3 install --user websockify"),
                    ("brew install websockify",
                     "command -v brew >/dev/null 2>&1 && brew install websockify")
                ]
                var logBuf = ""
                for item in scripts {
                    logBuf += "▶ \(item.label)\n"
                    let (code, out) = Self.runMacShell(item.cmd, timeoutSec: 180)
                    if !out.isEmpty {
                        logBuf += out
                        if !out.hasSuffix("\n") { logBuf += "\n" }
                    }
                    logBuf += "  exit=\(code)\n"
                    if let bin = Self.resolveWebsockifyOnMac() {
                        cont.resume(returning: (true, "websockify 安装成功", Self.trimInstallLog(logBuf), bin))
                        return
                    }
                }
                cont.resume(returning: (
                    false,
                    "本机安装失败。请确认已装 Python3/pip，或终端执行: pip3 install --user websockify",
                    Self.trimInstallLog(logBuf),
                    ""
                ))
            }
        }
    }

    private nonisolated static func resolveWebsockifyOnMac() -> String? {
        let home = NSHomeDirectory()
        let candidates = [
            "websockify",
            "/opt/homebrew/bin/websockify",
            "/usr/local/bin/websockify",
            "\(home)/.local/bin/websockify"
        ]
        for c in candidates {
            if c.hasPrefix("/") {
                if FileManager.default.isExecutableFile(atPath: c) { return c }
            } else {
                let (code, out) = runMacShell("command -v \(c)", timeoutSec: 5)
                let path = out.trimmingCharacters(in: .whitespacesAndNewlines)
                if code == 0, !path.isEmpty { return path }
            }
        }
        // python -m
        let (c3, _) = runMacShell("python3 -c 'import websockify'", timeoutSec: 8)
        if c3 == 0 { return "python3 -m websockify" }
        // 扫描 ~/Library/Python/*/bin/websockify
        let pyRoot = (home as NSString).appendingPathComponent("Library/Python")
        if let vers = try? FileManager.default.contentsOfDirectory(atPath: pyRoot) {
            for v in vers {
                let p = (pyRoot as NSString).appendingPathComponent("\(v)/bin/websockify")
                if FileManager.default.isExecutableFile(atPath: p) { return p }
            }
        }
        return nil
    }

    /// 使用 zsh 登录 shell，继承用户终端 PATH（Homebrew / pyenv 等）
    private nonisolated static func runMacShell(_ command: String, timeoutSec: Int) -> (Int32, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-l", "-c", command]
        var env = ProcessInfo.processInfo.environment
        let pathExtra = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin"
        if let path = env["PATH"], !path.isEmpty {
            env["PATH"] = "\(pathExtra):\(path)"
        } else {
            env["PATH"] = "\(pathExtra):/usr/bin:/bin"
        }
        env["PIP_DISABLE_PIP_VERSION_CHECK"] = "1"
        env["PYTHONUNBUFFERED"] = "1"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
        } catch {
            return (-1, error.localizedDescription)
        }

        let group = DispatchGroup()
        group.enter()
        var timedOut = false
        DispatchQueue.global().async {
            proc.waitUntilExit()
            group.leave()
        }
        let wait = group.wait(timeout: .now() + .seconds(timeoutSec))
        if wait == .timedOut {
            timedOut = true
            proc.terminate()
            // 再给一点时间收尸
            _ = group.wait(timeout: .now() + 2)
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        var out = String(data: data, encoding: .utf8) ?? ""
        if timedOut {
            out += "\n(超时 \(timeoutSec)s，已终止)\n"
            return (-1, out)
        }
        return (proc.terminationStatus, out)
    }

    private nonisolated static func trimInstallLog(_ s: String) -> String {
        if s.count <= 3500 { return s }
        return String(s.suffix(3500))
    }

    private func handleWSMessage(_ text: String) {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let type = InstanceJSON.string(obj["type"])
        switch type {
        case "heartbeat":
            ws.sendJSON(["type": "heartbeat_response", "timestamp": Int(Date().timeIntervalSince1970 * 1000)])
        case "heartbeat_response", "pong":
            break
        case "error":
            let code = InstanceJSON.string(obj["code"])
            let message = InstanceJSON.string(obj["message"])
            clearDisplay()
            isConnecting = false
            isConnected = false
            switch code {
            case "websockify_unavailable":
                needsWebsockifyInstall = true
                statusText = L("VNC 代理启动失败，请检查安装后重试。", en: "The VNC proxy could not start. Check the installation and retry.")
            case "vnc_unavailable":
                statusText = L("VNC 会话不可用，请重新建立连接。", en: "The VNC session is unavailable. Start a new connection.")
            default:
                statusText = message.isEmpty ? L("控制台错误") : message
            }
            errorText = statusText
            appendLog(statusText)
            stopHeartbeat()
            ws.disconnect(reason: nil)
        case "vnc_ready":
            let vncUrl = InstanceJSON.string(obj["vncUrl"])
            guard vncUrl.range(of: #"^/ws/vnc\?ticket=[A-Za-z0-9_-]{43}$"#, options: .regularExpression) != nil,
                  canvasPageURL != nil else {
                isConnected = false
                isConnecting = false
                statusText = L("服务端未提供安全的 VNC 地址，请升级服务端。", en: "Update the server to enable secure VNC connections.")
                errorText = statusText
                stopHeartbeat()
                ws.disconnect(reason: nil)
                return
            }
            if let command = obj["command"] as? String { connectionCommand = command }
            needsWebsockifyInstall = false
            isConnected = true
            isConnecting = true
            canvasAttempt += 1
            vncPath = vncUrl
            statusText = L("正在连接 VNC 画面…", en: "Connecting to the VNC display…")
        case "output":
            if let line = obj["data"] as? String { appendLog(line) }
        default:
            break
        }
    }

    private func startHeartbeat() {
        stopHeartbeat()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.ws.sendJSON(["type": "ping", "timestamp": Int(Date().timeIntervalSince1970 * 1000)])
            }
        }
    }

    private func stopHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
    }

    private func appendLog(_ s: String) {
        let line = s.trimmingCharacters(in: CharacterSet.newlines)
        guard !line.isEmpty else { return }
        pendingLogLines.append(line)
        scheduleLogFlush()
    }

    private func scheduleLogFlush() {
        guard !logFlushScheduled else { return }
        logFlushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self = self else { return }
            self.logFlushScheduled = false
            guard !self.pendingLogLines.isEmpty else { return }
            var next = self.logLines
            next.append(contentsOf: self.pendingLogLines)
            self.pendingLogLines.removeAll(keepingCapacity: true)
            if next.count > 400 {
                next.removeFirst(next.count - 400)
            }
            self.logLines = next
        }
    }

    func onCanvasMessage(_ event: NoVNCCanvas.Event) {
        guard vncPath != nil else { return }
        switch event {
        case .connecting:
            canvasStatus = L("正在连接 VNC 画面…", en: "Connecting to the VNC display…")
        case .connected:
            isConnecting = false
            canvasConnected = true
            canvasStatus = L("VNC 画面已连接", en: "VNC display connected")
            statusText = canvasStatus
            appendLog(canvasStatus)
        case .disconnected, .loadFailed:
            isConnecting = false
            clearDisplay()
            canRetryDisplay = true
            statusText = L("VNC 画面未连接，请重试。", en: "The VNC display disconnected. Try again.")
            errorText = statusText
        }
    }

    func teardown() {
        pendingLogLines.removeAll()
        logFlushScheduled = false
        disconnect()
    }
}

// MARK: - VNC canvas

struct NoVNCCanvas: NSViewRepresentable {
    enum Event: String {
        case connecting, connected, disconnected, loadFailed
    }

    let pageURL: URL
    let path: String
    var onMessage: (Event) -> Void

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(context.coordinator, name: "vnc")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onMessage = onMessage
        guard context.coordinator.pageURL == nil else { return }
        context.coordinator.path = path
        context.coordinator.pageURL = pageURL
        webView.load(URLRequest(url: pageURL, timeoutInterval: 15))
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.onMessage = nil
        coordinator.path = nil
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "vnc")
        webView.stopLoading()
        webView.evaluateJavaScript("window.disconnectVnc?.()")
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        var pageURL: URL?
        var path: String?
        var onMessage: ((Event) -> Void)?

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.frameInfo.request.url == pageURL,
                  let value = message.body as? String, let event = Event(rawValue: value) else { return }
            DispatchQueue.main.async { [weak self] in self?.onMessage?(event) }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.targetFrame?.isMainFrame == true && action.request.url == pageURL ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard webView.url == pageURL, let path = path else {
                onMessage?(.loadFailed)
                return
            }
            self.path = nil
            let labels = [
                "password": L("VNC 密码", en: "VNC password"),
                "connecting": L("正在连接 VNC 画面…", en: "Connecting to the VNC display…"),
            ]
            webView.callAsyncJavaScript("window.connectVnc(path, labels)", arguments: ["path": path, "labels": labels],
                                        in: nil, in: .page) { [weak self] result in
                if case .failure = result { self?.onMessage?(.loadFailed) }
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            onMessage?(.loadFailed)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onMessage?(.loadFailed)
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                     completionHandler: @escaping (String?) -> Void) {
            guard frame.isMainFrame, frame.request.url == pageURL, let window = webView.window else {
                completionHandler(nil)
                return
            }
            let alert = NSAlert()
            alert.messageText = L("VNC 密码", en: "VNC password")
            alert.addButton(withTitle: L("确认", en: "OK"))
            alert.addButton(withTitle: L("取消", en: "Cancel"))
            let password = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            alert.accessoryView = password
            alert.window.initialFirstResponder = password
            alert.beginSheetModal(for: window) { response in
                completionHandler(response == .alertFirstButtonReturn ? password.stringValue : nil)
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            onMessage?(.loadFailed)
        }
    }
}

// MARK: - Full page view

struct InstanceConsoleView: View {
    let item: InstanceItem
    var onBack: (() -> Void)?
    @EnvironmentObject private var appearance: AppearanceController
    @EnvironmentObject private var session: AppSession
    @StateObject private var model: InstanceConsoleViewModel

    init(item: InstanceItem, onBack: (() -> Void)? = nil) {
        self.item = item
        self.onBack = onBack
        _model = StateObject(wrappedValue: InstanceConsoleViewModel(item: item))
    }

    private var dark: Bool { appearance.isDarkEffective }

    var body: some View {
        VStack(spacing: 0) {
            header
                .zIndex(2)
            toolbar
                .zIndex(2)
            HStack(spacing: 0) {
                ZStack {
                    Color.black
                    if let path = model.vncPath, let pageURL = model.canvasPageURL {
                        NoVNCCanvas(pageURL: pageURL, path: path, onMessage: model.onCanvasMessage)
                            .id(model.canvasAttempt)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "tv")
                                .font(.system(size: 28, weight: .light))
                                .foregroundColor(Color.white.opacity(0.35))
                            Text(L(canvasPlaceholderText))
                                .font(.system(size: 13))
                                .foregroundColor(Color.white.opacity(0.55))
                            if model.isConnecting {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                    .scaleEffect(0.8)
                                    .padding(.top, 4)
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                logPanel
                    .frame(width: 300)
            }
            .zIndex(0)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(AppTheme.pageBg(dark))
        .onAppear {
            // 进页即清所有窗内菜单浮层，防止残留 catcher/panel 挡死整窗
            FloatingMenuDismiss.all()
        }
        .onDisappear { model.teardown() }
    }

    private var canvasPlaceholderText: String {
        if model.isConnecting { return "正在建立控制通道…" }
        if model.errorText != nil { return model.statusText }
        return "点击「创建 VNC 连接」开始"
    }

    private var header: some View {
        HStack(spacing: 10) {
            if onBack != nil {
                AppButton(title: "返回", systemImage: "chevron.left", kind: .secondary) {
                    model.teardown()
                    onBack?()
                }
            }
            Image(systemName: "tv")
                .foregroundColor(AppTheme.sidebarActive)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("控制台 — \(item.displayName.isEmpty ? "实例" : item.displayName)"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(dark ? Color.white.opacity(0.92) : Color.primary)
                Text(L(model.statusText))
                    .font(.system(size: 11))
                    .foregroundColor(
                        model.canvasConnected
                            ? AppTheme.sidebarActive
                            : AppTheme.sidebarText(dark)
                    )
            }
            Spacer()
            if !model.canvasStatus.isEmpty {
                StatusBadge(
                    text: model.canvasStatus,
                    tone: model.canvasConnected ? .success : .info
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(AppTheme.sidebarBg(dark))
        .overlay(
            Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark).opacity(0.55)),
            alignment: .bottom
        )
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Text(L("公网 IP：\(item.publicIps.isEmpty ? "—" : item.publicIps)"))
                .font(.system(size: 12))
                .foregroundColor(AppTheme.sidebarText(dark))
            Spacer()
            if model.needsWebsockifyInstall || model.isInstallingWebsockify {
                AppButton(
                    title: model.isInstallingWebsockify ? "安装中…" : "安装 websockify",
                    systemImage: "arrow.down.circle",
                    kind: .secondary,
                    isLoading: model.isInstallingWebsockify
                ) {
                    model.installWebsockify()
                }
                .disabled(model.isInstallingWebsockify)
            }
            if !model.connectionCommand.isEmpty {
                AppButton(title: "复制命令", systemImage: "doc.on.doc", kind: .secondary) {
                    model.copyCommand()
                }
            }
            AppButton(title: "重引导", systemImage: "arrow.clockwise", kind: .secondary) {
                model.reboot()
            }
            if model.needsSignIn {
                AppButton(title: L("重新登录", en: "Sign in again"), kind: .primary) { model.signInAgain() }
            } else if model.isConnected || model.isConnecting {
                if model.canRetryDisplay {
                    AppButton(title: L("重试", en: "Retry"), kind: .primary) { model.retryDisplay() }
                }
                AppButton(title: "断开", kind: .danger) { model.disconnect() }
            } else {
                AppButton(
                    title: "创建 VNC 连接",
                    systemImage: "plus",
                    kind: .primary,
                    isLoading: model.isConnecting
                ) { model.connect() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.sidebarBg(dark).opacity(0.65))
    }

    private var logPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("连接日志"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(AppTheme.sidebarText(dark))
                .padding(10)
            Divider().opacity(0.5)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if let err = model.errorText, !err.isEmpty {
                        Text(L(err))
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(Array(model.logLines.enumerated()), id: \.offset) { _, line in
                        Text(L(line))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(dark ? Color.white.opacity(0.85) : Color.primary.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(10)
            }
        }
        .background(AppTheme.sidebarBg(dark))
        .overlay(
            Rectangle().frame(width: 1).foregroundColor(AppTheme.border(dark).opacity(0.55)),
            alignment: .leading
        )
    }
}
