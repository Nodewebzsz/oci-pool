import SwiftUI
import CoreGraphics

/// OCI-POOL 品牌云朵 + 三层资源叠片几何路径（与 Web favicon.svg / Mac BrandGeometry 完全一致）
enum BrandGeometry {
    static func cloud(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 20, y: 44))
        path.addLine(to: CGPoint(x: 18, y: 44))
        path.addCurve(to: CGPoint(x: 9, y: 35), control1: CGPoint(x: 13.03, y: 44), control2: CGPoint(x: 9, y: 39.97))
        path.addCurve(to: CGPoint(x: 17, y: 26.06), control1: CGPoint(x: 9, y: 30.4), control2: CGPoint(x: 12.45, y: 26.6))
        path.addCurve(to: CGPoint(x: 30.7, y: 13), control1: CGPoint(x: 17.8, y: 18.7), control2: CGPoint(x: 23.2, y: 13))
        path.addCurve(to: CGPoint(x: 44, y: 24), control1: CGPoint(x: 37.6, y: 13), control2: CGPoint(x: 42.8, y: 17.5))
        path.addCurve(to: CGPoint(x: 54.95, y: 33.8), control1: CGPoint(x: 50, y: 23.6), control2: CGPoint(x: 54.95, y: 28.2))
        path.addCurve(to: CGPoint(x: 46, y: 43.8), control1: CGPoint(x: 54.95, y: 38.8), control2: CGPoint(x: 51, y: 43.8))
        path.addLine(to: CGPoint(x: 44, y: 43.8))
        return scaled(path, in: rect)
    }

    static func resourceDiamond(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 32, y: 30))
        path.addLine(to: CGPoint(x: 43, y: 36))
        path.addLine(to: CGPoint(x: 32, y: 42))
        path.addLine(to: CGPoint(x: 21, y: 36))
        path.closeSubpath()
        return scaled(path, in: rect)
    }

    static func stackLayers(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        for level in [CGFloat(42), CGFloat(49)] {
            path.move(to: CGPoint(x: 22, y: level))
            path.addLine(to: CGPoint(x: 32, y: level + 5.5))
            path.addLine(to: CGPoint(x: 42, y: level))
        }
        return scaled(path, in: rect)
    }

    private static func scaled(_ path: CGPath, in rect: CGRect) -> CGPath {
        var transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / 64, y: rect.height / 64)
        return path.copy(using: &transform) ?? path
    }
}

/// 矢量品牌标志组件（自动适配 Claude 暖炭黑 + 陶土橙 / Classic 深空黑 + 经典绿）
struct BrandMarkView: View {
    let palette: AppPalette
    var size: CGFloat = 28

    private var cornerRadius: CGFloat { size * (17.0 / 64.0) }
    private var strokeWidth: CGFloat { max(1.4, size * (3.6 / 64.0)) }

    var body: some View {
        let bg = palette.style == .claude ? Color(hex: "26231f") : Color(hex: "0d1216")
        let border = palette.style == .claude ? Color(hex: "faf9f5").opacity(0.18) : palette.accent.opacity(0.35)
        let cloudColor = Color(hex: palette.style == .claude ? "faf9f5" : "e6edf3")
        let stackColor = palette.accent

        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(bg)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(border, lineWidth: max(1, size * 0.025))
                )

            Canvas { ctx, canvasSize in
                let rect = CGRect(origin: .zero, size: canvasSize)
                let strokeStyle = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)

                ctx.stroke(Path(BrandGeometry.cloud(in: rect)), with: .color(cloudColor), style: strokeStyle)
                ctx.fill(Path(BrandGeometry.resourceDiamond(in: rect)), with: .color(stackColor))
                ctx.stroke(Path(BrandGeometry.stackLayers(in: rect)), with: .color(stackColor), style: strokeStyle)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(L("OCI-POOL 云资源池"))
    }
}
