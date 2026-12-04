import Foundation
import AppKit

/// OCI 容器镜像仓库 (OCIR) 状态管理 ViewModel
@MainActor
final class RegistryViewModel: ObservableObject {

    @Published var parentTenants: [TenantRegionOption] = []
    @Published var selectedTenantId: String = ""

    @Published private(set) var loading = false
    @Published private(set) var errorText: String?
    @Published private(set) var overview: RegistryOverview?

    @Published var repoSearch = ""
    @Published var visibilityFilter: RegistryVisibilityFilter = .all
    @Published private(set) var selectedRepo: RegistryRepositoryItem?

    @Published private(set) var imagesLoading = false
    @Published private(set) var imagesError: String?
    @Published private(set) var images: [RegistryImageItem] = []
    @Published var imageSearch = ""

    @Published private(set) var configSaving = false
    @Published var activeSheet: RegistrySheet?

    // 新建仓库表单
    @Published var newRepoName = ""
    @Published var newRepoPublic = false
    @Published var newRepoImmutable = false
    @Published var newRepoReadme = ""
    @Published var formBusy = false
    @Published var formError: String?

    // 镜像详情
    @Published private(set) var detailLoading = false
    @Published private(set) var imageDetail: RegistryImageDetail?

    private let session: AppSession
    private var service: RegistryService { RegistryService(baseURL: session.serverURL) }

    init(session: AppSession = .shared) {
        self.session = session
    }

    var tenantIdValue: Int64? { Int64(selectedTenantId) }

    var filteredRepos: [RegistryRepositoryItem] {
        let list = overview?.repositories ?? []
        let kw = repoSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return list.filter { repo in
            switch visibilityFilter {
            case .all: break
            case .privateOnly: if repo.isPublic { return false }
            case .publicOnly: if !repo.isPublic { return false }
            }
            if kw.isEmpty { return true }
            return repo.displayName.lowercased().contains(kw) || repo.id.lowercased().contains(kw)
        }
    }

    var filteredImages: [RegistryImageItem] {
        let kw = imageSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if kw.isEmpty { return images }
        return images.filter {
            $0.version.lowercased().contains(kw)
                || $0.digest.lowercased().contains(kw)
                || $0.displayName.lowercased().contains(kw)
        }
    }

    var previewCreateUri: String {
        let ep = (overview?.registryEndpoint.isEmpty == false) ? overview!.registryEndpoint : "<region-key>.ocir.io"
        let ns = (overview?.namespace.isEmpty == false) ? overview!.namespace : "<namespace>"
        let name = newRepoName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(ep)/\(ns)/\(name.isEmpty ? "app/backend" : name)"
    }

    var guideRepoPath: String {
        if let fp = selectedRepo?.fullPath, !fp.isEmpty { return fp }
        let ep = (overview?.registryEndpoint.isEmpty == false) ? overview!.registryEndpoint : "<region-key>.ocir.io"
        let ns = (overview?.namespace.isEmpty == false) ? overview!.namespace : "<namespace>"
        return "\(ep)/\(ns)/my-app"
    }

    var dockerLoginCommand: String {
        let ep = (overview?.registryEndpoint.isEmpty == false) ? overview!.registryEndpoint : "<region-key>.ocir.io"
        let ns = (overview?.namespace.isEmpty == false) ? overview!.namespace : "<namespace>"
        return "docker login \(ep) -u '\(ns)/<iam-username>'"
    }

    func tenantLabel(_ t: TenantRegionOption) -> String {
        let base = t.tenancyName.isEmpty ? "#\(t.id)" : t.tenancyName
        if !t.region.isEmpty { return "\(base) (\(t.region))" }
        return base
    }

    func start() {
        Task { await loadTenantsAndConsumePending() }
    }

    func consumePendingTenantJump() {
        guard let pending = NavigationState.shared.takePendingRegistryTenantId() else { return }
        let nextId = "\(pending)"
        if selectedTenantId != nextId {
            selectedTenantId = nextId
            Task { await loadOverview(preserveSelection: false) }
        }
    }

    func loadTenantsAndConsumePending(refresh: Bool = false) async {
        let pending = NavigationState.shared.takePendingRegistryTenantId()
        do {
            let list = try await service.listParentTenants()
            parentTenants = list.sorted { tenantLabel($0).localizedCaseInsensitiveCompare(tenantLabel($1)) == .orderedAscending }
        } catch {
            parentTenants = []
        }
        if let pending = pending {
            selectedTenantId = "\(pending)"
        } else if selectedTenantId.isEmpty, let first = parentTenants.first {
            selectedTenantId = first.id
        }
        if !selectedTenantId.isEmpty {
            await loadOverview(preserveSelection: false, refresh: refresh)
        }
    }

    func onTenantChanged(_ id: String?) {
        let next = id ?? ""
        guard next != selectedTenantId else { return }
        selectedTenantId = next
        selectedRepo = nil
        images = []
        imageSearch = ""
        overview = nil
        errorText = nil
        if !next.isEmpty {
            Task { await loadOverview(preserveSelection: false) }
        }
    }

    func reloadAll(refresh: Bool = false) async {
        if parentTenants.isEmpty {
            await loadTenantsAndConsumePending(refresh: refresh)
        } else {
            await loadOverview(preserveSelection: true, refresh: refresh)
        }
    }

    func loadOverview(preserveSelection: Bool = true, preferredRepoId: String? = nil, refresh: Bool = false) async {
        guard let tid = tenantIdValue else {
            overview = nil
            selectedRepo = nil
            images = []
            return
        }
        loading = true
        errorText = nil
        let prevId = preferredRepoId ?? (preserveSelection ? selectedRepo?.id : nil)
        defer { loading = false }

        do {
            let data = try await service.getOverview(tenantId: tid, refresh: refresh)
            overview = data
            if let pid = prevId, let found = data.repositories.first(where: { $0.id == pid }) {
                selectedRepo = found
                await loadImages(for: found, refresh: refresh)
            } else if let first = data.repositories.first {
                selectedRepo = first
                await loadImages(for: first, refresh: refresh)
            } else {
                selectedRepo = nil
                images = []
            }
        } catch {
            overview = nil
            selectedRepo = nil
            images = []
            errorText = error.localizedDescription
        }
    }

    func selectRepo(_ repo: RegistryRepositoryItem) {
        guard selectedRepo?.id != repo.id else { return }
        selectedRepo = repo
        imageSearch = ""
        Task { await loadImages(for: repo) }
    }

    func loadImages(for repo: RegistryRepositoryItem? = nil, refresh: Bool = false) async {
        guard let tid = tenantIdValue, let target = repo ?? selectedRepo else {
            images = []
            return
        }
        imagesLoading = true
        imagesError = nil
        defer { imagesLoading = false }
        do {
            images = try await service.listImages(
                tenantId: tid,
                repositoryId: target.id,
                repositoryName: target.displayName,
                namespace: target.namespace.isEmpty ? overview?.namespace : target.namespace,
                refresh: refresh
            )
        } catch {
            images = []
            imagesError = error.localizedDescription
        }
    }

    func toggleAutoCreateOnFirstPush(_ enabled: Bool) {
        guard let tid = tenantIdValue, !configSaving else { return }
        configSaving = true
        Task {
            defer { configSaving = false }
            do {
                try await service.updateConfiguration(tenantId: tid, isRepositoryCreatedOnFirstPush: enabled)
                if var ov = overview {
                    ov.isRepositoryCreatedOnFirstPush = enabled
                    overview = ov
                }
                ToastCenter.shared.success(enabled ? "已开启首次推送自动建仓" : "已关闭首次推送自动建仓")
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func openCreateRepoSheet() {
        guard tenantIdValue != nil else {
            ToastCenter.shared.error("请先选择 OCI 租户")
            return
        }
        newRepoName = ""
        newRepoPublic = false
        newRepoImmutable = false
        newRepoReadme = ""
        formError = nil
        activeSheet = .createRepo
    }

    func submitCreateRepo() {
        guard let tid = tenantIdValue, !formBusy else { return }
        let name = newRepoName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.isEmpty {
            formError = "请输入仓库名称"
            return
        }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                let created = try await service.createRepository(
                    tenantId: tid,
                    displayName: name,
                    isPublic: newRepoPublic,
                    isImmutable: newRepoImmutable,
                    readmeContent: newRepoReadme
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 已创建容器仓库 \(created.displayName)")
                await loadOverview(preserveSelection: false, preferredRepoId: created.id)
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func toggleVisibility(for repo: RegistryRepositoryItem) {
        guard let tid = tenantIdValue else { return }
        let targetPublic = !repo.isPublic
        let title = targetPublic ? "将仓库切换为公开" : "将仓库切换为私有"
        let msg = targetPublic
            ? "确定将仓库「\(repo.displayName)」设为公开？任何人均可通过地址匿名拉取镜像。"
            : "确定将仓库「\(repo.displayName)」设为私有？切换后需要有效 Auth Token 才能拉取。"
        guard AppAlert.confirm(
            title: title,
            message: msg,
            confirmTitle: targetPublic ? "设为公开" : "设为私有",
            style: targetPublic ? .critical : .informational
        ) else { return }

        Task {
            do {
                _ = try await service.updateRepository(
                    tenantId: tid,
                    repositoryId: repo.id,
                    isPublic: targetPublic,
                    isImmutable: nil
                )
                ToastCenter.shared.success("✓ 已更新仓库可见性")
                await loadOverview(preserveSelection: true, preferredRepoId: repo.id)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func deleteRepo(_ repo: RegistryRepositoryItem) {
        guard let tid = tenantIdValue else { return }
        guard AppAlert.confirm(
            title: "删除容器镜像仓库",
            message: "确定永久删除仓库「\(repo.displayName)」及其下全部镜像标签？此操作不可恢复。",
            confirmTitle: "删除",
            style: .critical
        ) else { return }

        Task {
            do {
                try await service.deleteRepository(tenantId: tid, repositoryId: repo.id)
                ToastCenter.shared.warn("✓ 已删除仓库 \(repo.displayName)")
                await loadOverview(preserveSelection: false)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func openImageDetail(_ image: RegistryImageItem) {
        guard let tid = tenantIdValue else { return }
        imageDetail = nil
        detailLoading = true
        activeSheet = .imageDetail
        Task {
            defer { detailLoading = false }
            do {
                imageDetail = try await service.getImageDetail(
                    tenantId: tid,
                    imageId: image.id,
                    pullReference: image.pullReference
                )
            } catch {
                activeSheet = nil
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func deleteImage(_ image: RegistryImageItem) {
        guard let tid = tenantIdValue else { return }
        let label = image.version.isEmpty ? image.shortDigest : image.version
        guard AppAlert.confirm(
            title: "删除容器镜像",
            message: "确定永久删除镜像「\(label)」？",
            confirmTitle: "删除",
            style: .critical
        ) else { return }

        Task {
            do {
                try await service.deleteImage(tenantId: tid, imageId: image.id)
                ToastCenter.shared.warn("✓ 已删除镜像 \(label)")
                await loadOverview(preserveSelection: true, preferredRepoId: selectedRepo?.id)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func copyText(_ text: String, tip: String = "已复制到剪贴板") {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastCenter.shared.success("✓ \(tip)")
    }

    func clearError() {
        errorText = nil
    }
}
