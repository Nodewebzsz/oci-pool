import SwiftUI
import AppKit

/// 用户管理整页 — 对应 Web 用户管理 modal（三标签），从租户列表进入，非弹框。
struct TenantUserManageView: View {
    @ObservedObject var model: TenantsViewModel
    @EnvironmentObject private var appearance: AppearanceController

    private var dark: Bool { appearance.isDarkEffective }
    private var tenant: TenantItem? { model.userManageParent }

    private var primaryText: Color { dark ? Color.white.opacity(0.9) : Color.primary }
    private var mutedText: Color { AppTheme.sidebarText(dark) }
    private var panelBg: Color { dark ? Color.white.opacity(0.04) : Color.black.opacity(0.03) }
    private var border: Color { AppTheme.border(dark) }

    var body: some View {
        PageScaffold(
            title: "用户管理",
            subtitle: tenant.map { "\(model.namesHidden ? $0.maskedName : $0.displayName) · \($0.region.isEmpty ? "—" : $0.region)" },
            systemImage: "person.2",
            toolbar: { toolbar },
            content: {
                VStack(spacing: 0) {
                    tabBar
                    tabContent
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .sheet(item: $model.oneTimeSecretPayload) { payload in
            oneTimeSecretSheet(payload)
                .environmentObject(appearance)
        }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: "返回列表", systemImage: "chevron.left", kind: .secondary) {
                model.closeUserManage()
            }
            Divider().frame(height: 18)
            switch model.userTab {
            case .users:
                usersToolbar
            case .notifications:
                notifyToolbar
            case .mfa:
                mfaToolbar
            case .policies:
                policiesToolbar
            }
        }
    }

    private var usersToolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: model.showAddUser ? "收起" : "添加用户",
                      systemImage: model.showAddUser ? "chevron.up" : "plus",
                      kind: .primary) {
                model.showAddUser.toggle()
                if model.showAddUser { model.showPasswordPolicy = false }
            }
            AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary) {
                guard let t = tenant else { return }
                Task { await model.loadUsersAndGroups(t, refresh: true) }
            }
            Button(action: {
                guard let t = tenant else { return }
                model.showAddUser = false
                model.openPasswordPolicy(for: t)
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "key.fill").font(.system(size: 11, weight: .semibold))
                    Text(L("密码策略")).font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .foregroundColor(.white)
                .background(AppTheme.orange)
                .cornerRadius(8)
            }
            .buttonStyle(PlainButtonStyle())
            if model.userManageLoading {
                ProgressView().scaleEffect(0.7)
            }
        }
    }

    private var notifyToolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: model.showAddNotify ? "收起" : "添加邮箱",
                      systemImage: model.showAddNotify ? "chevron.up" : "plus",
                      kind: .primary) {
                model.showAddNotify.toggle()
            }
            AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary) {
                guard let t = tenant else { return }
                Task { await model.loadNotifyEmails(t) }
            }
            if model.notifyEmailsLoading {
                ProgressView().scaleEffect(0.7)
            }
        }
    }

    private var mfaToolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: "重置 MFA", kind: .secondary) {
                guard let t = tenant else { return }
                model.resetMfa(t)
            }
            AppButton(title: "启用邮箱 MFA", kind: .primary) {
                guard let t = tenant else { return }
                model.setEmailMfa(t, enable: true)
            }
            AppButton(title: "关闭邮箱 MFA", kind: .danger) {
                guard let t = tenant else { return }
                model.setEmailMfa(t, enable: false)
            }
            AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary) {
                guard let t = tenant else { return }
                Task { await model.loadMfa(t, refresh: true) }
            }
            if model.mfaLoading {
                ProgressView().scaleEffect(0.7)
            }
        }
    }

    private var policiesToolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: "刷新审计", systemImage: "arrow.clockwise", kind: .secondary) {
                guard let t = tenant else { return }
                Task { await model.loadPoliciesAudit(for: t, refresh: true) }
            }
            if model.policiesLoading {
                ProgressView().scaleEffect(0.7)
            }
        }
    }

    // MARK: - Tab bar

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(TenantUserTab.allCases) { tab in
                tabItem(tab)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .background(dark ? Color.white.opacity(0.03) : Color.black.opacity(0.02))
        .overlay(Rectangle().frame(height: 1).foregroundColor(border.opacity(0.3)), alignment: .bottom)
    }

    private func tabItem(_ tab: TenantUserTab) -> some View {
        let active = model.userTab == tab
        return Button(action: {
            model.userTab = tab
            model.showAddUser = false
            model.showAddNotify = false
            model.showPasswordPolicy = false
            if tab != .users {
                model.closeUserApiKeys()
            }
            guard let t = tenant else { return }
            switch tab {
            case .users: break
            case .notifications: Task { await model.loadNotifyEmails(t) }
            case .mfa: Task { await model.loadMfa(t) }
            case .policies: Task { await model.loadPoliciesAudit(for: t) }
            }
        }) {
            VStack(spacing: 0) {
                Text(L(tab.title))
                    .font(.system(size: 13, weight: active ? .semibold : .regular))
                    .foregroundColor(active ? AppTheme.sidebarActive : mutedText)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                Rectangle()
                    .fill(active ? AppTheme.sidebarActive : Color.clear)
                    .frame(height: 2)
            }
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - Tab content

    @ViewBuilder
    private var tabContent: some View {
        switch model.userTab {
        case .users:         usersTab
        case .notifications: notificationsTab
        case .mfa:           mfaTab
        case .policies:      policiesTab
        }
    }

    // MARK: - 用户 tab

    private var usersTab: some View {
        VStack(spacing: 0) {
            if model.showAddUser {
                addUserForm
            }
            if model.showPasswordPolicy {
                passwordPolicyForm
            }
            usersTable
            if let targetUser = model.apiKeysUser {
                userApiKeysPanel(user: targetUser)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func userApiKeysPanel(user: TenantOracleUser) -> some View {
        let cred = model.credSummary
        let canManage = cred?.canManage ?? true
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "key.viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppTheme.sidebarActive)
                Text(L("IAM 凭据与能力 · ") + user.username)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(primaryText)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(user.id)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(mutedText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary) {
                    guard let t = tenant else { return }
                    Task {
                        await model.loadUserApiKeys(for: t, user: user, refresh: true)
                        await model.loadUserCredentials(for: t, user: user, refresh: true)
                    }
                }
                AppButton(title: "收起", systemImage: "xmark", kind: .secondary) {
                    model.closeUserApiKeys()
                }
            }

            // 4 子标签
            HStack(spacing: 6) {
                ForEach(TenantCredSubTab.allCases) { st in
                    let active = model.credSubTab == st
                    let badge: String? = {
                        switch st {
                        case .apiKeys: return "\(model.apiKeys.count)/3"
                        case .secretKeys: return "\(cred?.secretKeys.count ?? 0)/\(cred?.maxSecretKeys ?? 2)"
                        case .authTokens: return "\(cred?.authTokens.count ?? 0)/\(cred?.maxAuthTokens ?? 2)"
                        case .capabilities: return nil
                        }
                    }()
                    Button(action: { model.credSubTab = st }) {
                        HStack(spacing: 5) {
                            Text(L(st.title))
                                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                            if let b = badge {
                                Text(b)
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(active ? AppTheme.sidebarActive : AppTheme.bg3(dark))
                                    .foregroundColor(active ? Color.white : AppTheme.textSecondary(dark))
                                    .cornerRadius(99)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .background(active ? AppTheme.sidebarActive.opacity(0.14) : Color.clear)
                        .foregroundColor(active ? AppTheme.sidebarActive : AppTheme.textSecondary(dark))
                        .cornerRadius(6)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(3)
            .background(AppTheme.pageBg(dark))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(border, lineWidth: 1))
            .cornerRadius(7)

            switch model.credSubTab {
            case .apiKeys:
                apiKeysSubTabContent(user: user, canManage: canManage)
            case .secretKeys:
                secretKeysSubTabContent(user: user, cred: cred, canManage: canManage)
            case .authTokens:
                authTokensSubTabContent(user: user, cred: cred, canManage: canManage)
            case .capabilities:
                capabilitiesSubTabContent(user: user, cred: cred, canManage: canManage)
            }
        }
        .padding(14)
        .background(AppTheme.sidebarBg(dark))
        .overlay(Rectangle().frame(height: 1).foregroundColor(border), alignment: .top)
    }

    @ViewBuilder
    private func apiKeysSubTabContent(user: TenantOracleUser, canManage: Bool) -> some View {
        HStack {
            Text(L("支持自动生成 RSA-2048 密钥对或粘贴自有 PEM 公钥（上限 3 把）"))
                .font(.system(size: 11))
                .foregroundColor(mutedText)
            Spacer()
            if canManage {
                AppButton(
                    title: model.showCreateApiKey ? "收起" : "新建 / 上传 API 密钥",
                    systemImage: model.showCreateApiKey ? "chevron.up" : "plus",
                    kind: .primary,
                    enabled: !model.credBusy && model.apiKeys.count < 3
                ) {
                    model.showCreateApiKey.toggle()
                }
            }
        }
        if model.showCreateApiKey {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("留空直接创建将自动生成 RSA-2048 并返回一次性私钥；或粘贴 PEM 公钥（BEGIN PUBLIC KEY）："))
                    .font(.system(size: 11))
                    .foregroundColor(mutedText)
                TextEditor(text: $model.newApiKeyPublicPem)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(height: 64)
                    .padding(4)
                    .background(AppTheme.pageBg(dark))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(border, lineWidth: 1))
                    .cornerRadius(6)
                HStack {
                    Spacer()
                    AppButton(title: "取消", kind: .secondary) {
                        model.showCreateApiKey = false
                        model.newApiKeyPublicPem = ""
                    }
                    AppButton(
                        title: model.newApiKeyPublicPem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "生成并绑定新密钥" : "上传公钥",
                        systemImage: "key",
                        kind: .primary,
                        isLoading: model.credBusy
                    ) {
                        guard let t = tenant else { return }
                        model.createUserApiKey(for: t, user: user)
                    }
                }
            }
            .padding(10)
            .background(AppTheme.pageBg(dark))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(border, lineWidth: 1))
            .cornerRadius(7)
        }
        if model.apiKeysLoading {
            HStack(spacing: 8) {
                ProgressView().scaleEffect(0.75)
                Text(L("正在从 OCI 读取 API 密钥列表…"))
                    .font(.system(size: 12))
                    .foregroundColor(mutedText)
            }
            .padding(.vertical, 10)
        } else if let err = model.apiKeysError, !err.isEmpty {
            Text(err)
                .font(.system(size: 12))
                .foregroundColor(AppTheme.danger)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.dangerSoft(dark))
                .cornerRadius(6)
        } else if model.apiKeys.isEmpty {
            Text(L("该用户当前没有配置任何 API 密钥"))
                .font(.system(size: 12))
                .foregroundColor(mutedText)
                .padding(.vertical, 8)
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.apiKeys) { key in
                        userApiKeyRow(user: user, key: key)
                    }
                }
            }
            .frame(maxHeight: 190)
        }
    }

    @ViewBuilder
    private func secretKeysSubTabContent(user: TenantOracleUser, cred: TenantUserCredentialsSummary?, canManage: Bool) -> some View {
        if let ep = cred?.s3Endpoint, !ep.isEmpty {
            HStack(spacing: 6) {
                Text("S3 Endpoint:")
                    .font(.system(size: 11))
                    .foregroundColor(mutedText)
                Text(ep)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        if canManage {
            HStack(spacing: 8) {
                AppTextField(text: $model.newSecretKeyName, placeholder: "输入 S3 密钥备注名（留空自动生成）")
                AppButton(
                    title: "新建 S3 密钥",
                    systemImage: "plus",
                    kind: .primary,
                    isLoading: model.credBusy,
                    enabled: (cred?.secretKeys.count ?? 0) < (cred?.maxSecretKeys ?? 2)
                ) {
                    guard let t = tenant else { return }
                    model.createCustomerSecretKey(for: t, user: user)
                }
            }
        }
        if model.credLoading {
            HStack(spacing: 8) { ProgressView().scaleEffect(0.75); Text(L("正在加载 S3 密钥…")).font(.system(size: 12)).foregroundColor(mutedText) }
        } else if let err = model.credError, !err.isEmpty {
            Text(err).font(.system(size: 12)).foregroundColor(AppTheme.danger).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(AppTheme.dangerSoft(dark)).cornerRadius(6)
        } else if (cred?.secretKeys ?? []).isEmpty {
            Text(L("暂无 S3 Customer Secret Key")).font(.system(size: 12)).foregroundColor(mutedText).padding(.vertical, 8)
        } else {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(cred?.secretKeys ?? []) { sk in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sk.displayName.isEmpty ? "未命名" : sk.displayName)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(primaryText)
                                Text("AK: \(sk.id) · \(sk.timeCreated)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(mutedText)
                            }
                            Spacer()
                            AppButton(title: "复制 AK", systemImage: "doc.on.doc", kind: .secondary) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(sk.id, forType: .string)
                                ToastCenter.shared.success("✓ 已复制 Access Key ID")
                            }
                            if canManage {
                                AppButton(title: "删除", kind: .danger) {
                                    guard let t = tenant else { return }
                                    model.deleteCustomerSecretKey(for: t, user: user, key: sk)
                                }
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(AppTheme.pageBg(dark))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(border, lineWidth: 1))
                        .cornerRadius(7)
                    }
                }
            }
            .frame(maxHeight: 180)
        }
    }

    @ViewBuilder
    private func authTokensSubTabContent(user: TenantOracleUser, cred: TenantUserCredentialsSummary?, canManage: Bool) -> some View {
        if let host = cred?.ocirHost, !host.isEmpty {
            HStack(spacing: 6) {
                Text(L("OCIR 地址:"))
                    .font(.system(size: 11))
                    .foregroundColor(mutedText)
                Text(host)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(primaryText)
                if let ns = cred?.objectStorageNamespace, !ns.isEmpty {
                    Text("· Namespace: \(ns)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(mutedText)
                }
            }
        }
        if canManage {
            HStack(spacing: 8) {
                AppTextField(text: $model.newAuthTokenDesc, placeholder: "输入令牌用途描述，例如 ocir-docker-login")
                AppButton(
                    title: "新建 Auth Token",
                    systemImage: "plus",
                    kind: .primary,
                    isLoading: model.credBusy,
                    enabled: (cred?.authTokens.count ?? 0) < (cred?.maxAuthTokens ?? 2)
                ) {
                    guard let t = tenant else { return }
                    model.createAuthToken(for: t, user: user)
                }
            }
        }
        if model.credLoading {
            HStack(spacing: 8) { ProgressView().scaleEffect(0.75); Text(L("正在加载 Auth Token…")).font(.system(size: 12)).foregroundColor(mutedText) }
        } else if let err = model.credError, !err.isEmpty {
            Text(err).font(.system(size: 12)).foregroundColor(AppTheme.danger).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(AppTheme.dangerSoft(dark)).cornerRadius(6)
        } else if (cred?.authTokens ?? []).isEmpty {
            Text(L("暂无 Auth Token（新建后可用于 OCIR docker login）")).font(.system(size: 12)).foregroundColor(mutedText).padding(.vertical, 8)
        } else {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(cred?.authTokens ?? []) { tk in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(tk.description.isEmpty ? "未命名令牌" : tk.description)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(primaryText)
                                Text("ID: \(tk.id) · \(tk.timeCreated)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(mutedText)
                            }
                            Spacer()
                            if canManage {
                                AppButton(title: "吊销", kind: .danger) {
                                    guard let t = tenant else { return }
                                    model.deleteAuthToken(for: t, user: user, token: tk)
                                }
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(AppTheme.pageBg(dark))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(border, lineWidth: 1))
                        .cornerRadius(7)
                    }
                }
            }
            .frame(maxHeight: 180)
        }
    }

    @ViewBuilder
    private func capabilitiesSubTabContent(user: TenantOracleUser, cred: TenantUserCredentialsSummary?, canManage: Bool) -> some View {
        let lockApi = cred?.currentPanelUser == true
        VStack(alignment: .leading, spacing: 6) {
            capRow("控制台密码登录 (Console Password)", isOn: $model.capDraft.canUseConsolePassword, disabled: !canManage)
            capRow("API 签名密钥 (API Keys)", isOn: $model.capDraft.canUseApiKeys, disabled: !canManage || lockApi, hint: lockApi ? "当前面板用户禁止关闭" : nil)
            capRow("授权令牌 (Auth Tokens / OCIR)", isOn: $model.capDraft.canUseAuthTokens, disabled: !canManage)
            capRow("S3 兼容密钥 (Customer Secret Keys)", isOn: $model.capDraft.canUseCustomerSecretKeys, disabled: !canManage)
            capRow("SMTP 邮件凭据 (SMTP Credentials)", isOn: $model.capDraft.canUseSmtpCredentials, disabled: !canManage)
            if canManage {
                HStack {
                    Spacer()
                    AppButton(title: "保存能力设置", systemImage: "checkmark", kind: .primary, isLoading: model.credBusy) {
                        guard let t = tenant else { return }
                        model.saveUserCapabilities(for: t, user: user)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func capRow(_ title: String, isOn: Binding<Bool>, disabled: Bool, hint: String? = nil) -> some View {
        HStack {
            Text(L(title))
                .font(.system(size: 12))
                .foregroundColor(primaryText)
            if let h = hint {
                Text(L(h))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(AppTheme.orange)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .disabled(disabled)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(AppTheme.pageBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(border, lineWidth: 1))
        .cornerRadius(6)
        .opacity(disabled ? 0.72 : 1)
    }

    // MARK: - 策略审计 Tab

    private var policiesTab: some View {
        let audit = model.policiesAudit
        let kw = model.policySearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rows = (audit?.policies ?? []).filter { p in
            if kw.isEmpty { return true }
            return p.name.lowercased().contains(kw)
                || p.compartmentName.lowercased().contains(kw)
                || p.statements.contains(where: { $0.statement.lowercased().contains(kw) })
        }
        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                SearchField(text: $model.policySearch, placeholder: "搜索策略名、区间或语句内容…", fillsWidth: false)
                    .frame(width: 280)
                Spacer()
            }
            if let a = audit {
                HStack(spacing: 10) {
                    policyKpi("策略总数", value: "\(a.totalPolicies)", color: AppTheme.info)
                    policyKpi("语句总数", value: "\(a.totalStatements)", color: AppTheme.navIcon(dark))
                    policyKpi("高危提权语句", value: "\(a.highRiskCount)", color: a.highRiskCount > 0 ? AppTheme.danger : AppTheme.textSecondary(dark))
                    policyKpi("中危租户语句", value: "\(a.mediumRiskCount)", color: a.mediumRiskCount > 0 ? AppTheme.orange : AppTheme.textSecondary(dark))
                }
            }
            if model.policiesLoading {
                VStack(spacing: 8) {
                    Spacer()
                    ProgressView()
                    Text(L("正在扫描全租户 IAM 策略…")).font(.system(size: 12)).foregroundColor(mutedText)
                    Spacer()
                }
            } else if let err = model.policiesError, !err.isEmpty {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.danger)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.dangerSoft(dark))
                    .cornerRadius(8)
                Spacer()
            } else if rows.isEmpty {
                EmptyStateView(icon: "doc.text.magnifyingglass", title: "暂无匹配的 IAM 策略", subtitle: "点击右上角「刷新审计」重新扫描")
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(rows) { p in
                            policyCard(p)
                        }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func policyKpi(_ label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L(label))
                .font(.system(size: 11))
                .foregroundColor(AppTheme.textTertiary(dark))
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundColor(color)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(border, lineWidth: 1))
        .cornerRadius(7)
    }

    private func policyCard(_ p: TenantPolicyAuditRow) -> some View {
        let tone: StatusTone = p.risk == "HIGH" ? .danger : (p.risk == "MEDIUM" ? .warning : .neutral)
        let riskLabel = p.risk == "HIGH" ? "高危" : (p.risk == "MEDIUM" ? "中危" : "常规")
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(p.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(primaryText)
                StatusBadge(text: riskLabel, tone: tone)
                Text(p.compartmentName)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(mutedText)
                Spacer()
            }
            if !p.description.isEmpty {
                Text(p.description)
                    .font(.system(size: 11.5))
                    .foregroundColor(AppTheme.textSecondary(dark))
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(p.statements) { st in
                    let bg: Color = st.risk == "HIGH" ? AppTheme.dangerSoft(dark) : (st.risk == "MEDIUM" ? AppTheme.orangeSoft(dark) : AppTheme.pageBg(dark))
                    let fg: Color = st.risk == "HIGH" ? AppTheme.danger : (st.risk == "MEDIUM" ? AppTheme.orange : AppTheme.sidebarText(dark))
                    Text(st.statement)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(fg)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(bg)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(border, lineWidth: 1))
                        .cornerRadius(5)
                }
            }
        }
        .padding(12)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(p.risk == "HIGH" ? AppTheme.danger : border, lineWidth: 1))
        .cornerRadius(8)
    }

    // MARK: - 一次性凭据展示 Sheet

    private func oneTimeSecretSheet(_ payload: TenantOneTimeSecretPayload) -> some View {
        AppSheetChrome(
            title: payload.title,
            systemImage: "key",
            width: 560,
            height: 460,
            fixedSize: true,
            onClose: { model.oneTimeSecretPayload = nil },
            footer: {
                AppButton(title: "我已妥善保存，关闭", kind: .primary) {
                    model.oneTimeSecretPayload = nil
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L(payload.warning))
                    .font(.system(size: 12))
                    .foregroundColor(AppSheetSurface.primaryText(dark))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.orangeSoft(dark))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.orange, lineWidth: 1))
                    .cornerRadius(6)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(payload.blocks) { block in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(L(block.label))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(AppSheetSurface.mutedText(dark))
                                    Spacer()
                                    if let fname = block.downloadFileName {
                                        AppButton(title: "保存 \(fname)", systemImage: "square.and.arrow.down", kind: .secondary) {
                                            saveTextFile(defaultName: fname, content: block.value)
                                        }
                                    }
                                    AppButton(title: "复制", systemImage: "doc.on.doc", kind: .primary) {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(block.value, forType: .string)
                                        ToastCenter.shared.success("✓ 已复制 \(block.label)")
                                    }
                                }
                                ScrollView {
                                    Text(block.value)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(AppSheetSurface.primaryText(dark))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(maxHeight: 110)
                                .padding(8)
                                .background(AppSheetSurface.surface2(dark))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(border, lineWidth: 1))
                                .cornerRadius(6)
                            }
                        }
                    }
                }
            }
        }
    }

    private func saveTextFile(defaultName: String, content: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try content.write(to: url, atomically: true, encoding: .utf8)
                ToastCenter.shared.success("✓ 已保存至 \(url.lastPathComponent)")
            } catch {
                ToastCenter.shared.error("保存失败: \(error.localizedDescription)")
            }
        }
    }

    private func userApiKeyRow(user: TenantOracleUser, key: TenantOciUserApiKey) -> some View {
        let isRevoking = model.revokingApiKeyFingerprint == key.fingerprint
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(key.fingerprint)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundColor(primaryText)
                    StatusBadge.state(key.lifecycleState)
                    if key.currentPanelKey {
                        Text(L("当前面板使用中"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(AppTheme.sidebarActive)
                            .cornerRadius(4)
                    }
                }
                HStack(spacing: 10) {
                    Text(L("创建时间: ") + (key.timeCreated.isEmpty ? "—" : key.timeCreated))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(mutedText)
                    if !key.protectedReason.isEmpty {
                        Text(L(key.protectedReason))
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.orange)
                    }
                }
            }
            Spacer()
            AppButton(title: "复制", systemImage: "doc.on.doc", kind: .secondary) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(key.fingerprint, forType: .string)
                ToastCenter.shared.success("已复制指纹")
            }
            AppButton(title: isRevoking ? "吊销中…" : "吊销", kind: .danger) {
                guard let t = tenant else { return }
                model.deleteUserApiKey(for: t, user: user, key: key)
            }
            .disabled(!key.deletable || isRevoking)
            .opacity((!key.deletable || isRevoking) ? 0.45 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(dark ? Color.white.opacity(0.035) : Color.white.opacity(0.85))
        .cornerRadius(7)
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(key.currentPanelKey ? AppTheme.sidebarActive.opacity(0.8) : border.opacity(0.45), lineWidth: 1)
        )
    }

    private var addUserForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("添加用户")).font(.system(size: 13, weight: .semibold)).foregroundColor(primaryText)
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    formField("用户名", text: $model.newUsername)
                    formField("邮箱", text: $model.newEmail)
                    Toggle(L("使用邮箱作为用户名"), isOn: $model.useEmailAsUsername)
                        .font(.system(size: 12))
                        .foregroundColor(primaryText)
                }
                .frame(width: 280)
                if !model.groups.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("用户组")).font(.system(size: 11, weight: .semibold)).foregroundColor(mutedText)
                        SelectMenu(
                            options: model.groups.map { SelectOption(id: $0.id, title: $0.name) },
                            selection: Binding(
                                get: { model.newGroupId.isEmpty ? nil : model.newGroupId },
                                set: { model.newGroupId = $0 ?? "" }
                            ),
                            placeholder: "选择用户组（可选）",
                            width: 220,
                            allowClear: true
                        )
                    }
                }
                Spacer()
            }
            HStack(spacing: 8) {
                AppButton(title: "保存", kind: .primary) {
                    guard let t = tenant else { return }
                    model.createUser(for: t)
                }
                AppButton(title: "取消", kind: .secondary) { model.showAddUser = false }
            }
        }
        .padding(16)
        .background(panelBg)
        .overlay(Rectangle().frame(height: 1).foregroundColor(border.opacity(0.4)), alignment: .bottom)
    }

    private var passwordPolicyForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("密码策略配置")).font(.system(size: 13, weight: .semibold)).foregroundColor(primaryText)
                Spacer()
                AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary, isLoading: model.policyLoading) {
                    guard let t = tenant else { return }
                    model.openPasswordPolicy(for: t, refresh: true)
                }
                Button(action: { model.showPasswordPolicy = false }) {
                    Image(systemName: "xmark").font(.system(size: 11)).foregroundColor(mutedText)
                }
                .buttonStyle(PlainButtonStyle())
            }
            ForEach(model.policyInfoLines, id: \.self) { line in
                Text(L(line)).font(.system(size: 12)).foregroundColor(mutedText)
            }
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(L("启用密码过期策略"), isOn: $model.policyEnableExpiry)
                        .font(.system(size: 12)).foregroundColor(primaryText)
                    if model.policyEnableExpiry {
                        formField("过期天数 (0=永不)", text: $model.policyExpiryDays, width: 160)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("说明")).font(.system(size: 11, weight: .semibold)).foregroundColor(mutedText)
                    Text(L("· 策略作用于该租户下 OCI 用户")).font(.system(size: 11)).foregroundColor(mutedText)
                    Text(L("· 过期后用户需重置密码")).font(.system(size: 11)).foregroundColor(mutedText)
                    Text(L("· 天数为 0 表示永不过期")).font(.system(size: 11)).foregroundColor(mutedText)
                }
            }
            HStack(spacing: 8) {
                AppButton(title: "保存", kind: .primary) {
                    guard let t = tenant else { return }
                    model.savePasswordPolicy(for: t)
                }
                AppButton(title: "取消", kind: .secondary) { model.showPasswordPolicy = false }
            }
        }
        .padding(16)
        .background(AppTheme.orange.opacity(0.06))
        .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.orange.opacity(0.3)), alignment: .bottom)
    }

    private var usersTable: some View {
        Group {
            if model.userManageLoading && model.users.isEmpty {
                loadingView("加载用户列表…")
            } else if model.users.isEmpty {
                EmptyStateView(
                    icon: "person.slash",
                    title: "暂无用户",
                    subtitle: "该租户下还没有 OCI 用户",
                    actionTitle: "添加用户",
                    action: { model.showAddUser = true }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { geo in
                    let wDomain: CGFloat = 90
                    let wStatus: CGFloat = 88
                    let wCreatedBase: CGFloat = 130
                    let wLoginBase: CGFloat = 130
                    let wAction: CGFloat = 200
                    let wUserBase: CGFloat = 120
                    let hPad: CGFloat = 16
                    let fixed = wDomain + wStatus + wAction + hPad * 2
                    let totalW = max(geo.size.width, fixed + 400)
                    // 多列均匀分配：用户名/邮箱/创建时间/最后登录弹性，其余固定
                    let flex = max(0, totalW - fixed)
                    let wUser = wUserBase + flex * 0.25
                    let wEmail = 120 + flex * 0.25
                    let wCreated = wCreatedBase + flex * 0.25
                    let wLogin = wLoginBase + flex * 0.25

                    VStack(spacing: 0) {
                        usersHeader(wDomain: wDomain, wUser: wUser, wEmail: wEmail, wStatus: wStatus,
                                    wCreated: wCreated, wLogin: wLogin, wAction: wAction,
                                    width: totalW, hPad: hPad)
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(model.users.enumerated()), id: \.element.id) { idx, u in
                                    userRow(index: idx, user: u,
                                            wDomain: wDomain, wUser: wUser, wEmail: wEmail,
                                            wStatus: wStatus, wCreated: wCreated, wLogin: wLogin,
                                            wAction: wAction, width: totalW, hPad: hPad)
                                }
                            }
                        }
                    }
                    .frame(width: totalW, height: geo.size.height, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func usersHeader(wDomain: CGFloat, wUser: CGFloat, wEmail: CGFloat, wStatus: CGFloat,
                              wCreated: CGFloat, wLogin: CGFloat, wAction: CGFloat,
                              width: CGFloat, hPad: CGFloat) -> some View {
        HStack(spacing: 0) {
            colHeader("域", wDomain)
            colHeader("用户名", wUser)
            colHeader("邮箱", wEmail)
            colHeader("状态", wStatus)
            colHeader("创建时间", wCreated)
            colHeader("最后登录", wLogin)
            colHeader("操作", wAction)
        }
        .padding(.horizontal, hPad).padding(.vertical, 9)
        .frame(width: width, alignment: .leading)
        .background(AppTheme.sidebarHover(dark).opacity(0.65))
        .overlay(Rectangle().frame(height: 1).foregroundColor(border.opacity(0.5)), alignment: .bottom)
    }

    private func userRow(index: Int, user: TenantOracleUser,
                         wDomain: CGFloat, wUser: CGFloat, wEmail: CGFloat,
                         wStatus: CGFloat, wCreated: CGFloat, wLogin: CGFloat,
                         wAction: CGFloat, width: CGFloat, hPad: CGFloat) -> some View {
        HStack(spacing: 0) {
            cell(user.domain.isEmpty ? "Default" : user.domain, wDomain, muted: true)
            cell(user.username, wUser, bold: true)
            cell(user.email.isEmpty ? "—" : user.email, wEmail)
            StatusBadge.state(user.lifecycleState)
                .frame(width: wStatus, alignment: .center)
            cell(user.timeCreated.isEmpty ? "—" : user.timeCreated, wCreated, muted: true)
            cell(user.lastSuccessfulLoginTime.isEmpty ? "—" : user.lastSuccessfulLoginTime, wLogin, muted: true)
            HStack(spacing: 4) {
                AppButton(title: "密钥", kind: .secondary) {
                    guard let t = tenant else { return }
                    model.openUserApiKeys(for: t, user: user)
                }
                if user.canManage || user.currentPanelUser {
                    let locked = !user.canManage && user.currentPanelUser
                    AppButton(title: user.isDomainActive ? "冻结" : "激活", kind: .secondary, enabled: !locked) {
                        guard let t = tenant else { return }
                        model.toggleUserState(for: t, user: user)
                    }
                    .help(L(locked ? "当前面板 API 凭据用户，已防自锁保护（禁止冻结）" : (user.isDomainActive ? "冻结用户" : "激活用户")))
                }
                if user.canResetPassword || user.currentPanelUser {
                    let locked = !user.canResetPassword && user.currentPanelUser
                    AppButton(title: "重置", kind: .secondary, enabled: !locked) {
                        guard let t = tenant else { return }
                        model.resetUserPassword(for: t, user: user)
                    }
                    .help(L(locked ? "当前面板 API 凭据用户，禁止重置密码" : "重置控制台密码"))
                }
                if user.canDelete || user.currentPanelUser {
                    let locked = !user.canDelete && user.currentPanelUser
                    AppButton(title: "删除", kind: .danger, enabled: !locked) {
                        guard let t = tenant else { return }
                        model.deleteUser(for: t, user: user)
                    }
                    .help(L(locked ? "当前面板 API 凭据用户，已防自锁保护（禁止删除）" : "删除用户"))
                }
            }
            .frame(width: wAction, alignment: .center)
        }
        .padding(.horizontal, hPad).padding(.vertical, appearance.density.rowPadding)
        .frame(width: width, alignment: .leading)
        .background(index % 2 == 1 ? AppTheme.sidebarHover(dark).opacity(0.18) : Color.clear)
        .overlay(Rectangle().frame(height: 1).foregroundColor(border.opacity(0.3)), alignment: .bottom)
    }

    // MARK: - 通知邮箱 tab

    private var notificationsTab: some View {
        VStack(spacing: 0) {
            if model.showAddNotify {
                addNotifyForm
            }
            notifyTable
            notifyFooter
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var addNotifyForm: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("添加通知邮箱")).font(.system(size: 13, weight: .semibold)).foregroundColor(primaryText)
                formField("邮箱地址 *", text: $model.newNotifyEmail, width: 300)
            }
            Spacer()
            VStack(alignment: .leading) {
                Spacer()
                HStack(spacing: 8) {
                    AppButton(title: "添加", kind: .primary) {
                        guard let t = tenant else { return }
                        model.addNotifyEmail(t)
                    }
                    AppButton(title: "取消", kind: .secondary) { model.showAddNotify = false }
                }
            }
        }
        .padding(16)
        .background(panelBg)
        .overlay(Rectangle().frame(height: 1).foregroundColor(border.opacity(0.4)), alignment: .bottom)
    }

    private var notifyTable: some View {
        Group {
            if model.notifyEmailsLoading && model.notifyEmails.isEmpty {
                loadingView("加载通知邮箱…")
            } else if model.notifyEmails.isEmpty {
                EmptyStateView(
                    icon: "envelope.badge.slash",
                    title: "暂无通知邮箱",
                    subtitle: "添加收件人后，系统事件通知将发送至这些邮箱",
                    actionTitle: "添加邮箱",
                    action: { model.showAddNotify = true }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { geo in
                    let wNo: CGFloat = 60
                    let wStatus: CGFloat = 80
                    let wAction: CGFloat = 80
                    let hPad: CGFloat = 16
                    let fixed = wNo + wStatus + wAction + hPad * 2
                    let totalW = max(geo.size.width, fixed + 200)
                    let wEmail = max(200, totalW - fixed)

                    VStack(spacing: 0) {
                        notifyHeader(wNo: wNo, wEmail: wEmail, wStatus: wStatus, wAction: wAction, width: totalW, hPad: hPad)
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(model.notifyEmails.enumerated()), id: \.offset) { idx, email in
                                    notifyRow(index: idx, email: email, wNo: wNo, wEmail: wEmail, wStatus: wStatus, wAction: wAction, width: totalW, hPad: hPad)
                                }
                            }
                        }
                    }
                    .frame(width: totalW, height: geo.size.height, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func notifyHeader(wNo: CGFloat, wEmail: CGFloat, wStatus: CGFloat, wAction: CGFloat, width: CGFloat, hPad: CGFloat) -> some View {
        HStack(spacing: 0) {
            colHeader("#", wNo)
            colHeader("邮箱地址", wEmail)
            colHeader("状态", wStatus)
            colHeader("操作", wAction)
        }
        .padding(.horizontal, hPad).padding(.vertical, 9)
        .frame(width: width, alignment: .leading)
        .background(AppTheme.sidebarHover(dark).opacity(0.65))
        .overlay(Rectangle().frame(height: 1).foregroundColor(border.opacity(0.5)), alignment: .bottom)
    }

    private func notifyRow(index: Int, email: String, wNo: CGFloat, wEmail: CGFloat, wStatus: CGFloat, wAction: CGFloat, width: CGFloat, hPad: CGFloat) -> some View {
        HStack(spacing: 0) {
            cell("\(index + 1)", wNo, muted: true)
            cell(email, wEmail, bold: true)
            StatusBadge(text: "有效", tone: .success)
                .frame(width: wStatus, alignment: .center)
            AppButton(title: "移除", kind: .danger) {
                guard let t = tenant else { return }
                model.removeNotifyEmail(t, email: email)
            }
            .frame(width: wAction, alignment: .center)
        }
        .padding(.horizontal, hPad).padding(.vertical, appearance.density.rowPadding)
        .frame(width: width, alignment: .leading)
        .background(index % 2 == 1 ? AppTheme.sidebarHover(dark).opacity(0.18) : Color.clear)
        .overlay(Rectangle().frame(height: 1).foregroundColor(border.opacity(0.3)), alignment: .bottom)
    }

    private var notifyFooter: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle").font(.system(size: 11)).foregroundColor(AppTheme.sidebarActive)
            Text(L("共 \(model.notifyEmails.count) ���收件人，系统通知将发送至全部邮箱"))
                .font(.system(size: 12)).foregroundColor(mutedText)
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(AppTheme.sidebarActive.opacity(0.06))
        .overlay(Rectangle().frame(height: 1).foregroundColor(border.opacity(0.3)), alignment: .top)
    }

    // MARK: - MFA tab

    private var mfaTab: some View {
        Group {
            if model.mfaLoading {
                loadingView("加载 MFA 状态…")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        mfaStatusCard
                        mfaDetailCard
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var mfaStatusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .foregroundColor(AppTheme.sidebarActive)
                Text(L("MFA 状态")).font(.system(size: 13, weight: .semibold)).foregroundColor(primaryText)
            }
            HStack(spacing: 12) {
                Text(L(model.mfaStatusText))
                    .font(.system(size: 13))
                    .foregroundColor(primaryText)
                StatusBadge(
                    text: model.mfaEmailEnabled ? "邮箱 MFA 开" : "邮箱 MFA 关",
                    tone: model.mfaEmailEnabled ? .success : .neutral
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(panelBg)
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(border.opacity(0.4), lineWidth: 1))
    }

    private var mfaDetailCard: some View {
        Group {
            if !model.mfaDetailLines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("详细信息")).font(.system(size: 12, weight: .semibold)).foregroundColor(mutedText)
                    ForEach(model.mfaDetailLines, id: \.self) { line in
                        Text(L(line))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(mutedText)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(panelBg)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(border.opacity(0.4), lineWidth: 1))
            }
        }
    }

    // MARK: - Helpers

    private func loadingView(_ text: String) -> some View {
        VStack(spacing: 8) {
            Spacer()
            ProgressView()
            Text(L(text)).font(.system(size: 12)).foregroundColor(mutedText)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func colHeader(_ title: String, _ w: CGFloat) -> some View {
        Text(L(title))
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(mutedText)
            .frame(width: w, alignment: .center)
    }

    private func cell(_ text: String, _ w: CGFloat, muted: Bool = false, bold: Bool = false) -> some View {
        Text(L(text))
            .font(.system(size: 12, weight: bold ? .semibold : .regular))
            .foregroundColor(muted ? mutedText : primaryText)
            .lineLimit(1)
            .frame(width: w, alignment: .center)
    }

    private func formField(_ label: String, text: Binding<String>, width: CGFloat = 240) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L(label)).font(.system(size: 11, weight: .semibold)).foregroundColor(mutedText)
            AppTextField(text: text, placeholder: label).frame(width: width)
        }
    }
}
