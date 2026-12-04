import Foundation
import Observation

/// 全局应用语言枚举（对齐 Web / Mac 端 zh_CN ↔ en_US 双语体系）
enum AppLocale: String, CaseIterable, Identifiable, Sendable {
    case zhCN = "zh_CN"
    case enUS = "en_US"

    var id: String { rawValue }

    /// 设置页分段选择器使用的母语自称（不随当前语言变化，防止误切后找不到切回入口）
    var displayTitle: String {
        switch self {
        case .zhCN: return "简体中文"
        case .enUS: return "English"
        }
    }

    /// 登录页与顶栏紧凑胶囊短标签（对齐 Web / Mac 端）
    var shortLabel: String {
        switch self {
        case .zhCN: return "中"
        case .enUS: return "EN"
        }
    }

    /// 供 SwiftUI `.environment(\.locale, ...)` 使用的 Foundation Locale
    var foundationLocale: Locale {
        switch self {
        case .zhCN: return Locale(identifier: "zh-Hans")
        case .enUS: return Locale(identifier: "en")
        }
    }

    /// 兼容解析各种语言标识（zh_CN / zh-Hans / zh / en_US / en）
    init?(flexibleRaw: String) {
        switch flexibleRaw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "zh_cn", "zh-cn", "zh-hans", "zh":
            self = .zhCN
        case "en_us", "en-us", "en":
            self = .enUS
        default:
            return nil
        }
    }
}

/// 全局双语本地化引擎（基于 Swift 6 `@Observable`，原地无损热刷新所有挂载视图及多层 Sheet）
@Observable
final class AppI18n {
    static let shared = AppI18n()
    static let localeKey = "appLocale"

    private(set) var locale: AppLocale

    @ObservationIgnored
    private var cachedDict: [String: String]?

    private init() {
        if let raw = UserDefaults.standard.string(forKey: Self.localeKey),
           let saved = AppLocale(flexibleRaw: raw) {
            self.locale = saved
        } else {
            self.locale = .zhCN
        }
    }

    var isEnglish: Bool { locale == .enUS }
    var isChinese: Bool { locale != .enUS }

    /// 切换当前语言；传入 `defaults` 时同步持久化，传 `nil` 时仅更新内存状态（用于隔离单测或由 AppearanceStore 统一持久化）
    func setLocale(_ newLocale: AppLocale, defaults: UserDefaults? = .standard) {
        if let defaults {
            defaults.set(newLocale.rawValue, forKey: Self.localeKey)
        }
        guard locale != newLocale else { return }
        locale = newLocale
    }

    func toggleLocale(defaults: UserDefaults? = .standard) {
        setLocale(isEnglish ? .zhCN : .enUS, defaults: defaults)
    }

    private func loadDictionary() -> [String: String] {
        if let existing = cachedDict {
            return existing
        }
        var loaded: [String: String] = [:]
        if let url = Bundle.main.url(forResource: "i18n-en", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let map = try? JSONDecoder().decode([String: String].self, from: data) {
            loaded = map
        }
        cachedDict = loaded
        return loaded
    }

    static func containsCJK(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v)
                || (0x3400...0x4DBF).contains(v)
                || (0x3000...0x303F).contains(v)
                || (0xFF00...0xFFEF).contains(v) {
                return true
            }
        }
        return false
    }

    /// 翻译入口：先读取 `self.locale` 确保 SwiftUI Observation 在中英文双态下均建立依赖追踪
    func translate(_ raw: String) -> String {
        let english = (self.locale == .enUS)
        guard english, !raw.isEmpty, Self.containsCJK(raw) else { return raw }

        // 语言自称始终保持原样
        if raw == "简体中文" { return raw }

        let dict = loadDictionary()
        if let exact = dict[raw] {
            return exact
        }

        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != raw, !trimmed.isEmpty {
            let leading = String(raw.prefix(while: { $0.isWhitespace || $0.isNewline }))
            let trailing = String(raw.reversed().prefix(while: { $0.isWhitespace || $0.isNewline }).reversed())
            let inner = translateCore(trimmed, dict: dict)
            return leading + inner + trailing
        }

        return translateCore(raw, dict: dict)
    }

    private func translateCore(_ text: String, dict: [String: String]) -> String {
        if text == "简体中文" { return text }
        if let exact = dict[text] {
            return exact
        }

        // 优先进行整句动态正则匹配，避免被前后缀剥离或局部拆分截胡
        if let patterned = translatePatterns(text, dict: dict) {
            return patterned
        }

        // 常见图标/状态前缀剥离（仅在去前缀主体完整译净时采纳）
        let symbolPrefixes: [(String, String)] = [
            ("● ", "● "),
            ("✓ ", "✓ "),
            ("⚡ ", "⚡ "),
            ("▶ ", "▶ "),
            ("· ", "· "),
            ("↑ 新版 v", "↑ New v")
        ]
        for (zhPre, enPre) in symbolPrefixes {
            if text.hasPrefix(zhPre), text.count > zhPre.count {
                let rest = String(text.dropFirst(zhPre.count))
                let translatedRest = translateCore(rest, dict: dict)
                if translatedRest != rest && !Self.containsCJK(translatedRest) {
                    return enPre + translatedRest
                }
            }
        }

        // 常见标点/修饰后缀剥离（仅在去后缀主体完整译净或原本无中文时采纳）
        let suffixPairs: [(String, String)] = [
            ("：", ":"),
            (":", ":"),
            ("…", "..."),
            ("...", "..."),
            (" *", " *"),
            ("*", "*"),
            ("？", "?"),
            ("！", "!"),
            ("。", "."),
            (" (主区域)", " (Home)"),
            (" [主区域]", " [Home]"),
            ("（主区域）", " (Home)"),
            (" · 主区域", " · Home"),
            (" · 主", " · Home")
        ]
        for (zhSuffix, enSuffix) in suffixPairs {
            if text.hasSuffix(zhSuffix), text.count > zhSuffix.count {
                let base = String(text.dropLast(zhSuffix.count))
                let translatedBase = translateCore(base, dict: dict)
                if (translatedBase != base && !Self.containsCJK(translatedBase)) || !Self.containsCJK(base) {
                    return translatedBase + enSuffix
                }
            }
        }

        // 常见冒号/操作前缀递归翻译
        let colonPrefixes: [(String, String)] = [
            ("演示模式：", "Demo Mode: "),
            ("加载失败：", "Load failed: "),
            ("加载失败:", "Load failed:"),
            ("加载失败 ", "Load failed "),
            ("保存失败：", "Save failed: "),
            ("保存失败:", "Save failed:"),
            ("操作失败：", "Operation failed: "),
            ("操作失败:", "Operation failed:"),
            ("删除失败：", "Delete failed: "),
            ("删除失败:", "Delete failed:"),
            ("创建失败：", "Create failed: "),
            ("创建失败:", "Create failed:"),
            ("更新失败：", "Update failed: "),
            ("更新失败:", "Update failed:"),
            ("请求失败：", "Request failed: "),
            ("请求失败:", "Request failed:"),
            ("启动失败：", "Start failed: "),
            ("启动失败:", "Start failed:"),
            ("停止失败：", "Stop failed: "),
            ("停止失败:", "Stop failed:"),
            ("导入失败：", "Import failed: "),
            ("导入失败:", "Import failed:"),
            ("导出失败：", "Export failed: "),
            ("导出失败:", "Export failed:"),
            ("连接失败：", "Connection failed: "),
            ("连接失败:", "Connection failed:"),
            ("检测失败：", "Check failed: "),
            ("检测失败:", "Check failed:"),
            ("提交失败：", "Submit failed: "),
            ("提交失败:", "Submit failed:"),
            ("发送失败：", "Send failed: "),
            ("发送失败:", "Send failed:"),
            ("发送验证码失败：", "Send code failed: "),
            ("同步失败：", "Sync failed: "),
            ("同步失败:", "Sync failed:"),
            ("吊销失败：", "Revoke failed: "),
            ("吊销失败:", "Revoke failed:"),
            ("巡检中断：", "Check interrupted: "),
            ("无法连接：", "Connection failed: "),
            ("网络连接异常：", "Network error: "),
            ("数据解析失败：", "Parse error: "),
            ("写入临时导出文件失败：", "Failed to write export file: "),
            ("配置拉取失败（已阻止保存以防空值覆盖）：", "Config load failed (save blocked to prevent overwrite): "),
            ("未知通知渠道：", "Unknown channel: "),
            ("安全导出：", "Secure Export: "),
            ("终止实例：", "Terminate Instance: "),
            ("目标卷：", "Target Volume: "),
            ("来源卷：", "Source Volume: "),
            ("源备份：", "Source Backup: "),
            ("端点：", "Endpoint: "),
            ("登录失败 ", "Login failed "),
            ("登录失败：", "Login failed: "),
            ("页面加载失败: ", "Page load failed: "),
            ("页面错误: ", "Page error: "),
            ("已断开：", "Disconnected: "),
            ("断开: ", "Disconnected: "),
            ("[断开] ", "[Disconnected] "),
            ("已复制：", "Copied: "),
            ("已复制 ", "Copied "),
            ("已复制公网 IP：", "Copied Public IP: "),
            ("已复制动态口令：", "Copied OTP: "),
            ("已复制解析值：", "Copied record value: "),
            ("已执行：", "Executed: "),
            ("已发送控制键：", "Sent control key: "),
            ("已读取私钥文件：", "Loaded private key: "),
            ("已启动抢机任务：", "Started boot task: "),
            ("已暂停抢机任务：", "Paused boot task: "),
            ("已触发手动探测开机：", "Triggered manual boot: "),
            ("已提交销毁指令：", "Termination submitted: "),
            ("客户端版本: ", "Client Version: "),
            ("服务端版本: ", "Server Version: "),
            ("运行模式: ", "Mode: "),
            ("远程地址: ", "Server URL: "),
            ("通信状态: ", "Connection: "),
            ("主题风格: ", "Appearance: "),
            ("界面语言: ", "Language: "),
            ("实时流状态: ", "Live Streams: "),
            ("当前用户：", "Current User: "),
            ("发件地址：", "Sender: "),
            ("发行方: ", "Issuer: "),
            ("发行方：", "Issuer: "),
            ("身份域: ", "Identity Domain: "),
            ("创建时间: ", "Created: "),
            ("创建时间：", "Created: "),
            ("到期：", "Expires: "),
            ("数据源: ", "Provider: "),
            ("数据源：", "Provider: "),
            ("挂载: ", "Attached: "),
            ("域: ", "Domain: "),
            ("命名空间：", "Namespace: "),
            ("最近 RunCommand: ", "Latest RunCommand: "),
            ("策略: ", "Policy: "),
            ("策略：", "Policy: "),
            ("计划: ", "Schedule: "),
            ("计划：", "Schedule: "),
            ("已订阅: ", "Subscribed: "),
            ("已订阅：", "Subscribed: "),
            ("目标区域: ", "Target Region: "),
            ("出口 ", "Exit "),
            ("主区 ", "Home "),
            ("租户: ", "Tenant: "),
            ("租户：", "Tenant: "),
            ("租户:", "Tenant:"),
            ("区域：", "Region: "),
            ("区域:", "Region:"),
            ("出口 IP：", "Exit IP: "),
            ("公网 IP：", "Public IP: "),
            ("镜像 ID：", "Image ID: "),
            ("检测于 ", "Checked at "),
            ("更新于 ", "Updated at "),
            ("创建于 ", "Created at "),
            ("更新：", "Updated: "),
            ("更新:", "Updated:"),
            ("来源：", "Source: "),
            ("来源:", "Source:"),
            ("操作人：", "Operator: "),
            ("操作人:", "Operator:"),
            ("解封：", "Unban: "),
            ("解封:", "Unban:"),
            ("系统：", "OS: "),
            ("系统:", "OS:"),
            ("实例：", "Instance: "),
            ("实例:", "Instance:"),
            ("备注：", "Remark: "),
            ("备注:", "Remark:"),
            ("原因：", "Reason: "),
            ("原因:", "Reason:"),
            ("状态：", "Status: "),
            ("状态:", "Status:"),
            ("错误：", "Error: "),
            ("错误:", "Error:"),
            ("路径：", "Path: "),
            ("路径:", "Path:"),
            ("端口：", "Port: "),
            ("端口:", "Port:"),
            ("端口 ", "Port "),
            ("主机：", "Host: "),
            ("主机:", "Host:"),
            ("邮箱：", "Email: "),
            ("邮箱:", "Email:"),
            ("名称：", "Name: "),
            ("名称:", "Name:"),
            ("类型：", "Type: "),
            ("类型:", "Type:"),
            ("版本：", "Version: "),
            ("版本:", "Version:"),
            ("配置 ", "Configure "),
            ("启用 ", "Enable "),
            ("重新授权 · ", "Reauthorize · "),
            ("IP 归属画像 · ", "IP Profile · ")
        ]
        for (zhPre, enPre) in colonPrefixes {
            if text.hasPrefix(zhPre) {
                let rest = String(text.dropFirst(zhPre.count))
                return enPre + translateCore(rest, dict: dict)
            }
        }

        if text.hasSuffix(" 已复制") {
            let prefix = String(text.dropLast(" 已复制".count))
            return translateCore(prefix, dict: dict) + " copied"
        }

        // 多行文本逐行翻译（如诊断报告、多行日志提示）
        if text.contains("\n") {
            let lines = text.components(separatedBy: "\n")
            let mapped = lines.map { line -> String in
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.isEmpty { return line }
                let lead = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
                return lead + translateCore(t, dict: dict)
            }
            let joined = mapped.joined(separator: "\n")
            if joined != text {
                return joined
            }
        }

        // 常见复合分隔符拆分翻译
        for sep in [" · ", " — ", " / ", " | "] {
            if text.contains(sep) {
                let parts = text.components(separatedBy: sep)
                var changed = false
                let translated = parts.map { part -> String in
                    let p = part.trimmingCharacters(in: .whitespaces)
                    let t = translateCore(p, dict: dict)
                    if t != p { changed = true }
                    return t
                }
                if changed {
                    return translated.joined(separator: sep)
                }
            }
        }

        if text.contains("·") {
            let parts = text.components(separatedBy: "·")
            var changed = false
            let translated = parts.map { part -> String in
                let p = part.trimmingCharacters(in: .whitespaces)
                let t = translateCore(p, dict: dict)
                if t != p { changed = true }
                return t
            }
            if changed {
                return translated.joined(separator: " · ")
            }
        }

        // 通用括号修饰语递归兜底（严格拆分主体与括号内子串，防止死循环）
        if let parenTranslated = translateBracketedSuffix(text, dict: dict) {
            return parenTranslated
        }

        return text
    }

    private func translateBracketedSuffix(_ text: String, dict: [String: String]) -> String? {
        let pairs: [(Character, Character)] = [("(", ")"), ("（", "）")]
        for (openCh, closeCh) in pairs {
            guard text.last == closeCh,
                  let openIdx = text.lastIndex(of: openCh),
                  openIdx > text.startIndex else {
                continue
            }
            let base = String(text[..<openIdx]).trimmingCharacters(in: .whitespaces)
            let innerStart = text.index(after: openIdx)
            let innerEnd = text.index(before: text.endIndex)
            guard !base.isEmpty, innerStart < innerEnd else { continue }
            let inner = String(text[innerStart..<innerEnd])
            // 仅处理单层尾部括号，避免拆错嵌套结构
            guard !inner.contains(openCh), !inner.contains(closeCh) else { continue }
            let tBase = translateCore(base, dict: dict)
            let tInner = translateCore(inner, dict: dict)
            if tBase != base || tInner != inner {
                return "\(tBase) (\(tInner))"
            }
        }
        return nil
    }

    private func translatePatterns(_ text: String, dict: [String: String]) -> String? {
        let ns = text as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        let sub: (String) -> String = { part in
            self.translateCore(part, dict: dict)
        }
        for (regex, builder) in Self.compiledRules {
            if let match = regex.firstMatch(in: text, options: [], range: fullRange) {
                return builder(match, ns, sub)
            }
        }
        return nil
    }

    private static let compiledRules: [(NSRegularExpression, (NSTextCheckingResult, NSString, (String) -> String) -> String)] = {
        func rule(_ pattern: String, _ builder: @escaping (NSTextCheckingResult, NSString, (String) -> String) -> String) -> (NSRegularExpression, (NSTextCheckingResult, NSString, (String) -> String) -> String) {
            (try! NSRegularExpression(pattern: pattern, options: []), builder)
        }
        func g(_ m: NSTextCheckingResult, _ ns: NSString, _ idx: Int) -> String {
            ns.substring(with: m.range(at: idx))
        }
        return [
            // MARK: - 通用数量、时间、价格与状态模式
            rule("^(\\$[0-9.,]+)\\s*/\\s*月$") { m, ns, _ in "\(g(m, ns, 1))/mo" },
            rule("^(\\$[0-9.,]+)\\s*/\\s*GB·月$") { m, ns, _ in "\(g(m, ns, 1))/GB·mo" },
            rule("^运行\\s+([0-9]+d\\s+[0-9]+h|[0-9]+h)$") { m, ns, _ in "Up \(g(m, ns, 1))" },
            rule("^账龄\\s*([0-9,]+)天$") { m, ns, _ in "Age \(g(m, ns, 1))d" },
            rule("^抢机任务\\s*·\\s*([0-9,]+)\\s*项运行中$") { m, ns, _ in "Boot Tasks · \(g(m, ns, 1)) running" },
            rule("^([0-9,]+)\\s*项任务调度中$") { m, ns, _ in "\(g(m, ns, 1)) tasks active" },
            rule("^共\\s*([0-9,]+)\\s*组预开配置$") { m, ns, _ in "\(g(m, ns, 1)) boot configs" },
            rule("^接口延迟\\s*([0-9,]+)ms$") { m, ns, _ in "API RTT \(g(m, ns, 1))ms" },
            rule("^API 通信延迟\\s*([0-9,]+)ms$") { m, ns, _ in "API RTT \(g(m, ns, 1))ms" },
            rule("^多租户网关(正常|异常)$") { m, ns, _ in
                g(m, ns, 1) == "正常" ? "Multi-tenant gateway OK" : "Multi-tenant gateway error"
            },
            rule("^远程后端连通正常\\s*·\\s*([0-9,]+)ms$") { m, ns, _ in "Server connected · \(g(m, ns, 1))ms" },
            rule("^已连通\\s*·\\s*([0-9,]+)ms$") { m, ns, _ in "Connected · \(g(m, ns, 1))ms" },
            rule("^正常\\s*·\\s*([0-9,]+)ms$") { m, ns, _ in "Healthy · \(g(m, ns, 1))ms" },
            rule("^运行中\\s*([0-9,]+)$") { m, ns, _ in "Running \(g(m, ns, 1))" },
            rule("^云实例\\s*([0-9,]+)\\s*运行$") { m, ns, _ in "\(g(m, ns, 1)) running" },
            rule("^([0-9,]+)\\s*停$") { m, ns, _ in "\(g(m, ns, 1)) stopped" },
            rule("^有效\\s*([0-9,]+)\\s*·\\s*失效\\s*([0-9,]+)$") { m, ns, _ in
                "Active \(g(m, ns, 1)) · Invalid \(g(m, ns, 2))"
            },
            rule("^有效主账号\\s*([0-9,]+)\\s*个$") { m, ns, _ in "\(g(m, ns, 1)) active accounts" },
            rule("^有效\\s*([0-9,]+)\\s*个$") { m, ns, _ in "\(g(m, ns, 1)) active" },
            rule("^失效\\s*([0-9,]+)\\s*个$") { m, ns, _ in "\(g(m, ns, 1)) invalid" },
            rule("^多区扩展\\s*([0-9,]+)\\s*个$") { m, ns, _ in "\(g(m, ns, 1)) multi-region" },
            rule("^升级\\s*([0-9,]+)\\s*·\\s*免费\\s*([0-9,]+)$") { m, ns, _ in
                "PAYG \(g(m, ns, 1)) · Free \(g(m, ns, 2))"
            },
            rule("^满半年\\s*([0-9,]+)\\s*·\\s*满一年\\s*([0-9,]+)$") { m, ns, _ in
                "6m+ \(g(m, ns, 1)) · 1y+ \(g(m, ns, 2))"
            },
            rule("^成功率\\s*([0-9.]+)%$") { m, ns, _ in "Success \(g(m, ns, 1))%" },
            rule("^失败率\\s*([0-9.]+)%$") { m, ns, _ in "Fail \(g(m, ns, 1))%" },
            rule("^今日\\s*([0-9,]+)\\s*次$") { m, ns, _ in "Today \(g(m, ns, 1))" },
            rule("^共\\s*([0-9,]+)\\s*组任务$") { m, ns, _ in "\(g(m, ns, 1)) task groups" },
            rule("^退避中\\s*([0-9,]+)\\s*项$") { m, ns, _ in "\(g(m, ns, 1)) in backoff" },
            rule("^([0-9,]+)核$") { m, ns, _ in "\(g(m, ns, 1))C" },
            rule("^([0-9,]+)\\s*核$") { m, ns, _ in "\(g(m, ns, 1)) OCPU" },
            rule("^([0-9,]+)\\s*/\\s*([0-9,]+)\\s*核$") { m, ns, _ in "\(g(m, ns, 1)) / \(g(m, ns, 2)) OCPU" },
            rule("^([0-9,]+)\\s*GB\\s*内存$") { m, ns, _ in "\(g(m, ns, 1)) GB RAM" },
            rule("^卷\\s*([0-9.,]+)/([0-9.,]+)G$") { m, ns, _ in "Vol \(g(m, ns, 1))/\(g(m, ns, 2))G" },
            rule("^卷容量\\s*([0-9.,]+)\\s*GB$") { m, ns, _ in "Volume \(g(m, ns, 1)) GB" },
            rule("^卷容量（(.+?)）$") { m, ns, t in "Volume Size (\(t(g(m, ns, 1))))" },
            rule("^上限\\s*([0-9.,]+)\\s*GB$") { m, ns, _ in "Limit \(g(m, ns, 1)) GB" },
            rule("^剩余\\s*([0-9.,]+)G$") { m, ns, _ in "\(g(m, ns, 1))G left" },
            rule("^剩余\\s*([0-9.,]+)s$") { m, ns, _ in "\(g(m, ns, 1))s left" },
            rule("^可用\\s*([0-9,]+)\\s*个$") { m, ns, _ in "\(g(m, ns, 1)) available" },
            rule("^([0-9,]+)ms\\s*最优$") { m, ns, _ in "\(g(m, ns, 1))ms best" },
            rule("^([0-9,]+)/([0-9,]+)\\s*在线$") { m, ns, _ in "\(g(m, ns, 1))/\(g(m, ns, 2)) online" },
            rule("^([0-9,]+)/([0-9,]+)\\s*启用$") { m, ns, _ in "\(g(m, ns, 1))/\(g(m, ns, 2)) enabled" },
            rule("^([0-9,]+)\\s*路就绪$") { m, ns, _ in "\(g(m, ns, 1)) channels ready" },
            rule("^([0-9,]+)\\s*区域$") { m, ns, _ in "\(g(m, ns, 1)) Regions" },
            rule("^([0-9,]+)\\s*任务$") { m, ns, _ in "\(g(m, ns, 1)) Tasks" },
            rule("^([0-9,]+)\\s*租户$") { m, ns, _ in "\(g(m, ns, 1)) Tenants" },
            rule("^([0-9,]+)\\s*个租户$") { m, ns, _ in "\(g(m, ns, 1)) tenants" },
            rule("^([0-9,]+)\\s*桶$") { m, ns, _ in "\(g(m, ns, 1)) Buckets" },
            rule("^([0-9,]+)\\s*卷$") { m, ns, _ in "\(g(m, ns, 1)) Volumes" },
            rule("^([0-9,]+)\\s*仓库$") { m, ns, _ in "\(g(m, ns, 1)) Repos" },
            rule("^([0-9,]+)\\s*镜像$") { m, ns, _ in "\(g(m, ns, 1)) Images" },
            rule("^([0-9,]+)\\s*人$") { m, ns, _ in "\(g(m, ns, 1)) Contacts" },
            rule("^([0-9,]+)\\s*块$") { m, ns, _ in "\(g(m, ns, 1))" },
            rule("^([0-9,]+)\\s*未读$") { m, ns, _ in "\(g(m, ns, 1)) unread" },
            rule("^([0-9,]+)\\s*个异常$") { m, ns, _ in "\(g(m, ns, 1)) abnormal" },
            rule("^([0-9,]+)\\s*台（([0-9,]+)\\s*运行中）$") { m, ns, _ in
                "\(g(m, ns, 1)) instances (\(g(m, ns, 2)) running)"
            },
            rule("^([0-9,]+)\\s*台(?:实例)?\\s*[（(](.+?)[)）]$") { m, ns, t in
                "\(g(m, ns, 1)) inst (\(t(g(m, ns, 2))))"
            },
            rule("^([0-9,]+)\\s*台实例$") { m, ns, _ in "\(g(m, ns, 1)) instances" },
            rule("^([0-9,]+)\\s*台$") { m, ns, _ in "\(g(m, ns, 1)) inst" },
            rule("^([0-9,]+)\\s*条$") { m, ns, _ in "\(g(m, ns, 1)) items" },
            rule("^([0-9,]+)\\s*项$") { m, ns, _ in "\(g(m, ns, 1)) items" },
            rule("^([0-9,]+)\\s*个$") { m, ns, _ in "\(g(m, ns, 1))" },
            rule("^([0-9,]+)\\s*秒$") { m, ns, _ in "\(g(m, ns, 1))s" },
            rule("^([0-9,]+)s\\s*/\\s*轮$") { m, ns, _ in "\(g(m, ns, 1))s / cycle" },
            rule("^每\\s*([0-9,]+)h$") { m, ns, _ in "Every \(g(m, ns, 1))h" },
            rule("^退避\\s*([0-9,]+)s$") { m, ns, _ in "Backoff \(g(m, ns, 1))s" },
            rule("^已发送\\s*([0-9,]+)s$") { m, ns, _ in "Sent \(g(m, ns, 1))s" },
            rule("^重新发送验证码\\s*\\(([0-9,]+)s\\)$") { m, ns, _ in "Resend Code (\(g(m, ns, 1))s)" },
            rule("^共\\s*([0-9,+]+)\\s*台$") { m, ns, _ in "\(g(m, ns, 1)) Total" },
            rule("^共\\s*([0-9,+]+)\\s*条$") { m, ns, _ in "Total \(g(m, ns, 1))" },
            rule("^共\\s*([0-9,+]+)\\s*项$") { m, ns, _ in "Total \(g(m, ns, 1))" },
            rule("^共\\s*([0-9,+]+)\\s*个站点$") { m, ns, _ in "\(g(m, ns, 1)) zones" },
            rule("^([0-9,]+)\\s*条解析记录$") { m, ns, _ in "\(g(m, ns, 1)) DNS records" },
            rule("^今日放货\\s*([0-9,]+)\\s*区$") { m, ns, _ in "\(g(m, ns, 1)) in stock today" },
            rule("^可选\\s*([0-9,]+)\\s*区$") { m, ns, _ in "\(g(m, ns, 1)) available" },
            rule("^已选\\s*([0-9,]+)\\s*区$") { m, ns, _ in "\(g(m, ns, 1)) selected" },
            rule("^附属\\s*([0-9,]+)\\s*块$") { m, ns, _ in "\(g(m, ns, 1)) Secondary" },
            rule("^已配\\s*([0-9,]+)\\s*项\\s*Key$") { m, ns, _ in "\(g(m, ns, 1)) Keys set" },
            rule("^封禁中\\s*([0-9,]+)\\s*个$") { m, ns, _ in "\(g(m, ns, 1)) banned" },
            rule("^已识别\\s*([0-9,]+)\\s*项$") { m, ns, _ in "\(g(m, ns, 1)) detected" },
            rule("^全部\\s+([0-9,]+)$") { m, ns, _ in "All \(g(m, ns, 1))" },
            rule("^仓库\\s+([0-9,]+)$") { m, ns, _ in "Repos \(g(m, ns, 1))" },
            rule("^公开\\s+([0-9,]+)$") { m, ns, _ in "Public \(g(m, ns, 1))" },
            rule("^私有\\s+([0-9,]+)$") { m, ns, _ in "Private \(g(m, ns, 1))" },
            rule("^免费额\\s+([0-9.,]+)G$") { m, ns, _ in "Free \(g(m, ns, 1))G" },
            rule("^成功\\s+([0-9,/]+)$") { m, ns, _ in "OK \(g(m, ns, 1))" },
            rule("^失败\\s+([0-9,]+)$") { m, ns, _ in "Fail \(g(m, ns, 1))" },
            rule("^昨日\\s*([0-9,]+)\\s*·\\s*今日\\s*([0-9,]+)$") { m, ns, _ in
                "Yest \(g(m, ns, 1)) · Today \(g(m, ns, 2))"
            },
            rule("^今日已发\\s*([0-9,]+)\\s*/\\s*([0-9,]+)$") { m, ns, _ in
                "Sent today \(g(m, ns, 1)) / \(g(m, ns, 2))"
            },
            rule("^实例\\s*([0-9,]+)\\s*台$") { m, ns, _ in "\(g(m, ns, 1)) instances" },
            rule("^抢机任务\\s*([0-9,]+)\\s*项$") { m, ns, _ in "\(g(m, ns, 1)) boot tasks" },

            // MARK: - 认证、安全、二步验证与版本检查
            rule("^账号\\s*(.+?)\\s*已启用双因素保护，请输入验证器中的 6 位动态口令$") { m, ns, _ in
                "Account \(g(m, ns, 1)) has 2FA enabled. Enter the 6-digit code from your authenticator app."
            },
            rule("^账号\\s*(.+?)\\s*已启用消息验证码保护，请输入推送至通知渠道的 6 位验证码$") { m, ns, _ in
                "Account \(g(m, ns, 1)) has message verification enabled. Enter the 6-digit code sent to your notification channel."
            },
            rule("^服务端\\s+(.+)$") { m, ns, _ in "Server \(g(m, ns, 1))" },
            rule("^OCI-Pool iOS\\s+(.+?)\\s*·\\s*端侧私钥硬件级隔离$") { m, ns, t in
                "OCI-Pool iOS \(t(g(m, ns, 1))) · Hardware-isolated local keys"
            },
            rule("^演示模式：客户端\\s*(.+?)\\s*已是最新$") { m, ns, _ in
                "Demo Mode: Client \(g(m, ns, 1)) is up to date"
            },
            rule("^发现服务端新版本：(.+?)\\s*→\\s*(.+?)（(.+?)）$") { m, ns, t in
                "Server update available: \(g(m, ns, 1)) → \(g(m, ns, 2)) (\(t(g(m, ns, 3))))"
            },
            rule("^服务端已是最新版本\\s*(.+?)（(.+?)）$") { m, ns, t in
                "Server is up to date: \(g(m, ns, 1)) (\(t(g(m, ns, 2))))"
            },
            rule("^已进入演示预览模式（(.+?)）$") { m, ns, _ in
                "Entered Demo Mode (\(g(m, ns, 1)))"
            },

            // MARK: - 诊断报告行
            rule("^纳管租户:\\s*([0-9,]+)\\s*个（正常\\s*([0-9,]+)）$") { m, ns, _ in
                "Tenants: \(g(m, ns, 1)) (\(g(m, ns, 2)) active)"
            },
            rule("^纳管实例:\\s*([0-9,]+)\\s*台（运行中\\s*([0-9,]+)）$") { m, ns, _ in
                "Instances: \(g(m, ns, 1)) (\(g(m, ns, 2)) running)"
            },
            rule("^预开任务:\\s*([0-9,]+)\\s*个（运行中\\s*([0-9,]+)）$") { m, ns, _ in
                "Boot Tasks: \(g(m, ns, 1)) (\(g(m, ns, 2)) running)"
            },
            rule("^代理池节点:\\s*([0-9,]+)/([0-9,]+)\\s*在线$") { m, ns, _ in
                "Proxy Nodes: \(g(m, ns, 1))/\(g(m, ns, 2)) online"
            },
            rule("^Boot SSE=(.+)$") { m, ns, t in "Boot SSE=\(t(g(m, ns, 1)))" },
            rule("^SysLog SSE=(.+)$") { m, ns, t in "SysLog SSE=\(t(g(m, ns, 1)))" },

            // MARK: - 概览、租户、实例、VNIC、存储、抢机与工具动态句式
            rule("^([0-9,]+)/([0-9,]+)\\s*个租户就绪\\s*·\\s*跨区 API 正常\\s*·\\s*探活率\\s*([0-9.]+)%$") { m, ns, _ in
                "\(g(m, ns, 1))/\(g(m, ns, 2)) tenants ready · Cross-region API OK · \(g(m, ns, 3))% healthy"
            },
            rule("^搜索名称或代码（共\\s*([0-9,]+)\\s*项）\\.\\.\\.$") { m, ns, _ in
                "Search name or code (\(g(m, ns, 1)) items)..."
            },
            rule("^([0-9,]+)\\s*块网卡\\s*·\\s*([0-9,]+)\\s*个 IPv6\\s*·\\s*增删附属网卡$") { m, ns, _ in
                "\(g(m, ns, 1)) VNICs · \(g(m, ns, 2)) IPv6 · Manage secondary VNICs"
            },
            rule("^(.+?)\\s*·\\s*附属弹性网卡与多 IPv6 编排$") { m, ns, _ in
                "\(g(m, ns, 1)) · Secondary VNIC & multi-IPv6 orchestration"
            },
            rule("^IP 纯净度评分\\s*([0-9]+)/100\\s*·\\s*(.+)$") { m, ns, t in
                "IP Purity Score \(g(m, ns, 1))/100 · \(t(g(m, ns, 2)))"
            },
            rule("^IP 纯净度已刷新：([0-9]+)/100（(.+?)）$") { m, ns, t in
                "IP purity refreshed: \(g(m, ns, 1))/100 (\(t(g(m, ns, 2))))"
            },
            rule("^IP 归属已刷新：(.+?)（(.+?)）$") { m, ns, t in
                "IP profile refreshed: \(t(g(m, ns, 1))) (\(t(g(m, ns, 2))))"
            },
            rule("^滥用分\\s*([0-9]+)\\s*\\((.+?)\\)$") { m, ns, t in
                "Abuse Score \(g(m, ns, 1)) (\(t(g(m, ns, 2))))"
            },
            rule("^风险指标缺失\\s*\\((.+?)\\)$") { m, ns, t in
                "Risk metrics unavailable (\(t(g(m, ns, 1))))"
            },
            rule("^IPv6 地址\\s*\\(([0-9,]+)\\)$") { m, ns, _ in "IPv6 Addresses (\(g(m, ns, 1)))" },
            rule("^性能档位 VPU\\s*([0-9]+)\\s*/\\s*120$") { m, ns, _ in "Performance Tier VPU \(g(m, ns, 1)) / 120" },
            rule("^当前\\s*([0-9.]+)\\s*GB\\s*·\\s*(?:OCI )?仅支持在线扩容$") { m, ns, _ in
                "Current \(g(m, ns, 1)) GB · Online expand only"
            },
            rule("^引导卷已更新为\\s*([0-9.]+)\\s*GB\\s*·\\s*VPU\\s*([0-9]+)$") { m, ns, _ in
                "Boot volume updated to \(g(m, ns, 1)) GB · VPU \(g(m, ns, 2))"
            },
            rule("^理论估算:\\s*(.+?)\\s*IOPS\\s*·\\s*(.+?)\\s*MB/s$") { m, ns, _ in
                "Est: \(g(m, ns, 1)) IOPS · \(g(m, ns, 2)) MB/s"
            },
            rule("^调整后理论估算:\\s*(.+?)\\s*IOPS\\s*·\\s*(.+?)\\s*MB/s$") { m, ns, _ in
                "Updated Est: \(g(m, ns, 1)) IOPS · \(g(m, ns, 2)) MB/s"
            },
            rule("^CPU 核心数：([0-9]+)\\s*OCPU$") { m, ns, _ in "CPU Cores: \(g(m, ns, 1)) OCPU" },
            rule("^物理内存：([0-9]+)\\s*GB$") { m, ns, _ in "Memory: \(g(m, ns, 1)) GB" },
            rule("^LATENCY \\(RTT\\)\\s*·\\s*([0-9,]+)\\s*次采样$") { m, ns, _ in
                "LATENCY (RTT) · \(g(m, ns, 1)) samples"
            },
            rule("^状态\\s+(.+?)\\s*·\\s*退出码\\s+(.+)$") { m, ns, _ in
                "State \(g(m, ns, 1)) · Exit Code \(g(m, ns, 2))"
            },
            rule("^\\[ok\\] 状态=(.+?)\\s+退出码=(.+)$") { m, ns, _ in
                "[ok] State=\(g(m, ns, 1)) ExitCode=\(g(m, ns, 2))"
            },
            rule("^\\[ok\\] 命令已下发，commandId=(.+?)，正在轮询输出…$") { m, ns, _ in
                "[ok] Command sent, commandId=\(g(m, ns, 1)), polling output..."
            },
            rule("^▶ 正在通过 /ws/ssh 连接\\s*(.+?)…$") { m, ns, _ in
                "▶ Connecting via /ws/ssh to \(g(m, ns, 1))..."
            },
            rule("^▶ 正在加载\\s*(.+?)\\s*SSH 配置与 RunCommand 历史…$") { m, ns, _ in
                "▶ Loading SSH config & RunCommand history for \(g(m, ns, 1))..."
            },
            rule("^▶ 准备重装\\s*(.+?)\\s*→\\s*(.+?)…$") { m, ns, _ in
                "▶ Preparing reinstall \(g(m, ns, 1)) → \(g(m, ns, 2))..."
            },
            rule("^开始 DD 重装\\s*\\((.+?)\\)$") { m, ns, _ in "Start DD Reinstall (\(g(m, ns, 1)))" },
            rule("^⚡ 立即启动(.+?)任务$") { m, ns, t in "⚡ Start \(t(g(m, ns, 1))) Task" },
            rule("^立即执行一次\\s*(.+?)\\s*采样$") { m, ns, _ in "Run \(g(m, ns, 1)) Probe Now" },
            rule("^确认清理\\s*([0-9,]+)\\s*块网卡$") { m, ns, _ in "Remove \(g(m, ns, 1)) VNICs" },
            rule("^该操作将卸载并删除此实例上的全部\\s*([0-9,]+)\\s*块附属网卡及其关联的公网 IPv4 / IPv6（主网卡不受影响）。$") { m, ns, _ in
                "This will detach and delete all \(g(m, ns, 1)) secondary VNICs and their associated public IPv4/IPv6 addresses (primary VNIC is unaffected)."
            },
            rule("^仅在每日\\s*(.+?)\\s*~\\s*(.+?)\\s*期间尝试抢机，其余时间静默挂起$") { m, ns, _ in
                "Only attempts booting daily between \(g(m, ns, 1)) and \(g(m, ns, 2)); paused otherwise"
            },
            rule("^轮询间隔\\s*([0-9]+)s\\s*\\((.+?)\\)\\s*·\\s*策略:\\s*(.+)$") { m, ns, t in
                "Interval \(g(m, ns, 1))s (\(t(g(m, ns, 2)))) · Policy: \(t(g(m, ns, 3)))"
            },
            rule("^轮询间隔\\s*([0-9]+)s\\s*\\((.+?)\\)$") { m, ns, t in
                "Interval \(g(m, ns, 1))s (\(t(g(m, ns, 2))))"
            },
            rule("^轮询间隔\\s*([0-9]+)s\\s*·\\s*策略:\\s*(.+)$") { m, ns, t in
                "Interval \(g(m, ns, 1))s · Policy: \(t(g(m, ns, 2)))"
            },
            rule("^全天执行\\s*([0-9:–\\-~]+)$") { m, ns, _ in
                "All Day \(g(m, ns, 1))"
            },
            rule("^凌晨时段\\s*([0-9:–\\-~]+)$") { m, ns, _ in
                "Early Morning \(g(m, ns, 1))"
            },
            rule("^白天时段\\s*([0-9:–\\-~]+)$") { m, ns, _ in
                "Daytime \(g(m, ns, 1))"
            },
            rule("^夜间(?:/自定义|时段)?\\s*([0-9:–\\-~]+)$") { m, ns, _ in
                "Night \(g(m, ns, 1))"
            },
            rule("^Out of host capacity[:：]\\s*触发甲骨文官方库存熔断，阶梯智能退避至\\s*([0-9]+)s\\s*周期\\s*\\(第\\s*([0-9,]+)\\s*次探测\\)$") { m, ns, _ in
                "Out of host capacity: Oracle capacity circuit breaker triggered, smart backoff to \(g(m, ns, 1))s (attempt #\(g(m, ns, 2)))"
            },
            rule("^Out of host capacity \\(500 InternalError\\)\\s*·\\s*命中智能避让，退避间隔自动阶梯升至\\s*([0-9]+)s\\s*\\(第\\s*([0-9,]+)\\s*次探测\\)$") { m, ns, _ in
                "Out of host capacity (500 InternalError) · Smart backoff stepped up to \(g(m, ns, 1))s (attempt #\(g(m, ns, 2)))"
            },
            rule("^丢包\\s*([0-9.]+%)$") { m, ns, _ in "Loss \(g(m, ns, 1))" },
            rule("^抖动\\s*([0-9.]+ms)$") { m, ns, _ in "Jitter \(g(m, ns, 1))" },
            rule("^弹性公网 IP:\\s*([0-9,/]+)\\s*已分配$") { m, ns, _ in "Public IP: \(g(m, ns, 1)) assigned" },
            rule("^([0-9,]+)\\s*台运行$") { m, ns, _ in "\(g(m, ns, 1)) running" },
            rule("^原生\\s*(.+)$") { m, ns, t in "Native \(t(g(m, ns, 1)))" },
            rule("^广播\\s*(.+)$") { m, ns, t in "Broadcast \(t(g(m, ns, 1)))" },
            rule("^(.+?)\\s*\\((AS[0-9]+)\\)$") { m, ns, t in "\(t(g(m, ns, 1))) (\(g(m, ns, 2)))" },
            rule("^(.+?)\\s*\\(([0-9,]+)\\s*ms\\)$") { m, ns, t in "\(t(g(m, ns, 1))) (\(g(m, ns, 2)) ms)" },
            rule("^今天\\s+([0-9:]+)$") { m, ns, _ in "Today \(g(m, ns, 1))" },
            rule("^昨天\\s+([0-9:]+)$") { m, ns, _ in "Yesterday \(g(m, ns, 1))" },
            rule("^([0-9,]+)\\s*天前$") { m, ns, _ in "\(g(m, ns, 1))d ago" },
            rule("^([0-9,]+)\\s*小时前$") { m, ns, _ in "\(g(m, ns, 1))h ago" },
            rule("^([0-9,]+)\\s*分钟前$") { m, ns, _ in "\(g(m, ns, 1))m ago" },
            rule("^OCI GenAI\\s*·\\s*上下文\\s*([0-9A-Za-z]+)$") { m, ns, _ in "OCI GenAI · \(g(m, ns, 1)) Context" },
            rule("^近期失败\\s*([0-9,]+)\\s*次，已自动启用退避轮询保护$") { m, ns, _ in
                "\(g(m, ns, 1)) recent failures; backoff polling enabled automatically"
            },
            rule("^编辑抢机配置 #([0-9]+)$") { m, ns, _ in "Edit Boot Config #\(g(m, ns, 1))" },
            rule("^编辑保存将调用 /boot/updateBoot 直接更新原任务 #([0-9]+)，不会新建重复任务。$") { m, ns, _ in
                "Saving calls /boot/updateBoot to update task #\(g(m, ns, 1)) in place without creating duplicates."
            },
            rule("^剩余配额利用:\\s*([0-9]+)/4 OCPU\\s*·\\s*引导卷:\\s*([0-9]+)/200 GB\\s*·\\s*(.+)$") { m, ns, t in
                "Quota: \(g(m, ns, 1))/4 OCPU · Boot Vol: \(g(m, ns, 2))/200 GB · \(t(g(m, ns, 3)))"
            },
            rule("^(.+?)\\s*·\\s*架构与机型创建后不可修改$") { m, ns, _ in
                "\(g(m, ns, 1)) · Arch & shape cannot be changed after creation"
            },
            rule("^官方最新构建 Minimal 精简内核\\s*·\\s*(.+?)\\s*架构$") { m, ns, _ in
                "Official Minimal image · \(g(m, ns, 1)) arch"
            },
            rule("^目标区域:\\s*(.+?)\\s*·\\s*自动适配 Ubuntu 24\\.04 官方镜像$") { m, ns, _ in
                "Target Region: \(g(m, ns, 1)) · Auto-selects official Ubuntu 24.04"
            },
            rule("^已绑定\\s*([0-9]+)\\s*/\\s*3\\s*枚 OCI API 签名密钥$") { m, ns, _ in
                "\(g(m, ns, 1)) / 3 OCI API signing keys bound"
            },
            rule("^用户\\s*(.+?)\\s*的控制台密码已重置，请立即复制保存。出于安全策略，关闭此窗口后本机不会缓存明文密码。$") { m, ns, _ in
                "Console password for \(g(m, ns, 1)) has been reset. Copy and save it now — plaintext passwords are never cached after closing."
            },
            rule("^将从 OCI-Pool 删除租户「(.+?)」的 API 配置与关联定时抢机任务（不会销毁 OCI 云端已运行实例）。$") { m, ns, _ in
                "Removes tenant \"\(g(m, ns, 1))\" API config and scheduled boot tasks from OCI-Pool (running OCI cloud instances are not terminated)."
            },
            rule("^请输入租户全称「(.+?)」以确认删除：$") { m, ns, _ in
                "Type tenant name \"\(g(m, ns, 1))\" to confirm deletion:"
            },
            rule("^订阅选中的\\s*([0-9,]+)\\s*个区域$") { m, ns, _ in
                "Subscribe \(g(m, ns, 1)) Selected Regions"
            },
            rule("^未找到匹配「(.+?)」的可订阅区域$") { m, ns, _ in
                "No available regions matching \"\(g(m, ns, 1))\""
            },
            rule("^当前共有 ([0-9,]+) 组预开任务，可切换至「全部」查看。$") { m, ns, _ in
                let count = g(m, ns, 1)
                return "\(count) scheduled boot \(count == "1" ? "task" : "tasks"). Select All to see them."
            },
            rule("^已载入的\\s*([0-9,]+)\\s*条消息中暂无未读$") { m, ns, _ in
                "No unread messages among \(g(m, ns, 1)) loaded"
            },
            rule("^加载更多（已载入\\s*([0-9,]+)\\s*/\\s*([0-9,]+)）$") { m, ns, _ in
                "Load More (\(g(m, ns, 1)) / \(g(m, ns, 2)) loaded)"
            },
            rule("^块存储与引导卷（([0-9.,]+)\\s*/\\s*200 GB 免费池）$") { m, ns, _ in
                "Block & Boot Volumes (\(g(m, ns, 1)) / 200 GB Free Pool)"
            },
            rule("^对象列表（([0-9,]+)\\s*个）$") { m, ns, _ in "Objects (\(g(m, ns, 1)))" },
            rule("^预认证请求 PAR（([0-9,]+)\\s*条）$") { m, ns, _ in "Pre-Auth Requests (\(g(m, ns, 1)))" },
            rule("^([0-9,]+)\\s*个镜像版本\\s*·\\s*(.+)$") { m, ns, _ in
                "\(g(m, ns, 1)) tags · \(g(m, ns, 2))"
            },
            rule("^IP 白名单已启用（共\\s*([0-9,]+)\\s*条规则）$") { m, ns, _ in
                "IP Whitelist enabled (\(g(m, ns, 1)) rules)"
            },
            rule("^IP 白名单未启用（已存\\s*([0-9,]+)\\s*条）$") { m, ns, _ in
                "IP Whitelist disabled (\(g(m, ns, 1)) saved)"
            },
            rule("^白名单规则列表（([0-9,]+)\\s*条）$") { m, ns, _ in "Whitelist Rules (\(g(m, ns, 1)))" },
            rule("^爆破封禁记录（([0-9,]+)\\s*条）$") { m, ns, _ in "Brute-Force Bans (\(g(m, ns, 1)))" },
            rule("^运维备忘录（([0-9,]+)\\s*篇加密笔记）$") { m, ns, _ in "Ops Memos (\(g(m, ns, 1)) encrypted)" },
            rule("^巡检周期：每\\s*([0-9,]+)\\s*小时$") { m, ns, _ in "Check interval: every \(g(m, ns, 1))h" },
            rule("^已配置（(.+?)），留空保持不变$") { m, ns, _ in "Configured (\(g(m, ns, 1))), leave blank to keep" },
            rule("^清空面板中已保存的\\s*(.+?)\\s*Key$") { m, ns, _ in "Clear saved \(g(m, ns, 1)) Key" },
            rule("^粘贴\\s*(.+?)\\s*API Key$") { m, ns, _ in "Paste \(g(m, ns, 1)) API Key" },
            rule("^额度：(.+?)\\s*·\\s*(.+)$") { m, ns, t in "Quota: \(t(g(m, ns, 1))) · \(t(g(m, ns, 2)))" },
            rule("^(.+?)\\s*DNS 解析记录$") { m, ns, _ in "\(g(m, ns, 1)) DNS Records" },
            rule("^切换\\s*(.+?)\\s*域名站点$") { m, ns, _ in "Switch \(g(m, ns, 1)) Zone" },
            rule("^新增\\s*(.+?)\\s*记录$") { m, ns, _ in "Add \(g(m, ns, 1)) Record" },
            rule("^暂无\\s*(.+?)\\s*站点$") { m, ns, _ in "No \(g(m, ns, 1)) zones" },
            rule("^当前账号下暂无\\s*(.+?)\\s*站点$") { m, ns, _ in "No \(g(m, ns, 1)) zones in current account" },
            rule("^(.+?)\\s*站点拉取失败$") { m, ns, _ in "Failed to load \(g(m, ns, 1)) zones" },
            rule("^(.+?)\\s*读取失败$") { m, ns, _ in "Failed to load \(g(m, ns, 1))" },
            rule("^正在拉取\\s*(.+?)\\s*站点与 DNS 解析记录…$") { m, ns, _ in
                "Loading \(g(m, ns, 1)) zones & DNS records..."
            },
            rule("^若尚未绑定服务商凭据，请前往「密钥配置」填入 API 凭据并启用\\s*(.+?)。$") { m, ns, _ in
                "If credentials are not configured yet, open Key Config to enter API credentials and enable \(g(m, ns, 1))."
            },
            rule("^正在同步服务端当前\\s*(.+?)\\s*配置…$") { m, ns, _ in
                "Syncing server \(g(m, ns, 1)) config..."
            },
            rule("^正在测活代理节点\\s*(.+?)\\.\\.\\.$") { m, ns, _ in "Testing proxy node \(g(m, ns, 1))..." },
            rule("^启用\\s*(.+?)\\s*探测节点$") { m, ns, _ in "Enable \(g(m, ns, 1)) probe node" },
            // MARK: - 演示模式动态 Toast（需置于泛化状态规则之前，避免被截胡）
            rule("^演示模式：(.+?)\\s*配置已保存$") { m, ns, t in "Demo: \(t(g(m, ns, 1))) config saved" },
            rule("^演示模式：(.+?)\\s*SSH 连通正常$") { m, ns, t in "Demo: \(t(g(m, ns, 1))) SSH OK" },
            rule("^演示模式：(.+?)\\s*已保存$") { m, ns, t in "Demo: \(t(g(m, ns, 1))) saved" },
            rule("^演示模式：卷配置已更新为\\s*([0-9]+)\\s*GB\\s*·\\s*VPU\\s*([0-9]+)$") { m, ns, _ in
                "Demo: Volume updated to \(g(m, ns, 1)) GB · VPU \(g(m, ns, 2))"
            },
            rule("^演示模式：已为\\s*(.+?)\\s*新增 IPv6 地址$") { m, ns, _ in "Demo: Added IPv6 for \(g(m, ns, 1))" },
            rule("^演示模式：已创建 IAM 用户\\s*(.+)$") { m, ns, _ in "Demo: Created IAM user \(g(m, ns, 1))" },
            rule("^演示模式：已同步租户\\s*(.+?)\\s*的云端实例列表$") { m, ns, _ in "Demo: Synced instances for \(g(m, ns, 1))" },
            rule("^演示模式：已向\\s*(.+?)\\s*发送测试消息$") { m, ns, t in "Demo: Sent test message to \(t(g(m, ns, 1)))" },
            rule("^演示模式：已导入租户\\s*(.+)$") { m, ns, _ in "Demo: Imported tenant \(g(m, ns, 1))" },
            rule("^演示模式：已提交\\s*(\\S+)\\s+(.+?)\\s*备份$") { m, ns, t in
                "Demo: Submitted \(t(g(m, ns, 2))) backup for \(g(m, ns, 1))"
            },
            rule("^演示模式：已新增\\s*([0-9]+)\\s*块附属 VNIC$") { m, ns, _ in "Demo: Added \(g(m, ns, 1)) secondary VNICs" },
            rule("^演示模式：已新增\\s*(.+?)\\s*安全规则$") { m, ns, _ in "Demo: Added \(g(m, ns, 1)) security rule" },
            rule("^演示模式：已更新为\\s*([0-9]+)C\\s*/\\s*([0-9]+)G$") { m, ns, _ in
                "Demo: Updated to \(g(m, ns, 1))C / \(g(m, ns, 2))G"
            },
            rule("^演示模式：已更新任务 #([0-9]+) 配置$") { m, ns, _ in "Demo: Updated task #\(g(m, ns, 1))" },
            rule("^演示模式：已解封\\s*(.+)$") { m, ns, _ in "Demo: Unbanned \(g(m, ns, 1))" },
            rule("^演示模式：已订阅\\s*([0-9]+)\\s*个新区域$") { m, ns, _ in "Demo: Subscribed \(g(m, ns, 1)) new regions" },
            rule("^演示模式：租户\\s*(.+?)\\s*探活正常（API 200）$") { m, ns, _ in
                "Demo: Tenant \(g(m, ns, 1)) healthy (API 200)"
            },

            rule("^(.+?)\\s*SSH 连接成功$") { m, ns, t in "\(t(g(m, ns, 1))) SSH connected" },
            rule("^(.+?)\\s*配置已保存$") { m, ns, t in "\(t(g(m, ns, 1))) config saved" },
            rule("^(.+?)\\s*(已启用|已关闭|已停用)$") { m, ns, t in "\(g(m, ns, 1)) \(t(g(m, ns, 2)))" },
            rule("^(.+?)\\s*·\\s*(已签发恢复码|未签发恢复码)$") { m, ns, t in
                "\(g(m, ns, 1)) · \(t(g(m, ns, 2)))"
            },
            rule("^(.+?)\\s*放行规则$") { m, ns, _ in "\(g(m, ns, 1)) allow rule" },
            rule("^已删除规则\\s*(.+)$") { m, ns, _ in "Deleted rule \(g(m, ns, 1))" },
            rule("^已卸载附属网卡\\s*(.+)$") { m, ns, _ in "Detached VNIC \(g(m, ns, 1))" },
            rule("^已删除 IAM 用户\\s*(.+)$") { m, ns, _ in "Deleted IAM user \(g(m, ns, 1))" },
            rule("^已启用用户\\s*(.+)$") { m, ns, _ in "Enabled user \(g(m, ns, 1))" },
            rule("^已禁用用户\\s*(.+)$") { m, ns, _ in "Disabled user \(g(m, ns, 1))" },
            rule("^已移除租户\\s*(.+)$") { m, ns, _ in "Removed tenant \(g(m, ns, 1))" },
            rule("^已更新租户别名为\\s*(.+)$") { m, ns, _ in "Tenant alias updated to \(g(m, ns, 1))" },
            rule("^实例名称已更新为\\s*(.+)$") { m, ns, _ in "Instance renamed to \(g(m, ns, 1))" },
            rule("^已校验并启动抢机任务（(.+?)）$") { m, ns, _ in "Validated & started boot task (\(g(m, ns, 1)))" },
            rule("^已向\\s*(.+?)\\s*发送启动指令$") { m, ns, _ in "Sent start command to \(g(m, ns, 1))" },
            rule("^已向\\s*(.+?)\\s*发送停止指令$") { m, ns, _ in "Sent stop command to \(g(m, ns, 1))" },
            rule("^已开启\\s*(.+?)\\s*双栈 IPv6$") { m, ns, _ in "Enabled dual-stack IPv6 on \(g(m, ns, 1))" },
            rule("^已提交\\s*(.+?)\\s*弹性公网 IP 轮换任务$") { m, ns, _ in
                "Submitted public IP rotation for \(g(m, ns, 1))"
            },
            rule("^已复制\\s*([0-9,]+)\\s*个公网 IP 至剪贴板$") { m, ns, _ in
                "Copied \(g(m, ns, 1)) public IPs to clipboard"
            },
            rule("^已自动识别并填充\\s*([0-9,]+)\\s*个配置字段$") { m, ns, _ in
                "Auto-detected and filled \(g(m, ns, 1)) fields"
            },
            rule("^已导出加密迁移归档（([0-9,]+)\\s*字节）$") { m, ns, _ in
                "Exported encrypted migration archive (\(g(m, ns, 1)) bytes)"
            },
            rule("^已拉取并复制 OpenAPI 3\\.0\\.3 JSON 规范（([0-9,]+)\\s*个接口）$") { m, ns, _ in
                "Fetched & copied OpenAPI 3.0.3 JSON (\(g(m, ns, 1)) endpoints)"
            },
            rule("^已收到请求（模型：(.+?)）。连接真实远程后端后将通过 /ws/aiChat 流式返回。$") { m, ns, _ in
                "Request received (model: \(g(m, ns, 1))). Connect a live backend for /ws/aiChat streaming."
            },
            rule("^该实例暂无\\s*(.+?)\\s*历史探针采样数据。安装监控探针并在「网络与 VPS 探针」绑定检测任务后，此处将自动展示真实 7 天延迟曲线与丢包率。$") { m, ns, _ in
                "No \(g(m, ns, 1)) probe history yet. Install the agent and bind a task under Network & VPS Probes to view 7-day latency and loss."
            },
            rule("^原因：(.+?)（如后端尚未升级至含 /api/oci/ip-reputation 的版本，更新重启后即可显示实时评分）$") { m, ns, t in
                "Reason: \(t(g(m, ns, 1))) (Upgrade & restart backend to enable /api/oci/ip-reputation live scoring)"
            },
            rule("^(.+?)（([0-9,]+)\\s*字节）$") { m, ns, _ in "\(g(m, ns, 1)) (\(g(m, ns, 2)) bytes)" },
            rule("^SSE 连接失败 \\(HTTP ([0-9]+)\\)$") { m, ns, _ in "SSE connection failed (HTTP \(g(m, ns, 1)))" },
            rule("^请求失败 \\(HTTP ([0-9]+)\\)$") { m, ns, _ in "Request failed (HTTP \(g(m, ns, 1)))" },

            // MARK: - 序号标识与计数括号（置底兜底）
            rule("^实例 #([0-9]+)$") { m, ns, _ in "Instance #\(g(m, ns, 1))" },
            rule("^实例子网 #([0-9]+)$") { m, ns, _ in "Instance Subnet #\(g(m, ns, 1))" },
            rule("^租户 #([0-9]+)$") { m, ns, _ in "Tenant #\(g(m, ns, 1))" },
            rule("^代理 #([0-9]+)$") { m, ns, _ in "Proxy #\(g(m, ns, 1))" },
            rule("^节点 #([0-9]+)$") { m, ns, _ in "Node #\(g(m, ns, 1))" },
            rule("^收件人 #([0-9]+)$") { m, ns, _ in "Recipient #\(g(m, ns, 1))" },
            rule("^系统通知 #([0-9]+)$") { m, ns, _ in "Notification #\(g(m, ns, 1))" },
            rule("^(.+?)\\s*\\(([0-9,/]+)\\)$") { m, ns, t in
                "\(t(g(m, ns, 1))) (\(g(m, ns, 2)))"
            },
            rule("^(.+?)（([0-9,/]+)）$") { m, ns, t in
                "\(t(g(m, ns, 1))) (\(g(m, ns, 2)))"
            },
            rule("^入站\\s*([0-9.]+\\s*GB)$") { m, ns, _ in "In \(g(m, ns, 1))" },
            rule("^出站\\s*([0-9.]+\\s*GB)$") { m, ns, _ in "Out \(g(m, ns, 1))" },
            rule("^合计\\s*([0-9.]+\\s*GB)$") { m, ns, _ in "Total \(g(m, ns, 1))" },
            rule("^日均\\s*([0-9.]+\\s*GB)$") { m, ns, _ in "Avg \(g(m, ns, 1))/d" },
            rule("^当前\\s*([0-9.]+ms)$") { m, ns, _ in "Now \(g(m, ns, 1))" },
            rule("^波动\\s*(±[0-9.]+ms)$") { m, ns, _ in "Jitter \(g(m, ns, 1))" }
        ]
    }()
}

@inline(__always)
func L(_ zh: String) -> String {
    AppI18n.shared.translate(zh)
}

@inline(__always)
func L<S: StringProtocol>(_ zh: S) -> String {
    AppI18n.shared.translate(String(zh))
}

@inline(__always)
func L(_ zh: String, en: String) -> String {
    let english = AppI18n.shared.isEnglish
    return english ? en : zh
}
