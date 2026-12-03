import Foundation
import Combine
import AppKit

/// Header chrome APIs: userInfo, messages, version, asset analysis.
@MainActor
final class HeaderViewModel: ObservableObject {
    @Published private(set) var unreadCount: Int = 0
    @Published private(set) var messagePage = SysMessagePage()
    @Published private(set) var messagesLoading = false
    @Published private(set) var messagesMutating = false
    @Published var selectedMessageIds: Set<String> = []
    @Published private(set) var version = VersionCheckInfo()
    @Published private(set) var levelBadgeTitle: String = "Lvl.1"
    @Published private(set) var levelBadgeLevel: Int = 1
    @Published var locale: AppLocale = .zhCN
    @Published var showMessages = false
    /// 独立站内消息中心弹窗（分页历史 + 单条详情，避免与顶栏下拉关闭逻辑互斥）
    @Published var showMessageCenterSheet = false
    @Published var showEngineStatus = false
    @Published private(set) var engineStatus = EngineStatusInfo()
    @Published private(set) var engineLoading = false
    @Published private(set) var engineMutating = false
    @Published private(set) var engineError: String?
    @Published var showAsset = false
    @Published var showAbout = false
    @Published var showUpdateProgress = false
    @Published var updatePhase: VersionUpdatePhase = .idle
    @Published var selectedMessage: SysMessageItem?
    @Published var messageDetail: SysMessageItem?
    @Published var asset: AssetAnalysis?
    @Published var assetLoading = false
    @Published var assetError: String?

    private let session: AppSession
    private var pollTimer: Timer?
    private var localeCancellable: AnyCancellable?

    init(session: AppSession = .shared) {
        self.session = session
        self.locale = AppI18n.shared.locale
        self.localeCancellable = AppI18n.shared.$locale
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newLoc in
                if self?.locale != newLoc {
                    self?.locale = newLoc
                }
            }
    }

    func start() {
        Task {
            await refreshUserInfo()
            await refreshUnread()
            await refreshEngineStatus()
            await checkVersion()
        }
        stopPoll()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                await self.refreshUnread()
                await self.refreshEngineStatus()
                await self.checkVersion()
            }
        }
        if let pollTimer = pollTimer {
            RunLoop.main.add(pollTimer, forMode: .common)
        }
    }

    func stop() {
        stopPoll()
    }

    func setLocale(_ loc: AppLocale) {
        locale = loc
        AppI18n.shared.setLocale(loc)
    }

    /// Web parity: topbar language button is a one-click zh ↔ en toggle (not a dropdown).
    func toggleLocale() {
        setLocale(locale == .enUS ? .zhCN : .enUS)
    }

    // MARK: - User

    func refreshUserInfo() async {
        do {
            let url = try APIClient.shared.makeURL(session.serverURL, path: "/api/userInfo")
            let raw = try await APIClient.shared.getJSON(url)
            if let env = try? JSONDecoder().decode(APIEnvelope<[String: String]>.self, from: raw),
               env.success, let name = env.data?["username"], !name.isEmpty {
                session.applyRemoteUsername(name)
            } else if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
                      let data = obj["data"] as? [String: Any],
                      let name = data["username"] as? String {
                session.applyRemoteUsername(name)
            }
        } catch {
            // keep local username
        }
    }

    // MARK: - Messages

    func refreshUnread() async {
        do {
            let url = try APIClient.shared.makeURL(session.serverURL, path: "/sysMessage/countUnread")
            let raw = try await APIClient.shared.postJSON(url, body: [:])
            if let env = try? JSONDecoder().decode(APIEnvelope<Int>.self, from: raw), env.success {
                unreadCount = env.data ?? 0
            } else if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
                      let success = obj["success"] as? Bool, success {
                if let n = obj["data"] as? Int {
                    unreadCount = n
                } else if let n = obj["data"] as? Int64 {
                    unreadCount = Int(n)
                } else if let n = obj["data"] as? NSNumber {
                    unreadCount = n.intValue
                }
            }
        } catch {
            // ignore poll errors
        }
    }

    func openMessages() {
        messageDetail = nil
        selectedMessage = nil
        selectedMessageIds.removeAll()
        showMessages = true
        Task {
            await loadMessages(page: 1)
            await refreshUnread()
        }
    }

    func openMessageCenterHistory() {
        messageDetail = nil
        selectedMessage = nil
        showMessageCenterSheet = true
        Task {
            await loadMessages(page: 1)
            await refreshUnread()
        }
    }

    func openMessageCenterDetail(_ item: SysMessageItem) {
        selectedMessage = item
        messageDetail = item
        showMessageCenterSheet = true
        Task {
            await openMessageDetail(item)
        }
    }

    func openEngineControl() {
        showEngineStatus = true
        Task {
            await refreshEngineStatus()
        }
    }

    func refreshEngineStatus() async {
        engineLoading = true
        engineError = nil
        defer { engineLoading = false }
        do {
            let url = try APIClient.shared.makeURL(session.serverURL, path: "/boot/engine/status")
            let raw = try await APIClient.shared.getJSON(url)
            guard let root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
                throw APIError.serverMessage("解析抢机引擎状态失败")
            }
            if let success = root["success"] as? Bool, !success {
                throw APIError.serverMessage((root["message"] as? String) ?? "获取抢机引擎状态失败")
            }
            let d = (root["data"] as? [String: Any]) ?? root
            var info = EngineStatusInfo(loaded: true)
            if let running = d["running"] as? Bool {
                info.running = running
            } else if let n = d["running"] as? NSNumber {
                info.running = n.boolValue
            }
            info.totalTasks = intValue(d["totalTasks"])
            info.runningTasks = intValue(d["runningTasks"])
            info.activeKeyCount = intValue(d["activeKeyCount"])
            info.batchSize = intValue(d["batchSize"])
            if let p = d["parentPool"] as? [String: Any] {
                info.parentPool = EnginePoolSnapshot(
                    activeThreads: intValue(p["activeThreads"]),
                    queueSize: intValue(p["queueSize"]),
                    poolSize: intValue(p["poolSize"])
                )
            }
            if let o = d["ociApiPool"] as? [String: Any] {
                info.ociApiPool = EnginePoolSnapshot(
                    activeThreads: intValue(o["activeThreads"]),
                    queueSize: intValue(o["queueSize"]),
                    poolSize: intValue(o["poolSize"])
                )
            }
            engineStatus = info
        } catch {
            engineError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    func toggleEngineRunning(pause: Bool) async {
        guard !engineMutating else { return }
        engineMutating = true
        defer { engineMutating = false }
        do {
            let path = pause ? "/boot/engine/pause" : "/boot/engine/resume"
            let url = try APIClient.shared.makeURL(session.serverURL, path: path)
            let raw = try await APIClient.shared.postJSON(url, body: [:])
            if let root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
               let success = root["success"] as? Bool, !success {
                throw APIError.serverMessage((root["message"] as? String) ?? (pause ? "暂停抢机引擎失败" : "恢复抢机引擎失败"))
            }
            ToastCenter.shared.success(pause ? "抢机引擎已暂停" : "抢机引擎已恢复运行")
            await refreshEngineStatus()
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func intValue(_ any: Any?) -> Int {
        if let i = any as? Int { return i }
        if let n = any as? NSNumber { return n.intValue }
        if let s = any as? String, let i = Int(s) { return i }
        return 0
    }

    func closeMessages() {
        showMessages = false
        selectedMessageIds.removeAll()
    }

    func toggleMessages() {
        if showMessages {
            closeMessages()
        } else {
            openMessages()
        }
    }

    /// 详情 → 列表
    func backToMessageList() {
        messageDetail = nil
        selectedMessage = nil
    }

    func loadMessages(page: Int) async {
        messagesLoading = true
        defer { messagesLoading = false }
        do {
            let url = try APIClient.shared.makeURL(session.serverURL, path: "/sysMessage/list")
            let raw = try await APIClient.shared.postJSON(url, body: [
                "pageNum": page,
                "pageSize": 30
            ])
            let parsed = parseMessagePage(raw, pageNum: page)
            messagePage = parsed
            let validIds = Set(parsed.content.map(\.id))
            selectedMessageIds = selectedMessageIds.intersection(validIds)
        } catch {
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    func toggleMessageSelection(_ item: SysMessageItem) {
        if selectedMessageIds.contains(item.id) {
            selectedMessageIds.remove(item.id)
        } else {
            selectedMessageIds.insert(item.id)
        }
    }

    func toggleSelectAllMessages(in items: [SysMessageItem]) {
        let visibleIds = Set(items.map(\.id))
        guard !visibleIds.isEmpty else { return }
        if visibleIds.isSubset(of: selectedMessageIds) {
            selectedMessageIds.subtract(visibleIds)
        } else {
            selectedMessageIds.formUnion(visibleIds)
        }
    }

    func deleteSelectedMessages() async {
        let selectedItems = messagePage.content.filter { selectedMessageIds.contains($0.id) }
        guard !selectedItems.isEmpty else {
            ToastCenter.shared.error("请先勾选要删除的通知")
            return
        }
        messagesMutating = true
        defer { messagesMutating = false }
        do {
            let numericIds = selectedItems.compactMap(\.numericId)
            if !numericIds.isEmpty {
                let url = try APIClient.shared.makeURL(session.serverURL, path: "/sysMessage/delBatch")
                let raw = try await APIClient.shared.postJSON(url, body: ["ids": numericIds])
                if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
                   let success = obj["success"] as? Bool, !success {
                    throw APIError.serverMessage((obj["message"] as? String) ?? "批量删除消息失败")
                }
            }
            let fallbackItems = selectedItems.filter { $0.numericId == nil }
            for item in fallbackItems {
                let url = try APIClient.shared.makeURL(session.serverURL, path: "/sysMessage/del")
                _ = try await APIClient.shared.postJSON(url, body: ["businessId": item.businessId])
            }
            selectedMessageIds.removeAll()
            ToastCenter.shared.success("已删除 \(selectedItems.count) 条通知")
            await loadMessages(page: 1)
            await refreshUnread()
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func clearAllMessages() async {
        guard !messagePage.content.isEmpty || unreadCount > 0 else { return }
        let confirmed = AppAlert.confirm(
            title: "清空全部通知",
            message: "确认清空所有系统通知消息吗？此操作不可撤销。",
            confirmTitle: "确认清空",
            style: .critical
        )
        guard confirmed else { return }
        messagesMutating = true
        defer { messagesMutating = false }
        do {
            let url = try APIClient.shared.makeURL(session.serverURL, path: "/sysMessage/clear")
            let raw = try await APIClient.shared.postJSON(url, body: [:])
            if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
               let success = obj["success"] as? Bool, !success {
                throw APIError.serverMessage((obj["message"] as? String) ?? "清空通知失败")
            }
            selectedMessageIds.removeAll()
            unreadCount = 0
            ToastCenter.shared.success("已清空全部系统通知")
            await loadMessages(page: 1)
            await refreshUnread()
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func markAllRead() async {
        await LoadingHUD.shared.during {
            do {
                let url = try APIClient.shared.makeURL(session.serverURL, path: "/sysMessage/read")
                _ = try await APIClient.shared.postJSON(url, body: [:])
                unreadCount = 0
                await loadMessages(page: messagePage.pageNum)
                await refreshUnread()
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func deleteMessage(_ id: String) async {
        do {
            let url = try APIClient.shared.makeURL(session.serverURL, path: "/sysMessage/del")
            _ = try await APIClient.shared.postJSON(url, body: ["businessId": id])
            await loadMessages(page: messagePage.pageNum)
            await refreshUnread()
        } catch {
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    func openMessageDetail(_ item: SysMessageItem) async {
        selectedMessage = item
        do {
            let url = try APIClient.shared.makeURL(session.serverURL, path: "/sysMessage/get")
            let raw = try await APIClient.shared.postJSON(url, body: ["businessId": item.businessId])
            if let detail = parseSingleMessage(raw) {
                messageDetail = detail
            } else {
                messageDetail = item
            }
            await refreshUnread()
            await loadMessages(page: messagePage.pageNum)
        } catch {
            messageDetail = item
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    // MARK: - Version（Mac 客户端 DMG，不走服务端 jar 自更新）

    /// Bundle short version, e.g. `1.0.0` / `5.7.89`
    static var appMarketingVersion: String {
        let raw = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? "1.0.0" : raw
    }

    func checkVersion() async {
        let fallbackCurrent = Self.appMarketingVersion
        // 1. 优先调用内嵌/连接后端的 /api/version/check (与 Web 端 100% 对齐，具备服务端缓存，不消耗 GitHub 限流)
        if let url = try? APIClient.shared.makeURL(session.serverURL, path: "/api/version/check") {
            if let data = try? await APIClient.shared.getJSON(url),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let cur = (obj["currentVersion"] as? String) ?? ""
                let lat = (obj["latestVersion"] as? String) ?? ""
                let need = (obj["needUpdate"] as? Bool) ?? false
                if !cur.isEmpty || !lat.isEmpty {
                    version = VersionCheckInfo(
                        needUpdate: need,
                        latestVersion: lat,
                        currentVersion: cur.isEmpty ? fallbackCurrent : cur,
                        dmgURL: "https://github.com/Nodewebzsz/oci-pool/releases",
                        dmgFileName: "OciPool.dmg"
                    )
                    return
                }
            }
        }

        // 2. 服务端未就绪时，回退调用 GitHub Release API
        let current = version.currentVersion.isEmpty ? fallbackCurrent : version.currentVersion
        do {
            guard let release = try await fetchLatestMacDMGRelease() else {
                version = VersionCheckInfo(
                    needUpdate: false,
                    latestVersion: current,
                    currentVersion: current
                )
                return
            }
            let need = Self.compareVersion(current, release.tag) < 0
            version = VersionCheckInfo(
                needUpdate: need,
                latestVersion: release.tag,
                currentVersion: current,
                dmgURL: release.dmgURL.absoluteString,
                dmgFileName: release.dmgName
            )
        } catch {
            // Keep last known / silent — network optional for offline use
            if version.currentVersion.isEmpty {
                version = VersionCheckInfo(
                    needUpdate: false,
                    latestVersion: "",
                    currentVersion: current
                )
            }
        }
    }

    /// Confirm → download DMG to Downloads → open in Finder.
    func requestUpdate() {
        showAbout = false
        guard version.needUpdate, !updatePhase.isActive else { return }
        let target = version.latestDisplay.isEmpty ? "新版本" : version.latestDisplay
        guard AppAlert.confirm(
            title: "发现 Mac 新版本",
            message: "将下载 OCI-POOL \(target) 的 macOS 安装包（DMG）到「下载」文件夹并自动打开。\n请拖入「应用程序」后重新启动。\n\n只会更新 Mac 客户端，不会升级 Web / 远程服务端。",
            confirmTitle: "下载安装包",
            cancelTitle: "稍后"
        ) else { return }

        Task { await self.executeDMGUpdate() }
    }

    func dismissUpdateProgress() {
        switch updatePhase {
        case .failed, .completed:
            updatePhase = .idle
            showUpdateProgress = false
        default:
            break
        }
    }

    func executeDMGUpdate() async {
        guard version.needUpdate else { return }
        guard let remote = URL(string: version.dmgURL), !version.dmgURL.isEmpty else {
            updatePhase = .failed("未找到 Mac 安装包（DMG）。请到 GitHub Releases 手动下载：\nhttps://github.com/Nodewebzsz/oci-pool/releases")
            showUpdateProgress = true
            return
        }

        showUpdateProgress = true
        updatePhase = .downloading(0)
        do {
            let bridge = VersionDownloadProgressBridge()
            bridge.onProgress = { [weak self] p in
                self?.updatePhase = .downloading(p)
            }
            let localURL = try await downloadDMG(from: remote, suggestedName: version.dmgFileName) { p in
                bridge.report(p)
            }
            updatePhase = .opening
            NSWorkspace.shared.open(localURL)
            version.needUpdate = false
            updatePhase = .completed(localURL.path)
        } catch {
            updatePhase = .failed(error.localizedDescription)
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    // MARK: GitHub Release helpers

    private struct MacDMGRelease {
        let tag: String
        let dmgURL: URL
        let dmgName: String
    }

    /// Prefer latest release that ships a `.dmg` (scan recent pages).
    private func fetchLatestMacDMGRelease() async throws -> MacDMGRelease? {
        guard let api = URL(string: "https://api.github.com/repos/Nodewebzsz/oci-pool/releases?per_page=20") else {
            throw APIError.invalidURL
        }
        var req = URLRequest(url: api)
        req.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        req.setValue("oci-pool-mac", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.compatData(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError.serverMessage("无法获取 GitHub 版本信息")
        }
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw APIError.serverMessage("GitHub Release 数据无效")
        }
        for rel in list {
            if (rel["draft"] as? Bool) == true { continue }
            if (rel["prerelease"] as? Bool) == true { continue }
            let tag = (rel["tag_name"] as? String) ?? ""
            guard !tag.isEmpty else { continue }
            guard let assets = rel["assets"] as? [[String: Any]] else { continue }
            if let dmg = Self.pickDMGAsset(assets, tag: tag) {
                return MacDMGRelease(tag: tag, dmgURL: dmg.url, dmgName: dmg.name)
            }
        }
        return nil
    }

    /// Prefer `OciPool-{ver}.dmg` > name containing mac/OciPool > first `*.dmg`.
    private static func pickDMGAsset(_ assets: [[String: Any]], tag: String) -> (url: URL, name: String)? {
        let ver = normalizeVersion(tag)
        let exact = "ocipool-\(ver).dmg"
        var versioned: (URL, String)?
        var named: (URL, String)?
        var fallback: (URL, String)?
        for a in assets {
            let name = (a["name"] as? String) ?? ""
            let lower = name.lowercased()
            guard lower.hasSuffix(".dmg") else { continue }
            guard let s = a["browser_download_url"] as? String, let u = URL(string: s) else { continue }
            if lower == exact {
                return (u, name)
            }
            if lower.hasPrefix("ocipool-") && lower.contains(ver) {
                if versioned == nil { versioned = (u, name) }
                continue
            }
            if lower.contains("mac") || lower.contains("ocipool") || lower.contains("oci-start") {
                if named == nil { named = (u, name) }
                continue
            }
            if fallback == nil { fallback = (u, name) }
        }
        if let versioned = versioned { return versioned }
        if let named = named { return named }
        return fallback
    }

    private func downloadDMG(
        from remote: URL,
        suggestedName: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let safeName: String = {
            let n = suggestedName.trimmingCharacters(in: .whitespacesAndNewlines)
            if n.lowercased().hasSuffix(".dmg") { return n }
            let ver = version.latestDisplay.replacingOccurrences(of: "/", with: "-")
            return "OciPool-\(ver).dmg"
        }()
        let dest = downloads.appendingPathComponent(safeName)
        // Avoid overwrite race: if exists, append short id
        let finalDest: URL
        if FileManager.default.fileExists(atPath: dest.path) {
            let base = dest.deletingPathExtension().lastPathComponent
            finalDest = downloads.appendingPathComponent("\(base)-\(Int(Date().timeIntervalSince1970)).dmg")
        } else {
            finalDest = dest
        }

        var req = URLRequest(url: remote)
        req.setValue("oci-pool-mac", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 600
        try await URLSession.shared.compatDownload(for: req, to: finalDest, progress: progress)
        return finalDest
    }

    /// Same numeric compare as server `AppVersion` (v-1.0.0 vs 1.0.1).
    static func compareVersion(_ left: String, _ right: String) -> Int {
        let l = normalizeVersion(left).split(separator: ".").map { parseVersionPart(String($0)) }
        let r = normalizeVersion(right).split(separator: ".").map { parseVersionPart(String($0)) }
        let n = max(l.count, r.count)
        for i in 0..<n {
            let lv = i < l.count ? l[i] : 0
            let rv = i < r.count ? r[i] : 0
            if lv != rv { return lv < rv ? -1 : 1 }
        }
        return 0
    }

    private static func normalizeVersion(_ version: String) -> String {
        let s = VersionCheckInfo.display(version)
        return s.isEmpty ? "0" : s
    }

    private static func parseVersionPart(_ part: String) -> Int {
        var digits = ""
        for ch in part {
            if ch.isNumber { digits.append(ch) } else { break }
        }
        return Int(digits) ?? 0
    }

    // MARK: - Asset

    func openAssetAnalysis() {
        showAsset = true
        asset = nil
        assetError = nil
        Task { await loadAsset() }
    }

    func loadAsset() async {
        assetLoading = true
        assetError = nil
        defer { assetLoading = false }
        do {
            let url = try APIClient.shared.makeURL(
                session.serverURL,
                path: "/tenants/asset/analysis",
                query: ["cloudType": "\(session.cloudProvider)"]
            )
            let raw = try await APIClient.shared.getJSON(url)
            if let envSuccess = (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]),
               let success = envSuccess["success"] as? Bool {
                if success, let data = envSuccess["data"] as? [String: Any] {
                    asset = parseAsset(data)
                    if let a = asset {
                        levelBadgeLevel = a.computedLevel
                        let cfg = AssetAnalysis.levelConfig(a.computedLevel)
                        levelBadgeTitle = a.levelTitle.isEmpty ? cfg.name : a.levelTitle
                    }
                } else {
                    assetError = (envSuccess["message"] as? String) ?? "加载失败"
                }
            }
        } catch {
            assetError = error.localizedDescription
        }
    }

    // MARK: - Parse helpers

    private func parseMessagePage(_ raw: Data, pageNum: Int) -> SysMessagePage {
        guard let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let success = obj["success"] as? Bool, success,
              let data = obj["data"] as? [String: Any] else {
            return SysMessagePage(pageNum: pageNum)
        }
        let contentArr = data["content"] as? [[String: Any]] ?? []
        let items = contentArr.compactMap { parseMessageDict($0) }
        let totalPages = (data["totalPages"] as? Int)
            ?? (data["totalPages"] as? Int64).map { Int($0) }
            ?? 0
        let totalElements = (data["totalElements"] as? Int)
            ?? (data["totalElements"] as? Int64).map { Int($0) }
            ?? items.count
        return SysMessagePage(
            content: items,
            totalPages: max(totalPages, 1),
            totalElements: totalElements,
            pageNum: pageNum
        )
    }

    private func parseSingleMessage(_ raw: Data) -> SysMessageItem? {
        guard let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let success = obj["success"] as? Bool, success,
              let data = obj["data"] as? [String: Any] else { return nil }
        return parseMessageDict(data)
    }

    private func parseMessageDict(_ d: [String: Any]) -> SysMessageItem? {
        let bid = (d["businessId"] as? String) ?? ""
        guard !bid.isEmpty else { return nil }
        let numId: Int64?
        if let v = d["id"] as? Int64 {
            numId = v
        } else if let v = d["id"] as? Int {
            numId = Int64(v)
        } else if let v = d["id"] as? NSNumber {
            numId = v.int64Value
        } else if let s = d["id"] as? String, let v = Int64(s) {
            numId = v
        } else {
            numId = nil
        }
        let typeVal: String
        if let s = d["messageType"] as? String {
            typeVal = s
        } else {
            typeVal = "SYSTEM"
        }
        var time = ""
        if let s = d["createTime"] as? String {
            time = s.replacingOccurrences(of: "T", with: " ")
        } else if let arr = d["createTime"] as? [Int], arr.count >= 6 {
            time = String(format: "%04d-%02d-%02d %02d:%02d:%02d", arr[0], arr[1], arr[2], arr[3], arr[4], arr[5])
        }
        let read: Int
        if let r = d["readStatus"] as? Int { read = r }
        else if let r = d["readStatus"] as? Int64 { read = Int(r) }
        else { read = 1 }
        return SysMessageItem(
            numericId: numId,
            businessId: bid,
            subject: (d["subject"] as? String) ?? "",
            content: (d["content"] as? String) ?? "",
            createTime: time,
            messageType: typeVal,
            readStatus: read
        )
    }

    private func parseAsset(_ d: [String: Any]) -> AssetAnalysis {
        var a = AssetAnalysis()
        if let n = d["totalCount"] as? Int { a.totalCount = n }
        else if let n = d["totalCount"] as? Int64 { a.totalCount = Int(n) }
        if let n = d["upgradeCount"] as? Int { a.upgradeCount = n }
        else if let n = d["upgradeCount"] as? Int64 { a.upgradeCount = Int(n) }
        if let n = d["freeCount"] as? Int { a.freeCount = n }
        else if let n = d["freeCount"] as? Int64 { a.freeCount = Int(n) }
        if let s = d["totalCost"] as? String { a.totalCost = s }
        else if let n = d["totalCost"] as? Double { a.totalCost = String(format: "%.2f", n) }
        else if let n = d["totalCost"] as? Int { a.totalCost = "\(n)" }
        if let n = d["level"] as? Int { a.level = n }
        a.levelTitle = (d["levelTitle"] as? String) ?? ""
        return a
    }

    private func stopPoll() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    deinit {
        pollTimer?.invalidate()
    }
}
