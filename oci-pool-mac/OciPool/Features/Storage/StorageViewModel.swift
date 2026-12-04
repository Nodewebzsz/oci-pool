import Foundation
import Combine
import AppKit

/// ViewModel for Web `/oci/storage/page` — buckets + objects + upload/download.
@MainActor
final class StorageViewModel: ObservableObject {

    // MARK: - Tenant

    @Published var parentTenants: [TenantRegionOption] = []
    @Published var selectedTenantId: String = ""
    @Published private(set) var namespace: String = ""

    // MARK: - Buckets

    @Published private(set) var buckets: [StorageBucketItem] = []
    @Published var bucketSearch = ""
    @Published private(set) var bucketNextToken: String?
    @Published private(set) var bucketsLoading = false
    @Published private(set) var selectedBucket: StorageBucketItem?

    // MARK: - Objects (cursor pages)

    @Published private(set) var objects: [StorageObjectItem] = []
    @Published private(set) var objectsLoading = false
    /// Token stack for prev/next (index 0 = first page, token=nil).
    private var objectTokens: [String?] = [nil]
    @Published private(set) var objectPageIndex: Int = 0
    @Published private(set) var objectHasNext = false
    private let objectPageLimit = 20

    // MARK: - UI state

    @Published private(set) var isLoading = false
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var errorText: String?
    @Published var activeSheet: StorageSheet?
    @Published var rightTab: StorageRightTab = .objects

    // Bucket details & settings
    @Published private(set) var bucketDetail: StorageBucketDetail?
    @Published private(set) var bucketDetailLoading = false
    @Published var editBucketAccess: StorageAccessType = .noPublic
    @Published var editBucketVersioning: StorageBucketVersioning = .suspended
    @Published var editBucketAutoTiering: StorageBucketAutoTiering = .disabled

    // PAR state
    @Published private(set) var parItems: [StorageParItem] = []
    @Published private(set) var parActiveCount: Int = 0
    @Published private(set) var parExpiredCount: Int = 0
    @Published private(set) var parLoading = false
    @Published var parPrefixSearch: String = ""
    @Published var newParName: String = ""
    @Published var newParAccessType: StorageParAccessType = .anyObjectRead
    @Published var newParObjectName: String = ""
    @Published var newParListingAction: StorageParListingAction = .deny
    @Published var newParHoursText: String = "24"
    @Published private(set) var createdParResult: StorageParCreated?

    // Create bucket form
    @Published var newBucketName = ""
    @Published var newBucketAccess: StorageAccessType = .noPublic
    @Published var formBusy = false
    @Published var formError: String?

    // Presigned
    @Published var presignedURLText = ""
    @Published var presignedHoursText: String = "24"
    var presignedHours: Int { min(max(Int(presignedHoursText) ?? 24, 1), 168) }
    @Published var presignedLoading = false
    @Published var presignedItem: StorageObjectItem?

    // Upload
    @Published var uploadTasks: [StorageUploadTask] = []
    @Published var uploadOverallPercent: Int = 0
    @Published var uploadFinished = false
    private var uploadCancelled = false
    private var activeUploadId: String?

    private let session: AppSession
    private var service: StorageService { StorageService(baseURL: session.serverURL) }

    var tenantIdValue: Int64? {
        Int64(selectedTenantId)
    }

    var filteredBuckets: [StorageBucketItem] {
        let kw = bucketSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if kw.isEmpty { return buckets }
        return buckets.filter { $0.name.lowercased().contains(kw) }
    }

    var hasMoreBuckets: Bool { bucketNextToken != nil && !bucketNextToken!.isEmpty }

    var objectPageLabel: String {
        "第 \(objectPageIndex + 1) 页"
    }

    init(session: AppSession = .shared) {
        self.session = session
    }

    // MARK: - Lifecycle

    func start() {
        isLoading = true
        Task { await loadTenants() }
    }

    func reloadAll(refresh: Bool = false) async {
        errorText = nil
        await loadTenants()
        if !selectedTenantId.isEmpty {
            await loadBuckets(reset: true, refresh: refresh)
            if selectedBucket != nil {
                await loadObjects(reset: true)
            }
        }
    }

    // MARK: - Tenants

    func loadTenants() async {
        isLoading = true
        errorText = nil
        defer {
            isLoading = false
            hasLoadedOnce = true
        }
        do {
            var list = try await service.listParentTenants()
            list.sort {
                let a = $0.tenancyName.isEmpty ? $0.userName : $0.tenancyName
                let b = $1.tenancyName.isEmpty ? $1.userName : $1.tenancyName
                return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
            }
            parentTenants = list
        } catch {
            parentTenants = []
            handleError(error)
        }
    }

    func onTenantChanged(_ id: String?) {
        selectedTenantId = id ?? ""
        namespace = ""
        buckets = []
        bucketNextToken = nil
        bucketSearch = ""
        errorText = nil
        clearObjectPanel()
        guard !selectedTenantId.isEmpty else { return }
        bucketsLoading = true
        Task { await loadBuckets(reset: true) }
    }

    func tenantLabel(_ t: TenantRegionOption) -> String {
        t.label
    }

    // MARK: - Buckets

    func loadBuckets(reset: Bool, refresh: Bool = false) async {
        guard let tenantId = tenantIdValue else { return }
        if reset {
            bucketsLoading = true
            bucketNextToken = nil
            errorText = nil
        }
        defer { bucketsLoading = false }
        do {
            let page = try await service.listBuckets(
                tenantId: tenantId,
                limit: 20,
                pageToken: reset ? nil : bucketNextToken,
                refresh: refresh
            )
            errorText = nil
            if reset {
                buckets = page.items
            } else {
                // de-dupe by name
                var seen = Set(buckets.map(\.name))
                for b in page.items where !seen.contains(b.name) {
                    buckets.append(b)
                    seen.insert(b.name)
                }
            }
            bucketNextToken = page.nextPage
            // cache namespace from first bucket if present
            if namespace.isEmpty, let ns = buckets.first?.namespace, !ns.isEmpty {
                namespace = ns
            }
            if namespace.isEmpty {
                if let ns = try? await service.getNamespace(tenantId: tenantId), !ns.isEmpty {
                    namespace = ns
                }
            }
        } catch {
            if reset { buckets = [] }
            handleError(error)
        }
    }

    func refreshBuckets(refresh: Bool = false) {
        guard tenantIdValue != nil else {
            ToastCenter.shared.error("请先选择租户")
            return
        }
        errorText = nil
        Task { await loadBuckets(reset: true, refresh: refresh) }
    }

    func loadMoreBuckets() {
        guard hasMoreBuckets, !bucketsLoading else { return }
        Task { await loadBuckets(reset: false) }
    }

    func selectBucket(_ item: StorageBucketItem) {
        selectedBucket = item
        if !item.namespace.isEmpty {
            namespace = item.namespace
        }
        parPrefixSearch = ""
        objectsLoading = true
        Task {
            await loadObjects(reset: true)
            await loadBucketDetail()
            await loadParList()
        }
    }

    func openCreateBucket() {
        guard tenantIdValue != nil else {
            ToastCenter.shared.error("请先选择租户")
            return
        }
        newBucketName = ""
        newBucketAccess = .noPublic
        formError = nil
        formBusy = false
        activeSheet = .createBucket
    }

    func submitCreateBucket() {
        guard let tenantId = tenantIdValue else { return }
        let name = newBucketName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            formError = "请输入存储桶名称"
            return
        }
        formBusy = true
        formError = nil
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.createBucket(
                    tenantId: tenantId,
                    name: name,
                    access: newBucketAccess.rawValue
                )
                activeSheet = nil
                await loadBuckets(reset: true)
            } catch {
                formError = error.localizedDescription
                ToastCenter.shared.error(error.localizedDescription)
            }
            formBusy = false
            LoadingHUD.shared.end()
        }
    }

    func deleteBucket(_ item: StorageBucketItem) {
        // Web：requireText = 桶名 +「永久删除」
        guard let input = AppAlert.confirmRequireText(
            title: "删除存储桶 \(item.name)?",
            message: "该操作不可撤销。",
            requiredText: item.name,
            placeholder: "输入桶名以确认",
            confirmTitle: "永久删除"
        ), input == item.name else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.deleteBucket(
                    tenantId: tenantIdValue ?? 0,
                    namespace: item.namespace,
                    bucketName: item.name
                )
                if selectedBucket?.name == item.name { clearObjectPanel() }
                refreshBuckets()
                ToastCenter.shared.warn("✓ 已删除存储桶 \(item.name)")
            } catch {
                ToastCenter.shared.error("删除失败: \(error.localizedDescription)")
            }
            LoadingHUD.shared.end()
        }
    }

    // MARK: - Objects

    private func clearObjectPanel() {
        selectedBucket = nil
        bucketDetail = nil
        parItems = []
        parActiveCount = 0
        parExpiredCount = 0
        rightTab = .objects
        objects = []
        objectTokens = [nil]
        objectPageIndex = 0
        objectHasNext = false
    }

    // MARK: - Bucket Details & PAR

    func loadBucketDetail() async {
        guard let tenantId = tenantIdValue, let bucket = selectedBucket else {
            bucketDetail = nil
            return
        }
        let useNs = bucket.namespace.isEmpty ? namespace : bucket.namespace
        guard !useNs.isEmpty else { return }
        bucketDetailLoading = true
        defer { bucketDetailLoading = false }
        do {
            let detail = try await service.getBucketDetails(tenantId: tenantId, namespace: useNs, bucketName: bucket.name)
            bucketDetail = detail
            if let idx = buckets.firstIndex(where: { $0.name == bucket.name }) {
                buckets[idx].publicAccess = detail.publicAccessType
            }
            if selectedBucket?.name == bucket.name {
                selectedBucket?.publicAccess = detail.publicAccessType
            }
        } catch {
            // 详情拉取失败不阻塞对象列表展示
            bucketDetail = nil
        }
    }

    func openBucketSettings() {
        guard let bucket = selectedBucket else { return }
        let currentAccess = bucketDetail?.publicAccessType ?? bucket.publicAccess
        editBucketAccess = StorageAccessType(rawValue: currentAccess) ?? .noPublic
        editBucketVersioning = (bucketDetail?.versioning == "Enabled") ? .enabled : .suspended
        editBucketAutoTiering = StorageBucketAutoTiering(rawValue: bucketDetail?.autoTiering ?? "Disabled") ?? .disabled
        formError = nil
        formBusy = false
        activeSheet = .bucketSettings
    }

    func submitBucketSettings() {
        guard let tenantId = tenantIdValue, let bucket = selectedBucket else { return }
        let useNs = bucket.namespace.isEmpty ? namespace : bucket.namespace
        guard !useNs.isEmpty else {
            formError = "无法获取命名空间"
            return
        }
        formBusy = true
        formError = nil
        Task {
            LoadingHUD.shared.begin()
            do {
                let updated = try await service.updateBucket(
                    tenantId: tenantId,
                    namespace: useNs,
                    bucketName: bucket.name,
                    publicAccessType: editBucketAccess.rawValue,
                    versioning: editBucketVersioning.rawValue,
                    autoTiering: editBucketAutoTiering.rawValue
                )
                bucketDetail = updated
                if let idx = buckets.firstIndex(where: { $0.name == bucket.name }) {
                    buckets[idx].publicAccess = updated.publicAccessType
                }
                selectedBucket?.publicAccess = updated.publicAccessType
                activeSheet = nil
                ToastCenter.shared.success("✓ 存储桶配置已更新")
            } catch {
                formError = error.localizedDescription
                ToastCenter.shared.error(error.localizedDescription)
            }
            formBusy = false
            LoadingHUD.shared.end()
        }
    }

    func loadParList() async {
        guard let tenantId = tenantIdValue, let bucket = selectedBucket else {
            parItems = []
            parActiveCount = 0
            parExpiredCount = 0
            return
        }
        let useNs = bucket.namespace.isEmpty ? namespace : bucket.namespace
        guard !useNs.isEmpty else { return }
        parLoading = true
        defer { parLoading = false }
        do {
            let res = try await service.listPreauthenticatedRequests(
                tenantId: tenantId,
                namespace: useNs,
                bucketName: bucket.name,
                objectNamePrefix: parPrefixSearch
            )
            parItems = res.items
            parActiveCount = res.activeCount
            parExpiredCount = res.expiredCount
        } catch {
            handleError(error)
        }
    }

    func refreshParList() {
        Task { await loadParList() }
    }

    func openCreatePar() {
        guard selectedBucket != nil else { return }
        newParName = ""
        newParAccessType = .anyObjectRead
        newParObjectName = ""
        newParListingAction = .deny
        newParHoursText = "24"
        createdParResult = nil
        formError = nil
        formBusy = false
        activeSheet = .createPar
    }

    func submitCreatePar() {
        guard let tenantId = tenantIdValue, let bucket = selectedBucket else { return }
        let useNs = bucket.namespace.isEmpty ? namespace : bucket.namespace
        guard !useNs.isEmpty else {
            formError = "无法获取命名空间"
            return
        }
        let objName = newParObjectName.trimmingCharacters(in: .whitespacesAndNewlines)
        if newParAccessType.isSingleObject && objName.isEmpty {
            formError = "单对象权限模式必须填写目标对象名称"
            return
        }
        let hours = min(max(Int64(newParHoursText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 24, 1), 87600)
        formBusy = true
        formError = nil
        Task {
            LoadingHUD.shared.begin()
            do {
                let created = try await service.createPreauthenticatedRequest(
                    tenantId: tenantId,
                    namespace: useNs,
                    bucketName: bucket.name,
                    name: newParName,
                    accessType: newParAccessType.rawValue,
                    objectName: objName.isEmpty ? nil : objName,
                    bucketListingAction: newParAccessType.isSingleObject ? nil : newParListingAction.rawValue,
                    validitySeconds: hours * 3600
                )
                createdParResult = created
                activeSheet = .parCreatedResult
                await loadParList()
            } catch {
                formError = error.localizedDescription
                ToastCenter.shared.error(error.localizedDescription)
            }
            formBusy = false
            LoadingHUD.shared.end()
        }
    }

    func deletePar(_ item: StorageParItem) {
        guard let tenantId = tenantIdValue, let bucket = selectedBucket else { return }
        let useNs = bucket.namespace.isEmpty ? namespace : bucket.namespace
        guard !useNs.isEmpty else { return }
        guard AppAlert.confirm(
            title: "吊销预认证请求「\(item.name.isEmpty ? item.id : item.name)」?",
            message: "吊销后对应的 PAR 链接将立即失效，无法恢复。",
            confirmTitle: "吊销",
            style: .critical
        ) else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.deletePreauthenticatedRequest(
                    tenantId: tenantId,
                    namespace: useNs,
                    bucketName: bucket.name,
                    parId: item.id
                )
                ToastCenter.shared.warn("✓ 已吊销 PAR：\(item.name.isEmpty ? item.id : item.name)")
                await loadParList()
            } catch {
                ToastCenter.shared.error("吊销失败: \(error.localizedDescription)")
            }
            LoadingHUD.shared.end()
        }
    }

    func loadObjects(reset: Bool) async {
        guard let tenantId = tenantIdValue,
              let bucket = selectedBucket else { return }
        var useNs = bucket.namespace.isEmpty ? namespace : bucket.namespace
        if useNs.isEmpty {
            do {
                namespace = try await service.getNamespace(tenantId: tenantId)
                useNs = namespace
            } catch {
                handleError(error)
                return
            }
        }
        if useNs.isEmpty {
            ToastCenter.shared.error("无法获取命名空间")
            return
        }

        if reset {
            objectTokens = [nil]
            objectPageIndex = 0
            errorText = nil
        }
        objectsLoading = true
        defer { objectsLoading = false }

        let token = objectTokens[objectPageIndex]
        do {
            let page = try await service.listObjects(
                tenantId: tenantId,
                namespace: useNs,
                bucketName: bucket.name,
                limit: objectPageLimit,
                startToken: token
            )
            errorText = nil
            objects = page.items
            if let next = page.nextStartWith, !next.isEmpty {
                if objectTokens.count <= objectPageIndex + 1 {
                    objectTokens.append(next)
                } else {
                    objectTokens[objectPageIndex + 1] = next
                }
                objectHasNext = true
            } else {
                objectHasNext = false
            }
        } catch {
            objects = []
            handleError(error)
        }
    }

    func refreshObjects() {
        guard selectedBucket != nil else { return }
        Task { await loadObjects(reset: false) }
    }

    func objectPrevPage() {
        guard objectPageIndex > 0 else { return }
        objectPageIndex -= 1
        Task { await loadObjects(reset: false) }
    }

    func objectNextPage() {
        guard objectHasNext else { return }
        objectPageIndex += 1
        // ensure token slot
        if objectTokens.count <= objectPageIndex {
            return
        }
        Task { await loadObjects(reset: false) }
    }

    func deleteObject(_ item: StorageObjectItem) {
        guard let tenantId = tenantIdValue, let bucket = selectedBucket else { return }
        let ns = bucket.namespace.isEmpty ? namespace : bucket.namespace
        guard AppAlert.confirm(
            title: "删除对象",
            message: "确定删除「\(item.name)」？"
        ) else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.deleteObject(
                    tenantId: tenantId,
                    namespace: ns,
                    bucketName: bucket.name,
                    objectName: item.name
                )
                await loadObjects(reset: false)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
            LoadingHUD.shared.end()
        }
    }

    func openPresigned(_ item: StorageObjectItem) {
        presignedItem = item
        presignedURLText = ""
        presignedHoursText = "24"
        activeSheet = .presigned(item)
        generatePresigned()
    }

    /// Web：POST validitySeconds（小时 × 3600，默认 24h，可选 1-168h）
    func generatePresigned() {
        guard let item = presignedItem,
              let tenantId = tenantIdValue,
              let bucket = selectedBucket else { return }
        let ns = bucket.namespace.isEmpty ? namespace : bucket.namespace
        let hours = presignedHours
        presignedURLText = ""
        presignedLoading = true
        Task {
            do {
                let url = try await service.presignedURL(
                    tenantId: tenantId,
                    namespace: ns,
                    bucketName: bucket.name,
                    objectName: item.name,
                    validitySeconds: Int64(hours) * 3600
                )
                presignedURLText = url
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url, forType: .string)
            } catch {
                ToastCenter.shared.error("获取预签名链接失败: \(error.localizedDescription)")
            }
            presignedLoading = false
        }
    }

    func downloadObject(_ item: StorageObjectItem) {
        guard let tenantId = tenantIdValue, let bucket = selectedBucket else { return }
        let ns = bucket.namespace.isEmpty ? namespace : bucket.namespace
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = item.displayName
        panel.title = L("保存对象")
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                let (data, _) = try await service.downloadObject(
                    tenantId: tenantId,
                    namespace: ns,
                    bucketName: bucket.name,
                    objectName: item.name
                )
                try data.write(to: dest, options: .atomic)
                AppAlert.info(title: "下载完成", message: dest.path)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
            LoadingHUD.shared.end()
        }
    }

    func previewObject(_ item: StorageObjectItem) {
        guard let tenantId = tenantIdValue, let bucket = selectedBucket else { return }
        let ns = bucket.namespace.isEmpty ? namespace : bucket.namespace
        do {
            let url = try service.objectPreviewURL(
                tenantId: tenantId,
                namespace: ns,
                bucketName: bucket.name,
                objectName: item.name
            )
            NSWorkspace.shared.open(url)
        } catch {
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    // MARK: - Upload

    func pickAndUpload() {
        guard selectedBucket != nil else {
            ToastCenter.shared.error("请先选择存储桶")
            return
        }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.title = L("选择要上传的文件")
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        startUpload(files: panel.urls)
    }

    func startUpload(files: [URL]) {
        uploadCancelled = false
        uploadFinished = false
        uploadOverallPercent = 0
        activeUploadId = nil
        uploadTasks = files.map { url in
            var t = StorageUploadTask()
            t.fileName = url.lastPathComponent
            t.fileURL = url
            t.totalBytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
            t.statusText = "等待中"
            return t
        }
        activeSheet = .uploadProgress
        Task { await runUploadQueue() }
    }

    func cancelUpload() {
        uploadCancelled = true
        if let id = activeUploadId,
           let tenantId = tenantIdValue,
           let bucket = selectedBucket {
            let ns = bucket.namespace.isEmpty ? namespace : bucket.namespace
            let objectName = uploadTasks.first(where: { !$0.done && !$0.failed })?.fileName ?? ""
            Task {
                try? await service.abortMultipart(
                    tenantId: tenantId,
                    namespace: ns,
                    bucketName: bucket.name,
                    objectName: objectName,
                    uploadId: id
                )
            }
        }
        activeSheet = nil
    }

    func closeUploadSheet() {
        activeSheet = nil
        if uploadFinished {
            Task { await loadObjects(reset: true) }
        }
    }

    private func runUploadQueue() async {
        guard let tenantId = tenantIdValue, let bucket = selectedBucket else { return }
        let ns = bucket.namespace.isEmpty ? namespace : bucket.namespace
        let total = uploadTasks.count
        guard total > 0 else { return }

        for i in 0..<total {
            if uploadCancelled { break }
            guard let fileURL = uploadTasks[i].fileURL else {
                markTask(i, percent: 0, text: "失败", failed: true)
                continue
            }
            let size = uploadTasks[i].totalBytes
            markTask(i, percent: 0, text: "上传中…", failed: false)
            do {
                if size >= StorageService.multipartThreshold {
                    try await uploadMultipart(
                        index: i,
                        tenantId: tenantId,
                        namespace: ns,
                        bucketName: bucket.name,
                        fileURL: fileURL,
                        totalSize: size
                    )
                } else {
                    try await service.uploadObject(
                        tenantId: tenantId,
                        namespace: ns,
                        bucketName: bucket.name,
                        objectName: fileURL.lastPathComponent,
                        fileURL: fileURL
                    )
                    markTask(i, percent: 100, text: "完成", failed: false, done: true)
                }
            } catch {
                if uploadCancelled {
                    markTask(i, percent: uploadTasks[i].percent, text: "已取消", failed: true)
                    break
                }
                markTask(i, percent: uploadTasks[i].percent, text: "失败", failed: true)
            }
            updateOverall(doneCount: i + 1, total: total)
        }
        uploadFinished = true
        uploadOverallPercent = 100
        if !uploadCancelled {
            await loadObjects(reset: true)
        }
    }

    private func uploadMultipart(
        index: Int,
        tenantId: Int64,
        namespace: String,
        bucketName: String,
        fileURL: URL,
        totalSize: Int64
    ) async throws {
        let objectName = fileURL.lastPathComponent
        let chunkSize = StorageService.chunkSize
        let contentType = mimeType(for: fileURL) ?? "application/octet-stream"
        let uploadId = try await service.initiateMultipart(
            tenantId: tenantId,
            namespace: namespace,
            bucketName: bucketName,
            objectName: objectName,
            contentType: contentType,
            totalSize: totalSize,
            chunkSize: chunkSize
        )
        activeUploadId = uploadId
        defer { activeUploadId = nil }

        let totalParts = Int(ceil(Double(totalSize) / Double(chunkSize)))
        var parts: [(partNum: Int, etag: String)] = []
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        for partNum in 1...max(totalParts, 1) {
            if uploadCancelled {
                try await service.abortMultipart(
                    tenantId: tenantId,
                    namespace: namespace,
                    bucketName: bucketName,
                    objectName: objectName,
                    uploadId: uploadId
                )
                throw APIError.serverMessage("已取消")
            }
            let offset = Int64(partNum - 1) * chunkSize
            let length = min(chunkSize, totalSize - offset)
            if length <= 0 { break }
            if #available(macOS 10.15.4, *) {
                try handle.seek(toOffset: UInt64(offset))
            } else {
                handle.seek(toFileOffset: UInt64(offset))
            }
            let data: Data
            if #available(macOS 10.15.4, *) {
                guard let d = try handle.read(upToCount: Int(length)) else {
                    throw APIError.serverMessage("读取文件失败")
                }
                data = d
            } else {
                data = handle.readData(ofLength: Int(length))
            }
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("oci-part-\(uploadId)-\(partNum).bin")
            try data.write(to: tmp, options: .atomic)
            defer { try? FileManager.default.removeItem(at: tmp) }

            let part = try await service.uploadPart(
                tenantId: tenantId,
                namespace: namespace,
                bucketName: bucketName,
                objectName: objectName,
                uploadId: uploadId,
                partNumber: partNum,
                chunkURL: tmp
            )
            parts.append(part)
            let pct = Int(Double(partNum) / Double(max(totalParts, 1)) * 100)
            markTask(index, percent: pct, text: "\(pct)%", failed: false)
        }

        try await service.commitMultipart(
            tenantId: tenantId,
            namespace: namespace,
            bucketName: bucketName,
            objectName: objectName,
            uploadId: uploadId,
            parts: parts
        )
        markTask(index, percent: 100, text: "完成", failed: false, done: true)
    }

    private func markTask(_ i: Int, percent: Int, text: String, failed: Bool, done: Bool = false) {
        guard uploadTasks.indices.contains(i) else { return }
        uploadTasks[i].percent = percent
        uploadTasks[i].statusText = text
        uploadTasks[i].failed = failed
        uploadTasks[i].done = done || (!failed && percent >= 100)
    }

    private func updateOverall(doneCount: Int, total: Int) {
        guard total > 0 else { return }
        uploadOverallPercent = min(100, Int(Double(doneCount) / Double(total) * 100))
    }

    private func mimeType(for url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "pdf": return "application/pdf"
        case "json": return "application/json"
        case "txt", "log", "md": return "text/plain"
        case "html", "htm": return "text/html"
        case "xml": return "application/xml"
        case "zip": return "application/zip"
        default: return nil
        }
    }

    func clearError() {
        errorText = nil
    }

    // MARK: - Helpers

    private func handleError(_ error: Error) {
        errorText = error.localizedDescription
        if case APIError.unauthorized = error { return }
        ToastCenter.shared.error(error.localizedDescription)
    }
}
