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
