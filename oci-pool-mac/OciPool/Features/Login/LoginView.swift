import SwiftUI
import AppKit

/// Full Web-parity login page (`login_user.ftl` auth-shell + aurora).
struct LoginView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var backend: BackendController
    @EnvironmentObject private var appearance: AppearanceController
    @Environment(\.colorScheme) private var colorScheme

    @StateObject private var model = LoginFormModel()
    @State private var countdownTask: Task<Void, Never>?
    @State private var resetCountdownTask: Task<Void, Never>?

    private var dark: Bool { appearance.isDarkEffective || colorScheme == .dark }

    var body: some View {
        ZStack {
            // Web 布局：全屏满铺，左 hero 55% / 右表单 45%（无玻璃壳）
            LoginPalette.bg(dark)
                .ignoresSafeArea()

            GeometryReader { geo in
                HStack(spacing: 0) {
                    LoginHeroView(
                        dark: dark,
                        crying: model.cryHero,
                        shyMode: model.passwordFocused,
                        locale: model.locale
                    )
                    .frame(width: geo.size.width * 0.55)
                    .contentShape(Rectangle())
                    // 点击空白处结束编辑（子控件/按钮优先消费各自的点击）
                    .onTapGesture { dismissLoginFocus() }

                    Rectangle()
                        .fill(LoginPalette.line(dark))
                        .frame(width: 1)

                    LoginRightPanel(
                        model: model,
                        dark: dark,
                        backend: backend,
                        onLogin: { Task { await doLogin() } },
                        onRegister: { Task { await doRegister() } },
                        onSendCode: { Task { await doSendCode() } },
                        onOAuth: { provider in Task { await doOAuth(provider) } },
                        onServerCommit: { applyServerAndLoadMeta() },
                        onDeploymentMode: { mode in Task { await switchDeploymentMode(mode) } },
                        onForgotPassword: { model.openForgotPassword() },
                        onLocale: { loc in
                            AppI18n.shared.setLocale(loc)
                        }
                    )
                    .frame(width: geo.size.width * 0.45)
                    .contentShape(Rectangle())
                    .onTapGesture { dismissLoginFocus() }
                }
            }

            if model.showForgotPassword {
                LoginForgotPasswordSheet(
                    model: model,
                    dark: dark,
                    onClose: { model.closeForgotPassword() },
                    onSendCode: { Task { await doResetSendCode() } },
                    onNext: { Task { await doResetNext() } },
                    onBack: {
                        if model.resetStep > 1 {
                            model.resetStep -= 1
                            model.resetMessage = nil
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(20)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.18), value: model.showForgotPassword)
        .onAppear {
            model.deploymentMode = session.deploymentMode
            model.serverURL = session.serverURL
            model.hasPersistedChoice = session.hasChosenDeploymentMode
            model.rememberMe = session.rememberMePreference
            if !session.username.isEmpty { model.username = session.username }
            if let notice = session.restoreNotice, !notice.isEmpty {
                model.infoText = notice
            }
            model.locale = AppI18n.shared.locale
            // First install: wait for explicit pick.
            // Already chosen before: restore last mode and start/connect automatically.
            if session.hasChosenDeploymentMode {
                Task { await applyRememberedDeployment() }
            } else {
                model.modeActivated = false
            }
        }
        .onReceive(backend.$state) { state in
            if case .ready = state, model.modeActivated, model.deploymentMode == .local {
                Task { await loadMeta(force: false) }
            }
        }
        .onReceive(session.$restoreNotice) { notice in
            if let notice = notice, !notice.isEmpty {
                model.infoText = notice
            }
        }
        .onDisappear {
            countdownTask?.cancel()
            resetCountdownTask?.cancel()
        }
    }

    // MARK: - Meta

    /// 点击登录页空白处：结束编辑（用户名/密码/6 格验证码统一失焦）。
    private func dismissLoginFocus() {
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    private func loadMeta(force: Bool, preserveRestoreNotice: Bool = false) async {
        let activated = await MainActor.run { model.modeActivated }
        guard activated else { return }

        let mode = await MainActor.run { model.deploymentMode }
        let raw = await MainActor.run { model.serverURL }
        await MainActor.run {
            session.serverURL = raw
            model.serverURL = session.serverURL
        }
        let target = session.serverURL

        if mode == .local, !backend.isReadyForLogin {
            return
        }
        // Remote with empty/placeholder host — wait for user to Connect.
        if mode == .remote {
            let host = URL(string: target)?.host ?? ""
            if host.isEmpty { return }
        }

        let skip = await MainActor.run { () -> Bool in
            !force && model.metaLoadedURL == target && !model.isLoadingMeta
        }
        if skip { return }

        await MainActor.run {
            withAnimation(.easeInOut(duration: 0.12)) {
                model.isLoadingMeta = true
                model.metaError = nil
                model.infoText = preserveRestoreNotice ? session.restoreNotice : nil
                model.errorText = nil
            }
        }

        do {
            async let metaTask = session.fetchLoginPageMeta()
            async let factorsTask = session.fetchLoginFactors()
            let (meta, factors) = try await (metaTask, factorsTask)

            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.15)) {
                    model.allowRegister = meta.allowRegister
                    model.githubEnabled = meta.githubEnabled
                    model.googleEnabled = meta.googleEnabled
                    model.messageEnabled = factors.messageEnabled
                    model.mfaEnabled = factors.mfaEnabled
                    if factors.messageEnabled && !factors.mfaEnabled {
                        model.verifyMethod = .message
                    } else if factors.mfaEnabled && !factors.messageEnabled {
                        model.verifyMethod = .mfa
                    }
                    model.metaLoadedURL = target
                    model.isLoadingMeta = false
                    if model.isRemoteServer {
                        model.infoText = preserveRestoreNotice ? session.restoreNotice : nil
                    }
                }
            }
        } catch {
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.15)) {
                    model.isLoadingMeta = false
                    model.metaLoadedURL = nil
                    model.metaError = error.localizedDescription
                    model.allowRegister = false
                    model.githubEnabled = false
                    model.googleEnabled = false
                    model.messageEnabled = false
                    model.mfaEnabled = false
                    if model.isRemoteServer {
                        model.errorText = (model.locale == .enUS ? "Cannot reach server: " : "无法连接远程服务器：")
                            + error.localizedDescription
                    }
                }
            }
        }
    }

    /// Restore last user-chosen mode (skip pick screen).
    @MainActor
    private func applyRememberedDeployment() async {
        let mode = session.deploymentMode
        withAnimation(.easeInOut(duration: 0.22)) {
            model.deploymentMode = mode
            model.modeActivated = true
            model.hasPersistedChoice = true
            model.errorText = nil
            model.infoText = session.restoreNotice
            model.metaError = nil
            model.metaLoadedURL = nil
            model.isLoadingMeta = false
            model.resetVerifyState()
        }
        // Align URL only; do not re-write "chosen" flag.
        session.setDeploymentMode(mode, userChosen: false)
        model.serverURL = session.serverURL

        if mode == .remote {
            // No local Java; load meta if remote URL already known.
            await loadMeta(force: false, preserveRestoreNotice: true)
        } else {
            _ = await backend.ensureStartedAndWait()
            await loadMeta(force: true, preserveRestoreNotice: true)
        }
    }

    /// User taps a mode — persist choice and start local Java or enable remote form.
    @MainActor
    private func switchDeploymentMode(_ mode: DeploymentMode) async {
        // Ignore only if already active same mode (re-tap after restore / pick).
        if model.modeActivated, model.deploymentMode == mode { return }

        withAnimation(.easeInOut(duration: 0.22)) {
            model.deploymentMode = mode
            model.modeActivated = true
            model.hasPersistedChoice = true
            model.errorText = nil
            model.infoText = session.restoreNotice
            model.metaError = nil
            model.metaLoadedURL = nil
            model.allowRegister = false
            model.githubEnabled = false
            model.googleEnabled = false
            model.messageEnabled = false
            model.mfaEnabled = false
            model.resetVerifyState()
            model.isLoadingMeta = false
        }

        session.setDeploymentMode(mode, userChosen: true)
        model.serverURL = session.serverURL

        if mode == .remote {
            // Free local Java asynchronously in background without blocking UI
            Task.detached(priority: .utility) {
                BackendController.shared.stop()
            }
            // User connects via「连接」when URL ready; auto-try if host already filled.
            await loadMeta(force: false)
        } else {
            _ = await backend.ensureStartedAndWait()
            await loadMeta(force: true)
        }
    }

    func applyServerAndLoadMeta() {
        let raw = model.serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let normalized = AppSession.normalize(raw)
        guard !normalized.isEmpty else {
            model.errorText = model.locale == .enUS
                ? "Enter a valid HTTP or HTTPS address, e.g. https://example.com or http://192.168.1.100:9856"
                : "请输入有效的 HTTP 或 HTTPS 地址，例如 https://example.com 或 http://192.168.1.100:9856"
            return
        }

        // Only the embedded backend's port switches to local mode.
        if model.deploymentMode == .remote, AppSession.isLocalServerURL(normalized) {
            model.serverURL = AppSession.localDefaultURL
            Task { await switchDeploymentMode(.local) }
            return
        }

        model.serverURL = normalized
        session.serverURL = normalized
        model.resetVerifyState()
        if model.deploymentMode == .remote {
            session.lastRemoteServerURL = normalized
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            model.errorText = nil
            model.infoText = nil
        }
        Task { await loadMeta(force: true) }
    }

    // MARK: - Login / Register

    private func doLogin() async {
        let activated = await MainActor.run { model.modeActivated }
        if !activated {
            await MainActor.run {
                model.errorText = model.locale == .enUS
                    ? "Choose deployment mode first"
                    : "请先点选部署方式"
            }
            return
        }
        let remote = await MainActor.run { model.deploymentMode == .remote }
        if !remote && !backend.isReadyForLogin {
            await MainActor.run {
                model.errorText = model.locale == .enUS
                    ? "Backend is not ready yet"
                    : "后端尚未就绪，请稍候再试"
            }
            return
        }
        if remote {
            let host = await MainActor.run { URL(string: model.serverURL)?.host ?? "" }
            if host.isEmpty {
                await MainActor.run {
                    model.errorText = model.locale == .enUS
                        ? "Enter a remote server URL first"
                        : "请先填写远程服务器地址"
                }
                return
            }
        }

        // Web-parity: the code is only shown on a dedicated verify step AFTER
        // the first login attempt asks for it. If already verifying, resubmit
        // the code instead of treating this as a fresh login.
        let verifying = await MainActor.run { model.showVerifyStep }
        if verifying {
            await submitVerification()
            return
        }

        let valid = await MainActor.run { model.validateLoginFields() }
        if !valid {
            return
        }

        await MainActor.run {
            model.errorText = nil
            model.infoText = nil
            model.isSubmitting = true
            model.cryHero = false
            session.serverURL = model.serverURL
        }

        let user = await MainActor.run {
            model.username.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        }
        let pass = await MainActor.run { model.password }
        let remember = await MainActor.run { model.rememberMe }

        do {
            try await session.login(
                username: user,
                password: pass,
                verificationCode: nil,
                mfaCode: nil,
                rememberMe: remember
            )
            await MainActor.run { model.isSubmitting = false }
        } catch {
            let msg = error.localizedDescription
            if Self.needsVerification(msg) {
                await MainActor.run {
                    model.isSubmitting = false
                    model.enterVerifyStep()
                }
                // Web VerifyView 挂载即自动发送一次消息验证码（MFA 模式无需发送）
                let shouldAutoSend = await MainActor.run { () -> Bool in
                    model.showMessageCode && model.codeCountdown == 0
                        && model.codeSentTo == nil
                        && !model.username.trimmingCharacters(in: .whitespaces).isEmpty
                }
                if shouldAutoSend {
                    await doSendCode()
                }
                return
            }
            await MainActor.run {
                model.errorText = msg
                model.isSubmitting = false
                model.cryHero = true
            }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            await MainActor.run { model.cryHero = false }
        }
    }

    /// Second login attempt from the verify step — resubmit credentials with the
    /// message/MFA code the server requested.
    @MainActor
    private func submitVerification() async {
        let valid = model.validateVerifyFields()
        if !valid { return }

        model.errorText = nil
        model.infoText = nil
        model.isSubmitting = true
        session.serverURL = model.serverURL

        let user = model.username.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        let pass = model.password
        let remember = model.rememberMe
        let vCode: String? = model.showMessageCode && !model.verificationCode.isEmpty
            ? model.verificationCode : nil
        let mCode: String? = model.showMfaCode && !model.mfaCode.isEmpty
            ? model.mfaCode : nil

        do {
            try await session.login(
                username: user,
                password: pass,
                verificationCode: vCode,
                mfaCode: mCode,
                rememberMe: remember
            )
            model.isSubmitting = false
            model.resetVerifyState()
        } catch {
            model.isSubmitting = false
            model.errorText = error.localizedDescription
        }
    }

    /// Server signals "需要验证码 / MFA" with a message on the failed login.
    private static func needsVerification(_ message: String) -> Bool {
        let m = message.lowercased()
        return m.contains("验证码") || m.contains("mfa")
    }

    private func doRegister() async {
        let valid = await MainActor.run { model.validateRegisterFields() }
        if !valid { return }

        await MainActor.run {
            model.errorText = nil
            model.isSubmitting = true
            session.serverURL = model.serverURL
        }
        let pass = await MainActor.run { model.password }
        let confirm = await MainActor.run { model.confirmPassword }
        guard pass == confirm else {
            await MainActor.run {
                model.errorText = model.locale == .enUS
                    ? "Passwords do not match"
                    : "两次输入的密码不一致"
                model.shakeConfirm += 1
                model.shakePassword += 1
                model.isSubmitting = false
            }
            return
        }
        do {
            let remember = await MainActor.run { model.rememberMe }
            try await session.registerFirstUser(
                username: model.username.trimmingCharacters(in: .whitespacesAndNewlines),
                password: pass,
                rememberMe: remember
            )
            await MainActor.run { model.isSubmitting = false }
        } catch {
            await MainActor.run {
                model.errorText = error.localizedDescription
                model.isSubmitting = false
            }
        }
    }

    private func doSendCode() async {
        let user = await MainActor.run {
            model.username.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !user.isEmpty else {
            await MainActor.run {
                model.shakeUsername += 1
                model.errorText = model.locale == .enUS ? "Enter username first" : "请先输入用户名"
            }
            return
        }
        await MainActor.run {
            model.isSendingCode = true
            model.errorText = nil
            model.infoText = nil
            session.serverURL = model.serverURL
        }
        do {
            try await session.sendLoginCode(username: user)
            await MainActor.run {
                model.isSendingCode = false
                model.infoText = model.locale == .enUS ? "Code sent" : "验证码已发送"
                model.codeSentTo = user
                model.codeCountdown = 60
            }
            countdownTask?.cancel()
            countdownTask = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    let next = await MainActor.run { () -> Int in
                        model.codeCountdown = max(0, model.codeCountdown - 1)
                        return model.codeCountdown
                    }
                    if next == 0 { break }
                }
            }
        } catch {
            await MainActor.run {
                model.isSendingCode = false
                model.errorText = error.localizedDescription
            }
        }
    }

    private func doOAuth(_ provider: String) async {
        await MainActor.run {
            model.errorText = nil
            session.serverURL = model.serverURL
        }
        do {
            let remember = await MainActor.run { model.rememberMe }
            let url = try await APIClient.shared.oauthLoginURL(
                baseURL: session.serverURL,
                provider: provider,
                rememberMe: remember
            )
            await MainActor.run {
                NSWorkspace.shared.open(url)
                model.infoText = model.locale == .enUS
                    ? "Opened \(provider) in browser — finish login there"
                    : "已在浏览器打开 \(provider) 登录，完成后回到客户端"
            }
        } catch {
            await MainActor.run {
                model.errorText = error.localizedDescription
            }
        }
    }

    // MARK: - Forgot password

    private func doResetSendCode() async {
        let user = await MainActor.run {
            model.resetUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !user.isEmpty else {
            await MainActor.run {
                model.resetMessage = model.locale == .enUS ? "Enter username" : "请输入用户名"
                model.resetMessageIsError = true
            }
            return
        }
        await MainActor.run {
            model.resetSendingCode = true
            model.resetMessage = nil
            session.serverURL = model.serverURL
        }
        do {
            try await APIClient.shared.sendResetCode(baseURL: session.serverURL, username: user)
            await MainActor.run {
                model.resetSendingCode = false
                model.resetMessage = model.locale == .enUS
                    ? "Code sent to your device"
                    : "验证码已发送到您的设备"
                model.resetMessageIsError = false
                model.resetCodeCountdown = 60
            }
            resetCountdownTask?.cancel()
            resetCountdownTask = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    let next = await MainActor.run { () -> Int in
                        model.resetCodeCountdown = max(0, model.resetCodeCountdown - 1)
                        return model.resetCodeCountdown
                    }
                    if next == 0 { break }
                }
            }
        } catch {
            await MainActor.run {
                model.resetSendingCode = false
                model.resetMessage = error.localizedDescription
                model.resetMessageIsError = true
            }
        }
    }

    private func doResetNext() async {
        let step = await MainActor.run { model.resetStep }
        if step == 1 {
            await verifyResetIdentity()
        } else if step == 2 {
            await executePasswordReset()
        }
    }

    private func verifyResetIdentity() async {
        let user = await MainActor.run {
            model.resetUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let code = await MainActor.run {
            model.resetCode.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !user.isEmpty else {
            await MainActor.run {
                model.resetMessage = L("请输入用户名")
                model.resetMessageIsError = true
            }
            return
        }
        guard !code.isEmpty else {
            await MainActor.run {
                model.resetMessage = L("请输入验证码")
                model.resetMessageIsError = true
            }
            return
        }
        await MainActor.run {
            model.resetBusy = true
            model.resetMessage = nil
            session.serverURL = model.serverURL
        }
        do {
            let token = try await APIClient.shared.verifyResetCode(
                baseURL: session.serverURL,
                username: user,
                verificationCode: code
            )
            await MainActor.run {
                model.resetToken = token
                model.resetStep = 2
                model.resetBusy = false
                model.resetMessage = L("身份验证成功")
                model.resetMessageIsError = false
            }
        } catch {
            await MainActor.run {
                model.resetBusy = false
                model.resetMessage = error.localizedDescription
                model.resetMessageIsError = true
            }
        }
    }

    private func executePasswordReset() async {
        let user = await MainActor.run {
            model.resetUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let token = await MainActor.run { model.resetToken }
        guard let token = token, !token.isEmpty else {
            await MainActor.run {
                model.resetMessage = L("验证已失效，请重新开始")
                model.resetMessageIsError = true
                model.resetStep = 1
            }
            return
        }
        await MainActor.run {
            model.resetBusy = true
            model.resetMessage = nil
        }
        do {
            let msg = try await APIClient.shared.resetPassword(
                baseURL: session.serverURL,
                username: user,
                resetToken: token
            )
            await MainActor.run {
                model.resetStep = 3
                model.resetBusy = false
                model.resetToken = nil
                model.resetSuccessDetail = msg
                model.resetMessage = nil
                model.username = user
            }
        } catch {
            await MainActor.run {
                model.resetBusy = false
                model.resetMessage = error.localizedDescription
                model.resetMessageIsError = true
            }
        }
    }
}

// MARK: - 30 天免登欢迎过渡页（严格对齐 Stitch 01c 桌面端终稿，完整兼容 macOS 11+）

struct SessionRestoreTransitionView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var backend: BackendController
    @EnvironmentObject private var appearance: AppearanceController
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var breathe = false
    @State private var barSlide = false

    private var dark: Bool { appearance.isDarkEffective || colorScheme == .dark }
    private var isClaude: Bool { appearance.design == .claude }
    private var accent: Color { AppTheme.brand(dark) }
    private var cyan: Color { AppTheme.cyan }

    private var bundleVersion: String {
        let raw = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? "" : "v\(raw)"
    }

    private var maskedUser: String {
        let trimmed = session.username.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "a***n" : AppSession.maskText(trimmed)
    }

    private var statusMessage: String {
        switch session.restorePhase {
        case .wakingLocalEngine:
            return L("正在唤醒本机核心引擎 · 准备恢复 30 天免登会话…")
        case .verifying:
            return L("正在校验 30 天安全免登会话 · 并行预热集群概览…")
        case .prewarming:
            return L("会话有效 · 正在并行预热集群概览数据…")
        }
    }

    private var badgeLabel: String {
        if let ms = session.restoreLatencyMs {
            return "\(ms)ms"
        }
        if session.deploymentMode == .local {
            return L("本机")
        }
        return session.serverURL.lowercased().hasPrefix("https://") ? "HTTPS" : "HTTP"
    }

    private var markBackground: Color {
        isClaude ? Color(hex: "26231f") : Color(hex: "0d1216")
    }

    private var markBorder: Color {
        isClaude ? Color(hex: "faf9f5").opacity(0.16) : accent.opacity(0.32)
    }

    private var markCloudColor: Color {
        Color(hex: isClaude ? "faf9f5" : "e6edf3")
    }

    var body: some View {
        ZStack {
            // 1. 纯净画布背景 + 柔和环境光晕
            AppTheme.pageBg(dark)
                .ignoresSafeArea()

            GeometryReader { geo in
                let maxDim = max(geo.size.width, geo.size.height)
                ZStack {
                    RadialGradient(
                        gradient: Gradient(colors: [accent.opacity(dark ? 0.15 : 0.14), Color.clear]),
                        center: UnitPoint(x: 0.20, y: 0.22),
                        startRadius: 8,
                        endRadius: maxDim * 0.42
                    )
                    RadialGradient(
                        gradient: Gradient(colors: [cyan.opacity(0.08), Color.clear]),
                        center: UnitPoint(x: 0.80, y: 0.78),
                        startRadius: 8,
                        endRadius: maxDim * 0.42
                    )
                    RadialGradient(
                        gradient: Gradient(colors: [accent.opacity(0.06), Color.clear]),
                        center: UnitPoint(x: 0.50, y: 0.48),
                        startRadius: 8,
                        endRadius: maxDim * 0.56
                    )

                    // 2. 极淡中心径向消散微网格（边缘纯净留白）
                    Path { path in
                        let step: CGFloat = 46
                        var x: CGFloat = 0
                        while x <= geo.size.width {
                            path.move(to: CGPoint(x: x, y: 0))
                            path.addLine(to: CGPoint(x: x, y: geo.size.height))
                            x += step
                        }
                        var y: CGFloat = 0
                        while y <= geo.size.height {
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: geo.size.width, y: y))
                            y += step
                        }
                    }
                    .stroke(AppTheme.textTertiary(dark).opacity(0.08), lineWidth: 1)
                    .mask(
                        RadialGradient(
                            gradient: Gradient(colors: [Color.white, Color.clear]),
                            center: UnitPoint(x: 0.50, y: 0.47),
                            startRadius: 10,
                            endRadius: min(geo.size.width, geo.size.height) * 0.54
                        )
                    )
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // 3. 垂直中轴对称主视觉
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 40, style: .continuous)
                        .stroke(accent, lineWidth: 1)
                        .frame(width: 130, height: 130)
                        .opacity(breathe ? 0.22 : 0.13)
                        .scaleEffect(breathe ? 1.03 : 1.0)

                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .stroke(accent, lineWidth: 1.25)
                        .frame(width: 110, height: 110)
                        .opacity(breathe ? 0.44 : 0.32)
                        .scaleEffect(breathe ? 1.02 : 1.0)

                    ZStack {
                        RoundedRectangle(cornerRadius: 24.4, style: .continuous)
                            .fill(markBackground)
                        RoundedRectangle(cornerRadius: 24.4, style: .continuous)
                            .stroke(markBorder, lineWidth: 1.6)
                        BrandGlyphView(size: 92, color: markCloudColor, resourceColor: accent)
                    }
                    .frame(width: 92, height: 92)
                    .shadow(
                        color: dark ? Color.black.opacity(0.52) : Color(hex: "26231f").opacity(0.14),
                        radius: dark ? 22 : 18,
                        x: 0,
                        y: 8
                    )
                }
                .frame(width: 130, height: 130)

                Text("OCI-POOL")
                    .font(.system(size: 28, weight: .bold))
                    .kerning(2.0)
                    .foregroundColor(AppTheme.navIcon(dark))
                    .padding(.top, 14)

                HStack(spacing: 0) {
                    Text(L("欢迎回来，"))
                        .foregroundColor(AppTheme.textSecondary(dark))
                    Text(maskedUser)
                        .fontWeight(.semibold)
                        .foregroundColor(AppTheme.navIcon(dark))
                    Text(L(" · 多租户 Oracle Cloud 池化管理平台"))
                        .foregroundColor(AppTheme.textSecondary(dark))
                }
                .font(.system(size: 13.5, weight: .medium))
                .lineLimit(1)
                .padding(.top, 8)

                // 200x3pt 纤细对称流光进度条
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AppTheme.border(dark))
                        .frame(width: 200, height: 3)

                    Capsule()
                        .fill(
                            LinearGradient(
                                gradient: Gradient(colors: [accent.opacity(0.82), accent]),
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 116, height: 3)
                        .offset(x: reduceMotion ? 0 : (barSlide ? 120 : -80))
                }
                .frame(width: 200, height: 3)
                .clipShape(Capsule())
                .padding(.top, 24)

                Text(statusMessage)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundColor(AppTheme.textTertiary(dark))
                    .lineLimit(1)
                    .padding(.top, 15)

                // 单枚水平合一轻量胶囊条（强制不折行）
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(cyan)
                            .frame(width: 7, height: 7)
                            .shadow(color: cyan.opacity(0.35), radius: 3, x: 0, y: 0)

                        Text(session.serverURL.isEmpty ? AppSession.localDefaultURL : session.serverURL)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(AppTheme.navIcon(dark))
                            .lineLimit(1)

                        Text(badgeLabel)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(AppTheme.success)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(AppTheme.successSoft(dark))
                            .clipShape(Capsule())
                    }

                    Rectangle()
                        .fill(AppTheme.borderStrong(dark))
                        .frame(width: 1, height: 13)

                    Button(action: {
                        session.cancelSessionRestore()
                    }) {
                        HStack(spacing: 4) {
                            Text(L("切换连接 / 返回登录"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(AppTheme.textSecondary(dark))
                            Text("›")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(accent)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .fixedSize(horizontal: true, vertical: false)
                .frame(height: 36)
                .padding(.horizontal, 16)
                .background(AppTheme.topNavBg(dark))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(AppTheme.border(dark), lineWidth: 1))
                .shadow(color: Color.black.opacity(dark ? 0.28 : 0.04), radius: 8, x: 0, y: 2)
                .padding(.top, 28)
            }
            .offset(y: -8)

            // 4. 底部安静单行版本签名
            VStack {
                Spacer()
                Text(
                    bundleVersion.isEmpty
                        ? "OCI-POOL · \(L("Sa-Token 30 天安全免登会话恢复"))"
                        : "OCI-POOL \(bundleVersion) · \(L("Sa-Token 30 天安全免登会话恢复"))"
                )
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundColor(AppTheme.textTertiary(dark).opacity(0.78))
                .lineLimit(1)
                .padding(.bottom, 24)
            }
            .allowsHitTesting(false)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(Animation.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                breathe = true
            }
            withAnimation(Animation.easeInOut(duration: 1.5).repeatForever(autoreverses: false)) {
                barSlide = true
            }
        }
    }
}
