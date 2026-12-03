import SwiftUI
import AppKit

private struct LanguagesGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let scaleX = rect.width / 24
        let scaleY = rect.height / 24
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * scaleX, y: y * scaleY)
        }

        var path = Path()
        path.move(to: point(5, 8))
        path.addLine(to: point(11, 14))
        path.move(to: point(4, 14))
        path.addLine(to: point(10, 8))
        path.addLine(to: point(12, 5))
        path.move(to: point(2, 5))
        path.addLine(to: point(14, 5))
        path.move(to: point(7, 2))
        path.addLine(to: point(8, 2))
        path.move(to: point(22, 22))
        path.addLine(to: point(17, 12))
        path.addLine(to: point(12, 22))
        path.move(to: point(14, 18))
        path.addLine(to: point(20, 18))
        return path
    }
}

/// Web-parity top bar (`header.ftl` + `header.js`).
/// Dropdown panels are rendered by `TopNavDropdownOverlay` (in-window), not system popover.
struct TopNavView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigation: NavigationState
    @EnvironmentObject private var appearance: AppearanceController
    @EnvironmentObject private var header: HeaderViewModel
    @EnvironmentObject private var chrome: TopNavChromeState
    @Environment(\.colorScheme) private var colorScheme

    private var dark: Bool { appearance.isDarkEffective || colorScheme == .dark }

    @State private var nowText = ""
    private let clockTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                sidebarToggle
                engineStatus
            }
            .layoutPriority(1)

            Spacer(minLength: 12)

            trailingActions
        }
        .padding(.horizontal, 16)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .frame(height: 52)
        .background(AppTheme.topNavBg(dark))
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(AppTheme.border(dark).opacity(0.8)),
            alignment: .bottom
        )
        .onAppear {
            header.start()
            nowText = Self.clockFormatter.string(from: Date())
        }
        .onDisappear {
            header.stop()
        }
        .onReceive(clockTimer) { _ in
            nowText = Self.clockFormatter.string(from: Date())
        }
        .sheet(isPresented: $header.showMessageCenterSheet) {
            MessageCenterSheet(header: header, dark: dark)
                .environmentObject(appearance)
        }
        .sheet(isPresented: $header.showEngineStatus) {
            EngineStatusSheet(header: header, dark: dark)
                .environmentObject(appearance)
        }
        .sheet(isPresented: $header.showAsset) {
            AssetAnalysisSheet(header: header, dark: dark)
                .environmentObject(appearance)
        }
        .sheet(isPresented: $header.showAbout) {
            AboutSheet(header: header, dark: dark)
                .environmentObject(appearance)
                .environmentObject(session)
        }
        .sheet(isPresented: $header.showUpdateProgress) {
            VersionUpdateProgressSheet(header: header, dark: dark)
                .environmentObject(appearance)
        }
    }

    // MARK: - Left

    private var sidebarToggle: some View {
        Button(action: {
            chrome.close()
            navigation.sidebarCollapsed.toggle()
        }) {
            Image(systemName: navigation.sidebarCollapsed ? "sidebar.left" : "sidebar.leading")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AppTheme.navIcon(dark))
                .frame(width: 36, height: 36)
                .background(circleBg(highlight: navigation.sidebarCollapsed))
        }
        .buttonStyle(PlainButtonStyle())
        .help(L(navigation.sidebarCollapsed ? "展开侧栏（⌘⌥S）" : "收起侧栏（⌘⌥S）"))
    }

    // Web topbar 引擎状态 pill：点击弹出抢机引擎控制面板（/boot/engine/status|pause|resume）
    private var engineStatus: some View {
        let running = header.engineStatus.running
        let tint = running ? AppTheme.success : AppTheme.danger
        return Button(action: {
            chrome.close()
            header.openEngineControl()
        }) {
            HStack(spacing: 8) {
                if running {
                    PulseDotView(color: tint)
                } else {
                    Circle().fill(tint).frame(width: 7, height: 7)
                }
                Text(L("抢机引擎"))
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.navIcon(dark))
                Text(L(running ? "运行中" : "已暂停"))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(tint)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(running ? AppTheme.sidebarBg(dark).opacity(0.6) : AppTheme.dangerSoft(dark))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(running ? AppTheme.border(dark) : AppTheme.danger.opacity(0.6), lineWidth: 1)
            )
            .fixedSize()
        }
        .buttonStyle(PlainButtonStyle())
        .help(L("查看抢机引擎运行状态、线程池与暂停/恢复控制"))
    }

    // MARK: - Right

    private var trailingActions: some View {
        HStack(spacing: 10) {
            clockChip
            languageButton
            themeMenuButton
            accentSwitcher
            densityToggle
            privacyMaskButton
            messageButton
            userButton
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// 全局隐私脱敏一键开关（联动租户/实例/配额/详情）
    private var privacyMaskButton: some View {
        let masked = session.isPrivacyMasked
        return Button(action: {
            header.closeMessages()
            session.togglePrivacyMask()
        }) {
            Image(systemName: masked ? "eye.slash" : "eye")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(masked ? AppTheme.sidebarActive : AppTheme.navIcon(dark))
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(masked ? AppTheme.sidebarActive.opacity(0.14) : AppTheme.sidebarBg(dark).opacity(0.6))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(masked ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1)
                )
        }
        .buttonStyle(PlainButtonStyle())
        .fixedSize()
        .help(L(masked ? "隐私脱敏已开启（点击显示完整名称）" : "隐私脱敏已关闭（点击开启全局脱敏）"))
    }

    // Web topbar: 时钟 · 实时时间(每秒刷新) — 无背景,仅图标+mono 文本
    private var clockChip: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(AppTheme.navIcon(dark).opacity(0.75))
            Text(L(nowText))
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundColor(AppTheme.navIcon(dark))
        }
        .fixedSize()
    }

    // Web topbar: 语言切换（图标 + 当前语言文本）— 一键 中文↔English
    private var languageButton: some View {
        Button(action: {
            header.closeMessages()
            header.toggleLocale()
        }) {
            HStack(spacing: 6) {
                LanguagesGlyph()
                    .stroke(style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                    .frame(width: 14, height: 14)
                Text(L(langShortTitle))
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .tracking(0.3)
            }
            .foregroundColor(AppTheme.navIcon(dark))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(AppTheme.sidebarBg(dark).opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(AppTheme.border(dark), lineWidth: 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .help(L("语言"))
    }

    private var themeMenuButton: some View {
        Button(action: {
            header.closeMessages()
            chrome.toggle(.theme)
        }) {
            Image(systemName: themeIcon)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(AppTheme.navIcon(dark))
                .frame(width: 30)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(chrome.open == .theme ? AppTheme.sidebarHover(dark) : AppTheme.sidebarBg(dark).opacity(0.6))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(chrome.open == .theme ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1)
                )
        }
        .buttonStyle(PlainButtonStyle())
        .fixedSize()
        .help(L("主题"))
    }

    // Web topbar: 强调色 5 点切换 · 调色板按钮 + popover 色板
    private var accentSwitcher: some View {
        Button {
            header.closeMessages()
            chrome.toggle(.accent)
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "paintpalette")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.sidebarActive)
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(chrome.open == .accent ? AppTheme.sidebarHover(dark) : AppTheme.sidebarBg(dark).opacity(0.6))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(chrome.open == .accent ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1)
                    )
                Circle()
                    .fill(AppTheme.sidebarActive)
                    .frame(width: 7, height: 7)
                    .padding(3)
            }
            .frame(width: 30, height: 30)
        }
        .buttonStyle(PlainButtonStyle())
        .help(L("强调色"))
    }

    // Web topbar: 信息密度 紧凑/舒适 一键切换
    private var densityToggle: some View {
        Button {
            header.closeMessages()
            chrome.close()
            appearance.density = appearance.density == .compact ? .comfortable : .compact
        } label: {
            MenuGlyph(name: appearance.density == .compact ? "rows-3" : "rows-2", size: 15, color: AppTheme.navIcon(dark))
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(AppTheme.sidebarBg(dark).opacity(0.6))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(AppTheme.border(dark), lineWidth: 1)
                )
        }
        .buttonStyle(PlainButtonStyle())
        .help(L("信息密度: \(appearance.density.title) · 点击切换到 \(appearance.density == .compact ? DensityMode.comfortable.title : DensityMode.compact.title)"))
    }

    private var messageButton: some View {
        Button(action: {
            if chrome.open == .notifications {
                chrome.close()
                header.closeMessages()
            } else {
                chrome.open = .notifications
                header.openMessages()
            }
        }) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "bell")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(chrome.open == .notifications ? AppTheme.orange : AppTheme.navIcon(dark))
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(chrome.open == .notifications ? AppTheme.sidebarHover(dark) : AppTheme.sidebarBg(dark).opacity(0.6))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(chrome.open == .notifications ? AppTheme.orange : AppTheme.border(dark), lineWidth: 1)
                    )
                if header.unreadCount > 0 {
                    Circle()
                        .fill(AppTheme.orange)
                        .frame(width: 7, height: 7)
                        .padding(.top, 4)
                        .padding(.trailing, 5)
                }
            }
            .frame(width: 30, height: 30)
        }
        .buttonStyle(PlainButtonStyle())
        .help(L(header.unreadCount > 0 ? "通知 · \(header.unreadCount) 条未读" : "通知"))
    }

    private var userButton: some View {
        Button(action: {
            header.closeMessages()
            chrome.toggle(.user)
            if chrome.open == .user {
                Task { await header.loadAsset() }
            }
        }) {
            HStack(spacing: 6) {
                ZStack {
                    // Web UserAvatar：26px linear-gradient(135deg, accent, cyan) 底 + 深色字
                    Circle()
                        .fill(LinearGradient(
                            gradient: Gradient(colors: [AppTheme.brand(dark), AppTheme.isClaude ? AppTheme.brand(dark) : Color(hex: "2fd0cc")]),
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        ))
                        .frame(width: 26, height: 26)
                    Text(L(avatarLetter))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(AppTheme.isClaude ? .white : Color(hex: "0e2a22"))
                        .tracking(-0.2)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(AppTheme.navIcon(dark).opacity(0.7))
                    .rotationEffect(.degrees(chrome.open == .user ? 180 : 0))
            }
            .padding(.leading, 4)
            .padding(.trailing, 6)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(chrome.open == .user ? AppTheme.sidebarHover(dark) : Color.clear)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .help(L("账号菜单"))
    }

    private var themeIcon: String {
        switch appearance.mode {
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        case .system: return "desktopcomputer"
        }
    }

    private var langShortTitle: String {
        header.locale == .enUS ? "EN" : "中"
    }

    private var avatarLetter: String {
        let name = session.username
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return "A" }
        let parts = normalized.split { c in
            c == " " || c == "." || c == "_" || c == "-"
        }.filter { !$0.isEmpty }
        if parts.count > 1 {
            return (String(parts[0].prefix(1)) + String(parts[1].prefix(1))).uppercased()
        }
        return String(normalized.prefix(2)).uppercased()
    }

    private func circleBg(highlight: Bool) -> some View {
        Circle()
            .fill(
                highlight
                    ? AppTheme.sidebarActive.opacity(0.22)
                    : Color.white.opacity(dark ? 0.06 : 0.22)
            )
    }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()
}

// MARK: - User dropdown panel (web structure)

struct UserDropdownPanel: View {
    var dark: Bool
    var username: String
    var levelTitle: String
    var level: Int
    var cloudProvider: Int
    var onAsset: () -> Void
    var onCloud: (Int, String) -> Void
    var onAbout: () -> Void
    var onLogout: () -> Void

    private var textPrimary: Color {
        dark ? Color.white.opacity(0.92) : Color(hex: "111827")
    }

    private var textMuted: Color {
        dark ? Color.white.opacity(0.5) : Color(hex: "6b7280")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            userHeader
            VStack(alignment: .leading, spacing: 0) {
                menuRow(
                    icon: "chart.pie.fill",
                    title: "资产分析",
                    trailing: "L\(max(1, min(level, 9)))",
                    action: onAsset
                )
                divider
                Text(L("切换云厂商"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(textMuted)
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                    .padding(.bottom, 3)
                menuRow(
                    icon: "cloud",
                    title: "Oracle Cloud",
                    selected: cloudProvider == 1,
                    action: { onCloud(1, "Oracle Cloud") }
                )
                menuRow(
                    icon: "globe",
                    title: "Google Cloud",
                    trailing: "待开发",
                    trailingColor: textMuted,
                    trailingBg: dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06),
                    selected: false,
                    action: { onCloud(2, "Google Cloud") }
                )
                divider
                menuRow(icon: "info.circle", title: "关于", action: onAbout)
                menuRow(icon: "arrow.right.square", title: "退出登录", danger: true, action: onLogout)
            }
            .padding(4)
        }
        .frame(width: 250)
        .background(dark ? Color(hex: "2a2f36") : Color.white)
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private var userHeader: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(AppTheme.sidebarActive.opacity(0.25))
                    .frame(width: 36, height: 36)
                Text(L(avatarLetters))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(AppTheme.sidebarActive)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(L("欢迎，\(username.isEmpty ? "Admin" : username)"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(textPrimary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 9, weight: .semibold))
                    Text(L("超级管理员"))
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .foregroundColor(AppTheme.sidebarActive)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(AppTheme.sidebarActive.opacity(0.14))
                )
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(dark ? Color(hex: "252a31") : Color(hex: "f5f7fa"))
        .overlay(
            Rectangle()
                .fill(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08))
                .frame(height: 1),
            alignment: .bottom
        )
    }

    private var divider: some View {
        Rectangle()
            .fill(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08))
            .frame(height: 1)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
    }

    private func menuRow(
        icon: String,
        title: String,
        trailing: String? = nil,
        trailingColor: Color? = nil,
        trailingBg: Color? = nil,
        selected: Bool = false,
        danger: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(danger ? AppTheme.danger : (selected ? AppTheme.sidebarActive : textMuted))
                    .frame(width: 14)
                Text(L(title))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(danger ? AppTheme.danger : textPrimary)
                Spacer(minLength: 0)
                if let trailing = trailing {
                    Text(L(trailing))
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(trailingColor ?? AppTheme.sidebarActive)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(trailingBg ?? AppTheme.sidebarActive.opacity(0.14))
                        )
                } else if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(AppTheme.sidebarActive)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var avatarLetters: String {
        let normalized = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return "A" }
        let parts = normalized.split { " ._-".contains($0) }
        if parts.count > 1 {
            return (String(parts[0].prefix(1)) + String(parts[1].prefix(1))).uppercased()
        }
        return String(normalized.prefix(2)).uppercased()
    }
}

// MARK: - Asset analysis

private struct AssetAnalysisSheet: View {
    @ObservedObject var header: HeaderViewModel
    var dark: Bool
    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("云资产报告"))
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button(action: { presentationMode.wrappedValue.dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(16)

            if header.assetLoading {
                Spacer()
                HStack { Spacer(); ProgressView(L("加载中…")); Spacer() }
                Spacer()
            } else if let err = header.assetError {
                Spacer()
                Text(L(err)).foregroundColor(.red).padding()
                Button(L("重试")) { Task { await header.loadAsset() } }
                    .padding()
                Spacer()
            } else if let a = header.asset {
                let lvl = a.computedLevel
                let cfg = AssetAnalysis.levelConfig(lvl)
                HStack(alignment: .center, spacing: 0) {
                    VStack(spacing: 10) {
                        Text("ACCOUNT LEVEL")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(AppTheme.sidebarText(dark))
                        HStack(spacing: 6) {
                            Image(systemName: cfg.icon)
                            Text(L(a.levelTitle.isEmpty ? cfg.name : a.levelTitle))
                                .font(.system(size: 13, weight: .bold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AppTheme.sidebarActive.opacity(0.16)))
                        Text(L("Scale: Lvl.\(lvl)"))
                            .font(.system(size: 11))
                            .foregroundColor(AppTheme.sidebarText(dark))
                    }
                    .frame(width: 180)
                    .padding(16)
                    .background(dark ? Color(hex: "1e2124") : Color(hex: "f8f9fa"))

                    HStack(spacing: 0) {
                        metric("账号总数", "\(a.totalCount)", nil)
                        metric("升级账号", "\(a.upgradeCount)", Color(hex: "2196f3"))
                        metric("免费额度", "\(a.freeCount)", nil)
                        metric("账户费用", a.totalCost, Color(hex: "22d3ee"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(AppTheme.border(dark), lineWidth: 1)
                )
                .cornerRadius(8)
                .padding(16)

                Spacer()
                HStack {
                    Spacer()
                    Button(L("关闭报告")) { presentationMode.wrappedValue.dismiss() }
                        .buttonStyle(PlainButtonStyle())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(AppTheme.sidebarActive))
                        .foregroundColor(.white)
                }
                .padding(16)
            } else {
                Spacer()
                Text(L("暂无数据")).padding()
                Spacer()
            }
        }
        .frame(width: 720, height: 360)
        .background(dark ? Color(hex: "22262b") : Color.white)
    }

    private func metric(_ title: String, _ value: String, _ color: Color?) -> some View {
        VStack(spacing: 8) {
            Text(L(title))
                .font(.system(size: 12))
                .foregroundColor(AppTheme.sidebarText(dark))
            Text(L(value))
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(color ?? (dark ? Color.white.opacity(0.9) : Color.primary))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - About（Mac 客户端版本，不走 Web jar 更新）

private struct AboutSheet: View {
    @ObservedObject var header: HeaderViewModel
    var dark: Bool
    @EnvironmentObject private var session: AppSession
    @Environment(\.presentationMode) private var presentationMode

    @State private var copied = false
    @State private var zoomImage: NSImage?

    private let trc20 = "0x9d724717a27975521974b5eafd244c07f36fcf78"
    private let githubURL = "https://github.com/Nodewebzsz/oci-pool"
    private let telegramURL = "https://t.me/xcwebThree"
    private let releasesURL = "https://github.com/Nodewebzsz/oci-pool/releases"

    private var currentVersion: String {
        header.version.currentDisplay
    }

    private var latestVersion: String {
        header.version.latestDisplay
    }

    private var surface: Color { dark ? Color(hex: "1e2430") : Color.white }
    private var surface2: Color { dark ? Color(hex: "252d3d") : Color(hex: "f8fafc") }
    private var border: Color { dark ? Color(hex: "2e3a4e") : Color(hex: "edf2f7") }
    private var textPrimary: Color { dark ? Color(hex: "e2e8f0") : Color(hex: "0f172a") }
    private var textMuted: Color { dark ? Color(hex: "6b7fa3") : Color(hex: "94a3b8") }
    private var textSecondary: Color { dark ? Color(hex: "94a3b8") : Color(hex: "475569") }
    private var donateBg: Color { dark ? Color(hex: "161e2e") : Color(hex: "f1f5f9") }
    private var cardBg: Color { dark ? Color(hex: "252d3d") : Color.white }
    private var pillBg: Color { dark ? Color(hex: "2e3a4e") : Color(hex: "f1f5f9") }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                topSection
                linksRow
                donateSection
            }
            .background(surface)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(
                RoundedRectangle(cornerRadius: 22)
                    .stroke(border.opacity(0.9), lineWidth: 1)
            )

            // close button (top-right)
            VStack {
                HStack {
                    Spacer()
                    Button(action: { presentationMode.wrappedValue.dismiss() }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(textSecondary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(dark ? Color(hex: "2a3144") : Color(hex: "f1f5f9")))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .help(L("关闭"))
                    .padding(16)
                }
                Spacer()
            }

            if let img = zoomImage {
                Color.black.opacity(0.88)
                    .edgesIgnoringSafeArea(.all)
                    .onTapGesture { zoomImage = nil }
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 420, maxHeight: 420)
                    .cornerRadius(12)
                    .onTapGesture { zoomImage = nil }
                    .help(L("点击关闭预览"))
            }
        }
        .frame(width: 720, height: 510)
        .background(surface)
        .onAppear {
            Task { await header.checkVersion() }
        }
    }

    // MARK: Top — brand + version

    private var topSection: some View {
        HStack(alignment: .center, spacing: 28) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(
                            LinearGradient(
                                gradient: Gradient(colors: [
                                    Color(hex: "e0f2fe"),
                                    Color(hex: "bae6fd")
                                ]),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundColor(Color(hex: "0ea5e9"))
                }
                .frame(width: 64, height: 64)
                .shadow(color: Color(hex: "0ea5e9").opacity(0.25), radius: 8, x: 0, y: 4)

                VStack(alignment: .leading, spacing: 4) {
                    Text("OCI-POOL")
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundColor(textPrimary)
                    Text("Created by nodewebzsz")
                        .font(.system(size: 12))
                        .foregroundColor(textMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 10) {
                HStack(spacing: 0) {
                    versionItem(label: "当前 Mac", value: currentVersion, showTag: true)
                    Rectangle()
                        .fill(dark ? Color(hex: "2e3a4e") : Color(hex: "e2e8f0"))
                        .frame(width: 1, height: 36)
                        .padding(.horizontal, 18)
                    versionItem(label: "最新 Mac", value: latestVersion, showTag: false)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(surface2)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(border, lineWidth: 1)
                        )
                )

                if !header.version.serverVersion.isEmpty {
                    Text(L("服务端") + " v" + header.version.serverVersion)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(textMuted)
                }

                if header.version.needUpdate {
                    Button(action: { header.requestUpdate() }) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text(L("下载 Mac 安装包"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: "dc2626")))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .disabled(header.updatePhase.isActive)
                    .help(L("下载 macOS 安装包（DMG），替换应用程序后重启"))
                }
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 36)
        .padding(.bottom, 22)
    }

    private func versionItem(label: String, value: String, showTag: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L(label))
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(textMuted)
            HStack(spacing: 6) {
                Text(L(value))
                    .font(.system(size: 15, weight: .heavy, design: .monospaced))
                    .foregroundColor(textPrimary)
                if showTag && !header.version.latestVersion.isEmpty {
                    Text(L(header.version.needUpdate ? "可更新" : "最新"))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(header.version.needUpdate
                            ? (dark ? Color(hex: "fbbf24") : Color(hex: "854d0e"))
                            : (dark ? AppTheme.sidebarActive : AppTheme.sidebarActive))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(header.version.needUpdate
                                    ? (dark ? Color(hex: "eab308").opacity(0.15) : Color(hex: "fef9c3"))
                                    : (dark ? AppTheme.sidebarActive.opacity(0.15) : Color(hex: "dcfce7")))
                        )
                }
            }
        }
    }

    // MARK: Links

    private var linksRow: some View {
        HStack(spacing: 12) {
            linkButton(icon: "chevron.left.slash.chevron.right", title: "开源仓库", url: githubURL)
            linkButton(icon: "paperplane", title: "Telegram", url: telegramURL)
            linkButton(icon: "doc.text", title: "更新日志", url: releasesURL)
        }
        .padding(.horizontal, 36)
        .padding(.bottom, 24)
    }

    private func linkButton(icon: String, title: String, url: String) -> some View {
        Button(action: {
            if let u = URL(string: url) { NSWorkspace.shared.open(u) }
        }) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(L(title))
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(dark ? surface2 : Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(dark ? border : Color(hex: "e2e8f0"), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: Donate

    private var donateSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                HStack(spacing: 6) {
                    Text(L("请作者喝杯咖啡"))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(dark ? Color(hex: "cbd5e1") : Color(hex: "334155"))
                    Image(systemName: "heart.fill")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: "f43f5e"))
                }
                Spacer()
                Text(L("点击二维码可放大预览"))
                    .font(.system(size: 11))
                    .foregroundColor(textMuted)
            }

            HStack(spacing: 16) {
                let ts = "\(Int(Date().timeIntervalSince1970))"
                donateCard(
                    path: "/images/weixin.JPG?t=\(ts)",
                    title: "微信支付",
                    titleIcon: "message.fill",
                    titleColor: Color(hex: "07C160"),
                    subtitle: "扫码赞赏支持",
                    showCopy: false
                )
                donateCard(
                    path: "/images/binance_qr.jpg?t=\(ts)",
                    title: "币安/USDT",
                    titleIcon: "dollarsign.circle.fill",
                    titleColor: Color(hex: "F3BA2F"),
                    subtitle: nil,
                    showCopy: true
                )
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 22)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                gradient: Gradient(colors: [
                    dark ? Color(hex: "1a2133") : Color(hex: "f8fafc"),
                    donateBg
                ]),
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func donateCard(
        path: String,
        title: String,
        titleIcon: String,
        titleColor: Color,
        subtitle: String?,
        showCopy: Bool
    ) -> some View {
        HStack(spacing: 16) {
            AboutRemoteQR(url: imageURL(path), dark: dark) { img in
                zoomImage = img
            }
            .frame(width: 96, height: 96)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: titleIcon)
                        .foregroundColor(titleColor)
                    Text(L(title))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(textPrimary)
                }
                if let subtitle = subtitle {
                    Text(L(subtitle))
                        .font(.system(size: 11))
                        .foregroundColor(textMuted)
                }
                if showCopy {
                    Button(action: copyTRC20) {
                        HStack(spacing: 5) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10, weight: .semibold))
                            Text(L(copied ? "已复制" : "BSC 复制地址"))
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(copied ? AppTheme.sidebarActive : textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(pillBg)
                        )
                    }
                    .buttonStyle(PlainButtonStyle())
                    .help(L(trc20))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(cardBg)
                .shadow(color: Color.black.opacity(dark ? 0.25 : 0.06), radius: 6, x: 0, y: 2)
        )
    }

    private func imageURL(_ path: String) -> URL? {
        try? APIClient.shared.makeURL(session.serverURL, path: path)
    }

    private func copyTRC20() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(trc20, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            copied = false
        }
    }
}

// MARK: - Remote QR (macOS 11: no AsyncImage)

private struct AboutRemoteQR: View {
    let url: URL?
    var dark: Bool
    var onZoom: (NSImage) -> Void

    @State private var image: NSImage?
    @State private var loading = true

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(dark ? Color(hex: "1e2430") : Color(hex: "f8fafc"))
            if let image = image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(5)
                    .cornerRadius(10)
            } else if loading {
                ProgressView()
                    .scaleEffect(0.7)
            } else {
                Image(systemName: "qrcode")
                    .font(.system(size: 28))
                    .foregroundColor(dark ? Color.white.opacity(0.25) : Color.black.opacity(0.2))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .onTapGesture {
            if let image = image { onZoom(image) }
        }
        .onAppear { load() }
        .onChange(of: url?.absoluteString) { _ in load() }
    }

    private func load() {
        guard let url = url else {
            loading = false
            image = nil
            return
        }
        loading = true
        Task {
            var req = URLRequest(url: url)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.timeoutInterval = 10
            do {
                let (data, resp) = try await URLSession.shared.compatData(for: req)
                if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode), let img = NSImage(data: data) {
                    await MainActor.run {
                        self.image = img
                        self.loading = false
                    }
                    return
                }
            } catch {
                // fall through
            }
            await MainActor.run {
                self.loading = false
            }
        }
    }
}

// MARK: - Version update progress（下载 DMG）

private struct VersionUpdateProgressSheet: View {
    @ObservedObject var header: HeaderViewModel
    var dark: Bool

    private var title: String {
        switch header.updatePhase {
        case .downloading: return "正在下载 Mac 安装包"
        case .opening: return "正在打开 DMG"
        case .completed: return "安装包已就绪"
        case .failed: return "下载失败"
        case .idle: return "Mac 升级"
        }
    }

    private var detail: String {
        switch header.updatePhase {
        case .downloading(let p):
            let pct = Int((p * 100).rounded())
            return "正在从 GitHub 下载 Mac 安装包（DMG）… \(pct)%"
        case .opening:
            return "即将在 Finder 中打开安装镜像…"
        case .completed(let path):
            return "已保存到：\n\(path)\n\n请将 OciPool 拖入「应用程序」，然后重新打开。这不会改动 Web / 远程服务端。"
        case .failed(let msg):
            return msg
        case .idle:
            return ""
        }
    }

    private var finished: Bool {
        switch header.updatePhase {
        case .failed, .completed: return true
        default: return false
        }
    }

    private var failed: Bool {
        if case .failed = header.updatePhase { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: failed
                  ? "exclamationmark.triangle.fill"
                  : (finished ? "checkmark.circle.fill" : "arrow.down.circle.fill"))
                .font(.system(size: 32, weight: .medium))
                .foregroundColor(failed
                                 ? AppTheme.orange
                                 : (finished ? AppTheme.sidebarActive : AppTheme.info))

            Text(L(title))
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(dark ? Color.white.opacity(0.92) : Color(hex: "0f172a"))

            Text(L(detail))
                .font(.system(size: 13))
                .multilineTextAlignment(.center)
                .foregroundColor(dark ? Color.white.opacity(0.55) : Color(hex: "64748b"))
                .fixedSize(horizontal: false, vertical: true)

            if case .downloading(let p) = header.updatePhase {
                ProgressView(value: min(max(p, 0), 1))
                    .progressViewStyle(LinearProgressViewStyle())
                    .frame(width: 260)
            } else if !finished {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle())
                    .scaleEffect(1.0)
            }

            if finished {
                Button(L("完成")) {
                    header.dismissUpdateProgress()
                }
                .buttonStyle(PlainButtonStyle())
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(AppTheme.sidebarActive))
                .foregroundColor(.white)
            }
        }
        .padding(28)
        .frame(width: 400, height: 300)
        .background(dark ? Color(hex: "1e2430") : Color.white)
    }
}

// MARK: - 站内系统消息中心弹窗（分页历史 + 单条详情 + 筛选/删除）

private struct MessageCenterSheet: View {
    @ObservedObject var header: HeaderViewModel
    let dark: Bool
    @EnvironmentObject private var appearance: AppearanceController
    @State private var unreadOnly = false

    private var filteredItems: [SysMessageItem] {
        unreadOnly ? header.messagePage.content.filter(\.isUnread) : header.messagePage.content
    }

    var body: some View {
        AppSheetChrome(
            title: header.messageDetail != nil ? "消息详情" : "站内消息中心",
            subtitle: header.messageDetail != nil
                ? (header.messageDetail?.createTime ?? "")
                : "共 \(max(header.messagePage.totalElements, header.messagePage.content.count)) 条 · 未读 \(header.unreadCount) 条",
            systemImage: "bell.badge",
            width: 680,
            height: 520,
            fixedSize: true,
            onClose: {
                header.showMessageCenterSheet = false
                header.backToMessageList()
            },
            footer: {
                HStack(spacing: 8) {
                    if let detail = header.messageDetail {
                        AppButton(title: "返回列表", systemImage: "chevron.left", kind: .secondary) {
                            header.backToMessageList()
                        }
                        AppButton(title: "复制正文", systemImage: "doc.on.doc", kind: .secondary) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("\(detail.subject)\n\n\(detail.content)", forType: .string)
                            ToastCenter.shared.success("消息正文已复制")
                        }
                        Spacer()
                        AppButton(title: "删除此消息", systemImage: "trash", kind: .danger) {
                            let confirmed = AppAlert.confirm(
                                title: "确认删除该条消息？",
                                message: detail.subject,
                                confirmTitle: "确认删除",
                                style: .critical
                            )
                            if confirmed {
                                Task {
                                    await header.deleteMessage(detail.businessId)
                                    header.backToMessageList()
                                }
                            }
                        }
                    } else {
                        if header.messagePage.totalPages > 1 {
                            HStack(spacing: 6) {
                                AppButton(title: "上一页", kind: .secondary) {
                                    let prev = max(1, header.messagePage.pageNum - 1)
                                    Task { await header.loadMessages(page: prev) }
                                }
                                .disabled(header.messagePage.pageNum <= 1 || header.messagesLoading)
                                Text("第 \(header.messagePage.pageNum) / \(max(1, header.messagePage.totalPages)) 页")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundColor(AppTheme.textSecondary(dark))
                                AppButton(title: "下一页", kind: .secondary) {
                                    let next = min(header.messagePage.totalPages, header.messagePage.pageNum + 1)
                                    Task { await header.loadMessages(page: next) }
                                }
                                .disabled(header.messagePage.pageNum >= header.messagePage.totalPages || header.messagesLoading)
                            }
                        }
                        Spacer()
                        AppButton(title: "全部已读", kind: .secondary) {
                            Task { await header.markAllRead() }
                        }
                        .disabled(header.unreadCount == 0 || header.messagesMutating)
                        AppButton(title: "清空全部", kind: .danger) {
                            Task { await header.clearAllMessages() }
                        }
                        .disabled((header.messagePage.totalElements == 0 && header.messagePage.content.isEmpty) || header.messagesMutating)
                        AppButton(title: "关闭", kind: .primary) {
                            header.showMessageCenterSheet = false
                        }
                    }
                }
            },
            content: {
                if let detail = header.messageDetail {
                    detailBody(detail)
                } else {
                    listBody
                }
            }
        )
        .environmentObject(appearance)
    }

    private var listBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                filterPill(title: "全部消息", active: !unreadOnly) { unreadOnly = false }
                filterPill(title: "仅看未读 (\(header.unreadCount))", active: unreadOnly) { unreadOnly = true }
                Spacer()
                AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary, isLoading: header.messagesLoading) {
                    Task {
                        await header.loadMessages(page: header.messagePage.pageNum)
                        await header.refreshUnread()
                    }
                }
            }

            if header.messagesLoading && header.messagePage.content.isEmpty {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在加载站内消息…")
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textSecondary(dark))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredItems.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.system(size: 24))
                        .foregroundColor(AppTheme.textTertiary(dark))
                    Text(unreadOnly ? "当前页暂无未读消息（可翻页查看更多历史记录）" : "暂无站内系统消息")
                        .font(.system(size: 12.5))
                        .foregroundColor(AppTheme.textSecondary(dark))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(filteredItems) { item in
                            messageRow(item)
                        }
                    }
                }
            }
        }
    }

    private func filterPill(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                .foregroundColor(active ? appearance.accent.accentFg(dark) : AppTheme.textSecondary(dark))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? AppTheme.sidebarActive : AppTheme.sidebarHover(dark)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1))
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func messageRow(_ item: SysMessageItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(item.isUnread ? AppTheme.danger : AppTheme.border(dark))
                .frame(width: 7, height: 7)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.subject.isEmpty ? "系统通知" : item.subject)
                        .font(.system(size: 12.5, weight: item.isUnread ? .semibold : .medium))
                        .foregroundColor(dark ? Color.white.opacity(0.94) : Color.primary)
                        .lineLimit(1)
                    if !item.messageType.isEmpty {
                        Text(item.messageType)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(AppTheme.textSecondary(dark))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(AppTheme.bg3(dark)))
                    }
                    Spacer()
                    Text(item.createTime)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(AppTheme.textTertiary(dark))
                }
                Text(item.content)
                    .font(.system(size: 11.5))
                    .foregroundColor(AppTheme.textSecondary(dark))
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 8).fill(item.isUnread ? AppTheme.sidebarActive.opacity(dark ? 0.14 : 0.08) : AppTheme.sidebarHover(dark)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(item.isUnread ? AppTheme.sidebarActive.opacity(0.45) : AppTheme.border(dark).opacity(0.75), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture {
            Task { await header.openMessageDetail(item) }
        }
    }

    private func detailBody(_ item: SysMessageItem) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(item.subject.isEmpty ? "系统通知" : item.subject)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(dark ? Color.white.opacity(0.95) : Color.primary)
                    Spacer()
                    if !item.messageType.isEmpty {
                        Text(item.messageType)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(AppTheme.sidebarActive)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(AppTheme.sidebarActive.opacity(0.14)))
                    }
                }
                Text("业务标识：\(item.businessId) · 时间：\(item.createTime)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(AppTheme.textTertiary(dark))

                Divider().background(AppTheme.border(dark))

                Text(item.content.isEmpty ? "（无正文内容）" : item.content)
                    .font(.system(size: 13))
                    .foregroundColor(dark ? Color.white.opacity(0.9) : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 8).fill(AppTheme.sidebarHover(dark)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark).opacity(0.7), lineWidth: 1))
            }
        }
    }
}

// MARK: - 抢机引擎实时状态与暂停/恢复控制弹窗（对齐 Web EngineStatusBody）

private struct EngineStatusSheet: View {
    @ObservedObject var header: HeaderViewModel
    let dark: Bool
    @EnvironmentObject private var appearance: AppearanceController

    var body: some View {
        let st = header.engineStatus
        let running = st.running
        let tint = running ? AppTheme.sidebarActive : AppTheme.danger

        return AppSheetChrome(
            title: "抢机引擎控制",
            subtitle: "实时查看任务调度状态、线程池负载，并支持全局暂停/恢复",
            systemImage: "bolt.circle.fill",
            width: 460,
            height: 410,
            fixedSize: true,
            onClose: { header.showEngineStatus = false },
            footer: {
                HStack(spacing: 8) {
                    if running {
                        AppButton(title: "暂停引擎", systemImage: "pause.fill", kind: .danger, isLoading: header.engineMutating) {
                            Task { await header.toggleEngineRunning(pause: true) }
                        }
                    } else {
                        AppButton(title: "恢复运行", systemImage: "play.fill", kind: .primary, isLoading: header.engineMutating) {
                            Task { await header.toggleEngineRunning(pause: false) }
                        }
                    }
                    AppButton(title: "刷新状态", systemImage: "arrow.clockwise", kind: .secondary, isLoading: header.engineLoading) {
                        Task { await header.refreshEngineStatus() }
                    }
                    Spacer()
                    AppButton(title: "关闭", kind: .secondary) {
                        header.showEngineStatus = false
                    }
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    if let err = header.engineError, !err.isEmpty {
                        Text(err)
                            .font(.system(size: 11.5))
                            .foregroundColor(AppTheme.danger)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(AppTheme.dangerSoft(dark)))
                    }

                    HStack(spacing: 10) {
                        if running {
                            PulseDotView(color: tint, size: 9)
                        } else {
                            Circle().fill(tint).frame(width: 9, height: 9)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(running ? "抢机引擎运行中" : "抢机引擎已暂停")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(tint)
                            Text(running ? "后台调度线程池正在按配置轮询各租户预开任务" : "已暂停新轮次调度，已提交单次请求不受影响，可随时恢复")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.textSecondary(dark))
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 8).fill(running ? tint.opacity(dark ? 0.16 : 0.10) : AppTheme.dangerSoft(dark)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(tint.opacity(0.6), lineWidth: 1))

                    VStack(spacing: 0) {
                        kvRow("总调度任务数", "\(st.totalTasks)")
                        Divider().background(AppTheme.border(dark).opacity(0.6))
                        kvRow("运行中任务数", "\(st.runningTasks)")
                        Divider().background(AppTheme.border(dark).opacity(0.6))
                        kvRow("活跃 API 密钥数", "\(st.activeKeyCount)")
                        Divider().background(AppTheme.border(dark).opacity(0.6))
                        kvRow("单批并发规模", "\(st.batchSize)")
                        Divider().background(AppTheme.border(dark).opacity(0.6))
                        kvRow("主调度线程池 (活跃/队列/池)", "\(st.parentPool.activeThreads) / \(st.parentPool.queueSize) / \(st.parentPool.poolSize)")
                        Divider().background(AppTheme.border(dark).opacity(0.6))
                        kvRow("OCI API 线程池 (活跃/队列/池)", "\(st.ociApiPool.activeThreads) / \(st.ociApiPool.queueSize) / \(st.ociApiPool.poolSize)")
                    }
                    .background(RoundedRectangle(cornerRadius: 8).fill(AppTheme.sidebarHover(dark)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark).opacity(0.8), lineWidth: 1))
                }
            }
        )
        .environmentObject(appearance)
    }

    private func kvRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(AppTheme.textSecondary(dark))
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(dark ? Color.white.opacity(0.92) : Color.primary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// Web pulse-dot：持续呼吸的状态圆点（pulse-dot 1.8s）。
private struct PulseDotView: View {
    var color: Color
    var size: CGFloat = 7
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .scaleEffect(pulse ? 1.0 : 0.72)
            .opacity(pulse ? 1.0 : 0.55)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
            .onAppear { pulse = true }
    }
}
