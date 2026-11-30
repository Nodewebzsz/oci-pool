import SwiftUI
import AppKit

/// 原生安全管理（对齐 Web `/system/settings` · `system_settings.ftl`）。
/// 布局遵循质量管理页 UI 标准：`ModuleSettingsCard` + `EqualHeightCardRow`。
struct SecuritySettingsView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var appearance: AppearanceController
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = SecuritySettingsViewModel()

    private var dark: Bool { appearance.mode == .system ? colorScheme == .dark : (appearance.mode == .dark) }
    private var controlRadius: CGFloat { AppTheme.isClaude ? 8 : 5 }
    private var segmentRadius: CGFloat { AppTheme.isClaude ? 6 : 4 }

    // 各行按内容量分级等高，消除死板 500px 导致的巨大留白
    private let row1MinHeight: CGFloat = 380
    private let row2MinHeight: CGFloat = 300
    private let row3MinHeight: CGFloat = 190

    // MARK: - 校验属性（落实第五章表单按钮禁用规范）

    private var isLogoValid: Bool {
        let trimmed = model.siteLogoName.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 15
    }

    private var isAccountValid: Bool {
        let hasCurr = !model.currentPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasNewUser = !model.newUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasNewPass = !model.newPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let passMatch = model.newPassword.isEmpty || (model.newPassword.count >= 8 && model.newPassword == model.confirmPassword)
        return hasCurr && (hasNewUser || hasNewPass) && passMatch
    }

    private var isGithubUserValid: Bool {
        !model.github.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isGithubValid: Bool {
        let hasClientId = !model.github.clientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasSecret = !model.github.clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasUri = !model.github.redirectUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasClientId && hasSecret && hasUri
    }

    private var isGoogleValid: Bool {
        let hasEmail = !model.google.email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasClientId = !model.google.clientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasSecret = !model.google.clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasUri = !model.google.redirectUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasEmail && hasClientId && hasSecret && hasUri
    }

    private var isTurnstileValid: Bool {
        let hasSite = !model.turnstile.siteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasSecret = !model.turnstile.secretKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasSite && hasSecret
    }

    private var isMfaValid: Bool {
        !model.mfa.issuer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func confirmSaveLogo() {
        let name = model.siteLogoName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isLogoValid else { return }
        let ok = AppAlert.confirm(
            title: "更新站点 Logo",
            message: "确认将站点名称更新为「\(name)」？",
            confirmTitle: "保存"
        )
        guard ok else { return }
        model.saveLogo()
    }

    private func copyToClipboard(_ text: String, label: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            ToastCenter.shared.warn("内容为空")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(trimmed, forType: .string)
        ToastCenter.shared.success("已复制 \(label)")
    }

    var body: some View {
        PageScaffold(
            title: "系统设置",
            subtitle: "账号安全 · OAuth · MFA · 验证码 · 频道通知 · IP 白名单 · IP 封禁管理",
            systemImage: "gearshape",
            iconColor: AppTheme.sidebarActive,
            toolbar: { toolbar },
            content: {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let err = model.errorText, !err.isEmpty {
                            errorBanner(err)
                                .padding(.bottom, 12)
                        }
                        VStack(spacing: 14) {
                            EqualHeightCardRow(minHeight: row1MinHeight) {
                                accountCard
                            } second: {
                                githubCard
                            }
                            EqualHeightCardRow(minHeight: row2MinHeight) {
                                googleCard
                            } second: {
                                mfaCard
                            }
                            EqualHeightCardRow(minHeight: row3MinHeight) {
                                turnstileCard
                            } second: {
                                channelCard
                            }
                            telegramRecoveryCard
                            ipWhitelistCard
                            ipBanCard
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear { model.start() }
        .onReceive(NotificationCenter.default.publisher(for: .ociReloadCurrentPage)) { _ in
            Task { await model.reload() }
        }
        .sheet(isPresented: $model.isMfaSheetPresented) {
            MfaSetupSheet(model: model)
                .environmentObject(appearance)
        }
        .environmentObject(appearance)
    }

    private var toolbar: some View {
        AppButton(
            title: "刷新",
            systemImage: "arrow.clockwise",
            kind: .secondary,
            isLoading: model.isLoading
        ) {
            Task { await model.reload() }
        }
    }

    // MARK: - Account

    private var accountCard: some View {
        ModuleSettingsCard(
            title: "账号安全",
            subtitle: "用户名 / 密码 / 站点 Logo",
            systemImage: "lock.shield",
            accent: AppTheme.info,
            enabled: nil,
            minHeight: row1MinHeight
        ) {
            FormFieldRow(label: "当前用户") {
                AppTextField(text: .constant(model.currentUsername), placeholder: "—")
                    .disabled(true)
                    .opacity(0.85)
            }
            FormFieldRow(label: "Logo") {
                HStack(spacing: 8) {
                    AppTextField(text: $model.siteLogoName, placeholder: "OCI-POOL")
                    AppButton(
                        title: "保存",
                        systemImage: "checkmark",
                        kind: .info,
                        isLoading: model.savingKey == "logo",
                        enabled: isLogoValid
                    ) {
                        confirmSaveLogo()
                    }
                }
            }
            FormFieldRow(label: "当前密码 *") {
                AppTextField(
                    text: $model.currentPassword,
                    placeholder: "验证当前密码",
                    secure: true,
                    leadingSystemImage: "key"
                )
            }
            FormFieldRow(label: "新用户名") {
                AppTextField(
                    text: $model.newUsername,
                    placeholder: "留空则不修改",
                    leadingSystemImage: "person"
                )
            }
            FormFieldRow(label: "新密码") {
                AppTextField(
                    text: $model.newPassword,
                    placeholder: "至少 8 位 · 留空则不修改",
                    secure: true,
                    leadingSystemImage: "lock"
                )
            }
            FormFieldRow(label: "确认新密码") {
                AppTextField(
                    text: $model.confirmPassword,
                    placeholder: "再次输入新密码",
                    secure: true,
                    leadingSystemImage: "lock"
                )
            }
        } footer: {
            AppButton(
                title: "保存修改",
                systemImage: "square.and.arrow.down",
                kind: .primary,
                isLoading: model.savingKey == "account",
                enabled: isAccountValid
            ) {
                model.updateAccount()
            }
        }
    }

    // MARK: - GitHub

    private var githubCard: some View {
        ModuleSettingsCard(
            title: "GitHub 登录",
            subtitle: "OAuth 第三方登录",
            systemImage: "chevron.left.slash.chevron.right",
            accent: Color(hex: "adbac7"),
            enabled: $model.github.enabled,
            minHeight: row1MinHeight
        ) {
            FormFieldRow(label: "GitHub 用户名") {
                HStack(spacing: 8) {
                    AppTextField(
                        text: $model.github.username,
                        placeholder: "GitHub 用户名",
                        leadingSystemImage: "person.crop.circle"
                    )
                    AppButton(
                        title: "获取 ID",
                        systemImage: "magnifyingglass",
                        kind: .info,
                        isLoading: model.savingKey == "githubFetch",
                        enabled: isGithubUserValid
                    ) {
                        model.fetchGithubId()
                    }
                }
            }
            FormFieldRow(label: "GitHub ID") {
                AppTextField(text: $model.github.githubId, placeholder: "自动获取")
                    .disabled(true)
                    .opacity(0.9)
            }
            FormFieldRow(label: "Client ID *") {
                AppTextField(text: $model.github.clientId, placeholder: "OAuth App Client ID")
            }
            FormFieldRow(label: "Client Secret *") {
                AppTextField(text: $model.github.clientSecret, placeholder: "Client Secret", secure: true)
            }
            FormFieldRow(label: "回调地址 *") {
                HStack(spacing: 8) {
                    AppTextField(
                        text: $model.github.redirectUri,
                        placeholder: "http(s)://your-domain/api/github/callback"
                    )
                    AppButton(
                        title: "复制",
                        systemImage: "doc.on.doc",
                        kind: .secondary
                    ) {
                        copyToClipboard(model.github.redirectUri, label: "GitHub 回调地址")
                    }
                }
            }
        } footer: {
            AppButton(
                title: "保存配置",
                systemImage: "square.and.arrow.down",
                kind: .primary,
                isLoading: model.savingKey == "github",
                enabled: isGithubValid
            ) {
                model.saveGithub()
            }
        }
    }

    // MARK: - Google

    private var googleCard: some View {
        ModuleSettingsCard(
            title: "Google 登录",
            subtitle: "Google OAuth 登录",
            systemImage: "g.circle",
            accent: Color(hex: "4285f4"),
            enabled: $model.google.enabled,
            minHeight: row2MinHeight
        ) {
            FormFieldRow(label: "Google 邮箱 *") {
                AppTextField(
                    text: $model.google.email,
                    placeholder: "允许登录的 Google 邮箱",
                    leadingSystemImage: "envelope"
                )
            }
            FormFieldRow(label: "Client ID *") {
                AppTextField(text: $model.google.clientId, placeholder: "Google Client ID")
            }
            FormFieldRow(label: "Client Secret *") {
                AppTextField(text: $model.google.clientSecret, placeholder: "Client Secret", secure: true)
            }
            FormFieldRow(label: "回调地址 *") {
                HStack(spacing: 8) {
                    AppTextField(
                        text: $model.google.redirectUri,
                        placeholder: "http(s)://your-domain/api/google/callback"
                    )
                    AppButton(
                        title: "复制",
                        systemImage: "doc.on.doc",
                        kind: .secondary
                    ) {
                        copyToClipboard(model.google.redirectUri, label: "Google 回调地址")
                    }
                }
            }
        } footer: {
            AppButton(
                title: "保存配置",
                systemImage: "square.and.arrow.down",
                kind: .primary,
                isLoading: model.savingKey == "google",
                enabled: isGoogleValid
            ) {
                model.saveGoogle()
            }
        }
    }

    // MARK: - MFA

    private var mfaCard: some View {
        let isMfaActivated = model.mfa.enabled && !model.mfa.secretKey.isEmpty

        return ModuleSettingsCard(
            title: "MFA 多因子认证",
            subtitle: "TOTP 多因子认证",
            systemImage: "iphone",
            accent: Color(hex: "1abc9c"),
            enabled: $model.mfa.enabled,
            minHeight: row2MinHeight
        ) {
            FormFieldRow(label: "应用名称 *") {
                AppTextField(
                    text: $model.mfa.issuer,
                    placeholder: "认证器中显示的名称"
                )
            }

            // 设备绑定状态（主卡片恒定展示，必须完成第三步动态码验证才算真正激活绑定）
            FormFieldRow(label: "设备绑定状态") {
                if isMfaActivated {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundColor(AppTheme.sidebarActive)
                            Text(L("已绑定 TOTP 认证器"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AppTheme.sidebarActive)
                        }
                        Spacer()
                        Text(L(model.mfa.secretKey.prefix(4) + "••••••••" + model.mfa.secretKey.suffix(4)))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(AppTheme.textTertiary(dark))
                        AppButton(
                            title: "复制",
                            systemImage: "doc.on.doc",
                            kind: .secondary
                        ) {
                            model.copyMfaSecret()
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(AppTheme.sidebarActive.opacity(0.12))
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(AppTheme.sidebarActive.opacity(0.35), lineWidth: 1)
                    )
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.textTertiary(dark))
                        Text(L("尚未完成动态验证绑定。点击下方「配置向导」扫码并在第三步完成验证以激活。"))
                            .font(.system(size: 11.5))
                            .foregroundColor(AppTheme.textTertiary(dark))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.bg3(dark))
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(AppTheme.border(dark), lineWidth: 1)
                    )
                }
            }
        } footer: {
            HStack(spacing: 8) {
                if isMfaActivated {
                    AppButton(
                        title: "删除",
                        systemImage: "trash",
                        kind: .danger,
                        isLoading: model.savingKey == "mfaDelete"
                    ) {
                        model.deleteMfa()
                    }
                }

                AppButton(
                    title: isMfaActivated ? "重新配置" : "配置向导",
                    systemImage: isMfaActivated ? "arrow.clockwise" : "qrcode",
                    kind: .info,
                    isLoading: model.savingKey == "mfaRegen"
                ) {
                    model.openMfaWizard()
                }

                Spacer()

                AppButton(
                    title: "保存配置",
                    systemImage: "square.and.arrow.down",
                    kind: .primary,
                    isLoading: model.savingKey == "mfa",
                    enabled: isMfaValid
                ) {
                    model.saveMfa()
                }
            }
        }
    }

    // MARK: - Turnstile

    private var turnstileCard: some View {
        ModuleSettingsCard(
            title: "Cloudflare Turnstile 验证码",
            subtitle: "登录人机验证",
            systemImage: "shield.lefthalf.fill",
            accent: AppTheme.orange,
            enabled: $model.turnstile.enabled,
            minHeight: row3MinHeight
        ) {
            FormFieldRow(label: "Site Key *") {
                AppTextField(text: $model.turnstile.siteKey, placeholder: "公开 Site Key")
            }
            FormFieldRow(label: "Secret Key *") {
                AppTextField(
                    text: $model.turnstile.secretKey,
                    placeholder: "服务端 Secret Key",
                    secure: true
                )
            }
        } footer: {
            AppButton(
                title: "保存配置",
                systemImage: "square.and.arrow.down",
                kind: .primary,
                isLoading: model.savingKey == "turnstile",
                enabled: isTurnstileValid
            ) {
                model.saveTurnstile()
            }
        }
    }

    // MARK: - Channel notify

    private var channelCard: some View {
        ModuleSettingsCard(
            title: "开机频道通知",
            subtitle: "匿名上报机型与区域",
            systemImage: "antenna.radiowaves.left.and.right",
            accent: Color(hex: "9b59b6"),
            enabled: $model.channelNotifyEnabled,
            minHeight: row3MinHeight
        ) {
            Text(L("开启后，抢机成功会向公共频道上报实例类型与区域，不含账号与 IP 等隐私信息。"))
                .font(.system(size: 11.5))
                .foregroundColor(AppTheme.textTertiary(dark))
                .fixedSize(horizontal: false, vertical: true)
            Text(L("采集：机型、区域。不采集：租户、密钥、IP、用户名。"))
                .font(.system(size: 11))
                .foregroundColor(AppTheme.textTertiary(dark).opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        } footer: {
            AppButton(
                title: "保存配置",
                systemImage: "square.and.arrow.down",
                kind: .primary,
                isLoading: model.savingKey == "channelNotify"
            ) {
                model.saveChannelNotify()
            }
        }
    }

    // MARK: - Telegram Private Login Recovery (/unlock_login)

    private var telegramRecoveryCard: some View {
        let status = model.telegramRecovery
        let badgeText: String = !status.telegramPrivateChatValid
            ? "未绑定私聊"
            : (status.hasActiveCode ? "已签发恢复码" : "未签发")
        let sourceText = status.issuedSource == "auto_lock" ? L("锁定自动下发") : L("手动签发")

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "paperplane.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppTheme.sidebarActive)
                Text(L("Telegram 私聊登录恢复"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.navIcon(dark))
                Text(L("/unlock_login 一次性恢复码管理"))
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.textTertiary(dark))
                    .lineLimit(1)
                StatusBadge(
                    text: badgeText,
                    tone: !status.telegramPrivateChatValid ? .warning : (status.hasActiveCode ? .success : .neutral)
                )
                Spacer(minLength: 8)

                AppButton(
                    title: "刷新",
                    systemImage: "arrow.clockwise",
                    kind: .secondary,
                    isLoading: model.telegramRecoveryLoading
                ) {
                    Task { await model.loadTelegramRecovery() }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AppTheme.sidebarHover(dark))
            .overlay(Rectangle().fill(AppTheme.border(dark)).frame(height: 1), alignment: .bottom)

            VStack(alignment: .leading, spacing: 12) {
                Text(L("当账号因连续密码或 MFA 验证失败触发临时锁定时，可在绑定的 Telegram 私聊发送 /unlock_login 解锁（不影响数据库 IP 封禁记录）。服务端仅存加盐摘要，恢复码使用一次后自动失效；未预先签发时，触发锁定也会自动向私聊下发一次性恢复码。"))
                    .font(.system(size: 11.5))
                    .foregroundColor(AppTheme.textTertiary(dark))
                    .fixedSize(horizontal: false, vertical: true)

                // 状态概览条
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(L("私聊绑定："))
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.textTertiary(dark))
                        if status.telegramPrivateChatValid {
                            Text("\(L("已绑定私聊")) (\(status.boundChatIdMasked.isEmpty ? "****" : status.boundChatIdMasked))")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AppTheme.sidebarActive)
                        } else {
                            Text(L("请先在通知设置启用 Telegram 并配置正整数私聊 Chat ID 与 Bot Token"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(AppTheme.orange)
                        }
                        Spacer(minLength: 4)
                    }

                    HStack(spacing: 6) {
                        Text(L("恢复码状态："))
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.textTertiary(dark))
                        if status.hasActiveCode {
                            Text("\(L("已生效")) · \(status.issuedAt.isEmpty ? "-" : status.issuedAt) (\(sourceText))")
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.textSecondary(dark))
                        } else {
                            Text(L("尚未签发（触发账号锁定时也会自动私聊下发）"))
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.textTertiary(dark))
                        }
                        Spacer(minLength: 4)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(AppTheme.sidebarHover(dark))
                .cornerRadius(controlRadius)

                if status.rateLimited {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(AppTheme.orange)
                        Text("\(L("恢复验证已触发频率限制，剩余约")) \(status.remainingLockSeconds)s")
                            .font(.system(size: 11.5))
                            .foregroundColor(AppTheme.orange)
                        Spacer()
                    }
                    .padding(10)
                    .background(AppTheme.orange.opacity(0.1))
                    .cornerRadius(controlRadius)
                }

                // 操作按钮行
                HStack(spacing: 8) {
                    AppButton(
                        title: "生成 / 轮换恢复码并私聊推送",
                        systemImage: "key.fill",
                        kind: .primary,
                        isLoading: model.savingKey == "tgRecoveryRotate",
                        enabled: status.telegramPrivateChatValid
                    ) {
                        model.rotateTelegramRecovery()
                    }

                    if status.hasActiveCode {
                        AppButton(
                            title: "作废恢复码",
                            systemImage: "trash",
                            kind: .danger,
                            isLoading: model.savingKey == "tgRecoveryRevoke"
                        ) {
                            model.revokeTelegramRecovery()
                        }
                    }

                    Spacer()
                }

                // 一次性明文展示区
                if let code = model.revealedRecoveryCode, !code.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text(L("新一次性恢复码（仅本次展示）"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AppTheme.sidebarActive)
                            Spacer()
                            Text(model.revealedRecoveryDelivered
                                 ? L("已同步推送至绑定 Telegram 私聊")
                                 : L("已生效，但私聊推送未送达（请检查网络/代理或手动备份下方恢复码）"))
                                .font(.system(size: 11))
                                .foregroundColor(model.revealedRecoveryDelivered ? AppTheme.sidebarActive : AppTheme.orange)
                        }
                        HStack(spacing: 8) {
                            Text(code)
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundColor(AppTheme.navIcon(dark))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(AppTheme.sidebarBg(dark))
                                .cornerRadius(controlRadius)
                                .overlay(
                                    RoundedRectangle(cornerRadius: controlRadius)
                                        .stroke(AppTheme.border(dark), lineWidth: 1)
                                )

                            AppButton(title: "复制恢复码", systemImage: "doc.on.doc", kind: .secondary) {
                                model.copyRevealedRecoveryCode()
                            }

                            AppButton(title: "我已妥善保存", kind: .secondary) {
                                model.dismissRevealedRecoveryCode()
                            }

                            Spacer()
                        }
                    }
                    .padding(10)
                    .background(AppTheme.sidebarActive.opacity(0.08))
                    .cornerRadius(controlRadius)
                    .overlay(
                        RoundedRectangle(cornerRadius: controlRadius)
                            .stroke(AppTheme.sidebarActive.opacity(0.32), lineWidth: 1)
                    )
                }

                // 私聊命令格式提示
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("私聊解锁命令格式（请勿发送网站密码）："))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(AppTheme.textSecondary(dark))
                    Text(L("/unlock_login\n网站用户名\n独立恢复码 (LGR-...)\n任意一个已录入的租户名称"))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(AppTheme.textTertiary(dark))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.sidebarHover(dark))
                .cornerRadius(controlRadius)
            }
            .padding(14)
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(AppTheme.sidebarBg(dark))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppTheme.border(dark), lineWidth: 1)
        )
        .cornerRadius(8)
    }

    // MARK: - Stealth IP Whitelist

    private var ipWhitelistCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppTheme.sidebarActive)
                Text(L("端口级隐身 IP 访问白名单"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.navIcon(dark))
                Text(L("入口层静默断连非白名单来源，支持 CIDR"))
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.textTertiary(dark))
                    .lineLimit(1)
                StatusBadge(
                    text: model.ipWhitelist.effectiveEnabled ? "已开启" : "未开启",
                    tone: model.ipWhitelist.effectiveEnabled ? .success : .neutral
                )
                Spacer(minLength: 8)

                Toggle("", isOn: $model.ipWhitelist.enabled)
                    .labelsHidden()
                    .toggleStyle(SwitchToggleStyle())
                    .controlSize(.small)

                AppButton(
                    title: "刷新",
                    systemImage: "arrow.clockwise",
                    kind: .secondary,
                    isLoading: model.ipWhitelistLoading
                ) {
                    Task { await model.loadIpWhitelist() }
                }

                AppButton(
                    title: "保存开关",
                    systemImage: "square.and.arrow.down",
                    kind: .primary,
                    isLoading: model.savingKey == "whitelistSave"
                ) {
                    model.saveIpWhitelistToggle()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AppTheme.sidebarHover(dark))
            .overlay(Rectangle().fill(AppTheme.border(dark)).frame(height: 1), alignment: .bottom)

            VStack(alignment: .leading, spacing: 12) {
                Text(L("在 Tomcat 入口层静默断开非白名单来源的连接（不返回状态页或应用指纹）。若不慎锁死，可配置环境变量 PANEL_IP_WHITELIST_DISABLE=true 重启恢复。"))
                    .font(.system(size: 11.5))
                    .foregroundColor(AppTheme.textTertiary(dark))

                if model.ipWhitelist.emergencyBypassed {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(AppTheme.orange)
                        Text(L("当前检测到环境变量 PANEL_IP_WHITELIST_DISABLE=true，隐身拦截处于紧急旁路状态。"))
                            .font(.system(size: 11.5))
                            .foregroundColor(AppTheme.orange)
                        Spacer()
                    }
                    .padding(10)
                    .background(AppTheme.orange.opacity(0.1))
                    .cornerRadius(controlRadius)
                }

                // 当前 IP 状态与一键加入
                HStack(spacing: 10) {
                    Text(L("当前访问 IP："))
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textSecondary(dark))
                    Text(model.ipWhitelist.currentIp.isEmpty ? "—" : model.ipWhitelist.currentIp)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(AppTheme.navIcon(dark))
                    StatusBadge(
                        text: model.ipWhitelist.currentIpAllowed ? "已在放行范围" : "未在放行范围",
                        tone: model.ipWhitelist.currentIpAllowed ? .success : .warning
                    )
                    AppButton(
                        title: "一键加入当前 IP",
                        systemImage: "plus.circle",
                        kind: .secondary,
                        isLoading: model.savingKey == "whitelistAddCurrent",
                        enabled: !model.ipWhitelist.currentIp.isEmpty && model.ipWhitelist.currentIp != "unknown"
                    ) {
                        model.addCurrentIpToWhitelist()
                    }
                    Spacer(minLength: 8)
                    Toggle(L("放行本机回环"), isOn: $model.ipWhitelist.allowLoopback)
                        .font(.system(size: 11.5))
                        .foregroundColor(AppTheme.textSecondary(dark))
                    Text("\(L("累计拦截")) \(model.ipWhitelist.blockedTotal)\(AppI18n.shared.isEnglish ? "" : " 次")")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(model.ipWhitelist.blockedTotal > 0 ? AppTheme.orange : AppTheme.textTertiary(dark))
                    AppButton(
                        title: model.showWhitelistBlockedLogs ? L("收起日志") : "\(L("拦截日志")) (\(model.ipWhitelist.recentBlocked.count))",
                        kind: .secondary
                    ) {
                        model.showWhitelistBlockedLogs.toggle()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(AppTheme.sidebarHover(dark))
                .cornerRadius(controlRadius)

                // 添加规则栏
                HStack(spacing: 8) {
                    AppTextField(
                        text: $model.whitelistNewCidr,
                        placeholder: "IP 或 CIDR，如 203.0.113.10 或 10.0.0.0/8",
                        leadingSystemImage: "network",
                        onCommit: { model.addWhitelistEntry() }
                    )
                    .frame(minWidth: 260, maxWidth: 330)

                    AppTextField(
                        text: $model.whitelistNewRemark,
                        placeholder: "备注（如：家宽 / 办公室 / 跳板机）",
                        leadingSystemImage: "text.bubble",
                        onCommit: { model.addWhitelistEntry() }
                    )

                    AppButton(
                        title: "添加规则",
                        systemImage: "plus",
                        kind: .primary,
                        isLoading: model.savingKey == "whitelistSave",
                        enabled: !model.whitelistNewCidr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        model.addWhitelistEntry()
                    }
                }

                if let err = model.ipWhitelistError, !err.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(AppTheme.danger)
                        Text(err)
                            .font(.system(size: 11.5))
                            .foregroundColor(AppTheme.danger)
                        Spacer()
                    }
                    .padding(10)
                    .background(AppTheme.dangerSoft(dark))
                    .cornerRadius(controlRadius)
                }

                if model.ipWhitelist.entries.isEmpty {
                    HStack {
                        Spacer()
                        VStack(spacing: 6) {
                            Image(systemName: "shield")
                                .font(.system(size: 18))
                                .foregroundColor(AppTheme.textTertiary(dark))
                            Text(L("暂无白名单规则（请先添加您的固定 IP 或网段后再开启开关）"))
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.textTertiary(dark))
                        }
                        .padding(.vertical, 16)
                        Spacer()
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(AppTheme.border(dark), lineWidth: 1)
                    )
                } else {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Text(L("放行 IP / CIDR")).frame(width: 210, alignment: .leading)
                            Text(L("备注")).frame(maxWidth: .infinity, alignment: .leading)
                            Text(L("添加时间")).frame(width: 150, alignment: .leading)
                            Text(L("操作")).frame(width: 80, alignment: .trailing)
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(AppTheme.textTertiary(dark))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(AppTheme.sidebarHover(dark))

                        ForEach(Array(model.ipWhitelist.entries.enumerated()), id: \.element.id) { idx, entry in
                            Rectangle().fill(AppTheme.border(dark)).frame(height: 1)
                            HStack(spacing: 10) {
                                Text(entry.cidr)
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundColor(AppTheme.navIcon(dark))
                                    .frame(width: 210, alignment: .leading)
                                Text(entry.remark.isEmpty ? "—" : entry.remark)
                                    .font(.system(size: 12))
                                    .foregroundColor(AppTheme.textSecondary(dark))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(entry.createdAt.isEmpty ? "—" : entry.createdAt)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(AppTheme.textTertiary(dark))
                                    .frame(width: 150, alignment: .leading)
                                HStack {
                                    Spacer()
                                    AppButton(title: "移除", kind: .secondary) {
                                        model.removeWhitelistEntry(entry)
                                    }
                                }
                                .frame(width: 80, alignment: .trailing)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, appearance.density.rowPadding)
                            .background(idx % 2 == 1 ? AppTheme.sidebarHover(dark).opacity(0.45) : Color.clear)
                        }
                    }
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(AppTheme.border(dark), lineWidth: 1)
                    )
                }

                if model.showWhitelistBlockedLogs {
                    VStack(spacing: 0) {
                        HStack {
                            Text(L("最近静默拦截记录（最多保留 50 条）"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(AppTheme.textSecondary(dark))
                            Spacer()
                            AppButton(
                                title: "清空记录",
                                kind: .secondary,
                                enabled: !model.ipWhitelist.recentBlocked.isEmpty || model.ipWhitelist.blockedTotal > 0
                            ) {
                                model.clearWhitelistLogs()
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(AppTheme.sidebarHover(dark))

                        if model.ipWhitelist.recentBlocked.isEmpty {
                            Text(L("暂无拦截记录"))
                                .font(.system(size: 11.5))
                                .foregroundColor(AppTheme.textTertiary(dark))
                                .padding(.vertical, 12)
                        } else {
                            ForEach(model.ipWhitelist.recentBlocked) { ev in
                                Rectangle().fill(AppTheme.border(dark)).frame(height: 1)
                                HStack(spacing: 10) {
                                    Text(ev.ip)
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundColor(AppTheme.danger)
                                        .frame(width: 140, alignment: .leading)
                                    Text(ev.method)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(AppTheme.textSecondary(dark))
                                        .frame(width: 56, alignment: .leading)
                                    Text(ev.path)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(AppTheme.textSecondary(dark))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(ev.blockedAt)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(AppTheme.textTertiary(dark))
                                        .frame(width: 145, alignment: .trailing)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                            }
                        }
                    }
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(AppTheme.border(dark), lineWidth: 1)
                    )
                }
            }
            .padding(14)
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(AppTheme.sidebarBg(dark))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppTheme.border(dark), lineWidth: 1)
        )
        .cornerRadius(8)
    }

    // MARK: - IP Ban Management (P0)

    private var ipBanCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppTheme.danger)
                Text(L("IP 封禁管理"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.navIcon(dark))
                Text(L("自动登录保护与后台手动封禁审计"))
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.textTertiary(dark))
                    .lineLimit(1)
                StatusBadge(
                    text: "共 \(model.ipBanTotal) 条",
                    tone: model.ipBanTotal > 0 ? .danger : .neutral
                )
                Spacer(minLength: 8)

                AppButton(
                    title: "刷新记录",
                    systemImage: "arrow.clockwise",
                    kind: .secondary,
                    isLoading: model.ipBanLoading
                ) {
                    Task { await model.loadIpBans(page: model.ipBanPage) }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AppTheme.sidebarHover(dark))
            .overlay(Rectangle().fill(AppTheme.border(dark)).frame(height: 1), alignment: .bottom)

            VStack(alignment: .leading, spacing: 12) {
                // 手动封禁栏
                HStack(spacing: 8) {
                    AppTextField(
                        text: $model.manualBanIp,
                        placeholder: "输入要封禁的 IPv4 / IPv6 地址",
                        leadingSystemImage: "network",
                        onCommit: { model.manualBan() }
                    )
                    .frame(minWidth: 190, maxWidth: 250)

                    AppTextField(
                        text: $model.manualBanReason,
                        placeholder: "封禁原因（可选，默认：后台手动封禁）",
                        leadingSystemImage: "text.bubble",
                        onCommit: { model.manualBan() }
                    )

                    AppButton(
                        title: "手动封禁",
                        systemImage: "nosign",
                        kind: .danger,
                        isLoading: model.savingKey == "manualBan",
                        enabled: !model.manualBanIp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        model.manualBan()
                    }
                }

                // 筛选与搜索栏
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        ForEach(IpBanStatusFilter.allCases) { filter in
                            let active = model.ipBanStatusFilter == filter
                            Button(action: { model.setIpBanStatusFilter(filter) }) {
                                Text(L(filter.label))
                                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                    .foregroundColor(active ? appearance.accent.accentFg(dark) : AppTheme.textSecondary(dark))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: segmentRadius)
                                            .fill(active ? AppTheme.sidebarActive : Color.clear)
                                    )
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: controlRadius)
                            .fill(AppTheme.sidebarHover(dark))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: controlRadius)
                            .stroke(AppTheme.border(dark), lineWidth: 1)
                    )

                    Spacer(minLength: 8)

                    AppTextField(
                        text: $model.ipBanSearch,
                        placeholder: "按 IP 搜索…",
                        leadingSystemImage: "magnifyingglass",
                        onCommit: { model.searchIpBans() }
                    )
                    .frame(width: 210)

                    AppButton(
                        title: "查询",
                        systemImage: "magnifyingglass",
                        kind: .secondary,
                        isLoading: model.ipBanLoading
                    ) {
                        model.searchIpBans()
                    }
                }

                if let err = model.ipBanError, !err.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(AppTheme.danger)
                        Text(L(err))
                            .font(.system(size: 11.5))
                            .foregroundColor(AppTheme.danger)
                        Spacer()
                    }
                    .padding(10)
                    .background(AppTheme.dangerSoft(dark))
                    .cornerRadius(controlRadius)
                }

                if model.ipBanLoading && model.ipBans.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView(L("加载封禁记录…"))
                            .padding(.vertical, 20)
                        Spacer()
                    }
                } else if model.ipBans.isEmpty {
                    HStack {
                        Spacer()
                        VStack(spacing: 6) {
                            Image(systemName: "checkmark.shield")
                                .font(.system(size: 20))
                                .foregroundColor(AppTheme.textTertiary(dark))
                            Text(L("暂无匹配的 IP 封禁记录"))
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.textTertiary(dark))
                        }
                        .padding(.vertical, 20)
                        Spacer()
                    }
                } else {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Text(L("IP 地址")).frame(width: 150, alignment: .leading)
                            Text(L("状态")).frame(width: 72, alignment: .leading)
                            Text(L("原因 / 来源")).frame(maxWidth: .infinity, alignment: .leading)
                            Text(L("封禁时间")).frame(width: 140, alignment: .leading)
                            Text(L("操作")).frame(width: 80, alignment: .trailing)
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(AppTheme.textTertiary(dark))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(AppTheme.sidebarHover(dark))

                        ForEach(Array(model.ipBans.enumerated()), id: \.element.id) { idx, item in
                            Rectangle().fill(AppTheme.border(dark)).frame(height: 1)
                            ipBanRow(item, striped: idx % 2 == 1)
                        }
                    }
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(AppTheme.border(dark), lineWidth: 1)
                    )
                }
            }
            .padding(14)

            if model.ipBanTotal > model.ipBanPageSize {
                HStack(spacing: 10) {
                    Text(L("第 \(model.ipBanPage) / \(model.ipBanTotalPages) 页 · 共 \(model.ipBanTotal) 条"))
                        .font(.system(size: 11.5))
                        .foregroundColor(AppTheme.textTertiary(dark))
                    Spacer()
                    AppButton(
                        title: "上一页",
                        systemImage: "chevron.left",
                        kind: .secondary,
                        enabled: model.ipBanPage > 1 && !model.ipBanLoading
                    ) {
                        model.goIpBanPage(model.ipBanPage - 1)
                    }
                    AppButton(
                        title: "下一页",
                        systemImage: "chevron.right",
                        kind: .secondary,
                        enabled: model.ipBanPage < model.ipBanTotalPages && !model.ipBanLoading
                    ) {
                        model.goIpBanPage(model.ipBanPage + 1)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(AppTheme.sidebarHover(dark))
                .overlay(Rectangle().fill(AppTheme.border(dark)).frame(height: 1), alignment: .top)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(AppTheme.sidebarBg(dark))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppTheme.border(dark), lineWidth: 1)
        )
        .cornerRadius(8)
    }

    private func ipBanRow(_ item: IpBanRecord, striped: Bool) -> some View {
        HStack(spacing: 10) {
            Text(L(item.ipAddress.isEmpty ? "—" : item.ipAddress))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(AppTheme.navIcon(dark))
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)

            StatusBadge(
                text: item.isActive ? "封禁中" : "已解封",
                tone: item.isActive ? .danger : .success
            )
            .frame(width: 72, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(L(item.reason.isEmpty ? "—" : item.reason))
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.sidebarText(dark))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if !item.source.isEmpty {
                        Text(L("来源: \(item.source)"))
                    }
                    if !item.operatorName.isEmpty {
                        Text(L("操作人: \(item.operatorName)"))
                    }
                    if !item.isActive && !item.unbanTime.isEmpty {
                        Text(L("解封: \(item.unbanTime)"))
                    }
                }
                .font(.system(size: 10.5))
                .foregroundColor(AppTheme.textTertiary(dark))
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(L(item.createTime.isEmpty ? "—" : item.createTime))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(AppTheme.textSecondary(dark))
                .lineLimit(1)
                .frame(width: 140, alignment: .leading)

            HStack {
                Spacer(minLength: 0)
                if item.isActive {
                    AppButton(
                        title: "解封",
                        kind: .secondary,
                        isLoading: model.ipBanBusyId == item.id
                    ) {
                        model.unbanRecord(item)
                    }
                } else {
                    Text("—")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textTertiary(dark))
                }
            }
            .frame(width: 80, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, appearance.density.rowPadding)
        .background(striped ? AppTheme.sidebarHover(dark).opacity(0.45) : Color.clear)
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(AppTheme.danger)
            Text(L(text)).font(.system(size: 12))
            Spacer()
            Button(L("重试")) { Task { await model.reload() } }
                .buttonStyle(PlainButtonStyle())
        }
        .foregroundColor(AppTheme.danger)
        .padding(12)
        .background(AppTheme.danger.opacity(0.1))
        .cornerRadius(8)
    }
}

// MARK: - MFA 绑定向导弹窗（方案 1：独立模态向导，保持主卡片紧凑等高）

struct MfaSetupSheet: View {
    @ObservedObject var model: SecuritySettingsViewModel
    @EnvironmentObject private var appearance: AppearanceController

    private var dark: Bool { appearance.isDarkEffective }

    var body: some View {
        AppSheetChrome(
            title: "MFA 绑定向导",
            subtitle: "使用 Google Authenticator / 微软 Authenticator 扫码",
            systemImage: "smartphone",
            width: 480,
            height: 490,
            scrollableContent: true,
            onClose: { model.isMfaSheetPresented = false },
            footer: {
                HStack {
                    Text(L("提示：未完成步骤 3 动态码验证直接关闭不会激活 MFA"))
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textTertiary(dark))
                    Spacer()
                    AppButton(title: "关闭", kind: .secondary) {
                        model.isMfaSheetPresented = false
                    }
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    // 步骤 1：扫码绑定
                    VStack(alignment: .center, spacing: 6) {
                        Text(L("步骤 1：打开手机认证器 App 扫描二维码"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(dark ? Color.white.opacity(0.95) : Color.primary)

                        if let img = SecuritySettingsJSON.qrImage(from: model.mfa.qrCodeBase64) {
                            Image(nsImage: img)
                                .resizable()
                                .interpolation(.none)
                                .frame(width: 115, height: 115)
                                .cornerRadius(6)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(AppTheme.border(dark), lineWidth: 1)
                                )
                        } else {
                            ProgressView()
                                .frame(width: 115, height: 115)
                        }

                        Text(L("支持 Google Authenticator、Microsoft Authenticator、1Password 等"))
                            .font(.system(size: 10.5))
                            .foregroundColor(AppTheme.textTertiary(dark))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(8)
                    .background(AppTheme.sidebarHover(dark))
                    .cornerRadius(8)

                    // 步骤 2：手动密钥复制
                    if !model.mfa.secretKey.isEmpty {
                        FormFieldRow(label: "步骤 2：若无法扫码，可手动复制密钥录入") {
                            HStack(spacing: 8) {
                                AppTextField(text: .constant(model.mfa.secretKey), placeholder: "—")
                                    .disabled(true)
                                AppButton(
                                    title: "复制",
                                    systemImage: "doc.on.doc",
                                    kind: .secondary
                                ) {
                                    model.copyMfaSecret()
                                }
                            }
                        }
                    }

                    // 步骤 3：验证并启用
                    FormFieldRow(label: "步骤 3：输入认证器显示的 6 位动态验证码完成激活") {
                        HStack(spacing: 8) {
                            AppTextField(
                                text: Binding(
                                    get: { model.mfa.verifyCode },
                                    set: { model.setMfaVerifyCode($0) }
                                ),
                                placeholder: "6 位数字",
                                leadingSystemImage: "number",
                                onCommit: { model.verifyMfa() }
                            )
                            AppButton(
                                title: "验证并启用",
                                systemImage: "checkmark",
                                kind: .info,
                                isLoading: model.savingKey == "mfaVerify",
                                enabled: model.mfa.verifyCode.trimmingCharacters(in: .whitespacesAndNewlines).count == 6
                            ) {
                                model.verifyMfa()
                            }
                        }
                    }
                }
            }
        )
    }
}
