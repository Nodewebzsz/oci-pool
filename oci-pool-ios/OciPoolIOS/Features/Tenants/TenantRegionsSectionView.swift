import SwiftUI

/// 22 · 租户区域与订阅管理子模块（对齐原型 22：3 格订阅摘要、已订阅区域卡片、可订阅区域搜索多选与一键订阅）
struct TenantRegionsSectionView: View {
    private enum AvailableRegionState {
        case loading, loaded, failed
    }

    let tenant: TenantItem
    let session: AppSession
    let palette: AppPalette
    let onQuickBoot: (TenantItem, String) -> Void

    @State private var subscribedRegions: [TenantRegionRecord] = []
    @State private var unsubscribedRegions: [UnsubscribedRegionRecord] = []
    @State private var availableRegionState: AvailableRegionState = .loading
    @State private var summary = TenantRegionSummaryModel()
    @State private var searchText: String = ""
    /// 存储后端要求的 regionKey（如 "SIN"、"NRT"），提交至 /tenants/subscribe-regions 的 regionKeys
    @State private var selectedRegionKeys: Set<String> = []
    @State private var isLoading: Bool = false
    @State private var isSubscribing: Bool = false
    @FocusState private var isSearchFocused: Bool

    private var isLoadingEmptyRegionList: Bool {
        !session.isDemoMode && availableRegionState == .loading && unsubscribedRegions.isEmpty
    }

    /// 结合全局实例与任务实时计算指定区域的准确实例数与活跃抢机数，兼容后端中文区名与规范区域代码
    private func realCounts(for region: TenantRegionRecord) -> (instances: Int, tasks: Int) {
        let targetCode = InstanceItem.canonicalRegionCode(from: region.regionCode)
        let matchedInstances = session.instances.filter { inst in
            let instCode = InstanceItem.canonicalRegionCode(from: inst.regionCode)
            return inst.tenantId == region.id
                || ((inst.tenantId == tenant.id || inst.tenantName == tenant.name) && instCode.caseInsensitiveCompare(targetCode) == .orderedSame)
        }.count
        let matchedTasks = session.bootTasks.filter { task in
            let taskCode = InstanceItem.canonicalRegionCode(from: task.regionCode)
            return task.isRunning && (
                task.tenantId == region.id
                || (task.tenantName == tenant.name && taskCode.caseInsensitiveCompare(targetCode) == .orderedSame)
            )
        }.count
        return (max(region.instanceCount, matchedInstances), max(region.activeTaskCount, matchedTasks))
    }

    /// 构造绑定该区域真实子租户 ID 的 TenantItem，确保跨区域极速开机提交准确 tenantId
    private func regionTenantTarget(for region: TenantRegionRecord) -> TenantItem {
        var copy = tenant
        if region.id > 0 {
            copy.id = region.id
        }
        copy.regionCode = region.regionCode
        copy.regionFlag = region.regionFlag
        return copy
    }

    private var filteredUnsubscribed: [UnsubscribedRegionRecord] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return unsubscribedRegions }
        return unsubscribedRegions.filter { r in
            r.regionCode.lowercased().contains(q)
            || r.regionName.lowercased().contains(q)
            || r.regionKey.lowercased().contains(q)
            || r.areaLabel.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 13) {
            // 1. 区域订阅 3 格摘要
            OciCard(palette: palette) {
                VStack(spacing: 11) {
                    HStack {
                        Label(L("区域订阅概览 (Region Subscriptions)"), systemImage: "globe.asia.australia")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Button {
                            Task { await loadData(forceRefresh: true) }
                        } label: {
                            HStack(spacing: 3) {
                                if isLoading {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 11))
                                    Text(L("同步"))
                                }
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        }
                        .disabled(isLoading)
                        .buttonStyle(.plain)
                    }

                    let subCount = max(summary.subscribedRegions, subscribedRegions.count)
                    let unsubCount = max(summary.unsubscribedRegions, unsubscribedRegions.count)
                    let totalCount = max(summary.totalRegions, subCount + unsubCount)

                    HStack(spacing: 8) {
                        regionStatBox(title: "已订阅区域", value: "\(subCount)", sub: "主区 \(tenant.regionCode)", tint: palette.onSuccessSoft)
                        regionStatBox(title: "可订阅扩展", value: "\(unsubCount)", sub: "支持多选开启", tint: palette.teal)
                        regionStatBox(title: "全球总区域", value: "\(totalCount)", sub: "OCI 商用区", tint: palette.accent)
                    }
                }
            }

            // 2. 已订阅区域卡片列表
            OciSectionHeader(
                title: "已订阅区域 (\(subscribedRegions.count))",
                trailingText: isLoading ? "加载中…" : "支持区域直达开机",
                palette: palette
            )

            if !session.isDemoMode && (isLoading || isLoadingEmptyRegionList) && subscribedRegions.isEmpty {
                OciSkeletonQuotaRows(count: 3, headerHint: "正在拉取租户已订阅区域数据…", palette: palette)
            } else if subscribedRegions.isEmpty {
                OciCard(palette: palette) {
                    Text(L("暂未拉取到已订阅区域，请点击上方「同步」重试。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ForEach(subscribedRegions) { region in
                    OciCard(palette: palette, padding: 13) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Text(L(region.regionFlag))
                                    .font(.system(size: 20))
                                    .frame(width: 36, height: 36)
                                    .background(palette.tile)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(L(region.regionName))
                                            .font(.system(size: 14.5, weight: .bold))
                                            .foregroundStyle(palette.textPrimary)
                                        if region.isHomeRegion {
                                            StatusPill(text: "主区域", tone: .accent, palette: palette)
                                        }
                                    }
                                    Text(L(region.regionCode))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Spacer()
                                StatusPill(
                                    text: region.status.uppercased(),
                                    tone: region.status.uppercased() == "READY" ? .success : .warning,
                                    palette: palette,
                                    showDot: true,
                                    mono: true
                                )
                            }

                            let counts = realCounts(for: region)
                            OciRecessedBox(palette: palette, padding: 9) {
                                HStack(spacing: 8) {
                                    Text(L("实例 \(counts.instances) 台"))
                                        .fontWeight(.semibold)
                                        .foregroundStyle(palette.textPrimary)
                                    Text("·").foregroundStyle(palette.textTertiary)
                                    Text(L("抢机任务 \(counts.tasks) 项"))
                                        .foregroundStyle(palette.accent)
                                    Spacer()
                                    Text(L(region.armSummary))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                .font(.system(size: 11, design: .monospaced))
                            }

                            HStack(spacing: 8) {
                                Button {
                                    onQuickBoot(regionTenantTarget(for: region), region.regionCode)
                                } label: {
                                    Label(L("极速开机"), systemImage: "bolt.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.onAccent)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 34)
                                        .background(palette.accent)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    session.selectedTab = .instances
                                    session.navigationPath = []
                                } label: {
                                    Label(L("查看实例"), systemImage: "server.rack")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 34)
                                        .background(palette.tile)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            // 3. 可订阅扩展区域（搜索 + 多选 regionKey + 提交订阅）
            OciSectionHeader(
                title: "订阅更多 OCI 区域",
                trailingText: isLoadingEmptyRegionList ? "加载中…" :
                    (availableRegionState == .failed && unsubscribedRegions.isEmpty ? nil :
                        (selectedRegionKeys.isEmpty ? "可选 \(unsubscribedRegions.count) 区" : "已选 \(selectedRegionKeys.count) 区")),
                palette: palette
            )

            OciCard(palette: palette) {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.textTertiary)
                        TextField(L("搜索区域代码 / 城市（如 singapore、东京）"), text: $searchText)
                            .font(.system(size: 13))
                            .foregroundStyle(palette.textPrimary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isSearchFocused)
                            .submitLabel(.done)
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                                isSearchFocused = false
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                        if isSearchFocused {
                            Button(L("收起")) {
                                isSearchFocused = false
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 38)
                    .background(palette.recessed)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))

                    if isLoadingEmptyRegionList {
                        OciSkeletonQuotaRows(count: 3, headerHint: "正在拉取可订阅区域…", palette: palette)
                    } else if availableRegionState == .failed && unsubscribedRegions.isEmpty {
                        Text(L("暂未拉取到可订阅区域，请点击上方「同步」重试。"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                    } else if filteredUnsubscribed.isEmpty {
                        Text(L(unsubscribedRegions.isEmpty ? "当前账号暂无可新增订阅的商用区域（或免费账号受限）" : "未找到匹配「\(searchText)」的可订阅区域"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                    } else {
                        VStack(spacing: 7) {
                            ForEach(filteredUnsubscribed) { item in
                                let submitKey = item.regionKey.isEmpty ? item.regionCode : item.regionKey
                                let checked = selectedRegionKeys.contains(submitKey)
                                Button {
                                    isSearchFocused = false
                                    if checked {
                                        selectedRegionKeys.remove(submitKey)
                                    } else {
                                        selectedRegionKeys.insert(submitKey)
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 17))
                                            .foregroundStyle(checked ? palette.accent : palette.textTertiary)
                                        Text(L(item.regionFlag))
                                            .font(.system(size: 18))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(L(item.regionName))
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundStyle(palette.textPrimary)
                                            Text(L("\(item.regionCode) · \(item.areaLabel)"))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        Spacer()
                                        if !item.regionKey.isEmpty {
                                            StatusPill(text: item.regionKey, tone: .neutral, palette: palette, mono: true)
                                        }
                                    }
                                    .padding(10)
                                    .background(checked ? palette.accentSoft.opacity(0.65) : palette.recessed)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(checked ? palette.accent : palette.border.opacity(0.8), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if !selectedRegionKeys.isEmpty {
                            OciPrimaryButton(
                                title: "订阅选中的 \(selectedRegionKeys.count) 个区域",
                                systemImage: "plus.circle.fill",
                                isLoading: isSubscribing,
                                palette: palette
                            ) {
                                Task { await submitSubscription() }
                            }
                            .padding(.top, 4)
                        }
                    }
                }
            }
        }
        .task(id: tenant.id) {
            await loadData()
        }
    }

    private func loadData(forceRefresh: Bool = false) async {
        if session.isDemoMode {
            if subscribedRegions.isEmpty {
                subscribedRegions = DemoDataCatalog.tenantRegions
                unsubscribedRegions = DemoDataCatalog.unsubscribedRegions
                summary = TenantRegionSummaryModel(
                    totalRegions: subscribedRegions.count + unsubscribedRegions.count,
                    subscribedRegions: subscribedRegions.count,
                    unsubscribedRegions: unsubscribedRegions.count
                )
            }
            availableRegionState = .loaded
            return
        }
        guard !isLoading else { return }
        isLoading = true
        availableRegionState = .loading
        defer { isLoading = false }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        async let regionsTask = try? svc.fetchTenantRegions(tenantId: tenant.id)
        async let summaryTask = try? svc.fetchRegionSummary(tenantId: tenant.id, refresh: forceRefresh)
        async let unsubTask = svc.fetchUnsubscribedRegions(tenantId: tenant.id, refresh: forceRefresh)
        if let list = await regionsTask { subscribedRegions = list }
        if let sum = await summaryTask { summary = sum }
        do {
            let result = try await unsubTask
            guard !Task.isCancelled else { return }
            unsubscribedRegions = result
            availableRegionState = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            availableRegionState = .failed
        }
    }

    private func submitSubscription() async {
        let targets = Array(selectedRegionKeys).sorted()
        guard !targets.isEmpty else { return }
        isSubscribing = true
        defer { isSubscribing = false }
        if session.isDemoMode {
            for key in targets {
                if let matched = unsubscribedRegions.first(where: { $0.regionKey == key || $0.regionCode == key }) {
                    subscribedRegions.append(
                        TenantRegionRecord(
                            id: Int64.random(in: 200...9999),
                            regionCode: matched.regionCode,
                            regionName: matched.regionName,
                            regionFlag: matched.regionFlag,
                            isHomeRegion: false,
                            status: "READY",
                            instanceCount: 0,
                            activeTaskCount: 0,
                            armSummary: "新订阅区"
                        )
                    )
                }
            }
            unsubscribedRegions.removeAll { targets.contains($0.regionKey) || targets.contains($0.regionCode) }
            summary = TenantRegionSummaryModel(
                totalRegions: subscribedRegions.count + unsubscribedRegions.count,
                subscribedRegions: subscribedRegions.count,
                unsubscribedRegions: unsubscribedRegions.count
            )
            selectedRegionKeys.removeAll()
            session.toast.show("演示模式：已订阅 \(targets.count) 个新区域")
            return
        }
        let svc = TenantGovernanceBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.subscribeRegions(tenantId: tenant.id, regionKeys: targets)
            selectedRegionKeys.removeAll()
            session.toast.show(msg)
            await loadData()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func regionStatBox(title: String, value: String, sub: String, tint: Color) -> some View {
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
}
