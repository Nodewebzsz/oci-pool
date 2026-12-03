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
                    LoginView(session: session, appearance: appearance, palette: palette)
                case .twoFactor(let username, _, _, let factorConfig):
                    TwoFactorVerifyView(username: username, factorConfig: factorConfig, session: session, appearance: appearance, palette: palette)
                case .authenticated:
                    MainTabShellView(session: session, appearance: appearance, palette: palette)
                }
            }

            OciToastOverlay(toast: session.toast, palette: palette)
        }
        .preferredColorScheme(appearance.mode.preferredColorScheme)
        .environment(\.locale, appearance.locale.foundationLocale)
    }
}
