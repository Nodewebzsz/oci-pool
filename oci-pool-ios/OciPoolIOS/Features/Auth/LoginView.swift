import SwiftUI

/// 01 · 登录与远程后端接入页（极简重构版：单屏无冗余信息、Mac 同款多远程地址切换、30 天免登、完整三步忘记密码与按需初始化）
struct LoginView: View {
    let session: AppSession
    let appearance: AppearanceStore
    let palette: AppPalette

    @State private var password: String = ""
    @State private var showPassword: Bool = false
    @State private var rememberMe: Bool = true
    @State private var isSubmitting: Bool = false
    @State private var needsInitialSetup: Bool = false
    @State private var showRegisterSheet: Bool = false
    @State private var showForgotSheet: Bool = false
    @State private var showServerManagerSheet: Bool = false
    @State private var serverDraftURL: String = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // 顶部轻量化工具胶囊（语言切换 / 界面风格）
                HStack(spacing: 8) {
                    Spacer()
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            appearance.toggleLocale()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.accent)
                            Text(appearance.locale.shortLabel)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(palette.tile)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("切换界面语言"))

                    Button {
                        let next: AppDesignStyle = appearance.design == .claude ? .classic : .claude
                        withAnimation(.snappy(duration: 0.25)) {
                            appearance.selectDesign(next, adoptDefaultMode: true)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "paintpalette.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.accent)
                            Text(L("界面风格"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(palette.tile)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                // 品牌 Hero 区（克制精简，无装饰冗余）
                VStack(spacing: 10) {
                    BrandMarkView(palette: palette, size: 64)
                        .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.12), radius: 12, x: 0, y: 5)

                    HStack(alignment: .center, spacing: 8) {
                        Text("OCI-POOL")
                            .font(.system(size: 25, weight: .bold))
                            .tracking(-0.5)
                            .foregroundStyle(palette.textPrimary)
                        Text(L(AppVersion.current))
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(palette.borderStrong, lineWidth: 1)
                            )
                    }

                    Text(L("多租户 Oracle Cloud 池化运维平台"))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(.top, 12)
                .padding(.bottom, 4)

                // 1. 远程服务端卡片（单行紧凑结构，失败时才按需展示异常原因）
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L("远程服务端"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        let isHTTPS = session.serverURL.lowercased().hasPrefix("https://")
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isHTTPS ? palette.teal : palette.warning)
                                .frame(width: 6, height: 6)
                            Text(L(isHTTPS ? "HTTPS" : "HTTP"))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(isHTTPS ? palette.teal : palette.warning)
                        }
                    }
                    .padding(.horizontal, 2)

                    OciCard(palette: palette, padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(palette.recessed)
                                    .frame(width: 38, height: 38)
                                    .overlay(
                                        Image(systemName: "server.rack")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(palette.accent)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(palette.border, lineWidth: 1)
                                    )

                                Button {
                                    serverDraftURL = session.serverURL
                                    showServerManagerSheet = true
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 4) {
                                            Text(L("服务端地址"))
                                                .font(.system(size: 10.5, weight: .medium))
                                                .foregroundStyle(palette.textSecondary)
                                            Text(L("切换 ›"))
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(palette.accent)
                                        }
                                        Text(L(session.serverURL.isEmpty ? "点击填写远程地址" : session.serverURL))
                                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.82)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)

                                StatusPill(
                                    text: session.endpointReachable
                                        ? "\(session.endpointLatencyMs)ms"
                                        : (session.isRestoringSession ? "恢复中" : "待探测"),
                                    tone: session.endpointReachable ? .success : .neutral,
                                    palette: palette,
                                    showDot: true,
                                    mono: true
                                )

                                Button {
                                    Task {
                                        await session.probeServer()
                                        if session.endpointReachable {
                                            needsInitialSetup = await session.apiClient.checkNeedsInitialSetup(baseURL: session.serverURL)
                                        }
                                    }
                                } label: {
                                    Image(systemName: "arrow.trianglehead.2.clockwise")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(width: 30, height: 30)
                                        .background(palette.recessed)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(palette.border, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(L("探测远程服务连通性"))
                            }

                            // 仅在全新空库后端探测到未初始化时动态出现
                            if needsInitialSetup {
                                Button {
                                    showRegisterSheet = true
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "person.badge.plus")
                                            .font(.system(size: 12))
                                        Text(L("检测到全新后端尚未初始化，点此创建首个管理员"))
                                            .font(.system(size: 11.5, weight: .medium))
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10.5, weight: .semibold))
                                    }
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(palette.accentSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // 2. 管理员凭据卡片（精简为账号 + 密码 + 30 天免登 & 忘记密码）
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("管理员凭据"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                        .padding(.horizontal, 2)

                    OciCard(palette: palette, padding: 14) {
                        VStack(spacing: 12) {
                            // 账号输入
                            OciRecessedBox(palette: palette, padding: 12) {
                                HStack(spacing: 10) {
                                    Image(systemName: "person")
                                        .font(.system(size: 15))
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(width: 20)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L("管理员账号"))
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(palette.textSecondary)
                                        TextField("admin", text: Bindable(session).username)
                                            .font(.system(size: 14.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(palette.textPrimary)
                                            .textInputAutocapitalization(.never)
                                            .autocorrectionDisabled()
                                    }
                                    if !session.username.isEmpty {
                                        Button {
                                            session.username = ""
                                        } label: {
                                            Image(systemName: "xmark.circle")
                                                .foregroundStyle(palette.textTertiary)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(L("清空账号"))
                                    }
                                }
                            }

                            // 密码输入
                            OciRecessedBox(palette: palette, padding: 12) {
                                HStack(spacing: 10) {
                                    Image(systemName: "lock")
                                        .font(.system(size: 15))
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(width: 20)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L("登录密码"))
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(palette.textSecondary)
                                        Group {
                                            if showPassword {
                                                TextField(L("输入登录密码"), text: $password)
                                            } else {
                                                SecureField(L("输入登录密码"), text: $password)
                                            }
                                        }
                                        .font(.system(size: 14.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                    }
                                    Button {
                                        showPassword.toggle()
                                    } label: {
                                        Image(systemName: showPassword ? "eye.slash" : "eye")
                                            .foregroundStyle(palette.textTertiary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(L(showPassword ? "隐藏密码" : "显示密码"))
                                }
                            }

                            // 记住登录 + 忘记密码（贴近操作区，零冗余说明）
                            HStack {
                                Toggle(isOn: $rememberMe) {
                                    Text(L("记住登录 (30 天)"))
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(palette.textPrimary)
                                }
                                .toggleStyle(SwitchToggleStyle(tint: palette.teal))
                                .fixedSize()

                                Spacer()

                                Button(L("忘记密码？")) {
                                    showForgotSheet = true
                                }
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.accent)
                                .buttonStyle(.plain)
                            }
                            .padding(.top, 2)
                        }
                    }
                }

                // 3. 主登录按钮
                OciPrimaryButton(
                    title: "登录控制台",
                    systemImage: "arrow.right",
                    isLoading: isSubmitting,
                    palette: palette
                ) {
                    Task {
                        isSubmitting = true
                        await session.signIn(password: password, rememberMe: rememberMe)
                        isSubmitting = false
                    }
                }
                .padding(.top, 2)

                // 克制极简页脚
                Text(L("OCI-POOL iOS · \(AppVersion.current)"))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
        }
        .background(palette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showRegisterSheet) {
            InitialSetupSheet(session: session, palette: palette) {
                needsInitialSetup = false
            }
        }
        .sheet(isPresented: $showForgotSheet) {
            ForgotPasswordSheet(session: session, palette: palette)
        }
        .sheet(isPresented: $showServerManagerSheet) {
            RemoteServerManagerSheet(
                draftURL: $serverDraftURL,
                session: session,
                palette: palette
            )
        }
    }
}

/// 远程服务端地址接入管理弹窗（对齐 Mac 端远程接入方式：输入地址、历史列表、快捷预设与连通测试）
private struct RemoteServerManagerSheet: View {
    @Binding var draftURL: String
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var isProbing = false

    private let presets: [(label: String, url: String)] = [
        ("Mac 客户端本地后端", "http://127.0.0.1:9856"),
        ("本地 Docker 开发服务", "http://127.0.0.1:19857")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L("输入远程 OCI-Pool 后端地址"))
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Text(L("支持 HTTPS 反向代理域名、IP:端口 或局域网地址。"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)

                            TextField(L("https://oci.yourdomain.com 或 http://192.168.x.x:19856"), text: $draftURL)
                                .font(.system(size: 13, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .padding(10)
                                .background(palette.recessed)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))

                            OciPrimaryButton(title: "保存并探测连通性", isLoading: isProbing, palette: palette) {
                                let normalized = RemoteServerStore.normalizeURL(draftURL)
                                guard !normalized.isEmpty else {
                                    session.toast.show("请输入有效的服务端地址", isError: true)
                                    return
                                }
                                session.selectRemoteServer(normalized)
                                Task {
                                    isProbing = true
                                    await session.probeServer()
                                    isProbing = false
                                    if session.endpointReachable {
                                        dismiss()
                                    }
                                }
                            }
                        }
                    }

                    if !session.savedServers.isEmpty {
                        OciSectionHeader(title: "最近使用的服务端", palette: palette)
                        OciCard(palette: palette, padding: 10) {
                            VStack(spacing: 6) {
                                ForEach(session.savedServers, id: \.self) { url in
                                    HStack(spacing: 8) {
                                        Button {
                                            draftURL = url
                                            session.selectRemoteServer(url)
                                            Task { await session.probeServer() }
                                            dismiss()
                                        } label: {
                                            HStack(spacing: 8) {
                                                Image(systemName: url == session.serverURL ? "checkmark.circle.fill" : "globe")
                                                    .foregroundStyle(url == session.serverURL ? palette.teal : palette.textSecondary)
                                                Text(L(url))
                                                    .font(.system(size: 12.5, design: .monospaced))
                                                    .foregroundStyle(palette.textPrimary)
                                                    .lineLimit(1)
                                                Spacer()
                                            }
                                            .padding(.vertical, 6)
                                        }
                                        .buttonStyle(.plain)

                                        if session.savedServers.count > 1 {
                                            Button {
                                                session.removeSavedServer(url)
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(palette.textTertiary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    OciSectionHeader(title: "快捷开发端点", palette: palette)
                    OciCard(palette: palette, padding: 10) {
                        VStack(spacing: 6) {
                            ForEach(presets, id: \.url) { preset in
                                Button {
                                    draftURL = preset.url
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(L(preset.label))
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundStyle(palette.textPrimary)
                                            Text(L(preset.url))
                                                .font(.system(size: 11.5, design: .monospaced))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        Spacer()
                                        Text(L("填入"))
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(palette.accent)
                                    }
                                    .padding(.vertical, 5)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("远程服务端接入"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}

/// 完整三步「忘记密码」弹窗（对齐 `PasswordResetController.java`：发验证码 → 校验换 resetToken → 执行重置）
private struct ForgotPasswordSheet: View {
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var step: Int = 1
    @State private var username: String = ""
    @State private var code: String = ""
    @State private var resetToken: String = ""
    @State private var statusMessage: String = ""
    @State private var isWorking: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // 步骤条
                HStack(spacing: 8) {
                    stepPill(1, title: "1. 发送验证码")
                    stepPill(2, title: "2. 校验重置")
                    stepPill(3, title: "3. 完成")
                }

                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 12) {
                        if step == 1 {
                            Text(L("输入管理员账号，向已绑定的 Telegram / 钉钉 / Bark 通知渠道发送 6 位重置验证码（未配置渠道时可在服务器日志查看）。"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.textSecondary)
                            TextField(L("管理员账号"), text: $username)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else if step == 2 {
                            Text(L("请输入收到的 6 位重置验证码，校验通过后将立即重置主控密码并自动解除 IP 锁定。"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.textSecondary)
                            TextField(L("6 位数字验证码"), text: $code)
                                .font(.system(size: 16, weight: .bold, design: .monospaced))
                                .keyboardType(.numberPad)
                                .textFieldStyle(.roundedBorder)
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(palette.success)
                                Text(L("密码重置成功"))
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                            }
                            Text(L(statusMessage))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }

                if step == 1 {
                    OciPrimaryButton(title: "发送重置验证码", isLoading: isWorking, palette: palette) {
                        Task {
                            isWorking = true
                            defer { isWorking = false }
                            do {
                                let msg = try await session.apiClient.sendResetCode(baseURL: session.serverURL, username: username)
                                statusMessage = msg
                                session.toast.show(msg)
                                step = 2
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    }
                } else if step == 2 {
                    OciPrimaryButton(title: "验证并重置密码", isLoading: isWorking, palette: palette) {
                        Task {
                            isWorking = true
                            defer { isWorking = false }
                            do {
                                let token = try await session.apiClient.verifyResetCode(
                                    baseURL: session.serverURL,
                                    username: username,
                                    code: code.trimmingCharacters(in: .whitespacesAndNewlines)
                                )
                                resetToken = token
                                let msg = try await session.apiClient.resetPassword(
                                    baseURL: session.serverURL,
                                    username: username,
                                    resetToken: token
                                )
                                statusMessage = msg
                                session.toast.show(msg)
                                step = 3
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    }
                } else {
                    OciPrimaryButton(title: "返回登录", palette: palette) {
                        dismiss()
                    }
                }

                Spacer()
            }
            .padding(18)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("忘记密码"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                username = session.username
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }

    private func stepPill(_ idx: Int, title: String) -> some View {
        let active = (step >= idx)
        return Text(L(title))
            .font(.system(size: 11, weight: active ? .bold : .medium))
            .foregroundStyle(active ? palette.onAccent : palette.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(active ? palette.accent : palette.tile)
            .clipShape(Capsule())
    }
}

/// 仅当探测到全新未初始化后端时按需弹出的首个管理员注册窗口（`/api/register-first-user`）
private struct InitialSetupSheet: View {
    let session: AppSession
    let palette: AppPalette
    let onCompleted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var user: String = "admin"
    @State private var pass: String = ""
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                OciCard(palette: palette) {
                    VStack(spacing: 12) {
                        TextField(L("设置管理员账号"), text: $user)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                        SecureField(L("设置初始强密码"), text: $pass)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                OciPrimaryButton(title: "初始化管理员账号", isLoading: isWorking, palette: palette) {
                    Task {
                        isWorking = true
                        defer { isWorking = false }
                        do {
                            try await session.apiClient.registerFirstUser(baseURL: session.serverURL, username: user, password: pass)
                            session.username = user
                            session.toast.show("初始管理员创建成功，请登录")
                            onCompleted()
                            dismiss()
                        } catch {
                            session.toast.show(error.localizedDescription, isError: true)
                        }
                    }
                }
                Spacer()
            }
            .padding(18)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("初始化管理员"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}
