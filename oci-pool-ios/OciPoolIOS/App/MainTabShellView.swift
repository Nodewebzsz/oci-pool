import SwiftUI

/// 主导航容器（自定义双主题 5 Tab 底栏 + 统一 NavigationStack 二级路由分发）
struct MainTabShellView: View {
    let session: AppSession
    let appearance: AppearanceStore
    let palette: AppPalette

    var body: some View {
        NavigationStack(path: Bindable(session).navigationPath) {
            VStack(spacing: 0) {
                // 当前选中的 1/5 主页面
                Group {
                    switch session.selectedTab {
                    case .monitor:
                        MonitorDashboardView(session: session, appearance: appearance, palette: palette, density: appearance.density)
                    case .instances:
                        InstancesListView(session: session, palette: palette, density: appearance.density)
                    case .grab:
                        GrabTasksView(session: session, palette: palette, density: appearance.density)
                    case .tenants:
                        TenantsListView(session: session, palette: palette, density: appearance.density)
                    case .more:
                        MoreSettingsView(session: session, appearance: appearance, palette: palette, density: appearance.density)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // 自定义双主题 5 栏底部导航（严格对齐 Claude 浅色暖白底 / Classic 深色深岩底）
                HStack(spacing: 0) {
                    ForEach(MainTab.allCases) { tab in
                        let active = (session.selectedTab == tab)
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                session.selectedTab = tab
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: tab.systemImage)
                                    .font(.system(size: 19, weight: active ? .semibold : .regular))
                                Text(L(tab.title))
                                    .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .foregroundStyle(active ? palette.accent : palette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 9)
                            .padding(.bottom, 6)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L(tab.title))
                    }
                }
                .background(palette.isDark ? Color(hex: "0a0f14") : palette.recessed)
                .overlay(alignment: .top) {
                    Rectangle().fill(palette.border).frame(height: 1)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .instanceDetail(let item):
                    InstanceDetailView(instance: item, session: session, palette: palette)
                case .instanceVnicManage(let item):
                    InstanceVnicManageView(instance: item, session: session, palette: palette)
                case .terminal(let item, let mode):
                    TerminalRunCommandView(instance: item, session: session, palette: palette, initialMode: mode)
                case .bootCreate(let tenant):
                    BootCreateWorkbenchView(initialTenant: tenant, editingTask: nil, session: session, palette: palette)
                case .bootEdit(let task):
                    let matchedTenant = session.tenants.first(where: { $0.id == task.tenantId || $0.name == task.tenantName })
                    BootCreateWorkbenchView(initialTenant: matchedTenant, editingTask: task, session: session, palette: palette)
                case .liveBootLogs:
                    LiveBootLogsView(session: session, palette: palette)
                case .tenantQuota(let tenant, let subPage):
                    TenantQuotaHubView(tenant: tenant, session: session, palette: palette, initialSubPage: subPage)
                case .messageCenter:
                    SystemMessagesView(session: session, palette: palette)
                case .aiChat:
                    AiChatHubView(session: session, palette: palette)
                case .proxyRegions(let tab):
                    ProxyRegionsHubView(session: session, palette: palette, initialTab: tab)
                case .networkVps(let tab):
                    NetworkVpsHubView(session: session, palette: palette, initialTab: tab)
                case .domainCdn:
                    DomainCdnHubView(session: session, palette: palette)
                case .storageRegistryMail(let tab):
                    StorageRegistryMailHubView(session: session, palette: palette, initialTab: tab)
                case .notifySecurity(let tab):
                    NotifySecurityHubView(session: session, palette: palette, initialTab: tab)
                case .mfaMemoMigration:
                    MfaMemoMigrationHubView(session: session, palette: palette)
                case .apiTokenSysLogs(let tab):
                    ApiTokenSysLogsHubView(session: session, palette: palette, initialTab: tab)
                }
            }
        }
        .tint(palette.accent)
    }
}
