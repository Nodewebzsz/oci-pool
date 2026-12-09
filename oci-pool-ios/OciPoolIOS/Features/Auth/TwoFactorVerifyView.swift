import SwiftUI

/// 02 · 二步验证页（根据服务端真实 `/api/config/mfa-enabled` 与 `/api/config/message-enabled` 动态适配，进入消息验证码自动触发下发）
struct TwoFactorVerifyView: View {
    enum FactorChannel: String, CaseIterable, Hashable {
        case totp = "TOTP 验证器"
        case message = "消息验证码"
    }

    let username: String
    let factorConfig: LoginFactorConfig
    let session: AppSession
    let appearance: AppearanceStore
    let palette: AppPalette

    @State private var channel: FactorChannel
    @State private var code: String = ""
    @State private var cooldownSeconds: Int = 0
    @State private var isSendingCode: Bool = false
    @State private var hasAutoSent: Bool = false
    @State private var rememberDevice: Bool = true
    @State private var isVerifying: Bool = false
    /// 记录最近一次已自动提交的 6 位验证码，防止校验失败停留在页面时重复触发死循环
    @State private var lastAutoSubmittedCode: String = ""
    /// 延迟 100ms 自动提交任务句柄，便于切通道、删改、手动点击或离页时及时取消
    @State private var autoSubmitTask: Task<Void, Never>? = nil
    @FocusState private var isCodeFocused: Bool

    init(
        username: String,
        factorConfig: LoginFactorConfig,
        session: AppSession,
        appearance: AppearanceStore,
        palette: AppPalette
    ) {
        self.username = username
        self.factorConfig = factorConfig
        self.session = session
        self.appearance = appearance
        self.palette = palette
        // 严格依据后端真实开关决定默认通道：只开消息码时默认消息码，只开或双开 MFA 时优先 TOTP
        let defaultChannel: FactorChannel = factorConfig.mfaEnabled ? .totp : .message
        _channel = State(initialValue: defaultChannel)
        // 仅在演示模式下填充示意数字，真实登录保持为空
        _code = State(initialValue: session.isDemoMode ? "4829" : "")
    }

    private var supportsBothChannels: Bool {
        factorConfig.mfaEnabled && factorConfig.messageEnabled
    }

    private var serverProtocolLabel: String {
        session.serverURL.lowercased().hasPrefix("https://") ? "HTTPS" : "HTTP"
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部导航条
            HStack {
                Button {
                    session.authStage = .login
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                        Text(L("返回登录"))
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(palette.accent)
                }
                .buttonStyle(.plain)

                Spacer()

                Text(L("安全验证"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.textPrimary)

                Spacer()

                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        appearance.toggleLocale()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.accent)
                        Text(appearance.locale.shortLabel)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(palette.tile)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("切换界面语言"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(palette.canvas)
            .overlay(alignment: .bottom) {
                Rectangle().fill(palette.border).frame(height: 1)
            }

            ScrollView {
                VStack(spacing: 18) {
                    // 图标与提示
                    VStack(spacing: 10) {
                        BrandMarkView(palette: palette, size: 60)
                            .padding(.top, 10)

                        Text(L("二次身份验证"))
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(palette.textPrimary)

                        Text(L(channel == .message
                             ? "账号 \(username) 已启用消息验证码保护，请输入推送至通知渠道的 6 位验证码"
                             : "账号 \(username) 已启用双因素保护，请输入验证器中的 6 位动态口令"))
                            .font(.system(size: 13))
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 18)

                        HStack(spacing: 6) {
                            Circle().fill(palette.success).frame(width: 6, height: 6)
                            Text(L("\(session.serverURL) · \(serverProtocolLabel)"))
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.card)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                    }

                    // 仅当服务端同时启用了 TOTP 和消息验证码时，才展示通道切换分段控件
                    if supportsBothChannels {
                        OciSegmentedControl(
                            items: FactorChannel.allCases,
                            selection: $channel,
                            title: { $0.rawValue },
                            icon: { $0 == .totp ? "checkmark.shield" : "message" },
                            palette: palette
                        )
                        .onChange(of: channel) { _, next in
                            autoSubmitTask?.cancel()
                            autoSubmitTask = nil
                            lastAutoSubmittedCode = ""
                            code = ""
                            if next == .message && !hasAutoSent {
                                Task { await sendMessageCode() }
                            }
                        }
                    }

                    // 6 位口令输入卡片
                    OciCard(palette: palette, padding: 16) {
                        VStack(spacing: 14) {
                            HStack {
                                Text(L(channel == .totp ? "请输入 6 位动态口令" : "请输入 6 位消息验证码"))
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                if channel == .totp {
                                    StatusPill(
                                        text: "剩余 \(TotpGenerator.remainingSeconds())s",
                                        tone: .teal,
                                        palette: palette,
                                        mono: true
                                    )
                                } else {
                                    StatusPill(
                                        text: isSendingCode ? "发送中…" : (cooldownSeconds > 0 ? "已发送 \(cooldownSeconds)s" : "点击下方发送"),
                                        tone: cooldownSeconds > 0 ? .success : .teal,
                                        palette: palette,
                                        mono: true
                                    )
                                }
                            }

                            // 6 格视觉输入框（底层绑定数字输入）
                            ZStack {
                                TextField("", text: $code)
                                    .keyboardType(.numberPad)
                                    .textContentType(.oneTimeCode)
                                    .focused($isCodeFocused)
                                    .opacity(0.01)
                                    .onChange(of: code) { _, newValue in
                                        let filtered = String(newValue.filter(\.isNumber).prefix(6))
                                        if filtered != newValue {
                                            code = filtered
                                        }
                                        if filtered.count < 6 {
                                            autoSubmitTask?.cancel()
                                            autoSubmitTask = nil
                                            lastAutoSubmittedCode = ""
                                            return
                                        }
                                        // NOTE: 对齐 Web 端体验，输入/粘贴/自动填充至 6 位后延迟 100ms 自动触发验证，
                                        // 留出第 6 格渲染上屏的视觉过渡，并通过 lastAutoSubmittedCode 防止校验失败后重复触发
                                        guard !isVerifying, filtered != lastAutoSubmittedCode else { return }
                                        autoSubmitTask?.cancel()
                                        autoSubmitTask = Task {
                                            try? await Task.sleep(for: .milliseconds(100))
                                            guard !Task.isCancelled, code == filtered, !isVerifying else { return }
                                            submitVerification(filtered, isAuto: true)
                                        }
                                    }

                                HStack(spacing: 8) {
                                    ForEach(0..<6, id: \.self) { index in
                                        let chars = Array(code)
                                        let isFilled = index < chars.count
                                        let isCurrent = index == chars.count
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(isCurrent ? palette.accentSoft : palette.recessed)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .stroke(isCurrent ? palette.accent : palette.borderStrong, lineWidth: isCurrent ? 1.5 : 1)
                                                )
                                            if isFilled {
                                                Text(L(String(chars[index])))
                                                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                                                    .foregroundStyle(palette.textPrimary)
                                            } else if isCurrent {
                                                Rectangle()
                                                    .fill(palette.accent)
                                                    .frame(width: 2, height: 22)
                                            }
                                        }
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 54)
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture { isCodeFocused = true }
                            }

                            HStack {
                                Label(L("记住本次登录状态（30 天）"), systemImage: "iphone")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Button {
                                    rememberDevice.toggle()
                                } label: {
                                    Text(L(rememberDevice ? "已勾选" : "未勾选"))
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(rememberDevice ? palette.teal : palette.textTertiary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 提交按钮
                    OciPrimaryButton(
                        title: "验证并进入控制台",
                        systemImage: "checkmark.circle",
                        isLoading: isVerifying,
                        palette: palette
                    ) {
                        submitVerification(code)
                    }

                    // 底部操作区：消息验证码重发 / TOTP 恢复码（按当前启用模式显示）
                    HStack {
                        if factorConfig.messageEnabled {
                            Button {
                                Task { await sendMessageCode() }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "paperplane")
                                        .font(.system(size: 11.5))
                                    Text(L(cooldownSeconds > 0
                                         ? "重新发送验证码 (\(cooldownSeconds)s)"
                                         : (isSendingCode ? "正在发送验证码…" : "发送 / 重发消息验证码")))
                                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                }
                                .foregroundStyle(cooldownSeconds > 0 ? palette.textTertiary : palette.accent)
                            }
                            .disabled(cooldownSeconds > 0 || isSendingCode)
                            .buttonStyle(.plain)
                        }

                        Spacer()

                        if factorConfig.mfaEnabled {
                            Button {
                                session.toast.show("可直接输入 8 位离线 MFA 恢复码")
                            } label: {
                                Text(L("使用备用恢复码"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .task {
            isCodeFocused = true
            // 当服务端启用了消息验证码且当前处于消息验证码模式，进入页面立即自动触发下发
            if channel == .message && !hasAutoSent && !session.isDemoMode {
                await sendMessageCode()
            }
        }
        .task(id: cooldownSeconds) {
            guard cooldownSeconds > 0 else { return }
            try? await Task.sleep(for: .seconds(1))
            if cooldownSeconds > 0 {
                cooldownSeconds -= 1
            }
        }
        .onDisappear {
            autoSubmitTask?.cancel()
            autoSubmitTask = nil
        }
    }

    /// 统一执行二次验证提交（支持 6 位填满自动触发与手动点击提交，内置防重入守卫）
    private func submitVerification(_ rawCode: String, isAuto: Bool = false) {
        let clean = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count == 6 else {
            if !isAuto {
                session.toast.show("请输入完整的 6 位验证码", isError: true)
                isCodeFocused = true
            }
            return
        }
        guard !isVerifying else { return }
        autoSubmitTask?.cancel()
        autoSubmitTask = nil
        lastAutoSubmittedCode = clean
        isCodeFocused = false
        Task {
            isVerifying = true
            await session.completeTwoFactor(code: clean, isTotp: channel == .totp)
            isVerifying = false
        }
    }

    private func sendMessageCode() async {
        guard !isSendingCode else { return }
        if session.isDemoMode {
            cooldownSeconds = 60
            hasAutoSent = true
            session.toast.show("演示模式：已模拟发送消息验证码")
            return
        }
        isSendingCode = true
        defer { isSendingCode = false }
        do {
            try await session.apiClient.sendLoginVerificationCode(baseURL: session.serverURL, username: username)
            hasAutoSent = true
            cooldownSeconds = 60
            session.toast.show("登录验证码已推送至您的 Telegram / 通知渠道")
        } catch {
            session.toast.show("发送验证码失败：\(error.localizedDescription)", isError: true)
        }
    }
}
