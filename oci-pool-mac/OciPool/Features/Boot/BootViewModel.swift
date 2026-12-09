import Foundation
import Combine
import AppKit

/// ViewModel for Web `/boot/fullBootList` — boot task list + actions.
@MainActor
final class BootViewModel: ObservableObject {

    @Published private(set) var rows: [BootTaskItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?

    /// 用户主动关闭错误横幅
    func clearError() { errorText = nil }
    /// 首次加载完成哨兵标记：首屏未完成前为 false，杜绝幽灵空态闪现
    @Published private(set) var hasLoadedOnce = false
    @Published var pageState = PageState(page: 0, size: 20)

    // Cascade filter: parent → region (tenantId for list = region id)
    @Published var parentTenants: [TenantRegionOption] = []
    @Published var regions: [TenantRegionOption] = []
    @Published var selectedParentId: String = ""
    @Published var selectedRegionId: String = ""
    @Published var filterTenantId: String? = nil
    @Published var namesHidden = true {
        didSet {
            if session.isPrivacyMasked != namesHidden {
                session.isPrivacyMasked = namesHidden
            }
        }
    }
    private var privacyCancellable: AnyCancellable?

    @Published var activeSheet: BootSheet?

    // Detail
    @Published private(set) var detailItems: [BootDetailItem] = []
    @Published private(set) var detailLoading = false
    @Published private(set) var detailParent: BootTaskItem?

    // Edit form
    @Published var editOcpu = "1"
    @Published var editMemory = "6"
    @Published var editDisk = "50"
    @Published var editLoopTime = "60"
    @Published var editDayGap = ""
    @Published var editPassword = ""
    @Published var formBusy = false
    @Published var formError: String?
    private var editingDetailId: Int64 = 0

    // Create config form（对齐 Web add_boot）
    @Published var createArchitecture = "ARM"
    @Published var createOcpu = "1"
    @Published var createMemory = "6"
    @Published var createDisk = "50"
    @Published var createLoopTime = "60"
    @Published var createCount = "1"
    @Published var createDayGap = ""
    @Published var createPassword = ""
    @Published var createImages: [TenantImageInfo] = []
    @Published var createOSList: [String] = []
    @Published var createSelectedOS = ""
    @Published var createVersions: [TenantImageInfo] = []
    @Published var createSelectedVersion = ""
    @Published var createImageId = ""
    @Published var createLoadingImages = false
    var createTenantId: Int64 = 0

    // Boot log（详情页下方内嵌，web full_machine_list.js openBootLogDrawer）
    @Published private(set) var bootLogLines: [BootLogLine] = []
    @Published private(set) var bootLogConnection: BootLogConnectionState = .disconnected
    @Published private(set) var bootLogLoadingHistory = false
    @Published var bootLogAutoScroll = true
    @Published private(set) var bootLogScrollToken = 0
    @Published private(set) var bootLogTaskId: Int64 = 0
    @Published private(set) var bootLogTitle = ""
    private var bootLogNextId = 1
    private var bootLogActive = false
    private var bootLogTaskRegex: NSRegularExpression?

    /// 当前日志面板是否正订阅该子任务
    func bootLogActiveIdMatches(_ id: Int64) -> Bool {
        bootLogActive && bootLogTaskId == id
    }

    private let session: AppSession
    private var service: BootService { BootService(baseURL: session.serverURL) }

    var hasActiveFilter: Bool {
        !selectedParentId.isEmpty || !selectedRegionId.isEmpty || (filterTenantId != nil && !(filterTenantId?.isEmpty ?? true))
    }

    var canQuery: Bool { !selectedRegionId.isEmpty || !selectedParentId.isEmpty }

    init(session: AppSession = .shared) {
        self.session = session
        self.namesHidden = session.isPrivacyMasked
        self.privacyCancellable = session.$isPrivacyMasked
            .receive(on: DispatchQueue.main)
            .sink { [weak self] masked in
                guard let self else { return }
                if self.namesHidden != masked { self.namesHidden = masked }
            }
    }

    // MARK: - Lifecycle

    func start() {
        isLoading = true
        Task {
            await loadParentTenants()
            if let pending = NavigationState.shared.takePendingBootFilter() {
                await applyPendingFilter(pending)
            } else {
                await reload()
            }
        }
    }

    /// 从租户详情跳入：预选租户/区域并过滤抢机任务
    func applyPendingFilter(_ filter: PendingTenantListFilter) async {
        selectedParentId = filter.parentTenantId
        selectedRegionId = filter.regionTenantId
        if !selectedRegionId.isEmpty {
            filterTenantId = selectedRegionId
        } else if !selectedParentId.isEmpty {
            filterTenantId = selectedParentId
        } else {
            filterTenantId = nil
        }
        pageState.page = 0
        if !selectedParentId.isEmpty {
            do {
                regions = try await service.listRegions(parentId: selectedParentId)
            } catch {
                regions = []
            }
        }
        await reload()
    }

    // MARK: - List

    func reload() async {
        isLoading = true
        errorText = nil
        defer {
            isLoading = false
            hasLoadedOnce = true
        }
        do {
            let resp = try await service.list(
                page: pageState.page,
                size: pageState.size,
                tenantId: filterTenantId
            )
            rows = resp.content
            pageState.apply(totalElements: resp.totalElements, totalPages: resp.totalPages)
            if resp.currentPage != pageState.page {
                pageState.page = resp.currentPage
            }
        } catch {
            rows = []
            errorText = error.localizedDescription
            if case APIError.unauthorized = error { return }
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    func onPageChange() {
        Task { await reload() }
    }

    // MARK: - Filter

    func loadParentTenants() async {
        do {
            // 对齐 Web 方案 B：按真实租户名 tenancyName A~Z 字母排序
            parentTenants = try await service.listParentTenants().sorted {
                let a = $0.tenancyName.isEmpty ? $0.userName : $0.tenancyName
                let b = $1.tenancyName.isEmpty ? $1.userName : $1.tenancyName
                return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
            }
        } catch {
            parentTenants = []
        }
    }

    func onParentChanged(_ parentId: String?) {
        errorText = nil // 切换主体第一时间清空上一个租户的报错
        selectedParentId = parentId ?? ""
        selectedRegionId = ""
        regions = []
        if selectedParentId.isEmpty {
            filterTenantId = nil
            pageState.page = 0
            rows = []
            isLoading = true
            Task { await reload() }
            return
        }
        // 切换租户时立即清空旧数据并同步置为 loading，拉取区域期间绝不进入空态！
        rows = []
        pageState.page = 0
        isLoading = true
        Task {
            do {
                let list = try await service.listRegions(parentId: selectedParentId)
                regions = list.sorted {
                    $0.region.localizedCaseInsensitiveCompare($1.region) == .orderedAscending
                }
                if regions.count == 1 {
                    selectedRegionId = regions[0].id
                    applyFilter() // 单区域自动联动查询！
                } else {
                    // 多区域租户：待用户选择区域
                    isLoading = false
                }
            } catch {
                regions = []
                isLoading = false
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func onRegionChanged(_ regionId: String?) {
        selectedRegionId = regionId ?? ""
        if !selectedRegionId.isEmpty {
            applyFilter()
        }
    }

    func applyFilter() {
        if !selectedRegionId.isEmpty {
            filterTenantId = selectedRegionId
        } else if !selectedParentId.isEmpty {
            filterTenantId = selectedParentId
        } else {
            filterTenantId = nil
        }
        pageState.page = 0
        rows = []
        isLoading = true
        Task { await reload() }
    }

    func resetFilter() {
        selectedParentId = ""
        selectedRegionId = ""
        regions = []
        filterTenantId = nil
        pageState.page = 0
        rows = []
        isLoading = true
        Task { await reload() }
    }

    // MARK: - Batch

    func batchStart() {
        Task {
            LoadingHUD.shared.begin()
            do {
                let n = try await service.offlineCount()
                guard AppAlert.confirm(
                    title: "批量启动",
                    message: "将启动全部未开机任务（当前约 \(n) 条），确定继续？"
                ) else {
                    LoadingHUD.shared.end()
                    return
                }
                try await service.batchStart()
                await reload()
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
            LoadingHUD.shared.end()
        }
    }

    func batchStop() {
        Task {
            LoadingHUD.shared.begin()
            do {
                let n = try await service.startingCount()
                guard AppAlert.confirm(
                    title: "停止全部运行中任务?",
                    message: "\(n) 个正在运行的任务将被停止，当前正在进行的抢机请求会完成后停止。",
                    confirmTitle: "全部停止"
                ) else {
                    LoadingHUD.shared.end()
                    return
                }
                try await service.batchStop()
                await reload()
                ToastCenter.shared.success("已停止全部运行中任务")
            } catch {
                ToastCenter.shared.error("停止失败: \(error.localizedDescription)")
            }
            LoadingHUD.shared.end()
        }
    }

    func batchResetFail() {
        // Web：重置所有任务统计（次数/失败/成功清零）+ requireText RESET
        guard let input = AppAlert.confirmRequireText(
            title: "重置所有任务统计?",
            message: "所有任务的抢机次数、失败数、成功数将被清零，且无法恢复。",
            requiredText: "RESET",
            placeholder: "输入 RESET 以确认",
            confirmTitle: "重置"
        ), input == "RESET" else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.batchInitFailCount()
                await reload()
                ToastCenter.shared.success("已重置所有任务统计")
            } catch {
                ToastCenter.shared.error("重置失败: \(error.localizedDescription)")
            }
            LoadingHUD.shared.end()
        }
    }

    // MARK: - Row actions

    func confirmStart(_ item: BootTaskItem) {
        guard BootActionAvailability(status: item.status).canStart else { return }
        guard AppAlert.confirm(title: "启动任务", message: "启动 \(item.displayTenant) · \(item.archText) 下未开机任务？") else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.startBoot(bootId: item.id)
                await reload()
                ToastCenter.shared.success("任务 \(item.displayTenant) 已启动")
            } catch {
                ToastCenter.shared.error("启动失败: \(error.localizedDescription)")
            }
            LoadingHUD.shared.end()
        }
    }

    func confirmStop(_ item: BootTaskItem) {
        guard BootActionAvailability(status: item.status).canStop else { return }
        guard AppAlert.confirm(title: "停止任务 \(item.displayTenant)?",
                               message: "已抢到的实例不会被删除，仅停止后续抢机尝试。",
                               confirmTitle: "停止") else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.stopBoot(bootId: item.id)
                await reload()
                ToastCenter.shared.success("任务 \(item.displayTenant) 已停止")
            } catch {
                ToastCenter.shared.error("停止失败: \(error.localizedDescription)")
            }
            LoadingHUD.shared.end()
        }
    }

    func confirmClone(_ item: BootTaskItem) {
        guard AppAlert.confirm(title: "克隆开机", message: "克隆一条新的抢机配置？") else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.cloneBoot(bootId: item.id)
                await reload()
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
            LoadingHUD.shared.end()
        }
    }

    func confirmDelete(_ item: BootTaskItem) {
        // Web：requireText = 租户名 + 确认按钮「永久删除」
        guard let input = AppAlert.confirmRequireText(
            title: "删除任务 \(item.displayTenant)?",
            message: "该任务将从队列中永久移除。已抢到的实例不会被删除。",
            requiredText: item.displayTenant,
            placeholder: "输入租户名以确认",
            confirmTitle: "永久删除"
        ), input == item.displayTenant else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.deleteBoot(bootId: item.id)
                await reload()
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
            LoadingHUD.shared.end()
        }
    }

    func confirmManual(_ item: BootTaskItem) {
        let actions = BootActionAvailability(status: item.status)
        guard actions.canStart || actions.canStop else { return }
        guard AppAlert.confirm(title: "手动抢机", message: "立即执行一次抢机尝试？") else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.manualBoot(bootId: item.id)
                AppAlert.info(title: "已提交", message: "手动抢机请求已提交")
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
            LoadingHUD.shared.end()
        }
    }

    /// 整页进入开机详情（非弹框）
    func openDetail(_ item: BootTaskItem) {
        stopBootLogStream(keepActive: false)
        detailParent = item
        detailItems = []
        Task { await loadDetail(item) }
    }

    func closeDetail() {
        stopBootLogStream(keepActive: false)
        detailParent = nil
        detailItems = []
    }

    func loadDetail(_ item: BootTaskItem) async {
        detailLoading = true
        defer { detailLoading = false }
        do {
            detailItems = try await service.bootDetail(bootId: item.id)
        } catch {
            detailItems = []
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    /// 工具栏「预开」：空白配置，租户在表单内选择（对齐 Web addBoot(null)）
    func openCreateBlank() {
        let blank = BootTaskItem()
        openAddConfig(blank)
        createTenantId = 0
    }

    func openAddConfig(_ item: BootTaskItem) {
        createTenantId = item.tenantId
        createArchitecture = item.architecture.isEmpty ? "ARM" : item.architecture.uppercased()
        if createArchitecture != "ARM" && createArchitecture != "AMD" && createArchitecture != "X86" {
            createArchitecture = "ARM"
        }
        createOcpu = item.ocpu > 0 ? "\(item.ocpu)" : "1"
        createMemory = item.memory > 0 ? "\(item.memory)" : "6"
        createDisk = item.disk > 0 ? "\(item.disk)" : "50"
        createLoopTime = item.loopTime > 0 ? "\(item.loopTime)" : "60"
        createCount = "1"
        createDayGap = item.dayGap
        createPassword = randomPassword()
        createImages = []
        createOSList = []
        createSelectedOS = ""
        createVersions = []
        createSelectedVersion = ""
        createImageId = ""
        formError = nil
        formBusy = false
        activeSheet = .createConfig(item)
        Task { await loadCreateImages() }
    }

    func onCreateArchitectureChanged(_ arch: String) {
        createArchitecture = arch
        Task { await loadCreateImages() }
    }

    func loadCreateImages() async {
        guard createTenantId > 0 else { return }
        createLoadingImages = true
        defer { createLoadingImages = false }
        do {
            let imgs = try await service.querySystemImages(
                tenantId: createTenantId,
                shapeType: createArchitecture
            )
            createImages = imgs
            let oss = Array(Set(imgs.map(\.operatingSystem))).sorted()
            createOSList = oss
            if let first = oss.first {
                applyCreateOS(first)
            } else {
                createSelectedOS = ""
                createVersions = []
                createSelectedVersion = ""
                createImageId = ""
            }
        } catch {
            createImages = []
            createOSList = []
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    func applyCreateOS(_ os: String) {
        createSelectedOS = os
        createVersions = TenantImageInfo.sortedByVersion(createImages.filter { $0.operatingSystem == os })
        if let v = createVersions.first {
            createSelectedVersion = v.operatingSystemVersion
            createImageId = v.imageId
        } else {
            createSelectedVersion = ""
            createImageId = ""
        }
    }

    func applyCreateVersion(_ ver: String) {
        createSelectedVersion = ver
        if let hit = createVersions.first(where: { $0.operatingSystemVersion == ver }) {
            createImageId = hit.imageId
        }
    }

    func submitCreateConfig() {
        guard createTenantId > 0 else {
            formError = "租户无效"
            return
        }
        guard !createImageId.isEmpty else {
            formError = "请选择系统镜像"
            return
        }
        let pwd = createPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pwd.isEmpty else {
            formError = "请填写 Root 密码"
            return
        }
        guard AppAlert.confirmOracleApiBootRisk() else { return }
        let fields: [String: String] = [
            "tenantId": "\(createTenantId)",
            "ocpu": createOcpu,
            "memory": createMemory,
            "disk": createDisk,
            "architecture": createArchitecture,
            "loopTime": createLoopTime,
            "instanceCount": createCount,
            "rootPassword": pwd,
            "imageId": createImageId,
            "operatingSystem": createSelectedOS,
            "operatingSystemVersion": createSelectedVersion,
            "dayGap": createDayGap,
            "notifyFlag": "NO",
            "cloudType": "1"
        ]
        Task {
            formBusy = true
            formError = nil
            do {
                try await service.saveBootInstance(fields: fields)
                activeSheet = nil
                ToastCenter.shared.success("抢机配置已创建")
                await reload()
            } catch {
                formError = error.localizedDescription
            }
            formBusy = false
        }
    }

    private func randomPassword(length: Int = 12) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#$%")
        return String((0..<length).map { _ in chars.randomElement()! })
    }

    // MARK: - Detail actions

    func toggleDetailStatus(_ d: BootDetailItem, start: Bool) {
        let actions = BootActionAvailability(status: d.status)
        guard start ? actions.canStart : actions.canStop else { return }
        let status = start ? 1 : 0
        let title = start ? "启动" : "停止"
        guard AppAlert.confirm(title: title, message: "确定\(title)该子任务？") else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.toggleStatus(id: d.id, status: status)
                if let parent = detailParent {
                    await loadDetail(parent)
                    await reload()
                }
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
            LoadingHUD.shared.end()
        }
    }

    func deleteDetail(_ d: BootDetailItem) {
        guard AppAlert.confirm(title: "删除子任务", message: "确定删除该条抢机配置？") else { return }
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.deleteBootDetail(bootId: d.id)
                if let parent = detailParent {
                    await loadDetail(parent)
                    await reload()
                }
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
            LoadingHUD.shared.end()
        }
    }

    func openEditDetail(_ d: BootDetailItem) {
        editingDetailId = d.id
        editOcpu = "\(max(d.ocpu, 1))"
        editMemory = "\(max(d.memory, 1))"
        editDisk = "\(max(d.disk, 1))"
        editLoopTime = "\(max(d.loopTime, 1))"
        editDayGap = d.dayGap
        editPassword = d.rootPassword
        formError = nil
        formBusy = false
        activeSheet = .editDetail(d)
    }

    func submitEditDetail() {
        guard let ocpu = Int(editOcpu), ocpu > 0,
              let memory = Int(editMemory), memory > 0,
              let disk = Int(editDisk), disk > 0,
              let loop = Int(editLoopTime), loop > 0 else {
            formError = "请填写有效的数值配置"
            return
        }
        let pwd = editPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pwd.isEmpty else {
            formError = "Root 密码不能为空"
            return
        }
        formBusy = true
        formError = nil
        let id = editingDetailId
        Task {
            LoadingHUD.shared.begin()
            do {
                try await service.updateBoot(
                    id: id,
                    ocpu: ocpu,
                    memory: memory,
                    disk: disk,
                    loopTime: loop,
                    rootPassword: pwd,
                    dayGap: editDayGap.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                activeSheet = nil
                if let parent = detailParent {
                    await loadDetail(parent)
                }
            } catch {
                formError = error.localizedDescription
                ToastCenter.shared.error(error.localizedDescription)
            }
            formBusy = false
            LoadingHUD.shared.end()
        }
    }

    func tenantLabel(_ t: TenantRegionOption) -> String {
        namesHidden ? t.maskedLabel : t.label
    }

    func regionLabel(_ r: TenantRegionOption) -> String {
        r.regionDropdownLabel
    }

    // MARK: - Boot log（详情页下方内嵌面板 + SSE，非弹框）

    /// 对齐 Web：按子任务 id 过滤 `TaskId=…` 日志流
    func openBootLog(for detail: BootDetailItem) {
        let title: String
        if let p = detailParent {
            let name = namesHidden ? p.maskedTenant : p.displayTenant
            title = "\(name) · \(detail.osText)"
        } else {
            title = detail.osText
        }
        openBootLog(taskId: detail.id, title: title)
    }

    /// 列表组入口：进详情整页，并用组 bootId 拉日志
    func openBootLog(for task: BootTaskItem) {
        if detailParent?.id != task.id {
            detailParent = task
            detailItems = []
            Task { await loadDetail(task) }
        }
        openBootLog(taskId: task.id, title: "\(task.displayTenant) · \(task.archText)")
    }

    func openBootLog(taskId: Int64, title: String) {
        stopBootLogStream(keepActive: true)
        bootLogTaskId = taskId
        bootLogTitle = title
        bootLogLines = []
        bootLogNextId = 1
        bootLogConnection = .disconnected
        bootLogActive = true
        let escaped = NSRegularExpression.escapedPattern(for: "\(taskId)")
        // web: /[Tt]ask[Ii]d\s*[=:：]\s*{id}(?![0-9])/
        bootLogTaskRegex = try? NSRegularExpression(
            pattern: "[Tt]ask[Ii]d\\s*[=:：]\\s*\(escaped)(?![0-9])",
            options: []
        )
        Task { await loadBootLogHistoryAndConnect() }
    }

    func closeBootLog() {
        stopBootLogStream(keepActive: false)
    }

    /// 离开详情页时停 SSE
    func stopBootLogIfLeaving() {
        guard bootLogActive || bootLogConnection != .disconnected else { return }
        stopBootLogStream(keepActive: false)
    }

    func clearBootLog() {
        bootLogLines = []
    }

    func reconnectBootLog() {
        guard bootLogActive, bootLogTaskId > 0 else { return }
        Task { await connectBootLogStream() }
    }

    private func stopBootLogStream(keepActive: Bool) {
        bootLogActive = keepActive
        OpenLogsSSEClient.shared.stop(notify: false)
        bootLogConnection = .disconnected
        if !keepActive {
            bootLogTaskId = 0
            bootLogTitle = ""
            bootLogTaskRegex = nil
            bootLogLines = []
        }
    }

    private func loadBootLogHistoryAndConnect() async {
        bootLogLoadingHistory = true
        defer { bootLogLoadingHistory = false }
        do {
            let lines = try await service.fetchBootLogHistory(lines: 400)
            var built: [BootLogLine] = []
            for line in lines {
                guard matchesBootLogTask(line) else { continue }
                let id = bootLogNextId
                bootLogNextId += 1
                built.append(BootLogLine.make(id: id, raw: line))
            }
            if built.count > 1000 {
                built = Array(built.suffix(1000))
            }
            bootLogLines = built
            if bootLogAutoScroll { bootLogScrollToken += 1 }
        } catch {
            // 历史失败不阻断 SSE
            ToastCenter.shared.error("加载历史日志失败：\(error.localizedDescription)")
        }
        guard bootLogActive else { return }
        await connectBootLogStream()
    }

    private func connectBootLogStream() async {
        guard bootLogActive else { return }
        bootLogConnection = .connecting
        let req: URLRequest
        do {
            req = try service.bootLogStreamRequest()
        } catch {
            bootLogConnection = .disconnected
            ToastCenter.shared.error(error.localizedDescription)
            return
        }
        // Strong capture：与 OpenLogsViewModel 一致，页面生命周期内由 ViewModel 持有
        OpenLogsSSEClient.shared.start(
            request: req,
            onOpen: {
                DispatchQueue.main.async {
                    self.bootLogConnection = .connected
                }
            },
            onLine: { line in
                DispatchQueue.main.async {
                    self.appendBootLogLine(line)
                }
            },
            onClose: { _ in
                DispatchQueue.main.async {
                    if self.bootLogActive {
                        self.bootLogConnection = .disconnected
                    }
                }
            }
        )
    }

    private func matchesBootLogTask(_ text: String) -> Bool {
        guard let re = bootLogTaskRegex else { return true }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return re.firstMatch(in: text, options: [], range: range) != nil
    }

    private func appendBootLogLine(_ raw: String) {
        guard bootLogActive else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard matchesBootLogTask(trimmed) else { return }
        let id = bootLogNextId
        bootLogNextId += 1
        var next = bootLogLines
        next.append(BootLogLine.make(id: id, raw: trimmed))
        if next.count > 1000 {
            next.removeFirst(next.count - 1000)
        }
        bootLogLines = next
        if bootLogAutoScroll {
            bootLogScrollToken += 1
        }
    }

    func copyBootLog() {
        let text = bootLogLines.map(\.text).joined(separator: "\n")
        guard !text.isEmpty else {
            ToastCenter.shared.error("暂无日志")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastCenter.shared.success("日志已复制")
    }

    func copyPassword(_ pwd: String) {
        let p = pwd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else {
            ToastCenter.shared.error("无密码")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(p, forType: .string)
        ToastCenter.shared.success("密码已复制")
    }
}
