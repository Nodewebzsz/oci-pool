import SwiftUI

/// 11 · 租户深度治理中心（7 大子模块：账号配额 / 区域订阅 / 安全规则 / IAM 用户 / 费用统计 / 实例流量 / 审计日志）
struct TenantQuotaHubView: View {
    enum SubPage: String, CaseIterable, Hashable {
        case quota = "账号配额"
        case regions = "区域订阅"
        case security = "安全规则"
        case iam = "IAM 用户"
        case cost = "费用统计"
        case traffic = "实例流量"
        case audit = "审计日志"
    }

    let tenant: TenantItem
    let session: AppSession
    let palette: AppPalette

    @State private var subPage: SubPage
    @State private var quotaPage: TenantQuotaPage?
    @State private var quotaError: String?
    @State private var quotaCleared = false
    @State private var showQuotaSettings = false
    @State private var activeLoad: UUID?
    @State private var realCosts: [TenantCostRecord] = []
    @State private var realAudits: [TenantAuditLogRecord] = []
    @State private var realTraffics: [TenantsBackendService.TenantTrafficItem] = []
    @State private var realTrafficTrend: TenantsBackendService.TenantTrafficTrend? = nil
    private var isLoading: Bool { activeLoad != nil }
    @State private var loadedSubPages: Set<SubPage> = []
    @State private var showImportSheet: Bool = false
    @State private var showMoreActionsSheet: Bool = false
    @State private var showRenameSheet: Bool = false
    @State private var showExportSheet: Bool = false
    @State private var showDeleteSheet: Bool = false
    @State private var quickBootTargetTenant: TenantItem? = nil
    @State private var quickBootRegion: String? = nil
    @State private var showQuickBootSheet: Bool = false

    private var liveTenant: TenantItem {
        session.tenants.first(where: { $0.id == tenant.id }) ?? tenant
    }

    private var displayTenantTitle: String {
        liveTenant.primaryDisplayTitle(isMasked: session.isMasked)
    }

    private func isSubPageInitialLoading(_ page: SubPage, isEmpty: Bool) -> Bool {
        !session.isDemoMode && isEmpty && (isLoading || !loadedSubPages.contains(page))
    }

    private var showsAlwaysFreeBanner: Bool {
        switch subPage {
        case .quota, .cost, .traffic, .audit:
            return true
        case .regions, .security, .iam:
            // 对齐原型 22/23/25：区域/安全/IAM 子页首屏直接展示自身领域核心卡片，避免顶部多余额度卡下推主内容
            return false
        }
    }

    init(tenant: TenantItem, session: AppSession, palette: AppPalette, initialSubPage: SubPage = .quota) {
        self.tenant = tenant
        self.session = session
        self.palette = palette
        _subPage = State(initialValue: initialSubPage)
    }

    private let demoLimits: [(name: String, sub: String, used: String, badge: String, ratio: Double, tone: PillTone)] = [
        ("ARM Ampere A1 OCPU", "Compute · VM.Standard.A1.Flex", "4 / 4 核", "免费满额", 1.0, .warning),
        ("ARM Ampere A1 内存", "Compute · 黄金 1:6 配比", "24 / 24 GB", "免费满额", 1.0, .warning),
        ("引导卷与块存储总额", "Block Volume · 跨实例累计", "150 / 200 GB", "剩余 50G", 0.75, .success),
        ("弹性预留公网 IPv4", "Virtual Cloud Network", "3 / 4 个", "可用 1 个", 0.75, .teal),
        ("AMD E2.1.Micro 实例", "Compute · Always Free", "2 / 2 台", "已保活", 1.0, .accent)
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // 顶部横向子模块标签
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(SubPage.allCases, id: \.self) { tab in
                            let active = (subPage == tab)
                            Button {
                                subPage = tab
                            } label: {
                                Text(L(tab.rawValue))
                                    .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? palette.onAccent : palette.textPrimary)
                                    .padding(.horizontal, 13)
                                    .frame(height: 33)
                                    .background(active ? palette.accent : palette.card)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(active ? Color.clear : palette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            session.navigationPath.append(.bootCreate(tenant))
                        } label: {
                            Text(L("发起开机"))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 13)
                                .frame(height: 33)
                                .background(palette.accentSoft)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Always Free 顶部 3 格摘要（仅在配额/费用/流量/审计页展示，严格对齐原型 11 与 22/23/25）
                if showsAlwaysFreeBanner {
                    OciCard(palette: palette) {
                        VStack(spacing: 11) {
                            HStack {
                                Label(L("Always Free 免费额度透视"), systemImage: "checkmark.shield")
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                StatusPill(text: liveTenant.accountTypeLabel, tone: .success, palette: palette)
                            }

                            HStack(spacing: 8) {
                                summaryTile(
                                    title: "ARM 算力",
                                    value: "\(liveTenant.armOcpuUsed) / \(liveTenant.armOcpuLimit) 核",
                                    sub: "\(liveTenant.armOcpuUsed * 6) / \(liveTenant.armOcpuLimit * 6) GB",
                                    tint: liveTenant.armOcpuUsed >= liveTenant.armOcpuLimit ? palette.warning : palette.teal
                                )
                                summaryTile(
                                    title: "块存储池",
                                    value: "\(liveTenant.bootVolumeUsedGB) GB",
                                    sub: "上限 \(liveTenant.bootVolumeLimitGB) GB",
                                    tint: palette.onSuccessSoft
                                )
                                summaryTile(
                                    title: "已纳管区域",
                                    value: "\(liveTenant.subscribedRegionCount) 区域",
                                    sub: liveTenant.regionCode,
                                    tint: palette.teal
                                )
                            }
                        }
                    }
                }

                // 7 大子页面严格按选定 Tab 分段展示
                switch subPage {
                case .quota:
                    quotaSection
                case .regions:
                    TenantRegionsSectionView(tenant: liveTenant, session: session, palette: palette) { target, regionCode in
                        quickBootTargetTenant = target
                        quickBootRegion = regionCode
                        showQuickBootSheet = true
                    }
                    .id(liveTenant.id)
                case .security:
                    TenantSecurityRulesSectionView(tenant: liveTenant, session: session, palette: palette)
                case .iam:
                    TenantIamSectionView(tenant: liveTenant, session: session, palette: palette)
                case .cost:
                    costSection
                case .traffic:
                    trafficSection
                case .audit:
                    auditSection
                }

                // 底部快捷导入卡片
                OciCard(palette: palette, padding: 13) {
                    HStack(spacing: 11) {
                        Image(systemName: "key")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.onAccent)
                            .frame(width: 38, height: 38)
                            .background(palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("快速导入新租户 API 密钥"))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Text(L("粘贴 OCI Config + 私钥 PEM，自动连通探活"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textTertiary)
                    }
                }
                .onTapGesture {
                    showImportSheet = true
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L(displayTenantTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if showsAlwaysFreeBanner {
                    Button {
                        Task { await loadCurrentTab(forceRefresh: true) }
                    } label: {
                        Label(L("刷新"), systemImage: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                }

                Button {
                    showMoreActionsSheet = true
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 14.5, weight: .semibold))
                }
                .accessibilityLabel(L("更多租户操作"))
            }
        }
        .ociActionSheet(
            isPresented: $showMoreActionsSheet,
            title: displayTenantTitle,
            subtitle: liveTenant.regionCode,
            items: [
                OciActionSheetItem(title: "极速开机预设", subtitle: "ARM 4C24G / AMD Micro 一键抢机", systemImage: "bolt.fill") {
                    quickBootTargetTenant = liveTenant
                    quickBootRegion = liveTenant.regionCode
                    showQuickBootSheet = true
                },
                OciActionSheetItem(title: "修改租户别名", subtitle: "自定义面板备注名", systemImage: "pencil") {
                    showRenameSheet = true
                },
                OciActionSheetItem(title: "同步云端实例", subtitle: "从 OCI 拉取最新实例清单", systemImage: "arrow.triangle.2.circlepath") {
                    Task { await TenantMaintenanceRunner.syncInstances(tenant: liveTenant, session: session) }
                },
                OciActionSheetItem(title: "即时探活检测", subtitle: "检测 API 签名与账号状态", systemImage: "checkmark.shield") {
                    Task { await TenantMaintenanceRunner.checkStatus(tenant: liveTenant, session: session) }
                },
                OciActionSheetItem(title: "验证码安全导出", subtitle: "通过管理员验证后安全导出配置", systemImage: "square.and.arrow.up") {
                    showExportSheet = true
                },
                OciActionSheetItem(title: "从号池删除租户", subtitle: "仅移除面板配置，不销毁云端实例", systemImage: "trash", isDestructive: true) {
                    showDeleteSheet = true
                }
            ],
            palette: palette
        )
        .sheet(isPresented: $showQuotaSettings) {
            QuotaCacheSettingsView(
                service: TenantsBackendService(baseURL: session.serverURL, client: session.apiClient),
                tenantID: tenant.id,
                palette: palette,
                onSave: { mode in
                    quotaPage?.cacheMode = mode
                    session.toast.show(L("配额缓存设置已保存", en: "Quota cache settings saved"))
                },
                onClear: {
                    activeLoad = nil
                    quotaPage = nil
                    quotaError = nil
                    quotaCleared = true
                    loadedSubPages.insert(.quota)
                }
            )
        }
        .sheet(isPresented: $showImportSheet) {
            TenantApiImportSheet(session: session, palette: palette)
        }
        .sheet(isPresented: $showRenameSheet) {
            TenantRenameSheet(tenant: liveTenant, session: session, palette: palette)
        }
        .sheet(isPresented: $showExportSheet) {
            TenantExportVerificationSheet(tenant: liveTenant, session: session, palette: palette)
        }
        .sheet(isPresented: $showDeleteSheet) {
            TenantDeleteConfirmSheet(tenant: liveTenant, session: session, palette: palette) {
                if !session.navigationPath.isEmpty {
                    session.navigationPath.removeLast()
                }
            }
        }
        .sheet(isPresented: $showQuickBootSheet) {
            QuickBootSheet(
                tenant: quickBootTargetTenant ?? liveTenant,
                preferredRegion: quickBootRegion,
                session: session,
                palette: palette
            )
        }
        .task(id: subPage) {
            await loadCurrentTab()
        }
        .refreshable {
            await loadCurrentTab(forceRefresh: true)
        }
    }

    // MARK: - 1. 账号配额 (Service Limits)

    @ViewBuilder
    private var quotaSection: some View {
        let realQuotas = quotaPage?.items ?? []
        let initialLoading = isSubPageInitialLoading(.quota, isEmpty: realQuotas.isEmpty)
        OciSectionHeader(
            title: "服务配额明细 (Service Limits)",
            trailingText: session.isDemoMode ? nil : L("缓存设置", en: "Cache settings"),
            trailingAction: { showQuotaSettings = true },
            palette: palette
        )
        if let quotaPage {
            quotaStatus(quotaPage)
        }
        if let quotaError, !realQuotas.isEmpty {
            Text(L("更新失败，保留上次结果。", en: "Update failed. Showing previous results.") + " " + quotaError)
                .font(.footnote)
                .foregroundStyle(palette.warning)
        }
        if !session.isDemoMode && initialLoading {
            OciSkeletonQuotaRows(count: 5, headerHint: L("正在读取服务配额…", en: "Loading service limits…"), palette: palette)
        } else if !session.isDemoMode && realQuotas.isEmpty {
            OciEmptyStateCard(
                systemImage: "gauge.with.dots.needle.bottom.50percent",
                title: quotaCleared ? L("配额缓存已清除", en: "Quota cache cleared") : "暂无服务配额数据",
                subtitle: quotaError ?? (quotaCleared ? L("下次查询将重新请求 OCI。", en: "The next query will contact OCI again.")
                                        : "该租户可能尚未返回 Limits 指标，或 API 密钥缺少读取配额权限。"),
                actionTitle: L("重新查询", en: "Retry"),
                actionSystemImage: "arrow.clockwise",
                palette: palette
            ) {
                Task { await loadCurrentTab() }
            }
        } else {
            OciCard(palette: palette) {
                VStack(spacing: 12) {
                    if !session.isDemoMode {
                        ForEach(realQuotas) { q in
                            VStack(spacing: 5) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L(q.name))
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(palette.textPrimary)
                                        Text(q.serviceName + quotaItemStatus(q))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(q.found && !q.stale ? palette.textSecondary : palette.warning)
                                    }
                                    Spacer()
                                    Text(q.found ? "\(q.used.formatted()) / \(q.limit.formatted())" : "—")
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                }
                                if q.found {
                                    OciProgressBar(ratio: q.ratio, tint: q.ratio >= 0.9 ? palette.warning : palette.teal, track: palette.tile)
                                }
                            }
                        }
                    } else {
                        ForEach(demoLimits, id: \.name) { item in
                            VStack(spacing: 5) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L(item.name))
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(palette.textPrimary)
                                        Text(L(item.sub))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(L(item.used))
                                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                                            .foregroundStyle(palette.textPrimary)
                                        Text(L(item.badge))
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(toneColor(item.tone))
                                    }
                                }
                                OciProgressBar(ratio: item.ratio, tint: toneColor(item.tone), track: palette.tile)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 2. 费用统计 (Usage API)

    @ViewBuilder
    private var costSection: some View {
        let costInitialLoading = isSubPageInitialLoading(.cost, isEmpty: realCosts.isEmpty)
        let totalCost = session.isDemoMode
            ? tenant.estimatedMonthlyUSD
            : (realCosts.isEmpty ? tenant.estimatedMonthlyUSD : realCosts.reduce(0) { $0 + $1.amount })

        OciSectionHeader(
            title: "近 30 日费用透视 (Usage API)",
            trailingText: (isLoading || costInitialLoading) ? "查询中…" : (totalCost <= 0 ? "● 无隐性扣费" : "● 实时账单"),
            palette: palette
        )
        OciCard(palette: palette) {
            VStack(spacing: 11) {
                HStack(spacing: 10) {
                    OciRecessedBox(palette: palette, padding: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("近 30 日累计费用"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                            if costInitialLoading {
                                OciSkeletonBlock(width: 92, height: 24, cornerRadius: 6, palette: palette)
                                    .padding(.vertical, 2)
                                Text(L("正在核对账单…"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(palette.textTertiary)
                            } else {
                                Text(String(format: "$%.2f", totalCost))
                                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                                    .foregroundStyle(totalCost <= 0 ? palette.onSuccessSoft : palette.warning)
                                Text(L(totalCost <= 0 ? "USD · 零扣费" : "USD · Usage API"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(palette.textTertiary)
                            }
                        }
                    }
                    OciRecessedBox(palette: palette, padding: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L("活跃实例数"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                            Text(L("\(tenant.instanceCount) 台"))
                                .font(.system(size: 22, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.teal)
                            Text(L(tenant.instanceSummary))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(palette.textTertiary)
                                .lineLimit(1)
                        }
                    }
                }

                if !session.isDemoMode {
                    if costInitialLoading {
                        OciSkeletonQuotaRows(count: 4, headerHint: "正在从 OCI Usage API 查询近 30 日账单明细…", palette: palette)
                    } else if realCosts.isEmpty {
                        OciRecessedBox(palette: palette, padding: 11) {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.seal")
                                    .font(.system(size: 14))
                                    .foregroundStyle(palette.onSuccessSoft)
                                Text(L("近 30 日无计费项明细（Always Free 免费套餐或账单未出账）"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    } else {
                        VStack(spacing: 7) {
                            ForEach(realCosts.prefix(15)) { item in
                                OciRecessedBox(palette: palette, padding: 10) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(L(item.service))
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)
                                            if !item.startTime.isEmpty {
                                                Text(L(item.startTime))
                                                    .font(.system(size: 10.5, design: .monospaced))
                                                    .foregroundStyle(palette.textTertiary)
                                            }
                                        }
                                        Spacer()
                                        Text(String(format: "%.2f %@", item.amount, item.currency))
                                            .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(item.amount > 0 ? palette.warning : palette.onSuccessSoft)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. 实例流量 (/monitor/api/instances/traffic & /trend)

    @ViewBuilder
    private var trafficSection: some View {
        let trafficEmpty = (realTrafficTrend == nil || (realTrafficTrend?.egressGBPoints.isEmpty ?? true)) && realTraffics.isEmpty
        let trafficInitialLoading = isSubPageInitialLoading(.traffic, isEmpty: trafficEmpty)
        OciSectionHeader(
            title: "近 7 日实例出站流量统计",
            trailingText: (isLoading || trafficInitialLoading) ? "拉取中…" : (realTraffics.isEmpty ? "实时监控" : "\(realTraffics.count) 台实例"),
            palette: palette
        )
        if !session.isDemoMode && trafficInitialLoading {
            OciSkeletonQuotaRows(count: 4, headerHint: "正在从服务端拉取近 7 日实例流量趋势…", palette: palette)
        } else {
            OciCard(palette: palette) {
                VStack(spacing: 11) {
                    if session.isDemoMode {
                        OciRecessedBox(palette: palette, padding: 12) {
                            VStack(spacing: 6) {
                                HStack {
                                    Text(L("近 7 日出站流量趋势（演示）"))
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(palette.textSecondary)
                                    Spacer()
                                    Text(L("日均 58.8 GB"))
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.teal)
                                }
                                SmoothAreaChartView(
                                    values: [38, 52, 66, 61, 47, 74, 68],
                                    lineColor: palette.teal,
                                    gridColor: palette.borderStrong,
                                    height: 62
                                )
                            }
                        }
                    } else {
                        if let trend = realTrafficTrend, !trend.egressGBPoints.isEmpty {
                            OciRecessedBox(palette: palette, padding: 12) {
                                VStack(spacing: 6) {
                                    HStack {
                                        Text(L("近 7 日出站流量趋势"))
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(palette.textSecondary)
                                        Spacer()
                                        Text(L(String(format: "日均 %.2f GB", trend.averageDailyEgressGB)))
                                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(palette.teal)
                                    }
                                    SmoothAreaChartView(
                                        values: trend.egressGBPoints,
                                        lineColor: palette.teal,
                                        gridColor: palette.borderStrong,
                                        height: 62
                                    )
                                }
                            }
                        } else {
                            OciRecessedBox(palette: palette, padding: 12) {
                                Text(L("当前租户近 7 日暂无流量趋势采样点（需后端开启实例流量定时采集）"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }

                        if !realTraffics.isEmpty {
                            VStack(spacing: 8) {
                                ForEach(realTraffics) { item in
                                    OciRecessedBox(palette: palette, padding: 10) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack {
                                                Text(L(item.displayName))
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(palette.textPrimary)
                                                    .lineLimit(1)
                                                Spacer()
                                                Text(L(String(format: "出站 %.2f GB", item.egressGB)))
                                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                    .foregroundStyle(palette.teal)
                                            }
                                            HStack {
                                                Text(L("\(item.region) · \(item.publicIp)"))
                                                Spacer()
                                                Text(L(String(format: "入站 %.2f GB · 合计 %.2f GB", item.ingressGB, item.totalGB)))
                                            }
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(palette.textSecondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. 审计日志 (/tenants/audit/log)

    @ViewBuilder
    private var auditSection: some View {
        let auditInitialLoading = isSubPageInitialLoading(.audit, isEmpty: realAudits.isEmpty)
        OciSectionHeader(
            title: "近 7 日 OCI 审计事件 (/tenants/audit/log)",
            trailingText: (isLoading || auditInitialLoading) ? "查询中…" : "\(realAudits.count) 条",
            palette: palette
        )
        if !session.isDemoMode && auditInitialLoading {
            OciSkeletonQuotaRows(count: 4, headerHint: "正在从 OCI Audit 拉取审计事件…", palette: palette)
        } else if realAudits.isEmpty {
            OciEmptyStateCard(
                systemImage: "doc.text.magnifyingglass",
                title: "近 7 日暂无审计日志",
                subtitle: "当前租户近期未产生可展示的审计事件，可点击下方重新查询。",
                actionTitle: "重新拉取",
                actionSystemImage: "arrow.clockwise",
                palette: palette
            ) {
                Task { await loadCurrentTab(forceRefresh: true) }
            }
        } else {
            OciCard(palette: palette) {
                VStack(spacing: 8) {
                    ForEach(realAudits.prefix(20)) { ev in
                        OciRecessedBox(palette: palette, padding: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(L(ev.eventName))
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    StatusPill(text: ev.status, tone: ev.status.hasPrefix("2") ? .success : .warning, palette: palette, mono: true)
                                }
                                Text(L("\(ev.eventTime) · \(ev.source) · \(ev.principalName)"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
    }

    private func quotaItemStatus(_ item: TenantQuotaRecord) -> String {
        if !item.found { return " · " + L("暂不可用", en: "Unavailable") }
        if item.stale { return " · " + L("历史数据", en: "Historical") }
        return ""
    }

    private func quotaStatus(_ page: TenantQuotaPage) -> some View {
        let source: String? = switch page.source {
        case "DATABASE": L("数据库快照", en: "Database snapshot")
        case "MANUAL_REFRESH": L("手动刷新", en: "Manual refresh")
        case "OCI": "OCI"
        default: nil
        }
        let calls = page.ociCalls.map { L("本次调用 OCI \($0) 次", en: "\($0) OCI calls") }
        let count = L("\(page.items.count) 项", en: "\(page.items.count) items")
        let summary = [source, page.cacheMode?.title, calls, count].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(summary)
                if isLoading { ProgressView().controlSize(.small) }
            }
            if page.cachedAt > 0 {
                let time = Date(timeIntervalSince1970: Double(page.cachedAt) / 1000).formatted()
                Text(L("本页最早采集时间 \(time)", en: "Oldest sample on this page \(time)"))
            }
            if page.refreshing {
                Text(L("已在后台请求更新", en: "Background update requested")).foregroundStyle(palette.accent)
            }
            if page.stale || page.partial {
                let stale = page.stale ? L("含历史数据", en: "Includes historical data") : nil
                let partial = page.partial ? L("部分数据更新失败", en: "Some data could not be updated") : nil
                Text([stale, partial].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(palette.warning)
            }
        }
        .font(.footnote)
        .foregroundStyle(palette.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 数据拉取

    private func loadCurrentTab(forceRefresh: Bool = false) async {
        guard !session.isDemoMode else { return }
        let targetPage = subPage
        let requestID = UUID()
        activeLoad = requestID
        defer {
            if activeLoad == requestID {
                activeLoad = nil
                if !Task.isCancelled { loadedSubPages.insert(targetPage) }
            }
        }
        let svc = TenantsBackendService(baseURL: session.serverURL, client: session.apiClient)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let today = Date()
        let end = f.string(from: today)
        switch subPage {
        case .quota:
            quotaError = nil
            quotaCleared = false
            do {
                let result = try await svc.fetchQuotaPage(tenantId: tenant.id, refresh: forceRefresh)
                guard activeLoad == requestID, !Task.isCancelled else { return }
                quotaPage = result
            } catch {
                guard activeLoad == requestID, !Task.isCancelled else { return }
                quotaError = error.localizedDescription
            }
        case .cost:
            let start = f.string(from: Calendar.current.date(byAdding: .day, value: -30, to: today) ?? today)
            if let c = try? await svc.fetchCost(tenantId: tenant.id, startDate: start, endDate: end, refresh: forceRefresh) { realCosts = c }
        case .traffic:
            let start7 = f.string(from: Calendar.current.date(byAdding: .day, value: -6, to: today) ?? today)
            async let list = try? svc.fetchTraffic(tenantId: tenant.id, startDate: start7, endDate: end)
            async let trend = try? svc.fetchTrafficTrend(tenantId: tenant.id, startDate: start7, endDate: end)
            realTraffics = (await list) ?? []
            realTrafficTrend = await trend
        case .audit:
            if let a = try? await svc.fetchAuditLogs(tenantId: tenant.id) { realAudits = a }
        case .regions, .security, .iam:
            // 区域订阅、安全规则、IAM 均由各自独立子模块视图自治拉取
            break
        }
    }

    private func summaryTile(title: String, value: String, sub: String, tint: Color) -> some View {
        OciRecessedBox(palette: palette, padding: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L(title))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
                Text(L(value))
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(L(sub))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
            }
        }
    }

    private func toneColor(_ tone: PillTone) -> Color {
        switch tone {
        case .warning: return palette.warning
        case .success: return palette.onSuccessSoft
        case .teal: return palette.teal
        case .accent: return palette.accent
        case .danger: return palette.danger
        case .info: return palette.info
        case .neutral: return palette.textSecondary
        }
    }
}
