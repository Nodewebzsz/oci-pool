import SwiftUI

/// Web 整页「费用统计」`/cost/costPage` → `oci_cost.ftl` + `oci_cost.js`
/// 布局：筛选栏 → 五统计卡 → 每日趋势折线 → 费用明细表（客户端分页）
struct TenantCostView: View {
    @ObservedObject var model: TenantsViewModel
    @EnvironmentObject private var appearance: AppearanceController

    @State private var tableWidth: CGFloat = 800
    @State private var hoveredRowId: Int? = nil

    private var dark: Bool { appearance.isDarkEffective }
    private var tenant: TenantItem? { model.costParent }

    // tokens（对齐 oci_cost / oci_monitor / AppTheme）
    private var accentGreen: Color { AppTheme.sidebarActive }
    private var computeColor: Color { Color(hex: "4a73ff") }
    private var storageColor: Color { Color(hex: "ff9f40") }
    private var networkColor: Color { AppTheme.sidebarActive }
    private var otherColor: Color { Color(hex: "6b7280") }
    private var surface: Color { AppTheme.sidebarBg(dark) }
    private var cardBorder: Color { AppTheme.border(dark) }
    private var primaryText: Color { dark ? Color.white.opacity(0.92) : Color.primary }
    private var secondaryText: Color { AppTheme.sidebarText(dark) }

    private let wDay: CGFloat = 100
    private let wType: CGFloat = 110
    private let wCost: CGFloat = 100
    private let minSku: CGFloat = 140
    private let minRes: CGFloat = 200
    private let hPad: CGFloat = 12

    var body: some View {
        let regionCn = tenant.map { t -> String in
            let reg = t.regionNameText.isEmpty ? (t.region.isEmpty ? "—" : t.region) : t.regionNameText
            let name = model.namesHidden ? t.maskedName : t.displayName
            return "\(name) · \(reg)"
        }

        return PageScaffold(
            title: "费用统计",
            subtitle: regionCn,
            systemImage: "creditcard",
            parentTitle: "租户管理",
            onParentClick: {
                model.closeCost()
            },
            toolbar: { toolbar },
            content: { mainContent }
        )
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: "返回列表", systemImage: "chevron.left", kind: .secondary) {
                model.closeCost()
            }
            AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary) {
                guard let t = tenant else { return }
                Task { await model.queryCost(t, refresh: true) }
            }
            if model.costLoading {
                ProgressView().scaleEffect(0.7)
            }
        }
    }

    // MARK: - Main

    private var mainContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                filterControls
                if let err = model.costError, !err.isEmpty {
                    errorBanner(err)
                }
                statsCards
                trendCard
                detailTable
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Filter

    private var filterControls: some View {
        HStack(alignment: .center, spacing: 14) {
            HStack(spacing: 8) {
                Text(L("时间范围："))
                    .font(.system(size: 13))
                    .foregroundColor(secondaryText)
                presetBtn("今天", value: "today")
                presetBtn("本月", value: "month")
                presetBtn("自定义", value: "custom")
            }

            if model.costTimePreset == "custom" {
                HStack(spacing: 8) {
                    dateField(text: $model.costStart)
                    Text(L("至"))
                        .font(.system(size: 12))
                        .foregroundColor(secondaryText)
                    dateField(text: $model.costEnd)
                }
            } else {
                Text(L("\(model.costStart)  ~  \(model.costEnd)"))
                    .font(.system(size: 12))
                    .foregroundColor(secondaryText)
            }

            Button(action: {
                guard let t = tenant else { return }
                Task { await model.queryCost(t) }
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                    Text(L("查询"))
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(accentGreen)
                .cornerRadius(4)
            }
            .buttonStyle(PlainButtonStyle())

            Spacer(minLength: 8)
        }
        .padding(14)
        .background(surface)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardBorder, lineWidth: 1))
        .cornerRadius(8)
    }

    private func presetBtn(_ title: String, value: String) -> some View {
        let active = model.costTimePreset == value
        return Button(action: { model.applyCostPreset(value) }) {
            Text(L(title))
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(active ? .white : accentGreen)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? accentGreen : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(accentGreen, lineWidth: 1)
                )
                .cornerRadius(4)
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func dateField(text: Binding<String>) -> some View {
        AppTextField(text: text, placeholder: "yyyy-MM-dd")
            .frame(width: 130)
    }

    private func errorBanner(_ text: String) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(L(text)).font(.system(size: 12))
            Spacer()
            Button(L("重试")) {
                guard let t = tenant else { return }
                Task { await model.queryCost(t) }
            }
            .buttonStyle(PlainButtonStyle())
        }
        .foregroundColor(AppTheme.danger)
        .padding(12)
        .background(AppTheme.danger.opacity(0.1))
        .cornerRadius(8)
    }

    // MARK: - Stats

    private var statsCards: some View {
        HStack(spacing: 12) {
            statCard(title: "总费用", value: money(model.costTotal), color: accentGreen)
            statCard(title: "计算", value: money(model.costCompute), color: computeColor)
            statCard(title: "存储", value: money(model.costStorage), color: storageColor)
            statCard(title: "网络", value: money(model.costNetwork), color: networkColor)
            statCard(title: "其他", value: money(model.costOther), color: otherColor)
        }
    }

    private func statCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L(title))
                .font(.system(size: 13))
                .foregroundColor(secondaryText)
            Text(L(value))
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundColor(primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Rectangle()
                .fill(color)
                .frame(height: 3)
                .cornerRadius(1.5)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(surface)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardBorder, lineWidth: 1))
        .cornerRadius(8)
    }

    // MARK: - Trend

    private var trendCard: some View {
        let series = model.costTrendSeries
        return VStack(spacing: 0) {
            HStack {
                Text(L("每日费用趋势"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(primaryText)
                Spacer()
                HStack(spacing: 6) {
                    chartSwitch("全部", "all")
                    chartSwitch("计算", "compute")
                    chartSwitch("存储", "storage")
                    chartSwitch("网络", "network")
                    chartSwitch("其他", "other")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .overlay(Rectangle().frame(height: 1).foregroundColor(cardBorder), alignment: .bottom)

            VStack(alignment: .leading, spacing: 10) {
                chartLegend
                if model.costLoading && series.days.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView()
                        Text(L("加载费用趋势…"))
                            .font(.system(size: 12))
                            .foregroundColor(secondaryText)
                            .padding(.leading, 8)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 220)
                } else if series.days.isEmpty {
                    Text(L(model.costItems.isEmpty ? "暂无费用趋势数据，请选择时间范围后查询" : "该分类暂无趋势数据"))
                        .font(.system(size: 13))
                        .foregroundColor(secondaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 220)
                } else {
                    CostLineChart(
                        days: series.days,
                        series: chartSeries(from: series),
                        dark: dark
                    )
                    .frame(height: 260)
                }
            }
            .padding(16)
        }
        .background(surface)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardBorder, lineWidth: 1))
        .cornerRadius(8)
    }

    private var chartLegend: some View {
        HStack(spacing: 14) {
            if model.costChartType == "all" {
                legendDot(computeColor, "计算")
                legendDot(storageColor, "存储")
                legendDot(networkColor, "网络")
                legendDot(otherColor, "其他")
            } else {
                let cat = TenantCostCategory(rawValue: model.costChartType) ?? .other
                legendDot(colorFor(cat), cat.title)
            }
            Spacer()
            Text("USD")
                .font(.system(size: 11))
                .foregroundColor(secondaryText)
        }
    }

    private func chartSwitch(_ title: String, _ value: String) -> some View {
        let active = model.costChartType == value
        return Button(action: { model.costChartType = value }) {
            Text(L(title))
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(active ? .white : accentGreen)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? accentGreen : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(accentGreen, lineWidth: 1)
                )
                .cornerRadius(4)
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func chartSeries(from s: (days: [String], compute: [Double], storage: [Double], network: [Double], other: [Double])) -> [(values: [Double], color: Color)] {
        switch model.costChartType {
        case "compute": return [(s.compute, computeColor)]
        case "storage": return [(s.storage, storageColor)]
        case "network": return [(s.network, networkColor)]
        case "other": return [(s.other, otherColor)]
        default:
            return [
                (s.compute, computeColor),
                (s.storage, storageColor),
                (s.network, networkColor),
                (s.other, otherColor)
            ]
        }
    }

    private func colorFor(_ c: TenantCostCategory) -> Color {
        switch c {
        case .compute: return computeColor
        case .storage: return storageColor
        case .network: return networkColor
        case .other: return otherColor
        }
    }

    private func legendDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(L(text))
                .font(.system(size: 11))
                .foregroundColor(secondaryText)
        }
    }

    // MARK: - Detail table

    private var detailTable: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("费用明细"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(primaryText)
                Spacer()
                Button(action: { model.toggleCostPositiveFilter() }) {
                    HStack(spacing: 6) {
                        Image(systemName: "line.horizontal.3.decrease.circle")
                            .font(.system(size: 12))
                        Text(L(model.costFilterPositiveOnly ? "显示全部" : "仅显示 > 0"))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(accentGreen)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(accentGreen, lineWidth: 1)
                    )
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .overlay(Rectangle().frame(height: 1).foregroundColor(cardBorder), alignment: .bottom)

            if model.costLoading && model.costItems.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                    Text(L("加载费用明细…"))
                        .font(.system(size: 12))
                        .foregroundColor(secondaryText)
                        .padding(.leading, 8)
                    Spacer()
                }
                .frame(height: 120)
            } else if model.filteredCostItems.isEmpty {
                Text(L(model.costItems.isEmpty ? "暂无费用明细数据，请选择时间范围后查询" : "筛选后无明细数据"))
                    .font(.system(size: 13))
                    .foregroundColor(secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(28)
            } else {
                let baseFixed = wDay + wType + minSku + minRes + wCost + hPad * 2
                let totalW = max(tableWidth, baseFixed)
                let flex = max(0, totalW - baseFixed)
                // 弹性分配：长文本两列吸收全部弹性空间（SKU 40%，资源ID 60%）
                let wSku = minSku + flex * 0.40
                let wRes = minRes + flex * 0.60
                let needsHScroll = totalW > tableWidth + 0.5 && tableWidth > 0

                let tableContent = VStack(spacing: 0) {
                    costHeader(wSku: wSku, wRes: wRes, width: totalW)
                    ForEach(Array(model.costPageItems.enumerated()), id: \.offset) { idx, item in
                        costRow(index: idx, item: item, wSku: wSku, wRes: wRes, width: totalW)
                    }
                }
                .frame(width: totalW, alignment: .topLeading)

                Group {
                    if needsHScroll {
                        ScrollView(.horizontal, showsIndicators: true) {
                            tableContent
                        }
                    } else {
                        tableContent
                    }
                }

                PaginationBar(state: $model.costPageState) {
                    model.syncCostPagination()
                }
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: CostTableWidthKey.self, value: geo.size.width)
            }
        )
        .onPreferenceChange(CostTableWidthKey.self) { w in
            if w > 0 && abs(tableWidth - w) > 1 {
                tableWidth = w
            }
        }
        .background(surface)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardBorder, lineWidth: 1))
        .cornerRadius(8)
    }

    private func costHeader(wSku: CGFloat, wRes: CGFloat, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            colHeader("日期", wDay)
            colHeader("资源类型", wType)
            colHeader("SKU", wSku)
            colHeader("资源 ID", wRes)
            colHeader("费用", wCost)
        }
        .padding(.horizontal, hPad)
        .padding(.vertical, 9)
        .frame(width: width, alignment: .leading)
        .background(AppTheme.sidebarHover(dark).opacity(0.65))
        .overlay(
            Rectangle().frame(height: 1).foregroundColor(cardBorder.opacity(0.6)),
            alignment: .bottom
        )
    }

    private func costRow(index: Int, item: TenantCostItem, wSku: CGFloat, wRes: CGFloat, width: CGFloat) -> some View {
        let positive = item.cost > 0
        let hovered = hoveredRowId == index
        return HStack(spacing: 0) {
            cell(item.day.isEmpty ? "—" : item.day, wDay, muted: true)
            cell(item.resourceType.isEmpty ? "—" : item.resourceType, wType)
            cell(item.skuName.isEmpty ? "—" : item.skuName, wSku, muted: true)
            cell(item.resourceId.isEmpty ? "—" : item.resourceId, wRes, muted: true, mono: true)
            Text(L(money6(item.cost)))
                .font(.system(size: 12, weight: positive ? .semibold : .regular, design: .monospaced))
                .foregroundColor(positive ? accentGreen : secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: wCost, alignment: .center)
                .clipped()
                .help(L(money6(item.cost)))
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
            Rectangle().frame(height: 1).foregroundColor(cardBorder.opacity(0.4)),
            alignment: .bottom
        )
        .onHover { inside in
            withAnimation(.easeInOut(duration: 0.12)) {
                hoveredRowId = inside ? index : (hoveredRowId == index ? nil : hoveredRowId)
            }
        }
    }

    private func colHeader(_ title: String, _ w: CGFloat, align: Alignment = .center) -> some View {
        Text(L(title))
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(AppTheme.sidebarText(dark))
            .lineLimit(1)
            .frame(width: w, alignment: align)
            .clipped()
    }

    private func cell(_ text: String, _ w: CGFloat, muted: Bool = false, mono: Bool = false) -> some View {
        Text(L(text))
            .font(mono ? .system(size: 11, design: .monospaced) : .system(size: 12))
            .foregroundColor(muted ? secondaryText : primaryText)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: w, alignment: .center)
            .clipped()
            .help(L(text))
    }

    private func money(_ v: Double) -> String {
        String(format: "$%.4f", v)
    }

    private func money6(_ v: Double) -> String {
        String(format: "$%.6f", v)
    }
}

private struct CostTableWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let n = nextValue()
        if n > 0 { value = n }
    }
}

// MARK: - Line chart（对齐流量页 TrafficLineChart，独立副本避免耦合）

private struct CostLineChart: View {
    @ObservedObject private var i18n = AppI18n.shared
    let days: [String]
    let series: [(values: [Double], color: Color)]
    let dark: Bool

    private var maxY: Double {
        let m = series.flatMap { $0.values }.max() ?? 0
        return max(m * 1.15, 0.0001)
    }

    var body: some View {
        GeometryReader { geo in
            let padL: CGFloat = 52
            let padR: CGFloat = 10
            let padT: CGFloat = 12
            let padB: CGFloat = 28
            let w = geo.size.width - padL - padR
            let h = geo.size.height - padT - padB
            let gridColor = dark ? Color.white.opacity(0.07) : Color.black.opacity(0.07)
            let labelColor = dark ? Color.white.opacity(0.45) : Color.black.opacity(0.45)

            ZStack(alignment: .topLeading) {
                ForEach(0..<5, id: \.self) { g in
                    let frac = CGFloat(g) / 4
                    let y = padT + h - frac * h
                    Path { p in
                        p.move(to: CGPoint(x: padL, y: y))
                        p.addLine(to: CGPoint(x: padL + w, y: y))
                    }
                    .stroke(gridColor, lineWidth: 1)
                    Text(L(formatY(maxY * Double(g) / 4)))
                        .font(.system(size: 9))
                        .foregroundColor(labelColor)
                        .position(x: padL - 24, y: y)
                }

                ForEach(Array(series.enumerated()), id: \.offset) { _, s in
                    if s.values.count >= 2 {
                        Path { p in
                            for (i, v) in s.values.enumerated() {
                                let x = padL + CGFloat(i) / CGFloat(s.values.count - 1) * w
                                let y = padT + h - CGFloat(v / maxY) * h
                                if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                                else { p.addLine(to: CGPoint(x: x, y: y)) }
                            }
                        }
                        .stroke(s.color, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                    } else if s.values.count == 1 {
                        let y = padT + h - CGFloat(s.values[0] / maxY) * h
                        Circle()
                            .fill(s.color)
                            .frame(width: 6, height: 6)
                            .position(x: padL + w / 2, y: y)
                    }
                }

                xLabels(padL: padL, padT: padT, w: w, h: h, labelColor: labelColor)
            }
        }
    }

    @ViewBuilder
    private func xLabels(padL: CGFloat, padT: CGFloat, w: CGFloat, h: CGFloat, labelColor: Color) -> some View {
        let n = days.count
        let step = max(1, n / 8)
        ForEach(Array(stride(from: 0, to: n, by: step)), id: \.self) { i in
            let x = padL + (n > 1 ? CGFloat(i) / CGFloat(n - 1) * w : w / 2)
            Text(L(shortDay(days[i])))
                .font(.system(size: 9))
                .foregroundColor(labelColor)
                .position(x: x, y: padT + h + 14)
        }
    }

    private func shortDay(_ d: String) -> String {
        if d.count >= 10 { return String(d.dropFirst(5)) } // MM-dd
        return d
    }

    private func formatY(_ v: Double) -> String {
        if v >= 1 { return String(format: "%.2f", v) }
        if v >= 0.01 { return String(format: "%.3f", v) }
        return String(format: "%.4f", v)
    }
}
