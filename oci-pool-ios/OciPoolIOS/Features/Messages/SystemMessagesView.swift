import SwiftUI

/// 21 · 站内消息中心（对齐原型 21：未读数角标、全部/未读筛选、全部已读、清空确认、消息详情弹窗与关联跳转）
struct SystemMessagesView: View {
    enum FilterTab: String, CaseIterable, Hashable {
        case all = "全部消息"
        case unread = "仅看未读"
    }

    let session: AppSession
    let palette: AppPalette

    @State private var filterTab: FilterTab = .all
    @State private var messages: [SystemMessageItem] = []
    @State private var currentPage: Int = 1
    @State private var totalPages: Int = 1
    @State private var totalElements: Int = 0
    @State private var isLoading: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var isLoadingDetail: Bool = false
    @State private var isOperating: Bool = false
    @State private var selectedMessage: SystemMessageItem? = nil
    @State private var showClearAllConfirm: Bool = false
    @State private var pendingDeleteMessage: SystemMessageItem? = nil

    private var unreadCount: Int {
        session.isDemoMode
            ? messages.filter { !$0.isRead }.count
            : max(session.unreadMessageCount, messages.filter { !$0.isRead }.count)
    }

    private var displayTotalCount: Int {
        max(totalElements, messages.count)
    }

    private var visibleMessages: [SystemMessageItem] {
        switch filterTab {
        case .all: return messages
        case .unread: return messages.filter { !$0.isRead }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 13) {
                // 顶部状态汇总与全部已读/清空操作条
                OciCard(palette: palette, padding: 13) {
                    VStack(spacing: 11) {
                        HStack(spacing: 8) {
                            Image(systemName: "bell.badge.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .frame(width: 34, height: 34)
                                .background(palette.accentSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(L("系统消息通知"))
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                    if unreadCount > 0 {
                                        StatusPill(text: "\(unreadCount) 未读", tone: .danger, palette: palette, showDot: true, mono: true)
                                    } else {
                                        StatusPill(text: "全部已读", tone: .success, palette: palette)
                                    }
                                }
                                Text(L("抢机捕获、租户巡检告警与高危操作审计记录"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                        }

                        HStack(spacing: 8) {
                            OciSegmentedControl(
                                items: FilterTab.allCases,
                                selection: $filterTab,
                                title: { tab in
                                    tab == .unread ? "未读 (\(unreadCount))" : "全部 (\(displayTotalCount))"
                                },
                                palette: palette
                            )

                            Button {
                                showClearAllConfirm = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Text(L("清空"))
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(messages.isEmpty ? palette.textTertiary : palette.danger)
                                .padding(.horizontal, 11)
                                .frame(height: 36)
                                .background(messages.isEmpty ? palette.tile : palette.dangerSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .disabled(messages.isEmpty || isOperating)
                            .buttonStyle(.plain)
                        }
                    }
                }

                // 消息列表
                if isLoading && messages.isEmpty {
                    OciCard(palette: palette) {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(L("正在加载站内消息列表…"))
                                .font(.system(size: 13))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                } else if visibleMessages.isEmpty {
                    OciCard(palette: palette) {
                        VStack(spacing: 8) {
                            Image(systemName: filterTab == .unread ? "checkmark.circle" : "tray")
                                .font(.system(size: 28))
                                .foregroundStyle(palette.textTertiary)
                            Text(L(filterTab == .unread
                                 ? (currentPage < totalPages ? "已载入的 \(messages.count) 条消息中暂无未读" : "暂无未读消息")
                                 : "消息中心为空"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text(L(filterTab == .unread && currentPage < totalPages
                                 ? "较早分页中可能存在未读通知，点击下方按钮可继续向后拉取。"
                                 : "当抢机任务成功捕获实例或租户健康状态变化时，系统通知将实时汇总至此。"))
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                    }
                } else {
                    VStack(spacing: 10) {
                        ForEach(visibleMessages) { msg in
                            messageRowCard(msg)
                        }
                    }
                }

                // 分页按钮置于空态分支之外：即使前页全为已读，切到「仅看未读」仍可继续向后加载更早分页
                if !session.isDemoMode && currentPage < totalPages {
                    Button {
                        Task { await loadMoreMessages() }
                    } label: {
                        HStack(spacing: 6) {
                            if isLoadingMore {
                                ProgressView().controlSize(.small)
                            }
                            Text(L(isLoadingMore ? "正在加载更多消息…" : "加载更多（已载入 \(messages.count) / \(displayTotalCount)）"))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.border, lineWidth: 1))
                    }
                    .disabled(isLoadingMore)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("消息中心"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("全部已读")) {
                    Task { await markAllRead() }
                }
                .font(.system(size: 13, weight: .semibold))
                .disabled(unreadCount == 0 || isOperating)
            }
        }
        .task {
            await loadMessages()
        }
        .refreshable {
            await loadMessages()
        }
        .sheet(item: $selectedMessage) { msg in
            messageDetailSheet(msg)
        }
        .ociConfirmDialog(
            isPresented: $showClearAllConfirm,
            title: "清空全部站内消息？",
            message: "清空后将无法找回历史站内通知记录，不影响外部 Telegram / Bark 等推送历史。",
            confirmTitle: "确认清空全部",
            isDestructive: true,
            palette: palette
        ) {
            Task { await clearAllMessages() }
        }
        .ociConfirmDialog(
            isPresented: Binding(
                get: { pendingDeleteMessage != nil },
                set: { if !$0 { pendingDeleteMessage = nil } }
            ),
            title: "删除这条站内消息？",
            message: "删除后该条消息将从站内消息列表永久移除。",
            detailMono: pendingDeleteMessage?.subject,
            confirmTitle: "确认删除",
            isDestructive: true,
            palette: palette
        ) {
            if let target = pendingDeleteMessage {
                pendingDeleteMessage = nil
                Task { await deleteMessage(target) }
            }
        }
    }

    private func messageRowCard(_ msg: SystemMessageItem) -> some View {
        let style = badgeStyle(for: msg.messageType)
        return Button {
            openMessage(msg)
        } label: {
            OciCard(palette: palette, padding: 13, borderColor: msg.isRead ? nil : palette.accentBorder) {
                HStack(alignment: .top, spacing: 11) {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: style.icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(style.fg)
                            .frame(width: 36, height: 36)
                            .background(style.bg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        if !msg.isRead {
                            Circle()
                                .fill(palette.danger)
                                .frame(width: 8, height: 8)
                                .offset(x: 2, y: -2)
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(L(msg.subject))
                                .font(.system(size: 14, weight: msg.isRead ? .semibold : .bold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(L(msg.timeText))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(palette.textTertiary)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        Text(L(msg.content.isEmpty ? "点击查看完整消息详情" : msg.content))
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        HStack(spacing: 6) {
                            StatusPill(text: style.label, tone: style.tone, palette: palette)
                            if !msg.businessId.isEmpty {
                                Text(L(msg.businessId))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(palette.textTertiary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.textTertiary)
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                pendingDeleteMessage = msg
            } label: {
                Label(L("删除消息"), systemImage: "trash")
            }
        }
    }

    private func messageDetailSheet(_ msg: SystemMessageItem) -> some View {
        let style = badgeStyle(for: msg.messageType)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                StatusPill(text: style.label, tone: style.tone, palette: palette)
                                StatusPill(text: msg.isRead ? "已读" : "未读", tone: msg.isRead ? .neutral : .danger, palette: palette)
                                Spacer()
                                Text(L(msg.timeText))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(palette.textTertiary)
                            }
                            Text(L(msg.subject))
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Divider().overlay(palette.border.opacity(0.7))
                            if isLoadingDetail {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text(L("正在从服务端同步完整消息内容…"))
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(palette.textSecondary)
                                }
                            } else {
                                Text(L(msg.content.isEmpty ? "无附加正文内容。" : msg.content))
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineSpacing(4)
                                    .textSelection(.enabled)
                            }
                        }
                    }

                    if !msg.businessId.isEmpty {
                        OciRecessedBox(palette: palette, padding: 11) {
                            HStack {
                                Text(L("关联业务标识"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Text(L(msg.businessId))
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.textPrimary)
                            }
                        }
                    }

                    // 智能业务跳转入口（抢机成功 -> 抢机页；租户告警 -> 租户页）
                    if msg.messageType.uppercased().contains("BOOT") {
                        OciPrimaryButton(title: "前往查看抢机任务与实例", systemImage: "bolt.fill", palette: palette) {
                            selectedMessage = nil
                            session.selectedTab = .grab
                            session.navigationPath = []
                        }
                    } else if msg.messageType.uppercased().contains("ALERT") || msg.messageType.uppercased().contains("TENANT") {
                        OciPrimaryButton(title: "前往排查租户状态", systemImage: "person.2.fill", palette: palette) {
                            selectedMessage = nil
                            session.selectedTab = .tenants
                            session.navigationPath = []
                        }
                    }

                    Button {
                        let target = msg
                        selectedMessage = nil
                        pendingDeleteMessage = target
                    } label: {
                        Label(L("删除此消息"), systemImage: "trash")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.danger)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(palette.dangerSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("消息详情"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("关闭")) { selectedMessage = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 业务交互与同步

    private func loadMessages() async {
        if session.isDemoMode {
            if messages.isEmpty {
                messages = DemoDataCatalog.systemMessages
            }
            totalElements = messages.count
            totalPages = 1
            currentPage = 1
            session.unreadMessageCount = messages.filter { !$0.isRead }.count
            return
        }
        isLoading = true
        defer { isLoading = false }
        let svc = SystemMessageBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let pageRes = try await svc.listPage(page: 1, size: 100)
            messages = pageRes.items
            currentPage = 1
            totalPages = pageRes.totalPages
            totalElements = pageRes.totalElements
            await session.refreshUnreadMessageCount()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func loadMoreMessages() async {
        guard !session.isDemoMode, currentPage < totalPages, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let nextPage = currentPage + 1
        let svc = SystemMessageBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let pageRes = try await svc.listPage(page: nextPage, size: 100)
            let existingIds = Set(messages.map(\.id))
            let appended = pageRes.items.filter { !existingIds.contains($0.id) }
            messages.append(contentsOf: appended)
            currentPage = nextPage
            totalPages = pageRes.totalPages
            totalElements = pageRes.totalElements
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func openMessage(_ msg: SystemMessageItem) {
        selectedMessage = msg
        if session.isDemoMode {
            if let idx = messages.firstIndex(where: { $0.id == msg.id }) {
                messages[idx].isRead = true
                selectedMessage = messages[idx]
            }
            session.unreadMessageCount = messages.filter { !$0.isRead }.count
            return
        }
        // 仅在服务端 /sysMessage/get (businessId) 确认成功后更新本地已读态与全局未读数
        Task {
            isLoadingDetail = true
            defer { isLoadingDetail = false }
            let svc = SystemMessageBackendService(baseURL: session.serverURL, client: session.apiClient)
            do {
                let detail = try await svc.getDetail(businessId: msg.businessId)
                if let idx = messages.firstIndex(where: { $0.id == detail.id || (!msg.businessId.isEmpty && $0.businessId == detail.businessId) }) {
                    messages[idx] = detail
                }
                if selectedMessage?.id == msg.id {
                    selectedMessage = detail
                }
                await session.refreshUnreadMessageCount()
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
            }
        }
    }

    private func markAllRead() async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            for i in messages.indices { messages[i].isRead = true }
            session.unreadMessageCount = 0
            session.toast.show("已将全部消息标记为已读")
            return
        }
        let svc = SystemMessageBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.markAllRead()
            for i in messages.indices { messages[i].isRead = true }
            session.unreadMessageCount = 0
            session.toast.show(msg)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func deleteMessage(_ target: SystemMessageItem) async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            messages.removeAll { $0.id == target.id }
            totalElements = messages.count
            session.unreadMessageCount = messages.filter { !$0.isRead }.count
            session.toast.show("已删除消息")
            return
        }
        let svc = SystemMessageBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let res = try await svc.delete(businessId: target.businessId, id: target.id)
            messages.removeAll { $0.id == target.id }
            totalElements = max(messages.count, totalElements - 1)
            session.toast.show(res)
            await session.refreshUnreadMessageCount()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func clearAllMessages() async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            messages.removeAll()
            session.unreadMessageCount = 0
            session.toast.show("已清空全部站内消息")
            return
        }
        let svc = SystemMessageBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let res = try await svc.clearAll()
            messages.removeAll()
            session.unreadMessageCount = 0
            session.toast.show(res)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func badgeStyle(for type: String) -> (icon: String, label: String, tone: PillTone, fg: Color, bg: Color) {
        let up = type.uppercased()
        if up.contains("BOOT") || up.contains("SUCCESS") {
            return ("bolt.circle.fill", "抢机捷报", .success, palette.onSuccessSoft, palette.successSoft)
        }
        if up.contains("ALERT") || up.contains("ERROR") || up.contains("FAIL") {
            return ("exclamationmark.triangle.fill", "高危告警", .danger, palette.danger, palette.dangerSoft)
        }
        if up.contains("WARN") || up.contains("TRAFFIC") {
            return ("chart.bar.xaxis", "配额提醒", .warning, palette.onWarningSoft, palette.warningSoft)
        }
        return ("bell.fill", "系统通知", .accent, palette.accent, palette.accentSoft)
    }
}
