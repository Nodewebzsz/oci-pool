import SwiftUI

/// 14 · 代理池与区域测速页（代理池节点防封隔离 + 45 区域健康测速 + 本机链路直测）
struct ProxyRegionsHubView: View {
    enum Tab: String, CaseIterable, Hashable {
        case proxy
        case regions
        case speed
    }

    let session: AppSession
    let palette: AppPalette

    @State private var tab: Tab

    init(session: AppSession, palette: AppPalette, initialTab: Tab = .proxy) {
        self.session = session
        self.palette = palette
        _tab = State(initialValue: initialTab)
    }
    @State private var showAddProxySheet: Bool = false
    @State private var editingProxyNode: ProxyNodeItem? = nil
    @State private var testingIds: Set<String> = []
    @State private var isTestingAll: Bool = false

    private func tabTitle(_ t: Tab) -> String {
        switch t {
        case .proxy:
            let online = session.proxyNodes.filter(\.isOnline).count
            return "代理池 (\(online)/\(session.proxyNodes.count))"
        case .regions:
            return "区域 (\(session.regionHealths.count))"
        case .speed:
            return "链路测试"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OciSegmentedControl(
                    items: Tab.allCases,
                    selection: $tab,
                    title: { tabTitle($0) },
                    icon: { t in
                        switch t {
                        case .proxy: return "shuffle"
                        case .regions: return "globe"
                        case .speed: return "wifi"
                        }
                    },
                    palette: palette
                )

                // 3 格统计卡（首屏加载态与真实数据分离，避免闪现红字 0/0 未配置）
                let isInitialProxyLoading = session.isInitialLoading(.proxyRegions) && session.proxyNodes.isEmpty && session.regionHealths.isEmpty
                let onlineProxies = session.proxyNodes.filter(\.isOnline).count
                let totalProxies = session.proxyNodes.count
                let boundTotal = session.proxyNodes.reduce(0) { $0 + $1.boundTenants }
                let validLatencies = session.proxyNodes.compactMap(\.latencyMs).filter { $0 > 0 }
                let avgLatency = validLatencies.isEmpty ? 0 : validLatencies.reduce(0, +) / validLatencies.count

                if tab == .proxy || tab == .speed {
                    if isInitialProxyLoading {
                        OciSkeletonKpiGrid(columns: 3, count: 3, palette: palette)
                    } else {
                        HStack(spacing: 9) {
                            statBox(
                                title: "可用节点",
                                value: "\(onlineProxies) / \(totalProxies)",
                                sub: totalProxies == 0 ? "未配置代理" : (onlineProxies == totalProxies ? "全部通畅" : "\(max(0, totalProxies - onlineProxies)) 个异常"),
                                tint: onlineProxies > 0 ? palette.onSuccessSoft : palette.danger
                            )
                            statBox(
                                title: "绑定租户",
                                value: boundTotal > 0 ? "\(boundTotal) 个" : "全局共享",
                                sub: boundTotal > 0 ? "专属隔离池" : "代理池共享",
                                tint: palette.textPrimary
                            )
                            statBox(
                                title: "平均出口延迟",
                                value: avgLatency > 0 ? "\(avgLatency)ms" : (onlineProxies > 0 ? "通畅" : "—"),
                                sub: "实时测活",
                                tint: palette.teal
                            )
                        }
                    }
                }

                if tab == .proxy {
                    // 代理出口节点列表
                    OciSectionHeader(title: "代理出口节点", trailingText: "+ 添加代理", trailingAction: {
                        showAddProxySheet = true
                    }, palette: palette)

                    if isInitialProxyLoading {
                        OciSkeletonCardList(count: 2, lineCount: 2, palette: palette)
                    } else if session.proxyNodes.isEmpty {
                        OciEmptyStateCard(
                            systemImage: "network.slash",
                            title: "尚未配置代理出口节点",
                            subtitle: "支持 HTTP / SOCKS5 代理池隔离绑定多租户，提升跨区 API 稳定性。",
                            actionTitle: "添加代理节点",
                            actionSystemImage: "plus",
                            palette: palette
                        ) {
                            showAddProxySheet = true
                        }
                    } else {
                        ForEach(session.proxyNodes) { node in
                            proxyCard(node)
                        }
                    }
                }

                if tab == .speed {
                    OciSectionHeader(title: "出口链路实时诊断", systemImage: "wifi", trailingText: isTestingAll ? "测活中…" : "一键全测", trailingAction: {
                        runTestAll()
                    }, palette: palette)

                    if isInitialProxyLoading {
                        OciSkeletonCardList(count: 2, lineCount: 2, palette: palette)
                    } else if session.proxyNodes.isEmpty {
                        OciEmptyStateCard(
                            systemImage: "wifi.slash",
                            title: "暂无可测活的代理节点",
                            subtitle: "请先在「代理池」添加代理节点后再发起出口链路批量测活。",
                            actionTitle: "添加代理节点",
                            actionSystemImage: "plus",
                            palette: palette
                        ) {
                            showAddProxySheet = true
                        }
                    } else {
                        ForEach(session.proxyNodes) { node in
                            proxyCard(node)
                        }
                    }
                }

                if tab == .regions {
                    // 热门区域健康与放货热度
                    let openRegionCount = session.regionHealths.filter(\.hasStockToday).count
                    OciSectionHeader(title: "热门区域健康与放货热度", systemImage: "globe", trailingText: isInitialProxyLoading ? "加载中…" : "今日放货 \(openRegionCount) 区", palette: palette)
                    if isInitialProxyLoading {
                        OciSkeletonQuotaRows(count: 5, headerHint: "正在拉取区域健康与放货热度…", palette: palette)
                    } else if session.regionHealths.isEmpty {
                        OciEmptyStateCard(
                            systemImage: "globe",
                            title: "暂无区域健康与放货数据",
                            subtitle: "下拉刷新可重新从服务端同步各区域延迟与今日放货热度。",
                            palette: palette
                        )
                    } else {
                        OciCard(palette: palette, padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(session.regionHealths.enumerated()), id: \.element.id) { idx, reg in
                                    HStack(spacing: 10) {
                                        Text(L(reg.flag))
                                            .font(.system(size: 18))
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 5) {
                                                Text(L(reg.name))
                                                    .font(.system(size: 13.5, weight: .bold))
                                                    .foregroundStyle(palette.textPrimary)
                                                Text(L(reg.code))
                                                    .font(.system(size: 11.5, design: .monospaced))
                                                    .foregroundStyle(palette.textSecondary)
                                            }
                                            HStack(spacing: 5) {
                                                Text(L(reg.area))
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(palette.textTertiary)
                                                if reg.hasStockToday {
                                                    StatusPill(text: "今日有放货", tone: .success, palette: palette)
                                                }
                                            }
                                        }
                                        Spacer()
                                        OciProgressBar(
                                            ratio: max(0.25, 1.0 - Double(reg.latencyMs) / 220.0),
                                            tint: reg.latencyMs < 60 ? palette.success : palette.warning,
                                            track: palette.tile,
                                            height: 5
                                        )
                                        .frame(width: 66)
                                        Text(L("\(reg.latencyMs)ms"))
                                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                                            .foregroundStyle(reg.latencyMs < 60 ? palette.onSuccessSoft : palette.warning)
                                            .frame(width: 44, alignment: .trailing)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                    if idx < session.regionHealths.count - 1 {
                                        Divider().overlay(palette.border)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("代理池与区域测速"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L(isTestingAll ? "测活中…" : "全测")) {
                    runTestAll()
                }
                .disabled(isTestingAll)
                .font(.system(size: 13, weight: .semibold))
            }
        }
        .task {
            await session.loadProxyRegionsData()
        }
        .refreshable {
            await session.loadProxyRegionsData()
        }
        .sheet(isPresented: $showAddProxySheet) {
            ProxyEditorSheet(session: session, palette: palette)
        }
        .sheet(item: $editingProxyNode) { node in
            ProxyEditorSheet(session: session, palette: palette, editingNode: node)
        }
    }

    private func runTestAll() {
        guard !isTestingAll else { return }
        if session.isDemoMode {
            session.toast.show("已发起全部代理节点连通性测活")
            return
        }
        Task {
            isTestingAll = true
            defer { isTestingAll = false }
            let svc = ProxyRegionsBackendService(baseURL: session.serverURL, client: session.apiClient)
            do {
                let msg = try await svc.testAllProxies()
                session.toast.show(msg)
                await session.loadProxyRegionsData()
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
            }
        }
    }

    private func statusBadge(for node: ProxyNodeItem) -> (text: String, tone: PillTone) {
        if testingIds.contains(node.id) || isTestingAll {
            return ("检测中…", .warning)
        }
        if !node.isOnline || !node.lastCheckError.isEmpty {
            return ("异常", .danger)
        }
        if let ms = node.latencyMs {
            return ("\(ms)ms", .success)
        }
        if !node.lastCheckedAt.isEmpty {
            return ("通畅", .success)
        }
        return ("可用", .teal)
    }

    private func proxyCard(_ node: ProxyNodeItem) -> some View {
        let badge = statusBadge(for: node)
        let isProbing = testingIds.contains(node.id) || isTestingAll
        return OciCard(palette: palette, padding: 13) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(isProbing ? palette.warning : (node.isOnline ? palette.success : palette.danger))
                        .frame(width: 7, height: 7)
                    Text(L(node.name))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    if !node.location.isEmpty {
                        Text(L(node.location))
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    StatusPill(
                        text: badge.text,
                        tone: badge.tone,
                        palette: palette,
                        mono: true
                    )
                }

                HStack(spacing: 7) {
                    Text(L(node.protocolType))
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    if !node.endpoint.isEmpty {
                        Text(L(node.endpoint))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(L(node.tenantLabel.isEmpty ? "\(node.boundTenants) 租户" : node.tenantLabel))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }

                if !node.lastExitIp.isEmpty || !node.lastCheckedAt.isEmpty {
                    HStack(spacing: 10) {
                        if !node.lastExitIp.isEmpty {
                            Label(L("出口 \(node.lastExitIp)"), systemImage: "network")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(palette.teal)
                                .lineLimit(1)
                        }
                        Spacer()
                        if !node.lastCheckedAt.isEmpty {
                            Text(L("检测于 \(node.lastCheckedAt)"))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(palette.textTertiary)
                                .lineLimit(1)
                        }
                    }
                }

                if !node.lastCheckError.isEmpty {
                    Text(L(node.lastCheckError))
                        .font(.system(size: 11))
                        .foregroundStyle(palette.danger)
                        .lineLimit(2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.dangerSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }

                HStack {
                    StatusPill(text: node.modeLabel, tone: node.modeLabel == "强制代理" ? .teal : .neutral, palette: palette)
                    Spacer()
                    Button {
                        if session.isDemoMode {
                            session.toast.show("正在测活代理节点 \(node.id)...")
                        } else if let pid = Int64(node.id) {
                            Task {
                                testingIds.insert(node.id)
                                defer { testingIds.remove(node.id) }
                                let svc = ProxyRegionsBackendService(baseURL: session.serverURL, client: session.apiClient)
                                do {
                                    let msg = try await svc.testProxy(id: pid)
                                    session.toast.show(msg)
                                    await session.loadProxyRegionsData()
                                } catch {
                                    session.toast.show(error.localizedDescription, isError: true)
                                }
                            }
                        }
                    } label: {
                        Label(L(isProbing ? "测活中" : "测活"), systemImage: "waveform.path.ecg")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .disabled(isProbing)
                    .buttonStyle(.plain)

                    Button(L("编辑")) {
                        editingProxyNode = node
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.tile)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }
        }
    }

    private func statBox(title: String, value: String, sub: String, tint: Color) -> some View {
        OciCard(palette: palette, padding: 11) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L(title))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                Text(L(value))
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
                Text(L(sub))
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
            }
        }
    }
}
