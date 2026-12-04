import SwiftUI
import UIKit

/// 25 · 租户 IAM 用户与 API 密钥管理子模块（对齐原型 25：用户列表、新建用户、启停/删、重置密码、API 密钥管理与当前面板凭据防误删锁）
struct TenantIamSectionView: View {
    let tenant: TenantItem
    let session: AppSession
    let palette: AppPalette

    @State private var users: [OciIamUserRecord] = []
    @State private var isLoading: Bool = false
    @State private var isOperating: Bool = false
    @State private var isLoadingCredentials: Bool = false

    // 弹窗与二次确认状态（敏感一次性凭据仅暂存内存状态，关闭即清空，绝不落盘或打印日志）
    @State private var showCreateUserSheet: Bool = false
    @State private var newUsername: String = ""
    @State private var newEmail: String = ""

    @State private var apiKeyTargetUser: OciIamUserRecord? = nil
    @State private var pendingResetUser: OciIamUserRecord? = nil
    @State private var oneTimeResetPassword: (username: String, password: String)? = nil
    @State private var pendingDeleteUser: OciIamUserRecord? = nil
    @State private var credentialsSheetInfo: (user: OciIamUserRecord, snap: OciUserCredentialsSnapshot)? = nil

    private var activeCount: Int { users.filter { !$0.isInactive }.count }
    private var inactiveCount: Int { users.filter(\.isInactive).count }

    private func displayUserName(_ raw: String) -> String {
        session.isMasked ? PrivacyMasker.maskName(raw) : raw
    }

    private func displayUserEmail(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        return session.isMasked ? PrivacyMasker.maskEmail(raw) : raw
    }

    var body: some View {
        VStack(spacing: 13) {
            // 1. IAM 顶部汇总与新建用户按钮
            OciCard(palette: palette) {
                VStack(spacing: 11) {
                    HStack {
                        Label(L("IAM 身份与 API 密钥治理"), systemImage: "person.badge.key.fill")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Button {
                            newUsername = ""
                            newEmail = ""
                            showCreateUserSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10.5, weight: .bold))
                                Text(L("新建用户"))
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .foregroundStyle(palette.onAccent)
                            .padding(.horizontal, 10)
                            .frame(height: 29)
                            .background(palette.accent)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        iamStatBox(title: "IAM 用户", value: "\(users.count)", sub: "租户域成员", tint: palette.accent)
                        iamStatBox(title: "活跃可用", value: "\(activeCount)", sub: "ACTIVE", tint: palette.onSuccessSoft)
                        iamStatBox(title: "已停用", value: "\(inactiveCount)", sub: "INACTIVE", tint: palette.warning)
                    }
                }
            }

            // 2. 用户列表
            HStack {
                OciSectionHeader(
                    title: "OCI IAM 用户清单",
                    trailingText: isLoading ? "拉取中…" : "当前面板凭据受防误删保护",
                    palette: palette
                )
                Button {
                    Task { await loadUsers(forceRefresh: true) }
                } label: {
                    Label(L("刷新"), systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                }
                .foregroundStyle(palette.accent)
                .disabled(isLoading || isOperating)
            }

            if isLoading && users.isEmpty {
                OciSkeletonQuotaRows(count: 3, headerHint: "正在从 OCI Identity 拉取租户 IAM 用户…", palette: palette)
            } else if users.isEmpty {
                OciCard(palette: palette) {
                    Text(L("暂未拉取到 IAM 用户数据（请确认该租户 API 密钥具备 Identity 读取权限）。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ForEach(users) { user in
                    iamUserCard(user)
                }
            }
        }
        .task(id: tenant.id) {
            await loadUsers()
        }
        .sheet(isPresented: $showCreateUserSheet) {
            createUserSheet
        }
        .sheet(item: $apiKeyTargetUser) { user in
            IamUserApiKeysSheet(tenant: tenant, user: user, session: session, palette: palette)
        }
        .sheet(isPresented: Binding(
            get: { oneTimeResetPassword != nil },
            set: { if !$0 { oneTimeResetPassword = nil } }
        )) {
            if let info = oneTimeResetPassword {
                oneTimeSecretSheet(
                    title: "一次性控制台新密码",
                    subtitle: "用户 \(info.username) 的控制台密码已重置，请立即复制保存。出于安全策略，关闭此窗口后本机不会缓存明文密码。",
                    secretLabel: "一次性新密码",
                    secretValue: info.password
                ) {
                    oneTimeResetPassword = nil
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { credentialsSheetInfo != nil },
            set: { if !$0 { credentialsSheetInfo = nil } }
        )) {
            if let info = credentialsSheetInfo {
                NavigationStack {
                    VStack(spacing: 14) {
                        OciCard(palette: palette) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(L(info.user.name))
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(L(info.snap.summaryNote))
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .foregroundStyle(palette.teal)
                                HStack(spacing: 8) {
                                    iamStatBox(title: "S3 Secret Keys", value: "\(info.snap.secretKeysCount)", sub: "对象存储兼容", tint: palette.accent)
                                    iamStatBox(title: "Auth Tokens", value: "\(info.snap.authTokensCount)", sub: "OCIR / SMTP", tint: palette.teal)
                                }
                                HStack(spacing: 8) {
                                    StatusPill(text: info.snap.canUseConsole ? "允许控制台登录" : "禁止控制台", tone: info.snap.canUseConsole ? .success : .neutral, palette: palette)
                                    StatusPill(text: info.snap.canUseApiKeys ? "允许 API 密钥" : "禁止 API 密钥", tone: info.snap.canUseApiKeys ? .teal : .neutral, palette: palette)
                                }
                            }
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(palette.canvas.ignoresSafeArea())
                    .navigationTitle(L("用户凭据概览"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                Task { await inspectCredentials(info.user, forceRefresh: true) }
                            } label: {
                                Label(L("刷新"), systemImage: "arrow.clockwise")
                            }
                            .disabled(isLoadingCredentials)
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(L("完成")) { credentialsSheetInfo = nil }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
        .ociConfirmDialog(
            isPresented: Binding(
                get: { pendingResetUser != nil },
                set: { if !$0 { pendingResetUser = nil } }
            ),
            title: "重置控制台登录密码？",
            message: "重置后原 OCI Web 控制台密码立即失效，新生成的一次性密码仅展示一次且不落盘。",
            detailMono: pendingResetUser.map { displayUserName($0.name) },
            confirmTitle: "确认重置密码",
            isDestructive: true,
            palette: palette
        ) {
            if let target = pendingResetUser {
                pendingResetUser = nil
                Task { await resetPassword(target) }
            }
        }
        .ociConfirmDialog(
            isPresented: Binding(
                get: { pendingDeleteUser != nil },
                set: { if !$0 { pendingDeleteUser = nil } }
            ),
            title: "永久删除 IAM 用户？",
            message: "将永久删除该 IAM 用户及其关联凭据，该操作不可逆，请确认不再依赖该账号。",
            detailMono: pendingDeleteUser.map { displayUserName($0.name) },
            confirmTitle: "确认删除用户",
            isDestructive: true,
            palette: palette
        ) {
            if let target = pendingDeleteUser {
                pendingDeleteUser = nil
                Task { await deleteUser(target) }
            }
        }
    }

    private func iamUserCard(_ user: OciIamUserRecord) -> some View {
        OciCard(palette: palette, padding: 13, borderColor: user.isCurrentPanelUser ? palette.accentBorder : nil) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: user.isCurrentPanelUser ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(user.isInactive ? palette.textTertiary : palette.accent)
                        .frame(width: 36, height: 36)
                        .background(user.isInactive ? palette.tile : palette.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(L(displayUserName(user.name)))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            if user.isCurrentPanelUser {
                                StatusPill(text: "受保护", tone: .accent, palette: palette)
                            }
                            Spacer()
                            StatusPill(
                                text: user.isInactive ? "已禁用" : "正常",
                                tone: user.isInactive ? .warning : .success,
                                palette: palette,
                                showDot: !user.isInactive
                            )
                        }
                        let subLine: String = {
                            if !user.email.isEmpty { return displayUserEmail(user.email) }
                            if !user.description.isEmpty { return user.description }
                            return "身份域: \(user.domain)"
                        }()
                        Text(L(subLine))
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                // 权限能力与身份域胶囊
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        StatusPill(text: user.domain, tone: .neutral, palette: palette, mono: true)
                        if user.isCurrentPanelUser { StatusPill(text: "当前面板凭据", tone: .accent, palette: palette) }
                        if user.canUseApiKeys { StatusPill(text: "API Key", tone: .teal, palette: palette) }
                        if user.canUseConsolePassword { StatusPill(text: "控制台", tone: .neutral, palette: palette) }
                        if user.canUseAuthTokens { StatusPill(text: "Auth Token", tone: .neutral, palette: palette) }
                        if user.canUseCustomerSecretKeys { StatusPill(text: "S3 密钥", tone: .neutral, palette: palette) }
                    }
                }

                Divider().overlay(palette.border.opacity(0.6))

                // 运维动作网格（完整保留防自锁项并置灰不可点击，重置密码不影响 API Key 正常开放）
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                    actionChip(title: "API 密钥", icon: "key.fill", fg: palette.accent, bg: palette.accentSoft) {
                        apiKeyTargetUser = user
                    }
                    actionChip(title: "凭据概览", icon: "doc.text.magnifyingglass", fg: palette.teal, bg: palette.tealSoft) {
                        Task { await inspectCredentials(user) }
                    }
                    if user.canResetPassword || user.isCurrentPanelUser {
                        let locked = !user.canResetPassword
                        actionChip(
                            title: "重置密码",
                            icon: locked ? "lock.fill" : "lock.rotation",
                            fg: locked ? palette.textTertiary : palette.textPrimary,
                            bg: palette.tile,
                            disabled: locked
                        ) {
                            pendingResetUser = user
                        }
                    }
                    if user.canManage || user.isCurrentPanelUser {
                        let locked = !user.canManage || user.isCurrentPanelUser
                        actionChip(
                            title: user.isInactive ? "启用用户" : "禁用用户",
                            icon: locked ? "lock.fill" : (user.isInactive ? "play.fill" : "pause.fill"),
                            fg: locked ? palette.textTertiary : (user.isInactive ? palette.onSuccessSoft : palette.warning),
                            bg: locked ? palette.tile : (user.isInactive ? palette.successSoft : palette.warningSoft),
                            disabled: locked
                        ) {
                            Task { await toggleUserState(user) }
                        }
                    }
                    if user.canDelete || user.isCurrentPanelUser {
                        let locked = !user.canDelete || user.isCurrentPanelUser
                        actionChip(
                            title: "删除用户",
                            icon: locked ? "lock.fill" : "trash",
                            fg: locked ? palette.textTertiary : palette.danger,
                            bg: locked ? palette.tile : palette.dangerSoft,
                            disabled: locked
                        ) {
                            pendingDeleteUser = user
                        }
                    }
                }
                if user.isCurrentPanelUser {
                    Label(L("当前面板 API 凭据用户：已防自锁保护，禁止禁用与删除"), systemImage: "lock.shield")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var createUserSheet: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L("IAM 用户名（必填）"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            TextField(L("例如 ops-audit-bot"), text: $newUsername)
                                .font(.system(size: 13.5, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(11)
                                .background(palette.recessed)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            Text(L("联系邮箱（选填）"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            TextField("ops@example.com", text: $newEmail)
                                .font(.system(size: 13.5, design: .monospaced))
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(11)
                                .background(palette.recessed)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                        }
                    }
                }

                OciPrimaryButton(title: "创建 OCI IAM 用户", systemImage: "person.badge.plus", isLoading: isOperating, palette: palette) {
                    Task { await createUser() }
                }
                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("新建 IAM 用户"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { showCreateUserSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func oneTimeSecretSheet(
        title: String,
        subtitle: String,
        secretLabel: String,
        secretValue: String,
        onClose: @escaping () -> Void
    ) -> some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette, borderColor: palette.warning.opacity(0.5)) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .foregroundStyle(palette.warning)
                            Text(L("一次性高敏凭据展示"))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                        }
                        Text(L(subtitle))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(L(secretLabel))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            Text(L(secretValue))
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .padding(11)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(palette.recessed)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .textSelection(.enabled)
                        }
                    }
                }

                OciPrimaryButton(title: "复制并安全保存", systemImage: "doc.on.doc", palette: palette) {
                    UIPasteboard.general.string = secretValue
                    session.toast.show("已复制到剪贴板，请及时妥善保管")
                }

                Button(L("我已保存，立即关闭")) {
                    onClose()
                }
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L(title))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }

    // MARK: - 接口动作

    private func loadUsers(forceRefresh: Bool = false) async {
        if session.isDemoMode {
            if users.isEmpty { users = DemoDataCatalog.iamUsers }
            return
        }
        isLoading = true
        defer { isLoading = false }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            users = try await svc.fetchOracleUsers(tenantId: tenant.id, panelUserOcid: tenant.apiUserOcid, refresh: forceRefresh)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func createUser() async {
        let name = newUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            session.toast.show("请填写 IAM 用户名", isError: true)
            return
        }
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            users.append(
                OciIamUserRecord(
                    id: "ocid1.user.oc1..demo\(Int.random(in: 100...999))",
                    name: name,
                    description: "移动端新建用户",
                    email: newEmail.trimmingCharacters(in: .whitespacesAndNewlines),
                    lifecycleState: "ACTIVE",
                    isInactive: false,
                    canUseConsolePassword: true,
                    canUseApiKeys: true,
                    canUseAuthTokens: false,
                    canUseCustomerSecretKeys: false,
                    isCurrentPanelUser: false
                )
            )
            showCreateUserSheet = false
            session.toast.show("演示模式：已创建 IAM 用户 \(name)")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let res = try await svc.createOracleUser(tenantId: tenant.id, username: name, email: newEmail.trimmingCharacters(in: .whitespacesAndNewlines))
            showCreateUserSheet = false
            session.toast.show(res.message)
            if let initialPwd = res.password, !initialPwd.isEmpty {
                oneTimeResetPassword = (name, initialPwd)
            }
            await loadUsers()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func toggleUserState(_ user: OciIamUserRecord) async {
        let targetActive = user.isInactive
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            if let idx = users.firstIndex(where: { $0.id == user.id }) {
                users[idx].isInactive = !targetActive
                users[idx].lifecycleState = targetActive ? "ACTIVE" : "INACTIVE"
            }
            session.toast.show(targetActive ? "已启用用户 \(user.name)" : "已禁用用户 \(user.name)")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.updateOracleUserState(tenantId: tenant.id, userId: user.id, active: targetActive)
            session.toast.show(msg)
            await loadUsers()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func resetPassword(_ user: OciIamUserRecord) async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            oneTimeResetPassword = (user.name, "OciTmp#\(Int.random(in: 100000...999999))xA")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let pwd = try await svc.resetOracleUserPassword(tenantId: tenant.id, userId: user.id, userName: user.name)
            oneTimeResetPassword = (user.name, pwd)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func inspectCredentials(_ user: OciIamUserRecord, forceRefresh: Bool = false) async {
        guard !isLoadingCredentials else { return }
        if session.isDemoMode {
            credentialsSheetInfo = (
                user,
                OciUserCredentialsSnapshot(
                    secretKeysCount: 2,
                    authTokensCount: 1,
                    canUseConsole: user.canUseConsolePassword,
                    canUseApiKeys: user.canUseApiKeys,
                    summaryNote: "S3 Secret Keys 2 · Auth Tokens 1"
                )
            )
            return
        }
        isLoadingCredentials = true
        defer { isLoadingCredentials = false }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let snap = try await svc.fetchUserCredentialsSummary(tenantId: tenant.id, userId: user.id, refresh: forceRefresh)
            if forceRefresh && credentialsSheetInfo?.user.id != user.id { return }
            credentialsSheetInfo = (user, snap)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func deleteUser(_ user: OciIamUserRecord) async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            users.removeAll { $0.id == user.id }
            session.toast.show("已删除 IAM 用户 \(user.name)")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.deleteOracleUser(tenantId: tenant.id, userId: user.id)
            users.removeAll { $0.id == user.id }
            session.toast.show(msg)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func iamStatBox(title: String, value: String, sub: String, tint: Color) -> some View {
        OciRecessedBox(palette: palette, padding: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L(title))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
                Text(L(value))
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
                Text(L(sub))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
            }
        }
    }

    private func actionChip(title: String, icon: String, fg: Color, bg: Color, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(L(title), systemImage: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(fg)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity)
                .frame(height: 31)
                .background(bg)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .opacity(disabled ? 0.55 : 1.0)
        }
        .disabled(isOperating || disabled)
        .buttonStyle(.plain)
    }
}

/// 独立用户 API 密钥管理弹窗（严格遵循后端 currentPanelKey / deletable / protectedReason，显式区分失败态与空列表，新私钥不落盘）
private struct IamUserApiKeysSheet: View {
    let tenant: TenantItem
    let user: OciIamUserRecord
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var keys: [OciUserApiKeyRecord] = []
    @State private var isLoading: Bool = false
    @State private var loadError: String? = nil
    @State private var isOperating: Bool = false
    @State private var pendingRevokeKey: OciUserApiKeyRecord? = nil
    @State private var generatedKeyResult: (fingerprint: String, privateKeyPem: String)? = nil

    private func displayFingerprint(_ fp: String) -> String {
        guard session.isMasked, fp.count > 12 else { return fp }
        return "\(fp.prefix(8)):••••:\(fp.suffix(5))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 13) {
                    OciCard(palette: palette) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L(session.isMasked ? PrivacyMasker.maskName(user.name) : user.name))
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(L(loadError != nil ? "密钥列表拉取失败" : "已绑定 \(keys.count) / 3 枚 OCI API 签名密钥"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(loadError != nil ? palette.danger : palette.textSecondary)
                            }
                            Spacer()
                            Button {
                                Task { await createNewKey() }
                            } label: {
                                HStack(spacing: 4) {
                                    if isOperating {
                                        ProgressView().controlSize(.mini).tint(palette.onAccent)
                                    } else {
                                        Image(systemName: "plus")
                                            .font(.system(size: 11, weight: .bold))
                                    }
                                    Text(L("生成新密钥"))
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(palette.onAccent)
                                .padding(.horizontal, 11)
                                .frame(height: 32)
                                .background(keys.count >= 3 ? palette.accent.opacity(0.45) : palette.accent)
                                .clipShape(Capsule())
                            }
                            .disabled(isOperating || keys.count >= 3 || loadError != nil)
                            .buttonStyle(.plain)
                        }
                    }

                    // 若刚生成新私钥，内联一次性安全卡片（关闭弹窗后立即释放）
                    if let created = generatedKeyResult {
                        OciCard(palette: palette, borderColor: palette.warning) {
                            VStack(alignment: .leading, spacing: 9) {
                                HStack {
                                    Label(L("新密钥已签发 · 仅本次展示"), systemImage: "exclamationmark.triangle.fill")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(palette.warning)
                                    Spacer()
                                    Button(L("隐藏")) { generatedKeyResult = nil }
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                        .buttonStyle(.plain)
                                }
                                Text(L("Fingerprint: \(created.fingerprint)"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(palette.textSecondary)
                                ScrollView {
                                    Text(L(created.privateKeyPem))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                                .frame(maxHeight: 120)
                                .padding(9)
                                .background(palette.recessed)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                OciPrimaryButton(title: "复制私钥 PEM（不落盘缓存）", systemImage: "doc.on.doc", palette: palette) {
                                    UIPasteboard.general.string = created.privateKeyPem
                                    session.toast.show("已复制私钥 PEM，关闭后将不再显示")
                                }
                            }
                        }
                    }

                    if isLoading && keys.isEmpty {
                        ProgressView(L("正在拉取 API 密钥…"))
                            .padding(.vertical, 24)
                    } else if let err = loadError, keys.isEmpty {
                        OciCard(palette: palette, borderColor: palette.dangerBorder) {
                            VStack(alignment: .leading, spacing: 9) {
                                Label(L("拉取 API 密钥失败"), systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(palette.danger)
                                Text(L(err))
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                                Button(L("重新拉取")) {
                                    Task { await loadKeys(forceRefresh: true) }
                                }
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .buttonStyle(.plain)
                            }
                        }
                    } else if keys.isEmpty {
                        OciCard(palette: palette) {
                            Text(L("该用户尚未配置 API 签名密钥。"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        ForEach(keys) { key in
                            let isProtected = key.isCurrentPanelKey || !key.deletable
                            OciCard(palette: palette, padding: 12, borderColor: isProtected ? palette.accentBorder : nil) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        if isProtected {
                                            StatusPill(text: key.isCurrentPanelKey ? "当前面板正在使用 · 禁止吊销" : "受保护密钥 · 禁止吊销", tone: .accent, palette: palette, showDot: true)
                                        } else {
                                            StatusPill(text: key.lifecycleState, tone: .success, palette: palette, mono: true)
                                        }
                                        Spacer()
                                        Text(L(key.timeCreated))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(palette.textTertiary)
                                    }

                                    Text(L(displayFingerprint(key.fingerprint)))
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .textSelection(.enabled)

                                    if !key.protectedReason.isEmpty {
                                        Text(L(key.protectedReason))
                                            .font(.system(size: 11))
                                            .foregroundStyle(palette.textSecondary)
                                    }

                                    HStack(spacing: 8) {
                                        Button {
                                            UIPasteboard.general.string = key.fingerprint
                                            session.toast.show("已复制密钥指纹")
                                        } label: {
                                            Label(L("复制指纹"), systemImage: "doc.on.doc")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(palette.textPrimary)
                                                .padding(.horizontal, 10)
                                                .frame(height: 30)
                                                .background(palette.tile)
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        }
                                        .buttonStyle(.plain)

                                        Spacer()

                                        Button {
                                            pendingRevokeKey = key
                                        } label: {
                                            Label(L(isProtected ? "受保护" : "吊销密钥"), systemImage: isProtected ? "lock.fill" : "trash")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(isProtected ? palette.textTertiary : palette.danger)
                                                .padding(.horizontal, 10)
                                                .frame(height: 30)
                                                .background(isProtected ? palette.tile : palette.dangerSoft)
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        }
                                        .disabled(isProtected || isOperating)
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("API 密钥管理"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await loadKeys(forceRefresh: true) }
                    } label: {
                        Label(L("刷新"), systemImage: "arrow.clockwise")
                    }
                    .disabled(isLoading || isOperating)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("完成")) {
                        generatedKeyResult = nil
                        dismiss()
                    }
                }
            }
            .task {
                await loadKeys()
            }
            .ociConfirmDialog(
                isPresented: Binding(
                    get: { pendingRevokeKey != nil },
                    set: { if !$0 { pendingRevokeKey = nil } }
                ),
                title: "吊销此 API 密钥？",
                message: "吊销后，使用该私钥签名的外部客户端与脚本将立即失去访问权限。",
                detailMono: pendingRevokeKey.map { displayFingerprint($0.fingerprint) },
                confirmTitle: "确认永久吊销",
                isDestructive: true,
                palette: palette
            ) {
                if let target = pendingRevokeKey {
                    pendingRevokeKey = nil
                    Task { await revokeKey(target) }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func loadKeys(forceRefresh: Bool = false) async {
        loadError = nil
        if session.isDemoMode {
            keys = DemoDataCatalog.iamApiKeys
            return
        }
        isLoading = true
        defer { isLoading = false }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            keys = try await svc.fetchUserApiKeys(tenantId: tenant.id, userId: user.id, refresh: forceRefresh)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func createNewKey() async {
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            let fp = "a4:9c:12:f0:5e:88:11:7c:3d:20:\(String(format: "%02x", Int.random(in: 16...250)))"
            keys.append(
                OciUserApiKeyRecord(
                    keyId: "demo-key-\(Int.random(in: 100...999))",
                    fingerprint: fp,
                    lifecycleState: "ACTIVE",
                    timeCreated: "刚刚",
                    isCurrentPanelKey: false
                )
            )
            generatedKeyResult = (
                fp,
                "-----BEGIN RSA PRIVATE KEY-----\nDEMO_EPHEMERAL_KEY_DO_NOT_USE_IN_PRODUCTION\n-----END RSA PRIVATE KEY-----"
            )
            session.toast.show("演示模式：已生成新 API 密钥")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let res = try await svc.createUserApiKey(tenantId: tenant.id, userId: user.id)
            if let pem = res.privateKeyPem, !pem.isEmpty {
                generatedKeyResult = (res.fingerprint, pem)
            }
            session.toast.show(res.message)
            await loadKeys()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func revokeKey(_ key: OciUserApiKeyRecord) async {
        guard !key.isCurrentPanelKey else { return }
        isOperating = true
        defer { isOperating = false }
        if session.isDemoMode {
            keys.removeAll { $0.fingerprint == key.fingerprint }
            session.toast.show("已吊销 API 密钥")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.deleteUserApiKey(tenantId: tenant.id, userId: user.id, fingerprint: key.fingerprint)
            keys.removeAll { $0.fingerprint == key.fingerprint }
            session.toast.show(msg)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }
}
