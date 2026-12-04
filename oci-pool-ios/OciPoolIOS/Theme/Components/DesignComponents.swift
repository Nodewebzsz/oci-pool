import SwiftUI
import Observation

/// 全局轻量 Toast 提示中心（遵循单向数据流，自动定时隐藏）
@Observable
final class ToastCenter {
    var message: String?
    var isError: Bool = false
    private var dismissTask: Task<Void, Never>?

    func show(_ text: String, isError: Bool = false) {
        dismissTask?.cancel()
        withAnimation(.spring(duration: 0.28)) {
            self.message = text
            self.isError = isError
        }
        dismissTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                self.message = nil
            }
        }
    }
}

/// 统一卡片容器（白底/深岩底 + 精细描边 + 轻投影）
struct OciCard<Content: View>: View {
    let palette: AppPalette
    var padding: CGFloat = 14
    var cornerRadius: CGFloat = 16
    var borderColor: Color? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(borderColor ?? palette.border, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.25 : 0.035), radius: 5, x: 0, y: 1.5)
    }
}

/// 内嵌信息槽（用于规格条、IP 块、KPI 小格）
struct OciRecessedBox<Content: View>: View {
    let palette: AppPalette
    var padding: CGFloat = 11
    var cornerRadius: CGFloat = 12
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.recessed)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(palette.border.opacity(0.85), lineWidth: 1)
        )
    }
}

/// 语义状态胶囊
enum PillTone {
    case accent, success, teal, warning, danger, neutral, info
}

struct StatusPill: View {
    let text: String
    let tone: PillTone
    let palette: AppPalette
    var showDot: Bool = false
    var mono: Bool = false

    private var colors: (bg: Color, fg: Color, dot: Color) {
        switch tone {
        case .accent:  return (palette.accentSoft, palette.onAccentSoft, palette.accent)
        case .success: return (palette.successSoft, palette.onSuccessSoft, palette.success)
        case .teal:    return (palette.tealSoft, palette.teal, palette.teal)
        case .warning: return (palette.warningSoft, palette.onWarningSoft, palette.warning)
        case .danger:  return (palette.dangerSoft, palette.danger, palette.danger)
        case .info:    return (palette.infoSoft, palette.info, palette.info)
        case .neutral: return (palette.tile, palette.textSecondary, palette.textTertiary)
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            if showDot {
                Circle()
                    .fill(colors.dot)
                    .frame(width: 6, height: 6)
            }
            Text(L(text))
                .font(mono ? .system(size: 10.5, weight: .semibold, design: .monospaced) : .system(size: 11, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(colors.fg)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(colors.bg)
        .clipShape(Capsule())
    }
}

/// 分组小标题行
struct OciSectionHeader: View {
    let title: String
    var systemImage: String? = nil
    var trailingText: String? = nil
    var trailingAction: (() -> Void)? = nil
    let palette: AppPalette

    var body: some View {
        HStack(spacing: 6) {
            if let icon = systemImage {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.accent)
            }
            Text(L(title))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            Spacer()
            if let trailing = trailingText {
                if let action = trailingAction {
                    Button(action: action) {
                        Text(L(trailing))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(L(trailing))
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                }
            }
        }
        .padding(.horizontal, 2)
    }
}

/// 主操作大按钮
struct OciPrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    var isLoading: Bool = false
    let palette: AppPalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .tint(palette.onAccent)
                        .scaleEffect(0.85)
                } else if let icon = systemImage {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(L(title))
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.onAccent)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(palette.accent)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
    }
}

/// 分段选择器（对齐 Claude 暖白激活滑块与 Classic 深灰激活滑块）
struct OciSegmentedControl<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    var icon: ((Item) -> String?)? = nil
    let palette: AppPalette

    var body: some View {
        HStack(spacing: 3) {
            ForEach(items, id: \.self) { item in
                let isSelected = (selection == item)
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        selection = item
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let ic = icon?(item) {
                            Image(systemName: ic)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        Text(L(title(item)))
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(isSelected ? (palette.isDark ? palette.textPrimary : palette.accent) : palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isSelected ? (palette.isDark ? palette.tileHover : palette.card) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isSelected ? (palette.isDark ? palette.borderStrong : palette.accentBorder) : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.tile)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.border.opacity(0.7), lineWidth: 1)
        )
    }
}

/// 细圆角进度条
struct OciProgressBar: View {
    let ratio: Double
    let tint: Color
    let track: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let clamped = min(1, max(0, ratio))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(track)
                Capsule()
                    .fill(tint)
                    .frame(width: max(height, geo.size.width * clamped))
            }
        }
        .frame(height: height)
    }
}

/// 平滑贝塞尔面积曲线图（用于网络吞吐、7 天探针延迟、流量趋势）
struct SmoothAreaChartView: View {
    let values: [Double]
    var secondaryValues: [Double]? = nil
    let lineColor: Color
    var secondaryColor: Color = .secondary
    let gridColor: Color
    var height: CGFloat = 82

    var body: some View {
        Canvas { ctx, size in
            guard values.count >= 2 else { return }
            let w = size.width
            let h = size.height
            let padTop: CGFloat = 8
            let padBottom: CGFloat = 6
            let usableH = max(10, h - padTop - padBottom)

            // 两条水平虚线网格
            for frac in [0.25, 0.65] {
                var gPath = Path()
                let y = padTop + usableH * frac
                gPath.move(to: CGPoint(x: 0, y: y))
                gPath.addLine(to: CGPoint(x: w, y: y))
                ctx.stroke(gPath, with: .color(gridColor.opacity(0.55)), style: StrokeStyle(lineWidth: 0.9, dash: [3, 3]))
            }

            let allVals = values + (secondaryValues ?? [])
            let rawMin = allVals.min() ?? 0
            let rawMax = allVals.max() ?? 0
            let minV = rawMax > 0 ? max(0, rawMin * 0.82) : 0
            let maxV = rawMax > 0 ? max(rawMax * 1.15, minV + max(rawMax * 0.25, 0.1)) : 1.0

            func makePoints(_ arr: [Double]) -> [CGPoint] {
                arr.enumerated().map { idx, val in
                    let x = w * CGFloat(idx) / CGFloat(max(1, arr.count - 1))
                    let norm = (val - minV) / (maxV - minV)
                    let y = padTop + usableH * CGFloat(1.0 - norm)
                    return CGPoint(x: x, y: y)
                }
            }

            func smoothPath(_ pts: [CGPoint]) -> Path {
                var p = Path()
                guard let first = pts.first else { return p }
                p.move(to: first)
                for i in 1..<pts.count {
                    let prev = pts[i - 1]
                    let curr = pts[i]
                    let midX = (prev.x + curr.x) / 2
                    p.addCurve(to: curr, control1: CGPoint(x: midX, y: prev.y), control2: CGPoint(x: midX, y: curr.y))
                }
                return p
            }

            let pts = makePoints(values)
            let strokePath = smoothPath(pts)

            var fillPath = strokePath
            if let last = pts.last, let first = pts.first {
                fillPath.addLine(to: CGPoint(x: last.x, y: h))
                fillPath.addLine(to: CGPoint(x: first.x, y: h))
                fillPath.closeSubpath()
            }

            ctx.fill(
                fillPath,
                with: .linearGradient(
                    Gradient(colors: [lineColor.opacity(0.26), lineColor.opacity(0.01)]),
                    startPoint: CGPoint(x: 0, y: padTop),
                    endPoint: CGPoint(x: 0, y: h)
                )
            )
            ctx.stroke(strokePath, with: .color(lineColor), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

            if let sec = secondaryValues, sec.count >= 2 {
                let secPath = smoothPath(makePoints(sec))
                ctx.stroke(secPath, with: .color(secondaryColor.opacity(0.85)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [4, 3]))
            }

            if let last = pts.last {
                let glow = CGRect(x: last.x - 6, y: last.y - 6, width: 12, height: 12)
                ctx.fill(Path(ellipseIn: glow), with: .color(lineColor.opacity(0.24)))
                let dot = CGRect(x: last.x - 3.5, y: last.y - 3.5, width: 7, height: 7)
                ctx.fill(Path(ellipseIn: dot), with: .color(lineColor))
            }
        }
        .frame(height: height)
    }
}

/// 顶部悬浮 Toast 提示条
struct OciToastOverlay: View {
    let toast: ToastCenter
    let palette: AppPalette

    var body: some View {
        if let msg = toast.message {
            HStack(spacing: 8) {
                Image(systemName: toast.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(toast.isError ? palette.danger : palette.success)
                Text(L(msg))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.isDark ? Color(hex: "0d1216") : Color(hex: "faf9f5"))
                    .lineLimit(2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(palette.isDark ? Color(hex: "e6edf3") : Color(hex: "24211e"))
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 4)
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

// MARK: - 统一骨架屏、延迟微加载与标准空状态组件（适配 Claude / Classic 深浅四套主题）

/// 柔和呼吸脉动修饰器：延迟 120ms 启动呼吸动画（命中后端缓存秒回时零闪烁），并遵循系统减弱动态效果偏好
private struct OciSkeletonPulseModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed: Bool = false

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion ? 0.72 : (dimmed ? 0.45 : 0.92))
            .task {
                guard !reduceMotion else { return }
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    dimmed = true
                }
            }
    }
}

extension View {
    /// 启用统一柔和呼吸骨架动效
    func ociSkeletonPulse() -> some View {
        modifier(OciSkeletonPulseModifier())
    }
}

/// 基础圆角骨架条
struct OciSkeletonBlock: View {
    var width: CGFloat? = nil
    var height: CGFloat = 13
    var cornerRadius: CGFloat = 6
    let palette: AppPalette

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(palette.isDark ? palette.tileHover : palette.tile)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .ociSkeletonPulse()
    }
}

/// KPI 网格等高骨架占位（用于概览四宫格、代理池三格统计卡等）
struct OciSkeletonKpiGrid: View {
    var columns: Int = 2
    var count: Int = 4
    let palette: AppPalette

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: max(1, columns))
    }

    var body: some View {
        LazyVGrid(columns: gridColumns, spacing: 10) {
            ForEach(0..<max(1, count), id: \.self) { _ in
                OciCard(palette: palette, padding: 13) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            OciSkeletonBlock(width: 58, height: 11, cornerRadius: 5, palette: palette)
                            Spacer()
                            OciSkeletonBlock(width: 22, height: 22, cornerRadius: 7, palette: palette)
                        }
                        OciSkeletonBlock(width: 82, height: 24, cornerRadius: 7, palette: palette)
                        OciSkeletonBlock(width: 96, height: 10, cornerRadius: 5, palette: palette)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// 列表卡片等高骨架占位（贴合实例卡、租户卡、抢机任务卡、通知/探针卡高度）
struct OciSkeletonCardList: View {
    var count: Int = 3
    var lineCount: Int = 3
    var showActionRow: Bool = false
    let palette: AppPalette

    var body: some View {
        VStack(spacing: 11) {
            ForEach(0..<max(1, count), id: \.self) { idx in
                OciCard(palette: palette, padding: 14) {
                    VStack(alignment: .leading, spacing: 11) {
                        HStack(spacing: 10) {
                            OciSkeletonBlock(width: 34, height: 34, cornerRadius: 10, palette: palette)
                            VStack(alignment: .leading, spacing: 6) {
                                OciSkeletonBlock(width: idx.isMultiple(of: 2) ? 148 : 124, height: 14, palette: palette)
                                OciSkeletonBlock(width: idx.isMultiple(of: 2) ? 104 : 132, height: 10.5, palette: palette)
                            }
                            Spacer()
                            OciSkeletonBlock(width: 54, height: 22, cornerRadius: 11, palette: palette)
                        }

                        if lineCount > 0 {
                            OciRecessedBox(palette: palette, padding: 10) {
                                VStack(alignment: .leading, spacing: 7) {
                                    ForEach(0..<lineCount, id: \.self) { lineIdx in
                                        OciSkeletonBlock(
                                            width: lineIdx == lineCount - 1 ? 140 : nil,
                                            height: 11,
                                            cornerRadius: 5,
                                            palette: palette
                                        )
                                    }
                                }
                            }
                        }

                        if showActionRow {
                            HStack(spacing: 8) {
                                OciSkeletonBlock(height: 32, cornerRadius: 9, palette: palette)
                                OciSkeletonBlock(height: 32, cornerRadius: 9, palette: palette)
                                OciSkeletonBlock(width: 72, height: 32, cornerRadius: 9, palette: palette)
                            }
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// 列表行/进度条等高骨架卡（用于配额、账单、审计、日志、区域热度、DNS 记录等，消除卡片高度抖动）
struct OciSkeletonQuotaRows: View {
    var count: Int = 4
    var headerHint: String? = nil
    let palette: AppPalette

    var body: some View {
        OciCard(palette: palette, padding: 14) {
            VStack(alignment: .leading, spacing: 13) {
                if let hint = headerHint, !hint.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(palette.accent)
                        Text(L(hint))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                        Spacer()
                    }
                    Divider().overlay(palette.border)
                }

                ForEach(0..<max(1, count), id: \.self) { idx in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            OciSkeletonBlock(width: idx.isMultiple(of: 2) ? 136 : 112, height: 12.5, palette: palette)
                            Spacer()
                            OciSkeletonBlock(width: 56, height: 12, palette: palette)
                        }
                        OciSkeletonBlock(height: 6, cornerRadius: 3, palette: palette)
                    }
                    if idx < max(1, count) - 1 {
                        Divider().overlay(palette.border.opacity(0.65))
                    }
                }
            }
        }
    }
}

/// 延迟显现内联微加载指示器（用于已有数据时的静默保鲜刷新，快请求 < delayMs 时完全不闪烁）
struct OciDelayedInlineSpinner: View {
    let isActive: Bool
    var text: String? = nil
    var delayMs: Int = 120
    let palette: AppPalette

    @State private var visible: Bool = false

    var body: some View {
        Group {
            if visible {
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(palette.accent)
                    if let text, !text.isEmpty {
                        Text(L(text))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: visible)
        .task(id: isActive) {
            if !isActive {
                visible = false
                return
            }
            try? await Task.sleep(for: .milliseconds(max(0, delayMs)))
            guard !Task.isCancelled, isActive else { return }
            visible = true
        }
    }
}

/// 统一标准空状态卡片（清晰区分于首屏骨架态，支持可选主操作按钮）
struct OciEmptyStateCard: View {
    let systemImage: String
    let title: String
    let subtitle: String
    var actionTitle: String? = nil
    var actionSystemImage: String? = nil
    let palette: AppPalette
    var action: (() -> Void)? = nil

    var body: some View {
        OciCard(palette: palette, padding: 22) {
            VStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(palette.textTertiary)
                    .frame(width: 46, height: 46)
                    .background(palette.tile)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                Text(L(title))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.center)

                Text(L(subtitle))
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)

                if let actionTitle, let action {
                    Button(action: action) {
                        HStack(spacing: 6) {
                            if let icon = actionSystemImage {
                                Image(systemName: icon)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            Text(L(actionTitle))
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.onAccentSoft)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(palette.accentSoft)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.accentBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}
