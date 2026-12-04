import Foundation

/// OCI 容器镜像仓库 (OCIR) 网络服务层，对接 `/api/oci/container-registry/*`
struct RegistryService {
    let baseURL: String
    private let client = APIClient.shared

    func listParentTenants() async throws -> [TenantRegionOption] {
        let url = try client.makeURL(baseURL, path: "/tenants/listParentTenants")
        let raw = try await client.getJSON(url)
        return (try? JSONDecoder().decode([TenantRegionOption].self, from: raw)) ?? []
    }

    func getOverview(tenantId: Int64, refresh: Bool = false) async throws -> RegistryOverview {
        var query = ["tenantId": "\(tenantId)"]
        if refresh { query["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/api/oci/container-registry/overview", query: query)
        let raw = try await client.getJSON(url)
        let data = try unwrapDict(raw, fallback: "加载容器镜像仓库总览失败")
        return parseOverview(data)
    }

    func listImages(
        tenantId: Int64,
        repositoryId: String?,
        repositoryName: String?,
        namespace: String?,
        refresh: Bool = false
    ) async throws -> [RegistryImageItem] {
        var q: [String: String] = ["tenantId": "\(tenantId)"]
        if let repositoryId = repositoryId, !repositoryId.isEmpty { q["repositoryId"] = repositoryId }
        if let repositoryName = repositoryName, !repositoryName.isEmpty { q["repositoryName"] = repositoryName }
        if let namespace = namespace, !namespace.isEmpty { q["namespace"] = namespace }
        if refresh { q["refresh"] = "true" }
        let url = try client.makeURL(baseURL, path: "/api/oci/container-registry/images", query: q)
        let raw = try await client.getJSON(url)
        let data = try unwrapDict(raw, fallback: "加载容器镜像列表失败")
        let arr = data["items"] as? [[String: Any]] ?? []
        return arr.map(parseImageItem)
    }

    func getImageDetail(tenantId: Int64, imageId: String, pullReference: String) async throws -> RegistryImageDetail {
        let url = try client.makeURL(baseURL, path: "/api/oci/container-registry/image/detail", query: [
            "tenantId": "\(tenantId)",
            "imageId": imageId
        ])
        let raw = try await client.getJSON(url)
        let data = try unwrapDict(raw, fallback: "加载镜像详情失败")
        return parseImageDetail(data, pullReference: pullReference)
    }

    func createRepository(
        tenantId: Int64,
        displayName: String,
        isPublic: Bool,
        isImmutable: Bool,
        readmeContent: String?
    ) async throws -> RegistryRepositoryItem {
        let url = try client.makeURL(baseURL, path: "/api/oci/container-registry/repository/create")
        var body: [String: Any] = [
            "tenantId": tenantId,
            "displayName": displayName,
            "isPublic": isPublic,
            "isImmutable": isImmutable
        ]
        if let readme = readmeContent?.trimmingCharacters(in: .whitespacesAndNewlines), !readme.isEmpty {
            body["readmeContent"] = readme
        }
        let raw = try await client.postJSON(url, body: body)
        let data = try unwrapDict(raw, fallback: "创建容器镜像仓库失败")
        return parseRepoItem(data)
    }

    func updateRepository(
        tenantId: Int64,
        repositoryId: String,
        isPublic: Bool?,
        isImmutable: Bool?
    ) async throws -> RegistryRepositoryItem {
        let url = try client.makeURL(baseURL, path: "/api/oci/container-registry/repository/update")
        var body: [String: Any] = [
            "tenantId": tenantId,
            "repositoryId": repositoryId
        ]
        if let isPublic = isPublic { body["isPublic"] = isPublic }
        if let isImmutable = isImmutable { body["isImmutable"] = isImmutable }
        let raw = try await client.postJSON(url, body: body)
        let data = try unwrapDict(raw, fallback: "更新容器镜像仓库失败")
        return parseRepoItem(data)
    }

    func deleteRepository(tenantId: Int64, repositoryId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/container-registry/repository/delete")
        let raw = try await client.postJSON(url, body: [
            "tenantId": tenantId,
            "repositoryId": repositoryId
        ])
        try ensureSuccess(raw, fallback: "删除容器镜像仓库失败")
    }

    func deleteImage(tenantId: Int64, imageId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/container-registry/image/delete")
        let raw = try await client.postJSON(url, body: [
            "tenantId": tenantId,
            "imageId": imageId
        ])
        try ensureSuccess(raw, fallback: "删除容器镜像失败")
    }

    func updateConfiguration(tenantId: Int64, isRepositoryCreatedOnFirstPush: Bool) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/container-registry/config/update")
        let raw = try await client.postJSON(url, body: [
            "tenantId": tenantId,
            "isRepositoryCreatedOnFirstPush": isRepositoryCreatedOnFirstPush
        ])
        try ensureSuccess(raw, fallback: "更新容器仓库全局配置失败")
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
        if let data = obj["data"] as? [String: Any] {
            return data
        }
        return obj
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

    private func parseOverview(_ d: [String: Any]) -> RegistryOverview {
        let sDict = d["summary"] as? [String: Any] ?? [:]
        let summary = RegistrySummary(
            repositoryCount: intVal(sDict["repositoryCount"]),
            publicCount: intVal(sDict["publicCount"]),
            privateCount: intVal(sDict["privateCount"]),
            imageCount: intVal(sDict["imageCount"]),
            layerCount: intVal(sDict["layerCount"]),
            layersSizeInBytes: int64Val(sDict["layersSizeInBytes"]),
            billableSizeInGBs: int64Val(sDict["billableSizeInGBs"]),
            freeLimitGBs: max(intVal(sDict["freeLimitGBs"]), 500)
        )
        let repoArr = d["repositories"] as? [[String: Any]] ?? []
        return RegistryOverview(
            tenancyId: str(d["tenancyId"]),
            region: str(d["region"]),
            regionKey: str(d["regionKey"]),
            registryEndpoint: str(d["registryEndpoint"]),
            namespace: str(d["namespace"]),
            isRepositoryCreatedOnFirstPush: boolVal(d["isRepositoryCreatedOnFirstPush"]),
            summary: summary,
            repositories: repoArr.map(parseRepoItem)
        )
    }

    private func parseRepoItem(_ d: [String: Any]) -> RegistryRepositoryItem {
        RegistryRepositoryItem(
            id: str(d["id"]),
            displayName: str(d["displayName"]),
            namespace: str(d["namespace"]),
            compartmentId: str(d["compartmentId"]),
            isPublic: boolVal(d["isPublic"]),
            isImmutable: boolVal(d["isImmutable"]),
            imageCount: intVal(d["imageCount"]),
            layerCount: intVal(d["layerCount"]),
            layersSizeInBytes: int64Val(d["layersSizeInBytes"]),
            billableSizeInGBs: int64Val(d["billableSizeInGBs"]),
            lifecycleState: str(d["lifecycleState"]),
            timeCreated: str(d["timeCreated"]),
            timeLastPushed: str(d["timeLastPushed"]),
            fullPath: str(d["fullPath"])
        )
    }

    private func parseImageItem(_ d: [String: Any]) -> RegistryImageItem {
        RegistryImageItem(
            id: str(d["id"]),
            displayName: str(d["displayName"]),
            version: str(d["version"]),
            digest: str(d["digest"]),
            repositoryId: str(d["repositoryId"]),
            repositoryName: str(d["repositoryName"]),
            lifecycleState: str(d["lifecycleState"]),
            timeCreated: str(d["timeCreated"]),
            pullReference: str(d["pullReference"])
        )
    }

    private func parseImageDetail(_ d: [String: Any], pullReference: String) -> RegistryImageDetail {
        let layerArr = d["layers"] as? [[String: Any]] ?? []
        let verArr = d["versions"] as? [[String: Any]] ?? []
        return RegistryImageDetail(
            id: str(d["id"]),
            displayName: str(d["displayName"]),
            version: str(d["version"]),
            digest: str(d["digest"]),
            repositoryId: str(d["repositoryId"]),
            repositoryName: str(d["repositoryName"]),
            layersSizeInBytes: int64Val(d["layersSizeInBytes"]),
            manifestSizeInBytes: int64Val(d["manifestSizeInBytes"]),
            pullCount: intVal(d["pullCount"]),
            lifecycleState: str(d["lifecycleState"]),
            timeCreated: str(d["timeCreated"]),
            timeLastPulled: str(d["timeLastPulled"]),
            pullReference: pullReference,
            layers: layerArr.map {
                RegistryImageLayer(
                    digest: str($0["digest"]),
                    sizeInBytes: int64Val($0["sizeInBytes"]),
                    timeCreated: str($0["timeCreated"])
                )
            },
            versions: verArr.map {
                RegistryImageVersion(
                    version: str($0["version"]),
                    timeCreated: str($0["timeCreated"])
                )
            }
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
