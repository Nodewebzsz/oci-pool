import SwiftUI

/// 租户级网络管理弹窗集合
struct NetworkSheetHost: View {
    let sheet: NetworkSheet
    @ObservedObject var model: NetworkViewModel
    @EnvironmentObject private var appearance: AppearanceController
    @Environment(\.presentationMode) private var presentationMode

    private var dark: Bool { appearance.isDarkEffective }
    private var primaryText: Color { AppSheetSurface.primaryText(dark) }

    var body: some View {
        switch sheet {
        case .createVcn: createVcnSheet
        case .createPublicIp: createPublicIpSheet
        case .editPublicIp: editPublicIpSheet
        case .createSubnet: createSubnetSheet
        case .addRouteRule: addRouteRuleSheet
        case .addSecurityRule(let dir): addSecurityRuleSheet(direction: dir)
        case .createGateway(let isIgw): createGatewaySheet(isIgw: isIgw)
        }
    }

    private func chrome<Content: View, Footer: View>(
        title: String, systemImage: String, width: CGFloat = 480, height: CGFloat = 390,
        @ViewBuilder footer: () -> Footer, @ViewBuilder content: () -> Content
    ) -> some View {
        AppSheetChrome(
            title: title, systemImage: systemImage, width: width, height: height, fixedSize: true,
            onClose: { presentationMode.wrappedValue.dismiss() }, footer: footer, content: content
        )
    }

    private var createVcnSheet: some View {
        chrome(title: "创建虚拟云网络 (VCN)", systemImage: "network", width: 480, height: 400, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "创建 VCN", kind: .primary, isLoading: model.formBusy) { model.submitCreateVcn() }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                FormFieldRow(label: "VCN 名称", required: true) { AppTextField(text: $model.newVcnName, placeholder: "prod-vcn") }
                HStack(spacing: 12) {
                    FormFieldRow(label: "IPv4 CIDR", required: true) { AppTextField(text: $model.newVcnCidr, placeholder: "10.0.0.0/16") }
                    FormFieldRow(label: "DNS 标签") { AppTextField(text: $model.newVcnDns, placeholder: "prodvcn") }
                }
                Toggle(isOn: $model.newVcnQuickSetup) { Text(L("一键建网（自动创建 IGW、0.0.0.0/0 路由与公有子网）")).font(.system(size: 12)).foregroundColor(primaryText) }
                Toggle(isOn: $model.newVcnIpv6) { Text(L("启用 IPv6")).font(.system(size: 12)).foregroundColor(primaryText) }
                if let err = model.formError, !err.isEmpty { Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark)) }
            }
        }
    }

    private var createPublicIpSheet: some View {
        chrome(title: "申请保留公网 IP", systemImage: "globe", width: 460, height: 310, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "确认申请", kind: .primary, isLoading: model.formBusy) { model.submitCreatePublicIp() }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                FormFieldRow(label: "显示名称") { AppTextField(text: $model.pubIpName, placeholder: "edge-reserved-ip") }
                FormFieldRow(label: "绑定私网 IP OCID（选填）") { AppTextField(text: $model.pubIpPrivateIpId, placeholder: "ocid1.privateip.oc1...") }
                if let err = model.formError, !err.isEmpty { Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark)) }
            }
        }
    }

    private var editPublicIpSheet: some View {
        chrome(title: "管理保留公网 IP", systemImage: "pencil", width: 460, height: 340, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "保存", kind: .primary, isLoading: model.formBusy) { model.submitEditPublicIp() }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                FormFieldRow(label: "显示名称") { AppTextField(text: $model.pubIpName, placeholder: "名称") }
                Toggle(isOn: $model.pubIpUnassign) { Text(L("从当前实体解绑 (Unassign)")).font(.system(size: 12)).foregroundColor(primaryText) }
                if !model.pubIpUnassign {
                    FormFieldRow(label: "目标私网 IP OCID（选填）") { AppTextField(text: $model.pubIpPrivateIpId, placeholder: "ocid1.privateip.oc1...") }
                }
                if let err = model.formError, !err.isEmpty { Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark)) }
            }
        }
    }

    private var createSubnetSheet: some View {
        let rts = model.vcnDetail?.routeTables ?? []
        let sls = model.vcnDetail?.securityLists ?? []
        return chrome(title: "新建子网 (Subnet)", systemImage: "square.grid.2x2", width: 480, height: 430, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "创建子网", kind: .primary, isLoading: model.formBusy) { model.submitCreateSubnet() }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                FormFieldRow(label: "子网名称", required: true) { AppTextField(text: $model.subName, placeholder: "app-subnet") }
                HStack(spacing: 12) {
                    FormFieldRow(label: "CIDR", required: true) { AppTextField(text: $model.subCidr, placeholder: "10.0.1.0/24") }
                    FormFieldRow(label: "DNS 标签") { AppTextField(text: $model.subDns, placeholder: "appsub") }
                }
                Toggle(isOn: $model.subPrivate) { Text(L("私有子网（禁止 VNIC 分配公网 IP）")).font(.system(size: 12)).foregroundColor(primaryText) }
                HStack(spacing: 12) {
                    FormFieldRow(label: "路由表") {
                        SelectMenu(options: rts.map { SelectOption(id: $0.id, title: $0.displayName) },
                                   selection: Binding(get: { model.subRouteTableId.isEmpty ? nil : model.subRouteTableId }, set: { model.subRouteTableId = $0 ?? "" }),
                                   placeholder: "默认路由表", width: 195, allowClear: false)
                    }
                    FormFieldRow(label: "安全列表") {
                        SelectMenu(options: sls.map { SelectOption(id: $0.id, title: $0.displayName) },
                                   selection: Binding(get: { model.subSecurityListId.isEmpty ? nil : model.subSecurityListId }, set: { model.subSecurityListId = $0 ?? "" }),
                                   placeholder: "默认安全列表", width: 195, allowClear: false)
                    }
                }
                if let err = model.formError, !err.isEmpty { Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark)) }
            }
        }
    }

    private var addRouteRuleSheet: some View {
        let opts = model.gatewayOptions
        return chrome(title: "新增路由规则", systemImage: "arrow.triangle.branch", width: 460, height: 340, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "添加规则", kind: .primary, isLoading: model.formBusy) { model.submitAddRouteRule() }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                FormFieldRow(label: "目标网段 CIDR", required: true) { AppTextField(text: $model.routeDest, placeholder: "0.0.0.0/0") }
                FormFieldRow(label: "目标网关", required: true) {
                    if opts.isEmpty {
                        AppTextField(text: $model.routeEntityId, placeholder: "网关 OCID")
                    } else {
                        SelectMenu(options: opts, selection: Binding(get: { model.routeEntityId.isEmpty ? nil : model.routeEntityId }, set: { model.routeEntityId = $0 ?? "" }),
                                   placeholder: "选择网关", width: 310, allowClear: false)
                    }
                }
                FormFieldRow(label: "备注") { AppTextField(text: $model.routeDesc, placeholder: "Default route") }
                if let err = model.formError, !err.isEmpty { Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark)) }
            }
        }
    }

    private func addSecurityRuleSheet(direction: String) -> some View {
        let isEgress = direction == "egress"
        return chrome(title: isEgress ? "新增出站安全规则" : "新增入站安全规则", systemImage: "shield", width: 480, height: 420, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "添加规则", kind: .primary, isLoading: model.formBusy) { model.submitAddSecurityRule(direction: direction) }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    FormFieldRow(label: isEgress ? "目标 CIDR" : "源 CIDR", required: true) { AppTextField(text: $model.secCidr, placeholder: "0.0.0.0/0") }
                    FormFieldRow(label: "协议") {
                        SelectMenu(options: ["TCP", "UDP", "ICMP", "all"].map { SelectOption(id: $0, title: $0) },
                                   selection: Binding(get: { model.secProtocol }, set: { model.secProtocol = $0 ?? "TCP" }),
                                   placeholder: "TCP", width: 150, allowClear: false)
                    }
                }
                if model.secProtocol == "TCP" || model.secProtocol == "UDP" {
                    HStack(spacing: 12) {
                        FormFieldRow(label: "起始端口（留空全部）") { AppTextField(text: $model.secPortMin, placeholder: "443") }
                        FormFieldRow(label: "结束端口") { AppTextField(text: $model.secPortMax, placeholder: "443") }
                    }
                }
                FormFieldRow(label: "备注说明") { AppTextField(text: $model.secDesc, placeholder: "Allow HTTPS") }
                Toggle(isOn: $model.secStateless) { Text(L("无状态规则 (Stateless)")).font(.system(size: 12)).foregroundColor(primaryText) }
                if let err = model.formError, !err.isEmpty { Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark)) }
            }
        }
    }

    private func createGatewaySheet(isIgw: Bool) -> some View {
        chrome(title: isIgw ? "创建互联网网关 (IGW)" : "创建 NAT 网关", systemImage: "globe", width: 420, height: 240, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "确认创建", kind: .primary, isLoading: model.formBusy) { model.submitCreateGateway(isIgw: isIgw) }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                FormFieldRow(label: "网关名称", required: true) { AppTextField(text: $model.gatewayName, placeholder: isIgw ? "my-igw" : "my-nat") }
                if let err = model.formError, !err.isEmpty { Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark)) }
            }
        }
    }
}
