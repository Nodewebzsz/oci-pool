import Foundation

/// 30 天免登会话记录（对齐 Mac 端 `RememberedSessionStore`）
struct RememberedSessionRecord: Codable, Equatable, Sendable {
    let token: String
    let username: String
    let expiresAt: Date
    let savedAt: Date

    var isExpired: Bool { expiresAt <= Date() }
}

/// 远程服务端地址与历史书签管理（对齐 Mac 端远程接入方式：URL 规范化、多远程端点切换、30 天免登恢复）
final class RemoteServerStore {
    static let shared = RemoteServerStore()

    private let defaults: UserDefaults
    private let sessionKeychain = RememberedSessionKeychain()
    private let activeURLKey = "oci_server_url"
    private let savedServersKey = "oci_saved_remote_servers"
    private let rememberedMapKey = "oci_remembered_sessions_v1"

    static let rememberMeDurationSeconds: TimeInterval = 30 * 24 * 60 * 60

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        migrateLegacySessions()
    }

    /// 规范化远程地址：去除空白与末尾斜杠；无协议头时对本地/内网 IP 默认 `http://`，域名默认 `https://`
    static func normalizeURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        if !s.contains("://") {
            let lower = s.lowercased()
            let isLocalOrIP = lower.hasPrefix("localhost")
                || lower.hasPrefix("127.")
                || lower.hasPrefix("192.168.")
                || lower.hasPrefix("10.")
                || lower.hasPrefix("172.")
                || lower.hasPrefix("[::1]")
            s = (isLocalOrIP ? "http://" : "https://") + s
        }
        while s.hasSuffix("/") {
            s.removeLast()
        }
        return s
    }

    var activeServerURL: String {
        get {
            let stored = defaults.string(forKey: activeURLKey) ?? ""
            let norm = Self.normalizeURL(stored)
            return norm.isEmpty ? DemoDataCatalog.defaultServerURL : norm
        }
        set {
            let norm = Self.normalizeURL(newValue)
            defaults.set(norm, forKey: activeURLKey)
            if !norm.isEmpty {
                addSavedServer(norm)
            }
        }
    }

    var savedServers: [String] {
        let list = defaults.stringArray(forKey: savedServersKey) ?? []
        var ordered: [String] = []
        for item in list {
            let n = Self.normalizeURL(item)
            if !n.isEmpty && !ordered.contains(n) {
                ordered.append(n)
            }
        }
        if !ordered.contains(activeServerURL) && !activeServerURL.isEmpty {
            ordered.insert(activeServerURL, at: 0)
        }
        return ordered
    }

    func addSavedServer(_ raw: String) {
        let norm = Self.normalizeURL(raw)
        guard !norm.isEmpty else { return }
        var list = defaults.stringArray(forKey: savedServersKey) ?? []
        list.removeAll { Self.normalizeURL($0) == norm }
        list.insert(norm, at: 0)
        if list.count > 10 {
            list = Array(list.prefix(10))
        }
        defaults.set(list, forKey: savedServersKey)
    }

    func removeSavedServer(_ raw: String) {
        let norm = Self.normalizeURL(raw)
        var list = defaults.stringArray(forKey: savedServersKey) ?? []
        list.removeAll { Self.normalizeURL($0) == norm }
        defaults.set(list, forKey: savedServersKey)
        removeRememberedSession(for: norm)
    }

    // MARK: - 30 天免登会话持久化（按服务端 URL 隔离存储）

    func loadRememberedSession(for serverURL: String) -> RememberedSessionRecord? {
        let key = Self.normalizeURL(serverURL)
        guard !key.isEmpty,
              let data = sessionKeychain.load(for: key),
              let record = try? JSONDecoder().decode(RememberedSessionRecord.self, from: data) else { return nil }
        if record.isExpired {
            removeRememberedSession(for: key)
            return nil
        }
        return record
    }

    func saveRememberedSession(_ record: RememberedSessionRecord, for serverURL: String) {
        let key = Self.normalizeURL(serverURL)
        guard !key.isEmpty else { return }
        guard let data = try? JSONEncoder().encode(record) else { return }
        sessionKeychain.save(data, for: key)
    }

    func removeRememberedSession(for serverURL: String) {
        let key = Self.normalizeURL(serverURL)
        guard !key.isEmpty else { return }
        sessionKeychain.remove(for: key)
        // 若先前设备锁定导致迁移未完成，也删除旧记录，避免退出后被再次恢复。
        var legacy = loadAllRemembered()
        legacy.removeValue(forKey: key)
        persistLegacySessions(legacy)
    }

    private func loadAllRemembered() -> [String: RememberedSessionRecord] {
        guard let data = defaults.data(forKey: rememberedMapKey),
              let map = try? JSONDecoder().decode([String: RememberedSessionRecord].self, from: data) else {
            return [:]
        }
        return map
    }

    private func persistLegacySessions(_ map: [String: RememberedSessionRecord]) {
        if map.isEmpty {
            defaults.removeObject(forKey: rememberedMapKey)
        } else if let data = try? JSONEncoder().encode(map) {
            defaults.set(data, forKey: rememberedMapKey)
        }
    }

    private func migrateLegacySessions() {
        var remaining = loadAllRemembered()
        for (serverURL, record) in remaining {
            let key = Self.normalizeURL(serverURL)
            guard !key.isEmpty, !record.isExpired else {
                remaining.removeValue(forKey: serverURL)
                continue
            }
            // 已有 Keychain 会话可能比旧偏好新，不用旧令牌覆盖它。
            if sessionKeychain.load(for: key) != nil {
                remaining.removeValue(forKey: serverURL)
            } else if let data = try? JSONEncoder().encode(record), sessionKeychain.save(data, for: key) {
                remaining.removeValue(forKey: serverURL)
            }
        }
        // 仅在安全写入成功后移除旧值；Keychain 暂不可用时保留原记录供下次迁移。
        persistLegacySessions(remaining)
    }
}
