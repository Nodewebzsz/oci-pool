import SwiftUI

/// 10 · 租户管理页（方案 A：统一平级紧凑卡片列表，与实例列表 / 抢机列表体验完全一致）
struct TenantsListView: View {
    enum HealthTab: String, CaseIterable, Hashable {
        case all
        case healthy
        case abnormal
        case alerted
    }

    let session: AppSession
    let palette: AppPalette
    let density: DensityMode

    @State private var searchText: String = ""
    @State private var healthTab: HealthTab = .all
    @State private var showImportSheet: Bool = false
    @State private var reauthTenant: TenantItem? = nil
    @State private var quickBootTenant: TenantItem? = nil
    @State private var actionMenuTenant: TenantItem? = nil
    @State private var renameTenant: TenantItem? = nil
    @State private var exportTenant: TenantItem? = nil
    @State private var deleteTenantTarget: TenantItem? = nil

    private var isInitialCoreLoading: Bool {
        session.isInitialLoading(.core) && session.tenants.isEmpty
    }

    private func tabTitle(_ tab: HealthTab) -> String {
        if isInitialCoreLoading {
            switch tab {
            case .all: return "全部"
            case .healthy: return "健康"
            case .abnormal: return "异常/受限"
            case .alerted: return "已告警"
            }
        }
        let total = session.tenants.count
        let active = session.tenants.filter(\.isActive).count
        let abnormal = total - active
        switch tab {
        case .all: return "全部 (\(total))"
        case .healthy: return "健康 (\(active))"
        case .abnormal: return "异常/受限 (\(abnormal))"
        case .alerted: return "已告警"
        }
    }

    private var filteredTenants: [TenantItem] {
        session.tenants.filter { t in
            let matchTab: Bool
            switch healthTab {
            case .all: matchTab = true
            case .healthy: matchTab = t.isActive
            case .abnormal, .alerted: matchTab = !t.isActive
            }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchQuery = q.isEmpty
                || t.name.lowercased().contains(q)
                || t.tenancyName.lowercased().contains(q)
                || t.customAlias.lowercased().contains(q)
                || t.email.lowercased().contains(q)
                || t.regionCode.lowercased().contains(q)
                || t.apiUserOcid.lowercased().contains(q)
            return matchTab && matchQuery
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: density.sectionSpacing) {
                // 单行紧凑顶栏
                HStack(spacing: 7) {
                    BrandMarkView(palette: palette, size: 26)
                    Text(L("租户管理"))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    StatusPill(text: "\(session.tenants.count)", tone: .neutral, palette: palette, mono: true)
                    Spacer()

                    Button {
                        session.togglePrivacyMask()
                    } label: {
                        Image(systemName: session.isMasked ? "eye.slash" : "eye")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(session.isMasked ? palette.accent : palette.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(session.isMasked ? palette.accentSoft : palette.tile)
                            .clipShape(Circle())
                            .overlay(
                                Circle().stroke(
                                    session.isMasked ? palette.accent.opacity(0.38) : palette.border,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L(session.isMasked ? "隐私脱敏已开启（点击显示完整名称）" : "隐私脱敏已关闭（点击开启全局脱敏）"))

                    Button {
                        session.runTenantHealthCheck()
                    } label: {
                        Image(systemName: "arrow.trianglehead.2.clockwise")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(palette.tile)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("批量健康检测"))

                    Button {
                        showImportSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                            Text(L("API 导入"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(palette.accent)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // 健康概览横幅条
                let activeTenantsCount = session.tenants.filter(\.isActive).count
                let totalTenantsCount = session.tenants.count
                let ratePercent = totalTenantsCount > 0 ? Int(Double(activeTenantsCount) / Double(totalTenantsCount) * 100) : 100
                HStack(spacing: 6) {
                    if isInitialCoreLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(palette.accent)
                        Text(L("正在同步已接入租户与跨区健康度…"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                        Spacer()
                    } else {
                        Circle().fill(palette.teal).frame(width: 7, height: 7)
                        Text(L("\(activeTenantsCount)/\(totalTenantsCount) 个租户就绪 · 跨区 API 正常 · 探活率 \(ratePercent)%"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer()
                        OciDelayedInlineSpinner(isActive: session.isDomainRefreshing(.core), palette: palette)
                        StatusPill(
                            text: session.endpointLatencyMs > 0 ? "\(session.endpointLatencyMs)ms" : "在线",
                            tone: .teal,
                            palette: palette,
                            mono: true
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(palette.tile.opacity(0.8))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.border, lineWidth: 1))

                // 搜索框
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.textTertiary)
                    TextField(L("搜索租户别名 / 邮箱 / 区域 / OCID..."), text: $searchText)
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.border, lineWidth: 1))

                // 4 枚状态筛选胶囊
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(HealthTab.allCases, id: \.self) { tab in
                            let active = (healthTab == tab)
                            Button {
                                healthTab = tab
                            } label: {
                                HStack(spacing: 5) {
                                    if tab == .healthy && !active {
                                        Circle().fill(palette.teal).frame(width: 6, height: 6)
                                    } else if tab == .abnormal && !active {
                                        Circle().fill(palette.warning).frame(width: 6, height: 6)
                                    } else if tab == .alerted && !active {
                                        Image(systemName: "bell").font(.system(size: 10.5))
                                    }
                                    Text(L(tabTitle(tab)))
                                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(active ? palette.onAccent : palette.textPrimary)
                                .padding(.horizontal, 11)
                                .frame(height: 31)
                                .background(active ? palette.accent : palette.tile)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // 统一平级租户卡片列表（首屏骨架态与真实空态分离）
                if isInitialCoreLoading {
                    OciSkeletonCardList(count: 3, lineCount: 3, showActionRow: true, palette: palette)
                } else if filteredTenants.isEmpty {
                    if session.tenants.isEmpty {
                        OciEmptyStateCard(
                            systemImage: "building.2",
                            title: "尚未接入任何 OCI 租户",
                            subtitle: "支持导入 OCI API Config 与私钥 PEM，接入后即可统一管理多区实例与配额。",
                            actionTitle: "API 导入租户",
                            actionSystemImage: "plus",
                            palette: palette
                        ) {
                            showImportSheet = true
                        }
                    } else {
                        OciEmptyStateCard(
                            systemImage: "line.3.horizontal.decrease.circle",
                            title: "未找到匹配的租户",
                            subtitle: "请尝试调整健康状态筛选标签或清空搜索关键词。",
                            actionTitle: "重置筛选条件",
                            actionSystemImage: "arrow.counterclockwise",
                            palette: palette
                        ) {
                            searchText = ""
                            healthTab = .all
                        }
                    }
                } else {
                    ForEach(filteredTenants) { tenant in
                        peerTenantCard(tenant)
                    }
                }

                // 底部功能提示
                OciRecessedBox(palette: palette, padding: 12) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "lightbulb")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.warning)
                            .padding(.top, 1)
                        Text(L("提示：支持极速开机预设、区域订阅扩展、安全规则放行、IAM 密钥治理与验证码安全导出；点击「···」可改名、同步实例或移除租户。"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 22)
        }
        .background(palette.canvas.ignoresSafeArea())
        .refreshable {
            await session.refreshAll()
        }
        .sheet(isPresented: $showImportSheet) {
            TenantApiImportSheet(session: session, palette: palette)
        }
        .sheet(item: $reauthTenant) { target in
            TenantApiImportSheet(
                session: session,
                palette: palette,
                prefillTenantName: target.distinctCustomAlias.isEmpty ? target.resolvedTenancyName : target.distinctCustomAlias,
                prefillRegion: target.regionCode
            )
        }
        .sheet(item: $quickBootTenant) { target in
            QuickBootSheet(tenant: target, preferredRegion: target.regionCode, session: session, palette: palette)
        }
        .sheet(item: $renameTenant) { target in
            TenantRenameSheet(tenant: target, session: session, palette: palette)
        }
        .sheet(item: $exportTenant) { target in
            TenantExportVerificationSheet(tenant: target, session: session, palette: palette)
        }
        .sheet(item: $deleteTenantTarget) { target in
            TenantDeleteConfirmSheet(tenant: target, session: session, palette: palette)
        }
        .ociActionSheet(
            isPresented: Binding(
                get: { actionMenuTenant != nil },
                set: { if !$0 { actionMenuTenant = nil } }
            ),
            title: {
                guard let t = actionMenuTenant else { return "租户维护" }
                return t.primaryDisplayTitle(isMasked: session.isMasked)
            }(),
            subtitle: {
                guard let t = actionMenuTenant else { return nil }
                if let secondary = t.secondaryIdentityText(isMasked: session.isMasked), !secondary.isEmpty {
                    return "\(secondary) · \(t.regionCode)"
                }
                return t.regionCode
            }(),
            items: {
                guard let t = actionMenuTenant else { return [] }
                return [
                    OciActionSheetItem(title: "修改租户别名", subtitle: "自定义面板备注名", systemImage: "pencil") {
                        renameTenant = t
                    },
                    OciActionSheetItem(title: "同步云端实例", subtitle: "从 OCI 拉取最新实例清单", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await TenantMaintenanceRunner.syncInstances(tenant: t, session: session) }
                    },
                    OciActionSheetItem(title: "即时探活检测", subtitle: "检测 API 签名与账号状态", systemImage: "checkmark.shield") {
                        Task { await TenantMaintenanceRunner.checkStatus(tenant: t, session: session) }
                    },
                    OciActionSheetItem(title: "验证码安全导出", subtitle: "通过管理员验证后安全导出配置", systemImage: "square.and.arrow.up") {
                        exportTenant = t
                    },
                    OciActionSheetItem(title: "从号池删除租户", subtitle: "仅移除面板配置，不销毁云端实例", systemImage: "trash", isDestructive: true) {
                        deleteTenantTarget = t
                    }
                ]
            }(),
            palette: palette
        )
    }

    /// 统一平级租户卡片（对齐实例列表与抢机列表卡片节奏，100% 映射 /tenants/list/json 字段）
    private func peerTenantCard(_ tenant: TenantItem) -> some View {
        let displayName = tenant.primaryDisplayTitle(isMasked: session.isMasked)
        let secondaryIdentity = tenant.secondaryIdentityText(isMasked: session.isMasked)

        return OciCard(palette: palette, padding: density.cardPadding, borderColor: tenant.isActive ? nil : palette.dangerBorder) {
            VStack(alignment: .leading, spacing: 10) {
                // Row 1: 国旗 + 租户名 + 主区域标记 + 状态/延迟胶囊
                HStack(alignment: .top, spacing: 10) {
                    Text(L(tenant.regionFlag))
                        .font(.system(size: 20))
                        .frame(width: 38, height: 38)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(L(displayName))
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            if tenant.isHomeRegion && tenant.isActive {
                                StatusPill(text: "主区域", tone: .accent, palette: palette)
                            }
                            Spacer()
                            if tenant.isActive {
                                StatusPill(
                                    text: tenant.latencyMs > 0 ? "正常 · \(tenant.latencyMs)ms" : "正常",
                                    tone: .success,
                                    palette: palette,
                                    showDot: true,
                                    mono: true
                                )
                            } else {
                                StatusPill(text: "API 401", tone: .danger, palette: palette, mono: true)
                            }
                        }

                        HStack(spacing: 5) {
                            if let secondaryIdentity, !secondaryIdentity.isEmpty {
                                Text(L(secondaryIdentity))
                                    .lineLimit(1)
                                Text("·").foregroundStyle(palette.borderStrong)
                            }
                            Text(L(tenant.regionCode))
                                .fontWeight(.medium)
                                .foregroundStyle(tenant.isActive ? palette.textPrimary : palette.danger)
                                .lineLimit(1)
                        }
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                    }
                }

                // Row 2: 紧凑元数据徽章（对齐后端 proxyBound / accountType / activeDays / children / openBootFlag）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if tenant.isActive {
                            StatusPill(text: tenant.proxyBound ? "代理已绑" : "直连", tone: tenant.proxyBound ? .teal : .neutral, palette: palette)
                            StatusPill(text: tenant.accountTypeLabel, tone: .neutral, palette: palette)
                            StatusPill(text: "账龄 \(tenant.activeDays)天", tone: .neutral, palette: palette, mono: true)
                            StatusPill(text: "\(tenant.subscribedRegionCount) 区域", tone: .success, palette: palette)
                            if tenant.activeTaskCount > 0 {
                                StatusPill(text: "\(tenant.activeTaskCount) 任务", tone: .accent, palette: palette)
                            }
                        } else {
                            StatusPill(text: "签名失效", tone: .danger, palette: palette)
                            StatusPill(text: "账龄 \(tenant.activeDays)天", tone: .neutral, palette: palette, mono: true)
                        }
                    }
                }

                // Row 3: 实例与免费池摘要行 或 异常提示条
                if tenant.isActive {
                    OciRecessedBox(palette: palette, padding: 9) {
                        HStack(spacing: 6) {
                            Text(L(tenant.instanceSummary))
                                .fontWeight(.semibold)
                                .foregroundStyle(palette.textPrimary)
                            Text("·").foregroundStyle(palette.textTertiary)
                            Text(L("ARM \(tenant.armOcpuUsed)/\(tenant.armOcpuLimit)C"))
                                .foregroundStyle(palette.accent)
                            Text("·").foregroundStyle(palette.textTertiary)
                            Text(L("卷 \(tenant.bootVolumeUsedGB)/\(tenant.bootVolumeLimitGB)G"))
                                .foregroundStyle(palette.textSecondary)
                            Spacer()
                            Text(String(format: "$%.2f", tenant.estimatedMonthlyUSD))
                                .fontWeight(.bold)
                                .foregroundStyle(palette.teal)
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    }

                    Divider().overlay(palette.border.opacity(0.6))

                    // Row 4: 统一快捷操作底栏（对齐原型 10：⚡ 极速开机 | 区域 | 安全 | 配额 | IAM | ··· | 详情 >）
                    HStack(spacing: 6) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Button {
                                    quickBootTenant = tenant
                                } label: {
                                    Label(L("极速开机"), systemImage: "bolt.fill")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 9)
                                        .frame(height: 29)
                                        .background(palette.accentSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)

                                footerJumpChip("区域") {
                                    session.navigationPath.append(.tenantQuota(tenant, .regions))
                                }
                                footerJumpChip("安全") {
                                    session.navigationPath.append(.tenantQuota(tenant, .security))
                                }
                                footerJumpChip("配额") {
                                    session.navigationPath.append(.tenantQuota(tenant, .quota))
                                }
                                footerJumpChip("IAM") {
                                    session.navigationPath.append(.tenantQuota(tenant, .iam))
                                }

                                Button {
                                    actionMenuTenant = tenant
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(width: 29, height: 29)
                                        .background(palette.tile)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(L("更多租户维护操作"))
                            }
                        }

                        Button {
                            session.navigationPath.append(.tenantQuota(tenant, .quota))
                        } label: {
                            HStack(spacing: 2) {
                                Text(L("详情"))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10.5, weight: .bold))
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .fixedSize()
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    HStack {
                        Label(L(tenant.errorMessage ?? "API 私钥失效或租户已停用"), systemImage: "key")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.danger)
                        Spacer()
                        Button(L("重新授权")) {
                            reauthTenant = tenant
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(palette.accent)
                        .clipShape(Capsule())
                    }
                    .padding(10)
                    .background(palette.dangerSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            session.navigationPath.append(.tenantQuota(tenant, .quota))
        }
    }

    private func footerJumpChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L(title))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, 8.5)
                .frame(height: 29)
                .background(palette.tile)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
