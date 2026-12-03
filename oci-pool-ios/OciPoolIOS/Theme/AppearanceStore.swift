import SwiftUI
import Observation

/// 界面设计风格（对齐 Web / Mac 端双风格体系）
enum AppDesignStyle: String, CaseIterable, Identifiable, Sendable {
    case claude
    case classic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claude: return "Claude 风格"
        case .classic: return "经典风格"
        }
    }

    var subtitle: String {
        switch self {
        case .claude: return "暖米色 · 柔和克制"
        case .classic: return "冷灰黑 · 极客终端"
        }
    }

    var defaultAccent: AccentPreset {
        switch self {
        case .claude: return .coral
        case .classic: return .green
        }
    }

    var defaultMode: AppAppearanceMode {
        switch self {
        case .claude: return .light
        case .classic: return .dark
        }
    }
}

/// 6 组强调色预设（对齐 Web ACCENT_PRESETS 与 Mac AccentPreset）
enum AccentPreset: String, CaseIterable, Identifiable, Sendable {
    case coral
    case green
    case cyan
    case violet
    case orange
    case blue

    var id: String { rawValue }

    var title: String {
        switch self {
        case .coral: return "陶土橙"
        case .green: return "经典绿"
        case .cyan: return "海洋青"
        case .violet: return "幽紫"
        case .orange: return "琥珀橙"
        case .blue: return "经典蓝"
        }
    }

    var hexString: String {
        switch self {
        case .coral: return "#CC785C"
        case .green: return "#35C177"
        case .cyan: return "#3F9B8A"
        case .violet: return "#8B7BD8"
        case .orange: return "#C98A3B"
        case .blue: return "#5B8DEF"
        }
    }

    var color: Color {
        switch self {
        case .coral: return Color(hex: "cc785c")
        case .green: return Color(hex: "35c177")
        case .cyan: return Color(hex: "3f9b8a")
        case .violet: return Color(hex: "8b7bd8")
        case .orange: return Color(hex: "c98a3b")
        case .blue: return Color(hex: "5b8def")
        }
    }
}

/// 色彩模式（浅色 / 深色 / 跟随系统）
enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case light
    case dark
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: return "浅色"
        case .dark: return "深色"
        case .system: return "跟随系统"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}

/// 信息排版密度（对齐 Web / Mac DensityMode）
enum DensityMode: String, CaseIterable, Identifiable, Sendable {
    case comfortable
    case compact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .comfortable: return "舒适"
        case .compact: return "紧凑"
        }
    }

    var cardPadding: CGFloat {
        switch self {
        case .comfortable: return 14
        case .compact: return 11
        }
    }

    var sectionSpacing: CGFloat {
        switch self {
        case .comfortable: return 14
        case .compact: return 10
        }
    }
}

/// 语义化双主题调色板（精确对齐 Claude Light 与 Classic Dark 原型终稿）
struct AppPalette: Equatable, Sendable {
    let isDark: Bool
    let style: AppDesignStyle
    let accent: Color
    let accentHex: String

    // 四层表面景深：画布 -> 卡片 -> 内嵌槽 -> 交互底
    let canvas: Color
    let card: Color
    let recessed: Color
    let tile: Color
    let tileHover: Color
    let border: Color
    let borderStrong: Color

    // 文本层级
    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color

    // 强调色衍生
    let accentSoft: Color
    let accentBorder: Color
    let onAccent: Color
    let onAccentSoft: Color

    // 语义状态色
    let success: Color
    let successSoft: Color
    let onSuccessSoft: Color
    let teal: Color
    let tealSoft: Color
    let warning: Color
    let warningSoft: Color
    let onWarningSoft: Color
    let danger: Color
    let dangerSoft: Color
    let dangerBorder: Color
    let info: Color
    let infoSoft: Color
    let violet: Color
    let violetSoft: Color

    // 终端/代码区域专用表面
    let terminalBg: Color
    let terminalHeaderBg: Color
    let terminalBorder: Color
    let terminalText: Color
    let terminalMuted: Color

    /// 根据风格、深浅色与强调色生成完整调色板
    static func resolve(style: AppDesignStyle, isDark: Bool, accentPreset: AccentPreset) -> AppPalette {
        let accent = accentPreset.color
        if isDark {
            let isClaude = (style == .claude)
            let onAccentColor: Color = (accentPreset == .coral) ? .white : Color(hex: "04150c")
            return AppPalette(
                isDark: true,
                style: style,
                accent: accent,
                accentHex: accentPreset.hexString,
                canvas: Color(hex: isClaude ? "181715" : "060a0d"),
                card: Color(hex: isClaude ? "201e1b" : "0d1216"),
                recessed: Color(hex: isClaude ? "26231f" : "11171c"),
                tile: Color(hex: isClaude ? "2e2b27" : "161e24"),
                tileHover: Color(hex: isClaude ? "37332e" : "1c262e"),
                border: Color(hex: isClaude ? "34312c" : "212d37"),
                borderStrong: Color(hex: isClaude ? "46423b" : "2a3946"),
                textPrimary: Color(hex: isClaude ? "faf9f5" : "f0f6fc"),
                textSecondary: Color(hex: isClaude ? "a09d96" : "8b949e"),
                textTertiary: Color(hex: isClaude ? "7a776f" : "6e7681"),
                accentSoft: accent.opacity(0.16),
                accentBorder: accent.opacity(0.45),
                onAccent: onAccentColor,
                onAccentSoft: accentPreset == .green ? Color(hex: "56e398") : accent,
                success: Color(hex: "4ae390"),
                successSoft: Color(hex: "0f291e"),
                onSuccessSoft: Color(hex: "4ae390"),
                teal: Color(hex: "2dd4bf"),
                tealSoft: Color(hex: "0d2827"),
                warning: Color(hex: "f0a34b"),
                warningSoft: Color(hex: "291c0e"),
                onWarningSoft: Color(hex: "f2a866"),
                danger: Color(hex: "f26d6d"),
                dangerSoft: Color(hex: "2c1416"),
                dangerBorder: Color(hex: "52262a"),
                info: Color(hex: "5b8def"),
                infoSoft: Color(hex: "112238"),
                violet: Color(hex: "a696e8"),
                violetSoft: Color(hex: "1e1933"),
                terminalBg: Color(hex: "090d10"),
                terminalHeaderBg: Color(hex: "0f151a"),
                terminalBorder: Color(hex: "212d37"),
                terminalText: Color(hex: "e6edf3"),
                terminalMuted: Color(hex: "8b949e")
            )
        } else {
            let isClaude = (style == .claude)
            return AppPalette(
                isDark: false,
                style: style,
                accent: accent,
                accentHex: accentPreset.hexString,
                canvas: Color(hex: isClaude ? "f5f0e8" : "f4f7fa"),
                card: Color(hex: "ffffff"),
                recessed: Color(hex: isClaude ? "faf9f5" : "f8fafc"),
                tile: Color(hex: isClaude ? "efe9de" : "eaf0f5"),
                tileHover: Color(hex: isClaude ? "e8e0d2" : "dde6ee"),
                border: Color(hex: isClaude ? "e6dfd8" : "dce3ea"),
                borderStrong: Color(hex: isClaude ? "d9d0c1" : "c9d3dd"),
                textPrimary: Color(hex: isClaude ? "141413" : "0f172a"),
                textSecondary: Color(hex: isClaude ? "6c6a64" : "52606d"),
                textTertiary: Color(hex: isClaude ? "8e8b82" : "7b8794"),
                accentSoft: accentPreset == .coral ? Color(hex: "f3e7df") : accent.opacity(0.13),
                accentBorder: accentPreset == .coral ? Color(hex: "e3c9bd") : accent.opacity(0.35),
                onAccent: .white,
                onAccentSoft: accentPreset == .coral ? Color(hex: "8c4832") : accent,
                success: Color(hex: "4f9a63"),
                successSoft: Color(hex: "e1f0e3"),
                onSuccessSoft: Color(hex: "2f6e44"),
                teal: Color(hex: "3f9b8a"),
                tealSoft: Color(hex: "e1f0ec"),
                warning: Color(hex: "c98a3b"),
                warningSoft: Color(hex: "f7eadc"),
                onWarningSoft: Color(hex: "7a4d17"),
                danger: Color(hex: "c64545"),
                dangerSoft: Color(hex: "f4e3e0"),
                dangerBorder: Color(hex: "e5c2bc"),
                info: Color(hex: "4b7be5"),
                infoSoft: Color(hex: "e8effd"),
                violet: Color(hex: "7c6bc4"),
                violetSoft: Color(hex: "efecfa"),
                terminalBg: Color(hex: "181715"),
                terminalHeaderBg: Color(hex: "22201d"),
                terminalBorder: Color(hex: "34312c"),
                terminalText: Color(hex: "faf9f5"),
                terminalMuted: Color(hex: "a09d96")
            )
        }
    }
}

/// 全局外观状态管理（支持风格独立的强调色记忆与持久化）
@Observable
final class AppearanceStore {
    private let defaults: UserDefaults

    var design: AppDesignStyle {
        didSet { persist() }
    }
    var mode: AppAppearanceMode {
        didSet { persist() }
    }
    var accent: AccentPreset {
        didSet {
            accentByDesign[design.rawValue] = accent.rawValue
            persist()
        }
    }
    var density: DensityMode {
        didSet { persist() }
    }
    var locale: AppLocale {
        didSet {
            persist()
            AppI18n.shared.setLocale(locale, defaults: nil)
        }
    }
    private(set) var accentByDesign: [String: String]

    init(defaults: UserDefaults = .standard) {
        let savedDesign = defaults.string(forKey: "appInterfaceStyle").flatMap(AppDesignStyle.init(rawValue:)) ?? .claude
        let savedMap = defaults.dictionary(forKey: "appAccentByDesign") as? [String: String] ?? [:]
        let savedAccentRaw = defaults.string(forKey: "appAccent") ?? savedMap[savedDesign.rawValue] ?? savedDesign.defaultAccent.rawValue
        let savedModeRaw = defaults.string(forKey: "appAppearance") ?? savedDesign.defaultMode.rawValue
        let savedDensityRaw = defaults.string(forKey: "appDensity") ?? DensityMode.comfortable.rawValue
        let savedLocale = defaults.string(forKey: AppI18n.localeKey).flatMap(AppLocale.init(flexibleRaw:)) ?? .zhCN

        self.defaults = defaults
        self.design = savedDesign
        self.mode = AppAppearanceMode(rawValue: savedModeRaw) ?? savedDesign.defaultMode
        self.accent = AccentPreset(rawValue: savedAccentRaw) ?? savedDesign.defaultAccent
        self.density = DensityMode(rawValue: savedDensityRaw) ?? .comfortable
        self.locale = savedLocale
        self.accentByDesign = savedMap
        AppI18n.shared.setLocale(savedLocale, defaults: nil)
    }

    /// 切换界面语言（简体中文 ↔ English）并自动持久化
    func toggleLocale() {
        locale = (locale == .enUS ? .zhCN : .enUS)
    }

    /// 切换设计风格，自动恢复该风格上次选用的强调色并同步默认明暗建议
    func selectDesign(_ next: AppDesignStyle, adoptDefaultMode: Bool = false) {
        accentByDesign[design.rawValue] = accent.rawValue
        design = next
        if let remembered = accentByDesign[next.rawValue], let preset = AccentPreset(rawValue: remembered) {
            accent = preset
        } else {
            accent = next.defaultAccent
        }
        if adoptDefaultMode {
            mode = next.defaultMode
        }
        persist()
    }

    /// 计算当前生效的语义调色板
    func palette(for systemScheme: ColorScheme) -> AppPalette {
        let isDark: Bool
        switch mode {
        case .light: isDark = false
        case .dark: isDark = true
        case .system: isDark = (systemScheme == .dark)
        }
        return AppPalette.resolve(style: design, isDark: isDark, accentPreset: accent)
    }

    private func persist() {
        defaults.set(design.rawValue, forKey: "appInterfaceStyle")
        defaults.set(mode.rawValue, forKey: "appAppearance")
        defaults.set(accent.rawValue, forKey: "appAccent")
        defaults.set(density.rawValue, forKey: "appDensity")
        defaults.set(locale.rawValue, forKey: AppI18n.localeKey)
        defaults.set(accentByDesign, forKey: "appAccentByDesign")
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        } else {
            r = 0; g = 0; b = 0
        }
        self.init(red: r, green: g, blue: b)
    }
}
