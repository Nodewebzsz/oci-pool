import SwiftUI

/// 原生 OCI 租户级网络管理页面（VCN 总览 + 保留公网 IP + VCN 全栈下钻），全面使用 AppTheme 语义色
struct NetworkView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigation: NavigationState
    @EnvironmentObject private var appearance: AppearanceController
    @StateObject private var model = NetworkViewModel()

    private var dark: Bool { appearance.isDarkEffective }

    var body: some View {
        Group {
            if let vcn = model.activeVcn {
                vcnDetailPage(vcn)
            } else {
                overviewPage
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear { model.start() }
        .onChange(of: navigation.networkOpenToken) { _ in
            model.consumePendingTenantJump()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ociReloadCurrentPage)) { _ in
            Task { await model.reloadAll(refresh: true) }
        }
        .sheet(item: $model.activeSheet) { sheet in
            NetworkSheetHost(sheet: sheet, model: model)
                .environmentObject(appearance)
        }
    }

    // MARK: - 1. 总览页

    private var overviewPage: some View {
        PageScaffold(
            title: "OCI 网络管理",
            subtitle: "OCI Virtual Cloud Network · VCN、子网、路由表、安全列表、网关与保留公网 IP",
            systemImage: "network",
            iconColor: AppTheme.sidebarActive,
            toolbar: {
                HStack(spacing: 8) {
                    AppButton(title: "申请保留 IP", systemImage: "globe", kind: .secondary) {
                        model.openCreatePublicIp()
                    }
                    .disabled(model.overview == nil || !model.canManage)
                    AppButton(title: "创建 VCN", systemImage: "plus", kind: .primary) {
                        model.openCreateVcn()
                    }
                    .disabled(model.overview == nil || !model.canManage)
                    AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary, isLoading: model.loading) {
                        Task { await model.reloadAll(refresh: true) }
                    }
                }
            },
            content: {
                VStack(spacing: 12) {
                    tenantBar
                    if let err = model.errorText, !err.isEmpty { errorBanner(err) }
                    if let ov = model.overview {
                        overviewKpis(ov)
                    }
                    overviewCard
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
    }

    private var tenantBar: some View {
        HStack(spacing: 12) {
            Text(L("租户")).font(.system(size: 12, weight: .semibold)).foregroundColor(AppTheme.sidebarText(dark))
            SelectMenu(
                options: model.parentTenants.map { SelectOption(id: $0.id, title: model.tenantLabel($0)) },
                selection: Binding(get: { model.selectedTenantId.isEmpty ? nil : model.selectedTenantId }, set: { model.onTenantChanged($0) }),
                placeholder: "选择 OCI 租户…",
                width: 240,
                allowClear: false,
                searchable: model.parentTenants.count > 5
            )
            if let reg = model.overview?.region, !reg.isEmpty {
                StatusBadge(text: reg, tone: .info)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    private func overviewKpis(_ ov: NetworkOverview) -> some View {
        let s = ov.summary
        return HStack(spacing: 12) {
            kpi("虚拟云网络 (VCN)", "\(s.vcnCount)", "路由表 \(s.routeTableCount) · 安全列表 \(s.securityListCount)", AppTheme.sidebarActive)
            kpi("子网总数", "\(s.subnetCount)", "区域：\(ov.region)", AppTheme.cyan)
            kpi("网关与 NSG", "\(s.gatewayCount)", "IGW \(s.internetGatewayCount) · NAT \(s.natGatewayCount) · NSG \(s.nsgCount)", AppTheme.info)
            kpi("保留公网 IP", "\(s.publicIpCount)", "区域级可重绑弹性公网 IP", AppTheme.violet)
        }
    }

    private func kpi(_ title: String, _ val: String, _ sub: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L(title)).font(.system(size: 11, weight: .medium)).foregroundColor(AppTheme.textSecondary(dark))
            Text(val).font(.system(size: 19, weight: .bold, design: .monospaced)).foregroundColor(color)
            Text(L(sub)).font(.system(size: 11)).foregroundColor(AppTheme.textTertiary(dark)).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 82, maxHeight: 82, alignment: .topLeading)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    private var overviewCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(NetworkOverviewTab.allCases) { tab in
                    let active = model.overviewTab == tab
                    let cnt = tab == .vcns ? (model.overview?.vcns.count ?? 0) : (model.overview?.publicIps.count ?? 0)
                    Button(action: { model.overviewTab = tab }) {
                        Text("\(tab.title) (\(cnt))")
                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                            .foregroundColor(active ? AppTheme.sidebarActive : AppTheme.textSecondary(dark))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(active ? AppTheme.sidebarActive.opacity(0.14) : AppTheme.bg3(dark))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1))
                            .cornerRadius(6)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark)), alignment: .bottom)

            if model.loading && model.overview == nil {
                VStack { Spacer(); ProgressView(); Spacer() }
            } else if model.overviewTab == .vcns {
                let list = model.overview?.vcns ?? []
                if list.isEmpty {
                    emptyState("暂无虚拟云网络 (VCN)")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(list) { v in
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(v.displayName).font(.system(size: 13, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                                        Text(v.vcnDomainName.isEmpty ? v.id : v.vcnDomainName).font(.system(size: 10.5, design: .monospaced)).foregroundColor(AppTheme.textTertiary(dark)).lineLimit(1)
                                    }
                                    .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)

                                    Text(v.cidrBlock).font(.system(size: 12, design: .monospaced)).foregroundColor(AppTheme.navIcon(dark)).frame(width: 120, alignment: .leading)
                                    Text(L("子网 \(v.subnetCount) · 路由 \(v.routeTableCount) · 安全 \(v.securityListCount) · 网关 \(v.gatewayCount)"))
                                        .font(.system(size: 11.5)).foregroundColor(AppTheme.textSecondary(dark)).frame(width: 240, alignment: .leading)
                                    StatusBadge(text: v.lifecycleState.isEmpty ? "AVAILABLE" : v.lifecycleState, tone: .success)

                                    HStack(spacing: 6) {
                                        AppButton(title: "进入管理", kind: .primary) { model.enterVcn(v) }
                                        AppButton(title: "删除", kind: .danger) { model.deleteVcn(v) }.disabled(!model.canManage)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark).opacity(0.6)), alignment: .bottom)
                            }
                        }
                    }
                }
            } else {
                let ips = model.overview?.publicIps ?? []
                if ips.isEmpty {
                    emptyState("暂无区域保留公网 IP")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(ips) { ip in
                                HStack(spacing: 12) {
                                    HStack(spacing: 6) {
                                        Text(ip.ipAddress).font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundColor(AppTheme.navIcon(dark))
                                        Button(action: { model.copyText(ip.ipAddress, tip: "已复制公网 IP") }) {
                                            Image(systemName: "doc.on.doc").font(.system(size: 11)).foregroundColor(AppTheme.sidebarActive)
                                        }.buttonStyle(PlainButtonStyle())
                                    }
                                    .frame(width: 165, alignment: .leading)

                                    Text(ip.displayName.isEmpty ? "—" : ip.displayName).font(.system(size: 12)).foregroundColor(AppTheme.navIcon(dark))
                                        .frame(minWidth: 130, maxWidth: .infinity, alignment: .leading)

                                    StatusBadge(
                                        text: ip.assignedEntityId.isEmpty ? "未绑定" : "已绑定",
                                        tone: ip.assignedEntityId.isEmpty ? .neutral : .success
                                    )
                                    .frame(width: 90, alignment: .leading)

                                    Text(ip.timeCreated).font(.system(size: 11, design: .monospaced)).foregroundColor(AppTheme.textTertiary(dark)).frame(width: 145, alignment: .leading)

                                    HStack(spacing: 6) {
                                        AppButton(title: "绑定/改名", kind: .secondary) { model.openEditPublicIp(ip) }.disabled(!model.canManage)
                                        AppButton(title: "释放", kind: .danger) { model.deletePublicIp(ip) }.disabled(!model.canManage)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark).opacity(0.6)), alignment: .bottom)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    // MARK: - 2. VCN 下钻页

    private func vcnDetailPage(_ vcn: NetworkVcnItem) -> some View {
        PageScaffold(
            title: "VCN · \(vcn.displayName)",
            subtitle: "\(vcn.cidrBlock) · \(vcn.vcnDomainName.isEmpty ? vcn.id : vcn.vcnDomainName)",
            systemImage: "network",
            iconColor: AppTheme.sidebarActive,
            toolbar: {
                HStack(spacing: 8) {
                    AppButton(title: "返回总览", systemImage: "arrow.left", kind: .secondary) { model.exitVcn() }
                    AppButton(title: "复制 OCID", systemImage: "doc.on.doc", kind: .secondary) { model.copyText(vcn.id, tip: "已复制 VCN OCID") }
                    AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary, isLoading: model.detailLoading) {
                        Task { await model.loadVcnDetail(vcn, refresh: true) }
                    }
                }
            },
            content: {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        ForEach(NetworkVcnDetailTab.allCases) { tab in
                            let active = model.detailTab == tab
                            Button(action: { model.detailTab = tab }) {
                                Text(tab.title)
                                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                                    .foregroundColor(active ? AppTheme.sidebarActive : AppTheme.textSecondary(dark))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(active ? AppTheme.sidebarActive.opacity(0.14) : AppTheme.bg3(dark))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1))
                                    .cornerRadius(6)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        Spacer()
                        if model.detailTab == .subnets {
                            AppButton(title: "新建子网", systemImage: "plus", kind: .primary) { model.openCreateSubnet() }.disabled(!model.canManage)
                        } else if model.detailTab == .gateways {
                            AppButton(title: "创建 IGW", systemImage: "plus", kind: .secondary) { model.openCreateGateway(isIgw: true) }.disabled(!model.canManage)
                            AppButton(title: "创建 NAT", systemImage: "plus", kind: .secondary) { model.openCreateGateway(isIgw: false) }.disabled(!model.canManage)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark)), alignment: .bottom)

                    if model.detailLoading && model.vcnDetail == nil {
                        VStack { Spacer(); ProgressView(); Spacer() }
                    } else if let d = model.vcnDetail {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                switch model.detailTab {
                                case .subnets: subnetsSection(d.subnets)
                                case .routeTables: routeTablesSection(d.routeTables)
                                case .securityLists: securityListsSection(d.securityLists)
                                case .gateways: gatewaysSection(d)
                                case .nsgDhcp: nsgDhcpSection(d)
                                }
                            }
                            .padding(14)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AppTheme.sidebarBg(dark))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
                .cornerRadius(8)
            }
        )
    }

    private func subnetsSection(_ items: [NetworkSubnetItem]) -> some View {
        Group {
            if items.isEmpty {
                emptyState("暂无子网")
            } else {
                ForEach(items) { sub in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(sub.displayName).font(.system(size: 13, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                                StatusBadge(text: sub.accessType, tone: sub.accessType == "PRIVATE" ? .info : .success)
                            }
                            Text("\(sub.cidrBlock) · RT: \(sub.routeTableName.isEmpty ? "—" : sub.routeTableName)")
                                .font(.system(size: 11, design: .monospaced)).foregroundColor(AppTheme.textSecondary(dark))
                        }
                        Spacer()
                        AppButton(title: "删除", kind: .danger) { model.deleteSubnet(sub) }.disabled(!model.canManage)
                    }
                    .padding(11)
                    .background(AppTheme.bg3(dark).opacity(0.6))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(AppTheme.border(dark), lineWidth: 1))
                    .cornerRadius(7)
                }
            }
        }
    }

    private func routeTablesSection(_ items: [NetworkRouteTableItem]) -> some View {
        ForEach(items) { rt in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(rt.displayName).font(.system(size: 13, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                    if rt.isDefault { StatusBadge(text: "默认", tone: .info) }
                    Spacer()
                    AppButton(title: "新增规则", systemImage: "plus", kind: .secondary) { model.openAddRouteRule(rt) }.disabled(!model.canManage)
                }
                if rt.routeRules.isEmpty {
                    Text(L("暂无路由规则")).font(.system(size: 12)).foregroundColor(AppTheme.textTertiary(dark))
                } else {
                    ForEach(rt.routeRules) { rule in
                        HStack {
                            Text(rule.destination).font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundColor(AppTheme.navIcon(dark)).frame(width: 140, alignment: .leading)
                            StatusBadge(text: rule.networkEntityType, tone: .info)
                            Text(rule.networkEntityName.isEmpty ? rule.networkEntityId : rule.networkEntityName).font(.system(size: 11.5)).foregroundColor(AppTheme.textSecondary(dark)).lineLimit(1)
                            Spacer()
                            AppButton(title: "删除", kind: .danger) { model.deleteRouteRule(rt: rt, rule: rule) }.disabled(!model.canManage)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .padding(12)
            .background(AppTheme.bg3(dark).opacity(0.5))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
            .cornerRadius(8)
        }
    }

    private func securityListsSection(_ items: [NetworkSecurityListItem]) -> some View {
        ForEach(items) { sl in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(sl.displayName).font(.system(size: 13, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                    if sl.isDefault { StatusBadge(text: "默认", tone: .info) }
                    Spacer()
                    AppButton(title: "新增入站", systemImage: "plus", kind: .secondary) { model.openAddSecurityRule(sl, direction: "ingress") }.disabled(!model.canManage)
                    AppButton(title: "新增出站", systemImage: "plus", kind: .secondary) { model.openAddSecurityRule(sl, direction: "egress") }.disabled(!model.canManage)
                }
                HStack(alignment: .top, spacing: 12) {
                    secRuleColumn(title: "入站规则 (\(sl.ingressRules.count))", sl: sl, dir: "ingress", rules: sl.ingressRules)
                    secRuleColumn(title: "出站规则 (\(sl.egressRules.count))", sl: sl, dir: "egress", rules: sl.egressRules)
                }
            }
            .padding(12)
            .background(AppTheme.bg3(dark).opacity(0.5))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
            .cornerRadius(8)
        }
    }

    private func secRuleColumn(title: String, sl: NetworkSecurityListItem, dir: String, rules: [NetworkSecurityRuleItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundColor(AppTheme.textSecondary(dark))
            if rules.isEmpty {
                Text(L("无规则")).font(.system(size: 11.5)).foregroundColor(AppTheme.textTertiary(dark))
            } else {
                ForEach(rules) { r in
                    HStack(spacing: 6) {
                        Text("\(r.protocolLabel) \(r.portRange) · \(r.cidr)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(AppTheme.navIcon(dark))
                            .lineLimit(1)
                        Spacer()
                        AppButton(title: "删", kind: .danger) { model.deleteSecurityRule(sl: sl, direction: dir, rule: r) }.disabled(!model.canManage)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(6)
    }

    private func gatewaysSection(_ d: NetworkVcnDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("互联网网关 (IGW · \(d.internetGateways.count))")).font(.system(size: 12.5, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                ForEach(d.internetGateways) { g in
                    HStack {
                        Text(g.displayName).font(.system(size: 12.5, weight: .medium)).foregroundColor(AppTheme.navIcon(dark))
                        StatusBadge(text: g.isEnabled ? "已启用" : "已停用", tone: g.isEnabled ? .success : .warning)
                        Spacer()
                        AppButton(title: g.isEnabled ? "停用" : "启用", kind: .secondary) { model.toggleIgw(g) }.disabled(!model.canManage)
                        AppButton(title: "删除", kind: .danger) { model.deleteIgw(g) }.disabled(!model.canManage)
                    }
                }
            }
            .padding(12).background(AppTheme.bg3(dark).opacity(0.5)).cornerRadius(8)

            VStack(alignment: .leading, spacing: 8) {
                Text(L("NAT 网关 (\(d.natGateways.count))")).font(.system(size: 12.5, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                ForEach(d.natGateways) { g in
                    HStack {
                        Text(g.displayName).font(.system(size: 12.5, weight: .medium)).foregroundColor(AppTheme.navIcon(dark))
                        Text(g.natIp).font(.system(size: 11.5, design: .monospaced)).foregroundColor(AppTheme.cyan)
                        Spacer()
                        AppButton(title: "删除", kind: .danger) { model.deleteNat(g) }.disabled(!model.canManage)
                    }
                }
            }
            .padding(12).background(AppTheme.bg3(dark).opacity(0.5)).cornerRadius(8)

            VStack(alignment: .leading, spacing: 6) {
                Text(L("服务网关 (Service Gateways · \(d.serviceGateways.count))")).font(.system(size: 12.5, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                ForEach(d.serviceGateways) { g in
                    Text("\(g.displayName): \(g.services.joined(separator: ", "))")
                        .font(.system(size: 12)).foregroundColor(AppTheme.textSecondary(dark))
                }
            }
            .padding(12).background(AppTheme.bg3(dark).opacity(0.5)).cornerRadius(8)
        }
    }

    private func nsgDhcpSection(_ d: NetworkVcnDetail) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("网络安全组 (NSG · \(d.nsgs.count))")).font(.system(size: 12.5, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                ForEach(d.nsgs) { n in
                    Text(L("\(n.displayName) (\(n.ruleCount) 条规则)")).font(.system(size: 12)).foregroundColor(AppTheme.textSecondary(dark))
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(AppTheme.bg3(dark).opacity(0.5)).cornerRadius(8)

            VStack(alignment: .leading, spacing: 8) {
                Text(L("DHCP 选项 (\(d.dhcpOptions.count))")).font(.system(size: 12.5, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                ForEach(d.dhcpOptions) { o in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(o.displayName)\(o.isDefault ? " " + L("(默认)") : "")").font(.system(size: 12, weight: .medium)).foregroundColor(AppTheme.navIcon(dark))
                        Text(o.options.joined(separator: " · ")).font(.system(size: 11)).foregroundColor(AppTheme.textSecondary(dark))
                    }
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(AppTheme.bg3(dark).opacity(0.5)).cornerRadius(8)
        }
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).font(.system(size: 12)).lineLimit(2)
            Spacer()
            Button(action: { model.clearError() }) { Image(systemName: "xmark").font(.system(size: 11)) }.buttonStyle(PlainButtonStyle())
        }
        .foregroundColor(AppTheme.danger)
        .padding(10)
        .background(AppTheme.dangerSoft(dark))
        .cornerRadius(8)
    }

    private func emptyState(_ text: String) -> some View {
        VStack(spacing: 6) {
            Spacer()
            Image(systemName: "network").font(.system(size: 24)).foregroundColor(AppTheme.textTertiary(dark))
            Text(L(text)).font(.system(size: 12)).foregroundColor(AppTheme.textTertiary(dark))
            Spacer()
        }
        .frame(maxWidth: .infinity, minHeight: 160)
    }
}
