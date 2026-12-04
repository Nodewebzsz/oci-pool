import SwiftUI

/// 15 · 网络与 VPS 探针页（真实 `/api/network-quality/overview` + 真实 `/api/system/ipSettingsConfigs` 三网探测节点 + 纳管实例）
struct NetworkVpsHubView: View {
    enum Tab: String, CaseIterable, Hashable {
        case probe = "网络探针"
        case ipQuality = "IP 检测配置"
        case vps = "VPS 列表"
    }

    let session: AppSession
    let palette: AppPalette

    @State private var tab: Tab

    init(session: AppSession, palette: AppPalette, initialTab: Tab = .probe) {
        self.session = session
        self.palette = palette
        _tab = State(initialValue: initialTab)
    }
    @State private var ipConfig = NetworkVpsBackendService.IpQualityConfigSnapshot()
    @State private var isLoadingIpConfig: Bool = false
    @State private var isSavingIpCheck: Bool = false
    @State private var editingCarrierNode: NetworkVpsBackendService.CarrierVpsConfig? = nil

    // IP 纯净度数据源与 API Key 配置状态
    @State private var repProviderMode: String = "auto"
    @State private var selectedRepKeyTab: RepKeyTab = .ipapiIs
    @State private var repIpapiIsKey: String = ""
    @State private var repClearIpapiIsKey: Bool = false
    @State private var repAbuseIpDbKey: String = ""
    @State private var repClearAbuseIpDbKey: Bool = false
    @State private var repIpqsKey: String = ""
    @State private var repClearIpqsKey: Bool = false
    @State private var repProxyCheckKey: String = ""
    @State private var repClearProxyCheckKey: Bool = false
    @State private var showRepKeyPlain: Bool = false
    @State private var isSavingIpReputation: Bool = false

    private enum RepKeyTab: String, CaseIterable, Identifiable {
        case ipapiIs = "ipapi_is"
        case abuseIpDb = "abuseipdb"
        case ipqs = "ipqs"
        case proxyCheck = "proxycheck"

        var id: String { rawValue }

        var name: String {
            switch self {
            case .ipapiIs: return "ipapi.is"
            case .abuseIpDb: return "AbuseIPDB"
            case .ipqs: return "IPQualityScore"
            case .proxyCheck: return "proxycheck.io"
            }
        }

        var role: String {
            switch self {
            case .ipapiIs: return "推荐主数据源"
            case .abuseIpDb: return "权威滥用分叠加"
            case .ipqs: return "欺诈与代理叠加"
            case .proxyCheck: return "备用风险源提额"
            }
        }

        var quota: String {
            switch self {
            case .ipapiIs: return "免费 1,000 次/天"
            case .abuseIpDb: return "免费 1,000 次/天"
            case .ipqs: return "免费套餐（月额度）"
            case .proxyCheck: return "免 Key 100/天 · 免费 Key 1,000/天"
            }
        }

        var summary: String {
            switch self {
            case .ipapiIs: return "配置后解锁完整风险指标（机房/代理/VPN/Tor/滥用分）以及「原生 / 广播 IP」精准识别。"
            case .abuseIpDb: return "叠加社区权威滥用举报置信度（0~100），取最高风险值并参与综合扣分。"
            case .ipqs: return "叠加权威欺诈分（fraud_score）与 Proxy / VPN / Tor 识别，适合高精度风控。"
            case .proxyCheck: return "选择 proxycheck.io 或作为备用风险源时，填免费 Key 可将日额度提升至 1,000 次。"
            }
        }

        var guide: String {
            switch self {
            case .ipapiIs: return "注册登录后在 Dashboard 复制 API Key。"
            case .abuseIpDb: return "登录后进入 Account → API → Create Key 创建。"
            case .ipqs: return "登录后在 Proxy Detection API 页面复制 Private Key。"
            case .proxyCheck: return "登录 Dashboard 即可查看默认 API Key。"
            }
        }

        var signupURL: URL {
            switch self {
            case .ipapiIs: return URL(string: "https://ipapi.is/app/signup")!
            case .abuseIpDb: return URL(string: "https://www.abuseipdb.com/register")!
            case .ipqs: return URL(string: "https://www.ipqualityscore.com/create-account")!
            case .proxyCheck: return URL(string: "https://proxycheck.io/dashboard/")!
            }
        }

        var signupLabel: String {
            switch self {
            case .ipapiIs: return "前往 ipapi.is 注册获取 Key"
            case .abuseIpDb: return "前往 AbuseIPDB 创建 Key"
            case .ipqs: return "前往 IPQualityScore 获取 Key"
            case .proxyCheck: return "前往 proxycheck.io 获取 Key"
            }
        }
    }

    private struct RepProviderOption: Identifiable {
        let id: String
        let label: String
        let desc: String
    }

    private static let repProviderOptions: [RepProviderOption] = [
        .init(id: "auto", label: "智能模式（推荐）", desc: "已配 ipapi.is Key 优先完整版（含原生/广播）；未配 Key 自动用免 Key 的 ipquery.io → proxycheck.io 获取真实风险分。"),
        .init(id: "ipapi_is", label: "ipapi.is 优先", desc: "优先请求 ipapi.is；填写免费 Key（1,000 次/天）可获完整风险与原生/广播判定。"),
        .init(id: "ipquery", label: "ipquery.io（免 Key）", desc: "无需 Key，直接返回 datacenter / proxy / vpn / tor 与 risk_score，零配置可用。"),
        .init(id: "proxycheck", label: "proxycheck.io", desc: "专注代理/VPN 与高风险检测（免 Key 100 次/天，配 Key 1,000 次/天）。")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OciSegmentedControl(
                    items: Tab.allCases,
                    selection: $tab,
                    title: { $0.rawValue },
                    palette: palette
                )

                switch tab {
                case .probe:
                    probeSection
                case .ipQuality:
                    ipQualitySection
                case .vps:
                    vpsSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("网络与 VPS 探针"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("立即探活")) {
                    if session.isDemoMode {
                        session.toast.show("演示模式：已触发全量 VPS 探活检测")
                    } else {
                        Task {
                            let svc = NetworkVpsBackendService(baseURL: session.serverURL, client: session.apiClient)
                            do {
                                let msg = try await svc.triggerManualPing()
                                session.toast.show(msg)
                                await session.loadNetworkVpsData()
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    }
                }
                .font(.system(size: 13, weight: .semibold))
            }
        }
        .sheet(item: $editingCarrierNode) { node in
            CarrierVpsEditorSheet(session: session, palette: palette, initialNode: node) {
                await loadIpQualityConfig()
            }
        }
        .task {
            async let p: () = session.loadNetworkVpsData()
            async let q: () = loadIpQualityConfig()
            _ = await (p, q)
        }
        .refreshable {
            async let p: () = session.loadNetworkVpsData()
            async let q: () = loadIpQualityConfig()
            _ = await (p, q)
        }
    }

    @ViewBuilder
    private var probeSection: some View {
        let isInitialProbeLoading = session.isInitialLoading(.networkVps) && session.networkProbes.isEmpty
        let probeCount = session.networkProbes.count
        let validRtts = session.networkProbes.map(\.latencyMs).filter { $0 > 0 }
        let avgRtt = validRtts.isEmpty ? 0 : validRtts.reduce(0, +) / validRtts.count
        if isInitialProbeLoading {
            OciSkeletonKpiGrid(columns: 3, count: 3, palette: palette)
        } else {
            HStack(spacing: 9) {
                metricCard(title: "在线探针", value: "\(probeCount)", sub: "60s 周期采样", tint: palette.onSuccessSoft)
                metricCard(title: "平均往返", value: avgRtt > 0 ? "\(avgRtt)ms" : "—", sub: "实时探针", tint: palette.teal)
                metricCard(title: "已纳管实例", value: "\(session.instances.count) 台", sub: "跨区资源池", tint: palette.textPrimary)
            }
        }

        OciSectionHeader(title: "实时探针链路 (ICMP / TCP / HTTP)", trailingText: isInitialProbeLoading ? "加载中…" : "\(probeCount) 条", palette: palette)
        if isInitialProbeLoading {
            OciSkeletonCardList(count: 2, lineCount: 3, palette: palette)
        } else if session.networkProbes.isEmpty {
            OciEmptyStateCard(
                systemImage: "antenna.radiowaves.left.and.right.slash",
                title: "暂无在线网络质量探针",
                subtitle: "请点击右上角「立即探活」或在服务端添加探测任务。",
                palette: palette
            )
        } else {
            ForEach(session.networkProbes) { probe in
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Circle().fill(probe.latencyMs > 0 ? palette.success : palette.textTertiary).frame(width: 7, height: 7)
                            Text(L(probe.instanceName))
                                .font(.system(size: 14.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            StatusPill(
                                text: probe.latencyMs > 0 ? "\(probe.latencyMs)ms" : probe.protocols,
                                tone: probe.latencyMs > 0 ? .success : .neutral,
                                palette: palette,
                                mono: true
                            )
                        }
                        HStack {
                            Text(L("\(probe.ip) · \(probe.protocols)"))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                            Spacer()
                            Text(L("\(probe.packetLossText) · \(probe.jitterText)"))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .font(.system(size: 11.5, design: .monospaced))

                        if probe.latencyMs > 0 {
                            OciRecessedBox(palette: palette, padding: 8) {
                                SmoothAreaChartView(
                                    values: probe.trend,
                                    lineColor: palette.teal,
                                    gridColor: palette.borderStrong,
                                    height: 46
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var ipQualitySection: some View {
        ipReputationConfigSection

        OciSectionHeader(
            title: "IP 自动巡检策略",
            systemImage: "checkmark.shield",
            trailingText: ipConfig.ipCheckEnabled ? "每 \(ipConfig.checkIntervalHours)h" : "未开启",
            palette: palette
        )

        OciCard(palette: palette) {
            VStack(alignment: .leading, spacing: 11) {
                Toggle(L("开启定时 IP 被墙/可达性巡检"), isOn: $ipConfig.ipCheckEnabled)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .tint(palette.accent)

                Stepper(L("巡检周期：每 \(ipConfig.checkIntervalHours) 小时"), value: $ipConfig.checkIntervalHours, in: 1...24)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)

                OciPrimaryButton(title: "保存巡检策略", isLoading: isSavingIpCheck, palette: palette) {
                    Task {
                        isSavingIpCheck = true
                        defer { isSavingIpCheck = false }
                        if session.isDemoMode {
                            session.toast.show("演示模式：IP 巡检策略已保存")
                            return
                        }
                        let svc = NetworkVpsBackendService(baseURL: session.serverURL, client: session.apiClient)
                        do {
                            let msg = try await svc.updateIpCheckConfig(
                                enabled: ipConfig.ipCheckEnabled,
                                checkInterval: ipConfig.checkIntervalHours
                            )
                            session.toast.show(msg)
                        } catch {
                            session.toast.show(error.localizedDescription, isError: true)
                        }
                    }
                }
            }
        }

        OciSectionHeader(title: "三网 SSH 探测节点（真实配置）", systemImage: "antenna.radiowaves.left.and.right", palette: palette)
        if isLoadingIpConfig && !ipConfig.loaded {
            OciCard(palette: palette) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("正在拉取三网探测节点配置…"))
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            }
        } else {
            OciCard(palette: palette, padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(ipConfig.nodes.enumerated()), id: \.element.id) { idx, node in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(L(node.title))
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                    StatusPill(
                                        text: node.enabled ? "已启用" : "未启用",
                                        tone: node.enabled ? .success : .neutral,
                                        palette: palette
                                    )
                                }
                                Text(L(node.serverIp.isEmpty ? "尚未配置探测 VPS 地址" : "\(node.username)@\(node.serverIp):\(node.sshPort)"))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button(L("配置 ›")) {
                                editingCarrierNode = node
                            }
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        if idx < ipConfig.nodes.count - 1 {
                            Divider().overlay(palette.border)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var vpsSection: some View {
        OciSectionHeader(title: "已纳管实例与公网节点", systemImage: "cube", trailingText: "\(session.instances.count) 台", palette: palette)
        if session.instances.isEmpty {
            OciCard(palette: palette) {
                Text(L("暂无已纳管实例"))
                    .font(.system(size: 13))
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
            }
        } else {
            ForEach(session.instances) { inst in
                let ipLabel = inst.publicIp.isEmpty ? "无公网 IP" : inst.publicIp
                OciCard(palette: palette, padding: 13) {
                    HStack(spacing: 10) {
                        Text(L(inst.regionFlag))
                            .font(.system(size: 18))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L(inst.displayName))
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Text(L("\(ipLabel) · \(inst.regionCode)"))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        StatusPill(text: inst.isRunning ? "运行中" : "已停止", tone: inst.isRunning ? .success : .neutral, palette: palette)
                    }
                }
                .onTapGesture {
                    session.navigationPath.append(.instanceDetail(inst))
                }
            }
        }
    }

    private func loadIpQualityConfig() async {
        if session.isDemoMode {
            ipConfig = NetworkVpsBackendService.IpQualityConfigSnapshot(
                ipCheckEnabled: true,
                checkIntervalHours: 2,
                ipReputation: .init(preferredProvider: "auto", ipapiIsConfigured: true, ipapiIsMasked: "demo****9a1f", ipapiIsSource: "db"),
                nodes: [
                    .init(type: "telecom", title: "电信 VPS", subtitle: "China Telecom", enabled: true, serverIp: "180.101.49.11"),
                    .init(type: "unicom", title: "联通 VPS", subtitle: "China Unicom", enabled: true, serverIp: "123.125.114.144"),
                    .init(type: "mobile", title: "移动 VPS", subtitle: "China Mobile", enabled: false, serverIp: "")
                ],
                loaded: true
            )
            repProviderMode = ipConfig.ipReputation.preferredProvider
            return
        }
        isLoadingIpConfig = true
        defer { isLoadingIpConfig = false }
        let svc = NetworkVpsBackendService(baseURL: session.serverURL, client: session.apiClient)
        if let snap = try? await svc.fetchIpQualityConfigs() {
            ipConfig = snap
            repProviderMode = snap.ipReputation.preferredProvider
        } else {
            ipConfig.loaded = true
        }
    }

    @ViewBuilder
    private var ipReputationConfigSection: some View {
        let rep = ipConfig.ipReputation
        let activeTab = selectedRepKeyTab
        let meta = repMeta(for: activeTab)
        let activeModeDesc = Self.repProviderOptions.first(where: { $0.id == repProviderMode })?.desc ?? ""

        OciSectionHeader(
            title: "IP 纯净度数据源与 API Key",
            systemImage: "key.fill",
            trailingText: rep.configuredCount > 0 ? "已配 \(rep.configuredCount) 项 Key" : "免 Key 智能",
            palette: palette
        )

        OciCard(palette: palette) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("1. 优先主数据源策略"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(Self.repProviderOptions) { opt in
                        let selected = repProviderMode == opt.id
                        Button {
                            repProviderMode = opt.id
                            if opt.id == "ipapi_is" { selectedRepKeyTab = .ipapiIs }
                            if opt.id == "proxycheck" { selectedRepKeyTab = .proxyCheck }
                        } label: {
                            Text(L(opt.label))
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? palette.accent : palette.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(selected ? palette.accentSoft : palette.tile)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(selected ? palette.accent : palette.border, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text(L(activeModeDesc))
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider().overlay(palette.border)

                Text(L("2. 切换服务配置 API Key（附官方获取入口）"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(RepKeyTab.allCases) { item in
                            let selected = selectedRepKeyTab == item
                            let itemMeta = repMeta(for: item)
                            Button {
                                selectedRepKeyTab = item
                                showRepKeyPlain = false
                            } label: {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(selected ? palette.onAccent : (itemMeta.configured ? palette.success : palette.textTertiary))
                                        .frame(width: 6, height: 6)
                                    Text(L(item.name))
                                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                }
                                .foregroundStyle(selected ? palette.onAccent : palette.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(selected ? palette.accent : palette.tile)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(selected ? palette.accent : palette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                OciRecessedBox(palette: palette, padding: 11) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Text(L(activeTab.name))
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            StatusPill(text: activeTab.role, tone: .neutral, palette: palette)
                            Spacer()
                            StatusPill(
                                text: repSourceText(meta.source, masked: meta.masked),
                                tone: meta.configured ? .success : .neutral,
                                palette: palette,
                                mono: !meta.masked.isEmpty
                            )
                        }

                        Text(L(activeTab.summary))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(L("额度：\(activeTab.quota) · \(activeTab.guide)"))
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)

                        Link(destination: activeTab.signupURL) {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.up.right.square")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(L(activeTab.signupLabel))
                                    .font(.system(size: 12, weight: .semibold))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.accent.opacity(0.6), lineWidth: 1))
                        }

                        let inputBind = repInputBinding(for: activeTab)
                        let clearBind = repClearBinding(for: activeTab)
                        let placeholder = clearBind.wrappedValue
                            ? "保存后将清空面板中已保存的密钥"
                            : (meta.configured ? "已配置（\(meta.masked)），留空保持不变" : "粘贴 \(activeTab.name) API Key")

                        HStack(spacing: 8) {
                            Group {
                                if showRepKeyPlain {
                                    TextField(L(placeholder), text: inputBind)
                                } else {
                                    SecureField(L(placeholder), text: inputBind)
                                }
                            }
                            .font(.system(size: 12.5, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .disabled(clearBind.wrappedValue)

                            Button {
                                showRepKeyPlain.toggle()
                            } label: {
                                Image(systemName: showRepKeyPlain ? "eye.slash" : "eye")
                                    .font(.system(size: 13))
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.border, lineWidth: 1))
                        .opacity(clearBind.wrappedValue ? 0.55 : 1)

                        if meta.source == "db" {
                            Toggle(L("清空面板中已保存的 \(activeTab.name) Key"), isOn: Binding(
                                get: { clearBind.wrappedValue },
                                set: { checked in
                                    clearBind.wrappedValue = checked
                                    if checked { inputBind.wrappedValue = "" }
                                }
                            ))
                            .font(.system(size: 12))
                            .foregroundStyle(clearBind.wrappedValue ? palette.danger : palette.textSecondary)
                            .tint(palette.danger)
                        }
                    }
                }

                OciPrimaryButton(title: "保存数据源与 Key 配置", isLoading: isSavingIpReputation, palette: palette) {
                    Task { await saveIpReputationConfig() }
                }
            }
        }
    }

    private func repMeta(for tab: RepKeyTab) -> (configured: Bool, masked: String, source: String) {
        let r = ipConfig.ipReputation
        switch tab {
        case .ipapiIs: return (r.ipapiIsConfigured, r.ipapiIsMasked, r.ipapiIsSource)
        case .abuseIpDb: return (r.abuseIpDbConfigured, r.abuseIpDbMasked, r.abuseIpDbSource)
        case .ipqs: return (r.ipqsConfigured, r.ipqsMasked, r.ipqsSource)
        case .proxyCheck: return (r.proxyCheckConfigured, r.proxyCheckMasked, r.proxyCheckSource)
        }
    }

    private func repInputBinding(for tab: RepKeyTab) -> Binding<String> {
        switch tab {
        case .ipapiIs: return $repIpapiIsKey
        case .abuseIpDb: return $repAbuseIpDbKey
        case .ipqs: return $repIpqsKey
        case .proxyCheck: return $repProxyCheckKey
        }
    }

    private func repClearBinding(for tab: RepKeyTab) -> Binding<Bool> {
        switch tab {
        case .ipapiIs: return $repClearIpapiIsKey
        case .abuseIpDb: return $repClearAbuseIpDbKey
        case .ipqs: return $repClearIpqsKey
        case .proxyCheck: return $repClearProxyCheckKey
        }
    }

    private func repSourceText(_ src: String, masked: String) -> String {
        switch src {
        case "db": return masked.isEmpty ? "面板已配" : masked
        case "env": return masked.isEmpty ? "环境变量" : "ENV · \(masked)"
        default: return "未配置"
        }
    }

    private func saveIpReputationConfig() async {
        isSavingIpReputation = true
        defer { isSavingIpReputation = false }
        if session.isDemoMode {
            ipConfig.ipReputation.preferredProvider = repProviderMode
            session.toast.show("演示模式：IP 纯净度数据源配置已保存")
            return
        }
        let svc = NetworkVpsBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let res = try await svc.updateIpReputationConfig(
                preferredProvider: repProviderMode,
                ipapiIsKey: repIpapiIsKey,
                clearIpapiIsKey: repClearIpapiIsKey,
                abuseIpDbKey: repAbuseIpDbKey,
                clearAbuseIpDbKey: repClearAbuseIpDbKey,
                ipqsKey: repIpqsKey,
                clearIpqsKey: repClearIpqsKey,
                proxyCheckKey: repProxyCheckKey,
                clearProxyCheckKey: repClearProxyCheckKey
            )
            if let next = res.config {
                ipConfig.ipReputation = next
                repProviderMode = next.preferredProvider
            } else {
                await loadIpQualityConfig()
            }
            repIpapiIsKey = ""
            repClearIpapiIsKey = false
            repAbuseIpDbKey = ""
            repClearAbuseIpDbKey = false
            repIpqsKey = ""
            repClearIpqsKey = false
            repProxyCheckKey = ""
            repClearProxyCheckKey = false
            session.toast.show(res.message)
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func metricCard(title: String, value: String, sub: String, tint: Color) -> some View {
        OciCard(palette: palette, padding: 11) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L(title))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
                Text(L(value))
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
                Text(L(sub))
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.textTertiary)
            }
        }
    }
}
