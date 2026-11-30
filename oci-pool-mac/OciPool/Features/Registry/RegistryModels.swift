import Foundation

/// 仓库可见性筛选项
enum RegistryVisibilityFilter: String, CaseIterable, Identifiable {
    case all
    case privateOnly
    case publicOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .privateOnly: return "私有"
        case .publicOnly: return "公开"
        }
    }
}

/// OCIR 容量与统计汇总
struct RegistrySummary: Equatable {
    var repositoryCount: Int = 0
    var publicCount: Int = 0
    var privateCount: Int = 0
    var imageCount: Int = 0
    var layerCount: Int = 0
    var layersSizeInBytes: Int64 = 0
    var billableSizeInGBs: Int64 = 0
    var freeLimitGBs: Int = 500

    var freeUsagePercent: Double {
        let limitBytes = Double(max(freeLimitGBs, 1)) * 1024 * 1024 * 1024
        guard layersSizeInBytes > 0, limitBytes > 0 else { return 0 }
        return min(100.0, (Double(layersSizeInBytes) / limitBytes) * 100.0)
    }
}

/// 单个容器镜像仓库
struct RegistryRepositoryItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var namespace: String
    var compartmentId: String
    var isPublic: Bool
    var isImmutable: Bool
    var imageCount: Int
    var layerCount: Int
    var layersSizeInBytes: Int64
    var billableSizeInGBs: Int64
    var lifecycleState: String
    var timeCreated: String
    var timeLastPushed: String
    var fullPath: String
}

/// 租户 OCIR 总览数据
struct RegistryOverview: Equatable {
    var tenancyId: String
    var region: String
    var regionKey: String
    var registryEndpoint: String
    var namespace: String
    var isRepositoryCreatedOnFirstPush: Bool
    var summary: RegistrySummary
    var repositories: [RegistryRepositoryItem]
}

/// 容器镜像条目
struct RegistryImageItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var version: String
    var digest: String
    var repositoryId: String
    var repositoryName: String
    var lifecycleState: String
    var timeCreated: String
    var pullReference: String

    var shortDigest: String {
        guard digest.count > 24 else { return digest.isEmpty ? "—" : digest }
        return String(digest.prefix(24)) + "…"
    }
}

/// 镜像层信息
struct RegistryImageLayer: Identifiable, Equatable {
    var id: String { "\(digest)-\(sizeInBytes)" }
    var digest: String
    var sizeInBytes: Int64
    var timeCreated: String
}

/// 镜像版本记录
struct RegistryImageVersion: Identifiable, Equatable {
    var id: String { "\(version)-\(timeCreated)" }
    var version: String
    var timeCreated: String
}

/// 镜像详情
struct RegistryImageDetail: Equatable {
    var id: String
    var displayName: String
    var version: String
    var digest: String
    var repositoryId: String
    var repositoryName: String
    var layersSizeInBytes: Int64
    var manifestSizeInBytes: Int64
    var pullCount: Int
    var lifecycleState: String
    var timeCreated: String
    var timeLastPulled: String
    var pullReference: String
    var layers: [RegistryImageLayer]
    var versions: [RegistryImageVersion]
}

/// OCIR 页面弹窗枚举
enum RegistrySheet: Identifiable {
    case createRepo
    case dockerGuide
    case imageDetail

    var id: String {
        switch self {
        case .createRepo: return "createRepo"
        case .dockerGuide: return "dockerGuide"
        case .imageDetail: return "imageDetail"
        }
    }
}

/// 字节数格式化辅助
enum RegistryFormat {
    static func bytes(_ value: Int64) -> String {
        if value < 0 { return "—" }
        if value == 0 { return "0 B" }
        let units = ["B", "KiB", "MiB", "GiB", "TiB"]
        var v = Double(value)
        var idx = 0
        while v >= 1024 && idx < units.count - 1 {
            v /= 1024
            idx += 1
        }
        return idx == 0 ? "\(Int(v)) B" : String(format: "%.1f %@", v, units[idx])
    }

    static func date(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "—" }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoSimple = ISO8601DateFormatter()
        let parsed = iso.date(from: trimmed) ?? isoSimple.date(from: trimmed)
        guard let date = parsed else { return trimmed }
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        return fmt.string(from: date)
    }
}
