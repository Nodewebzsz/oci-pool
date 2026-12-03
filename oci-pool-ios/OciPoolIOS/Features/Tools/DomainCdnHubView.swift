import SwiftUI
import UIKit

/// 16 · 域名与 CDN 管理页（Cloudflare DNS + 腾讯云 EdgeOne + 密钥配置，对齐 Mac 端真实接口）
struct DomainCdnHubView: View {
    enum Tab: String, CaseIterable, Hashable {
        case cloudflare = "Cloudflare"
        case edgeone = "EdgeOne"
        case keys = "密钥配置"
    }

    let session: AppSession
    let palette: AppPalette

    @State private var tab: Tab = .cloudflare
    @State private var searchText: String = ""
    @State private var isLoading: Bool = false
    @State private var isSyncing: Bool = false
    @State private var showAddRecordSheet: Bool = false
    @State private var editingRecord: DnsRecordItem? = nil

    // 密钥配置表单草稿（对齐 Mac `KeyConfigView`）
    @State private var cfEnabled: Bool = false
    @State private var cfApiToken: String = ""
    @State private var cfEmail: String = ""
    @State private var cfZoneId: String = ""
    @State private var eoEnabled: Bool = false
    @State private var eoSecretId: String = ""
    @State private var eoSecretKey: String = ""
    @State private var eoRegion: String = "ap-guangzhou"
    @State private var isSavingCf: Bool = false
    @State private var isTestingCf: Bool = false
    @State private var isSavingEo: Bool = false
    @State private var isTestingEo: Bool = false

    private var isEdgeOneTab: Bool { tab == .edgeone }

    private var filteredRecords: [DnsRecordItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return session.dnsRecords }
        return session.dnsRecords.filter {
            $0.host.lowercased().contains(q)
            || $0.value.lowercased().contains(q)
            || $0.recordType.lowercased().contains(q)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OciSegmentedControl(
                    items: Tab.allCases,
                    selection: $tab,
                    title: { $0.rawValue },
                    icon: { t in
                        switch t {
                        case .cloudflare: return "cloud"
                        case .edgeone: return "globe"
                        case .keys: return "key"
                        }
                    },
                    palette: palette
                )

                if tab == .keys {
                    keyConfigSection
                } else {
                    dnsProviderSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("域名与 CDN"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if tab != .keys {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("+ 记录")) {
                        showAddRecordSheet = true
                    }
                    .disabled(session.activeZoneId.isEmpty && !session.isDemoMode)
                    .font(.system(size: 13, weight: .semibold))
                }
            }
        }
        .sheet(isPresented: $showAddRecordSheet) {
            CloudflareRecordSheet(session: session, palette: palette, isEdgeOne: isEdgeOneTab)
        }
        .sheet(item: $editingRecord) { rec in
            CloudflareRecordSheet(session: session, palette: palette, isEdgeOne: isEdgeOneTab, editingRecord: rec)
        }
        .onChange(of: tab) { _, newTab in
            // 切页瞬间立刻清理上一页残留状态与搜索词，避免旧服务商数据闪现
            searchText = ""
            if newTab != .keys {
                session.resetDomainCdnState()
            }
        }
        .task(id: tab) {
            await loadForCurrentTab()
        }
        .refreshable {
            await loadForCurrentTab()
        }
    }

    // MARK: - Cloudflare / EdgeOne 域名解析视图

    @ViewBuilder
    private var dnsProviderSection: some View {
        // 主域名卡片 + 可点击底部弹出切换域名 + 快捷操作按钮
        OciCard(palette: palette) {
            VStack(spacing: 11) {
                HStack(spacing: 10) {
                    Image(systemName: isEdgeOneTab ? "network" : "globe")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isEdgeOneTab ? palette.teal : palette.warning)
                        .frame(width: 38, height: 38)
                        .background(isEdgeOneTab ? palette.tealSoft : palette.warningSoft)
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        let loadingNow = isLoading || session.domainIsLoading
                        let headerTitle: String = {
                            if !session.activeZoneName.isEmpty { return session.activeZoneName }
                            if loadingNow { return "正在加载站点…" }
                            if session.domainErrorMessage != nil { return "\(tab.rawValue) 读取失败" }
                            return "暂无 \(tab.rawValue) 站点"
                        }()
                        Text(L(headerTitle))
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .foregroundStyle(session.domainErrorMessage != nil && session.activeZoneName.isEmpty ? palette.danger : palette.textPrimary)
                            .lineLimit(1)
                        Text(L(session.domainErrorMessage != nil && session.activeZoneName.isEmpty
                             ? "上游接口返回异常，请点击下方只读重试"
                             : "\(tab.rawValue) · \(session.dnsRecords.count) 条解析记录 · 共 \(session.dnsZones.count) 个站点"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if !session.dnsZones.isEmpty {
                        OciFilterSelectChip(
                            sheetTitle: "切换 \(tab.rawValue) 域名站点",
                            label: "切换域名",
                            selectedValue: session.activeZoneId,
                            options: session.dnsZones.map { z in
                                OciSelectOption(
                                    id: z.id,
                                    title: z.name,
                                    subtitle: "",
                                    systemImage: "globe",
                                    badge: z.status.uppercased()
                                )
                            },
                            palette: palette,
                            isActive: session.dnsZones.count > 1,
                            onSelect: { pickedId in
                                Task {
                                    isLoading = true
                                    await session.selectDnsZone(zoneId: pickedId, isEdgeOne: isEdgeOneTab)
                                    isLoading = false
                                }
                            }
                        )
                    } else if session.domainErrorMessage != nil {
                        Button(L("重试")) {
                            Task { await loadForCurrentTab() }
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(palette.accent)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    } else {
                        Button(L("去配置")) {
                            tab = .keys
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(palette.accentSoft)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        extractPublicIpList()
                    } label: {
                        Label(L("提取公网 IP 清单"), systemImage: "arrow.down.to.line")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        syncActiveZone()
                    } label: {
                        HStack(spacing: 5) {
                            if isSyncing {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.trianglehead.2.clockwise")
                            }
                            Text(L(isSyncing ? "同步中…" : "同步云端解析"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(isSyncing || session.activeZoneId.isEmpty)
                    .buttonStyle(.plain)
                }
            }
        }

        // 搜索过滤框
        if !session.dnsRecords.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.textTertiary)
                TextField(L("搜索域名记录 / IP 地址 / 类型..."), text: $searchText)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(palette.card)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.border, lineWidth: 1))
        }

        // DNS 解析记录列表
        OciSectionHeader(
            title: "\(tab.rawValue) DNS 解析记录",
            trailingText: isLoading ? "加载中…" : "\(filteredRecords.count) 条",
            palette: palette
        )

        if (isLoading || session.domainIsLoading) && session.dnsRecords.isEmpty {
            OciCard(palette: palette) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(L("正在拉取 \(tab.rawValue) 站点与 DNS 解析记录…"))
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }
        } else if let errMsg = session.domainErrorMessage, !session.isDemoMode {
            OciCard(palette: palette, borderColor: palette.dangerBorder) {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(palette.danger)
                    Text(L("\(tab.rawValue) 站点拉取失败"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    Text(L(errMsg))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.danger)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                    HStack(spacing: 10) {
                        Button(L("只读重试")) {
                            Task { await loadForCurrentTab() }
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(palette.accent)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)

                        Button(L("核对密钥配置")) {
                            tab = .keys
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(palette.tile)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            }
        } else if session.activeZoneId.isEmpty && !session.isDemoMode {
            OciCard(palette: palette) {
                VStack(spacing: 10) {
                    Image(systemName: "key.horizontal")
                        .font(.system(size: 26))
                        .foregroundStyle(palette.textTertiary)
                    Text(L("当前账号下暂无 \(tab.rawValue) 站点"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    Text(L("若尚未绑定服务商凭据，请前往「密钥配置」填入 API 凭据并启用 \(tab.rawValue)。"))
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                    Button(L("前往密钥配置")) {
                        tab = .keys
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(palette.accent)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            }
        } else if filteredRecords.isEmpty {
            OciCard(palette: palette) {
                Text(L(searchText.isEmpty ? "当前站点暂无 DNS 解析记录" : "未找到匹配的解析记录"))
                    .font(.system(size: 13))
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
            }
        } else {
            ForEach(filteredRecords) { rec in
                OciCard(palette: palette, padding: 13) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 7) {
                            Text(L(rec.recordType))
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.info)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(palette.infoSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            Text(L(rec.host))
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            StatusPill(
                                text: rec.proxied ? "代理加速" : "仅 DNS",
                                tone: rec.proxied ? .warning : .neutral,
                                palette: palette
                            )
                        }

                        HStack {
                            Text(L(rec.value))
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text(L("TTL \(rec.ttl)"))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(palette.textTertiary)
                        }

                        Divider().overlay(palette.border.opacity(0.7))

                        HStack {
                            let cleanTarget = rec.linkedTarget.trimmingCharacters(in: .whitespacesAndNewlines)
                            let targetText = (cleanTarget.isEmpty || cleanTarget.lowercased() == "null")
                                ? "\(tab.rawValue) DNS"
                                : cleanTarget
                            Label(L(targetText), systemImage: "server.rack")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                            Spacer()
                            Button(L("编辑")) {
                                editingRecord = rec
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            Button(L("复制")) {
                                UIPasteboard.general.string = rec.value
                                session.toast.show("已复制解析值：\(rec.value)")
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.leading, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - 密钥配置视图（对齐 Mac `KeyConfigView`）

    @ViewBuilder
    private var keyConfigSection: some View {
        // Cloudflare API 配置卡片
        OciSectionHeader(title: "Cloudflare API 密钥配置", systemImage: "cloud", trailingText: cfEnabled ? "已启用" : "未启用", palette: palette)
        OciCard(palette: palette) {
            VStack(alignment: .leading, spacing: 11) {
                Toggle(L("启用 Cloudflare DNS 集成"), isOn: $cfEnabled)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .tint(palette.accent)

                configField(title: "API Token", placeholder: "输入 Cloudflare API Token", text: $cfApiToken, secure: true)
                configField(title: "账号邮箱（可选）", placeholder: "admin@example.com", text: $cfEmail)
                configField(title: "默认 Zone ID（可选）", placeholder: "留空自动拉取全部站点", text: $cfZoneId)

                HStack(spacing: 9) {
                    Button {
                        testCloudflare()
                    } label: {
                        HStack(spacing: 5) {
                            if isTestingCf { ProgressView().controlSize(.small) }
                            Text(L(isTestingCf ? "测试中…" : "测试连接"))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(isTestingCf || isSavingCf)
                    .buttonStyle(.plain)

                    Button {
                        saveCloudflare()
                    } label: {
                        HStack(spacing: 5) {
                            if isSavingCf { ProgressView().tint(palette.onAccent).controlSize(.small) }
                            Text(L(isSavingCf ? "保存中…" : "保存配置"))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(isSavingCf || isTestingCf)
                    .buttonStyle(.plain)
                }
            }
        }

        // 腾讯云 EdgeOne API 配置卡片
        OciSectionHeader(title: "腾讯云 EdgeOne 密钥配置", systemImage: "globe", trailingText: eoEnabled ? "已启用" : "未启用", palette: palette)
        OciCard(palette: palette) {
            VStack(alignment: .leading, spacing: 11) {
                Toggle(L("启用腾讯云 EdgeOne 集成"), isOn: $eoEnabled)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .tint(palette.teal)

                configField(title: "SecretId", placeholder: "AKID...", text: $eoSecretId)
                configField(title: "SecretKey", placeholder: "输入腾讯云 SecretKey", text: $eoSecretKey, secure: true)
                configField(title: "地域 (Region)", placeholder: "ap-guangzhou", text: $eoRegion)

                HStack(spacing: 9) {
                    Button {
                        testEdgeOne()
                    } label: {
                        HStack(spacing: 5) {
                            if isTestingEo { ProgressView().controlSize(.small) }
                            Text(L(isTestingEo ? "测试中…" : "测试连接"))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(isTestingEo || isSavingEo)
                    .buttonStyle(.plain)

                    Button {
                        saveEdgeOne()
                    } label: {
                        HStack(spacing: 5) {
                            if isSavingEo { ProgressView().tint(palette.onAccent).controlSize(.small) }
                            Text(L(isSavingEo ? "保存中…" : "保存配置"))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(palette.teal)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(isSavingEo || isTestingEo)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 辅助组件与真实后端调用

    private func configField(title: String, placeholder: String, text: Binding<String>, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L(title))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
            Group {
                if secure {
                    SecureField(L(placeholder), text: text)
                } else {
                    TextField(L(placeholder), text: text)
                }
            }
            .font(.system(size: 13, design: .monospaced))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(10)
            .background(palette.recessed)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(palette.border, lineWidth: 1))
        }
    }

    private func loadForCurrentTab() async {
        isLoading = true
        defer { isLoading = false }
        if tab == .keys {
            await session.loadDomainProviderConfigs()
            let cfg = session.domainProviderConfig
            cfEnabled = cfg.cfEnabled
            cfApiToken = cfg.cfApiToken
            cfEmail = cfg.cfEmail
            cfZoneId = cfg.cfZoneId
            eoEnabled = cfg.eoEnabled
            eoSecretId = cfg.eoSecretId
            eoSecretKey = cfg.eoSecretKey
            eoRegion = cfg.eoRegion.isEmpty ? "ap-guangzhou" : cfg.eoRegion
        } else {
            searchText = ""
            await session.loadDomainCdnData(isEdgeOne: tab == .edgeone)
        }
    }

    private func extractPublicIpList() {
        var ips: [String] = []
        for rec in session.dnsRecords where rec.recordType == "A" || rec.recordType == "AAAA" {
            let v = rec.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty && !ips.contains(v) { ips.append(v) }
        }
        if ips.isEmpty {
            for inst in session.instances where !inst.publicIp.isEmpty {
                if !ips.contains(inst.publicIp) { ips.append(inst.publicIp) }
            }
        }
        guard !ips.isEmpty else {
            session.toast.show("当前无可提取的公网 IP", isError: true)
            return
        }
        UIPasteboard.general.string = ips.joined(separator: "\n")
        session.toast.show("已复制 \(ips.count) 个公网 IP 至剪贴板")
    }

    private func syncActiveZone() {
        guard !session.activeZoneId.isEmpty else { return }
        if session.isDemoMode {
            session.toast.show("演示模式：已完成站点解析同步")
            return
        }
        Task {
            isSyncing = true
            defer { isSyncing = false }
            let svc = DomainCdnBackendService(baseURL: session.serverURL, client: session.apiClient)
            do {
                let msg = isEdgeOneTab
                    ? try await svc.syncEdgeOneZone(zoneId: session.activeZoneId, domainName: session.activeZoneName)
                    : try await svc.syncCloudflareZone(zoneId: session.activeZoneId, domainName: session.activeZoneName)
                session.toast.show(msg)
                await session.loadDomainCdnData(isEdgeOne: isEdgeOneTab, preferredZoneId: session.activeZoneId)
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
            }
        }
    }

    private func saveCloudflare() {
        if session.isDemoMode {
            session.toast.show("演示模式：Cloudflare 密钥已保存")
            return
        }
        Task {
            isSavingCf = true
            defer { isSavingCf = false }
            let svc = DomainCdnBackendService(baseURL: session.serverURL, client: session.apiClient)
            do {
                let msg = try await svc.updateCloudflareConfig(
                    enabled: cfEnabled,
                    apiToken: cfApiToken.trimmingCharacters(in: .whitespacesAndNewlines),
                    email: cfEmail.trimmingCharacters(in: .whitespacesAndNewlines),
                    zoneId: cfZoneId.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                session.toast.show(msg)
                await session.loadDomainProviderConfigs()
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
            }
        }
    }

    private func testCloudflare() {
        if session.isDemoMode {
            session.toast.show("演示模式：Cloudflare API 连接正常")
            return
        }
        Task {
            isTestingCf = true
            defer { isTestingCf = false }
            let svc = DomainCdnBackendService(baseURL: session.serverURL, client: session.apiClient)
            do {
                let msg = try await svc.testCloudflareConfig(
                    enabled: cfEnabled,
                    apiToken: cfApiToken.trimmingCharacters(in: .whitespacesAndNewlines),
                    email: cfEmail.trimmingCharacters(in: .whitespacesAndNewlines),
                    zoneId: cfZoneId.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                session.toast.show(msg)
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
            }
        }
    }

    private func saveEdgeOne() {
        if session.isDemoMode {
            session.toast.show("演示模式：EdgeOne 密钥已保存")
            return
        }
        Task {
            isSavingEo = true
            defer { isSavingEo = false }
            let svc = DomainCdnBackendService(baseURL: session.serverURL, client: session.apiClient)
            do {
                let msg = try await svc.updateEdgeOneConfig(
                    enabled: eoEnabled,
                    secretId: eoSecretId.trimmingCharacters(in: .whitespacesAndNewlines),
                    secretKey: eoSecretKey.trimmingCharacters(in: .whitespacesAndNewlines),
                    region: eoRegion.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                session.toast.show(msg)
                await session.loadDomainProviderConfigs()
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
            }
        }
    }

    private func testEdgeOne() {
        if session.isDemoMode {
            session.toast.show("演示模式：EdgeOne API 连接正常")
            return
        }
        Task {
            isTestingEo = true
            defer { isTestingEo = false }
            let svc = DomainCdnBackendService(baseURL: session.serverURL, client: session.apiClient)
            do {
                let msg = try await svc.testEdgeOneConfig(
                    enabled: eoEnabled,
                    secretId: eoSecretId.trimmingCharacters(in: .whitespacesAndNewlines),
                    secretKey: eoSecretKey.trimmingCharacters(in: .whitespacesAndNewlines),
                    region: eoRegion.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                session.toast.show(msg)
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
            }
        }
    }
}
