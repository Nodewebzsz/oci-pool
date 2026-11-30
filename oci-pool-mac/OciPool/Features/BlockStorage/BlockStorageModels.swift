import Foundation

/// 块存储页面 4 个核心页签
enum BlockStorageTab: String, CaseIterable, Identifiable {
    case blockVolumes
    case bootVolumes
    case bootBackups
    case volumeBackups

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blockVolumes: return "独立数据盘"
        case .bootVolumes: return "引导卷"
        case .bootBackups: return "引导卷快照"
        case .volumeBackups: return "数据盘备份"
        }
    }
}

struct BlockStorageSummary: Equatable {
    var blockVolumeCount: Int = 0
    var attachedBlockVolumeCount: Int = 0
    var blockVolumeTotalGb: Int64 = 0
    var bootVolumeCount: Int = 0
    var unattachedBootVolumeCount: Int = 0
    var bootVolumeTotalGb: Int64 = 0
    var totalStorageGb: Int64 = 0
    var freeStorageLimitGb: Int = 200
    var bootBackupCount: Int = 0
    var volumeBackupCount: Int = 0
    var totalBackupCount: Int = 0
    var freeBackupLimit: Int = 5
    var totalBackupUniqueGb: Int64 = 0

    var storagePercent: Double {
        min(100.0, (Double(totalStorageGb) / Double(max(freeStorageLimitGb, 1))) * 100.0)
    }

    var backupPercent: Double {
        min(100.0, (Double(totalBackupCount) / Double(max(freeBackupLimit, 1))) * 100.0)
    }
}

struct BlockStorageRegionOption: Identifiable, Equatable {
    var id: String { regionName }
    var regionName: String
    var regionLabel: String
    var isHomeRegion: Bool
}

struct BlockStorageInstanceOption: Identifiable, Equatable {
    var id: String
    var displayName: String
    var availabilityDomain: String
    var compartmentId: String
    var lifecycleState: String
    var shape: String
}

struct BlockVolumeItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var compartmentId: String
    var availabilityDomain: String
    var sizeInGBs: Int64
    var vpusPerGB: Int64
    var vpusLabel: String
    var lifecycleState: String
    var timeCreated: String
    var attached: Bool
    var attachmentId: String
    var attachedInstanceId: String
    var attachedInstanceName: String
    var device: String
    var isReadOnly: Bool
}

struct BootVolumeItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var compartmentId: String
    var availabilityDomain: String
    var sizeInGBs: Int64
    var vpusPerGB: Int64
    var vpusLabel: String
    var lifecycleState: String
    var timeCreated: String
    var attached: Bool
    var attachmentId: String
    var attachedInstanceId: String
    var attachedInstanceName: String
}

struct BlockBackupItem: Identifiable, Equatable {
    var id: String
    var displayName: String
    var sourceVolumeId: String
    var sourceVolumeName: String
    var sizeInGBs: Int64
    var uniqueSizeInGBs: Int64
    var type: String
    var sourceType: String
    var lifecycleState: String
    var timeCreated: String
    var isBoot: Bool
}

struct BlockStorageOverview: Equatable {
    var tenantId: Int64
    var tenantName: String
    var region: String
    var regionLabel: String
    var rootCompartmentId: String
    var canManage: Bool
    var canDeleteBootVolume: Bool
    var availabilityDomains: [String]
    var subscribedRegions: [BlockStorageRegionOption]
    var instances: [BlockStorageInstanceOption]
    var blockVolumes: [BlockVolumeItem]
    var bootVolumes: [BootVolumeItem]
    var bootVolumeBackups: [BlockBackupItem]
    var volumeBackups: [BlockBackupItem]
    var summary: BlockStorageSummary
}

enum BlockStorageSheet: Identifiable {
    case createVolume
    case editVolume(isBoot: Bool)
    case attachVolume
    case createBackup(isBoot: Bool)
    case copyBackup(isBoot: Bool)

    var id: String {
        switch self {
        case .createVolume: return "createVolume"
        case .editVolume(let b): return "editVolume-\(b)"
        case .attachVolume: return "attachVolume"
        case .createBackup(let b): return "createBackup-\(b)"
        case .copyBackup(let b): return "copyBackup-\(b)"
        }
    }
}
