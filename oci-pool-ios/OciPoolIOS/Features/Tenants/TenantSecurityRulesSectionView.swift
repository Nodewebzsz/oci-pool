import SwiftUI

/// 23 · 租户安全组与防火墙端口放行子模块（对齐原型 23：入站/出站切换、SSH/HTTP/HTTPS/RDP 快捷放行、自定义端口校验与删除确认）
struct TenantSecurityRulesSectionView: View {
    enum DirectionTab: String, CaseIterable, Hashable {
        case ingress = "入站规则 (Ingress)"
        case egress = "出站规则 (Egress)"

        var apiValue: String {
            self == .ingress ? "ingress" : "egress"
        }
    }

    enum ProtocolOption: String, CaseIterable, Hashable {
        case tcp = "6"
        case udp = "17"
        case icmp = "1"
        case all = "all"

        var label: String {
            switch self {
            case .tcp: return "TCP"
            case .udp: return "UDP"
            case .icmp: return "ICMP"
            case .all: return "ALL"
            }
        }
    }

    let tenant: TenantItem
    let session: AppSession
    let palette: AppPalette

    @State private var directionTab: DirectionTab = .ingress
    @State private var rules: [SecurityRuleRecord] = []
    @State private var isLoading: Bool = false
    @State private var loadError: String? = nil
    @State private var latestRuleWarning: String? = nil
    @State private var isOperating: Bool = false
    @State private var showAddRuleSheet: Bool = false
    @State private var pendingDeleteRule: SecurityRuleRecord? = nil

    // 新增放行规则表单状态
    @State private var draftDirection: DirectionTab = .ingress
    @State private var draftProtocol: ProtocolOption = .tcp
    @State private var draftCidr: String = "0.0.0.0/0"
    @State private var draftPorts: String = "443"
    @State private var draftIcmpType: String = "8"

    private var filteredRules: [SecurityRuleRecord] {
        rules.filter { $0.direction.lowercased() == directionTab.apiValue }
    }

    private var isOverlyPermissiveDraft: Bool {
        let cleanCidr = draftCidr.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPorts = draftPorts.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return cleanCidr == "0.0.0.0/0" && (draftProtocol == .all || cleanPorts.isEmpty || cleanPorts == "ALL")
    }

    var body: some View {
        VStack(spacing: 13) {
            // 1. 顶部方向分段 + 快捷端口放行条
            OciCard(palette: palette) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        Label(L("VCN 安全列表与端口放行"), systemImage: "shield.lefthalf.filled")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Button {
                            Task { await loadRules() }
                        } label: {
                            HStack(spacing: 3) {
                                if isLoading {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 11))
                                    Text(L("刷新"))
                                }
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        }
                        .disabled(isLoading)
                        .buttonStyle(.plain)
                    }

                    OciSegmentedControl(
                        items: DirectionTab.allCases,
                        selection: $directionTab,
                        title: { tab in
                            let count = rules.filter { $0.direction.lowercased() == tab.apiValue }.count
                            return "\(tab == .ingress ? "入站 Ingress" : "出站 Egress") (\(count))"
                        },
                        palette: palette
                    )

                    // 一键预填快捷放行条
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            quickAllowChip(title: "+ SSH 22", proto: .tcp, ports: "22")
                            quickAllowChip(title: "+ HTTP 80", proto: .tcp, ports: "80")
                            quickAllowChip(title: "+ HTTPS 443", proto: .tcp, ports: "443")
                            quickAllowChip(title: "+ RDP 3389", proto: .tcp, ports: "3389")
                            Button {
                                openAddSheet(direction: directionTab, proto: .tcp, ports: "")
                            } label: {
                                Text(L("+ 自定义端口"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(palette.onAccent)
                                    .padding(.horizontal, 10)
                                    .frame(height: 30)
                                    .background(palette.accent)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // 后端高危规则兜底告警横幅（POST /tenants/security-rules 返回 warning 时展示）
            if let warn = latestRuleWarning, !warn.isEmpty {
                OciCard(palette: palette, padding: 12, borderColor: palette.warning.opacity(0.6)) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(palette.warning)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("后端安全策略提醒"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(palette.onWarningSoft)
                            Text(L(warn))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        Button {
                            latestRuleWarning = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(palette.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 2. 规则明细列表（明确区分加载失败态与真实空列表）
            OciSectionHeader(
                title: directionTab == .ingress ? "已生效入站规则" : "已生效出站规则",
                trailingText: loadError != nil ? "查询失败" : "\(filteredRules.count) 条",
                palette: palette
            )

            if isLoading && rules.isEmpty {
                OciCard(palette: palette) {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(L("正在从 OCI Security List 拉取安全规则…"))
                            .font(.system(size: 13))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                }
            } else if let err = loadError, rules.isEmpty {
                OciCard(palette: palette, borderColor: palette.dangerBorder) {
                    VStack(spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.octagon.fill")
                                .foregroundStyle(palette.danger)
                            Text(L("安全规则拉取失败"))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.danger)
                            Spacer()
                        }
                        Text(L(err))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            Task { await loadRules() }
                        } label: {
                            Label(L("重新查询安全规则"), systemImage: "arrow.clockwise")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(palette.accentSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if filteredRules.isEmpty {
                OciCard(palette: palette) {
                    VStack(spacing: 6) {
                        Text(L("当前方向暂无自定义安全规则"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text(L("点击上方快捷放行标签（SSH / HTTP / HTTPS / 自定义）即可向默认安全列表写入规则。"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                }
            } else {
                ForEach(filteredRules) { rule in
                    ruleCard(rule)
                }
            }
        }
        .task(id: tenant.id) {
            await loadRules()
        }
        .sheet(isPresented: $showAddRuleSheet) {
            addRuleSheet
        }
        .ociConfirmDialog(
            isPresented: Binding(
                get: { pendingDeleteRule != nil },
                set: { if !$0 { pendingDeleteRule = nil } }
            ),
            title: "删除这条安全放行规则？",
            message: "将从 OCI 默认安全列表移除此规则。若删除 SSH 22 端口可能导致当前远程连接断开。",
            detailMono: pendingDeleteRule.map { "\($0.protocolName) · 端口 \($0.ports) · \($0.sourceCidr)" },
            confirmTitle: "确认删除规则",
            isDestructive: true,
            palette: palette
        ) {
            if let target = pendingDeleteRule {
                pendingDeleteRule = nil
                Task { await deleteRule(target) }
            }
        }
    }

    private func quickAllowChip(title: String, proto: ProtocolOption, ports: String) -> some View {
        Button {
            openAddSheet(direction: .ingress, proto: proto, ports: ports)
        } label: {
            Text(L(title))
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.accent)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(palette.accentSoft)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(palette.accentBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func openAddSheet(direction: DirectionTab, proto: ProtocolOption, ports: String) {
        draftDirection = direction
        draftProtocol = proto
        draftCidr = "0.0.0.0/0"
        draftPorts = ports
        draftIcmpType = "8"
        showAddRuleSheet = true
    }

    private func ruleCard(_ rule: SecurityRuleRecord) -> some View {
        let protoTone: PillTone = {
            switch rule.protocolName.uppercased() {
            case "TCP": return .accent
            case "UDP": return .teal
            case "ICMP": return .info
            default: return .warning
            }
        }()

        return OciCard(palette: palette, padding: 13) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    StatusPill(text: rule.protocolName, tone: protoTone, palette: palette, mono: true)
                    Text(L("端口 \(rule.ports)"))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Button {
                        pendingDeleteRule = rule
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.danger)
                            .frame(width: 30, height: 30)
                            .background(palette.dangerSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .disabled(isOperating)
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("删除安全规则"))
                }

                OciRecessedBox(palette: palette, padding: 9) {
                    HStack {
                        Text(L(rule.direction == "ingress" ? "源 CIDR" : "目标 CIDR"))
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        Text(L(rule.sourceCidr))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                    }
                }

                if !rule.description.isEmpty {
                    Text(L(rule.description))
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                }

                if let warning = rule.warning, !warning.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.warning)
                        Text(L(warning))
                            .font(.system(size: 11))
                            .foregroundStyle(palette.onWarningSoft)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.warningSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
    }

    private var addRuleSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(L("流量方向"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            OciSegmentedControl(
                                items: DirectionTab.allCases,
                                selection: $draftDirection,
                                title: { $0 == .ingress ? "入站 (Ingress)" : "出站 (Egress)" },
                                palette: palette
                            )

                            Text(L("传输协议"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            OciSegmentedControl(
                                items: ProtocolOption.allCases,
                                selection: $draftProtocol,
                                title: { $0.label },
                                palette: palette
                            )

                            VStack(alignment: .leading, spacing: 5) {
                                Text(L(draftDirection == .ingress ? "来源 CIDR 网段" : "目标 CIDR 网段"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                TextField("0.0.0.0/0", text: $draftCidr)
                                    .font(.system(size: 13.5, design: .monospaced))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(11)
                                    .background(palette.recessed)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                            }

                            if draftProtocol == .tcp || draftProtocol == .udp {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(L("目标端口或端口范围（1–65535，例如 443 或 8000-8080，留空表示 ALL）"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                    TextField("22 / 443 / 8000-8080", text: $draftPorts)
                                        .font(.system(size: 13.5, design: .monospaced))
                                        .keyboardType(.numbersAndPunctuation)
                                        .padding(11)
                                        .background(palette.recessed)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                                }
                            } else if draftProtocol == .icmp {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(L("ICMP Type（常用 8=Ping Echo，留空放行全部 ICMP）"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                    TextField("8", text: $draftIcmpType)
                                        .font(.system(size: 13.5, design: .monospaced))
                                        .keyboardType(.numberPad)
                                        .padding(11)
                                        .background(palette.recessed)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                                }
                            }

                            if isOverlyPermissiveDraft {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(palette.warning)
                                    Text(L("安全提示：对 0.0.0.0/0 放行全部协议/端口将暴露实例所有监听服务，生产环境建议仅放行必要端口或限定固定来源 IP。"))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.onWarningSoft)
                                }
                                .padding(10)
                                .background(palette.warningSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }

                    OciPrimaryButton(
                        title: "写入 OCI 安全列表",
                        systemImage: "checkmark.shield.fill",
                        isLoading: isOperating,
                        palette: palette
                    ) {
                        Task { await submitAddRule() }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("新增放行规则"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { showAddRuleSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 校验与接口调用

    private func validatePortExpression(_ expr: String) -> Bool {
        let trimmed = expr.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.uppercased() == "ALL" { return true }
        let parts = trimmed.split(separator: "-")
        if parts.count == 1, let p = Int(parts[0]) {
            return (1...65535).contains(p)
        }
        if parts.count == 2, let start = Int(parts[0]), let end = Int(parts[1]) {
            return (1...65535).contains(start) && (1...65535).contains(end) && start <= end
        }
        return false
    }

    private func loadRules() async {
        loadError = nil
        if session.isDemoMode {
            if rules.isEmpty {
                rules = DemoDataCatalog.securityRules
            }
            return
        }
        isLoading = true
        defer { isLoading = false }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            // 后端 /tenants/security-rules 必填 type 参数，并行拉取 ingress 与 egress
            async let ingressTask = svc.fetchSecurityRules(tenantId: tenant.id, type: "ingress")
            async let egressTask = svc.fetchSecurityRules(tenantId: tenant.id, type: "egress")
            let (ingress, egress) = try await (ingressTask, egressTask)
            rules = ingress + egress
            loadError = nil
        } catch {
            loadError = error.localizedDescription
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func submitAddRule() async {
        let cidr = draftCidr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cidr.contains("/") else {
            session.toast.show("请输入合法 CIDR 网段，例如 0.0.0.0/0", isError: true)
            return
        }
        let ports = (draftProtocol == .tcp || draftProtocol == .udp)
            ? draftPorts.trimmingCharacters(in: .whitespacesAndNewlines)
            : "ALL"
        if (draftProtocol == .tcp || draftProtocol == .udp) && !validatePortExpression(ports) {
            session.toast.show("端口格式无效，请填写 1-65535 范围内的单端口或起止范围", isError: true)
            return
        }
        let finalPorts = ports.isEmpty ? "ALL" : ports
        isOperating = true
        defer { isOperating = false }

        if session.isDemoMode {
            let newItem = SecurityRuleRecord(
                id: "sr-demo-\(Int.random(in: 100...9999))",
                direction: draftDirection.apiValue,
                protocolName: draftProtocol.label,
                sourceCidr: cidr,
                ports: finalPorts,
                icmpType: draftProtocol == .icmp ? draftIcmpType : "",
                description: "\(draftProtocol.label) \(finalPorts) 放行规则",
                warning: isOverlyPermissiveDraft ? "全端口对公网开放，请确认业务需要" : nil
            )
            rules.insert(newItem, at: 0)
            directionTab = draftDirection
            showAddRuleSheet = false
            session.toast.show("演示模式：已新增 \(draftProtocol.label) \(finalPorts) 安全规则")
            return
        }

        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let res = try await svc.addSecurityRule(
                tenantId: tenant.id,
                direction: draftDirection.apiValue,
                protocolCode: draftProtocol.rawValue,
                sourceCidr: cidr,
                ports: finalPorts == "ALL" ? "" : finalPorts,
                icmpType: draftProtocol == .icmp ? draftIcmpType : ""
            )
            directionTab = draftDirection
            showAddRuleSheet = false
            latestRuleWarning = res.warning
            if let warn = res.warning, !warn.isEmpty {
                session.toast.show("\(res.message) · \(warn)")
            } else {
                session.toast.show(res.message)
            }
            await loadRules()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func deleteRule(_ target: SecurityRuleRecord) async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            rules.removeAll { $0.id == target.id }
            session.toast.show("已删除规则 \(target.protocolName) \(target.ports)")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.deleteSecurityRule(ruleId: target.id, tenantId: tenant.id)
            rules.removeAll { $0.id == target.id }
            session.toast.show(msg)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }
}
