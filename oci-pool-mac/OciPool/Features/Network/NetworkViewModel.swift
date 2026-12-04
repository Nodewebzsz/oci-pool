import Foundation
import AppKit

/// OCI 租户级网络管理 ViewModel
@MainActor
final class NetworkViewModel: ObservableObject {

    @Published var parentTenants: [TenantRegionOption] = []
    @Published var selectedTenantId: String = ""

    @Published private(set) var loading = false
    @Published private(set) var errorText: String?
    @Published private(set) var overview: NetworkOverview?
    @Published var overviewTab: NetworkOverviewTab = .vcns

    // VCN 下钻
    @Published private(set) var activeVcn: NetworkVcnItem?
    @Published private(set) var detailLoading = false
    @Published private(set) var vcnDetail: NetworkVcnDetail?
    @Published var detailTab: NetworkVcnDetailTab = .subnets

    @Published var activeSheet: NetworkSheet?
    @Published var formBusy = false
    @Published var formError: String?

    // Create VCN
    @Published var newVcnName = ""
    @Published var newVcnCidr = "10.0.0.0/16"
    @Published var newVcnDns = ""
    @Published var newVcnIpv6 = false
    @Published var newVcnQuickSetup = true

    // Public IP
    @Published var pubIpTarget: NetworkPublicIpItem?
    @Published var pubIpName = ""
    @Published var pubIpPrivateIpId = ""
    @Published var pubIpUnassign = false

    // Subnet
    @Published var subName = ""
    @Published var subCidr = "10.0.1.0/24"
    @Published var subDns = ""
    @Published var subPrivate = false
    @Published var subRouteTableId = ""
    @Published var subSecurityListId = ""

    // Route Rule
    @Published var targetRouteTable: NetworkRouteTableItem?
    @Published var routeDest = "0.0.0.0/0"
    @Published var routeEntityId = ""
    @Published var routeDesc = ""

    // Security List Rule
    @Published var targetSecurityList: NetworkSecurityListItem?
    @Published var secCidr = "0.0.0.0/0"
    @Published var secProtocol = "TCP"
    @Published var secPortMin = "443"
    @Published var secPortMax = "443"
    @Published var secStateless = false
    @Published var secDesc = ""

    // Gateway
    @Published var gatewayName = ""

    private let session: AppSession
    private var service: NetworkService { NetworkService(baseURL: session.serverURL) }

    init(session: AppSession = .shared) {
        self.session = session
    }

    var tenantIdValue: Int64? { Int64(selectedTenantId) }
    var canManage: Bool { vcnDetail?.canManage ?? overview?.canManage ?? false }

    func tenantLabel(_ t: TenantRegionOption) -> String {
        let base = t.tenancyName.isEmpty ? "#\(t.id)" : t.tenancyName
        return t.region.isEmpty ? base : "\(base) (\(t.region))"
    }

    func start() {
        Task { await loadTenantsAndConsumePending() }
    }

    func consumePendingTenantJump() {
        guard let pending = NavigationState.shared.takePendingNetworkTenantId() else { return }
        let nextId = "\(pending)"
        if selectedTenantId != nextId {
            selectedTenantId = nextId
            activeVcn = nil
            vcnDetail = nil
            Task { await loadOverview() }
        }
    }

    func loadTenantsAndConsumePending(refresh: Bool = false) async {
        let pending = NavigationState.shared.takePendingNetworkTenantId()
        do {
            let list = try await service.listParentTenants()
            parentTenants = list.sorted { tenantLabel($0).localizedCaseInsensitiveCompare(tenantLabel($1)) == .orderedAscending }
        } catch {
            parentTenants = []
        }
        if let pending = pending {
            selectedTenantId = "\(pending)"
        } else if selectedTenantId.isEmpty, let first = parentTenants.first {
            selectedTenantId = first.id
        }
        if !selectedTenantId.isEmpty {
            await loadOverview(refresh: refresh)
        }
    }

    func onTenantChanged(_ id: String?) {
        let next = id ?? ""
        guard next != selectedTenantId else { return }
        selectedTenantId = next
        activeVcn = nil
        vcnDetail = nil
        overview = nil
        errorText = nil
        if !next.isEmpty {
            Task { await loadOverview() }
        }
    }

    func reloadAll(refresh: Bool = false) async {
        if let vcn = activeVcn {
            await loadVcnDetail(vcn, refresh: refresh)
        } else if parentTenants.isEmpty {
            await loadTenantsAndConsumePending(refresh: refresh)
        } else {
            await loadOverview(refresh: refresh)
        }
    }

    func loadOverview(refresh: Bool = false) async {
        guard let tid = tenantIdValue else { overview = nil; return }
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            overview = try await service.getOverview(tenantId: tid, refresh: refresh)
        } catch {
            overview = nil
            errorText = error.localizedDescription
        }
    }

    func enterVcn(_ vcn: NetworkVcnItem) {
        activeVcn = vcn
        detailTab = .subnets
        vcnDetail = nil
        Task { await loadVcnDetail(vcn) }
    }

    func exitVcn() {
        activeVcn = nil
        vcnDetail = nil
    }

    func loadVcnDetail(_ vcn: NetworkVcnItem, refresh: Bool = false) async {
        guard let tid = tenantIdValue else { return }
        detailLoading = true
        errorText = nil
        defer { detailLoading = false }
        do {
            vcnDetail = try await service.getVcnDetail(tenantId: tid, vcnId: vcn.id, compartmentId: vcn.compartmentId, refresh: refresh)
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: - VCN & Public IP

    func openCreateVcn() {
        newVcnName = ""
        newVcnCidr = "10.0.0.0/16"
        newVcnDns = ""
        newVcnIpv6 = false
        newVcnQuickSetup = true
        formError = nil
        activeSheet = .createVcn
    }

    func submitCreateVcn() {
        guard let tid = tenantIdValue, !formBusy else { return }
        let name = newVcnName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { formError = "请输入 VCN 名称"; return }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                try await service.createVcn(
                    tenantId: tid,
                    displayName: name,
                    cidrBlock: newVcnCidr.trimmingCharacters(in: .whitespacesAndNewlines),
                    dnsLabel: newVcnDns.trimmingCharacters(in: .whitespacesAndNewlines),
                    isIpv6Enabled: newVcnIpv6,
                    quickSetup: newVcnQuickSetup
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 已创建 VCN")
                await loadOverview()
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func deleteVcn(_ vcn: NetworkVcnItem) {
        guard let tid = tenantIdValue else { return }
        guard AppAlert.confirm(
            title: "删除 VCN",
            message: "确定删除 VCN「\(vcn.displayName)」？请先确保其下子网、网关与实例已清空。",
            confirmTitle: "删除",
            style: .critical
        ) else { return }
        Task {
            do {
                try await service.deleteVcn(tenantId: tid, vcnId: vcn.id)
                ToastCenter.shared.warn("✓ 已删除 VCN")
                await loadOverview()
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func openCreatePublicIp() {
        pubIpName = ""
        pubIpPrivateIpId = ""
        formError = nil
        activeSheet = .createPublicIp
    }

    func submitCreatePublicIp() {
        guard let tid = tenantIdValue, !formBusy else { return }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                try await service.createPublicIp(
                    tenantId: tid,
                    compartmentId: overview?.rootCompartmentId ?? "",
                    displayName: pubIpName.trimmingCharacters(in: .whitespacesAndNewlines),
                    privateIpId: pubIpPrivateIpId.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 已申请保留公网 IP")
                await loadOverview()
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func openEditPublicIp(_ ip: NetworkPublicIpItem) {
        pubIpTarget = ip
        pubIpName = ip.displayName
        pubIpPrivateIpId = ip.assignedEntityId
        pubIpUnassign = false
        formError = nil
        activeSheet = .editPublicIp
    }

    func submitEditPublicIp() {
        guard let tid = tenantIdValue, let target = pubIpTarget, !formBusy else { return }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                try await service.updatePublicIp(
                    tenantId: tid,
                    publicIpId: target.id,
                    displayName: pubIpName.trimmingCharacters(in: .whitespacesAndNewlines),
                    privateIpId: pubIpPrivateIpId.trimmingCharacters(in: .whitespacesAndNewlines),
                    unassign: pubIpUnassign
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 已更新保留公网 IP")
                await loadOverview()
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func deletePublicIp(_ ip: NetworkPublicIpItem) {
        guard let tid = tenantIdValue else { return }
        guard AppAlert.confirm(
            title: "释放保留公网 IP",
            message: "确定永久释放保留公网 IP「\(ip.ipAddress)」？释放后无法找回原 IP。",
            confirmTitle: "释放",
            style: .critical
        ) else { return }
        Task {
            do {
                try await service.deletePublicIp(tenantId: tid, publicIpId: ip.id)
                ToastCenter.shared.warn("✓ 已释放保留公网 IP")
                await loadOverview()
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    // MARK: - VCN Sub-resources

    func openCreateSubnet() {
        guard let d = vcnDetail else { return }
        subName = ""
        subCidr = "10.0.1.0/24"
        subDns = ""
        subPrivate = false
        subRouteTableId = d.vcn.defaultRouteTableId.isEmpty ? (d.routeTables.first?.id ?? "") : d.vcn.defaultRouteTableId
        subSecurityListId = d.vcn.defaultSecurityListId.isEmpty ? (d.securityLists.first?.id ?? "") : d.vcn.defaultSecurityListId
        formError = nil
        activeSheet = .createSubnet
    }

    func submitCreateSubnet() {
        guard let tid = tenantIdValue, let d = vcnDetail, let vcn = activeVcn, !formBusy else { return }
        let name = subName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { formError = "请输入子网名称"; return }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                try await service.createSubnet(
                    tenantId: tid,
                    vcnId: d.vcn.id,
                    compartmentId: d.vcn.compartmentId,
                    displayName: name,
                    cidrBlock: subCidr.trimmingCharacters(in: .whitespacesAndNewlines),
                    isPrivate: subPrivate,
                    routeTableId: subRouteTableId,
                    securityListId: subSecurityListId,
                    dnsLabel: subDns.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 已创建子网")
                await loadVcnDetail(vcn)
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func deleteSubnet(_ sub: NetworkSubnetItem) {
        guard let tid = tenantIdValue, let vcn = activeVcn else { return }
        guard AppAlert.confirm(title: "删除子网", message: "确定删除子网「\(sub.displayName)」？", confirmTitle: "删除", style: .critical) else { return }
        Task {
            do {
                try await service.deleteSubnet(tenantId: tid, subnetId: sub.id)
                ToastCenter.shared.warn("✓ 已删除子网")
                await loadVcnDetail(vcn)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func openAddRouteRule(_ rt: NetworkRouteTableItem) {
        targetRouteTable = rt
        routeDest = "0.0.0.0/0"
        routeEntityId = gatewayOptions.first?.id ?? ""
        routeDesc = ""
        formError = nil
        activeSheet = .addRouteRule
    }

    var gatewayOptions: [SelectOption] {
        var opts: [SelectOption] = []
        for g in vcnDetail?.internetGateways ?? [] { opts.append(SelectOption(id: g.id, title: "[IGW] \(g.displayName)")) }
        for g in vcnDetail?.natGateways ?? [] { opts.append(SelectOption(id: g.id, title: "[NAT] \(g.displayName)")) }
        for g in vcnDetail?.serviceGateways ?? [] { opts.append(SelectOption(id: g.id, title: "[SGW] \(g.displayName)")) }
        return opts
    }

    func submitAddRouteRule() {
        guard let tid = tenantIdValue, let rt = targetRouteTable, let vcn = activeVcn, !formBusy else { return }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                try await service.mutateRouteRule(
                    tenantId: tid, routeTableId: rt.id, action: "add",
                    destination: routeDest.trimmingCharacters(in: .whitespacesAndNewlines),
                    networkEntityId: routeEntityId.trimmingCharacters(in: .whitespacesAndNewlines),
                    description: routeDesc.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 路由表已更新")
                await loadVcnDetail(vcn)
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func deleteRouteRule(rt: NetworkRouteTableItem, rule: NetworkRouteRuleItem) {
        guard let tid = tenantIdValue, let vcn = activeVcn else { return }
        guard AppAlert.confirm(title: "删除路由规则", message: "确定删除目标 \(rule.destination) 的路由规则？", confirmTitle: "删除", style: .critical) else { return }
        Task {
            do {
                try await service.mutateRouteRule(tenantId: tid, routeTableId: rt.id, action: "delete", ruleIndex: rule.index)
                ToastCenter.shared.warn("✓ 已删除路由规则")
                await loadVcnDetail(vcn)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func openAddSecurityRule(_ sl: NetworkSecurityListItem, direction: String) {
        targetSecurityList = sl
        secCidr = "0.0.0.0/0"
        secProtocol = "TCP"
        secPortMin = "443"
        secPortMax = "443"
        secStateless = false
        secDesc = ""
        formError = nil
        activeSheet = .addSecurityRule(direction: direction)
    }

    func submitAddSecurityRule(direction: String) {
        guard let tid = tenantIdValue, let sl = targetSecurityList, let vcn = activeVcn, !formBusy else { return }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                let pMin = Int(secPortMin.trimmingCharacters(in: .whitespaces))
                let pMax = Int(secPortMax.trimmingCharacters(in: .whitespaces))
                try await service.mutateSecurityListRule(
                    tenantId: tid, securityListId: sl.id, direction: direction, action: "add",
                    cidr: secCidr.trimmingCharacters(in: .whitespacesAndNewlines),
                    protocolName: secProtocol,
                    portMin: (secProtocol == "TCP" || secProtocol == "UDP") ? pMin : nil,
                    portMax: (secProtocol == "TCP" || secProtocol == "UDP") ? pMax : nil,
                    isStateless: secStateless,
                    description: secDesc.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 安全列表规则已更新")
                await loadVcnDetail(vcn)
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func deleteSecurityRule(sl: NetworkSecurityListItem, direction: String, rule: NetworkSecurityRuleItem) {
        guard let tid = tenantIdValue, let vcn = activeVcn else { return }
        guard AppAlert.confirm(title: "删除安全规则", message: "确定删除该安全规则？", confirmTitle: "删除", style: .critical) else { return }
        Task {
            do {
                try await service.mutateSecurityListRule(tenantId: tid, securityListId: sl.id, direction: direction, action: "delete", ruleIndex: rule.index)
                ToastCenter.shared.warn("✓ 已删除安全规则")
                await loadVcnDetail(vcn)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func openCreateGateway(isIgw: Bool) {
        gatewayName = "\(vcnDetail?.vcn.displayName ?? "vcn")-\(isIgw ? "igw" : "nat")"
        formError = nil
        activeSheet = .createGateway(isIgw: isIgw)
    }

    func submitCreateGateway(isIgw: Bool) {
        guard let tid = tenantIdValue, let d = vcnDetail, let vcn = activeVcn, !formBusy else { return }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                let name = gatewayName.trimmingCharacters(in: .whitespacesAndNewlines)
                if isIgw {
                    try await service.mutateInternetGateway(tenantId: tid, vcnId: d.vcn.id, compartmentId: d.vcn.compartmentId, action: "create", displayName: name, isEnabled: true)
                } else {
                    try await service.mutateNatGateway(tenantId: tid, vcnId: d.vcn.id, compartmentId: d.vcn.compartmentId, action: "create", displayName: name)
                }
                activeSheet = nil
                ToastCenter.shared.success("✓ 网关创建成功")
                await loadVcnDetail(vcn)
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func toggleIgw(_ g: NetworkIgwItem) {
        guard let tid = tenantIdValue, let vcn = activeVcn else { return }
        Task {
            do {
                try await service.mutateInternetGateway(tenantId: tid, gatewayId: g.id, action: "toggle", isEnabled: !g.isEnabled)
                ToastCenter.shared.success("✓ 已更新 IGW 状态")
                await loadVcnDetail(vcn)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func deleteIgw(_ g: NetworkIgwItem) {
        guard let tid = tenantIdValue, let vcn = activeVcn else { return }
        guard AppAlert.confirm(title: "删除 IGW", message: "确定删除互联网网关「\(g.displayName)」？", confirmTitle: "删除", style: .critical) else { return }
        Task {
            do {
                try await service.mutateInternetGateway(tenantId: tid, gatewayId: g.id, action: "delete")
                ToastCenter.shared.warn("✓ 已删除 IGW")
                await loadVcnDetail(vcn)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func deleteNat(_ g: NetworkNatItem) {
        guard let tid = tenantIdValue, let vcn = activeVcn else { return }
        guard AppAlert.confirm(title: "删除 NAT 网关", message: "确定删除 NAT 网关「\(g.displayName)」？", confirmTitle: "删除", style: .critical) else { return }
        Task {
            do {
                try await service.mutateNatGateway(tenantId: tid, gatewayId: g.id, action: "delete")
                ToastCenter.shared.warn("✓ 已删除 NAT 网关")
                await loadVcnDetail(vcn)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func copyText(_ text: String, tip: String = "已复制到剪贴板") {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastCenter.shared.success("✓ \(tip)")
    }

    func clearError() { errorText = nil }
}
