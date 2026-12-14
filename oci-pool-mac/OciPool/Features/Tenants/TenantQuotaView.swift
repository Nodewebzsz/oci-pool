import SwiftUI

/// 账号配额整页 — 对齐 Web `quotaModal` + `renderQuotaContent`。
/// 列：限额名称 / 实例类型 / 总量 / 已用 / 可用 / 进度条 / 占比
struct TenantQuotaView: View {
    @ObservedObject var model: TenantsViewModel
    @EnvironmentObject private var appearance: AppearanceController

    @State private var showCacheSettings = false
    @State private var hoveredRowId: String? = nil

    private var dark: Bool { appearance.isDarkEffective }
    private var tenant: TenantItem? { model.quotaParent }

    private let wType: CGFloat = 96
    private let wNum: CGFloat = 64
    private let wBar: CGFloat = 130
    private let wPct: CGFloat = 56
    private let minName: CGFloat = 220
    private let hPad: CGFloat = 14

    private let serviceOptions: [SelectOption] = [
        SelectOption(id: "compute", title: "计算 (Compute)"),
        SelectOption(id: "block-storage", title: "块存储 (Block Storage)"),
        SelectOption(id: "object-storage", title: "对象存储 (Object Storage)"),
        SelectOption(id: "mysql", title: "MySQL HeatWave"),
        SelectOption(id: "database", title: "Oracle Database (DBCS)"),
        SelectOption(id: "autonomous-database", title: "自治数据库 (ADB)"),
        SelectOption(id: "nosql", title: "NoSQL Database")
    ]

    private var serviceTitle: String {
        serviceOptions.first(where: { $0.id == model.quotaService })?.title ?? model.quotaService
    }

    private var hasTypeColumn: Bool {
        model.quotaItems.contains { $0.hasInstanceType }
    }

    private var shouldShowPagination: Bool {
        !model.quotaItems.isEmpty
    }

    private var cardBorder: Color { AppTheme.border(dark) }
    private var surface: Color { AppTheme.sidebarBg(dark) }
    private var headerBg: Color { AppTheme.sidebarHover(dark).opacity(0.65) }
    private var primaryText: Color { dark ? Color.white.opacity(0.9) : Color(hex: "1e293b") }
    private var secondaryText: Color { AppTheme.sidebarText(dark) }

    var body: some View {
        let regionCn = tenant.map { t -> String in
            let reg = t.regionNameText.isEmpty ? (t.region.isEmpty ? "—" : t.region) : t.regionNameText
            let name = model.namesHidden ? t.maskedName : t.displayName
            return "\(name) · \(reg)"
        }

        return PageScaffold(
            title: "账号配额",
            subtitle: regionCn,
            systemImage: "chart.bar.fill",
            parentTitle: "租户管理",
            onParentClick: {
                model.closeQuota()
            },
            toolbar: { toolbar },
            content: {
                VStack(spacing: 0) {
                    alwaysFreeSummaryCard
                        .padding(.bottom, 12)
                    filterBar
                        .padding(.bottom, 12)
                    if !model.quotaError.isEmpty {
                        errorBanner(model.quotaError)
                            .padding(.bottom, 12)
                    }
                    if !model.quotaCacheLabel.isEmpty {
                        Text(L(model.quotaCacheLabel))
                            .font(.system(size: 12))
                            .foregroundColor(secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 8)
                    }
                    tableCard
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .sheet(isPresented: $showCacheSettings) {
            QuotaCacheSettingsView(model: model)
        }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: "返回列表", systemImage: "chevron.left", kind: .secondary) {
                model.closeQuota()
            }
            AppButton(title: "缓存设置", systemImage: "gearshape", kind: .secondary,
                      enabled: !model.quotaLoading && !model.quotaSummaryLoading) {
                showCacheSettings = true
            }
            AppButton(
                title: "刷新",
                systemImage: "arrow.clockwise",
                kind: .secondary,
                enabled: !model.quotaLoading && !model.quotaSummaryLoading
            ) {
                Task { await model.queryQuota(page: model.quotaPage, refresh: true) }
            }
        }
    }

    // MARK: - Always Free 三格摘要（独立汇总，不随明细分页改变，区分未查询/加载中/失败/实时占用）

    private var alwaysFreeSummaryCard: some View {
        let currentTid = model.quotaTenantId
        let summaryMatched = model.quotaSummaryTenantId == currentTid ? model.quotaSummary : nil
        let isLoading = model.quotaSummaryLoading || (model.quotaLoading && !model.quotaHasLoadedOnce)
        let summaryErr = (model.quotaSummaryTenantId == currentTid) ? model.quotaSummaryError : ""

        let armValue: String
        let armSub: String
        let armColor: Color

        if isLoading && summaryMatched == nil {
            armValue = "查询中…"
            armSub = "免费基准 4 核 · 24 GB"
            armColor = AppTheme.cyan
        } else if !summaryErr.isEmpty {
            armValue = "查询失败"
            armSub = summaryErr
            armColor = AppTheme.danger
        } else if let s = summaryMatched, s.armCore.found {
            let coreUsed = formatQuotaNum(s.armCore.used)
            let coreBase = formatQuotaNum(s.armCore.freeBaseline)
            let coreTotal = formatQuotaNum(s.armCore.total)
            armValue = "已用 \(coreUsed) 核（免费基准 \(coreBase) 核）"
            if s.armMemory.found {
                armSub = "服务限额 \(coreTotal) 核 · 内存已用 \(formatQuotaNum(s.armMemory.used)) GB（基准 \(formatQuotaNum(s.armMemory.freeBaseline)) GB / 限额 \(formatQuotaNum(s.armMemory.total)) GB）"
            } else {
                armSub = "服务限额 \(coreTotal) 核 · 可用 \(formatQuotaNum(s.armCore.available)) 核"
            }
            armColor = s.armCore.used >= s.armCore.freeBaseline ? AppTheme.orange : AppTheme.cyan
        } else {
            armValue = summaryMatched == nil ? "未查询 · 基准 4 OCPU" : "暂不可用"
            armSub = "Always Free 免费基准 4 核 · 24 GB"
            armColor = AppTheme.cyan
        }

        let storageValue: String
        let storageSub: String
        let storageColor: Color

        if isLoading && summaryMatched == nil {
            storageValue = "查询中…"
            storageSub = "免费基准 200 GB"
            storageColor = AppTheme.sidebarActive
        } else if !summaryErr.isEmpty {
            storageValue = "查询失败"
            storageSub = "点击刷新重试汇总"
            storageColor = AppTheme.danger
        } else if let s = summaryMatched, s.blockStorage.found {
            let used = formatQuotaNum(s.blockStorage.used)
            let base = formatQuotaNum(s.blockStorage.freeBaseline)
            let total = formatQuotaNum(s.blockStorage.total)
            let avail = formatQuotaNum(s.blockStorage.available)
            storageValue = "已用 \(used) GB（免费基准 \(base) GB）"
            storageSub = "服务限额 \(total) GB · 可用 \(avail) GB（跨引导卷与块卷）"
            storageColor = s.blockStorage.used >= s.blockStorage.freeBaseline ? AppTheme.orange : AppTheme.sidebarActive
        } else if summaryMatched != nil {
            storageValue = "未返回块存储限额"
            storageSub = "Always Free 免费基准 200 GB"
            storageColor = secondaryText
        } else {
            storageValue = "未查询 · 基准 200 GB"
            storageSub = "Always Free 引导卷与块存储池基准 200 GB"
            storageColor = AppTheme.sidebarActive
        }

        let regionCount = max(1, model.quotaRegions.count)
        let activeRegion = !(summaryMatched?.region ?? "").isEmpty
            ? (summaryMatched?.region ?? "")
            : (!model.quotaRegionLabel.isEmpty
               ? model.quotaRegionLabel
               : (tenant?.regionNameText.isEmpty == false ? (tenant?.regionNameText ?? "主区域") : (tenant?.region ?? "当前区域")))
        let planLabel: String = {
            if let name = tenant?.accountTypeName, !name.isEmpty { return name }
            if let type = tenant?.accountType, !type.isEmpty { return type }
            return "Always Free / 标准"
        }()

        let statusBadgeText: String = {
            if isLoading { return "汇总查询中…" }
            if !summaryErr.isEmpty { return "汇总失败" }
            if let summary = summaryMatched { return summary.cacheLabel.isEmpty ? "配额汇总" : summary.cacheLabel }
            return "未查询"
        }()
        let statusTone: StatusTone = {
            if !summaryErr.isEmpty { return .danger }
            if summaryMatched?.stale == true { return .warning }
            if summaryMatched != nil { return .success }
            return .neutral
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppTheme.sidebarActive)
                    Text(L("Always Free 免费额度透视"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(primaryText)
                }
                Spacer(minLength: 8)
                StatusBadge(text: statusBadgeText, tone: statusTone)
                StatusBadge(text: planLabel, tone: .info)
            }

            HStack(spacing: 10) {
                alwaysFreeTile(
                    icon: "cpu",
                    title: "ARM 算力 (Ampere A1)",
                    value: armValue,
                    subtitle: armSub,
                    tint: armColor
                )
                alwaysFreeTile(
                    icon: "externaldrive",
                    title: "块存储池 (Block Volume)",
                    value: storageValue,
                    subtitle: storageSub,
                    tint: storageColor
                )
                alwaysFreeTile(
                    icon: "globe",
                    title: "已纳管区域",
                    value: "\(regionCount) 区域",
                    subtitle: "当前：\(activeRegion)",
                    tint: AppTheme.info
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(surface)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardBorder, lineWidth: 1))
        .cornerRadius(8)
    }

    private func alwaysFreeTile(icon: String, title: String, value: String, subtitle: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(L(title))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(tint)
            }
            Text(L(value))
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundColor(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(L(subtitle))
                .font(.system(size: 10.5))
                .foregroundColor(secondaryText)
                .lineLimit(1)
                .help(L(subtitle))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(AppTheme.sidebarHover(dark))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(cardBorder.opacity(0.7), lineWidth: 1)
        )
    }

    private func formatQuotaNum(_ value: Double) -> String {
        if value.rounded() == value {
            return String(format: "%.0f", value)
        }
        return String(format: "%.1f", value)
    }

    // MARK: - Filter

    private var filterBar: some View {
        FilterBar(
            leading: {
                HStack(spacing: 12) {
                    if !model.quotaRegions.isEmpty {
                        SelectMenu(
                            options: model.quotaRegions.map {
                                SelectOption(id: $0.id, title: model.namesHidden ? $0.maskedLabel : $0.label)
                            },
                            selection: Binding(
                                get: { model.quotaTenantId },
                                set: {
                                    let next = $0 ?? ""
                                    if next != model.quotaTenantId {
                                        model.quotaTenantId = next
                                    }
                                }
                            ),
                            placeholder: "选择租户…",
                            width: 240,
                            enabled: !model.quotaLoading,
                            allowClear: false
                        )
                    }
                    SelectMenu(
                        options: serviceOptions,
                        selection: Binding(
                            get: { model.quotaService },
                            set: { model.quotaService = $0 ?? "compute" }
                        ),
                        placeholder: "服务类型",
                        width: 220,
                        enabled: !model.quotaLoading,
                        allowClear: false
                    )
                }
            },
            trailing: {
                AppButton(
                    title: "查询",
                    systemImage: "magnifyingglass",
                    kind: .primary,
                    isLoading: model.quotaLoading,
                    enabled: !model.quotaLoading
                ) {
                    Task { await model.queryQuota(page: 0, refreshSummary: true) }
                }
            }
        )
    }

    // MARK: - Table Card (UI_STANDARD.md 第一章)

    private var tableCard: some View {
        VStack(spacing: 0) {
            tableArea
            if shouldShowPagination {
                bottomBar
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(surface)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(cardBorder, lineWidth: 1)
        )
        .cornerRadius(8)
    }

    @ViewBuilder
    private var tableArea: some View {
        if model.quotaLoading && model.quotaItems.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                ProgressView()
                Text(L("加载配额数据…"))
                    .font(.system(size: 12))
                    .foregroundColor(secondaryText)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.quotaItems.isEmpty {
            EmptyStateView(
                icon: model.quotaError.isEmpty ? "chart.bar" : "exclamationmark.circle",
                title: model.quotaError.isEmpty
                    ? (model.quotaRegionLabel.isEmpty ? "请先查询配额" : "该服务暂无配额数据")
                    : "查询失败",
                subtitle: model.quotaError.isEmpty
                    ? (model.quotaRegionLabel.isEmpty ? "选择租户和服务类型后点击「查询」" : "未查询到当前服务的配额指标，可尝试切换其他服务")
                    : model.quotaError,
                actionTitle: model.quotaLoading ? nil : (model.quotaError.isEmpty ? "查询" : "重试"),
                action: model.quotaLoading ? nil : { Task { await model.queryQuota(page: 0) } }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { geo in
                let typeW = hasTypeColumn ? wType : 0
                let fixed = typeW + wNum * 3 + wBar + wPct + minName + hPad * 2
                let totalW = max(geo.size.width, fixed)
                let wName = minName + max(0, totalW - fixed)
                let needsHScroll = totalW > geo.size.width + 0.5

                let table = VStack(spacing: 0) {
                    headerRow(wName: wName, typeW: typeW, width: totalW)
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(model.quotaItems.enumerated()), id: \.element.id) { idx, row in
                                dataRow(index: idx, row: row, wName: wName, typeW: typeW, width: totalW)
                            }
                        }
                    }
                }
                .frame(width: totalW, height: geo.size.height, alignment: .topLeading)

                ZStack {
                    Group {
                        if needsHScroll {
                            ScrollView(.horizontal, showsIndicators: true) { table }
                                .frame(width: geo.size.width, height: geo.size.height)
                        } else {
                            table
                        }
                    }
                    .opacity(model.quotaLoading ? 0.6 : 1.0)

                    if model.quotaLoading && !model.quotaItems.isEmpty {
                        VStack(spacing: 8) {
                            ProgressView().scaleEffect(0.9)
                            Text(L("更新中…"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(secondaryText)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 8).fill(surface.opacity(0.85)))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardBorder, lineWidth: 1))
                        .shadow(color: Color.black.opacity(dark ? 0.3 : 0.08), radius: 6, y: 2)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func headerRow(wName: CGFloat, typeW: CGFloat, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            colHeader("限额名称", wName)
            if typeW > 0 {
                colHeader("实例类型", typeW)
            }
            colHeader("总量", wNum)
            colHeader("已用", wNum)
            colHeader("可用", wNum)
            colHeader("进度条", wBar)
            colHeader("占比", wPct)
        }
        .padding(.horizontal, hPad)
        .padding(.vertical, 9)
        .frame(width: width, alignment: .leading)
        .background(headerBg)
        .overlay(
            Rectangle().frame(height: 1).foregroundColor(cardBorder.opacity(0.6)),
            alignment: .bottom
        )
    }

    private func dataRow(index: Int, row: TenantQuotaItem, wName: CGFloat, typeW: CGFloat, width: CGFloat) -> some View {
        let pct = row.usagePercent
        let hovered = hoveredRowId == row.id
        return HStack(spacing: 0) {
            // 限额名称 + 状态点
            HStack(alignment: .center, spacing: 8) {
                MenuPulseDot(color: usageColor(pct), pulse: pct >= 90)
                    .padding(.leading, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L(row.name.isEmpty ? "—" : row.name))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(primaryText)
                        .lineLimit(2)
                        .help(L(row.name))
                    if !row.scope.isEmpty {
                        Text(L(row.scope))
                            .font(.system(size: 10))
                            .foregroundColor(secondaryText)
                            .lineLimit(1)
                            .help(L(row.scope))
                    }
                }
            }
            .frame(width: wName, alignment: .leading)

            if typeW > 0 {
                Group {
                    if row.hasInstanceType {
                        typeBadge(row.instanceType)
                    } else {
                        Text("—")
                            .font(.system(size: 11))
                            .foregroundColor(secondaryText)
                    }
                }
                .frame(width: typeW, alignment: .center)
            }

            numCell(row.limit, wNum, color: secondaryText)
            numCell(row.used, wNum, color: secondaryText)
            numCell(row.available, wNum, color: availableColor(row), bold: true)

            // 进度条
            progressBar(pct: pct)
                .frame(width: wBar, alignment: .leading)
                .padding(.trailing, 4)

            Text(L(row.unavailable ? "—" : "\(pct)%"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(pctColor(pct))
                .frame(width: wPct, alignment: .center)
        }
        .padding(.horizontal, hPad)
        .padding(.vertical, appearance.density.rowPadding)
        .frame(width: width, alignment: .leading)
        .background(
            hovered
                ? AppTheme.sidebarActive.opacity(dark ? 0.12 : 0.08)
                : ((index % 2 == 1)
                   ? AppTheme.sidebarHover(dark).opacity(0.18)
                   : Color.clear)
        )
        .overlay(
            Rectangle().frame(height: 1).foregroundColor(cardBorder.opacity(0.35)),
            alignment: .bottom
        )
        .onHover { inside in
            withAnimation(.easeInOut(duration: 0.12)) {
                hoveredRowId = inside ? row.id : (hoveredRowId == row.id ? nil : hoveredRowId)
            }
        }
    }

    // MARK: - Bottom Bar (Pagination)

    private var bottomBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(L(statusText))
                .font(.system(size: 12))
                .foregroundColor(secondaryText)

            Spacer(minLength: 8)

            HStack(spacing: 12) {
                AppButton(
                    title: "上一页",
                    systemImage: "chevron.left",
                    kind: .secondary,
                    enabled: model.quotaPage > 0 && !model.quotaLoading
                ) {
                    Task { await model.queryQuota(page: model.quotaPage - 1) }
                }

                HStack(spacing: 6) {
                    Text(L("第 \(model.quotaPage + 1) 页"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(primaryText)
                    Text("|")
                        .foregroundColor(cardBorder.opacity(0.6))
                    Text(L("每页"))
                        .font(.system(size: 12))
                        .foregroundColor(secondaryText)
                    SelectMenu(
                        options: [10, 20, 50].map { SelectOption(id: "\($0)", title: "\($0)") },
                        selection: Binding(
                            get: { "\(model.quotaPageSize)" },
                            set: {
                                if let v = Int($0 ?? "20"), v != model.quotaPageSize {
                                    model.quotaPageSize = v
                                    Task { await model.queryQuota(page: 0) }
                                }
                            }
                        ),
                        placeholder: "20",
                        width: 72,
                        allowClear: false
                    )
                    Text(L("条"))
                        .font(.system(size: 12))
                        .foregroundColor(secondaryText)
                }

                AppButton(
                    title: "下一页",
                    systemImage: "chevron.right",
                    kind: .secondary,
                    enabled: model.quotaHasNext && !model.quotaLoading
                ) {
                    Task { await model.queryQuota(page: model.quotaPage + 1) }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(surface.opacity(0.55))
        .overlay(
            Rectangle().frame(height: 1).foregroundColor(cardBorder.opacity(0.7)),
            alignment: .top
        )
    }

    private var statusText: String {
        if model.quotaRegionLabel.isEmpty {
            return "共 \(model.quotaItems.count) 条配额"
        }
        return "\(model.quotaRegionLabel) · \(serviceTitle) · 第 \(model.quotaPage + 1) 页，共 \(model.quotaItems.count) 条"
    }

    private func errorBanner(_ text: String) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(L(text)).font(.system(size: 12))
            Spacer()
            Button(L("重试")) {
                Task { await model.queryQuota(page: model.quotaPage) }
            }
            .buttonStyle(PlainButtonStyle())
        }
        .foregroundColor(AppTheme.danger)
        .padding(12)
        .background(AppTheme.danger.opacity(0.1))
        .cornerRadius(8)
    }

    // MARK: - Cells / chrome

    private func colHeader(_ title: String, _ w: CGFloat, align: Alignment = .center) -> some View {
        Text(L(title))
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(secondaryText)
            .lineLimit(1)
            .frame(width: w, alignment: align)
            .clipped()
    }

    private func numCell(_ text: String, _ w: CGFloat, color: Color, bold: Bool = false) -> some View {
        Text(L(text.isEmpty ? "—" : text))
            .font(.system(size: 12, weight: bold ? .semibold : .regular))
            .foregroundColor(color)
            .lineLimit(1)
            .frame(width: w, alignment: .center)
            .help(L(text))
    }

    private func progressBar(pct: Int) -> some View {
        GeometryReader { geo in
            let fill = max(0, min(1, CGFloat(pct) / 100))
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(AppTheme.sidebarHover(dark).opacity(0.8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3)
                            .stroke(cardBorder.opacity(0.6), lineWidth: 1)
                    )
                RoundedRectangle(cornerRadius: 3)
                    .fill(usageColor(pct))
                    .frame(width: max(fill > 0 ? 4 : 0, geo.size.width * fill))
            }
        }
        .frame(height: 6)
        .padding(.trailing, 8)
    }

    private func typeBadge(_ typeName: String) -> some View {
        let style = QuotaTypeBadgeStyle.colors(for: typeName, dark: dark)
        let label = typeName.hasPrefix("裸金属·")
            ? "BM·" + String(typeName.dropFirst(4))
            : typeName
        return Text(L(label))
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(style.fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(style.bg)
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(style.bd, lineWidth: 1)
            )
            .cornerRadius(4)
            .lineLimit(1)
    }

    // MARK: - Colors（对齐 Web 阈值）

    private func usageColor(_ pct: Int) -> Color {
        if pct >= 90 { return Color(hex: "dc2626") }
        if pct >= 60 { return Color(hex: "d97706") }
        return AppTheme.sidebarActive
    }

    private func pctColor(_ pct: Int) -> Color {
        if pct >= 90 { return Color(hex: "dc2626") }
        if pct >= 60 { return Color(hex: "d97706") }
        return secondaryText
    }

    private func availableColor(_ row: TenantQuotaItem) -> Color {
        if row.availableValue <= 0 { return Color(hex: "dc2626") }
        if row.totalValue > 0, row.availableValue < row.totalValue * 0.2 {
            return Color(hex: "d97706")
        }
        return AppTheme.sidebarActive
    }
}

// MARK: - Type badge palette（Web `quotaTypeBadge`）

private enum QuotaTypeBadgeStyle {
    struct Colors {
        let bg: Color
        let fg: Color
        let bd: Color
    }

    static func colors(for typeName: String, dark: Bool) -> Colors {
        var key = typeName
        if typeName.hasPrefix("裸金属·") {
            key = String(typeName.dropFirst(3))
        }
        // 亮色板（Web 原色）；暗色略加深底、提亮字
        let light: (String, String, String)
        switch key {
        case "Ampere":
            light = ("f0fdf4", "15803d", "bbf7d0")
        case "AMD E5", "AMD E4", "AMD E3":
            light = ("eff6ff", "1d4ed8", "bfdbfe")
        case "AMD E2", "Intel 旧款", "裸金属":
            light = ("f8fafc", "64748b", "e2e8f0")
        case "Intel X9", "Intel X8", "Intel X7", "Intel", "Intel 高频":
            light = ("fdf4ff", "7e22ce", "e9d5ff")
        case "GPU", "HPC", "DenseIO A4 AX", "DenseIO":
            light = ("fff7ed", "c2410c", "fed7aa")
        case "MySQL":
            light = ("f0f9ff", "0369a1", "bae6fd")
        case "ADB", "DBCS", "Exadata":
            light = ("fef3c7", "92400e", "fde68a")
        case "NoSQL":
            light = ("f5f3ff", "6d28d9", "ddd6fe")
        default:
            light = ("f8fafc", "64748b", "e2e8f0")
        }
        if dark {
            return Colors(
                bg: Color(hex: light.0).opacity(0.18),
                fg: Color(hex: light.1).opacity(0.95),
                bd: Color(hex: light.2).opacity(0.35)
            )
        }
        return Colors(
            bg: Color(hex: light.0),
            fg: Color(hex: light.1),
            bd: Color(hex: light.2)
        )
    }
}

private struct QuotaCacheSettingsView: View {
    @ObservedObject var model: TenantsViewModel
    @Environment(\.presentationMode) private var presentation
    @EnvironmentObject private var appearance: AppearanceController
    @State private var stats: QuotaCacheStats?
    @State private var mode = "economical"
    @State private var days = "7"
    @State private var minutes = "1440"
    @State private var error = ""
    @State private var busy = false
    @State private var confirmClear = false
    @State private var all = false

    private var valid: Bool {
        (1...365).contains(Int(days) ?? 0) && (1...525600).contains(Int(minutes) ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("配额缓存设置")).font(.headline)
            Text(L("适用于连接此后端的所有客户端")).foregroundColor(.secondary)
            if let stats = stats {
                Picker(L("刷新模式"), selection: Binding(get: { mode }, set: { newMode in
                    mode = newMode
                    minutes = newMode == "realtime" ? "30" : "1440"
                })) {
                    Text(L("节省")).tag("economical")
                    Text(L("智能")).tag("smart")
                    Text(L("实时")).tag("realtime")
                }.pickerStyle(SegmentedPickerStyle())
                Text(L(mode == "economical" ? "到期后显示历史数据。首次查询、手动刷新和资源变更时更新。"
                       : mode == "smart" ? "到期后先显示历史数据，访问时在后台更新。" : "访问时等待到期数据更新完成。"))
                    .font(.callout).foregroundColor(.secondary)
                HStack {
                    Text(L("目录有效期（天）"))
                    Spacer()
                    TextField("1–365", text: $days).frame(width: 110)
                }
                HStack {
                    Text(L("用量有效期（分钟）"))
                    Spacer()
                    TextField("1–525600", text: $minutes).frame(width: 110)
                }
                Divider()
                let bytes = ByteCountFormatter.string(fromByteCount: stats.bytes, countStyle: .file)
                let last = stats.lastSync > 0 ? QuotaCacheStats.timestamp(stats.lastSync) : "暂无记录"
                Text(L("\(stats.snapshots) 份服务快照 · \(bytes) · 累计调用 OCI \(stats.ociCalls) 次\n最近同步　\(last)"))
                    .font(.callout).foregroundColor(.secondary).lineSpacing(5)
                HStack {
                    Button(L("清除当前账号")) { all = false; confirmClear = true }
                    Button(L("清除全部")) { all = true; confirmClear = true }
                }
            } else if error.isEmpty {
                ProgressView()
            }
            if !error.isEmpty { Text(L(error)).foregroundColor(AppTheme.danger) }
            HStack {
                Spacer()
                Button(L("关闭")) { presentation.wrappedValue.dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("保存")) {
                    guard let catalogDays = Int(days), let usageMinutes = Int(minutes) else { return }
                    submit(["mode": mode, "catalogDays": catalogDays, "usageMinutes": usageMinutes])
                }.disabled(stats == nil || !valid).keyboardShortcut(.defaultAction)
            }
        }
        .disabled(busy)
        .padding(24)
        .frame(width: 480)
        .background(AppTheme.sidebarBg(appearance.isDarkEffective))
        .onAppear { submit(nil) }
        .alert(isPresented: $confirmClear) {
            Alert(title: Text(L(all ? "清除所有账号的配额缓存？" : "清除当前账号所有区域的配额缓存？")),
                  message: Text(L("下次查询将重新请求 OCI。")),
                  primaryButton: .destructive(Text(L("清除"))) {
                      submit(all ? ["all": true] : ["tenantId": model.quotaTenantId], clear: true)
                  }, secondaryButton: .cancel())
        }
    }

    private func submit(_ body: [String: Any]?, clear: Bool = false) {
        busy = true
        error = ""
        Task { @MainActor in
            defer { busy = false }
            do {
                let result = try await model.quotaCache(body: body, clear: clear)
                stats = result
                if body == nil {
                    mode = result.settings.mode
                    days = String(result.settings.catalogDays)
                    minutes = String(result.settings.usageMinutes)
                } else if clear {
                    ToastCenter.shared.success("配额缓存已清除")
                } else {
                    ToastCenter.shared.success("配额缓存设置已保存")
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
