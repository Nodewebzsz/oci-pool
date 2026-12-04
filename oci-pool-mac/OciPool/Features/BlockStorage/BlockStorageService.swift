import Foundation

/// OCI 块存储与快照网络服务，对接 `/api/oci/block-storage/*`
struct BlockStorageService {
    let baseURL: String
    private let client = APIClient.shared

    func listParentTenants() async throws -> [TenantRegionOption] {
        let url = try client.makeURL(baseURL, path: "/tenants/listParentTenants")
        let raw = try await client.getJSON(url)
        return (try? JSONDecoder().decode([TenantRegionOption].self, from: raw)) ?? []
    }

    func getOverview(tenantId: Int64, refresh: Bool = false) async throws -> BlockStorageOverview {
        var query = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/api/oci/block-storage/overview", query: query)
        let raw = try await client.getJSON(url)
        let d = try unwrapDict(raw, fallback: "查询块存储与快照总览失败")
        return parseOverview(d)
    }

    func createBlockVolume(
        tenantId: Int64,
        compartmentId: String?,
        availabilityDomain: String,
        displayName: String?,
        sizeInGBs: Int64,
        vpusPerGB: Int64,
        volumeBackupId: String?
    ) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/block-storage/volume/create")
        var body: [String: Any] = [
            "tenantId": tenantId,
            "availabilityDomain": availabilityDomain,
            "sizeInGBs": sizeInGBs,
            "vpusPerGB": vpusPerGB
        ]
        if let cid = compartmentId, !cid.isEmpty { body["compartmentId"] = cid }
        if let name = displayName, !name.isEmpty { body["displayName"] = name }
        if let bid = volumeBackupId, !bid.isEmpty { body["volumeBackupId"] = bid }
        let raw = try await client.postJSON(url, body: body)
        try ensureSuccess(raw, fallback: "创建数据盘失败")
    }

    func updateVolume(tenantId: Int64, volumeId: String, isBoot: Bool, displayName: String?, sizeInGBs: Int64, vpusPerGB: Int64) async throws {
        let path = isBoot ? "/api/oci/block-storage/boot-volume/update" : "/api/oci/block-storage/volume/update"
        let idKey = isBoot ? "bootVolumeId" : "volumeId"
        let url = try client.makeURL(baseURL, path: path)
        var body: [String: Any] = [
            "tenantId": tenantId,
            idKey: volumeId,
            "sizeInGBs": sizeInGBs,
            "vpusPerGB": vpusPerGB
        ]
        if let name = displayName, !name.isEmpty { body["displayName"] = name }
        let raw = try await client.postJSON(url, body: body)
        try ensureSuccess(raw, fallback: "更新卷属性失败")
    }

    func deleteBlockVolume(tenantId: Int64, volumeId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/block-storage/volume/delete")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId, "volumeId": volumeId])
        try ensureSuccess(raw, fallback: "删除数据盘失败")
    }

    func deleteBootVolume(tenantId: Int64, bootVolumeId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/block-storage/boot-volume/delete")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId, "bootVolumeId": bootVolumeId])
        try ensureSuccess(raw, fallback: "删除引导卷失败")
    }

    func attachVolume(tenantId: Int64, volumeId: String, instanceId: String, isReadOnly: Bool, isShareable: Bool) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/block-storage/volume/attach")
        let raw = try await client.postJSON(url, body: [
            "tenantId": tenantId,
            "volumeId": volumeId,
            "instanceId": instanceId,
            "isReadOnly": isReadOnly,
            "isShareable": isShareable
        ])
        try ensureSuccess(raw, fallback: "挂载数据盘失败")
    }

    func detachVolume(tenantId: Int64, attachmentId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/block-storage/volume/detach")
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId, "attachmentId": attachmentId])
        try ensureSuccess(raw, fallback: "卸载数据盘失败")
    }

    func createBackup(tenantId: Int64, volumeId: String, isBoot: Bool, displayName: String?, type: String) async throws {
        let path = isBoot ? "/api/oci/block-storage/boot-backup/create" : "/api/oci/block-storage/volume-backup/create"
        let idKey = isBoot ? "bootVolumeId" : "volumeId"
        let url = try client.makeURL(baseURL, path: path)
        var body: [String: Any] = ["tenantId": tenantId, idKey: volumeId, "type": type]
        if let name = displayName, !name.isEmpty { body["displayName"] = name }
        let raw = try await client.postJSON(url, body: body)
        try ensureSuccess(raw, fallback: "创建快照备份失败")
    }

    func deleteBackup(tenantId: Int64, backupId: String, isBoot: Bool) async throws {
        let path = isBoot ? "/api/oci/block-storage/boot-backup/delete" : "/api/oci/block-storage/volume-backup/delete"
        let url = try client.makeURL(baseURL, path: path)
        let raw = try await client.postJSON(url, body: ["tenantId": tenantId, "backupId": backupId])
        try ensureSuccess(raw, fallback: "删除快照备份失败")
    }

    func copyBackup(tenantId: Int64, backupId: String, isBoot: Bool, destinationRegion: String, displayName: String?) async throws {
        let path = isBoot ? "/api/oci/block-storage/boot-backup/copy" : "/api/oci/block-storage/volume-backup/copy"
        let url = try client.makeURL(baseURL, path: path)
        var body: [String: Any] = ["tenantId": tenantId, "backupId": backupId, "destinationRegion": destinationRegion]
        if let name = displayName, !name.isEmpty { body["displayName"] = name }
        let raw = try await client.postJSON(url, body: body)
        try ensureSuccess(raw, fallback: "跨区复制快照失败")
    }

    // MARK: - JSON 解析

    private func unwrapDict(_ raw: Data, fallback: String) throws -> [String: Any] {
        guard let obj = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            throw APIError.serverMessage(fallback)
        }
        if let ok = obj["success"] as? Bool, !ok {
            let msg = str(obj["message"]).isEmpty ? str(obj["msg"]) : str(obj["message"])
            throw APIError.serverMessage(msg.isEmpty ? fallback : msg)
        }
        return (obj["data"] as? [String: Any]) ?? obj
    }

    private func ensureSuccess(_ raw: Data, fallback: String) throws {
        guard let obj = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            throw APIError.serverMessage(fallback)
        }
        if let ok = obj["success"] as? Bool, !ok {
            let msg = str(obj["message"]).isEmpty ? str(obj["msg"]) : str(obj["message"])
            throw APIError.serverMessage(msg.isEmpty ? fallback : msg)
        }
    }

    private func parseOverview(_ d: [String: Any]) -> BlockStorageOverview {
        let s = d["summary"] as? [String: Any] ?? [:]
        let summary = BlockStorageSummary(
            blockVolumeCount: intVal(s["blockVolumeCount"]),
            attachedBlockVolumeCount: intVal(s["attachedBlockVolumeCount"]),
            blockVolumeTotalGb: int64Val(s["blockVolumeTotalGb"]),
            bootVolumeCount: intVal(s["bootVolumeCount"]),
            unattachedBootVolumeCount: intVal(s["unattachedBootVolumeCount"]),
            bootVolumeTotalGb: int64Val(s["bootVolumeTotalGb"]),
            totalStorageGb: int64Val(s["totalStorageGb"]),
            freeStorageLimitGb: max(intVal(s["freeStorageLimitGb"]), 200),
            bootBackupCount: intVal(s["bootBackupCount"]),
            volumeBackupCount: intVal(s["volumeBackupCount"]),
            totalBackupCount: intVal(s["totalBackupCount"]),
            freeBackupLimit: max(intVal(s["freeBackupLimit"]), 5),
            totalBackupUniqueGb: int64Val(s["totalBackupUniqueGb"])
        )
        let ads = (d["availabilityDomains"] as? [String]) ?? []
        let regions = (d["subscribedRegions"] as? [[String: Any]] ?? []).map {
            BlockStorageRegionOption(
                regionName: str($0["regionName"]),
                regionLabel: str($0["regionLabel"]),
                isHomeRegion: boolVal($0["isHomeRegion"])
            )
        }
        let instances = (d["instances"] as? [[String: Any]] ?? []).map {
            BlockStorageInstanceOption(
                id: str($0["id"]),
                displayName: str($0["displayName"]),
                availabilityDomain: str($0["availabilityDomain"]),
                compartmentId: str($0["compartmentId"]),
                lifecycleState: str($0["lifecycleState"]),
                shape: str($0["shape"])
            )
        }
        let blockVolumes = (d["blockVolumes"] as? [[String: Any]] ?? []).map {
            BlockVolumeItem(
                id: str($0["id"]),
                displayName: str($0["displayName"]),
                compartmentId: str($0["compartmentId"]),
                availabilityDomain: str($0["availabilityDomain"]),
                sizeInGBs: int64Val($0["sizeInGBs"]),
                vpusPerGB: int64Val($0["vpusPerGB"]),
                vpusLabel: str($0["vpusLabel"]),
                lifecycleState: str($0["lifecycleState"]),
                timeCreated: str($0["timeCreated"]),
                attached: boolVal($0["attached"]),
                attachmentId: str($0["attachmentId"]),
                attachedInstanceId: str($0["attachedInstanceId"]),
                attachedInstanceName: str($0["attachedInstanceName"]),
                device: str($0["device"]),
                isReadOnly: boolVal($0["isReadOnly"])
            )
        }
        let bootVolumes = (d["bootVolumes"] as? [[String: Any]] ?? []).map {
            BootVolumeItem(
                id: str($0["id"]),
                displayName: str($0["displayName"]),
                compartmentId: str($0["compartmentId"]),
                availabilityDomain: str($0["availabilityDomain"]),
                sizeInGBs: int64Val($0["sizeInGBs"]),
                vpusPerGB: int64Val($0["vpusPerGB"]),
                vpusLabel: str($0["vpusLabel"]),
                lifecycleState: str($0["lifecycleState"]),
                timeCreated: str($0["timeCreated"]),
                attached: boolVal($0["attached"]),
                attachmentId: str($0["attachmentId"]),
                attachedInstanceId: str($0["attachedInstanceId"]),
                attachedInstanceName: str($0["attachedInstanceName"])
            )
        }
        let bootBackups = (d["bootVolumeBackups"] as? [[String: Any]] ?? []).map {
            BlockBackupItem(
                id: str($0["id"]),
                displayName: str($0["displayName"]),
                sourceVolumeId: str($0["bootVolumeId"]),
                sourceVolumeName: str($0["bootVolumeName"]),
                sizeInGBs: int64Val($0["sizeInGBs"]),
                uniqueSizeInGBs: int64Val($0["uniqueSizeInGBs"]),
                type: str($0["type"]),
                sourceType: str($0["sourceType"]),
                lifecycleState: str($0["lifecycleState"]),
                timeCreated: str($0["timeCreated"]),
                isBoot: true
            )
        }
        let volumeBackups = (d["volumeBackups"] as? [[String: Any]] ?? []).map {
            BlockBackupItem(
                id: str($0["id"]),
                displayName: str($0["displayName"]),
                sourceVolumeId: str($0["volumeId"]),
                sourceVolumeName: str($0["volumeName"]),
                sizeInGBs: int64Val($0["sizeInGBs"]),
                uniqueSizeInGBs: int64Val($0["uniqueSizeInGBs"]),
                type: str($0["type"]),
                sourceType: str($0["sourceType"]),
                lifecycleState: str($0["lifecycleState"]),
                timeCreated: str($0["timeCreated"]),
                isBoot: false
            )
        }
        return BlockStorageOverview(
            tenantId: int64Val(d["tenantId"]),
            tenantName: str(d["tenantName"]),
            region: str(d["region"]),
            regionLabel: str(d["regionLabel"]),
            rootCompartmentId: str(d["rootCompartmentId"]),
            canManage: d["canManage"] as? Bool ?? true,
            canDeleteBootVolume: d["canDeleteBootVolume"] as? Bool ?? true,
            availabilityDomains: ads,
            subscribedRegions: regions,
            instances: instances,
            blockVolumes: blockVolumes,
            bootVolumes: bootVolumes,
            bootVolumeBackups: bootBackups,
            volumeBackups: volumeBackups,
            summary: summary
        )
    }

    private func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }
    private func intVal(_ v: Any?) -> Int {
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String, let i = Int(s) { return i }
        return 0
    }
    private func int64Val(_ v: Any?) -> Int64 {
        if let n = v as? NSNumber { return n.int64Value }
        if let s = v as? String, let i = Int64(s) { return i }
        return 0
    }
    private func boolVal(_ v: Any?) -> Bool {
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
        if let s = v as? String { return s.lowercased() == "true" }
        return false
    }
}
