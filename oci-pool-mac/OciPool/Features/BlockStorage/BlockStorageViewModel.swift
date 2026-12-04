import Foundation

/// OCI 块存储与快照 ViewModel
@MainActor
final class BlockStorageViewModel: ObservableObject {

    @Published var parentTenants: [TenantRegionOption] = []
    @Published var selectedTenantId: String = ""

    @Published private(set) var loading = false
    @Published private(set) var errorText: String?
    @Published private(set) var overview: BlockStorageOverview?

    @Published var activeTab: BlockStorageTab = .blockVolumes
    @Published var search = ""
    @Published var activeSheet: BlockStorageSheet?

    // 表单公共状态
    @Published var formBusy = false
    @Published var formError: String?

    // 新建/恢复数据盘表单
    @Published var newVolAd = ""
    @Published var newVolName = ""
    @Published var newVolSizeText = "50"
    @Published var newVolVpusText = "10"
    @Published var restoreFromBackupId = ""
    @Published var restoreFromBackupLabel = ""

    // 扩容/调优表单
    @Published var editTargetId = ""
    @Published var editTargetName = ""
    @Published var editSizeText = "50"
    @Published var editVpusText = "10"

    // 挂载表单
    @Published var attachTargetVolume: BlockVolumeItem?
    @Published var attachInstanceId = ""
    @Published var attachReadOnly = false
    @Published var attachShareable = false

    // 创建快照表单
    @Published var backupTargetId = ""
    @Published var backupTargetLabel = ""
    @Published var backupName = ""
    @Published var backupType = "INCREMENTAL"

    // 跨区复制表单
    @Published var copyBackupItem: BlockBackupItem?
    @Published var copyDestinationRegion = ""
    @Published var copyDisplayName = ""

    private let session: AppSession
    private var service: BlockStorageService { BlockStorageService(baseURL: session.serverURL) }

    init(session: AppSession = .shared) {
        self.session = session
    }

    var tenantIdValue: Int64? { Int64(selectedTenantId) }
    var canManage: Bool { overview?.canManage ?? false }
    var canDeleteBoot: Bool { overview?.canDeleteBootVolume ?? false }

    func tenantLabel(_ t: TenantRegionOption) -> String {
        let base = t.tenancyName.isEmpty ? "#\(t.id)" : t.tenancyName
        return t.region.isEmpty ? base : "\(base) (\(t.region))"
    }

    var filteredBlockVolumes: [BlockVolumeItem] {
        let list = overview?.blockVolumes ?? []
        let kw = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return list }
        return list.filter {
            $0.displayName.lowercased().contains(kw)
                || $0.availabilityDomain.lowercased().contains(kw)
                || $0.attachedInstanceName.lowercased().contains(kw)
        }
    }

    var filteredBootVolumes: [BootVolumeItem] {
        let list = overview?.bootVolumes ?? []
        let kw = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return list }
        return list.filter {
            $0.displayName.lowercased().contains(kw)
                || $0.availabilityDomain.lowercased().contains(kw)
                || $0.attachedInstanceName.lowercased().contains(kw)
        }
    }

    var filteredBootBackups: [BlockBackupItem] { filterBackups(overview?.bootVolumeBackups ?? []) }
    var filteredVolumeBackups: [BlockBackupItem] { filterBackups(overview?.volumeBackups ?? []) }

    private func filterBackups(_ list: [BlockBackupItem]) -> [BlockBackupItem] {
        let kw = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return list }
        return list.filter {
            $0.displayName.lowercased().contains(kw) || $0.sourceVolumeName.lowercased().contains(kw)
        }
    }

    func start() {
        Task { await loadTenantsAndConsumePending() }
    }

    func consumePendingTenantJump() {
        guard let pending = NavigationState.shared.takePendingBlockStorageTenantId() else { return }
        let nextId = "\(pending)"
        if selectedTenantId != nextId {
            selectedTenantId = nextId
            Task { await loadOverview() }
        }
    }

    func loadTenantsAndConsumePending(refresh: Bool = false) async {
        let pending = NavigationState.shared.takePendingBlockStorageTenantId()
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
            await loadOverview(refresh: refresh)
        }
    }

    func onTenantChanged(_ id: String?) {
        let next = id ?? ""
        guard next != selectedTenantId else { return }
        selectedTenantId = next
        overview = nil
        errorText = nil
        if !next.isEmpty {
            Task { await loadOverview() }
        }
    }

    func reloadAll(refresh: Bool = false) async {
        if parentTenants.isEmpty {
            await loadTenantsAndConsumePending(refresh: refresh)
        } else {
            await loadOverview(refresh: refresh)
        }
    }

    func loadOverview(refresh: Bool = false) async {
        guard let tid = tenantIdValue else {
            overview = nil
            return
        }
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            overview = try await service.getOverview(tenantId: tid, refresh: refresh)
        } catch {
            overview = nil
            errorText = error.localizedDescription
        }
    }

    // MARK: - Actions

    func openCreateVolume(fromBackup: BlockBackupItem? = nil) {
        guard let ov = overview else { return }
        newVolAd = ov.availabilityDomains.first ?? ""
        newVolName = fromBackup != nil ? "\(fromBackup!.displayName)-restored" : ""
        newVolSizeText = "\(max(50, fromBackup?.sizeInGBs ?? 50))"
        newVolVpusText = "10"
        restoreFromBackupId = fromBackup?.id ?? ""
        restoreFromBackupLabel = fromBackup?.displayName ?? ""
        formError = nil
        activeSheet = .createVolume
    }

    func submitCreateVolume() {
        guard let tid = tenantIdValue, !formBusy else { return }
        guard !newVolAd.isEmpty else { formError = "请选择可用性域"; return }
        let size = Int64(newVolSizeText.trimmingCharacters(in: .whitespaces)) ?? 50
        let vpus = Int64(newVolVpusText.trimmingCharacters(in: .whitespaces)) ?? 10
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                try await service.createBlockVolume(
                    tenantId: tid,
                    compartmentId: overview?.rootCompartmentId,
                    availabilityDomain: newVolAd,
                    displayName: newVolName.trimmingCharacters(in: .whitespacesAndNewlines),
                    sizeInGBs: size,
                    vpusPerGB: vpus,
                    volumeBackupId: restoreFromBackupId.isEmpty ? nil : restoreFromBackupId
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 已提交创建数据盘请求")
                await loadOverview()
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func openEditVolume(id: String, name: String, size: Int64, vpus: Int64, isBoot: Bool) {
        editTargetId = id
        editTargetName = name
        editSizeText = "\(size)"
        editVpusText = "\(vpus)"
        formError = nil
        activeSheet = .editVolume(isBoot: isBoot)
    }

    func submitEditVolume(isBoot: Bool) {
        guard let tid = tenantIdValue, !formBusy else { return }
        let size = Int64(editSizeText.trimmingCharacters(in: .whitespaces)) ?? 50
        let vpus = Int64(editVpusText.trimmingCharacters(in: .whitespaces)) ?? 10
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                try await service.updateVolume(
                    tenantId: tid,
                    volumeId: editTargetId,
                    isBoot: isBoot,
                    displayName: editTargetName.trimmingCharacters(in: .whitespacesAndNewlines),
                    sizeInGBs: size,
                    vpusPerGB: vpus
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 已更新卷属性")
                await loadOverview()
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func openAttachVolume(_ vol: BlockVolumeItem) {
        attachTargetVolume = vol
        let candidates = attachCandidateInstances(for: vol)
        attachInstanceId = candidates.first?.id ?? ""
        attachReadOnly = false
        attachShareable = false
        formError = nil
        activeSheet = .attachVolume
    }

    func attachCandidateInstances(for vol: BlockVolumeItem?) -> [BlockStorageInstanceOption] {
        let all = overview?.instances ?? []
        guard let ad = vol?.availabilityDomain, !ad.isEmpty else { return all }
        let matched = all.filter { $0.availabilityDomain == ad }
        return matched.isEmpty ? all : matched
    }

    func submitAttachVolume() {
        guard let tid = tenantIdValue, let vol = attachTargetVolume, !formBusy else { return }
        guard !attachInstanceId.isEmpty else { formError = "请选择目标计算实例"; return }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                try await service.attachVolume(
                    tenantId: tid,
                    volumeId: vol.id,
                    instanceId: attachInstanceId,
                    isReadOnly: attachReadOnly,
                    isShareable: attachShareable
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 已提交半虚拟化挂载请求")
                await loadOverview()
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func detachVolume(_ vol: BlockVolumeItem) {
        guard let tid = tenantIdValue, !vol.attachmentId.isEmpty else { return }
        guard AppAlert.confirm(
            title: "卸载数据盘",
            message: "确定将「\(vol.displayName)」从实例「\(vol.attachedInstanceName)」卸载？",
            confirmTitle: "卸载",
            style: .critical
        ) else { return }
        Task {
            do {
                try await service.detachVolume(tenantId: tid, attachmentId: vol.attachmentId)
                ToastCenter.shared.success("✓ 已提交卸载数据盘请求")
                await loadOverview()
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func deleteBlockVolume(_ vol: BlockVolumeItem) {
        guard let tid = tenantIdValue else { return }
        guard AppAlert.confirm(
            title: "删除独立数据盘",
            message: "确定永久删除数据盘「\(vol.displayName)」？此操作不可恢复。",
            confirmTitle: "删除",
            style: .critical
        ) else { return }
        Task {
            do {
                try await service.deleteBlockVolume(tenantId: tid, volumeId: vol.id)
                ToastCenter.shared.warn("✓ 已提交删除数据盘请求")
                await loadOverview()
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func deleteBootVolume(_ bv: BootVolumeItem) {
        guard let tid = tenantIdValue else { return }
        guard AppAlert.confirm(
            title: "删除引导卷",
            message: "确定永久删除游离引导卷「\(bv.displayName)」？删除后无法恢复。",
            confirmTitle: "删除",
            style: .critical
        ) else { return }
        Task {
            do {
                try await service.deleteBootVolume(tenantId: tid, bootVolumeId: bv.id)
                ToastCenter.shared.warn("✓ 已提交删除引导卷请求")
                await loadOverview()
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func openCreateBackup(id: String, name: String, isBoot: Bool) {
        backupTargetId = id
        backupTargetLabel = name
        backupName = "\(name)-snap"
        backupType = "INCREMENTAL"
        formError = nil
        activeSheet = .createBackup(isBoot: isBoot)
    }

    func submitCreateBackup(isBoot: Bool) {
        guard let tid = tenantIdValue, !formBusy else { return }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                try await service.createBackup(
                    tenantId: tid,
                    volumeId: backupTargetId,
                    isBoot: isBoot,
                    displayName: backupName.trimmingCharacters(in: .whitespacesAndNewlines),
                    type: backupType
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 已提交创建快照任务")
                await loadOverview()
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func deleteBackup(_ item: BlockBackupItem) {
        guard let tid = tenantIdValue else { return }
        guard AppAlert.confirm(
            title: "删除快照备份",
            message: "确定永久删除快照「\(item.displayName)」？",
            confirmTitle: "删除",
            style: .critical
        ) else { return }
        Task {
            do {
                try await service.deleteBackup(tenantId: tid, backupId: item.id, isBoot: item.isBoot)
                ToastCenter.shared.warn("✓ 已删除快照备份")
                await loadOverview()
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func openCopyBackup(_ item: BlockBackupItem) {
        copyBackupItem = item
        let others = (overview?.subscribedRegions ?? []).filter { $0.regionName != overview?.region }
        let candidates = others.isEmpty ? (overview?.subscribedRegions ?? []) : others
        copyDestinationRegion = candidates.first?.regionName ?? ""
        copyDisplayName = "\(item.displayName)-copy"
        formError = nil
        activeSheet = .copyBackup(isBoot: item.isBoot)
    }

    func submitCopyBackup(isBoot: Bool) {
        guard let tid = tenantIdValue, let item = copyBackupItem, !formBusy else { return }
        guard !copyDestinationRegion.isEmpty else { formError = "请选择目标订阅区域"; return }
        formBusy = true
        formError = nil
        Task {
            defer { formBusy = false }
            do {
                try await service.copyBackup(
                    tenantId: tid,
                    backupId: item.id,
                    isBoot: isBoot,
                    destinationRegion: copyDestinationRegion,
                    displayName: copyDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                activeSheet = nil
                ToastCenter.shared.success("✓ 已提交跨区复制到 \(copyDestinationRegion)")
                await loadOverview()
            } catch {
                formError = error.localizedDescription
            }
        }
    }

    func clearError() { errorText = nil }
}
