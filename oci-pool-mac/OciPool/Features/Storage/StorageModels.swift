import Foundation

// MARK: - Sheets

enum StorageSheet: Identifiable, Equatable {
    case createBucket
    case bucketSettings
    case createPar
    case parCreatedResult
    case presigned(StorageObjectItem)
    case uploadProgress

    var id: String {
        switch self {
        case .createBucket: return "createBucket"
        case .bucketSettings: return "bucketSettings"
        case .createPar: return "createPar"
        case .parCreatedResult: return "parCreatedResult"
        case .presigned(let o): return "presign-\(o.name)"
        case .uploadProgress: return "upload"
        }
    }
}

enum StorageRightTab: String, CaseIterable, Identifiable {
    case objects
    case par

    var id: String { rawValue }
    var title: String { self == .objects ? "对象列表" : "预认证请求 (PAR)" }
}

// MARK: - Bucket Details & PAR

struct StorageBucketDetail: Equatable {
    var name: String = ""
    var namespace: String = ""
    var publicAccessType: String = "NoPublicAccess"
    var storageTier: String = "Standard"
    var versioning: String = "Disabled"
    var autoTiering: String = "Disabled"
    var approximateCount: Int64 = 0
    var approximateSize: Int64 = 0
    var freeLimitBytes: Int64 = 20 * 1024 * 1024 * 1024
    var objectEventsEnabled: Bool = false
    var isReadOnly: Bool = false

    var freeUsagePercent: Double {
        guard freeLimitBytes > 0, approximateSize > 0 else { return 0 }
        return min(100, (Double(approximateSize) / Double(freeLimitBytes)) * 100.0)
    }

    var sizeText: String { StorageJSON.formatSize(approximateSize) }
}

struct StorageParItem: Identifiable, Equatable {
    var id: String = ""
    var name: String = ""
    var objectName: String = ""
    var accessType: String = ""
    var bucketListingAction: String = "Deny"
    var timeCreated: String = ""
    var timeExpires: String = ""
    var expired: Bool = false

    var scopeText: String {
        objectName.isEmpty ? "整桶" : objectName
    }

    var expiresText: String {
        guard !timeExpires.isEmpty else { return "—" }
        if timeExpires.count >= 16 {
            return String(timeExpires.prefix(16)).replacingOccurrences(of: "T", with: " ")
        }
        return timeExpires.replacingOccurrences(of: "T", with: " ")
    }

    var isWriteAccess: Bool {
        accessType.localizedCaseInsensitiveContains("Write")
    }
}

struct StorageParListResult {
    var items: [StorageParItem] = []
    var totalCount: Int = 0
    var activeCount: Int = 0
    var expiredCount: Int = 0
}

struct StorageParCreated: Equatable {
    var id: String = ""
    var name: String = ""
    var fullUrl: String = ""
    var accessType: String = ""
    var timeExpires: String = ""
}

enum StorageParAccessType: String, CaseIterable, Identifiable {
    case anyObjectRead = "AnyObjectRead"
    case anyObjectWrite = "AnyObjectWrite"
    case anyObjectReadWrite = "AnyObjectReadWrite"
    case objectRead = "ObjectRead"
    case objectWrite = "ObjectWrite"
    case objectReadWrite = "ObjectReadWrite"

    var id: String { rawValue }

    var isSingleObject: Bool {
        self == .objectRead || self == .objectWrite || self == .objectReadWrite
    }

    var title: String {
        switch self {
        case .anyObjectRead: return "AnyObjectRead（整桶任意对象只读）"
        case .anyObjectWrite: return "AnyObjectWrite（整桶任意对象只写）"
        case .anyObjectReadWrite: return "AnyObjectReadWrite（整桶任意对象读写）"
        case .objectRead: return "ObjectRead（单对象只读）"
        case .objectWrite: return "ObjectWrite（单对象只写）"
        case .objectReadWrite: return "ObjectReadWrite（单对象读写）"
        }
    }
}

enum StorageBucketVersioning: String, CaseIterable, Identifiable {
    case enabled = "Enabled"
    case suspended = "Suspended"

    var id: String { rawValue }
    var title: String { self == .enabled ? "Enabled（启用）" : "Suspended（暂停）" }
}

enum StorageBucketAutoTiering: String, CaseIterable, Identifiable {
    case disabled = "Disabled"
    case infrequentAccess = "InfrequentAccess"

    var id: String { rawValue }
    var title: String { self == .disabled ? "Disabled（关闭）" : "InfrequentAccess（自动低频分层）" }
}

enum StorageParListingAction: String, CaseIterable, Identifiable {
    case deny = "Deny"
    case listObjects = "ListObjects"

    var id: String { rawValue }
    var title: String { self == .deny ? "Deny（禁止列举，推荐）" : "ListObjects（允许列举对象）" }
}

// MARK: - Bucket

struct StorageBucketItem: Identifiable, Equatable {
    var name: String = ""
    var namespace: String = ""
    var timeCreated: String = ""
    var publicAccess: String = "NoPublicAccess"

    var id: String { "\(namespace)/\(name)" }

    var accessLabel: String {
        switch publicAccess {
        case "ObjectRead": return "公开读"
        case "ObjectReadWithoutList": return "公开读(无列表)"
        default: return "私有"
        }
    }

    var accessTone: StatusTone {
        publicAccess == "NoPublicAccess" || publicAccess.isEmpty ? .neutral : .info
    }

    var createdText: String {
        guard !timeCreated.isEmpty else { return "" }
        // ISO or "yyyy-MM-dd..."
        if timeCreated.count >= 16 {
            return String(timeCreated.prefix(16)).replacingOccurrences(of: "T", with: " ")
        }
        return timeCreated.replacingOccurrences(of: "T", with: " ")
    }
}

// MARK: - Object

struct StorageObjectItem: Identifiable, Equatable {
    var name: String = ""
    var size: Int64 = 0
    var timeModified: String = ""

    var id: String { name }

    var displayName: String {
        if let r = name.range(of: "/", options: .backwards) {
            return String(name[r.upperBound...])
        }
        return name
    }

    var sizeText: String {
        StorageJSON.formatSize(size)
    }

    var modifiedText: String {
        guard !timeModified.isEmpty else { return "—" }
        if timeModified.count >= 16 {
            return String(timeModified.prefix(16)).replacingOccurrences(of: "T", with: " ")
        }
        return timeModified.replacingOccurrences(of: "T", with: " ")
    }

    var isPreviewable: Bool {
        let lower = name.lowercased()
        let exts = [".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".pdf",
                    ".txt", ".log", ".md", ".json", ".xml", ".html", ".htm"]
        return exts.contains { lower.hasSuffix($0) }
    }
}

// MARK: - Upload task UI

struct StorageUploadTask: Identifiable, Equatable {
    var id: String = UUID().uuidString
    var fileName: String = ""
    var fileURL: URL?
    var totalBytes: Int64 = 0
    var percent: Int = 0
    var statusText: String = "等待中"
    var failed: Bool = false
    var done: Bool = false
}

// MARK: - Page results

struct StorageBucketPage {
    var items: [StorageBucketItem] = []
    var nextPage: String?
}

struct StorageObjectPage {
    var items: [StorageObjectItem] = []
    var nextStartWith: String?
}

// MARK: - Access options

enum StorageAccessType: String, CaseIterable, Identifiable {
    case noPublic = "NoPublicAccess"
    case objectRead = "ObjectRead"
    case objectReadNoList = "ObjectReadWithoutList"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .noPublic: return "私有（默认）"
        case .objectRead: return "公共读"
        case .objectReadNoList: return "公共读（无列表）"
        }
    }
}

// MARK: - JSON helpers

enum StorageJSON {
    static func obj(_ raw: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any]
    }

    static func string(_ any: Any?) -> String {
        guard let any = any else { return "" }
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        if any is NSNull { return "" }
        return "\(any)"
    }

    static func int64(_ any: Any?) -> Int64 {
        guard let any = any else { return 0 }
        if let n = any as? Int64 { return n }
        if let n = any as? Int { return Int64(n) }
        if let n = any as? Double { return Int64(n) }
        if let n = any as? NSNumber { return n.int64Value }
        if let s = any as? String, let v = Int64(s) { return v }
        return 0
    }

    static func envelopeData(_ raw: Data) throws -> Any? {
        guard let root = obj(raw) else {
            throw APIError.serverMessage("响应解析失败")
        }
        if let success = root["success"] as? Bool, !success {
            let msg = string(root["message"]).isEmpty ? "操作失败" : string(root["message"])
            throw APIError.serverMessage(msg)
        }
        if let code = root["code"] as? Int, code != 200, code != 0 {
            let msg = string(root["message"]).isEmpty ? "操作失败" : string(root["message"])
            throw APIError.serverMessage(msg)
        }
        return root["data"]
    }

    static func ensureSuccess(_ raw: Data, fallback: String = "操作失败") throws {
        guard let root = obj(raw) else { return }
        if let success = root["success"] as? Bool, !success {
            let msg = string(root["message"]).isEmpty ? fallback : string(root["message"])
            throw APIError.serverMessage(msg)
        }
        if let code = root["code"] as? Int, code != 200, code != 0 {
            let msg = string(root["message"]).isEmpty ? fallback : string(root["message"])
            throw APIError.serverMessage(msg)
        }
    }

    static func parseBucket(_ d: [String: Any]) -> StorageBucketItem {
        var b = StorageBucketItem()
        b.name = string(d["name"])
        b.namespace = string(d["namespace"])
        b.timeCreated = string(d["timeCreated"])
        b.publicAccess = string(d["publicAccess"])
        if b.publicAccess.isEmpty { b.publicAccess = "NoPublicAccess" }
        return b
    }

    static func parseObject(_ d: [String: Any]) -> StorageObjectItem {
        var o = StorageObjectItem()
        o.name = string(d["name"])
        o.size = int64(d["size"])
        o.timeModified = string(d["timeModified"])
        return o
    }

    static func parseBucketPage(_ raw: Data) throws -> StorageBucketPage {
        let data = try envelopeData(raw)
        guard let dict = data as? [String: Any] else {
            throw APIError.serverMessage("存储桶列表解析失败")
        }
        let arr = (dict["items"] as? [[String: Any]]) ?? []
        var page = StorageBucketPage()
        page.items = arr.map { parseBucket($0) }
        let next = string(dict["nextPage"])
        page.nextPage = next.isEmpty ? nil : next
        return page
    }

    static func parseObjectPage(_ raw: Data) throws -> StorageObjectPage {
        let data = try envelopeData(raw)
        guard let dict = data as? [String: Any] else {
            throw APIError.serverMessage("对象列表解析失败")
        }
        let arr = (dict["items"] as? [[String: Any]]) ?? []
        var page = StorageObjectPage()
        page.items = arr.map { parseObject($0) }
        let next = string(dict["nextStartWith"])
        page.nextStartWith = next.isEmpty ? nil : next
        return page
    }

    static func parseBucketDetail(_ raw: Data) throws -> StorageBucketDetail {
        let data = try envelopeData(raw)
        guard let d = data as? [String: Any] else {
            throw APIError.serverMessage("存储桶详情解析失败")
        }
        var out = StorageBucketDetail()
        out.name = string(d["name"])
        out.namespace = string(d["namespace"])
        out.publicAccessType = string(d["publicAccessType"])
        if out.publicAccessType.isEmpty { out.publicAccessType = "NoPublicAccess" }
        out.storageTier = string(d["storageTier"])
        if out.storageTier.isEmpty { out.storageTier = "Standard" }
        out.versioning = string(d["versioning"])
        if out.versioning.isEmpty { out.versioning = "Disabled" }
        out.autoTiering = string(d["autoTiering"])
        if out.autoTiering.isEmpty { out.autoTiering = "Disabled" }
        out.approximateCount = int64(d["approximateCount"])
        out.approximateSize = int64(d["approximateSize"])
        let limit = int64(d["freeLimitBytes"])
        if limit > 0 { out.freeLimitBytes = limit }
        out.objectEventsEnabled = (d["objectEventsEnabled"] as? Bool) ?? false
        out.isReadOnly = (d["isReadOnly"] as? Bool) ?? false
        return out
    }

    static func parseParList(_ raw: Data) throws -> StorageParListResult {
        let data = try envelopeData(raw)
        guard let d = data as? [String: Any] else {
            throw APIError.serverMessage("PAR 列表解析失败")
        }
        let arr = (d["items"] as? [[String: Any]]) ?? []
        var out = StorageParListResult()
        out.items = arr.map { row in
            var item = StorageParItem()
            item.id = string(row["id"])
            item.name = string(row["name"])
            item.objectName = string(row["objectName"])
            item.accessType = string(row["accessType"])
            item.bucketListingAction = string(row["bucketListingAction"])
            if item.bucketListingAction.isEmpty { item.bucketListingAction = "Deny" }
            item.timeCreated = string(row["timeCreated"])
            item.timeExpires = string(row["timeExpires"])
            item.expired = (row["expired"] as? Bool) ?? false
            return item
        }
        out.totalCount = Int(int64(d["totalCount"]))
        out.activeCount = Int(int64(d["activeCount"]))
        out.expiredCount = Int(int64(d["expiredCount"]))
        return out
    }

    static func parseParCreated(_ raw: Data) throws -> StorageParCreated {
        let data = try envelopeData(raw)
        guard let d = data as? [String: Any] else {
            throw APIError.serverMessage("PAR 创建响应解析失败")
        }
        var out = StorageParCreated()
        out.id = string(d["id"])
        out.name = string(d["name"])
        out.fullUrl = string(d["fullUrl"])
        if out.fullUrl.isEmpty { out.fullUrl = string(d["fullPath"]) }
        if out.fullUrl.isEmpty { out.fullUrl = string(d["accessUri"]) }
        out.accessType = string(d["accessType"])
        out.timeExpires = string(d["timeExpires"])
        return out
    }

    static func formatSize(_ bytes: Int64) -> String {
        if bytes < 0 { return "—" }
        if bytes == 0 { return "0 B" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var i = 0
        while value >= 1024 && i < units.count - 1 {
            value /= 1024
            i += 1
        }
        if i == 0 {
            return "\(Int(value)) \(units[i])"
        }
        return String(format: "%.1f %@", value, units[i])
    }
}
