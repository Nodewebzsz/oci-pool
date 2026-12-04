import SwiftUI
import UIKit

/// 24 · 实例附属 VNIC 与 IPv6 完整管理页（对齐原型 24：3 格摘要、主/附属网卡列表、新建附属 VNIC、IPv6 增删与批量清理）
struct InstanceVnicManageView: View {
    let instance: InstanceItem
    let session: AppSession
    let palette: AppPalette

    @State private var vnicData = InstanceVnicFullData()
    @State private var isLoading: Bool = false
    @State private var isOperating: Bool = false
    @State private var showCreateVnicSheet: Bool = false
    @State private var showDeleteAllSecondaryConfirm: Bool = false
    @State private var pendingDeleteVnic: VnicAttachmentDetailItem? = nil
    @State private var pendingCreateIpv6Vnic: VnicAttachmentDetailItem? = nil
    @State private var pendingDeleteIpv6: (vnic: VnicAttachmentDetailItem, address: String)? = nil

    // 新建附属 VNIC 表单状态（严格对齐后端 ipv6CountPerVnic 必填参数）
    @State private var selectedSubnetId: String = ""
    @State private var useCustomSubnetInput: Bool = false
    @State private var createVnicCount: Int = 1
    @State private var createIpv6PerVnic: Int = 1

    private func displayIp(_ ip: String) -> String {
        guard !ip.isEmpty else { return "—" }
        return session.isMasked ? PrivacyMasker.maskIP(ip) : ip
    }

    private func displayInstanceName(_ name: String) -> String {
        session.isMasked ? PrivacyMasker.maskName(name) : name
    }

    private func displayOcid(_ ocid: String) -> String {
        guard session.isMasked, ocid.count > 12 else { return ocid }
        return "\(ocid.prefix(12))••••••\(ocid.suffix(6))"
    }

    private var secondaryCount: Int {
        vnicData.vnics.filter { !$0.isPrimary }.count
    }

    private var availableSubnets: [String] {
        let unique = Array(Set(vnicData.vnics.map(\.subnetId).filter { !$0.isEmpty })).sorted()
        if unique.isEmpty && !vnicData.defaultSubnetId.isEmpty {
            return [vnicData.defaultSubnetId]
        }
        return unique
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 13) {
                // 1. 顶部 3 格摘要 + 快捷创建/批量清理条
                OciCard(palette: palette) {
                    VStack(spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L(displayInstanceName(instance.displayName)))
                                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                Text(L("\(instance.regionFlag) \(instance.regionCode) · 附属弹性网卡与多 IPv6 编排"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            StatusPill(text: instance.shape, tone: .neutral, palette: palette, mono: true)
                        }

                        HStack(spacing: 8) {
                            metricTile(title: "VNIC 总数", value: "\(vnicData.totalVnicCount)", sub: "附属 \(secondaryCount) 块", tint: palette.accent)
                            metricTile(title: "公网 IPv4", value: "\(vnicData.totalIpv4Count)", sub: "含主/辅网卡", tint: palette.teal)
                            metricTile(title: "IPv6 地址", value: "\(vnicData.totalIpv6Count)", sub: "双栈多地址", tint: palette.onSuccessSoft)
                        }

                        HStack(spacing: 8) {
                            Button {
                                selectedSubnetId = availableSubnets.first ?? vnicData.defaultSubnetId
                                useCustomSubnetInput = availableSubnets.isEmpty
                                createVnicCount = 1
                                createIpv6PerVnic = 1
                                showCreateVnicSheet = true
                            } label: {
                                Label(L("新增附属 VNIC"), systemImage: "plus.circle.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.onAccent)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                    .background(palette.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .disabled(isOperating)
                            .buttonStyle(.plain)

                            Button {
                                showDeleteAllSecondaryConfirm = true
                            } label: {
                                Label(L("清理附属"), systemImage: "trash")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(secondaryCount == 0 ? palette.textTertiary : palette.danger)
                                    .padding(.horizontal, 14)
                                    .frame(height: 40)
                                    .background(secondaryCount == 0 ? palette.tile : palette.dangerSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .disabled(secondaryCount == 0 || isOperating)
                            .buttonStyle(.plain)
                        }
                    }
                }

                // 2. VNIC 列表
                if isLoading && !vnicData.loaded {
                    OciCard(palette: palette) {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(L("正在从 OCI 拉取完整 VNIC 拓扑与 IPv6 地址…"))
                                .font(.system(size: 13))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                } else if vnicData.vnics.isEmpty {
                    OciCard(palette: palette) {
                        VStack(spacing: 8) {
                            Image(systemName: "network.slash")
                                .font(.system(size: 26))
                                .foregroundStyle(palette.textTertiary)
                            Text(L("暂未获取到该实例的 VNIC 数据"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text(L("请点击右上角刷新按钮，从 OCI 云端重新同步网卡拓扑。"))
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 22)
                    }
                } else {
                    ForEach(vnicData.vnics) { vnic in
                        vnicCard(vnic)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("VNIC 与 IPv6 管理"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await loadData(forceRefresh: true) }
                } label: {
                    if isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                }
                .disabled(isLoading || isOperating)
            }
        }
        .task {
            await loadData(forceRefresh: false)
        }
        .refreshable {
            await loadData(forceRefresh: true)
        }
        .sheet(isPresented: $showCreateVnicSheet) {
            createSecondaryVnicSheet
        }
        .ociConfirmDialog(
            isPresented: $showDeleteAllSecondaryConfirm,
            title: "清理全部附属 VNIC？",
            message: "该操作将卸载并删除此实例上的全部 \(secondaryCount) 块附属网卡及其关联的公网 IPv4 / IPv6（主网卡不受影响）。",
            confirmTitle: "确认清理 \(secondaryCount) 块网卡",
            isDestructive: true,
            palette: palette
        ) {
            Task { await deleteAllSecondaryVnics() }
        }
        .ociConfirmDialog(
            isPresented: Binding(
                get: { pendingDeleteVnic != nil },
                set: { if !$0 { pendingDeleteVnic = nil } }
            ),
            title: "卸载此附属 VNIC？",
            message: "卸载后该网卡绑定的公网 IPv4 与全部 IPv6 地址将一并释放，无法恢复。",
            detailMono: pendingDeleteVnic.map { displayInstanceName($0.displayName) },
            confirmTitle: "确认卸载删除",
            isDestructive: true,
            palette: palette
        ) {
            if let target = pendingDeleteVnic {
                pendingDeleteVnic = nil
                Task { await deleteVnic(target) }
            }
        }
        .ociConfirmDialog(
            isPresented: Binding(
                get: { pendingCreateIpv6Vnic != nil },
                set: { if !$0 { pendingCreateIpv6Vnic = nil } }
            ),
            title: "新增 IPv6 将强制重启实例",
            message: "后端分配新 IPv6 后将立即调用 OCI 强制重启（RESET）刷新网络栈，正在运行的 SSH 与业务进程会被中断。是否继续？",
            detailMono: pendingCreateIpv6Vnic.map { displayInstanceName($0.displayName) },
            confirmTitle: "确认分配并重启",
            isDestructive: true,
            palette: palette
        ) {
            if let target = pendingCreateIpv6Vnic {
                pendingCreateIpv6Vnic = nil
                Task { await createIpv6(for: target) }
            }
        }
        .ociConfirmDialog(
            isPresented: Binding(
                get: { pendingDeleteIpv6 != nil },
                set: { if !$0 { pendingDeleteIpv6 = nil } }
            ),
            title: "删除该 IPv6 地址？",
            message: "将从网卡释放该 IPv6 地址，依赖该地址的入站连接将中断。",
            detailMono: pendingDeleteIpv6.map { displayIp($0.address) },
            confirmTitle: "确认删除 IPv6",
            isDestructive: true,
            palette: palette
        ) {
            if let pair = pendingDeleteIpv6 {
                pendingDeleteIpv6 = nil
                Task { await deleteIpv6(vnic: pair.vnic, address: pair.address) }
            }
        }
    }

    private func vnicCard(_ vnic: VnicAttachmentDetailItem) -> some View {
        OciCard(palette: palette) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    Image(systemName: vnic.isPrimary ? "network.badge.shield.half.filled" : "network")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(vnic.isPrimary ? palette.accent : palette.teal)
                        .frame(width: 32, height: 32)
                        .background(vnic.isPrimary ? palette.accentSoft : palette.tealSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(L(displayInstanceName(vnic.displayName)))
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            StatusPill(
                                text: vnic.isPrimary ? "主网卡 · 不可删" : "附属网卡",
                                tone: vnic.isPrimary ? .accent : .teal,
                                palette: palette
                            )
                        }
                        Text(L(displayOcid(vnic.vnicId)))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(palette.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    StatusPill(text: vnic.lifecycleState, tone: .success, palette: palette, mono: true)
                }

                // 公网 & 私网 IPv4（遵循全局脱敏开关）
                HStack(spacing: 8) {
                    ipInfoBox(
                        label: "公网 IPv4",
                        displayValue: vnic.publicIp.isEmpty ? "无公网 IP" : displayIp(vnic.publicIp),
                        rawValue: vnic.publicIp,
                        copyable: !vnic.publicIp.isEmpty
                    )
                    ipInfoBox(
                        label: "私网 IPv4",
                        displayValue: vnic.privateIp.isEmpty ? "—" : displayIp(vnic.privateIp),
                        rawValue: vnic.privateIp,
                        copyable: !vnic.privateIp.isEmpty
                    )
                }

                // IPv6 地址列表与新增按钮（新增触发强制重启二次确认）
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L("IPv6 地址 (\(vnic.ipv6Addresses.count))"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            Text(L("注：新增 IPv6 后后端将自动强制重启实例 (RESET)"))
                                .font(.system(size: 10))
                                .foregroundStyle(palette.warning)
                        }
                        Spacer()
                        Button {
                            pendingCreateIpv6Vnic = vnic
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10.5, weight: .bold))
                                Text(L("新增 IPv6"))
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .foregroundStyle(palette.teal)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(palette.tealSoft)
                            .clipShape(Capsule())
                        }
                        .disabled(isOperating)
                        .buttonStyle(.plain)
                    }

                    if vnic.ipv6Addresses.isEmpty {
                        OciRecessedBox(palette: palette, padding: 9) {
                            Text(L("当前网卡尚未分配 IPv6 地址，点击右上角可按需分配。"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textTertiary)
                        }
                    } else {
                        ForEach(vnic.ipv6Addresses, id: \.self) { addr in
                            OciRecessedBox(palette: palette, padding: 9) {
                                HStack(spacing: 8) {
                                    Text(L(displayIp(addr)))
                                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button {
                                        UIPasteboard.general.string = addr
                                        session.toast.show("已复制 IPv6 地址")
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                            .font(.system(size: 12))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(L("复制 IPv6"))

                                    Button {
                                        pendingDeleteIpv6 = (vnic, addr)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 12))
                                            .foregroundStyle(palette.danger)
                                    }
                                    .disabled(isOperating)
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(L("删除 IPv6"))
                                }
                            }
                        }
                    }
                }

                // 附属网卡提供独立卸载入口
                if !vnic.isPrimary {
                    Divider().overlay(palette.border.opacity(0.6))
                    Button {
                        pendingDeleteVnic = vnic
                    } label: {
                        Label(L("卸载此附属 VNIC"), systemImage: "eject")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.danger)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(palette.dangerSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .disabled(isOperating)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var createSecondaryVnicSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(L("目标子网 (Subnet)"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                if !availableSubnets.isEmpty {
                                    Button(L(useCustomSubnetInput ? "使用子网选择器" : "手动输入 OCID")) {
                                        useCustomSubnetInput.toggle()
                                    }
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .buttonStyle(.plain)
                                }
                            }

                            if !availableSubnets.isEmpty && !useCustomSubnetInput {
                                OciSelectField(
                                    title: "选择所属 VCN 子网",
                                    selectedValue: selectedSubnetId,
                                    options: availableSubnets.enumerated().map { idx, sub in
                                        let label = idx == 0 ? "主网卡所在公网子网" : "实例子网 #\(idx + 1)"
                                        return OciSelectOption(
                                            id: sub,
                                            title: label,
                                            subtitle: displayOcid(sub),
                                            systemImage: "network",
                                            badge: idx == 0 ? "推荐" : nil
                                        )
                                    },
                                    palette: palette,
                                    onSelect: { selectedSubnetId = $0 }
                                )
                            } else {
                                TextField("ocid1.subnet.oc1...", text: $selectedSubnetId)
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(11)
                                    .background(palette.recessed)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                            }

                            Divider().overlay(palette.border.opacity(0.6))

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("新增附属网卡数量"))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Text(L("单次 1~4 块（受实例 OCPU 上限约束）"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Spacer()
                                Stepper(L("\(createVnicCount) 块"), value: $createVnicCount, in: 1...4)
                                    .labelsHidden()
                                Text(L("\(createVnicCount) 块"))
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.accent)
                                    .frame(minWidth: 36, alignment: .trailing)
                            }

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("每块网卡分配 IPv6 数"))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Text(L("后端必填参数 ipv6CountPerVnic（0~5 个）"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Spacer()
                                Stepper(L("\(createIpv6PerVnic) 个"), value: $createIpv6PerVnic, in: 0...5)
                                    .labelsHidden()
                                Text(L("\(createIpv6PerVnic) 个"))
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.teal)
                                    .frame(minWidth: 36, alignment: .trailing)
                            }
                        }
                    }

                    OciPrimaryButton(
                        title: "立即创建附属 VNIC",
                        systemImage: "plus.circle.fill",
                        isLoading: isOperating,
                        palette: palette
                    ) {
                        Task { await createSecondaryVnic() }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("新增附属 VNIC"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { showCreateVnicSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 数据与操作

    private func loadData(forceRefresh: Bool) async {
        if session.isDemoMode {
            if !vnicData.loaded || forceRefresh {
                vnicData = DemoDataCatalog.demoVnicFullData(for: instance)
            }
            return
        }
        isLoading = true
        defer { isLoading = false }
        let svc = VnicDetailBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            vnicData = forceRefresh
                ? try await svc.refreshData(ociInstanceId: instance.instanceId)
                : try await svc.loadData(ociInstanceId: instance.instanceId)
        } catch {
            vnicData.loaded = true
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func createSecondaryVnic() async {
        let subnet = selectedSubnetId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !subnet.isEmpty else {
            session.toast.show("请填写或选择有效的子网 OCID", isError: true)
            return
        }
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            let nextIdx = vnicData.vnics.count
            for i in 0..<createVnicCount {
                let item = VnicAttachmentDetailItem(
                    vnicId: "ocid1.vnic.oc1.secondary.demo\(nextIdx + i)",
                    displayName: "secondary-vnic-0\(nextIdx + i)",
                    isPrimary: false,
                    privateIp: "10.0.0.\(50 + nextIdx + i)",
                    publicIp: "140.238.19.\(90 + nextIdx + i)",
                    subnetId: subnet,
                    lifecycleState: "AVAILABLE",
                    ipv6Addresses: []
                )
                vnicData.vnics.append(item)
            }
            recomputeDemoCounts()
            showCreateVnicSheet = false
            session.toast.show("演示模式：已新增 \(createVnicCount) 块附属 VNIC")
            return
        }
        let svc = VnicDetailBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.createSecondaryVnic(
                ociInstanceId: instance.instanceId,
                subnetId: subnet,
                count: createVnicCount,
                ipv6CountPerVnic: createIpv6PerVnic
            )
            showCreateVnicSheet = false
            session.toast.show(msg)
            await loadData(forceRefresh: false)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func deleteVnic(_ target: VnicAttachmentDetailItem) async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            vnicData.vnics.removeAll { $0.vnicId == target.vnicId }
            recomputeDemoCounts()
            session.toast.show("已卸载附属网卡 \(target.displayName)")
            return
        }
        let svc = VnicDetailBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.deleteVnic(ociInstanceId: instance.instanceId, vnicId: target.vnicId)
            session.toast.show(msg)
            await loadData(forceRefresh: false)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func createIpv6(for vnic: VnicAttachmentDetailItem) async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            if let idx = vnicData.vnics.firstIndex(where: { $0.vnicId == vnic.vnicId }) {
                let hex = String(format: "%04x", Int.random(in: 0x1000...0xffff))
                vnicData.vnics[idx].ipv6Addresses.append("2603:c020:4:8100::\(hex)")
                recomputeDemoCounts()
            }
            session.toast.show("演示模式：已为 \(vnic.displayName) 新增 IPv6 地址")
            return
        }
        let svc = VnicDetailBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.createIpv6(ociInstanceId: instance.instanceId, vnicId: vnic.vnicId, count: 1)
            session.toast.show(msg)
            await loadData(forceRefresh: false)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func deleteIpv6(vnic: VnicAttachmentDetailItem, address: String) async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            if let idx = vnicData.vnics.firstIndex(where: { $0.vnicId == vnic.vnicId }) {
                vnicData.vnics[idx].ipv6Addresses.removeAll { $0 == address }
                recomputeDemoCounts()
            }
            session.toast.show("已删除 IPv6 地址")
            return
        }
        let svc = VnicDetailBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.deleteIpv6(ociInstanceId: instance.instanceId, vnicId: vnic.vnicId, ipv6Address: address)
            session.toast.show(msg)
            await loadData(forceRefresh: false)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func deleteAllSecondaryVnics() async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            vnicData.vnics.removeAll { !$0.isPrimary }
            recomputeDemoCounts()
            session.toast.show("已清理全部附属 VNIC")
            return
        }
        let svc = VnicDetailBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.deleteAllSecondary(ociInstanceId: instance.instanceId)
            session.toast.show(msg)
            await loadData(forceRefresh: false)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func recomputeDemoCounts() {
        vnicData.totalVnicCount = vnicData.vnics.count
        vnicData.totalIpv4Count = vnicData.vnics.filter { !$0.publicIp.isEmpty }.count
        vnicData.totalIpv6Count = vnicData.vnics.reduce(0) { $0 + $1.ipv6Addresses.count }
    }

    private func metricTile(title: String, value: String, sub: String, tint: Color) -> some View {
        OciRecessedBox(palette: palette, padding: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L(title))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
                Text(L(value))
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
                Text(L(sub))
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
            }
        }
    }

    private func ipInfoBox(label: String, displayValue: String, rawValue: String, copyable: Bool) -> some View {
        OciRecessedBox(palette: palette, padding: 9) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(L(label))
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    if copyable {
                        Button {
                            UIPasteboard.general.string = rawValue
                            session.toast.show("已复制 \(label)")
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(L(displayValue))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }
}
