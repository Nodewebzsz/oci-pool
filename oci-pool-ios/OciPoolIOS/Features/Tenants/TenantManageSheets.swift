import SwiftUI
import UIKit

/// F6 · 租户维护通用操作弹窗集合（修改别名 / 同步实例 / 探活检测 / 验证码安全导出 + ShareSheet / 高危删除）
enum TenantMaintenanceRunner {
    static func syncInstances(tenant: TenantItem, session: AppSession) async {
        if session.isDemoMode {
            session.toast.show("演示模式：已同步租户 \(tenant.name) 的云端实例列表")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.syncTenantInstances(tenantId: tenant.id)
            session.toast.show(msg)
            await session.refreshAll()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    static func checkStatus(tenant: TenantItem, session: AppSession) async {
        if session.isDemoMode {
            session.toast.show("演示模式：租户 \(tenant.name) 探活正常（API 200）")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.checkAccountStatus(tenantId: tenant.id)
            session.toast.show(msg)
            await session.refreshAll()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }
}

/// 修改租户自定义别名弹窗（POST /tenants/updateCustomName）
struct TenantRenameSheet: View {
    let tenant: TenantItem
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var aliasDraft: String
    @State private var isSubmitting: Bool = false

    init(tenant: TenantItem, session: AppSession, palette: AppPalette) {
        self.tenant = tenant
        self.session = session
        self.palette = palette
        _aliasDraft = State(initialValue: tenant.distinctCustomAlias)
    }

    private var displayedCloudTenancyName: String {
        session.isMasked ? PrivacyMasker.maskName(tenant.resolvedTenancyName) : tenant.resolvedTenancyName
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L("租户显示别名"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                        TextField(L("输入易辨识的租户备注名称"), text: $aliasDraft)
                            .font(.system(size: 14, weight: .medium))
                            .padding(11)
                            .background(palette.recessed)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                        Text(L("仅修改 OCI-Pool 面板中的租户备注名，不影响 OCI 云端 Tenancy 名称；留空保存将恢复默认显示真实租户名。"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                        HStack(spacing: 5) {
                            Text(L("云端租户名："))
                                .foregroundStyle(palette.textTertiary)
                            Text(L(displayedCloudTenancyName))
                                .fontWeight(.medium)
                                .foregroundStyle(palette.textSecondary)
                        }
                        .font(.system(size: 11.5, design: .monospaced))
                    }
                }

                OciPrimaryButton(title: "保存租户别名", systemImage: "checkmark", isLoading: isSubmitting, palette: palette) {
                    Task { await saveAlias() }
                }
                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("修改租户别名"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { dismiss() }
                }
            }
        }
        .presentationDetents([.height(260)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(22)
    }

    private func saveAlias() async {
        let clean = aliasDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        isSubmitting = true
        defer { isSubmitting = false }
        if session.isDemoMode {
            if let idx = session.tenants.firstIndex(where: { $0.id == tenant.id }) {
                session.tenants[idx].customAlias = clean
                session.tenants[idx].name = clean.isEmpty ? session.tenants[idx].resolvedTenancyName : clean
            }
            session.toast.show(clean.isEmpty ? "已恢复默认显示真实租户名" : "已更新租户别名为 \(clean)")
            dismiss()
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.updateCustomName(tenantId: tenant.id, customName: clean)
            if let idx = session.tenants.firstIndex(where: { $0.id == tenant.id }) {
                session.tenants[idx].customAlias = clean
                session.tenants[idx].name = clean.isEmpty ? session.tenants[idx].resolvedTenancyName : clean
            }
            session.toast.show(msg)
            dismiss()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }
}

/// 验证码安全导出租户配置弹窗（POST /tenants/verify/sendExportCode -> GET /tenants/exportByTenant -> 系统分享表单）
struct TenantExportVerificationSheet: View {
    let tenant: TenantItem
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var verifyCode: String = ""
    @State private var codeSent: Bool = false
    @State private var isSendingCode: Bool = false
    @State private var isExporting: Bool = false
    @State private var exportedFileURL: URL? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 11) {
                        HStack(spacing: 8) {
                            Image(systemName: "lock.doc.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(palette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("安全导出：\(tenant.name)"))
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(L("包含 OCI Config 与私钥凭据，导出前需通过管理员通道二次验证。"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }

                        Button {
                            Task { await sendCode() }
                        } label: {
                            HStack(spacing: 6) {
                                if isSendingCode { ProgressView().controlSize(.small) }
                                Text(L(codeSent ? "重新发送导出验证码" : "发送导出验证码"))
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(palette.accent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .background(palette.accentSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .disabled(isSendingCode)
                        .buttonStyle(.plain)

                        TextField(L("输入 6 位安全导出验证码"), text: $verifyCode)
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .keyboardType(.numberPad)
                            .padding(11)
                            .background(palette.recessed)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                    }
                }

                OciPrimaryButton(
                    title: "校验并调起系统分享导出",
                    systemImage: "square.and.arrow.up",
                    isLoading: isExporting,
                    palette: palette
                ) {
                    Task { await performExport() }
                }
                .disabled(verifyCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("验证码安全导出"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) {
                        cleanupTempFile()
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: Binding(
                get: { exportedFileURL != nil },
                set: { if !$0 { cleanupTempFile() } }
            )) {
                if let url = exportedFileURL {
                    TenantShareSheet(activityItems: [url])
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func sendCode() async {
        isSendingCode = true
        defer { isSendingCode = false }
        if session.isDemoMode {
            codeSent = true
            session.toast.show("演示模式：导出验证码 886622 已发送")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.sendExportVerificationCode()
            codeSent = true
            session.toast.show(msg)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func performExport() async {
        let code = verifyCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        isExporting = true
        defer { isExporting = false }

        let fileData: Data
        let fileName: String
        if session.isDemoMode {
            let demoPayload = """
            # OCI-Pool Demo Export (不含真实私钥)
            tenant=\(tenant.name)
            region=\(tenant.regionCode)
            email=\(tenant.email)
            """
            fileData = Data(demoPayload.utf8)
            fileName = "oci-tenant-demo-\(tenant.id).txt"
        } else {
            let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
            do {
                let res = try await svc.exportTenantConfig(tenantId: tenant.id, verifyCode: code)
                fileData = res.data
                fileName = res.fileName
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
                return
            }
        }

        let safeName = fileName.replacingOccurrences(of: "/", with: "_")
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        do {
            try fileData.write(to: tempURL, options: .atomic)
            exportedFileURL = tempURL
        } catch {
            session.toast.show("写入临时导出文件失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func cleanupTempFile() {
        if let url = exportedFileURL {
            try? FileManager.default.removeItem(at: url)
            exportedFileURL = nil
        }
    }
}

/// 删除租户高危二次确认弹窗（GET /tenants/deleteApi?tenantId=）
struct TenantDeleteConfirmSheet: View {
    let tenant: TenantItem
    let session: AppSession
    let palette: AppPalette
    var onDeleted: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var confirmInput: String = ""
    @State private var isDeleting: Bool = false

    private var canDelete: Bool {
        confirmInput.trimmingCharacters(in: .whitespacesAndNewlines) == tenant.name
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette, borderColor: palette.dangerBorder) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(L("高危操作：从号池移除租户"), systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(palette.danger)
                        Text(L("将从 OCI-Pool 删除租户「\(tenant.name)」的 API 配置与关联定时抢机任务（不会销毁 OCI 云端已运行实例）。"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                        Text(L("请输入租户全称「\(tenant.name)」以确认删除："))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        TextField(L(tenant.name), text: $confirmInput)
                            .font(.system(size: 13.5, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(11)
                            .background(palette.recessed)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.dangerBorder, lineWidth: 1))
                    }
                }

                Button {
                    Task { await confirmDelete() }
                } label: {
                    HStack(spacing: 6) {
                        if isDeleting { ProgressView().tint(.white).scaleEffect(0.85) }
                        Text(L("确认永久移除此租户"))
                            .font(.system(size: 13.5, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(canDelete ? palette.danger : palette.danger.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .disabled(!canDelete || isDeleting)
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("删除租户确认"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { dismiss() }
                        .font(.system(size: 13.5, weight: .medium))
                }
            }
        }
        .presentationDetents([.height(330)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(22)
    }

    private func confirmDelete() async {
        guard canDelete else { return }
        isDeleting = true
        defer { isDeleting = false }
        if session.isDemoMode {
            session.tenants.removeAll { $0.id == tenant.id }
            session.toast.show("已移除租户 \(tenant.name)")
            dismiss()
            onDeleted?()
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.deleteTenant(tenantId: tenant.id)
            session.tenants.removeAll { $0.id == tenant.id }
            session.toast.show(msg)
            dismiss()
            onDeleted?()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }
}

/// UIKit 系统分享弹窗桥接
private struct TenantShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
