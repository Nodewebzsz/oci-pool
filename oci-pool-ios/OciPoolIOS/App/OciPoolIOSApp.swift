import SwiftUI

/// OCI-Pool iOS 原生应用入口（支持 Claude / 经典双主题、全量 20 屏原型路由与模拟器验收启动参数）
@main
struct OciPoolIOSApp: App {
    @State private var appearance = AppearanceStore()
    @State private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            RootContentView(session: session, appearance: appearance)
                .onAppear {
                    session.applyLaunchArguments(ProcessInfo.processInfo.arguments, appearance: appearance)
                }
                .task {
                    await session.bootstrapIfNeeded()
                }
        }
    }
}

/// 根视图：响应系统深浅色与用户偏好，分发认证态与主控制台
struct RootContentView: View {
    let session: AppSession
    let appearance: AppearanceStore
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let palette = appearance.palette(for: systemScheme)
        ZStack(alignment: .top) {
            Group {
                switch session.authStage {
                case .login:
                    if session.isRestoringSession {
                        SessionRestoreTransitionView(session: session, palette: palette)
                            .transition(.opacity)
                    } else {
                        LoginView(session: session, appearance: appearance, palette: palette)
                            .transition(.opacity)
                    }
                case .twoFactor(let username, _, _, let factorConfig):
                    TwoFactorVerifyView(username: username, factorConfig: factorConfig, session: session, appearance: appearance, palette: palette)
                case .authenticated:
                    MainTabShellView(session: session, appearance: appearance, palette: palette)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: session.isRestoringSession)

            OciToastOverlay(toast: session.toast, palette: palette)
        }
        .preferredColorScheme(appearance.mode.preferredColorScheme)
        .environment(\.locale, appearance.locale.foundationLocale)
    }
}

/// 冷启动 30 天免登欢迎过渡页（严格对齐 Stitch 01b 终稿，支持 Claude / 经典双风格与减弱动效）
private struct SessionRestoreTransitionView: View {
    let session: AppSession
    let palette: AppPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false
    @State private var barSlide = false

    private var endpointText: String {
        let trimmed = session.serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "https://oci.example.com" : trimmed
    }

    private var latencyBadgeText: String {
        if session.endpointLatencyMs > 0 {
            return "\(session.endpointLatencyMs)ms"
        }
        return endpointText.lowercased().hasPrefix("https://") ? "HTTPS" : "HTTP"
    }

    var body: some View {
        ZStack {
            // 1. 纯净画布 + 柔和双色环境光晕
            palette.canvas.ignoresSafeArea()

            GeometryReader { geo in
                let maxDim = max(geo.size.width, geo.size.height)
                ZStack {
                    RadialGradient(
                        colors: [palette.accent.opacity(0.14), .clear],
                        center: UnitPoint(x: 0.22, y: 0.24),
                        startRadius: 6,
                        endRadius: maxDim * 0.48
                    )
                    RadialGradient(
                        colors: [palette.teal.opacity(0.10), .clear],
                        center: UnitPoint(x: 0.78, y: 0.76),
                        startRadius: 6,
                        endRadius: maxDim * 0.48
                    )
                    RadialGradient(
                        colors: [palette.accent.opacity(0.08), .clear],
                        center: UnitPoint(x: 0.50, y: 0.44),
                        startRadius: 6,
                        endRadius: maxDim * 0.52
                    )
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // 2. 垂直中轴主视觉与底部版本脚注
            VStack(spacing: 0) {
                Spacer()

                VStack(spacing: 0) {
                    // 76×76 官方 PoolBrandMark + 柔和双圈同心圆角光环
                    ZStack {
                        RoundedRectangle(cornerRadius: 31, style: .continuous)
                            .stroke(palette.accent, lineWidth: 1)
                            .frame(width: 108, height: 108)
                            .opacity(breathe ? 0.22 : 0.14)
                            .scaleEffect(breathe ? 1.03 : 1.0)

                        RoundedRectangle(cornerRadius: 25, style: .continuous)
                            .stroke(palette.accent, lineWidth: 1.25)
                            .frame(width: 92, height: 92)
                            .opacity(breathe ? 0.44 : 0.32)
                            .scaleEffect(breathe ? 1.02 : 1.0)

                        BrandMarkView(palette: palette, size: 76)
                            .shadow(
                                color: Color.black.opacity(palette.isDark ? 0.52 : 0.14),
                                radius: palette.isDark ? 18 : 14,
                                x: 0,
                                y: 8
                            )
                    }
                    .frame(width: 108, height: 108)

                    Text("OCI-POOL")
                        .font(.system(size: 24, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .padding(.top, 14)

                    Text(L("欢迎回来，") + AppSession.maskedUsername(session.username))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .padding(.top, 8)

                    Text(L("30 天安全免登已生效 · 多租户池化运维平台"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.top, 4)

                    // 184×3pt 强调色流光进度条
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.tile)
                            .frame(width: 184, height: 3)

                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [palette.accent.opacity(0.82), palette.accent],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 106, height: 3)
                            .offset(x: reduceMotion ? 0 : (barSlide ? 110 : -74))
                    }
                    .frame(width: 184, height: 3)
                    .clipShape(Capsule())
                    .padding(.top, 24)

                    Text(L(session.restoreStatusText))
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.top, 14)

                    // 单枚精致圆角端点胶囊（含延迟徽标）
                    HStack(spacing: 8) {
                        Circle()
                            .fill(palette.teal)
                            .frame(width: 7, height: 7)
                            .shadow(color: palette.teal.opacity(0.32), radius: 3, x: 0, y: 0)

                        Text(endpointText)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Text(latencyBadgeText)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.onSuccessSoft)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(palette.successSoft)
                            .clipShape(Capsule())
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .frame(height: 36)
                    .padding(.leading, 14)
                    .padding(.trailing, 10)
                    .background(palette.card)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                    .shadow(color: Color.black.opacity(palette.isDark ? 0.28 : 0.04), radius: 8, x: 0, y: 2)
                    .padding(.top, 22)

                    // 轻量次级文字逃生入口
                    Button {
                        session.cancelSessionRestore()
                    } label: {
                        HStack(spacing: 4) {
                            Text(L("切换服务端或返回登录"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.textSecondary)
                            Text("›")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.accent)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 10)
                }
                .padding(.horizontal, 28)

                Spacer()

                Text("OCI-POOL iOS · \(AppVersion.current)")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textSecondary.opacity(0.72))
                    .lineLimit(1)
                    .padding(.bottom, 10)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                breathe = true
            }
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: false)) {
                barSlide = true
            }
        }
    }
}
