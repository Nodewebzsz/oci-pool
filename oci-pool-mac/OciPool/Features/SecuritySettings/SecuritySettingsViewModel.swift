import Foundation
import Combine
import AppKit

/// ViewModel for Web `/system/settings` (安全管理).
@MainActor
final class SecuritySettingsViewModel: ObservableObject {

    @Published var currentUsername: String = ""
    @Published var siteLogoName: String = "OCI-POOL"
    @Published var currentPassword: String = ""
    @Published var newUsername: String = ""
    @Published var newPassword: String = ""
    @Published var confirmPassword: String = ""

    @Published var github = GithubOAuthForm()
    @Published var google = GoogleOAuthForm()
    @Published var mfa = MfaForm()
    @Published var turnstile = TurnstileForm()
    @Published var channelNotifyEnabled = false
    @Published var isMfaSheetPresented = false

    // Telegram Private Login Recovery (/unlock_login)
    @Published var telegramRecovery = TelegramRecoveryStatus()
    @Published private(set) var telegramRecoveryLoading = false
    @Published private(set) var revealedRecoveryCode: String?
    @Published private(set) var revealedRecoveryDelivered = false

    // Stealth IP Whitelist
    @Published var ipWhitelist = IpWhitelistSnapshot()
    @Published var whitelistNewCidr: String = ""
    @Published var whitelistNewRemark: String = ""
    @Published var showWhitelistBlockedLogs: Bool = false
    @Published private(set) var ipWhitelistLoading = false
    @Published private(set) var ipWhitelistError: String?

    // IP Ban Management (P0)
    @Published private(set) var ipBans: [IpBanRecord] = []
    @Published private(set) var ipBanTotal: Int = 0
    @Published var ipBanPage: Int = 1
    let ipBanPageSize: Int = 10
    @Published var ipBanStatusFilter: IpBanStatusFilter = .all
    @Published var ipBanSearch: String = ""
    @Published private(set) var ipBanLoading = false
    @Published private(set) var ipBanError: String?
    @Published var manualBanIp: String = ""
    @Published var manualBanReason: String = ""
    @Published private(set) var ipBanBusyId: String?

    @Published private(set) var isLoading = false
    @Published private(set) var savingKey: String?
    @Published private(set) var errorText: String?

    private let session: AppSession
    private var service: SecuritySettingsService { SecuritySettingsService(baseURL: session.serverURL) }

    init(session: AppSession = .shared) {
        self.session = session
    }

    func start() {
        Task { await reload() }
    }

    func reload() async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            let snap = try await service.fetchConfigs()
            apply(snap)
        } catch {
            errorText = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
        await loadTelegramRecovery()
        await loadIpWhitelist()
        await loadIpBans(page: ipBanPage)
    }

    private func apply(_ snap: SecuritySettingsSnapshot) {
        currentUsername = snap.currentUsername
        siteLogoName = snap.siteLogoName
        github = snap.github
        google = snap.google
        mfa = snap.mfa
        turnstile = snap.turnstile
        channelNotifyEnabled = snap.channelNotifyEnabled
        currentPassword = ""
        newUsername = ""
        newPassword = ""
        confirmPassword = ""
        if !snap.siteLogoName.isEmpty {
            session.applySiteName(snap.siteLogoName)
        }
        if !snap.currentUsername.isEmpty {
            session.applyRemoteUsername(snap.currentUsername)
        }
    }

    // MARK: - Account

    func saveLogo() {
        Task { await performSaveLogo() }
    }

    private func performSaveLogo() async {
        let name = siteLogoName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            ToastCenter.shared.error("Logo 名称不能为空")
            return
        }
        guard AppAlert.confirm(title: "保存 Logo", message: "将站点 Logo 名称更新为「\(name)」？") else { return }
        savingKey = "logo"
        defer { savingKey = nil }
        do {
            try await LoadingHUD.shared.during {
                try await service.updateLogoName(name)
            }
            session.applySiteName(name)
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    /// Keep MFA verify field to at most 6 digits (align Web input filter).
    func setMfaVerifyCode(_ raw: String) {
        let digits = raw.filter { $0.isNumber }
        mfa.verifyCode = String(digits.prefix(6))
    }

    func copyMfaSecret() {
        let key = mfa.secretKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            ToastCenter.shared.error("暂无 MFA 密钥可复制")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(key, forType: .string)
        AppAlert.info(title: "已复制", message: "MFA 密钥已复制到剪贴板")
    }

    func updateAccount() {
        Task { await performUpdateAccount() }
    }

    private func performUpdateAccount() async {
        let cur = currentPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        let nu = newUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let np = newPassword
        let cp = confirmPassword

        guard !cur.isEmpty else {
            ToastCenter.shared.error("请输入当前密码")
            return
        }
        guard !nu.isEmpty || !np.isEmpty else {
            ToastCenter.shared.error("请至少修改用户名或密码")
            return
        }
        if !np.isEmpty, np != cp {
            ToastCenter.shared.error("两次输入的新密码不一致")
            return
        }
        guard AppAlert.confirm(title: "确认更新", message: "确定保存账号安全修改？") else { return }

        savingKey = "account"
        defer { savingKey = nil }
        do {
            try await LoadingHUD.shared.during {
                try await service.updateAccount(
                    currentPassword: cur,
                    newUsername: nu.isEmpty ? nil : nu,
                    newPassword: np.isEmpty ? nil : np
                )
            }
            if !np.isEmpty {
                AppAlert.info(title: "密码已更新", message: "请使用新密码重新登录")
                await session.logout()
            } else {
                if !nu.isEmpty {
                    session.applyRemoteUsername(nu)
                    currentUsername = nu
                }
                newUsername = ""
                currentPassword = ""
                newPassword = ""
                confirmPassword = ""
            }
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: - GitHub

    func fetchGithubId() {
        Task { await performFetchGithubId() }
    }

    private func performFetchGithubId() async {
        let name = github.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            ToastCenter.shared.error("请输入 GitHub 用户名")
            return
        }
        savingKey = "githubFetch"
        defer { savingKey = nil }
        do {
            let result = try await LoadingHUD.shared.during {
                try await service.fetchGithubUserId(username: name)
            }
            github.githubId = result.id
            github.username = result.login
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func saveGithub() {
        Task { await performSaveGithub() }
    }

    private func performSaveGithub() async {
        if github.githubId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ToastCenter.shared.error("请先获取 GitHub ID")
            return
        }
        if github.clientId.isEmpty || github.clientSecret.isEmpty || github.redirectUri.isEmpty {
            ToastCenter.shared.error("请填写 Client ID / Secret / 回调地址")
            return
        }
        guard AppAlert.confirm(title: "确认更新", message: "保存 GitHub 登录配置？") else { return }
        savingKey = "github"
        defer { savingKey = nil }
        do {
            try await LoadingHUD.shared.during {
                try await service.updateGithub(github)
            }
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: - Google

    func saveGoogle() {
        Task { await performSaveGoogle() }
    }

    private func performSaveGoogle() async {
        if google.enabled, google.email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ToastCenter.shared.error("启用时请填写 Google 邮箱")
            return
        }
        if google.clientId.isEmpty || google.clientSecret.isEmpty || google.redirectUri.isEmpty {
            ToastCenter.shared.error("请填写 Client ID / Secret / 回调地址")
            return
        }
        guard AppAlert.confirm(title: "确认更新", message: "保存 Google 登录配置？") else { return }
        savingKey = "google"
        defer { savingKey = nil }
        do {
            try await LoadingHUD.shared.during {
                try await service.updateGoogle(google)
            }
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: - MFA

    func saveMfa() {
        Task { await performSaveMfa() }
    }

    private func performSaveMfa() async {
        let tip = mfa.enabled ? "启用后登录将要求二次验证" : "关闭后将不再要求 MFA"
        guard AppAlert.confirm(title: "确认更新 MFA", message: tip) else { return }
        savingKey = "mfa"
        defer { savingKey = nil }
        do {
            try await LoadingHUD.shared.during {
                try await service.updateMfa(enabled: mfa.enabled, issuer: mfa.issuer)
            }
            await reload()
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func openMfaWizard() {
        if mfa.secretKey.isEmpty {
            Task {
                savingKey = "mfaRegen"
                defer { savingKey = nil }
                do {
                    try await LoadingHUD.shared.during {
                        try await service.regenerateMfaSecret()
                    }
                    await reload()
                    isMfaSheetPresented = true
                } catch {
                    ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
                }
            }
        } else {
            isMfaSheetPresented = true
        }
    }

    func regenerateMfa() {
        Task { await performRegenerateMfa() }
    }

    private func performRegenerateMfa() async {
        guard AppAlert.confirm(
            title: "重新生成密钥",
            message: "旧密钥将失效，需要在验证器中重新扫码绑定"
        ) else { return }
        savingKey = "mfaRegen"
        defer { savingKey = nil }
        do {
            try await LoadingHUD.shared.during {
                try await service.regenerateMfaSecret()
            }
            await reload()
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func deleteMfa() {
        Task { await performDeleteMfa() }
    }

    private func performDeleteMfa() async {
        guard AppAlert.confirm(
            title: "删除 MFA",
            message: "将完全移除多因子认证配置，建议谨慎操作",
            confirmTitle: "删除",
            style: .critical
        ) else { return }
        savingKey = "mfaDelete"
        defer { savingKey = nil }
        do {
            try await LoadingHUD.shared.during {
                try await service.deleteMfaConfig()
            }
            await reload()
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func verifyMfa() {
        Task { await performVerifyMfa() }
    }

    private func performVerifyMfa() async {
        let code = mfa.verifyCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            ToastCenter.shared.error("请输入 6 位验证码")
            return
        }
        guard code.range(of: #"^\d{6}$"#, options: .regularExpression) != nil else {
            ToastCenter.shared.error("验证码格式错误，请输入 6 位数字")
            return
        }
        savingKey = "mfaVerify"
        defer { savingKey = nil }
        do {
            try await LoadingHUD.shared.during {
                _ = try await service.verifyMfaCode(code)
                // 第三步验证通过，正式激活保存启用
                mfa.enabled = true
                try await service.updateMfa(enabled: true, issuer: mfa.issuer)
            }
            mfa.verifyCode = ""
            isMfaSheetPresented = false
            await reload()
            ToastCenter.shared.success("MFA 验证通过并已激活启用")
        } catch {
            mfa.verifyCode = ""
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: - Turnstile / Channel

    func saveTurnstile() {
        Task { await performSaveTurnstile() }
    }

    private func performSaveTurnstile() async {
        if turnstile.enabled,
           turnstile.siteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || turnstile.secretKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ToastCenter.shared.error("启用时请填写 Site Key 与 Secret Key")
            return
        }
        guard AppAlert.confirm(title: "确认更新", message: "保存 Turnstile 人机验证配置？") else { return }
        savingKey = "turnstile"
        defer { savingKey = nil }
        do {
            try await LoadingHUD.shared.during {
                try await service.updateTurnstile(turnstile)
            }
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func saveChannelNotify() {
        Task { await performSaveChannelNotify() }
    }

    private func performSaveChannelNotify() async {
        let tip = channelNotifyEnabled
            ? "开启后将向频道上报开机成功事件（仅机型/区域）"
            : "关闭后将不再上报频道通知"
        guard AppAlert.confirm(title: "确认更新", message: tip) else { return }
        savingKey = "channel"
        defer { savingKey = nil }
        do {
            try await LoadingHUD.shared.during {
                try await service.updateChannelNotify(enabled: channelNotifyEnabled)
            }
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: - IP Ban Management

    var ipBanTotalPages: Int {
        max(1, Int(ceil(Double(ipBanTotal) / Double(ipBanPageSize))))
    }

    func loadIpBans(page: Int? = nil) async {
        let targetPage = max(1, page ?? ipBanPage)
        ipBanLoading = true
        ipBanError = nil
        defer { ipBanLoading = false }
        do {
            let res = try await service.fetchIpBans(
                page: targetPage,
                size: ipBanPageSize,
                status: ipBanStatusFilter.rawValue,
                ip: ipBanSearch
            )
            ipBans = res.items
            ipBanTotal = res.total
            ipBanPage = res.page
        } catch {
            ipBanError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    func searchIpBans() {
        Task { await loadIpBans(page: 1) }
    }

    func setIpBanStatusFilter(_ filter: IpBanStatusFilter) {
        guard ipBanStatusFilter != filter else { return }
        ipBanStatusFilter = filter
        Task { await loadIpBans(page: 1) }
    }

    func goIpBanPage(_ page: Int) {
        let clamped = min(max(1, page), ipBanTotalPages)
        Task { await loadIpBans(page: clamped) }
    }

    func manualBan() {
        Task { await performManualBan() }
    }

    private func performManualBan() async {
        let ip = manualBanIp.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason = manualBanReason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ip.isEmpty else {
            ToastCenter.shared.error("请输入有效的 IPv4 或 IPv6 地址")
            return
        }
        guard AppAlert.confirm(
            title: "封禁 IP",
            message: "确认封禁 IP「\(ip)」？封禁后该地址将无法访问登录与受保护接口。",
            confirmTitle: "封禁"
        ) else { return }
        savingKey = "manualBan"
        defer { savingKey = nil }
        do {
            let msg = try await LoadingHUD.shared.during {
                try await service.banIp(ip: ip, reason: reason)
            }
            ToastCenter.shared.success(msg)
            manualBanIp = ""
            manualBanReason = ""
            await loadIpBans(page: 1)
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func unbanRecord(_ record: IpBanRecord) {
        Task { await performUnbanRecord(record) }
    }

    private func performUnbanRecord(_ record: IpBanRecord) async {
        guard AppAlert.confirm(
            title: "解除封禁",
            message: "确认解除 IP「\(record.ipAddress)」的封禁状态？",
            confirmTitle: "解封"
        ) else { return }
        ipBanBusyId = record.id
        defer { ipBanBusyId = nil }
        do {
            let msg = try await service.unbanIp(id: record.id)
            ToastCenter.shared.success(msg)
            await loadIpBans(page: ipBanPage)
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: - Stealth IP Whitelist

    func loadIpWhitelist() async {
        ipWhitelistLoading = true
        ipWhitelistError = nil
        defer { ipWhitelistLoading = false }
        do {
            ipWhitelist = try await service.fetchIpWhitelist()
        } catch {
            ipWhitelistError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    func saveIpWhitelistToggle() {
        Task { await performSaveIpWhitelist(entries: ipWhitelist.entries, successMsg: ipWhitelist.enabled ? "隐身白名单已启用并生效" : "白名单配置已保存") }
    }

    func addWhitelistEntry() {
        let cidr = whitelistNewCidr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cidr.isEmpty else {
            ToastCenter.shared.error("请输入要放行的 IP 或 CIDR")
            return
        }
        if ipWhitelist.entries.contains(where: { $0.cidr.lowercased() == cidr.lowercased() }) {
            ToastCenter.shared.warn("该 IP / CIDR 已存在于白名单中")
            return
        }
        let remark = whitelistNewRemark.trimmingCharacters(in: .whitespacesAndNewlines)
        var nextEntries = ipWhitelist.entries
        nextEntries.append(IpWhitelistEntry(cidr: cidr, remark: remark, createdAt: ""))
        Task {
            let ok = await performSaveIpWhitelist(entries: nextEntries, successMsg: "已添加白名单规则")
            if ok {
                whitelistNewCidr = ""
                whitelistNewRemark = ""
            }
        }
    }

    func removeWhitelistEntry(_ entry: IpWhitelistEntry) {
        let message = ipWhitelist.enabled
            ? "当前白名单处于启用状态，移除「\(entry.cidr)」后对应来源将被静默拦截（系统仍会保护当前访问 IP 防止误锁）。确认移除？"
            : "确认从白名单移除「\(entry.cidr)」？"
        guard AppAlert.confirm(title: "移除白名单规则", message: message, confirmTitle: "移除") else { return }
        let nextEntries = ipWhitelist.entries.filter { $0.cidr != entry.cidr }
        Task {
            _ = await performSaveIpWhitelist(entries: nextEntries, successMsg: "已移除白名单规则")
        }
    }

    func addCurrentIpToWhitelist() {
        Task {
            savingKey = "whitelistAddCurrent"
            defer { savingKey = nil }
            do {
                ipWhitelist = try await service.addCurrentIpToWhitelist()
                ToastCenter.shared.success("已将当前 IP 加入白名单")
            } catch {
                ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    func clearWhitelistLogs() {
        Task {
            do {
                ipWhitelist = try await service.clearIpWhitelistLogs()
                ToastCenter.shared.success("拦截记录已清空")
            } catch {
                ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    @discardableResult
    private func performSaveIpWhitelist(entries: [IpWhitelistEntry], successMsg: String) async -> Bool {
        savingKey = "whitelistSave"
        defer { savingKey = nil }
        do {
            ipWhitelist = try await service.saveIpWhitelist(
                enabled: ipWhitelist.enabled,
                allowLoopback: ipWhitelist.allowLoopback,
                entries: entries
            )
            ToastCenter.shared.success(successMsg)
            return true
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
            return false
        }
    }

    // MARK: - Telegram Private Login Recovery (/unlock_login)

    func loadTelegramRecovery() async {
        telegramRecoveryLoading = true
        defer { telegramRecoveryLoading = false }
        do {
            telegramRecovery = try await service.fetchTelegramRecoveryStatus()
        } catch {
            // 静默回退，避免未升级后端阻塞页面加载
        }
    }

    func rotateTelegramRecovery() {
        Task {
            savingKey = "tgRecoveryRotate"
            defer { savingKey = nil }
            do {
                let res = try await service.rotateTelegramRecoveryCode(sendToTelegram: true)
                telegramRecovery = res.status
                revealedRecoveryCode = res.recoveryCode
                revealedRecoveryDelivered = res.telegramDelivered
                ToastCenter.shared.success(L("已生成新的一次性恢复码"))
            } catch {
                ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    func revokeTelegramRecovery() {
        guard AppAlert.confirm(
            title: L("作废登录恢复码"),
            message: L("确认立即作废当前已签发的一次性恢复码？作废后需重新生成（或等待锁定自动下发）方可使用 /unlock_login。"),
            confirmTitle: L("确认作废"),
            style: .critical
        ) else { return }
        Task {
            savingKey = "tgRecoveryRevoke"
            defer { savingKey = nil }
            do {
                telegramRecovery = try await service.revokeTelegramRecoveryCode()
                revealedRecoveryCode = nil
                revealedRecoveryDelivered = false
                ToastCenter.shared.success(L("已作废当前恢复码"))
            } catch {
                ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    func copyRevealedRecoveryCode() {
        guard let code = revealedRecoveryCode, !code.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        ToastCenter.shared.success(L("已复制恢复码"))
    }

    func dismissRevealedRecoveryCode() {
        revealedRecoveryCode = nil
        revealedRecoveryDelivered = false
    }
}
