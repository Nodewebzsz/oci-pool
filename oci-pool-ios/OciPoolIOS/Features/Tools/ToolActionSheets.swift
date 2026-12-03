import SwiftUI
import UIKit

/// 复刻 Mac 端 `ProxyConfigSheet`：新增/编辑代理节点（`POST /vpnProxy/saveOrUpdate`）
struct ProxyEditorSheet: View {
    let session: AppSession
    let palette: AppPalette
    var editingNode: ProxyNodeItem? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var customName = ""
    @State private var proxyType = "SOCKS5"
    @State private var proxyHost = ""
    @State private var proxyPort = "1080"
    @State private var proxyUsername = ""
    @State private var proxyPassword = ""
    @State private var forceProxy = false
    @State private var isSaving = false

    private let types = ["SOCKS5", "HTTP", "HTTPS"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 11) {
                            TextField(L("自定义备注名（如 JP-SOCKS5）"), text: $customName)
                                .textFieldStyle(.roundedBorder)

                            VStack(alignment: .leading, spacing: 6) {
                                Text(L("代理协议"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                OciSegmentedControl(
                                    items: types,
                                    selection: $proxyType,
                                    title: { $0 },
                                    palette: palette
                                )
                            }

                            HStack(spacing: 8) {
                                TextField(L("主机 IP / 域名"), text: $proxyHost)
                                    .textFieldStyle(.roundedBorder)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                TextField(L("端口"), text: $proxyPort)
                                    .textFieldStyle(.roundedBorder)
                                    .keyboardType(.numberPad)
                                    .frame(width: 88)
                            }

                            HStack(spacing: 8) {
                                TextField(L("用户名（可选）"), text: $proxyUsername)
                                    .textFieldStyle(.roundedBorder)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                SecureField(L("密码（可选）"), text: $proxyPassword)
                                    .textFieldStyle(.roundedBorder)
                            }

                            Toggle(L("强制代理（不通时拒绝直连防封）"), isOn: $forceProxy)
                                .font(.system(size: 13, weight: .medium))
                                .tint(palette.teal)
                        }
                    }

                    OciPrimaryButton(title: "保存代理节点", isLoading: isSaving, palette: palette) {
                        guard let port = Int(proxyPort), (1...65535).contains(port),
                              !proxyHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            session.toast.show("请填写有效的代理地址与端口", isError: true)
                            return
                        }
                        Task {
                            isSaving = true
                            defer { isSaving = false }
                            if session.isDemoMode {
                                session.toast.show("演示模式：代理节点已保存")
                                dismiss()
                                return
                            }
                            let svc = ProxyRegionsBackendService(baseURL: session.serverURL, client: session.apiClient)
                            do {
                                let msg = try await svc.saveOrUpdateProxy(
                                    id: editingNode.flatMap { Int64($0.id) },
                                    customName: customName.trimmingCharacters(in: .whitespacesAndNewlines),
                                    proxyType: proxyType,
                                    host: proxyHost.trimmingCharacters(in: .whitespacesAndNewlines),
                                    port: port,
                                    username: proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines),
                                    password: proxyPassword,
                                    forceProxy: forceProxy
                                )
                                session.toast.show(msg)
                                await session.loadProxyRegionsData()
                                dismiss()
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L(editingNode == nil ? "新增代理节点" : "编辑代理节点"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let node = editingNode {
                    customName = node.customName.isEmpty ? node.name : node.customName
                    proxyType = node.protocolType
                    let parts = node.endpoint.split(separator: ":")
                    if let h = parts.first { proxyHost = String(h) }
                    if parts.count > 1 { proxyPort = String(parts[1]) }
                    proxyUsername = node.proxyUsername
                    forceProxy = node.modeLabel == "强制代理"
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}

/// 复刻 Mac 端 `CloudflareDnsSheet` / `EdgeOneDnsSheet`：新增/编辑/删除 DNS 解析记录
struct CloudflareRecordSheet: View {
    let session: AppSession
    let palette: AppPalette
    var isEdgeOne: Bool = false
    var editingRecord: DnsRecordItem? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var type = "A"
    @State private var name = ""
    @State private var content = ""
    @State private var ttl = 1
    @State private var proxied = false
    @State private var isSaving = false
    @State private var isDeleting = false

    private var isEditing: Bool { editingRecord != nil }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 11) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L("记录类型"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            OciSelectField(
                                title: "选择 DNS 记录类型",
                                selectedValue: type,
                                options: [
                                    OciSelectOption(id: "A", title: "A 记录", subtitle: "指向 IPv4 地址", systemImage: "network", badge: "IPv4"),
                                    OciSelectOption(id: "AAAA", title: "AAAA 记录", subtitle: "指向 IPv6 地址", systemImage: "network", badge: "IPv6"),
                                    OciSelectOption(id: "CNAME", title: "CNAME 记录", subtitle: "指向别名目标域名", systemImage: "arrow.triangle.branch"),
                                    OciSelectOption(id: "TXT", title: "TXT 记录", subtitle: "域名验证 / SPF / DKIM 文本", systemImage: "doc.plaintext"),
                                    OciSelectOption(id: "MX", title: "MX 记录", subtitle: "邮件服务器路由", systemImage: "envelope")
                                ],
                                palette: palette,
                                onSelect: { type = $0 }
                            )
                        }
                        TextField(L("记录名（如 @ / www / api）"), text: $name)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField(L("记录值（IP 地址或目标域名）"), text: $content)
                            .font(.system(size: 13, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        if !isEdgeOne && ["A", "AAAA", "CNAME"].contains(type) {
                            Toggle(L("开启 Cloudflare 代理 (小云朵)"), isOn: $proxied)
                                .font(.system(size: 13, weight: .medium))
                                .tint(palette.warning)
                        }
                    }
                }

                OciPrimaryButton(title: isEditing ? "保存解析记录修改" : "添加 DNS 解析记录", isLoading: isSaving, palette: palette) {
                    let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleanName.isEmpty, !cleanContent.isEmpty else {
                        session.toast.show("请填写记录名与记录值", isError: true)
                        return
                    }
                    Task {
                        isSaving = true
                        defer { isSaving = false }
                        if session.isDemoMode {
                            session.toast.show("演示模式：DNS 记录已保存")
                            dismiss()
                            return
                        }
                        guard !session.activeZoneId.isEmpty else {
                            session.toast.show("未检测到可用站点，请先在「密钥配置」完成授权", isError: true)
                            return
                        }
                        let svc = DomainCdnBackendService(baseURL: session.serverURL, client: session.apiClient)
                        do {
                            let msg: String
                            if let rec = editingRecord {
                                msg = isEdgeOne
                                    ? try await svc.updateEdgeOneRecord(recordId: rec.id, zoneId: session.activeZoneId, type: type, name: cleanName, content: cleanContent, ttl: ttl)
                                    : try await svc.updateCloudflareRecord(recordId: rec.id, zoneId: session.activeZoneId, type: type, name: cleanName, content: cleanContent, ttl: ttl, proxied: proxied)
                            } else {
                                msg = isEdgeOne
                                    ? try await svc.createEdgeOneRecord(zoneId: session.activeZoneId, type: type, name: cleanName, content: cleanContent, ttl: ttl)
                                    : try await svc.createCloudflareRecord(zoneId: session.activeZoneId, type: type, name: cleanName, content: cleanContent, ttl: ttl, proxied: proxied)
                            }
                            session.toast.show(msg)
                            await session.loadDomainCdnData(isEdgeOne: isEdgeOne, preferredZoneId: session.activeZoneId)
                            dismiss()
                        } catch {
                            session.toast.show(error.localizedDescription, isError: true)
                        }
                    }
                }

                if let rec = editingRecord {
                    Button {
                        Task {
                            isDeleting = true
                            defer { isDeleting = false }
                            if session.isDemoMode {
                                session.dnsRecords.removeAll { $0.id == rec.id }
                                session.toast.show("演示模式：已删除记录")
                                dismiss()
                                return
                            }
                            let svc = DomainCdnBackendService(baseURL: session.serverURL, client: session.apiClient)
                            do {
                                let msg = isEdgeOne
                                    ? try await svc.deleteEdgeOneRecord(recordId: rec.id)
                                    : try await svc.deleteCloudflareRecord(recordId: rec.id, zoneId: session.activeZoneId)
                                session.toast.show(msg)
                                await session.loadDomainCdnData(isEdgeOne: isEdgeOne, preferredZoneId: session.activeZoneId)
                                dismiss()
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isDeleting { ProgressView().tint(palette.danger) }
                            Image(systemName: "trash")
                            Text(L("删除此解析记录"))
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.danger)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(palette.dangerSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(isDeleting || isSaving)
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L(isEditing ? "编辑 DNS 记录" : "新增 \(isEdgeOne ? "EdgeOne" : "Cloudflare") 记录"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let rec = editingRecord {
                    type = rec.recordType
                    name = rec.host
                    content = rec.value
                    proxied = rec.proxied
                    if let numeric = Int(rec.ttl.replacingOccurrences(of: "s", with: "")) {
                        ttl = numeric
                    }
                } else if isEdgeOne {
                    ttl = 600
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}

/// MFA 密钥新增弹窗（支持粘贴 `otpauth://totp/...` 自动解析，调用 `POST /save-secret`）
struct MfaAddKeySheet: View {
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var keyName = ""
    @State private var issuer = "Oracle Cloud"
    @State private var secretKey = ""
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            Text(L("支持粘贴 otpauth:// 链接自动解析"))
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textSecondary)
                            Spacer()
                            Button(L("剪贴板解析")) {
                                if let text = UIPasteboard.general.string {
                                    parseOtpAuth(text)
                                }
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .buttonStyle(.plain)
                        }
                        TextField(L("密钥备注名（如 Oracle 主控）"), text: $keyName)
                            .textFieldStyle(.roundedBorder)
                        TextField(L("签发方 (Issuer)"), text: $issuer)
                            .textFieldStyle(.roundedBorder)
                        TextField(L("Base32 密钥 (Secret)"), text: $secretKey)
                            .font(.system(size: 13, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                    }
                }

                OciPrimaryButton(title: "保存至 MFA 保险箱", isLoading: isSaving, palette: palette) {
                    let cleanName = keyName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanSecret = secretKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleanName.isEmpty, !cleanSecret.isEmpty else {
                        session.toast.show("请填写密钥名称与 Base32 密钥", isError: true)
                        return
                    }
                    Task {
                        isSaving = true
                        defer { isSaving = false }
                        if session.isDemoMode {
                            session.mfaVault.insert(MfaVaultItem(id: UUID().uuidString, title: cleanName, issuer: issuer, secretBase32: cleanSecret), at: 0)
                            session.toast.show("演示模式：MFA 密钥已保存")
                            dismiss()
                            return
                        }
                        let svc = MfaMemoMigrationBackendService(baseURL: session.serverURL, client: session.apiClient)
                        do {
                            let msg = try await svc.saveMfaKey(keyName: cleanName, secretKey: cleanSecret, issuer: issuer)
                            session.toast.show(msg)
                            await session.loadMfaMemoMigrationData()
                            dismiss()
                        } catch {
                            session.toast.show(error.localizedDescription, isError: true)
                        }
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("新增 MFA 密钥"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }

    private func parseOtpAuth(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let comps = URLComponents(string: trimmed), comps.scheme?.lowercased() == "otpauth" {
            let label = comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !label.isEmpty { keyName = label }
            if let qSecret = comps.queryItems?.first(where: { $0.name.lowercased() == "secret" })?.value {
                secretKey = qSecret
            }
            if let qIssuer = comps.queryItems?.first(where: { $0.name.lowercased() == "issuer" })?.value {
                issuer = qIssuer
            }
            session.toast.show("已解析 otpauth:// 密钥链接")
        } else if !trimmed.isEmpty {
            secretKey = trimmed
        }
    }
}

/// 运维备忘录新建弹窗（`POST /api/memos`）
struct MemoCreateSheet: View {
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var summary = ""
    @State private var content = ""
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette) {
                    VStack(spacing: 10) {
                        TextField(L("笔记标题"), text: $title)
                            .textFieldStyle(.roundedBorder)
                        TextField(L("简要摘要（可选）"), text: $summary)
                            .textFieldStyle(.roundedBorder)
                        TextEditor(text: $content)
                            .font(.system(size: 13))
                            .frame(minHeight: 140)
                            .padding(6)
                            .background(palette.recessed)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                OciPrimaryButton(title: "保存备忘录", isLoading: isSaving, palette: palette) {
                    let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else {
                        session.toast.show("请输入笔记标题", isError: true)
                        return
                    }
                    Task {
                        isSaving = true
                        defer { isSaving = false }
                        if session.isDemoMode {
                            session.memos.insert(MemoItem(id: UUID().uuidString, title: t, preview: content.isEmpty ? summary : content, updatedAt: "刚刚", pinned: false), at: 0)
                            session.toast.show("演示模式：备忘录已保存")
                            dismiss()
                            return
                        }
                        let svc = MfaMemoMigrationBackendService(baseURL: session.serverURL, client: session.apiClient)
                        do {
                            let msg = try await svc.createMemo(title: t, summary: summary, content: content)
                            session.toast.show(msg)
                            await session.loadMfaMemoMigrationData()
                            dismiss()
                        } catch {
                            session.toast.show(error.localizedDescription, isError: true)
                        }
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("新建运维备忘录"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}

/// 复刻 Mac 端 `IpQualityView`：三网 SSH 探测 VPS 节点配置与连通测试弹窗（`/system/vps/saveConfig` & `/testConnection`）
struct CarrierVpsEditorSheet: View {
    let session: AppSession
    let palette: AppPalette
    let initialNode: NetworkVpsBackendService.CarrierVpsConfig
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var enabled: Bool
    @State private var serverIp: String
    @State private var username: String
    @State private var password: String
    @State private var sshPort: String
    @State private var isSaving: Bool = false
    @State private var isTesting: Bool = false

    init(
        session: AppSession,
        palette: AppPalette,
        initialNode: NetworkVpsBackendService.CarrierVpsConfig,
        onSaved: @escaping () async -> Void
    ) {
        self.session = session
        self.palette = palette
        self.initialNode = initialNode
        self.onSaved = onSaved
        _enabled = State(initialValue: initialNode.enabled)
        _serverIp = State(initialValue: initialNode.serverIp)
        _username = State(initialValue: initialNode.username.isEmpty ? "root" : initialNode.username)
        _password = State(initialValue: initialNode.password)
        _sshPort = State(initialValue: String(max(1, initialNode.sshPort)))
    }

    private func buildNode() -> NetworkVpsBackendService.CarrierVpsConfig {
        var n = initialNode
        n.enabled = enabled
        n.serverIp = serverIp.trimmingCharacters(in: .whitespacesAndNewlines)
        n.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        n.password = password
        n.sshPort = Int(sshPort.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 22
        return n
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 11) {
                        Toggle(L("启用 \(initialNode.title) 探测节点"), isOn: $enabled)
                            .font(.system(size: 13.5, weight: .semibold))
                            .tint(palette.accent)

                        TextField(L("服务器 IP 或域名"), text: $serverIp)
                            .font(.system(size: 13, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        HStack(spacing: 8) {
                            TextField(L("SSH 用户名"), text: $username)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField(L("端口"), text: $sshPort)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.numberPad)
                                .frame(width: 84)
                        }

                        SecureField(L("SSH 密码"), text: $password)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            isTesting = true
                            defer { isTesting = false }
                            if session.isDemoMode {
                                session.toast.show("演示模式：\(initialNode.title) SSH 连通正常")
                                return
                            }
                            let svc = NetworkVpsBackendService(baseURL: session.serverURL, client: session.apiClient)
                            do {
                                let msg = try await svc.testCarrierVps(buildNode())
                                session.toast.show(msg)
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if isTesting { ProgressView().controlSize(.small) }
                            Text(L(isTesting ? "测试中…" : "测试 SSH 连接"))
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(isTesting || isSaving)
                    .buttonStyle(.plain)

                    OciPrimaryButton(title: "保存节点配置", isLoading: isSaving, palette: palette) {
                        Task {
                            isSaving = true
                            defer { isSaving = false }
                            if session.isDemoMode {
                                session.toast.show("演示模式：\(initialNode.title) 已保存")
                                dismiss()
                                return
                            }
                            let svc = NetworkVpsBackendService(baseURL: session.serverURL, client: session.apiClient)
                            do {
                                let msg = try await svc.saveCarrierVps(buildNode())
                                session.toast.show(msg)
                                await onSaved()
                                dismiss()
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("配置 \(initialNode.title)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}

/// 复刻 Mac 端 `NotifyView`：Telegram / Bark / 钉钉 / 飞书 参数配置与测试弹窗
struct NotifyChannelConfigSheet: View {
    let session: AppSession
    let palette: AppPalette
    let channelName: String
    let initialDetail: NotifySecurityBackendService.NotifyChannelDetail
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var enabled: Bool
    @State private var botToken: String
    @State private var chatId: String
    @State private var chatName: String
    @State private var barkUrl: String
    @State private var deviceKey: String
    @State private var webhook: String
    @State private var secret: String
    @State private var showSecretText: Bool = false
    @State private var isHydrating: Bool = false
    @State private var hydrateError: String? = nil
    @State private var isSaving: Bool = false
    @State private var isTesting: Bool = false

    init(
        session: AppSession,
        palette: AppPalette,
        channelName: String,
        initialDetail: NotifySecurityBackendService.NotifyChannelDetail,
        onSaved: @escaping () async -> Void
    ) {
        self.session = session
        self.palette = palette
        self.channelName = channelName
        self.initialDetail = initialDetail
        self.onSaved = onSaved
        _enabled = State(initialValue: initialDetail.enabled)
        _botToken = State(initialValue: initialDetail.botToken)
        _chatId = State(initialValue: initialDetail.chatId)
        _chatName = State(initialValue: initialDetail.chatName)
        _barkUrl = State(initialValue: initialDetail.barkUrl.isEmpty ? "https://api.day.app" : initialDetail.barkUrl)
        _deviceKey = State(initialValue: initialDetail.deviceKey)
        _webhook = State(initialValue: initialDetail.webhook)
        _secret = State(initialValue: initialDetail.secret)
    }

    private func buildDetail() -> NotifySecurityBackendService.NotifyChannelDetail {
        NotifySecurityBackendService.NotifyChannelDetail(
            id: initialDetail.id,
            enabled: enabled,
            botToken: botToken.trimmingCharacters(in: .whitespacesAndNewlines),
            chatId: chatId.trimmingCharacters(in: .whitespacesAndNewlines),
            chatName: chatName.trimmingCharacters(in: .whitespacesAndNewlines),
            barkUrl: barkUrl.trimmingCharacters(in: .whitespacesAndNewlines),
            deviceKey: deviceKey.trimmingCharacters(in: .whitespacesAndNewlines),
            webhook: webhook.trimmingCharacters(in: .whitespacesAndNewlines),
            secret: secret.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 11) {
                        Toggle(L("启用 \(channelName)"), isOn: $enabled)
                            .font(.system(size: 13.5, weight: .semibold))
                            .tint(palette.success)

                        switch initialDetail.id {
                        case "telegram":
                            HStack(spacing: 8) {
                                Group {
                                    if showSecretText {
                                        TextField(L("Bot Token (如 123456:ABC...)"), text: $botToken)
                                    } else {
                                        SecureField(L("Bot Token (如 123456:ABC...)"), text: $botToken)
                                    }
                                }
                                .font(.system(size: 13, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                Button {
                                    showSecretText.toggle()
                                } label: {
                                    Image(systemName: showSecretText ? "eye.slash" : "eye")
                                        .font(.system(size: 13))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(L(showSecretText ? "隐藏 Token" : "显示 Token"))
                            }
                            TextField(L("Chat ID（用户或群组数字 ID）"), text: $chatId)
                                .font(.system(size: 13, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField(L("会话备注名（可选）"), text: $chatName)
                                .textFieldStyle(.roundedBorder)

                        case "bark":
                            TextField(L("Bark 服务地址（默认 https://api.day.app）"), text: $barkUrl)
                                .font(.system(size: 13, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            SecureField("Device Key", text: $deviceKey)
                                .font(.system(size: 13, design: .monospaced))
                                .textFieldStyle(.roundedBorder)

                        default: // dingtalk / feishu
                            TextField(L("机器人 Webhook URL"), text: $webhook)
                                .font(.system(size: 13, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            SecureField(L("加签密钥 Secret（可选）"), text: $secret)
                                .font(.system(size: 13, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                }

                if isHydrating {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L("正在同步服务端当前 \(channelName) 配置…"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                    }
                    .padding(.horizontal, 4)
                } else if let err = hydrateError {
                    OciCard(palette: palette, padding: 10, borderColor: palette.dangerBorder) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(palette.danger)
                            Text(L("配置拉取失败（已阻止保存以防空值覆盖）：\(err)"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.danger)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button(L("重试")) {
                                Task { await hydrateFromServer() }
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            isTesting = true
                            defer { isTesting = false }
                            if session.isDemoMode {
                                session.toast.show("演示模式：已向 \(channelName) 发送测试消息")
                                return
                            }
                            let svc = NotifySecurityBackendService(baseURL: session.serverURL, client: session.apiClient)
                            do {
                                let msg = try await svc.testChannel(initialDetail.id)
                                session.toast.show(msg)
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if isTesting { ProgressView().controlSize(.small) }
                            Text(L(isTesting ? "发送中…" : "测试推送"))
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(isTesting || isSaving || isHydrating)
                    .buttonStyle(.plain)

                    OciPrimaryButton(title: "保存渠道配置", isLoading: isSaving, palette: palette) {
                        Task {
                            isSaving = true
                            defer { isSaving = false }
                            if session.isDemoMode {
                                session.toast.show("演示模式：\(channelName) 配置已保存")
                                dismiss()
                                return
                            }
                            let svc = NotifySecurityBackendService(baseURL: session.serverURL, client: session.apiClient)
                            do {
                                let msg = try await svc.saveNotifyDetail(buildDetail())
                                session.toast.show(msg)
                                await onSaved()
                                dismiss()
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    }
                    .disabled(isHydrating || hydrateError != nil || isSaving)
                    .opacity((isHydrating || hydrateError != nil) ? 0.5 : 1.0)
                }
                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("配置 \(channelName)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
            .task {
                await hydrateFromServer()
            }
        }
    }

    private func hydrateFromServer() async {
        guard !session.isDemoMode else { return }
        isHydrating = true
        hydrateError = nil
        defer { isHydrating = false }
        let svc = NotifySecurityBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let map = try await svc.fetchNotifyDetails()
            if let fresh = map[initialDetail.id] {
                enabled = fresh.enabled
                if botToken.isEmpty { botToken = fresh.botToken }
                if chatId.isEmpty { chatId = fresh.chatId }
                if chatName.isEmpty { chatName = fresh.chatName }
                if barkUrl.isEmpty || barkUrl == "https://api.day.app" {
                    barkUrl = fresh.barkUrl.isEmpty ? "https://api.day.app" : fresh.barkUrl
                }
                if deviceKey.isEmpty { deviceKey = fresh.deviceKey }
                if webhook.isEmpty { webhook = fresh.webhook }
                if secret.isEmpty { secret = fresh.secret }
            }
        } catch {
            hydrateError = error.localizedDescription
        }
    }
}

/// 复刻 Mac 端 `BlockStorageSheets`：块存储/引导卷在线扩容与 VPU 调优弹窗
struct BlockVolumeEditSheet: View {
    let session: AppSession
    let palette: AppPalette
    let tenantId: Int64
    let volume: StorageVolumeItem
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var displayName: String
    @State private var sizeGB: Double
    @State private var vpu: Int
    @State private var isSaving: Bool = false

    private let minSizeGB: Double
    private let maxSizeGB: Double

    init(
        session: AppSession,
        palette: AppPalette,
        tenantId: Int64,
        volume: StorageVolumeItem,
        onSaved: @escaping () async -> Void
    ) {
        self.session = session
        self.palette = palette
        self.tenantId = tenantId
        self.volume = volume
        self.onSaved = onSaved
        let curGB = max(50, volume.sizeGB)
        self.minSizeGB = Double(curGB)
        self.maxSizeGB = Double(max(200, curGB + 100))
        _displayName = State(initialValue: volume.name)
        _sizeGB = State(initialValue: Double(curGB))
        _vpu = State(initialValue: max(10, volume.vpu))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField(L("卷显示名称"), text: $displayName)
                            .textFieldStyle(.roundedBorder)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("卷容量（\(volume.kindLabel)）"))
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(L("当前 \(Int(minSizeGB)) GB · 仅支持在线扩容"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            Text(L("\(Int(sizeGB)) GB"))
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.accent)
                        }
                        Slider(value: $sizeGB, in: minSizeGB...maxSizeGB, step: 10)
                            .tint(palette.accent)

                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("VPU 性能档位"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            OciSelectField(
                                title: "选择 VPU 性能档位",
                                selectedValue: String(vpu),
                                options: [
                                    OciSelectOption(id: "10", title: "10 VPU · 平衡性能", subtitle: "标准免费档位", systemImage: "gauge.with.dots.needle.33percent", badge: "FREE"),
                                    OciSelectOption(id: "20", title: "20 VPU · 更高性能", subtitle: "高 IOPS 吞吐", systemImage: "gauge.with.dots.needle.50percent"),
                                    OciSelectOption(id: "60", title: "60 VPU · 极速性能", subtitle: "超高性能吞吐", systemImage: "gauge.with.dots.needle.67percent"),
                                    OciSelectOption(id: "120", title: "120 VPU · 极限性能", subtitle: "峰值吞吐档位", systemImage: "gauge.with.dots.needle.100percent")
                                ],
                                palette: palette,
                                onSelect: { val in
                                    if let p = Int(val) { vpu = p }
                                }
                            )
                        }
                    }
                }

                OciPrimaryButton(title: "保存扩容 / VPU 修改", isLoading: isSaving, palette: palette) {
                    Task {
                        isSaving = true
                        defer { isSaving = false }
                        if session.isDemoMode {
                            session.toast.show("演示模式：卷配置已更新为 \(Int(sizeGB)) GB · VPU \(vpu)")
                            dismiss()
                            return
                        }
                        let svc = StorageRegistryMailBackendService(baseURL: session.serverURL, client: session.apiClient)
                        do {
                            let isBoot = volume.kindLabel.contains("引导")
                            let msg = try await svc.updateVolume(
                                tenantId: tenantId,
                                volumeId: volume.id,
                                isBoot: isBoot,
                                displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
                                sizeInGBs: Int64(sizeGB),
                                vpusPerGB: vpu
                            )
                            session.toast.show(msg)
                            await onSaved()
                            dismiss()
                        } catch {
                            session.toast.show(error.localizedDescription, isError: true)
                        }
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("扩容与 VPU 调优"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}

/// 复刻 Mac 端 `BlockStorageSheets`：创建卷快照备份弹窗
struct BlockVolumeBackupSheet: View {
    let session: AppSession
    let palette: AppPalette
    let tenantId: Int64
    let volume: StorageVolumeItem
    let onCreated: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var backupName: String = ""
    @State private var backupType: String = "INCREMENTAL"
    @State private var isCreating: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 11) {
                        Text(L("目标卷：\(volume.name) (\(volume.sizeGB) GB)"))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)

                        TextField(L("快照备份名称（可选，留空自动命名）"), text: $backupName)
                            .textFieldStyle(.roundedBorder)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(L("备份类型"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            OciSelectField(
                                title: "选择快照备份类型",
                                selectedValue: backupType,
                                options: [
                                    OciSelectOption(id: "INCREMENTAL", title: "增量备份 (INCREMENTAL)", subtitle: "仅备份变更数据块，速度快且省空间", systemImage: "square.stack.3d.up", badge: "推荐"),
                                    OciSelectOption(id: "FULL", title: "完整备份 (FULL)", subtitle: "全量独立快照，适合冷备迁移", systemImage: "externaldrive.badge.checkmark")
                                ],
                                palette: palette,
                                onSelect: { backupType = $0 }
                            )
                        }
                    }
                }

                OciPrimaryButton(title: "提交创建快照备份", isLoading: isCreating, palette: palette) {
                    Task {
                        isCreating = true
                        defer { isCreating = false }
                        if session.isDemoMode {
                            session.toast.show("演示模式：已提交 \(volume.name) \(backupType) 备份")
                            dismiss()
                            return
                        }
                        let svc = StorageRegistryMailBackendService(baseURL: session.serverURL, client: session.apiClient)
                        do {
                            let isBoot = volume.kindLabel.contains("引导")
                            let msg = try await svc.createBackup(
                                tenantId: tenantId,
                                volumeId: volume.id,
                                isBoot: isBoot,
                                displayName: backupName.trimmingCharacters(in: .whitespacesAndNewlines),
                                type: backupType
                            )
                            session.toast.show(msg)
                            await onCreated()
                            dismiss()
                        } catch {
                            session.toast.show(error.localizedDescription, isError: true)
                        }
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("创建卷快照备份"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}
