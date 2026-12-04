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
                        SessionRestoreTransitionView(serverURL: session.serverURL, palette: palette)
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

/// 冷启动免登会话恢复过渡页（消除 Remember-Me 验证期间先闪现登录输入框的问题）
private struct SessionRestoreTransitionView: View {
    let serverURL: String
    let palette: AppPalette

    var body: some View {
        ZStack {
            palette.canvas.ignoresSafeArea()
            VStack(spacing: 16) {
                BrandMarkView(palette: palette, size: 54)
                    .shadow(color: palette.accent.opacity(0.18), radius: 14, x: 0, y: 6)

                VStack(spacing: 6) {
                    Text("OCI-Pool")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(palette.textPrimary)

                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(palette.accent)
                        Text(L("正在验证并恢复安全会话…"))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                }

                let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "network")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.teal)
                        Text(trimmed)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.card)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                    .padding(.horizontal, 28)
                }
            }
        }
    }
}
