import Foundation

/// Menu identifiers. Order of cases is not the sidebar order — see NavigationCatalog.
/// Source of truth for labels/paths: sidebar.ftl
enum NavID: String, CaseIterable, Hashable {
    // service
    case dashboard
    case regions
    case tenants
    case instances
    case network
    case email
    case storage
    case blockStorage
    case registry
    case boot
    case tenantGrab
    case tenantResources
    case ai
    case speedTest
    case openLogs
    case gcpAccounts
    case gcpInstances
    case azureVms
    case azureResources
    case azureStorage
    case azureNetworks
    case awsEc2
    case awsS3
    case awsLambda
    case awsRds
    // proxy
    case keyConfig
    case cloudflare
    case edgeOne
    // vps
    case vpsList
    // system
    case ipQuality
    case systemLogs
    case settings
    case proxyConfig
    // tools
    case aiChat
    case notify
    case memo
    case migration
    case mfa
    // dev
    case apiTokens
}

extension NavID {
    /// Lucide icon name (aligned with `modern-ui/src/layout.jsx` `buildNav`).
    var lucideIcon: String {
        switch self {
        case .dashboard: return "activity"
        case .regions: return "globe"
        case .tenants: return "users"
        case .instances: return "server"
        case .network: return "network"
        case .email: return "mail"
        case .storage: return "hard-drive"
        case .blockStorage: return "hard-drive"
        case .registry: return "box"
        case .boot: return "zap"
        case .tenantGrab, .tenantResources: return "users"
        case .ai: return "sparkles"
        case .speedTest: return "wifi"
        case .openLogs: return "terminal"
        case .gcpAccounts: return "cloud"
        case .gcpInstances: return "server"
        case .azureVms: return "server"
        case .azureResources: return "layers"
        case .azureStorage: return "database"
        case .azureNetworks: return "network"
        case .awsEc2: return "server"
        case .awsS3: return "cloud"
        case .awsLambda: return "code"
        case .awsRds: return "database"
        case .keyConfig: return "key"
        case .cloudflare: return "cloud"
        case .edgeOne: return "network"
        case .vpsList: return "server"
        case .ipQuality: return "shield"
        case .systemLogs: return "file-text"
        case .settings: return "shield-check"
        case .proxyConfig: return "shuffle"
        case .aiChat: return "message-square"
        case .notify: return "bell"
        case .memo: return "book-open"
        case .migration: return "arrow-left-right"
        case .mfa: return "smartphone"
        case .apiTokens: return "key"
        }
    }
}

enum NavSection: String, CaseIterable {
    case service
    case proxyPool
    case proxy
    case resource
    case system
    case tools
    case devConfig

    var title: String {
        switch self {
        case .service: return L("服务管理")
        case .proxyPool: return L("代理池")
        case .proxy: return L("域名与 CDN")
        case .resource: return L("资源管理")
        case .system: return L("系统管理")
        case .tools: return L("我的工具")
        case .devConfig: return L("开发配置")
        }
    }

    var systemImage: String {
        switch self {
        case .service: return "server.rack"
        case .proxyPool: return "shuffle"
        case .proxy: return "globe"
        case .resource: return "shippingbox"
        case .system: return "gearshape"
        case .tools: return "wrench.and.screwdriver"
        // SF Symbols 2 (macOS 11) — avoid iOS15+ only names like chevron.left.forwardslash.chevron.right
        case .devConfig: return "chevron.left.slash.chevron.right"
        }
    }

    /// Lucide icon name (aligned with `modern-ui/src/layout.jsx` `buildNav`).
    var lucideIcon: String {
        switch self {
        case .service: return "layers"
        case .proxyPool: return "shuffle"
        case .proxy: return "earth"
        case .resource: return "package"
        case .system: return "settings"
        case .tools: return "wrench"
        case .devConfig: return "code-2"
        }
    }

    /// 一级菜单：无子项展开，点击直接进入唯一页面
    var isLeaf: Bool { self == .proxyPool }
}
