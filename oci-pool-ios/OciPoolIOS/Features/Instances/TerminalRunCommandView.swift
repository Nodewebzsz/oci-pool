import SwiftUI

/// 06 · SSH 终端与免 SSH 远程命令页（真实 WebSocket `/ws/ssh` PTY + `/api/oci/run-command/*` 历史与执行）
struct TerminalRunCommandView: View {
    enum Mode: String, CaseIterable, Hashable {
        case ssh = "SSH 交互终端"
        case runCommand = "免 SSH 远程命令"
    }

    let instance: InstanceItem
    let session: AppSession
    let palette: AppPalette

    @State private var mode: Mode

    init(instance: InstanceItem, session: AppSession, palette: AppPalette, initialMode: Mode = .ssh) {
        self.instance = instance
        self.session = session
        self.palette = palette
        _mode = State(initialValue: initialMode)
    }
    @State private var commandInput: String = ""
    @State private var terminalBuffer = TerminalStreamBuffer()
    @State private var sshConfig = InstanceSSHConfig()
    @State private var sshConnected: Bool = false
    @State private var sshStatusText: String = "未连接"
    @State private var showSSHConfigSheet: Bool = false
    @State private var executions: [RunCommandExecutionItem] = []
    @State private var isExecutingRunCmd: Bool = false
    @State private var wsClient = OciWebSocketClient()

    private let quickCommands: [(label: String, cmd: String)] = [
        ("uptime & free", "uptime && free -h"),
        ("df -h", "df -h /"),
        ("ss 端口", "ss -tulnp | head -n 8"),
        ("journalctl", "journalctl -u oracle-cloud-agent -n 5")
    ]

    private let auxKeys = ["ESC", "TAB", "CTRL", "|", "/", "↑", "↓", "清屏"]

    var body: some View {
        VStack(spacing: 10) {
            // 模式切换
            OciSegmentedControl(
                items: Mode.allCases,
                selection: $mode,
                title: { $0.rawValue },
                icon: { $0 == .ssh ? "terminal" : "chevron.left.forwardslash.chevron.right" },
                palette: palette
            )
            .padding(.horizontal, 16)
            .padding(.top, 8)

            // 快捷命令胶囊条
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    if mode == .ssh {
                        Button {
                            if sshConnected {
                                disconnectSSH()
                            } else if !sshConfig.password.isEmpty {
                                connectSSH()
                            } else {
                                showSSHConfigSheet = true
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: sshConnected ? "bolt.slash" : "bolt.horizontal.fill")
                                    .font(.system(size: 11))
                                Text(L(sshConnected ? "断开" : "SSH 连接"))
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .foregroundStyle(palette.onAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(sshConnected ? palette.danger : palette.teal)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(quickCommands, id: \.label) { item in
                        Button {
                            dispatchCommand(item.cmd)
                        } label: {
                            Text(L(item.label))
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(item.label == "uptime & free" ? palette.accent : palette.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(item.label == "uptime & free" ? palette.accentSoft : palette.card)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(item.label == "uptime & free" ? palette.accentBorder : palette.border, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }

            // 深色终端主窗口
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    HStack(spacing: 5) {
                        Circle().fill(Color(hex: "ef5b5b")).frame(width: 9, height: 9)
                        Circle().fill(Color(hex: "f0a34b")).frame(width: 9, height: 9)
                        Circle().fill(Color(hex: "35c177")).frame(width: 9, height: 9)
                    }
                    Text(L(terminalBuffer.windowTitle.isEmpty
                         ? "\(sshConfig.username.isEmpty ? "root" : sshConfig.username)@\(instance.displayName): ~"
                         : terminalBuffer.windowTitle))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.terminalMuted)
                        .lineLimit(1)
                    Spacer()
                    Text(L(mode == .ssh ? "PTY 80×24" : "RunCommand"))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(hex: "4ae390"))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(hex: "0f291e"))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(palette.terminalHeaderBg)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(terminalBuffer.lines) { line in
                                Text(TerminalStreamBuffer.attributedString(for: line, defaultColor: palette.terminalText))
                                    .font(.system(size: 12, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                                    .id(line.id)
                            }
                        }
                        .padding(12)
                    }
                    .background(palette.terminalBg)
                    .onChange(of: terminalBuffer.lines.last?.id) { _, lastId in
                        if let lastId {
                            proxy.scrollTo(lastId, anchor: .bottom)
                        }
                    }
                    .onChange(of: terminalBuffer.lines.last?.cells.count) { _, _ in
                        if let lastId = terminalBuffer.lines.last?.id {
                            proxy.scrollTo(lastId, anchor: .bottom)
                        }
                    }
                }

                HStack {
                    Text(L(mode == .ssh ? "WebSocket /ws/ssh · \(sshConfig.host.isEmpty ? instance.publicIp : sshConfig.host):\(sshConfig.port)" : "OCI Agent 免密通道 · /api/oci/run-command"))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(palette.terminalMuted)
                        .lineLimit(1)
                    Spacer()
                    HStack(spacing: 5) {
                        Circle()
                            .fill(session.isDemoMode || sshConnected || mode == .runCommand ? Color(hex: "4ae390") : Color(hex: "f0a34b"))
                            .frame(width: 6, height: 6)
                        Text(L(mode == .ssh ? (session.isDemoMode ? "会话活跃" : sshStatusText) : (isExecutingRunCmd ? "执行中" : "就绪")))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color(hex: "4ae390"))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(palette.terminalHeaderBg)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.terminalBorder, lineWidth: 1))
            .padding(.horizontal, 16)

            // 最近 RunCommand 记录卡片
            OciCard(palette: palette, padding: 11) {
                HStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.teal)
                        .frame(width: 34, height: 34)
                        .background(palette.tealSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    if let latest = executions.first {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("最近 RunCommand: \(latest.displayName)"))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Text(L("状态 \(latest.lifecycleState) · 退出码 \(latest.exitCode.map(String.init) ?? "—")"))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L(session.isDemoMode ? "最近 RunCommand: check-agent" : "暂无 RunCommand 执行记录"))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text(L(session.isDemoMode ? "退出码 0 · 耗时 1.4s · 10 分钟前" : "切换到免 SSH 远程命令即可直接下发脚本"))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    Spacer()
                    StatusPill(text: "历史 (\(session.isDemoMode ? 6 : executions.count))", tone: .neutral, palette: palette)
                }
            }
            .padding(.horizontal, 16)

            // 移动端终端辅助键行
            HStack(spacing: 5) {
                ForEach(auxKeys, id: \.self) { key in
                    Button {
                        handleAuxKey(key)
                    } label: {
                        Text(L(key))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 31)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)

            // 底部命令输入栏
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text("$")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                    TextField(L("输入命令或粘贴脚本..."), text: $commandInput)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(palette.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.send)
                        .onSubmit {
                            let cmd = commandInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cmd.isEmpty else { return }
                            dispatchCommand(cmd)
                            commandInput = ""
                        }
                }
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.border, lineWidth: 1))

                Button {
                    let cmd = commandInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cmd.isEmpty else { return }
                    dispatchCommand(cmd)
                    commandInput = ""
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "play")
                            .font(.system(size: 12, weight: .bold))
                        Text(L("执行"))
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .background(palette.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L(instance.displayName))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("SSH 配置")) {
                    showSSHConfigSheet = true
                }
                .font(.system(size: 13, weight: .semibold))
            }
        }
        .task {
            await bootstrapTerminal()
        }
        .onDisappear {
            wsClient.disconnect(silent: true)
        }
        .sheet(isPresented: $showSSHConfigSheet) {
            NavigationStack {
                VStack(spacing: 14) {
                    OciCard(palette: palette) {
                        VStack(spacing: 10) {
                            TextField(L("主机 IP"), text: $sshConfig.host)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                            HStack {
                                TextField(L("用户名"), text: $sshConfig.username)
                                    .textFieldStyle(.roundedBorder)
                                    .textInputAutocapitalization(.never)
                                TextField(L("端口"), text: $sshConfig.port)
                                    .textFieldStyle(.roundedBorder)
                                    .keyboardType(.numberPad)
                                    .frame(width: 90)
                            }
                            SecureField(L("SSH 登录密码"), text: $sshConfig.password)
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    OciPrimaryButton(title: "保存并建立 SSH 连接", palette: palette) {
                        Task {
                            if !session.isDemoMode {
                                let svc = InstancesBackendService(baseURL: session.serverURL, client: session.apiClient)
                                _ = try? await svc.saveSSHConfig(
                                    localId: instance.id,
                                    username: sshConfig.username,
                                    port: sshConfig.port,
                                    password: sshConfig.password
                                )
                            }
                            showSSHConfigSheet = false
                            connectSSH()
                        }
                    }
                    Spacer()
                }
                .padding(16)
                .background(palette.canvas.ignoresSafeArea())
                .navigationTitle(L("SSH 连接凭据"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("关闭")) { showSSHConfigSheet = false }
                    }
                }
            }
        }
    }

    // MARK: - 真实初始化 / WS SSH / RunCommand

    private func bootstrapTerminal() async {
        sshConfig.host = instance.publicIp
        terminalBuffer.clear()
        if session.isDemoMode {
            let demoLines = [
                "Welcome to Ubuntu 24.04.1 LTS (GNU/Linux 6.8.0-1015-oracle aarch64)",
                "",
                "ubuntu@\(instance.displayName):~$ uptime && free -h",
                "09:41:12 up 42 days, 14:18, 1 user, load average: 0.14, 0.18, 0.12",
                "Mem: 23Gi total · 4.2Gi used · 18Gi avail | Swap: 2.0Gi",
                "",
                "ubuntu@\(instance.displayName):~$ systemctl is-active oracle-cloud-agent",
                "active"
            ]
            for line in demoLines { terminalBuffer.appendSystemLine(line) }
            return
        }

        terminalBuffer.appendSystemLine("▶ 正在加载 \(instance.displayName) SSH 配置与 RunCommand 历史…", fgCode: 36)
        let svc = InstancesBackendService(baseURL: session.serverURL, client: session.apiClient)
        if let cfg = try? await svc.loadSSHConfig(localId: instance.id) {
            sshConfig = cfg
            if sshConfig.host.isEmpty { sshConfig.host = instance.publicIp }
            if mode == .ssh {
                if !sshConfig.password.isEmpty {
                    connectSSH()
                } else {
                    terminalBuffer.appendSystemLine("提示：未检测到已保存 SSH 密码，请点击右上角「SSH 配置」填入或切换至「免 SSH 远程命令」。", fgCode: 33)
                }
            }
        }
        if let list = try? await svc.listRunCommandExecutions(instanceId: instance.id) {
            executions = list
        }
    }

    private func connectSSH() {
        guard !session.isDemoMode else {
            sshConnected = true
            sshStatusText = "会话活跃"
            return
        }
        let host = sshConfig.host.isEmpty ? instance.publicIp : sshConfig.host
        let port = Int(sshConfig.port) ?? 22
        let user = sshConfig.username.isEmpty ? "root" : sshConfig.username
        guard !host.isEmpty, !sshConfig.password.isEmpty else {
            showSSHConfigSheet = true
            return
        }
        sshStatusText = "连接中…"
        terminalBuffer.appendSystemLine("▶ 正在通过 /ws/ssh 连接 \(user)@\(host):\(port)…", fgCode: 36)

        wsClient.onState = { state in
            switch state {
            case .connecting:
                sshStatusText = "连接中…"
            case .open:
                wsClient.sendJSON([
                    "type": "connect",
                    "data": ["host": host, "port": port, "username": user, "password": sshConfig.password]
                ])
                sshConnected = true
                sshStatusText = "已连接"
            case .closed(let reason):
                sshConnected = false
                sshStatusText = "已断开"
                if let reason, !reason.isEmpty {
                    terminalBuffer.appendSystemLine("[断开] \(reason)", fgCode: 33)
                }
            case .idle:
                break
            }
        }
        wsClient.onText = { text in
            if let obj = JSONParse.object(Data(text.utf8)),
               let payload = JSONParse.nonEmptyString(obj["data"] ?? obj["message"]) {
                appendTerminalChunk(payload)
            } else {
                appendTerminalChunk(text)
            }
        }
        wsClient.connect(baseURL: session.serverURL, path: "/ws/ssh", apiClient: session.apiClient)
    }

    private func disconnectSSH() {
        wsClient.disconnect(reason: "用户主动断开")
        sshConnected = false
        sshStatusText = "已断开"
    }

    private func dispatchCommand(_ cmd: String) {
        if session.isDemoMode {
            terminalBuffer.appendSystemLine("ubuntu@\(instance.displayName):~$ \(cmd)", fgCode: 32)
            terminalBuffer.appendSystemLine("[ok] command dispatched via \(mode == .ssh ? "WSS PTY" : "OCI RunCommand")", fgCode: 36)
            session.toast.show("已执行：\(cmd)")
            return
        }

        if mode == .ssh {
            guard sshConnected else {
                showSSHConfigSheet = true
                session.toast.show("请先建立 SSH 连接", isError: true)
                return
            }
            wsClient.sendJSON(["type": "input", "data": cmd + "\n"])
        } else {
            Task {
                isExecutingRunCmd = true
                defer { isExecutingRunCmd = false }
                let svc = InstancesBackendService(baseURL: session.serverURL, client: session.apiClient)
                terminalBuffer.appendSystemLine("▶ [RunCommand] \(cmd)", fgCode: 36)
                do {
                    let cmdId = try await svc.executeRunCommand(
                        instanceId: instance.id,
                        displayName: String(cmd.prefix(32)),
                        scriptText: cmd
                    )
                    terminalBuffer.appendSystemLine("[ok] 命令已下发，commandId=\(cmdId)，正在轮询输出…", fgCode: 32)
                    for _ in 0..<15 {
                        try? await Task.sleep(for: .seconds(2))
                        if let detail = try? await svc.getRunCommandExecution(instanceId: instance.id, commandId: cmdId) {
                            if !detail.isRunning {
                                if !detail.outputText.isEmpty {
                                    appendTerminalChunk(detail.outputText + "\n")
                                }
                                terminalBuffer.appendSystemLine("[ok] 状态=\(detail.lifecycleState) 退出码=\(detail.exitCode.map(String.init) ?? "0")", fgCode: 32)
                                break
                            }
                        }
                    }
                    if let list = try? await svc.listRunCommandExecutions(instanceId: instance.id) {
                        executions = list
                    }
                } catch {
                    terminalBuffer.appendSystemLine("[error] \(error.localizedDescription)", fgCode: 31)
                    session.toast.show(error.localizedDescription, isError: true)
                }
            }
        }
    }

    private func handleAuxKey(_ key: String) {
        if key == "清屏" {
            terminalBuffer.clear()
            return
        }
        guard !session.isDemoMode, mode == .ssh, sshConnected else {
            session.toast.show("已发送控制键：\(key)")
            return
        }
        let map: [String: String] = [
            "ESC": "\u{001B}",
            "TAB": "\t",
            "CTRL": "\u{0003}",
            "|": "|",
            "/": "/",
            "↑": "\u{001B}[A",
            "↓": "\u{001B}[B"
        ]
        if let seq = map[key] {
            wsClient.sendJSON(["type": "input", "data": seq])
        }
    }

    private func appendTerminalChunk(_ chunk: String) {
        terminalBuffer.feed(chunk)
    }
}
