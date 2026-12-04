import SwiftUI

/// 18 · 消息通知与安全风控页（Telegram / Bark / 钉钉 / 飞书 + 真实 TOTP MFA + TG 恢复状态 + IP 白名单与封禁管理弹窗）
struct NotifySecurityHubView: View {
    enum Tab: String, CaseIterable, Hashable {
        case notify
        case security
    }

    let session: AppSession
    let palette: AppPalette

    @State private var tab: Tab
    @State private var securityOverview = NotifySecurityBackendService.SecurityOverviewModel()
    @State private var telegramRecovery = NotifySecurityBackendService.TelegramRecoveryModel()
    @State private var ipWhitelistDetail = NotifySecurityBackendService.IpWhitelistDetailModel()
    @State private var ipBans: [NotifySecurityBackendService.IpBanItemModel] = []
    @State private var channelDetails: [String: NotifySecurityBackendService.NotifyChannelDetail] = [:]
    @State private var isLoadingDetails: Bool = false
    @State private var detailsLoaded: Bool = false
    @State private var editingChannel: NotifyChannelItem? = nil
    @State private var showWhitelistSheet: Bool = false
    @State private var isUpdatingMfa: Bool = false

    init(session: AppSession, palette: AppPalette, initialTab: Tab = .notify) {
        self.session = session
        self.palette = palette
        _tab = State(initialValue: initialTab)
    }

    private func tabTitle(_ t: Tab) -> String {
        switch t {
        case .notify:
            let onCount = session.notifyChannels.filter(\.enabled).count
            let total = session.notifyChannels.count
            return total > 0 ? "消息通知 (\(onCount)/\(total))" : "消息通知"
        case .security:
            return "安全与风控"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OciSegmentedControl(
                    items: Tab.allCases,
                    selection: $tab,
                    title: { tabTitle($0) },
                    icon: { $0 == .notify ? "bell" : "checkmark.shield" },
                    palette: palette
                )

                if tab == .notify {
                    notifySection
                } else {
                    securitySection
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("通知与安全风控"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("测试推送")) {
                    if session.isDemoMode {
                        session.toast.show("已向全部已启用渠道发送测试推送消息")
                    } else {
                        Task {
                            let svc = NotifySecurityBackendService(baseURL: session.serverURL, client: session.apiClient)
                            let target = session.notifyChannels.first(where: \.enabled)?.id ?? "telegram"
                            do {
                                let msg = try await svc.testChannel(target)
                                session.toast.show(msg)
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    }
                }
                .font(.system(size: 13, weight: .semibold))
            }
        }
        .sheet(item: $editingChannel) { ch in
            let detail = channelDetails[ch.id] ?? NotifySecurityBackendService.NotifyChannelDetail(id: ch.id, enabled: ch.enabled)
            NotifyChannelConfigSheet(
                session: session,
                palette: palette,
                channelName: ch.name,
                initialDetail: detail
            ) {
                await reloadAll()
            }
        }
        .sheet(isPresented: $showWhitelistSheet) {
            IpWhitelistAndBansSheet(
                session: session,
                palette: palette,
                initialWhitelist: ipWhitelistDetail,
                initialBans: ipBans
            ) {
                await reloadAll()
            }
        }
        .task {
            await reloadAll()
        }
        .refreshable {
            await reloadAll()
        }
    }

    // MARK: - 1. 消息通知渠道

    @ViewBuilder
    private var notifySection: some View {
        let isInitialNotifyLoading = (session.isInitialLoading(.notifySecurity) || (isLoadingDetails && !detailsLoaded && !session.isDemoMode)) && session.notifyChannels.isEmpty
        OciSectionHeader(
            title: "推送渠道（抢机成功 / 告警 / 登录验证码）",
            trailingText: isInitialNotifyLoading ? "加载中…" : "● \(session.notifyChannels.filter(\.enabled).count) 路就绪",
            palette: palette
        )
        if isInitialNotifyLoading {
            OciSkeletonCardList(count: 3, lineCount: 2, palette: palette)
        } else if session.notifyChannels.isEmpty {
            OciEmptyStateCard(
                systemImage: "bell.slash",
                title: "暂无已配置的消息通知渠道",
                subtitle: "下拉刷新可重新同步服务端 Telegram / Bark / 钉钉 / 飞书配置。",
                palette: palette
            )
        } else {
            ForEach(session.notifyChannels.indices, id: \.self) { idx in
                let ch = session.notifyChannels[idx]
                OciCard(palette: palette, padding: 13) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 10) {
                            Image(systemName: ch.systemImage)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(channelTint(ch.id))
                                .frame(width: 36, height: 36)
                                .background(channelBg(ch.id))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L(ch.name))
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(L(ch.subtitle))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Toggle(L(ch.name), isOn: Binding(
                                get: { session.notifyChannels[idx].enabled },
                                set: { val in
                                    session.notifyChannels[idx].enabled = val
                                    toggleChannelEnabled(ch: ch, enabled: val)
                                }
                            ))
                            .labelsHidden()
                            .tint(palette.success)
                        }

                        Divider().overlay(palette.border.opacity(0.7))
                        HStack {
                            Text(L(ch.eventsLabel))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                            Spacer()
                            Button(L(isLoadingDetails && !detailsLoaded && !session.isDemoMode ? "加载中…" : "参数配置 ›")) {
                                editingChannel = ch
                            }
                            .disabled(isLoadingDetails && !detailsLoaded && !session.isDemoMode)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isLoadingDetails && !detailsLoaded && !session.isDemoMode ? palette.textTertiary : palette.accent)
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 2. 安全与风控（全部真实对接 /api/system/securitySettingsConfigs & /api/security/*）

    @ViewBuilder
    private var securitySection: some View {
        OciSectionHeader(
            title: "身份认证与 IP 风控策略",
            systemImage: "checkmark.shield",
            trailingText: securityOverview.currentUsername.isEmpty ? nil : "当前用户：\(securityOverview.currentUsername)",
            palette: palette
        )
        OciCard(palette: palette, padding: 0) {
            VStack(spacing: 0) {
                // TOTP MFA 开关（直连 /api/system/updateMfaConfig）
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("TOTP 双因素认证 (MFA)"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Text(L("发行方：\(securityOverview.mfaIssuer) · 登录校验 6 位动态口令"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    Toggle(L("TOTP 双因素认证 (MFA)"), isOn: Binding(
                        get: { securityOverview.mfaEnabled },
                        set: { val in
                            securityOverview.mfaEnabled = val
                            toggleMfa(enabled: val)
                        }
                    ))
                    .labelsHidden()
                    .tint(palette.success)
                    .disabled(isUpdatingMfa)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider().overlay(palette.border)

                // Telegram 恢复通道真实状态（直连 /api/security/telegram-recovery/status）
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Telegram 私聊登录恢复"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        let tgSub: String = {
                            if session.isDemoMode { return "已绑定私聊 · 存在有效恢复码" }
                            if !telegramRecovery.telegramEnabled { return "需先在消息通知中启用 Telegram Bot" }
                            let chat = telegramRecovery.boundChatIdMasked.isEmpty ? "私聊就绪" : "Chat \(telegramRecovery.boundChatIdMasked)"
                            return telegramRecovery.hasActiveCode ? "\(chat) · 已签发恢复码" : "\(chat) · 未签发恢复码"
                        }()
                        Text(L(tgSub))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    StatusPill(
                        text: (session.isDemoMode || telegramRecovery.telegramPrivateChatValid) ? "可用" : "未就绪",
                        tone: (session.isDemoMode || telegramRecovery.telegramPrivateChatValid) ? .success : .neutral,
                        palette: palette
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider().overlay(palette.border)

                // Turnstile 人机校验状态
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Cloudflare Turnstile 人机校验"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Text(L("登录防机器人与暴力撞库保护"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    StatusPill(
                        text: securityOverview.turnstileEnabled ? "已启用" : "未启用",
                        tone: securityOverview.turnstileEnabled ? .teal : .neutral,
                        palette: palette
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                Divider().overlay(palette.border)

                // IP 白名单与爆破封禁（打开交互式管理弹窗）
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("IP 白名单与爆破封禁"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        let activeBanCount = ipBans.filter(\.isActive).count
                        let wlDesc = session.ipWhitelistSummary.isEmpty ? "点击查看白名单与封禁记录" : session.ipWhitelistSummary
                        Text(L(activeBanCount > 0 ? "\(wlDesc) · 封禁中 \(activeBanCount) 个" : wlDesc))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    Button(L("管理 ›")) {
                        showWhitelistSheet = true
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: - 数据与操作

    private func reloadAll() async {
        guard !session.isDemoMode else {
            await session.loadNotifySecurityData()
            detailsLoaded = true
            securityOverview = NotifySecurityBackendService.SecurityOverviewModel(
                currentUsername: "admin",
                mfaEnabled: true,
                mfaIssuer: "OCI-Pool Verify",
                channelNotifyEnabled: true,
                turnstileEnabled: false
            )
            return
        }
        isLoadingDetails = true
        defer { isLoadingDetails = false }
        let svc = NotifySecurityBackendService(baseURL: session.serverURL, client: session.apiClient)
        // 单次原子拉取通知配置详情并同步渠道列表开关，彻底消除详情尚未回填就允许编辑的竞态窗口
        if let details = try? await svc.fetchNotifyDetails() {
            channelDetails = details
            detailsLoaded = true
            let tgOn = details["telegram"]?.enabled ?? false
            let barkOn = details["bark"]?.enabled ?? false
            let dingOn = details["dingtalk"]?.enabled ?? false
            let feishuOn = details["feishu"]?.enabled ?? false
            session.notifyChannels = [
                NotifyChannelItem(id: "telegram", name: "Telegram Bot", subtitle: "双向指令 · 抢机成功与登录验证码", eventsLabel: "开机 / 告警 / 验证码", systemImage: "paperplane.fill", enabled: tgOn),
                NotifyChannelItem(id: "bark", name: "Bark iOS 推送", subtitle: "原生 APNs 即时触达", eventsLabel: "开机成功 / 异常掉线", systemImage: "bell.badge.fill", enabled: barkOn),
                NotifyChannelItem(id: "dingtalk", name: "钉钉群机器人", subtitle: "Webhook 加签推送", eventsLabel: "巡检摘要 / 故障告警", systemImage: "message.fill", enabled: dingOn),
                NotifyChannelItem(id: "feishu", name: "飞书群机器人", subtitle: "卡片消息通知", eventsLabel: "运维审计 / 账单告警", systemImage: "bird.fill", enabled: feishuOn)
            ]
        } else {
            await session.loadNotifySecurityData()
        }
        async let sec = try? svc.fetchSecurityOverview()
        async let tgRec = try? svc.fetchTelegramRecoveryStatus()
        async let wl = try? svc.fetchIpWhitelistDetail()
        async let bans = try? svc.fetchIpBans()
        if let s = await sec { securityOverview = s }
        if let r = await tgRec { telegramRecovery = r }
        if let w = await wl {
            ipWhitelistDetail = w
            session.ipWhitelistSummary = w.enabled
                ? "IP 白名单已启用（共 \(w.entries.count) 条规则）"
                : "IP 白名单未启用（已存 \(w.entries.count) 条）"
        }
        if let b = await bans { ipBans = b }
    }

    private func toggleChannelEnabled(ch: NotifyChannelItem, enabled: Bool) {
        if session.isDemoMode {
            session.toast.show("\(ch.name) \(enabled ? "已启用" : "已关闭")")
            return
        }
        Task {
            var detail = channelDetails[ch.id] ?? NotifySecurityBackendService.NotifyChannelDetail(id: ch.id, enabled: enabled)
            detail.enabled = enabled
            let svc = NotifySecurityBackendService(baseURL: session.serverURL, client: session.apiClient)
            do {
                let msg = try await svc.saveNotifyDetail(detail)
                channelDetails[ch.id] = detail
                session.toast.show(msg)
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
                await reloadAll()
            }
        }
    }

    private func toggleMfa(enabled: Bool) {
        if session.isDemoMode {
            session.toast.show(enabled ? "演示模式：已启用 TOTP MFA" : "演示模式：已关闭 TOTP MFA")
            return
        }
        isUpdatingMfa = true
        Task {
            defer { isUpdatingMfa = false }
            let svc = NotifySecurityBackendService(baseURL: session.serverURL, client: session.apiClient)
            do {
                let msg = try await svc.updateMfa(enabled: enabled, issuer: securityOverview.mfaIssuer)
                session.toast.show(msg)
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
                await reloadAll()
            }
        }
    }

    private func channelTint(_ id: String) -> Color {
        switch id {
        case "telegram", "tg": return palette.info
        case "bark": return palette.accent
        case "dingtalk": return palette.teal
        default: return palette.textSecondary
        }
    }

    private func channelBg(_ id: String) -> Color {
        switch id {
        case "telegram", "tg": return palette.infoSoft
        case "bark": return palette.accentSoft
        case "dingtalk": return palette.tealSoft
        default: return palette.tile
        }
    }
}

/// IP 白名单与爆破封禁交互式管理弹窗（直连 /api/security/ip-whitelist/* & /api/system/ip-bans/*）
private struct IpWhitelistAndBansSheet: View {
    let session: AppSession
    let palette: AppPalette
    let onChanged: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var enabled: Bool
    @State private var allowLoopback: Bool
    @State private var currentIp: String
    @State private var entries: [NotifySecurityBackendService.IpWhitelistEntryModel]
    @State private var recentBlocked: [NotifySecurityBackendService.IpWhitelistBlockedModel]
    @State private var bans: [NotifySecurityBackendService.IpBanItemModel]
    @State private var newCidr: String = ""
    @State private var newRemark: String = ""
    @State private var isBusy: Bool = false

    init(
        session: AppSession,
        palette: AppPalette,
        initialWhitelist: NotifySecurityBackendService.IpWhitelistDetailModel,
        initialBans: [NotifySecurityBackendService.IpBanItemModel],
        onChanged: @escaping () async -> Void
    ) {
        self.session = session
        self.palette = palette
        self.onChanged = onChanged
        _enabled = State(initialValue: initialWhitelist.enabled)
        _allowLoopback = State(initialValue: initialWhitelist.allowLoopback)
        _currentIp = State(initialValue: initialWhitelist.currentIp)
        _entries = State(initialValue: initialWhitelist.entries)
        _recentBlocked = State(initialValue: initialWhitelist.recentBlocked)
        _bans = State(initialValue: initialBans)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 11) {
                            HStack {
                                Text(L("当前访问 IP"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Text(L(currentIp.isEmpty ? "—" : currentIp))
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.textPrimary)
                            }
                            Toggle(L("启用隐身 IP 白名单"), isOn: $enabled)
                                .tint(palette.success)
                            Toggle(L("始终放行本机回环 (127.0.0.1 / ::1)"), isOn: $allowLoopback)
                                .tint(palette.teal)

                            HStack(spacing: 8) {
                                Button(L("一键放行当前 IP")) {
                                    Task { await addCurrentIp() }
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(palette.accentSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .buttonStyle(.plain)
                                .disabled(isBusy)

                                Button(L(isBusy ? "保存中…" : "保存白名单策略")) {
                                    Task { await savePolicy() }
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.onAccent)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(palette.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .buttonStyle(.plain)
                                .disabled(isBusy)
                            }
                        }
                    }

                    // 新增 CIDR 规则
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(L("白名单规则列表（\(entries.count) 条）"))
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)

                            HStack(spacing: 8) {
                                TextField(L("IP 或 CIDR（如 1.2.3.4/32）"), text: $newCidr)
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(9)
                                    .background(palette.recessed)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                Button(L("添加")) {
                                    let cidr = newCidr.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !cidr.isEmpty else { return }
                                    if !entries.contains(where: { $0.cidr == cidr }) {
                                        entries.append(.init(cidr: cidr, remark: newRemark.isEmpty ? "手动添加" : newRemark, createdAt: ""))
                                    }
                                    newCidr = ""
                                    newRemark = ""
                                }
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.onAccent)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .background(palette.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .buttonStyle(.plain)
                            }

                            if entries.isEmpty {
                                Text(L("暂无白名单规则，启用前请先放行当前 IP 防止锁死。"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                            } else {
                                ForEach(entries) { entry in
                                    OciRecessedBox(palette: palette, padding: 9) {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(L(entry.cidr))
                                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(palette.textPrimary)
                                                if !entry.remark.isEmpty {
                                                    Text(L(entry.remark))
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(palette.textSecondary)
                                                }
                                            }
                                            Spacer()
                                            Button {
                                                entries.removeAll { $0.cidr == entry.cidr }
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.system(size: 12.5))
                                                    .foregroundStyle(palette.danger)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 封禁记录
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(L("爆破封禁记录（\(bans.count) 条）"))
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            if bans.isEmpty {
                                Text(L("暂无登录爆破封禁记录"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                            } else {
                                ForEach(bans.prefix(15)) { item in
                                    OciRecessedBox(palette: palette, padding: 9) {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(L(item.ipAddress))
                                                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                                    .foregroundStyle(palette.textPrimary)
                                                Text(L("\(item.reason.isEmpty ? "异常访问" : item.reason) · \(item.createTime)"))
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(palette.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            if item.isActive {
                                                Button(L("解封")) {
                                                    Task { await unban(item) }
                                                }
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(palette.accent)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
                                                .background(palette.accentSoft)
                                                .clipShape(Capsule())
                                                .buttonStyle(.plain)
                                            } else {
                                                StatusPill(text: "已解封", tone: .neutral, palette: palette)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("IP 白名单与封禁"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func addCurrentIp() async {
        if session.isDemoMode {
            session.toast.show("演示模式：已放行当前 IP")
            return
        }
        isBusy = true
        defer { isBusy = false }
        let svc = NotifySecurityBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let updated = try await svc.addCurrentIpToWhitelist()
            enabled = updated.enabled
            allowLoopback = updated.allowLoopback
            currentIp = updated.currentIp
            entries = updated.entries
            session.toast.show("已将当前 IP 加入白名单")
            await onChanged()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func savePolicy() async {
        if session.isDemoMode {
            session.toast.show("演示模式：已保存 IP 白名单策略")
            dismiss()
            return
        }
        isBusy = true
        defer { isBusy = false }
        let svc = NotifySecurityBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let updated = try await svc.saveIpWhitelist(enabled: enabled, allowLoopback: allowLoopback, entries: entries)
            enabled = updated.enabled
            allowLoopback = updated.allowLoopback
            entries = updated.entries
            session.toast.show("IP 白名单策略已保存")
            await onChanged()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func unban(_ item: NotifySecurityBackendService.IpBanItemModel) async {
        if session.isDemoMode {
            session.toast.show("演示模式：已解封 \(item.ipAddress)")
            return
        }
        isBusy = true
        defer { isBusy = false }
        let svc = NotifySecurityBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.unbanIp(id: item.id)
            session.toast.show(msg)
            if let fresh = try? await svc.fetchIpBans() { bans = fresh }
            await onChanged()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }
}
