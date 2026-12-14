import Foundation
import Combine
import AppKit

/// ViewModel for Web `/tenants/list` — same role as RegionsViewModel / DashboardViewModel.
@MainActor
final class TenantsViewModel: ObservableObject {
    @Published private(set) var rows: [TenantItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?

    /// 用户主动关闭错误横幅
    func clearError() { errorText = nil }
    /// 首次加载完成哨兵标记：首屏未加载完成前为 false，杜绝幽灵空态闪现
    @Published private(set) var hasLoadedOnce = false
    @Published var pageState = PageState(page: 0, size: 20)
    @Published var searchText = ""
    @Published var namesHidden = true {
        didSet {
            if session.isPrivacyMasked != namesHidden {
                session.isPrivacyMasked = namesHidden
            }
            if detailNamesHidden != namesHidden {
                detailNamesHidden = namesHidden
            }
        }
    }
    @Published var activeSheet: TenantSheet?

    // Add form
    @Published var addConfigText = ""
    @Published var addUserName = ""
    @Published var addTenantId = ""
    @Published var addFingerprint = ""
    @Published var addTenancy = ""
    @Published var addRegion = ""
    @Published var addKeyFileURL: URL?
    @Published var addParsedCount = 0
    @Published var formError: String?
    @Published var addImportRestrictedMode = false
    @Published var editingManagedTenant: TenantItem? = nil
    @Published var permCatalog: [OciPermissionItem] = OciPermissionCatalogData.fallbackItems
    @Published var selectedPermissions: [String] = OciPermissionCatalogData.defaultOpsCodes
    @Published var managedUserName: String = "oci-pool-operator"
    @Published var scopeAllUsers: Bool = true
    @Published var scopeResetUsersText: String = ""
    @Published var scopeManageGroupsText: String = ""
    @Published var showPermissionDetails: Bool = false

    // Generic edit
    @Published var editText = ""

    // Users (full page)
    @Published var userManageParent: TenantItem?
    @Published var userManageLoading = false
    @Published var userTab: TenantUserTab = .users
    @Published var users: [TenantOracleUser] = []
    @Published var groups: [TenantOciGroup] = []
    @Published var newUsername = ""
    @Published var newEmail = ""
    @Published var newGroupId = ""
    @Published var showAddUser = false
    @Published var useEmailAsUsername = false
    // OCI User API keys & IAM Credentials Workbench
    @Published var apiKeysUser: TenantOracleUser?
    @Published var apiKeys: [TenantOciUserApiKey] = []
    @Published var apiKeysLoading = false
    @Published var apiKeysError: String?
    @Published var revokingApiKeyFingerprint: String?
    @Published var credSubTab: TenantCredSubTab = .apiKeys
    @Published var credSummary: TenantUserCredentialsSummary?
    @Published var credLoading = false
    @Published var credError: String?
    @Published var credBusy = false
    @Published var showCreateApiKey = false
    @Published var newApiKeyPublicPem = ""
    @Published var newSecretKeyName = ""
    @Published var newAuthTokenDesc = ""
    @Published var capDraft = TenantUserCapabilities()
    @Published var oneTimeSecretPayload: TenantOneTimeSecretPayload?
    // IAM Policy Audit
    @Published var policiesAudit: TenantPoliciesAuditResult?
    @Published var policiesLoading = false
    @Published var policiesError: String?
    @Published var policySearch = ""
    // Password policy
    @Published var showPasswordPolicy = false
    @Published var policyEnableExpiry = false
    @Published var policyExpiryDays = "120"
    @Published var policyInfoLines: [String] = []
    @Published var policyList: [TenantPasswordPolicy] = []
    @Published var policyLoading = false
    // Notifications
    @Published var notifyEmails: [String] = []
    @Published var notifyEmailsLoading = false
    @Published var showAddNotify = false
    @Published var newNotifyEmail = ""
    // MFA
    @Published var mfaLoading = false
    @Published var mfaStatusText = "加载中…"
    @Published var mfaEmailEnabled = false
    @Published var mfaDetailLines: [String] = []

    // Traffic
    @Published var trafficThreshold = ""
    @Published var trafficAutoShutdown = false
    @Published var trafficStats = true

    // Audit (full page, not sheet) — OCI token 游标分页 + 「加载更多」追加模式
    // 依据 UI_STANDARD.md 第四章 4.3/4.4：游标接口不得使用页码条 / 跳页框 / 「共 N 条」。
    @Published var auditParent: TenantItem?
    @Published var auditPageItems: [TenantAuditLogEntry] = []
    @Published var auditStart = ""
    @Published var auditEnd = ""
    /// 首屏加载中（骨架屏）
    @Published var auditLoading = false
    /// 「加载更多」进行中（仅尾部追加，已有行保留）
    @Published var auditLoadingMore = false
    @Published var auditError: String?
    /// 是否还有下一页（nextToken 非空）
    @Published var auditHasMore = false
    /// 后端标记为演示数据（MODERN_UI_MOCK_DATA=true 且真实查询为空或失败）
    @Published var auditMock = false

    /// 下一页 token —— 游标分页的唯一状态（原先四个字典 + 序号累加循环已收敛至此）
    private var auditNextToken: String?
    /// 已加载行数上限，防止无限追加拖垮界面
    private let auditRowLimit = 2000
    /// 与后端一致的区间上限
    private static let auditMaxRangeDays = 90

    // Email
    @Published var emailDomain = ""
    @Published var emailInfo: String = ""
    @Published var emailEnabled = false
    @Published var emailTestAddress = ""
    @Published var emailViewOnly = false

    // Social
    @Published var socialItems: [TenantSocialItem] = []
    @Published var socialTypes: [String] = []

    // 护盾快捷代理配置
    @Published var proxyQuickLoading = false
    @Published var proxyQuickSaving = false
    @Published var proxyQuickItems: [VpnProxyItem] = []
    /// nil = 不使用专属代理（bind 模式）
    @Published var proxyQuickSelectedId: Int64? = nil
    @Published var proxyQuickTenant: TenantItem? = nil
    /// true = 新建并绑定；false = 选择已有
    @Published var proxyQuickCreateMode = false
    @Published var proxyQuickForm = ProxyFormState.empty()
    @Published var socialDraft = TenantSocialItem()

    // Quota page（从弹框改为整页）
    @Published var quotaParent: TenantItem?
    @Published var quotaRegions: [TenantRegionOption] = []
    @Published var quotaTenantId = ""
    @Published var quotaSummary: TenantAlwaysFreeSummary? = nil
    @Published var quotaSummaryLoading = false
    @Published var quotaSummaryError = ""
    @Published var quotaSummaryTenantId = ""
    @Published var quotaService = "compute"
    @Published var quotaPage = 0
    @Published var quotaPageSize = 20
    @Published var quotaItems: [TenantQuotaItem] = []
    @Published var quotaHasNext = false
    @Published var quotaRegionLabel = ""
    @Published var quotaCacheLabel = ""
    @Published var quotaError = ""
    @Published var quotaLoading = false
    @Published var quotaHasLoadedOnce = false
    private var quotaPresentation: UUID?
    private var quotaSummaryRequest: UUID?
    @Published var costHasLoadedOnce = false

    // Boot volumes
    @Published var volumes: [TenantBootVolume] = []
    @Published var volumesLoading = false
    @Published var volumesBusy = false
    @Published var editingVolumeId: String?
    @Published var editVolumeName = ""
    @Published var editVolumeVpus: Double = 10

    // Account check
    @Published var checkLines: [String] = []
    @Published var checkResult: TenantAccountCheckResult?
    @Published var checkPercent: Int = 0

    // Export（Web `handleSecureExport`：发码 → 输入 6 位 → 下载 JSON）
    @Published var exportCode = ""
    @Published var exportSent = false
    @Published var exportSending = false

    // Update SSE
    @Published var updateLines: [String] = []

    // OCI 同步进度（Web syncModal）
    @Published var syncPercent: Double = 0
    @Published var syncStatusText: String = ""
    @Published var syncPhase: TenantSyncPhase = .running
    @Published var syncTenantName: String = ""
    private var syncTickerTask: Task<Void, Never>?

    // Region sub (full page)
    @Published var regionSubParent: TenantItem?
    @Published var regionChildren: [TenantRegionOption] = []
    @Published var regionSummaryText = ""
    @Published var regionSubTab = 0       // 0=已订阅, 1=未订阅
    @Published var regionSubLoading = false
    @Published var subscribedRegions: [TenantSubscribedRegion] = []
    @Published var unsubscribedRegions: [TenantUnsubscribedRegion] = []
    @Published var selectedUnsubKeys: Set<String> = []
    @Published var regionTotalCount = 0
    @Published var regionSubscribedCount = 0
    @Published var regionUnsubscribedCount = 0

    // 租户详情整页（Web `/tenants/regionList` → 100% 对齐 Web page-tenant-detail.jsx）
    @Published var detailParent: TenantItem?
    @Published var detailRows: [TenantItem] = []
    @Published var detailLoading = false
    @Published var detailError: String?
    @Published var detailNamesHidden = true

    // 租户详情选中的活跃区域与统计指标（100% 对齐 Web 4 项指标卡片与 7 大区域操作）
    @Published var selectedRegionId: Int64? = nil
    @Published var detailInstanceCount: Int = 0
    @Published var detailRunningCount: Int = 0
    @Published var detailBootTaskCount: Int = 0
    @Published var detailScopedLoading: Bool = false
    @Published var isSyncingRegion: Bool = false

    var activeRegionRow: TenantItem? {
        if let id = selectedRegionId, let match = detailRows.first(where: { $0.id == id }) {
            return match
        }
        return detailRows.first(where: { $0.isHomeRegion }) ?? detailRows.first
    }

    // Security rules sheet
    @Published var rulesTab = "ingress"
    @Published var ingressRules: [TenantSecurityRule] = []
    @Published var egressRules: [TenantSecurityRule] = []
    @Published var rulesLoading = false
    @Published var rulesBusy = false
    @Published var ruleProtocol = "tcp"
    @Published var ruleSource = "0.0.0.0/0"
    @Published var rulePorts = ""
    @Published var rulePortStart = ""
    @Published var rulePortEnd = ""
    @Published var showAddRule = false
    /// 正在编辑的规则索引（nil = 新增）
    @Published var editingRuleIndex: Int? = nil
    /// 一键模板选择器是否展开
    @Published var showRuleTemplatePicker = false

    // MySQL sheet
    @Published var mysqlRows: [TenantMysqlInstance] = []
    @Published var mysqlLoading = false
    @Published var mysqlBusy = false
    @Published var mysqlRevealedPasswordIds: Set<String> = []

    // Boot create (full page)
    @Published var bootPageParent: TenantItem?
    @Published var bootArchitecture = "ARM"
    @Published var bootOcpu = "1"
    @Published var bootMemory = "6"
    @Published var bootDisk = "50"
    @Published var bootLoopTime = "60"
    @Published var bootCount = "1"
    @Published var bootDayGap = ""
    @Published var bootImages: [TenantImageInfo] = []
    @Published var bootImagesLoading = false
    @Published var bootImagesError: String?
    @Published var bootOSList: [String] = []
    @Published var bootSelectedOS = ""
    @Published var bootVersions: [TenantImageInfo] = []
    @Published var bootSelectedVersion = ""
    @Published var bootImageId = ""
    @Published var bootRootPassword = ""
    @Published var bootRemark = ""
    @Published var bootRegionOptions: [TenantRegionOption] = []
    @Published var bootSelectedRegionTenantId = ""

    // Cost page (Web `/cost/costPage` → oci_cost.ftl)
    @Published var costParent: TenantItem?
    @Published var costStart = ""
    @Published var costEnd = ""
    @Published var costTimePreset = "month" // today | month | custom
    @Published var costItems: [TenantCostItem] = []
    @Published var costLoading = false
    @Published var costError: String?
    @Published var costFilterPositiveOnly = false

    // Restricted API (切换为受限 API)
    @Published var restrictedPhase: RestrictedApiPhase = .backup
    @Published var restrictedLoadingBackup = false
    @Published var restrictedBackupData: RestrictedApiBackupData? = nil
    @Published var restrictedBackupDownloaded = false
    @Published var restrictedConfigDownloaded = false
    @Published var restrictedConfigCopied = false
    @Published var restrictedConfirmedBackup = false
    @Published var restrictedCurrentStep = 0
    @Published var restrictedSteps: [RestrictedApiStep] = defaultRestrictedSteps
    @Published var restrictedDetailsOpen = false
    @Published var restrictedTaskSummary: RestrictedApiTaskSummary? = nil
    @Published var restrictedErrorMsg: String = ""
    @Published var restrictedIsExecuting = false

    static var defaultRestrictedSteps: [RestrictedApiStep] {
        [
            RestrictedApiStep(id: 1, title: "创建专用组"),
            RestrictedApiStep(id: 2, title: "创建权限策略"),
            RestrictedApiStep(id: 3, title: "创建受限用户并加入组"),
            RestrictedApiStep(id: 4, title: "生成新 Key 并上传公钥"),
            RestrictedApiStep(id: 5, title: "等待新 Key 和权限生效"),
            RestrictedApiStep(id: 6, title: "切换系统的 API 配置"),
            RestrictedApiStep(id: 7, title: "复验新配置"),
            RestrictedApiStep(id: 8, title: "清理项目内旧凭据并完成")
        ]
    }
    @Published var costChartType = "all" // all | compute | storage | network | other
    /// 费用明细客户端分页（与租户列表共用 `PaginationBar` / `PageState`）
    @Published var costPageState = PageState(page: 0, size: 20)

    // Traffic query page (Web `/monitor/homePage` → oci_monitor.ftl)
    @Published var trafficParent: TenantItem?
    @Published var tqStart = ""
    @Published var tqEnd = ""
    @Published var tqPeriod = "1d"
    @Published var tqRows: [TenantTrafficRow] = []
    /// Child region tenants for multi-select (Web region dropdown).
    @Published var tqRegions: [TenantRegionOption] = []
    @Published var tqSelectedRegionIds: Set<String> = []
    /// `today` | `month` | `custom` — matches Web time presets.
    @Published var tqTimePreset = "month"
    /// Alert threshold in GB (Web default 10240 = 10 TB).
    @Published var tqThresholdGB: Double = 10240

    // AI chat
    @Published var aiModels: [TenantAiModel] = []
    @Published var aiSelectedModelId = ""
    @Published var aiConnected = false
    @Published var aiLines: [TenantChatLine] = []
    @Published var aiInput = ""
    @Published var aiUseHistory = true
    @Published var aiStatus = "未连接"
    private var aiWS: URLSessionWebSocketTask?
    private var aiSession: URLSession?
    private var aiTenantId: Int64 = 0

    private let session: AppSession
    private var privacyCancellable: AnyCancellable?
    private var searchTask: Task<Void, Never>?
    private var service: TenantsService { TenantsService(baseURL: session.serverURL) }

    init(session: AppSession = .shared) {
        self.session = session
        self.namesHidden = session.isPrivacyMasked
        self.detailNamesHidden = session.isPrivacyMasked
        self.privacyCancellable = session.$isPrivacyMasked
            .receive(on: DispatchQueue.main)
            .sink { [weak self] masked in
                guard let self = self else { return }
                if self.namesHidden != masked { self.namesHidden = masked }
                if self.detailNamesHidden != masked { self.detailNamesHidden = masked }
            }
    }

    // MARK: - Lifecycle

    func start() {
        if let parent = NavigationState.shared.takePendingDetailParent() {
            openRegionList(parent)
            return
        }
        isLoading = true
        Task { await reload() }
    }

    func reload() async {
        isLoading = true
        errorText = nil
        defer {
            isLoading = false
            hasLoadedOnce = true
        }
        do {
            let cloud = max(1, session.cloudProvider)
            let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let resp = try await service.list(
                page: pageState.page,
                size: pageState.size,
                keyword: kw.isEmpty ? nil : kw,
                cloudType: cloud,
                emailEnable: nil
            )
            rows = resp.content
            pageState.page = resp.currentPage
            if resp.size > 0 { pageState.size = resp.size }
            pageState.apply(totalElements: resp.totalElements, totalPages: resp.totalPages)
        } catch {
            errorText = error.localizedDescription
            rows = []
        }
    }

    func onSearchSubmit() {
        pageState.page = 0
        rows = []
        isLoading = true
        Task { await reload() }
    }

    func onSearchChanged() {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            pageState.page = 0
            rows = []
            isLoading = true
            await reload()
        }
    }

    // MARK: - Row actions

    func confirmDelete(_ item: TenantItem) {
        guard AppAlert.confirm(
            title: "删除租户",
            message: "确定删除「\(item.displayName)」及其关联数据？此操作不可恢复。",
            confirmTitle: "删除",
            cancelTitle: "取消"
        ) else { return }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.delete(tenantId: item.id)
                    await reload()
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func sync(_ item: TenantItem) {
        startOciSync(item, afterSuccess: { [weak self] in
            await self?.reload()
        })
    }

    func updateTenantSSE(_ item: TenantItem) {
        // 对齐 Web 端二次确认弹窗：使用真实租户名，去除接口路径与协议
        let realName = item.tenancyName.isEmpty ? item.userName : item.tenancyName
        guard AppAlert.confirm(
            title: "更新租户「\(realName)」?",
            message: "将从 Oracle Cloud 实时同步该租户最新的区域、配额、密码策略及账单等元数据，可能耗时 5-10 秒。",
            confirmTitle: "开始更新",
            cancelTitle: "取消"
        ) else { return }

        updateLines = ["开始更新…"]
        activeSheet = .updateProgress(tenantId: item.id, lines: updateLines)
        let tenantId = item.id
        Task {
            do {
                try await service.streamSSE(path: "/tenants/updateTenant", query: ["tenantId": "\(tenantId)"]) { event, data in
                    DispatchQueue.main.async {
                        self.updateLines.append("[\(event)] \(data)")
                        self.activeSheet = .updateProgress(tenantId: tenantId, lines: self.updateLines)
                        if event == "error" {
                            ToastCenter.shared.error(data)
                        }
                    }
                    // success/error 后都刷新列表：后端探测判定账号失效时已置为Inactive，让状态胶囊立即变红
                    if event == "success" || event == "error" {
                        Task { @MainActor in
                            await self.reload()
                        }
                    }
                }
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    // MARK: - Edit name / cost

    func openProxyQuick(_ item: TenantItem) {
        proxyQuickTenant = item
        proxyQuickItems = []
        proxyQuickSelectedId = nil
        proxyQuickCreateMode = false
        proxyQuickForm = ProxyFormState.empty()
        proxyQuickForm.tenantIds = [item.id]
        proxyQuickLoading = true
        activeSheet = .proxyQuick(item)
        Task { await loadProxyQuick(for: item) }
    }

    private func loadProxyQuick(for item: TenantItem) async {
        proxyQuickLoading = true
        defer { proxyQuickLoading = false }
        let proxyService = ProxyConfigService(baseURL: session.serverURL)
        do {
            async let boundTask = proxyService.findByTenant(tenantId: item.id)
            async let listTask = proxyService.pageList(pageNum: 1, pageSize: 200)
            let bound = try await boundTask
            let list = try await listTask
            proxyQuickItems = list.items
            proxyQuickSelectedId = bound?.id
            proxyQuickForm.bindingRevision = list.items.first?.bindingRevision ?? bound?.bindingRevision ?? ""
        } catch {
            proxyQuickItems = []
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func saveProxyQuick() {
        guard let tenant = proxyQuickTenant else { return }
        if proxyQuickCreateMode {
            Task { await performCreateAndBindProxy(tenantId: tenant.id) }
        } else {
            Task { await performSaveProxyQuick(tenantId: tenant.id) }
        }
    }

    private func performSaveProxyQuick(tenantId: Int64) async {
        proxyQuickSaving = true
        defer { proxyQuickSaving = false }
        let proxyService = ProxyConfigService(baseURL: session.serverURL)
        do {
            try await LoadingHUD.shared.during {
                try await proxyService.bindTenant(
                    tenantId: tenantId,
                    proxyId: proxyQuickSelectedId,
                    expectedBindingRevision: proxyQuickForm.bindingRevision
                )
            }
            activeSheet = nil
            proxyQuickTenant = nil
            await reload()
            ToastCenter.shared.success(proxyQuickSelectedId == nil ? "已解绑专属代理" : "代理绑定已保存")
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func performCreateAndBindProxy(tenantId: Int64) async {
        var form = proxyQuickForm
        form.proxyHost = form.proxyHost.trimmingCharacters(in: .whitespacesAndNewlines)
        form.tenantIds = [tenantId]
        guard !form.proxyType.isEmpty, !form.proxyHost.isEmpty else {
            ToastCenter.shared.error("请填写代理类型与地址")
            return
        }
        guard let port = Int(form.proxyPort), (1...65535).contains(port) else {
            ToastCenter.shared.error("端口范围应为 1–65535")
            return
        }
        proxyQuickSaving = true
        defer { proxyQuickSaving = false }
        let proxyService = ProxyConfigService(baseURL: session.serverURL)
        do {
            try await LoadingHUD.shared.during {
                try await proxyService.saveOrUpdate(form)
            }
            activeSheet = nil
            proxyQuickTenant = nil
            await reload()
            ToastCenter.shared.success("代理已创建并绑定")
        } catch {
            ToastCenter.shared.error((error as? APIError)?.errorDescription ?? error.localizedDescription)
        }
    }

    // MARK: - Restricted API (切换为受限 API)

    func loadPermissionCatalog() {
        Task {
            do {
                let items = try await service.permissionCatalog()
                permCatalog = items
                selectedPermissions = OciPermissionCatalogData.normalize(selectedPermissions, catalog: items)
            } catch {
                permCatalog = OciPermissionCatalogData.fallbackItems
            }
        }
    }

    func togglePermission(_ code: String, checked: Bool) {
        selectedPermissions = OciPermissionCatalogData.toggle(
            current: selectedPermissions,
            code: code,
            checked: checked,
            catalog: permCatalog
        )
    }

    func applyPermissionPreset(_ codes: [String]) {
        selectedPermissions = OciPermissionCatalogData.normalize(codes, catalog: permCatalog)
    }

    func buildPermissionsJSON() -> String {
        let norm = OciPermissionCatalogData.normalize(selectedPermissions, catalog: permCatalog)
        if let data = try? JSONSerialization.data(withJSONObject: norm),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "[\"BASIC_READ\"]"
    }

    func buildAccountScopeJSON() -> String {
        let selectedSet = Set(selectedPermissions)
        let needsReset = selectedSet.contains("USER_PASSWORD_RESET")
        let needsManage = selectedSet.contains("DOMAIN_USER_MANAGE")
        if !needsReset && !needsManage {
            return "{\"allUsers\":false,\"passwordResetUserIds\":[],\"userManagementGroupIds\":[]}"
        }
        let splitList: (String) -> [String] = { raw in
            raw.components(separatedBy: CharacterSet(charactersIn: ",;，；\n\r\t "))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        let obj: [String: Any] = [
            "allUsers": scopeAllUsers,
            "passwordResetUserIds": (!scopeAllUsers && needsReset) ? splitList(scopeResetUsersText) : [],
            "userManagementGroupIds": (!scopeAllUsers && needsManage) ? splitList(scopeManageGroupsText) : []
        ]
        if let data = try? JSONSerialization.data(withJSONObject: obj),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "{\"allUsers\":true,\"passwordResetUserIds\":[],\"userManagementGroupIds\":[]}"
    }

    func openRestrictedApi(_ item: TenantItem) {
        if item.isManaged {
            openEditManagedPermissions(item)
            return
        }
        restrictedPhase = .backup
        restrictedLoadingBackup = true
        restrictedBackupData = nil
        restrictedBackupDownloaded = false
        restrictedConfigDownloaded = false
        restrictedConfigCopied = false
        restrictedConfirmedBackup = false
        restrictedCurrentStep = 0
        restrictedSteps = Self.defaultRestrictedSteps
        restrictedDetailsOpen = false
        restrictedTaskSummary = nil
        restrictedErrorMsg = ""
        restrictedIsExecuting = false
        managedUserName = item.managedUserName.isEmpty ? "oci-pool-operator" : item.managedUserName
        selectedPermissions = OciPermissionCatalogData.normalize(OciPermissionCatalogData.defaultOpsCodes, catalog: permCatalog)
        scopeAllUsers = true
        scopeResetUsersText = ""
        scopeManageGroupsText = ""
        showPermissionDetails = false
        loadPermissionCatalog()

        activeSheet = .restrictedApi(item)

        Task {
            do {
                let data = try await service.getRestrictedApiBackupKey(tenantId: item.id)
                restrictedBackupData = data
            } catch {
                ToastCenter.shared.error("加载备份密钥失败: \(error.localizedDescription)")
            }
            restrictedLoadingBackup = false
        }
    }

    func downloadRestrictedPem() {
        guard let content = restrictedBackupData?.keyContent, !content.isEmpty else { return }
        let fileName = restrictedBackupData?.fileName ?? "private_key.pem"
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = fileName
        savePanel.canCreateDirectories = true
        savePanel.allowedFileTypes = ["pem", "txt"]
        savePanel.message = L("请选择保存原管理员私钥文件的位置")
        if savePanel.runModal() == .OK, let dest = savePanel.url {
            do {
                try content.write(to: dest, atomically: true, encoding: .utf8)
                restrictedBackupDownloaded = true
                ToastCenter.shared.success("原管理员私钥已保存 (.pem)")
            } catch {
                ToastCenter.shared.error("保存私钥失败: \(error.localizedDescription)")
            }
        }
    }

    func downloadRestrictedConfig() {
        guard let content = restrictedBackupData?.configSnippet, !content.isEmpty else { return }
        let tenantName = restrictedBackupData?.userName ?? "oci"
        let fileName = "\(tenantName).config"
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = fileName
        savePanel.canCreateDirectories = true
        savePanel.allowedFileTypes = ["config", "txt", "conf"]
        savePanel.message = L("请选择保存 OCI 配置文件的位置")
        if savePanel.runModal() == .OK, let dest = savePanel.url {
            do {
                try content.write(to: dest, atomically: true, encoding: .utf8)
                restrictedConfigDownloaded = true
                ToastCenter.shared.success("OCI 配置文件已保存 (config)")
            } catch {
                ToastCenter.shared.error("保存配置文件失败: \(error.localizedDescription)")
            }
        }
    }

    func copyRestrictedConfig() {
        guard let content = restrictedBackupData?.configSnippet, !content.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
        restrictedConfigCopied = true
        ToastCenter.shared.success("OCI Config 已复制到剪贴板")
    }

    func copyText(_ text: String, toast: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastCenter.shared.success(toast)
    }

    func startRestrictedApiSwitch(_ item: TenantItem) {
        restrictedPhase = .executing
        restrictedIsExecuting = true
        restrictedCurrentStep = 1
        restrictedSteps[0].status = .running
        restrictedSteps[0].progressText = "正在创建云端专用组..."
        restrictedErrorMsg = ""
        let normPerms = buildPermissionsJSON()
        let opUser = managedUserName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "oci-pool-operator"
            : managedUserName.trimmingCharacters(in: .whitespacesAndNewlines)
        let scopeJson = buildAccountScopeJSON()

        Task {
            do {
                try await service.streamSSE(
                    path: "/tenants/restricted-api/switch-stream",
                    query: [
                        "tenantId": "\(item.id)",
                        "managedUserName": opUser,
                        "permissions": normPerms,
                        "accountScope": scopeJson
                    ]
                ) { [weak self] event, data in
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        if event == "step" {
                            guard let rawData = data.data(using: .utf8),
                                  let obj = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any] else { return }
                            let type = obj["type"] as? String ?? ""
                            if type == "step_progress" {
                                let step = (obj["step"] as? Int) ?? 5
                                let detail = (obj["detail"] as? String) ?? ""
                                let idx = step - 1
                                if idx >= 0 && idx < self.restrictedSteps.count {
                                    self.restrictedSteps[idx].status = .running
                                    self.restrictedSteps[idx].progressText = detail
                                }
                            } else if type == "step_done" {
                                let step = (obj["step"] as? Int) ?? 1
                                let time = (obj["time"] as? String) ?? ""
                                let idx = step - 1
                                if idx >= 0 && idx < self.restrictedSteps.count {
                                    self.restrictedSteps[idx].status = .completed
                                    self.restrictedSteps[idx].time = time
                                    self.restrictedSteps[idx].progressText = ""
                                }
                                self.restrictedCurrentStep = step
                                if step < 8 {
                                    self.restrictedSteps[step].status = .running
                                    self.restrictedSteps[step].progressText = "正在执行..."
                                }
                                if step == 8 {
                                    self.restrictedIsExecuting = false
                                    var summary = RestrictedApiTaskSummary()
                                    summary.domainName = obj["domainName"] as? String
                                    summary.groupName = obj["groupName"] as? String
                                    summary.groupId = obj["groupId"] as? String
                                    summary.policyName = obj["policyName"] as? String
                                    summary.policyId = obj["policyId"] as? String
                                    summary.userName = obj["userName"] as? String
                                    summary.userId = obj["userId"] as? String
                                    summary.fingerprint = obj["fingerprint"] as? String
                                    summary.time = time
                                    self.restrictedTaskSummary = summary
                                    Task { await self.reload() }
                                }
                            }
                        } else if event == "error" {
                            self.restrictedIsExecuting = false
                            if let rawData = data.data(using: .utf8),
                               let obj = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any],
                               let msg = obj["message"] as? String {
                                self.restrictedErrorMsg = msg
                            } else {
                                self.restrictedErrorMsg = data.isEmpty ? "切换过程中遇到异常" : data
                            }
                            let curIdx = max(0, self.restrictedCurrentStep - 1)
                            if curIdx < self.restrictedSteps.count {
                                self.restrictedSteps[curIdx].status = .error
                                self.restrictedSteps[curIdx].progressText = self.restrictedErrorMsg
                            }
                        } else if event == "success" {
                            self.restrictedIsExecuting = false
                            Task { await self.reload() }
                        }
                    }
                }
            } catch {
                restrictedIsExecuting = false
                restrictedErrorMsg = error.localizedDescription
                let curIdx = max(0, restrictedCurrentStep - 1)
                if curIdx < restrictedSteps.count {
                    restrictedSteps[curIdx].status = .error
                    restrictedSteps[curIdx].progressText = error.localizedDescription
                }
            }
        }
    }

    func openEditName(_ item: TenantItem) {
        editText = item.editNameDefault
        activeSheet = .editName(item)
    }

    func saveEditName(_ item: TenantItem) {
        let name = editText.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.updateCustomName(tenantId: item.id, defName: name)
                    activeSheet = nil
                    await reload()
                } catch {
                    formError = error.localizedDescription
                }
            }
        }
    }

    func openEditCost(_ item: TenantItem) {
        editText = item.accountCost
        activeSheet = .editCost(item)
    }

    func saveEditCost(_ item: TenantItem) {
        let cost = editText.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.updateAccountCost(tenantId: item.id, cost: cost)
                    activeSheet = nil
                    await reload()
                } catch {
                    formError = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Add tenant

    func openAdd() {
        editingManagedTenant = nil
        addImportRestrictedMode = false
        managedUserName = "oci-pool-operator"
        selectedPermissions = OciPermissionCatalogData.normalize(OciPermissionCatalogData.defaultOpsCodes, catalog: permCatalog)
        scopeAllUsers = true
        scopeResetUsersText = ""
        scopeManageGroupsText = ""
        showPermissionDetails = false
        resetAdd()
        loadPermissionCatalog()
        activeSheet = .add
    }

    func openEditManagedPermissions(_ item: TenantItem) {
        resetAdd()
        editingManagedTenant = item
        addImportRestrictedMode = true
        showPermissionDetails = true
        addTenancy = item.tenancy
        addRegion = item.region
        addUserName = item.customAlias.isEmpty ? item.displayName : item.customAlias
        managedUserName = item.managedUserName.isEmpty ? "oci-pool-operator" : item.managedUserName
        if let data = item.permissionsJson.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [String],
           !arr.isEmpty {
            selectedPermissions = OciPermissionCatalogData.normalize(arr, catalog: permCatalog)
        } else {
            selectedPermissions = OciPermissionCatalogData.normalize(OciPermissionCatalogData.defaultOpsCodes, catalog: permCatalog)
        }
        if let data = item.accountScopeJson.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            scopeAllUsers = (obj["allUsers"] as? Bool) ?? true
            let resetIds = (obj["passwordResetUserIds"] as? [String]) ?? []
            let groupIds = (obj["userManagementGroupIds"] as? [String]) ?? []
            scopeResetUsersText = resetIds.joined(separator: "\n")
            scopeManageGroupsText = groupIds.joined(separator: "\n")
        } else {
            scopeAllUsers = true
            scopeResetUsersText = ""
            scopeManageGroupsText = ""
        }
        loadPermissionCatalog()
        activeSheet = .add
    }

    func resetAddFields() {
        addUserName = ""
        addTenantId = ""
        addFingerprint = ""
        addTenancy = ""
        addRegion = ""
        addKeyFileURL = nil
        addParsedCount = 0
        formError = nil
    }

    func resetAdd() {
        addConfigText = ""
        resetAddFields()
    }

    func readFromClipboard() {
        if let text = NSPasteboard.general.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addConfigText = text
            parseAddConfig(silent: false)
            ToastCenter.shared.show("已从剪贴板读取配置", style: .info)
        } else {
            ToastCenter.shared.warn("剪贴板中没有有效配置文本")
        }
    }

    func parseAddConfig(silent: Bool = true) {
        let text = addConfigText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            // 清空配置输入框时，整个弹窗表单彻底重置
            resetAddFields()
            if let editing = editingManagedTenant {
                addTenancy = editing.tenancy
                addRegion = editing.region
                addUserName = editing.customAlias.isEmpty ? editing.displayName : editing.customAlias
            }
            return
        }

        var fieldCount = 0

        // 1) 提取 profile 名称作为自定义别名 (如 [DEFAULT] 或 [sanjose-free])
        if let profileRegex = try? NSRegularExpression(pattern: #"^\s*\[([^\]]+)\]\s*$"#, options: .anchorsMatchLines) {
            let ns = text as NSString
            if let m = profileRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 {
                let prof = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !prof.isEmpty && addUserName.isEmpty {
                    addUserName = prof
                    fieldCount += 1
                }
            }
        }

        // 2) key=value / key: value lines (Web parseOracleConfig)
        var map: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let s = line.trimmingCharacters(in: .whitespaces)
            let sep: Character? = s.contains("=") ? "=" : (s.contains(":") ? ":" : nil)
            guard let sep = sep, let idx = s.firstIndex(of: sep) else { continue }
            let k = String(s[..<idx]).trimmingCharacters(in: .whitespaces)
                .lowercased()
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "_", with: "")
            var v = String(s[s.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
            v = v.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            map[k] = v
        }
        if let v = map["user"] ?? map["username"] ?? map["userocid"] ?? map["apiuser"], !v.isEmpty {
            addTenantId = v
            fieldCount += 1
        }
        if let v = map["fingerprint"] ?? map["apifingerprint"], !v.isEmpty {
            addFingerprint = v
            fieldCount += 1
        }
        if let v = map["tenancy"] ?? map["tenancyocid"] ?? map["rootcompartment"], !v.isEmpty {
            addTenancy = v
            fieldCount += 1
        }
        if let v = map["region"] ?? map["homeregion"], !v.isEmpty {
            addRegion = v
            fieldCount += 1
        }
        if let v = map["name"] ?? map["label"] ?? map["alias"], !v.isEmpty {
            if addUserName.isEmpty {
                addUserName = v
                fieldCount += 1
            }
        }

        // 3) OCID 自动兜底提取
        if text.contains("ocid1.user") || text.contains("ocid1.tenancy") {
            let pattern = "ocid1\\.[a-z]+\\.oc1\\.[^\\s\"',}]+"
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let ns = text as NSString
                let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
                for m in matches {
                    let ocid = ns.substring(with: m.range)
                    if ocid.contains(".user.") && addTenantId.isEmpty {
                        addTenantId = ocid
                        fieldCount += 1
                    }
                    if ocid.contains(".tenancy.") && addTenancy.isEmpty {
                        addTenancy = ocid
                        fieldCount += 1
                    }
                }
            }
        }

        // 4) fingerprint pattern
        if addFingerprint.isEmpty {
            let fp = "([0-9a-fA-F]{2}:){15}[0-9a-fA-F]{2}"
            if let regex = try? NSRegularExpression(pattern: fp),
               let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) {
                addFingerprint = (text as NSString).substring(with: m.range)
                fieldCount += 1
            }
        }

        // 5) 自动提取 PEM 私钥块并保存到临时文件
        let pemPattern = "-----BEGIN[^-]+-----[\\s\\S]+?-----END[^-]+-----"
        if let regex = try? NSRegularExpression(pattern: pemPattern) {
            let ns = text as NSString
            if let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
                let pem = ns.substring(with: m.range).trimmingCharacters(in: .whitespacesAndNewlines)
                if !pem.isEmpty {
                    let tmpPath = NSTemporaryDirectory() + "oci_key_\(UUID().uuidString).pem"
                    if let _ = try? pem.write(toFile: tmpPath, atomically: true, encoding: .utf8) {
                        addKeyFileURL = URL(fileURLWithPath: tmpPath)
                        fieldCount += 1
                    }
                }
            }
        }

        // 6) 别名缺省兜底
        if addUserName.isEmpty, !addTenancy.isEmpty {
            addUserName = "oci-\(String(addTenancy.suffix(6)))"
            fieldCount += 1
        }

        addParsedCount = fieldCount

        if !silent {
            if fieldCount > 0 {
                ToastCenter.shared.show("✓ 已成功识别并填充 \(fieldCount) 个字段", style: .info)
            } else {
                ToastCenter.shared.warn("未识别到任何有效配置字段")
            }
        }
    }

    func pickKeyFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = L("选择 OCI API 私钥（.pem）")
        panel.allowedFileTypes = ["pem", "key", "txt", "json"]
        if panel.runModal() == .OK { addKeyFileURL = panel.url }
    }

    func submitAdd() {
        formError = nil
        if !addConfigText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parseAddConfig()
        }
        let userName = addUserName.trimmingCharacters(in: .whitespacesAndNewlines)
        let tenantId = addTenantId.trimmingCharacters(in: .whitespacesAndNewlines)
        let fingerprint = addFingerprint.trimmingCharacters(in: .whitespacesAndNewlines)
        let tenancy = addTenancy.trimmingCharacters(in: .whitespacesAndNewlines)
        let region = addRegion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userName.isEmpty, !tenantId.isEmpty, !fingerprint.isEmpty, !tenancy.isEmpty, !region.isEmpty else {
            formError = "请填写完整 API 配置（可用上方配置文本自动解析）"
            return
        }
        guard let keyURL = addKeyFileURL else {
            formError = "请选择私钥文件"
            return
        }
        let isRestricted = addImportRestrictedMode
        let normPerms = buildPermissionsJSON()
        let opUser = managedUserName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "oci-pool-operator"
            : managedUserName.trimmingCharacters(in: .whitespacesAndNewlines)
        let scopeJson = buildAccountScopeJSON()
        Task {
            await LoadingHUD.shared.during {
                do {
                    if isRestricted {
                        let msg = try await service.saveRestrictedTenant(fields: [
                            "userName": userName,
                            "tenantId": tenantId,
                            "fingerprint": fingerprint,
                            "tenancy": tenancy,
                            "region": region,
                            "cloudType": "\(max(1, session.cloudProvider))",
                            "status": "0",
                            "managedUserName": opUser,
                            "permissions": normPerms,
                            "accountScope": scopeJson
                        ], keyFileURL: keyURL)
                        activeSheet = nil
                        editingManagedTenant = nil
                        pageState.page = 0
                        ToastCenter.shared.show("✓ \(msg)", style: .info)
                    } else {
                        try await service.saveTenant(fields: [
                            "userName": userName,
                            "tenantId": tenantId,
                            "fingerprint": fingerprint,
                            "tenancy": tenancy,
                            "region": region,
                            "cloudType": "\(max(1, session.cloudProvider))",
                            "status": "0"
                        ], keyFileURL: keyURL)
                        activeSheet = nil
                        editingManagedTenant = nil
                        pageState.page = 0
                        ToastCenter.shared.show("✓ 租户导入成功", style: .info)
                    }
                    await reload()
                } catch {
                    formError = error.localizedDescription
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Users sheet (users / notifications / mfa + password policy)

    func openUsers(_ item: TenantItem, tab: TenantUserTab = .users) {
        userManageParent = nil
        activeSheet = .users(item)
        userTab = tab
        users = []
        groups = []
        showAddUser = false
        showPasswordPolicy = false
        closeUserApiKeys()
        notifyEmails = []
        mfaStatusText = "加载中…"
        mfaDetailLines = []
        Task {
            if tab == .notifications {
                await loadNotifyEmails(item)
            } else if tab == .mfa {
                await loadMfa(item)
            } else {
                await loadUsersAndGroups(item)
            }
        }
    }

    func closeUserManage() {
        userManageParent = nil
        activeSheet = nil
        users = []
        groups = []
        showAddUser = false
        showPasswordPolicy = false
        closeUserApiKeys()
    }

    func closeUserApiKeys() {
        apiKeysUser = nil
        apiKeys = []
        apiKeysLoading = false
        apiKeysError = nil
        revokingApiKeyFingerprint = nil
        credSummary = nil
        credError = nil
        showCreateApiKey = false
        newApiKeyPublicPem = ""
        newSecretKeyName = ""
        newAuthTokenDesc = ""
    }

    func openUserApiKeys(for item: TenantItem, user: TenantOracleUser) {
        if apiKeysUser?.id != user.id {
            credSubTab = .apiKeys
            showCreateApiKey = false
            newApiKeyPublicPem = ""
        }
        apiKeysUser = user
        apiKeysError = nil
        Task {
            await loadUserApiKeys(for: item, user: user)
            await loadUserCredentials(for: item, user: user)
        }
    }

    func loadUserCredentials(for item: TenantItem, user: TenantOracleUser, refresh: Bool = false) async {
        credLoading = true
        credError = nil
        defer { credLoading = false }
        do {
            let summary = try await service.getUserCredentials(tenantId: item.id, userId: user.id, refresh: refresh)
            credSummary = summary
            capDraft = summary.capabilities
        } catch {
            credSummary = nil
            credError = error.localizedDescription
        }
    }

    func createUserApiKey(for item: TenantItem, user: TenantOracleUser) {
        guard !credBusy else { return }
        credBusy = true
        Task {
            defer { credBusy = false }
            do {
                let d = try await service.createUserApiKey(tenantId: item.id, userId: user.id, publicKeyPem: newApiKeyPublicPem)
                showCreateApiKey = false
                newApiKeyPublicPem = ""
                let generated = (d["generated"] as? Bool) ?? false
                let fp = (d["fingerprint"] as? String) ?? ""
                let priv = (d["privateKeyPem"] as? String) ?? ""
                let cfg = (d["ociConfigSnippet"] as? String) ?? ""
                let file = (d["suggestedFileName"] as? String) ?? "oci_api_key.pem"
                var blocks: [TenantOneTimeSecretPayload.Block] = []
                if !priv.isEmpty {
                    blocks.append(.init(label: "私钥 PEM", value: priv, downloadFileName: file))
                }
                if !cfg.isEmpty {
                    blocks.append(.init(label: "~/.oci/config 片段", value: cfg))
                }
                oneTimeSecretPayload = TenantOneTimeSecretPayload(
                    title: generated ? "API 密钥已生成（私钥仅展示一次）" : "API 公钥上传成功",
                    subtitle: "\(user.username) · \(fp)",
                    warning: generated
                        ? "安全提示：私钥 PEM 仅在本次响应返回且服务端不落盘，请立即保存。"
                        : "公钥已上传至 OCI，下方为可直接使用的配置片段。",
                    blocks: blocks
                )
                ToastCenter.shared.success("✓ 已创建 OCI API 密钥")
                await loadUserApiKeys(for: item, user: user)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func createCustomerSecretKey(for item: TenantItem, user: TenantOracleUser) {
        guard !credBusy else { return }
        credBusy = true
        Task {
            defer { credBusy = false }
            do {
                let d = try await service.createCustomerSecretKey(tenantId: item.id, userId: user.id, displayName: newSecretKeyName)
                newSecretKeyName = ""
                let ak = (d["accessKeyId"] as? String) ?? (d["id"] as? String) ?? ""
                let sk = (d["secretKey"] as? String) ?? ""
                let ep = (d["s3Endpoint"] as? String) ?? ""
                let rclone = (d["rcloneConfigSnippet"] as? String) ?? ""
                var blocks: [TenantOneTimeSecretPayload.Block] = [
                    .init(label: "Access Key ID", value: ak),
                    .init(label: "Secret Key", value: sk)
                ]
                if !ep.isEmpty { blocks.append(.init(label: "S3 Endpoint", value: ep)) }
                if !rclone.isEmpty { blocks.append(.init(label: "rclone.conf 片段", value: rclone)) }
                oneTimeSecretPayload = TenantOneTimeSecretPayload(
                    title: "S3 Customer Secret Key 已创建（仅展示一次）",
                    subtitle: (d["displayName"] as? String) ?? user.username,
                    warning: "安全提示：Secret Key 仅本次展示，关闭后无法再次获取，请立即复制保存。",
                    blocks: blocks
                )
                ToastCenter.shared.success("✓ 已创建 S3 Customer Secret Key")
                await loadUserCredentials(for: item, user: user)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func deleteCustomerSecretKey(for item: TenantItem, user: TenantOracleUser, key: TenantSecretKeyItem) {
        guard AppAlert.confirm(
            title: "删除 S3 密钥",
            message: "删除「\(key.displayName.isEmpty ? key.id : key.displayName)」后，对应 S3/rclone 客户端将立即失效。",
            confirmTitle: "删除",
            style: .critical
        ) else { return }
        Task {
            do {
                try await service.deleteCustomerSecretKey(tenantId: item.id, userId: user.id, keyId: key.id)
                ToastCenter.shared.warn("✓ 已删除 S3 密钥")
                await loadUserCredentials(for: item, user: user)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func createAuthToken(for item: TenantItem, user: TenantOracleUser) {
        guard !credBusy else { return }
        credBusy = true
        Task {
            defer { credBusy = false }
            do {
                let d = try await service.createAuthToken(tenantId: item.id, userId: user.id, description: newAuthTokenDesc)
                newAuthTokenDesc = ""
                let tok = (d["token"] as? String) ?? ""
                let host = (d["ocirHost"] as? String) ?? ""
                let ns = (d["objectStorageNamespace"] as? String) ?? ""
                var blocks: [TenantOneTimeSecretPayload.Block] = [.init(label: "Auth Token 明文", value: tok)]
                if !host.isEmpty {
                    let cmd = "docker login \(host) -u '\(ns.isEmpty ? "<namespace>" : ns)/\(user.username)'"
                    blocks.append(.init(label: "OCIR docker login 命令", value: cmd))
                }
                oneTimeSecretPayload = TenantOneTimeSecretPayload(
                    title: "Auth Token 已创建（仅展示一次）",
                    subtitle: (d["description"] as? String) ?? user.username,
                    warning: "安全提示：Auth Token 明文仅本次可见，可用于 OCIR 容器镜像仓库登录密码。",
                    blocks: blocks
                )
                ToastCenter.shared.success("✓ 已创建 Auth Token")
                await loadUserCredentials(for: item, user: user)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func deleteAuthToken(for item: TenantItem, user: TenantOracleUser, token: TenantAuthTokenItem) {
        guard AppAlert.confirm(
            title: "吊销 Auth Token",
            message: "吊销「\(token.description.isEmpty ? token.id : token.description)」后将立即失效。",
            confirmTitle: "吊销",
            style: .critical
        ) else { return }
        Task {
            do {
                try await service.deleteAuthToken(tenantId: item.id, userId: user.id, tokenId: token.id)
                ToastCenter.shared.warn("✓ 已吊销 Auth Token")
                await loadUserCredentials(for: item, user: user)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func saveUserCapabilities(for item: TenantItem, user: TenantOracleUser) {
        guard !credBusy else { return }
        credBusy = true
        Task {
            defer { credBusy = false }
            do {
                try await service.updateUserCapabilities(tenantId: item.id, userId: user.id, caps: capDraft)
                ToastCenter.shared.success("✓ 用户能力开关已更新")
                await loadUserCredentials(for: item, user: user)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func loadPoliciesAudit(for item: TenantItem, refresh: Bool = false) async {
        policiesLoading = true
        policiesError = nil
        defer { policiesLoading = false }
        do {
            policiesAudit = try await service.listPoliciesAudit(tenantId: item.id, refresh: refresh)
        } catch {
            policiesAudit = nil
            policiesError = error.localizedDescription
        }
    }

    func loadUserApiKeys(for item: TenantItem, user: TenantOracleUser, refresh: Bool = false) async {
        apiKeysUser = user
        apiKeysLoading = true
        apiKeysError = nil
        defer { apiKeysLoading = false }
        do {
            apiKeys = try await service.listUserApiKeys(tenantId: item.id, userId: user.id, refresh: refresh)
        } catch {
            apiKeys = []
            apiKeysError = error.localizedDescription
        }
    }

    func deleteUserApiKey(for item: TenantItem, user: TenantOracleUser, key: TenantOciUserApiKey) {
        guard key.deletable else {
            if !key.protectedReason.isEmpty {
                ToastCenter.shared.error(key.protectedReason)
            }
            return
        }
        guard AppAlert.confirm(
            title: "吊销 API 密钥",
            message: "确定吊销用户 \(user.username) 的 API 密钥吗？\n指纹：\(key.fingerprint)\n吊销后使用该私钥的客户端将立即失效。"
        ) else { return }

        revokingApiKeyFingerprint = key.fingerprint
        Task {
            defer { revokingApiKeyFingerprint = nil }
            do {
                try await service.deleteUserApiKey(tenantId: item.id, userId: user.id, fingerprint: key.fingerprint)
                ToastCenter.shared.success("API 密钥已吊销")
                await loadUserApiKeys(for: item, user: user)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func loadUsersAndGroups(_ item: TenantItem, refresh: Bool = false) async {
        userManageLoading = true
        defer { userManageLoading = false }
        do {
            async let u = service.listUsers(tenantId: item.id, refresh: refresh)
            async let g = service.groups(tenantId: item.id)
            users = try await u
            groups = try await g
        } catch {
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    func switchUserTab(_ tab: TenantUserTab, tenant: TenantItem) {
        userTab = tab
        if tab != .users {
            closeUserApiKeys()
        }
        switch tab {
        case .users: break
        case .notifications: Task { await loadNotifyEmails(tenant) }
        case .mfa: Task { await loadMfa(tenant) }
        case .policies: Task { await loadPoliciesAudit(for: tenant) }
        }
    }

    func createUser(for item: TenantItem) {
        let email = newEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        let name: String = {
            if useEmailAsUsername { return email }
            return newUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        }()
        let groupId = newGroupId
        let tenantId = item.id
        guard !name.isEmpty, !email.isEmpty else {
            ToastCenter.shared.error("请填写用户名和邮箱")
            return
        }
        Task {
            await LoadingHUD.shared.during {
                do {
                    let r = try await service.createUser(tenantId: tenantId, username: name, email: email, groupId: groupId)
                    showAddUser = false
                    newUsername = ""; newEmail = ""; newGroupId = ""
                    users = try await service.listUsers(tenantId: tenantId)
                    let pwd = r["password"] ?? ""
                    activeSheet = .passwordResult(title: "创建用户成功", username: r["username"] ?? name, password: pwd)
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func resetUserPassword(for item: TenantItem, user: TenantOracleUser) {
        guard AppAlert.confirm(title: "重置密码", message: "确定重置用户 \(user.username) 的密码？") else { return }
        Task {
            await LoadingHUD.shared.during {
                do {
                    let env = try await service.resetPassword(tenantId: item.id, userId: user.id)
                    let data = env.data?.dict
                    let login = data?["loginUser"]?.stringValue ?? user.username
                    let pwd = data?["temporaryPassword"]?.stringValue ?? ""
                    activeSheet = .passwordResult(title: "密码已重置", username: login, password: pwd)
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func deleteUser(for item: TenantItem, user: TenantOracleUser) {
        guard AppAlert.confirm(title: "删除用户", message: "确定删除 \(user.username)？") else { return }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.deleteUser(tenantId: item.id, userId: user.id)
                    users = try await service.listUsers(tenantId: item.id)
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func toggleUserState(for item: TenantItem, user: TenantOracleUser) {
        let targetActive = !user.isDomainActive
        let actionText = targetActive ? "激活" : "冻结"
        guard AppAlert.confirm(title: "\(actionText)用户", message: "确定\(actionText)用户 \(user.username)？") else { return }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.updateUserState(tenantId: item.id, userId: user.id, active: targetActive)
                    users = try await service.listUsers(tenantId: item.id)
                    ToastCenter.shared.success("已\(actionText)用户 \(user.username)")
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func openPasswordPolicy(for item: TenantItem, refresh: Bool = false) {
        showPasswordPolicy = true
        policyEnableExpiry = false
        policyExpiryDays = "120"
        policyList = []
        policyInfoLines = ["加载中…"]
        policyLoading = true
        Task {
            do {
                let list = try await service.getPasswordPolicy(tenantId: item.id, refresh: refresh)
                policyList = list.sorted { ($0.priority ?? 999) < ($1.priority ?? 999) }
                // 以可修改的 Custom 策略同步开关与天数（与 Web 聚合口径一致）
                let customList = list.filter { $0.passwordStrength.lowercased() == "custom" }
                if let active = customList.first(where: { $0.isEnabled }) {
                    policyEnableExpiry = true
                    policyExpiryDays = "\(active.expiryDays)"
                } else {
                    policyEnableExpiry = false
                    policyExpiryDays = "120"
                }
                if list.isEmpty {
                    policyInfoLines = ["当前无密码策略信息"]
                } else {
                    policyInfoLines = policyList.map { p in
                        "\(p.name) · 强度 \(p.passwordStrength.isEmpty ? "-" : p.passwordStrength) · 优先级 \(p.priority.map(String.init) ?? "-") · \(p.expiryText)"
                    }
                }
            } catch {
                policyInfoLines = ["加载失败: \(error.localizedDescription)"]
            }
            policyLoading = false
        }
    }

    func savePasswordPolicy(for item: TenantItem) {
        let days = Int(policyExpiryDays) ?? 120
        if policyEnableExpiry && (days < 0 || days > 365) {
            ToastCenter.shared.error("过期天数需在 0–365 之间（0 表示永不过期）")
            return
        }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.updatePasswordPolicy(tenantId: item.id, enable: policyEnableExpiry, days: days)
                    showPasswordPolicy = false
                    AppAlert.info(title: "成功", message: "密码策略已更新")
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func loadNotifyEmails(_ item: TenantItem) async {
        notifyEmailsLoading = true
        defer { notifyEmailsLoading = false }
        do {
            notifyEmails = try await service.notificationRecipients(tenantId: item.id)
        } catch {
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    func addNotifyEmail(_ item: TenantItem) {
        let email = newNotifyEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard email.contains("@") else {
            ToastCenter.shared.error("请输入有效邮箱")
            return
        }
        var list = notifyEmails
        if !list.contains(email) { list.append(email) }
        let next = list
        let tenantId = item.id
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.updateNotificationRecipients(tenantId: tenantId, emails: next)
                    notifyEmails = next
                    newNotifyEmail = ""
                    showAddNotify = false
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func removeNotifyEmail(_ item: TenantItem, email: String) {
        guard AppAlert.confirm(title: "移除邮箱", message: "确定移除 \(email)？") else { return }
        let next = notifyEmails.filter { $0 != email }
        guard !next.isEmpty else {
            ToastCenter.shared.error("至少保留一个通知邮箱")
            return
        }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.updateNotificationRecipients(tenantId: item.id, emails: next)
                    notifyEmails = next
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func loadMfa(_ item: TenantItem, refresh: Bool = false) async {
        mfaLoading = true
        mfaStatusText = "加载中…"
        mfaDetailLines = []
        defer { mfaLoading = false }
        do {
            let raw = try await service.mfaStatus(tenantId: item.id, refresh: refresh)
            if let ok = raw["success"] as? Bool, ok {
                let data = (raw["data"] as? [String: Any]) ?? raw
                mfaEmailEnabled = (data["emailEnabled"] as? Bool)
                    ?? (data["enableEmail"] as? Bool)
                    ?? false
                mfaStatusText = mfaEmailEnabled ? "邮箱 MFA：已启用" : "邮箱 MFA：未启用"
                var lines: [String] = []
                for (k, v) in data where k != "success" {
                    lines.append("\(k): \(v)")
                }
                mfaDetailLines = lines.sorted()
            } else {
                mfaStatusText = (raw["message"] as? String) ?? "获取 MFA 状态失败"
            }
        } catch {
            mfaStatusText = error.localizedDescription
        }
    }

    func setEmailMfa(_ item: TenantItem, enable: Bool) {
        let title = enable ? "启用邮箱 MFA" : "关闭邮箱 MFA"
        guard AppAlert.confirm(title: title, message: "将应用于当前租户下用户，是否继续？") else { return }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.toggleEmailMFA(tenantId: item.id, enable: enable)
                    await loadMfa(item)
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func resetMfa(_ item: TenantItem) {
        guard AppAlert.confirm(title: "重置 MFA", message: "确定重置该租户账号因子？") else { return }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.resetAccountFactor(tenantId: item.id)
                    await loadMfa(item)
                    AppAlert.info(title: "成功", message: "MFA 已重置")
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Traffic / Audit / Email / Social / Quota / Volumes

    func openTraffic(_ item: TenantItem) {
        activeSheet = .traffic(item)
        Task {
            do {
                let cfg = try await service.trafficAlert(tenantId: item.id)
                trafficThreshold = cfg.thresholdText
                trafficAutoShutdown = cfg.autoShutdown ?? false
                trafficStats = cfg.statisticsEnabled ?? true
            } catch {
                trafficThreshold = ""
            }
            // 同步加载通知邮箱列表供预警弹窗展示
            await loadNotifyEmails(item)
        }
    }

    func saveTraffic(_ item: TenantItem) {
        guard let t = Double(trafficThreshold), t > 0 else {
            ToastCenter.shared.error("请设置有效的预警阈值")
            return
        }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.saveTrafficAlert(
                        tenantId: item.id,
                        threshold: t,
                        autoShutdown: trafficAutoShutdown,
                        stats: trafficStats
                    )
                    activeSheet = nil
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func openAudit(_ item: TenantItem) {
        let today = Self.todayDateString()
        auditParent = item
        resetAuditPagination()
        // 默认近 1 天，对齐原项目 mobile/audit_log.ftl
        auditStart = today
        auditEnd = today
        Task { await loadAuditFirstPage() }
    }

    func closeAudit() {
        auditParent = nil
        resetAuditPagination()
        auditLoading = false
        auditLoadingMore = false
    }

    /// 快捷区间按钮：近 N 天（含今天）
    func applyAuditQuickRange(_ days: Int) {
        guard days > 0 else { return }
        let today = Date()
        let calendar = Calendar.current
        let from = calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
        auditStart = Self.auditDateFormatter.string(from: from)
        auditEnd = Self.auditDateFormatter.string(from: today)
        guard let item = auditParent else { return }
        searchAudit(item)
    }

    /// 快捷区间「近 N 天」当前是否生效（用于 chip 高亮）。
    /// 用日期值反推而非存状态，避免手动改日期后 chip 高亮与实际区间不一致。
    func isAuditQuickRangeActive(_ days: Int) -> Bool {
        guard days > 0 else { return false }
        let today = Date()
        let calendar = Calendar.current
        let from = calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
        return auditStart == Self.auditDateFormatter.string(from: from)
            && auditEnd == Self.auditDateFormatter.string(from: today)
    }

    /// 当前日期区间是否不匹配任何快捷区间（「自定义」高亮）
    var isAuditRangeCustom: Bool {
        [1, 3, 7, 30].allSatisfy { !isAuditQuickRangeActive($0) }
    }

    func searchAudit(_ item: TenantItem) {
        let start = auditStart.trimmingCharacters(in: .whitespacesAndNewlines)
        let endRaw = auditEnd.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = endRaw.isEmpty ? start : endRaw

        guard !start.isEmpty else {
            ToastCenter.shared.error("请选择开始日期")
            return
        }
        // 格式校验：非 yyyy-MM-dd 直接拦下。后端 LocalDate.parse 会抛参数异常，
        // 若不在前端拦住，用户会拿到一条语义不清的错误。
        guard Self.isValidAuditDate(start), Self.isValidAuditDate(end),
              let startDate = Self.auditDateFormatter.date(from: start),
              let endDate = Self.auditDateFormatter.date(from: end) else {
            ToastCenter.shared.error("日期格式不正确，应为 yyyy-MM-dd")
            return
        }
        guard startDate <= endDate else {
            ToastCenter.shared.error("开始日期不能晚于结束日期")
            return
        }
        // 区间上限 90 天：与后端一致，提前拦下（超限在后端会被参数异常拦掉）
        let spanDays = (Calendar.current.dateComponents([.day], from: startDate, to: endDate).day ?? 0) + 1
        guard spanDays <= Self.auditMaxRangeDays else {
            ToastCenter.shared.error("日期范围不能超过 90 天（当前 \(spanDays) 天）")
            return
        }

        auditEnd = end
        resetAuditPagination()
        Task { await loadAuditFirstPage() }
    }

    /// 刷新当前查询（清空已加载行，从第一页重拉）
    func reloadAudit() {
        guard auditParent != nil else { return }
        resetAuditPagination()
        Task { await loadAuditFirstPage() }
    }

    /// 「加载更多」：带 nextToken 请求并追加到列表尾部，已有行不消失
    func loadMoreAudit() {
        guard auditHasMore, !auditLoading, !auditLoadingMore else { return }
        guard auditPageItems.count < auditRowLimit else { return }
        auditLoadingMore = true
        Task {
            await fetchAuditPage(token: auditNextToken, append: true)
            auditLoadingMore = false
        }
    }

    /// 是否已达加载上限
    var auditReachedLimit: Bool {
        auditPageItems.count >= auditRowLimit
    }

    /// 底部文案：已加载 N 条 [· 还有更多 / · 已达上限，请缩小时间范围]
    var auditFooterText: String {
        let loaded = auditPageItems.count
        if auditReachedLimit {
            return "已加载 \(loaded) 条 · 已达上限，请缩小时间范围"
        }
        return auditHasMore ? "已加载 \(loaded) 条 · 还有更多" : "已加载 \(loaded) 条"
    }

    private func resetAuditPagination() {
        auditNextToken = nil
        auditPageItems = []
        auditHasMore = false
        auditMock = false
        auditError = nil
    }

    private func loadAuditFirstPage() async {
        auditLoading = true
        defer { auditLoading = false }
        await fetchAuditPage(token: nil, append: false)
    }

    /// 统一取数：append=false 覆盖（首屏/刷新），append=true 追加（加载更多）
    private func fetchAuditPage(token: String?, append: Bool) async {
        guard let item = auditParent else { return }
        do {
            let result = try await service.auditLogs(
                tenantId: item.id,
                start: auditStart.isEmpty ? nil : auditStart,
                end: auditEnd.isEmpty ? nil : auditEnd,
                pageToken: token
            )
            auditMock = result.mock
            if append {
                auditPageItems.append(contentsOf: result.items)
            } else {
                auditPageItems = result.items
            }
            if auditPageItems.count >= auditRowLimit {
                auditPageItems = Array(auditPageItems.prefix(auditRowLimit))
                auditNextToken = nil
            } else {
                auditNextToken = result.nextPageToken
            }
            auditHasMore = !(auditNextToken ?? "").isEmpty
            auditError = nil
        } catch {
            auditError = error.localizedDescription
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    private static let auditDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// 严格校验 yyyy-MM-dd：正则 + 实际可解析（拦掉 2026-02-31 这类）
    private static func isValidAuditDate(_ s: String) -> Bool {
        guard s.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil else {
            return false
        }
        return auditDateFormatter.date(from: s) != nil
    }

    private static func todayDateString() -> String {
        auditDateFormatter.string(from: Date())
    }

    func openEmail(_ item: TenantItem) {
        activeSheet = .email(item)
        emailDomain = ""
        emailTestAddress = ""
        emailEnabled = item.emailEnable == 1
        emailViewOnly = item.emailEnable == 1
        emailInfo = item.emailEnable == 1 ? "已启用（可重置域名或禁用）" : "未启用"
        Task {
            do {
                let info = try await service.emailTenantGet(tenantId: item.id)
                // Web: res.data[0].domainName
                if let data = info["data"] as? [[String: Any]], let first = data.first {
                    emailDomain = (first["domainName"] as? String)
                        ?? (first["emailDomain"] as? String)
                        ?? emailDomain
                } else if let data = info["data"] as? [String: Any] {
                    emailDomain = (data["domainName"] as? String)
                        ?? (data["emailDomain"] as? String)
                        ?? emailDomain
                }
                if let d = info["emailDomain"] as? String { emailDomain = d }
                if let m = info["message"] as? String { emailInfo = m }
            } catch { /* optional */ }
        }
    }

    func enableEmail(_ item: TenantItem) {
        let domain = emailDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else {
            ToastCenter.shared.error("请输入邮箱域名")
            return
        }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.enableEmail(tenantId: item.id, domain: domain)
                    activeSheet = nil
                    await reload()
                    AppAlert.info(title: "成功", message: "邮箱服务已启用")
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func disableEmail(_ item: TenantItem) {
        guard AppAlert.confirm(title: "禁用邮箱服务", message: "确定禁用该租户邮箱服务？") else { return }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.disableEmail(tenantId: item.id)
                    activeSheet = nil
                    await reload()
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func testEmailService(_ item: TenantItem) {
        let to = emailTestAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard to.contains("@") else {
            ToastCenter.shared.error("请输入测试收件邮箱")
            return
        }
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.testEmail(tenantId: item.id, testEmail: to)
                    AppAlert.info(title: "已发送", message: "测试邮件已提交")
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func openSocial(_ item: TenantItem) {
        activeSheet = .social(item)
        resetSocialDraft(item)
        Task {
            await LoadingHUD.shared.during {
                do {
                    async let types = service.socialTypes()
                    async let list = service.socialList(tenantId: item.id)
                    socialTypes = try await types
                    socialItems = try await list
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func resetSocialDraft(_ item: TenantItem) {
        socialDraft = TenantSocialItem()
        socialDraft.tenantId = item.id
        socialDraft.cloudType = item.cloudType
        socialDraft.socialStatus = "active"
    }

    func editSocial(_ item: TenantItem, social: TenantSocialItem) {
        socialDraft = social
        socialDraft.tenantId = item.id
    }

    func saveSocial(_ item: TenantItem) {
        socialDraft.tenantId = item.id
        guard !socialDraft.socialTypeStr.isEmpty, !socialDraft.clientId.isEmpty else {
            ToastCenter.shared.error("请填写类型与 Client ID")
            return
        }
        Task {
            await LoadingHUD.shared.during {
                do {
                    if socialDraft.id > 0 {
                        try await service.socialUpdate(socialDraft)
                    } else {
                        try await service.socialAdd(socialDraft)
                    }
                    socialItems = try await service.socialList(tenantId: item.id)
                    resetSocialDraft(item)
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func toggleSocial(_ item: TenantItem, social: TenantSocialItem, enable: Bool) {
        Task {
            await LoadingHUD.shared.during {
                do {
                    var s = social
                    s.tenantId = item.id
                    s.socialStatus = enable ? "active" : "disabled"
                    if enable {
                        try await service.socialEnable(s)
                    } else {
                        try await service.socialDisable(s)
                    }
                    socialItems = try await service.socialList(tenantId: item.id)
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func quotaCache(body: [String: Any]? = nil, clear: Bool = false) async throws -> QuotaCacheStats {
        let presentation = quotaPresentation
        let stats = try await service.quotaCache(body: body, clear: clear)
        if clear, presentation == quotaPresentation {
            quotaItems = []
            quotaSummary = nil
            quotaSummaryTenantId = ""
            quotaRegionLabel = ""
            quotaCacheLabel = ""
            quotaPage = 0
            quotaHasNext = false
        }
        return stats
    }

    func openQuota(_ item: TenantItem) {
        let presentation = UUID()
        quotaPresentation = presentation
        quotaCacheLabel = ""
        quotaParent = item
        quotaPage = 0
        quotaPageSize = 20
        quotaService = "compute"
        quotaItems = []
        quotaError = ""
        quotaRegionLabel = ""
        quotaHasNext = false
        quotaLoading = true
        quotaHasLoadedOnce = false
        quotaTenantId = "\(item.id)"
        quotaRegions = []
        quotaSummary = nil
        quotaSummaryLoading = false
        quotaSummaryError = ""
        quotaSummaryTenantId = ""
        Task {
            let regions = (try? await service.listRegions(parentId: item.id)) ?? []
            guard quotaPresentation == presentation else { return }
            quotaRegions = regions.filter { Int64($0.id) != nil }
            quotaTenantId = quotaRegions.first?.id ?? "\(item.id)"
            quotaLoading = false
            await queryQuota(page: 0)
        }
    }

    func closeQuota() {
        quotaPresentation = nil
        quotaCacheLabel = ""
        quotaParent = nil
        quotaRegions = []
        quotaItems = []
        quotaError = ""
        quotaRegionLabel = ""
        quotaHasNext = false
        quotaSummary = nil
        quotaSummaryLoading = false
        quotaSummaryError = ""
        quotaSummaryTenantId = ""
        quotaLoading = false
        quotaPage = 0
        quotaTenantId = ""
    }

    /// 独立刷新 Always Free 汇总（仅在首次查询、切换租户或显式刷新时触发；分页与切服务类型绝不覆盖）
    private func loadQuotaAlwaysFreeSummary(tenantId tid: Int64, presentation: UUID, reload: Bool, refresh: Bool) async {
        let tidStr = "\(tid)"
        guard quotaPresentation == presentation, quotaTenantId == tidStr else { return }
        if !reload, quotaSummaryTenantId == tidStr, quotaSummary != nil, quotaSummaryError.isEmpty {
            return
        }
        let request = UUID()
        quotaSummaryRequest = request
        quotaSummaryLoading = true
        quotaSummaryError = ""
        if quotaSummaryTenantId != tidStr {
            quotaSummary = nil
        }
        defer {
            if quotaPresentation == presentation, quotaSummaryRequest == request {
                quotaSummaryLoading = false
            }
        }
        do {
            let summary = try await service.alwaysFreeQuotaSummary(tenantId: tid, refresh: refresh)
            guard quotaPresentation == presentation, quotaSummaryRequest == request else { return }
            quotaSummary = summary
            quotaSummaryTenantId = tidStr
        } catch {
            guard quotaPresentation == presentation, quotaSummaryRequest == request else { return }
            quotaSummary = nil
            quotaSummaryTenantId = tidStr
            quotaSummaryError = error.localizedDescription
        }
    }

    func queryQuota(page: Int? = nil, refreshSummary: Bool = false, refresh: Bool = false) async {
        guard !quotaLoading, let presentation = quotaPresentation else { return }
        guard let tid = Int64(quotaTenantId) else {
            ToastCenter.shared.error("请选择租户")
            return
        }
        if let page = page { quotaPage = page }
        // 首次查询、切换租户或显式刷新时并行刷新独立 Always Free 汇总；翻页/改每页条数不改动汇总
        let needSummary = refreshSummary || refresh || quotaSummaryTenantId != "\(tid)" || quotaSummary == nil
        if needSummary {
            Task {
                await loadQuotaAlwaysFreeSummary(
                    tenantId: tid, presentation: presentation, reload: refreshSummary || refresh, refresh: refresh
                )
            }
        }
        quotaLoading = true
        quotaCacheLabel = ""
        quotaError = ""
        defer {
            if quotaPresentation == presentation {
                quotaLoading = false
                quotaHasLoadedOnce = true
            }
        }
        do {
            let r = try await service.quota(
                tenantId: tid,
                service: quotaService,
                page: quotaPage,
                pageSize: quotaPageSize,
                refresh: refresh
            )
            guard quotaPresentation == presentation else { return }
            if let err = r["error"] as? String {
                quotaError = err
                quotaItems = []
                return
            }
            quotaCacheLabel = QuotaCacheStats.label(r)
            let parsed = TenantQuotaItem.parseList(from: r)
            quotaItems = parsed.items
            quotaPage = parsed.page
            quotaHasNext = parsed.hasNext
            quotaRegionLabel = parsed.region
        } catch {
            guard quotaPresentation == presentation else { return }
            quotaError = error.localizedDescription
            quotaItems = []
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    func openVolumes(_ item: TenantItem) {
        activeSheet = .bootVolumes(item)
        volumes = []
        editingVolumeId = nil
        volumesLoading = true
        volumesBusy = false
        Task { await reloadVolumes(item) }
    }

    /// - Parameter quiet: 保存/删除后刷新时为 true，仅用 volumesBusy 遮罩，避免闪两次 loading。
    func reloadVolumes(_ item: TenantItem, quiet: Bool = false) async {
        if !quiet { volumesLoading = true }
        defer { if !quiet { volumesLoading = false } }
        do {
            volumes = try await service.bootVolumes(tenantId: item.id)
        } catch {
            volumes = []
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    func beginEditVolume(_ v: TenantBootVolume) {
        editingVolumeId = v.id
        editVolumeName = v.displayName
        editVolumeVpus = Double(v.vpusPerGB > 0 ? v.vpusPerGB : 10)
    }

    func saveVolumeEdit(for item: TenantItem) {
        guard let vid = editingVolumeId else { return }
        let name = editVolumeName.trimmingCharacters(in: .whitespacesAndNewlines)
        // Web: VPUs 10–120 step 10
        let raw = Int64(editVolumeVpus.rounded())
        let vpus = max(10 as Int64, min(120 as Int64, (raw / 10) * 10))
        let tenantId = item.id
        Task {
            await self.runSheetBusy(flag: \.volumesBusy) {
                try await self.service.updateBootVolume(tenantId: tenantId, volumeId: vid, name: name, vpus: vpus)
                self.editingVolumeId = nil
                await self.reloadVolumes(item, quiet: true)
            }
        }
    }

    func deleteVolume(for item: TenantItem, volume: TenantBootVolume) {
        guard AppAlert.confirm(title: "删除引导卷", message: "确定删除 \(volume.displayName)？") else { return }
        Task {
            await self.runSheetBusy(flag: \.volumesBusy) {
                try await self.service.deleteBootVolume(tenantId: item.id, volumeId: volume.id)
                await self.reloadVolumes(item, quiet: true)
            }
        }
    }

    // MARK: - Account check / Import / Export

    func startAccountCheck() {
        checkLines = []
        checkResult = nil
        checkPercent = 0
        activeSheet = .accountCheck
        // Box counters so SSE callback can mutate without capturing var across concurrency
        let counters = CheckCounters()
        Task {
            do {
                try await service.streamSSE(path: "/tenants/checkAccountsStream") { event, data in
                    DispatchQueue.main.async {
                        if event == "start" {
                            if let raw = data.data(using: .utf8),
                               let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] {
                                counters.total = obj["total"] as? Int ?? 0
                                self.checkLines.append((obj["message"] as? String) ?? data)
                            } else {
                                self.checkLines.append(data)
                            }
                        } else if event == "progress" {
                            counters.processed += 1
                            self.checkLines.append(data)
                            if counters.total > 0 {
                                self.checkPercent = min(100, counters.processed * 100 / counters.total)
                            }
                        } else if event == "complete" {
                            self.checkPercent = 100
                            if let raw = data.data(using: .utf8),
                               let r = try? JSONDecoder().decode(TenantAccountCheckResult.self, from: raw) {
                                self.checkResult = r
                            }
                            self.checkLines.append("检测完成")
                        } else if event == "error" {
                            ToastCenter.shared.error(data)
                        }
                    }
                }
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func openExportAll() {
        resetExportForm()
        activeSheet = .exportAll
        // Web: 打开导出即自动 POST sendExportCode
        sendExportCode(silentIfAlready: false)
    }

    func openExportOne(_ item: TenantItem) {
        resetExportForm()
        activeSheet = .exportOne(item)
        sendExportCode(silentIfAlready: false)
    }

    private func resetExportForm() {
        exportCode = ""
        exportSent = false
        exportSending = false
    }

    /// 发送导出验证码（Telegram/通知终端，非邮箱）。
    /// - Parameter silentIfAlready: 预留；当前每次调用都会请求后端。
    func sendExportCode(silentIfAlready: Bool = false) {
        if exportSending { return }
        if silentIfAlready, exportSent { return }
        exportSending = true
        Task { @MainActor in
            do {
                try await service.sendExportCode()
                exportSent = true
                ToastCenter.shared.success("验证码已发送至通知终端")
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
            exportSending = false
        }
    }

    func doExportAll() {
        runExport(defaultName: "all_tenants_data.json") {
            try await self.service.exportAll(code: $0)
        }
    }

    func doExportOne(_ item: TenantItem) {
        runExport(defaultName: "tenant_\(item.id)_data.json") {
            try await self.service.exportTenant(id: item.id, code: $0)
        }
    }

    /// 校验验证码 → 拉 JSON → 关 sheet → 系统保存面板（避免 sheet 与 NSSavePanel 叠层冲突）。
    private func runExport(defaultName: String, fetch: @escaping (String) async throws -> (Data, String?)) {
        let code = exportCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.range(of: "^[A-Z0-9]{8}$", options: .regularExpression) != nil else {
            ToastCenter.shared.error("请输入 8 位大写字母/数字验证码")
            return
        }
        Task { @MainActor in
            do {
                let (data, name) = try await LoadingHUD.shared.during {
                    try await fetch(code)
                }
                let out = Self.prettyJSONData(data) ?? data
                let fileName = name ?? defaultName
                activeSheet = nil
                exportCode = ""
                // 等 sheet 收起后再弹保存面板
                try? await Task.sleep(nanoseconds: 180_000_000)
                saveData(out, suggested: fileName)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    /// Web 侧 `JSON.stringify(code, null, 2)` 对齐：导出可读 JSON。
    private static func prettyJSONData(_ data: Data) -> Data? {
        guard let obj = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted])
        else { return nil }
        return pretty
    }

    func importJSON() {
        let panel = NSOpenPanel()
        panel.allowedFileTypes = ["json"]
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await LoadingHUD.shared.during {
                do {
                    let data = try Data(contentsOf: url)
                    try await service.importJSON(data)
                    await reload()
                    AppAlert.info(title: "导入成功", message: "租户数据已导入")
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Native subpages (no WebEmbed)

    func openBoot(_ item: TenantItem) {
        bootArchitecture = "ARM"
        bootOcpu = "4"; bootMemory = "24"; bootDisk = "50"
        bootLoopTime = "60"; bootCount = "1"; bootDayGap = ""
        bootRemark = "\(item.tenantPrimaryName)-arm-high"
        bootImages = []; bootOSList = []; bootSelectedOS = ""
        bootVersions = []; bootSelectedVersion = ""; bootImageId = ""
        bootRootPassword = randomPassword()
        bootSelectedRegionTenantId = "\(item.id)"
        bootRegionOptions = [
            TenantRegionOption(id: "\(item.id)", tenancyName: item.tenantPrimaryName, region: item.region, isHomeRegion: true)
        ]
        bootPageParent = item
        Task {
            do {
                let regs = try await service.listRegions(parentId: item.id)
                if !regs.isEmpty {
                    bootRegionOptions = regs
                    bootSelectedRegionTenantId = regs[0].id
                }
                await loadBootImages(tenantId: Int64(bootSelectedRegionTenantId) ?? item.id)
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func closeBootCreate() {
        bootPageParent = nil
        bootImages = []; bootOSList = []; bootVersions = []
    }

    func loadBootImages(tenantId: Int64, refresh: Bool = false) async {
        bootImagesLoading = true
        bootImagesError = nil
        defer { bootImagesLoading = false }
        do {
            let imgs = try await service.querySystemImages(tenantId: tenantId, shapeType: bootArchitecture, refresh: refresh)
            bootImages = imgs
            let oss = Array(Set(imgs.map(\.operatingSystem))).sorted()
            bootOSList = oss
            let previousOS = bootSelectedOS
            let previousVersion = bootSelectedVersion
            let nextOS = refresh && oss.contains(previousOS) ? previousOS : (oss.first ?? "")
            applyBootOS(nextOS)
            if refresh, nextOS == previousOS, bootVersions.contains(where: { $0.operatingSystemVersion == previousVersion }) {
                applyBootVersion(previousVersion)
            }
        } catch {
            bootImages = []; bootOSList = []; bootSelectedOS = ""
            bootVersions = []; bootSelectedVersion = ""; bootImageId = ""
            bootImagesError = error.localizedDescription
        }
    }

    func applyBootOS(_ os: String) {
        bootSelectedOS = os
        // 语义化倒序排列（24.04 > 22.04 > 20.04），新版本优先
        bootVersions = TenantImageInfo.sortedByVersion(bootImages.filter { $0.operatingSystem == os })
        if let v = bootVersions.first {
            bootSelectedVersion = v.operatingSystemVersion
            bootImageId = v.imageId
        } else {
            bootSelectedVersion = ""
            bootImageId = ""
        }
    }

    func applyBootVersion(_ ver: String) {
        bootSelectedVersion = ver
        if let hit = bootVersions.first(where: { $0.operatingSystemVersion == ver }) {
            bootImageId = hit.imageId
        }
    }

    /// 打开极速开机预设弹窗（ARM 4C24G / AMD Micro 一键创建，底部可切完整开机工作台）
    func openQuickBoot(_ item: TenantItem) {
        FloatingMenuDismiss.all()
        bootRegionOptions = []
        activeSheet = .quickBoot(item)
        Task {
            do {
                let list = try await service.listRegions(parentId: item.id)
                self.bootRegionOptions = list
            } catch {
                self.bootRegionOptions = []
            }
        }
    }

    func submitQuickBoot(
        item: TenantItem,
        regionTenantId: String,
        isArm: Bool,
        loopSeconds: Int
    ) async -> Bool {
        guard AppAlert.confirmOracleApiBootRisk() else { return false }
        let tidStr = regionTenantId.isEmpty ? "\(item.id)" : regionTenantId
        let tidNum = Int64(tidStr) ?? item.id
        let shapeType = isArm ? "ARM" : "AMD"
        do {
            let images = TenantImageInfo.sortedByVersion(try await service.querySystemImages(tenantId: tidNum, shapeType: shapeType))
            let preferred = images.first(where: {
                $0.operatingSystem.localizedCaseInsensitiveContains("ubuntu")
                    && $0.operatingSystemVersion.contains("24")
            }) ?? images.first(where: {
                $0.operatingSystem.localizedCaseInsensitiveContains("ubuntu")
            }) ?? images.first

            guard let img = preferred, !img.imageId.isEmpty else {
                ToastCenter.shared.error("未能获取到可用系统镜像，请前往完整开机工作台手动选择")
                return false
            }

            let fields: [String: String] = [
                "tenantId": tidStr,
                "ocpu": isArm ? "4" : "1",
                "memory": isArm ? "24" : "1",
                "disk": "50",
                "architecture": shapeType,
                "loopTime": "\(loopSeconds)",
                "instanceCount": "1",
                "rootPassword": randomPassword(),
                "imageId": img.imageId,
                "operatingSystem": img.operatingSystem.isEmpty ? "Canonical Ubuntu" : img.operatingSystem,
                "operatingSystemVersion": img.operatingSystemVersion.isEmpty ? "24.04" : img.operatingSystemVersion,
                "dayGap": "0",
                "remark": isArm ? "QuickBoot ARM 满配" : "QuickBoot AMD 保活",
                "notifyFlag": "NO",
                "cloudType": "1"
            ]
            try await service.saveBootInstance(fields: fields)
            activeSheet = nil
            ToastCenter.shared.success("极速开机任务已创建（\(isArm ? "ARM 满配" : "AMD 保活")）")
            await reload()
            return true
        } catch {
            ToastCenter.shared.error(error.localizedDescription)
            return false
        }
    }

    func submitBoot(_ item: TenantItem) {
        guard !bootImageId.isEmpty else {
            ToastCenter.shared.error("请选择系统镜像")
            return
        }
        guard AppAlert.confirmOracleApiBootRisk() else { return }
        let tid = bootSelectedRegionTenantId.isEmpty ? "\(item.id)" : bootSelectedRegionTenantId
        let fields: [String: String] = [
            "tenantId": tid,
            "ocpu": bootOcpu,
            "memory": bootMemory,
            "disk": bootDisk,
            "architecture": bootArchitecture,
            "loopTime": bootLoopTime,
            "instanceCount": bootCount,
            "rootPassword": bootRootPassword.isEmpty ? randomPassword() : bootRootPassword,
            "imageId": bootImageId,
            "operatingSystem": bootSelectedOS,
            "operatingSystemVersion": bootSelectedVersion,
            "dayGap": bootDayGap,
            "remark": bootRemark.trimmingCharacters(in: .whitespacesAndNewlines),
            "notifyFlag": "NO",
            "cloudType": "1"
        ]
        Task {
            await LoadingHUD.shared.during {
                do {
                    try await service.saveBootInstance(fields: fields)
                    bootPageParent = nil
                    activeSheet = nil
                    AppAlert.info(title: "成功", message: "开机任务已创建")
                    await reload()
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    /// 进入 Web「租户详情」整页（`/tenants/regionList`），非弹框
    func openRegionList(_ item: TenantItem) {
        // 先收起浮层菜单，避免与详情页切换叠在同一窗口 contentView 时布局冲突
        FloatingMenuDismiss.all()
        detailParent = item
        detailRows = []
        selectedRegionId = item.id
        detailError = nil
        detailNamesHidden = namesHidden
        detailLoading = true
        detailInstanceCount = 0
        detailRunningCount = 0
        detailBootTaskCount = 0
        Task { await reloadDetail() }
    }

    func closeDetail() {
        FloatingMenuDismiss.all()
        detailParent = nil
        detailRows = []
        selectedRegionId = nil
        detailInstanceCount = 0
        detailRunningCount = 0
        detailBootTaskCount = 0
        detailError = nil
        detailLoading = false
        regionChildren = []
    }

    func reloadDetail() async {
        guard let parent = detailParent else { return }
        detailLoading = true
        detailError = nil
        defer { detailLoading = false }
        do {
            // 优先全量接口（含 openBootFlag / apiSynced / supportAI / createdAt）
            let full = try await service.regionListDetail(tenantId: parent.id)
            if !full.isEmpty {
                detailRows = Self.uniqueDetailRows(full)
                regionChildren = detailRows.map {
                    TenantRegionOption(
                        id: "\($0.id)",
                        tenancyName: $0.displayName,
                        userName: $0.userName,
                        region: $0.region,
                        tenantId: $0.tenantId,
                        defName: $0.defName,
                        isHomeRegion: $0.isHomeRegion,
                        hasChildren: $0.hasChildren
                    )
                }
            } else {
                // 空结果时兜底 listRegions
                let regs = try await service.listRegions(parentId: parent.id)
                regionChildren = regs
                detailRows = Self.uniqueDetailRows(detailRowsFallback(parent: parent, regs: regs))
            }
        } catch {
            detailError = error.localizedDescription
            // 兜底：列表上的 children（按 id 去重，避免 SwiftUI ForEach 崩溃）
            if !parent.children.isEmpty {
                detailRows = Self.uniqueDetailRows([parent] + parent.children)
            } else {
                detailRows = [parent]
            }
        }

        // 默认选中 home region 或首个区域
        if selectedRegionId == nil || !detailRows.contains(where: { $0.id == selectedRegionId }) {
            selectedRegionId = detailRows.first(where: { $0.isHomeRegion })?.id ?? detailRows.first?.id
        }

        if let active = activeRegionRow {
            await loadScopedResources(for: active.id)
        }
    }

    func selectRegion(_ id: Int64) {
        selectedRegionId = id
        Task {
            await loadScopedResources(for: id)
        }
    }

    func loadScopedResources(for tenantId: Int64) async {
        detailScopedLoading = true
        defer { detailScopedLoading = false }
        let instService = InstancesService(baseURL: session.serverURL)
        let bootService = BootService(baseURL: session.serverURL)
        do {
            async let instTask = instService.list(page: 0, size: 500, tenantId: "\(tenantId)")
            async let bootTask = bootService.list(page: 0, size: 500, tenantId: "\(tenantId)")
            let (instList, bootList) = try await (instTask, bootTask)
            await MainActor.run {
                self.detailInstanceCount = instList.content.count
                self.detailRunningCount = instList.content.filter { $0.state.uppercased() == "RUNNING" }.count
                // 仅统计正在进行中（开机中/高频发包）的任务数：openBootFlag 为 true 或 status == 1
                let runningTasks = bootList.content.filter { $0.openBootFlag || $0.status == 1 }
                self.detailBootTaskCount = runningTasks.count
            }
        } catch {
            await MainActor.run {
                self.detailInstanceCount = 0
                self.detailRunningCount = 0
                self.detailBootTaskCount = 0
            }
        }
    }

    func syncActiveRegion() async {
        guard let row = activeRegionRow else { return }
        isSyncingRegion = true
        defer { isSyncingRegion = false }
        do {
            ToastCenter.shared.show("开始同步区域 \(row.region) 实例…", style: .info)
            try await service.syncOci(tenantId: row.id)
            await reloadDetail()
            ToastCenter.shared.success("实例同步完成（\(detailInstanceCount) 个实例）")
        } catch {
            ToastCenter.shared.error("同步失败: \(error.localizedDescription)")
        }
    }

    /// 保留首次出现顺序，去掉重复 id（regionList 父+子、兜底 children 偶发重复）
    private static func uniqueDetailRows(_ rows: [TenantItem]) -> [TenantItem] {
        var seen = Set<Int64>()
        var out: [TenantItem] = []
        out.reserveCapacity(rows.count)
        for row in rows {
            // id==0 多为解码失败占位，仍展示但后面用 offset identity 保证安全
            if row.id != 0 {
                if seen.contains(row.id) { continue }
                seen.insert(row.id)
            }
            out.append(row)
        }
        return out
    }

    private func detailRowsFallback(parent: TenantItem, regs: [TenantRegionOption]) -> [TenantItem] {
        var known: [Int64: TenantItem] = [:]
        for t in [parent] + parent.children { known[t.id] = t }
        if regs.isEmpty { return [parent] }
        return regs.map { r in
            if let id = Int64(r.id), let full = known[id] {
                var merged = full
                if merged.region.isEmpty { merged.region = r.region }
                if merged.defName.isEmpty { merged.defName = parent.defName }
                merged.isHomeRegion = r.isHomeRegion || full.isHomeRegion
                return merged
            }
            return r.toTenantItem(fallback: parent)
        }
    }

    func syncDetailRow(_ item: TenantItem) {
        startOciSync(item, afterSuccess: { [weak self] in
            await self?.reloadDetail()
        })
    }

    /// 对齐 Web `handleSync`：进度条 + 长超时请求，避免 60s 误超时。
    private func startOciSync(_ item: TenantItem, afterSuccess: @escaping () async -> Void) {
        syncTickerTask?.cancel()
        syncPercent = 0
        syncPhase = .running
        syncTenantName = item.displayName
        syncStatusText = "正在同步 OCI 资源…"
        activeSheet = .syncProgress(tenantId: item.id, name: item.displayName)

        // 假进度：约 180s 爬到 98%（与 Web 一致）；真实完成再拉到 100%
        syncTickerTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            let totalSeconds: Double = 180
            var elapsed: Double = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000) // 0.25s 更丝滑
                guard !Task.isCancelled else { return }
                switch self.syncPhase {
                case .success, .error:
                    return
                case .running, .waitingLong:
                    break
                }
                elapsed += 0.25
                if elapsed >= totalSeconds {
                    if self.syncPhase == .running {
                        self.syncPhase = .waitingLong
                        self.syncPercent = 98
                        self.syncStatusText = "同步时间较长，仍在等待服务端完成…"
                    }
                    continue
                }
                let p = min(98, (elapsed / totalSeconds) * 100)
                if p > self.syncPercent { self.syncPercent = p }
            }
        }

        let tenantId = item.id
        Task { [weak self] in
            guard let self = self else { return }
            do {
                try await self.service.syncOci(tenantId: tenantId)
                await MainActor.run {
                    self.syncTickerTask?.cancel()
                    self.syncPercent = 100
                    self.syncPhase = .success
                    self.syncStatusText = "同步成功"
                }
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                await MainActor.run {
                    if case .syncProgress(let id, _) = self.activeSheet, id == tenantId {
                        self.activeSheet = nil
                    }
                }
                await afterSuccess()
            } catch {
                let msg = error.localizedDescription
                let friendly: String = {
                    let lower = msg.lowercased()
                    if lower.contains("timed out") || lower.contains("timeout") || lower.contains("超时") {
                        return "同步超时，请稍后重试或检查网络"
                    }
                    return msg.isEmpty ? "同步失败" : msg
                }()
                await MainActor.run {
                    self.syncTickerTask?.cancel()
                    self.syncPhase = .error
                    self.syncStatusText = friendly
                    if self.syncPercent < 20 { self.syncPercent = 20 }
                }
            }
        }
    }

    func dismissSyncProgress() {
        syncTickerTask?.cancel()
        syncTickerTask = nil
        if case .syncProgress = activeSheet {
            activeSheet = nil
        }
    }

    /// 详情页 → 实例列表（Web `/oci/list?tenantId=`）
    func openInstancesList(_ item: TenantItem) {
        let parent = detailParent ?? item
        let parentId = "\(parent.id)"
        let regionId = "\(item.id)"
        // 租户名优先使用真实的租户名称（如 lsrndzz2），而非自定义别名
        let name = parent.displayName
        NavigationState.shared.openInstances(parentId: parentId, regionId: regionId, tenantName: name, parentTenant: parent)
    }

    /// 详情页 → 抢机/开机任务（Web `/boot/fullBootList?tenantId=`）
    func openBootTaskList(_ item: TenantItem) {
        let parent = detailParent ?? item
        let parentId = "\(parent.id)"
        let regionId = "\(item.id)"
        // 租户名优先使用真实的租户名称（如 lsrndzz2），而非自定义别名
        let name = parent.displayName
        NavigationState.shared.openBootTasks(parentId: parentId, regionId: regionId, tenantName: name, parentTenant: parent)
    }

    /// 当前 tab 的规则（computed，供 UI/内部统一取当前展示列表）
    var currentRules: [TenantSecurityRule] {
        rulesTab == "egress" ? egressRules : ingressRules
    }

    func openSecurityRules(_ item: TenantItem) {
        rulesTab = "ingress"
        ingressRules = []
        egressRules = []
        showAddRule = false
        rulesBusy = false
        activeSheet = .securityRules(item)
        loadSecurityRules(item)
    }

    func loadSecurityRules(_ item: TenantItem, refresh: Bool = false) {
        rulesLoading = true
        let tid = item.id
        Task {
            async let a = service.securityRules(tenantId: tid, type: "ingress", refresh: refresh)
            async let e = service.securityRules(tenantId: tid, type: "egress", refresh: refresh)
            do {
                let (ingress, egress) = try await (a, e)
                await MainActor.run {
                    self.ingressRules = ingress
                    self.egressRules = egress
                    self.rulesLoading = false
                }
            } catch {
                await MainActor.run {
                    ToastCenter.shared.error(error.localizedDescription)
                    self.ingressRules = []
                    self.egressRules = []
                    self.rulesLoading = false
                }
            }
        }
    }

    func switchRulesTab(_ tab: String, item: TenantItem) {
        rulesTab = tab
    }

    /// 由起止端口合并为提交字符串（对齐 Web portsToStr）
    private var mergedRulePorts: String {
        let s = rulePortStart.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = rulePortEnd.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        if e.isEmpty || e == s { return s }
        return "\(s)-\(e)"
    }

    func saveSecurityRule(_ item: TenantItem) {
        let source = ruleSource.trimmingCharacters(in: .whitespacesAndNewlines)
        let protocolValue = ruleProtocol
        let ports = mergedRulePorts
        guard !source.isEmpty else {
            ToastCenter.shared.error("请填写源地址")
            return
        }
        // 对齐 Web isDangerForm：开放全地址 + 全协议 / 高危端口 → 保存前二次确认
        if isDangerSecurityRule(protocolValue: protocolValue, source: source, ports: ports) {
            let ruleDesc = "\(protocolValue.uppercased()) · \(source)" + (ports.isEmpty ? "" : " · 端口: \(ports)")
            guard AppAlert.confirm(
                title: "高危安全规则",
                message: "该规则面向全网开放，可能将服务器暴露于公网攻击面，请确认是否继续？规则：\(ruleDesc)",
                confirmTitle: "已知晓风险，确认添加",
                style: .critical
            ) else { return }
        }
        Task {
            await self.runSheetBusy(flag: \.rulesBusy) {
                try await self.service.addSecurityRule(
                    tenantId: item.id,
                    type: self.rulesTab,
                    protocolValue: protocolValue,
                    source: source,
                    ports: ports
                )
                self.closeRuleForm()
                self.loadSecurityRules(item)
            }
        }
    }

    /// 对齐 Web openConfirm：开始编辑已有规则（回填表单）
    func beginEditRule(at index: Int) {        guard index < currentRules.count else { return }
        let rule = currentRules[index]
        editingRuleIndex = index
        ruleProtocol = normalizeProtocolForForm(rule.protocolValue)
        ruleSource = rule.source.isEmpty ? "0.0.0.0/0" : rule.source
        let portStr = rule.portsDisplay == "—" ? "" : rule.ports
        let split = splitPortRange(portStr)
        rulePortStart = split.start
        rulePortEnd = split.end
        rulePorts = portStr
        showAddRule = true
    }

    /// 对齐 Web strToPorts：拆分端口范围为起止（"80-443"→(80,443)，否则("80-443","")）
    private func splitPortRange(_ s: String) -> (start: String, end: String) {
        let parts = s.split(separator: "-", maxSplits: 1).map(String.init)
        if parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty {
            return (parts[0], parts[1])
        }
        return (s, "")
    }

    /// 对齐 Web 行「复制」：直接复制一条相同规则（应用高危二次确认）
    func copyRule(at index: Int, item: TenantItem) {
        guard index < currentRules.count else { return }
        let rule = currentRules[index]
        let source = rule.source.isEmpty ? "0.0.0.0/0" : rule.source
        let ports = rule.portsDisplay == "—" ? "" : rule.ports
        let proto = normalizeProtocolForForm(rule.protocolValue)
        // 复制高危规则同样需要二次确认
        if isDangerSecurityRule(protocolValue: proto, source: source, ports: ports) {
            let ruleDesc = "\(proto.uppercased()) · \(source)" + (ports.isEmpty ? "" : " · 端口: \(ports)")
            guard AppAlert.confirm(
                title: "高危安全规则",
                message: "该规则面向全网开放，可能将服务器暴露于公网攻击面，请确认是否继续？规则：\(ruleDesc)",
                confirmTitle: "已知晓风险，确认添加",
                style: .critical
            ) else { return }
        }
        Task {
            await self.runSheetBusy(flag: \.rulesBusy) {
                try await self.service.addSecurityRule(
                    tenantId: item.id,
                    type: self.rulesTab,
                    protocolValue: proto,
                    source: source,
                    ports: ports
                )
                self.loadSecurityRules(item)
            }
        }
    }

    func closeRuleForm() {
        showAddRule = false
        editingRuleIndex = nil
        // 重置表单字段（未保存取消时清空，避免残留）
        ruleProtocol = "tcp"
        ruleSource = "0.0.0.0/0"
        rulePorts = ""
        rulePortStart = ""
        rulePortEnd = ""
    }

    /// 新增规则：重置表单为默认值并打开表单
    func startAddRule() {
        editingRuleIndex = nil
        ruleProtocol = "tcp"
        ruleSource = "0.0.0.0/0"
        rulePorts = ""
        rulePortStart = ""
        rulePortEnd = ""
        showAddRule = true
    }

    private func normalizeProtocolForForm(_ proto: String) -> String {
        switch proto.lowercased() {
        case "6": return "tcp"
        case "17": return "udp"
        case "1", "icmp": return "icmp"
        case "all", "all protocols": return "all"
        default: return proto.isEmpty ? "tcp" : proto.lowercased()
        }
    }

    /// 对齐 Web isDangerForm：开放全地址(0.0.0.0/0 或 ::/0)且(全协议 或 高危端口) → 高危
    private func isDangerSecurityRule(protocolValue: String, source: String, ports: String) -> Bool {
        let openAll = source == "0.0.0.0/0" || source == "::/0"
        guard openAll else { return false }
        if protocolValue.lowercased() == "all" { return true }
        let dangerPortsPattern = "(^|,|-|\\b)(22|3389|3306|5432|6379|27017)(\\b|,|-|$)"
        if !ports.isEmpty, ports.range(of: dangerPortsPattern, options: .regularExpression) != nil { return true }
        return false
    }

    func deleteSecurityRule(at index: Int, item: TenantItem) {
        let composite = "\(item.id)_\(index)_\(rulesTab)"
        guard AppAlert.confirm(title: "删除规则", message: "确定删除该安全规则？") else { return }
        Task {
            await self.runSheetBusy(flag: \.rulesBusy) {
                try await self.service.deleteSecurityRule(compositeId: composite)
                self.loadSecurityRules(item)
            }
        }
    }

    /// 一键模板：批量添加一组规则（对齐 Web TEMPLATES 一键导入）
    func applySecurityTemplate(_ rules: [SecurityRuleTemplate], item: TenantItem) {
        let type = rulesTab
        Task {
            await self.runSheetBusy(flag: \.rulesBusy) {
                do {
                    for r in rules {
                        var ports = r.ports
                        if !r.portStart.isEmpty || !r.portEnd.isEmpty {
                            let s = r.portStart.trimmingCharacters(in: .whitespacesAndNewlines)
                            let e = r.portEnd.trimmingCharacters(in: .whitespacesAndNewlines)
                            ports = s.isEmpty ? "" : (e.isEmpty || e == s ? s : "\(s)-\(e)")
                        }
                        _ = try await self.service.addSecurityRule(
                            tenantId: item.id,
                            type: type,
                            protocolValue: r.protocolValue,
                            source: r.source,
                            ports: ports
                        )
                    }
                    ToastCenter.shared.success("已应用模板：\(rules.count) 条规则")
                    self.closeRuleForm()
                    self.loadSecurityRules(item)
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func openMysql(_ item: TenantItem) {
        mysqlRows = []
        mysqlBusy = false
        mysqlRevealedPasswordIds = []
        activeSheet = .mysql(item)
        loadMysql(item)
    }

    func loadMysql(_ item: TenantItem) {
        mysqlLoading = true
        let tid = item.id
        Task {
            do {
                let list = try await service.mysqlInfo(tenantId: tid)
                await MainActor.run {
                    self.mysqlRows = list
                    self.mysqlLoading = false
                }
            } catch {
                await MainActor.run {
                    ToastCenter.shared.error(error.localizedDescription)
                    self.mysqlRows = []
                    self.mysqlLoading = false
                }
            }
        }
    }

    func syncMysqlCloud(_ item: TenantItem) {
        Task {
            await self.runSheetBusy(flag: \.mysqlBusy) {
                try await self.service.syncMysql(tenantId: item.id)
                self.loadMysql(item)
            }
        }
    }

    func createMysql(_ item: TenantItem) {
        guard AppAlert.confirm(
            title: "创建 MySQL",
            message: "将按免费额度创建 HeatWave MySQL 实例，确认继续？"
        ) else { return }
        Task {
            await self.runSheetBusy(flag: \.mysqlBusy) {
                try await self.service.createMysql(tenantId: item.id)
                AppAlert.info(title: "已提交", message: "创建任务已发送，请稍后刷新列表")
                self.loadMysql(item)
            }
        }
    }

    func syncSingleMysql(_ row: TenantMysqlInstance, tenant: TenantItem) {
        Task {
            await self.runSheetBusy(flag: \.mysqlBusy) {
                try await self.service.syncSingleMysql(id: row.id)
                self.loadMysql(tenant)
            }
        }
    }

    func bindMysqlPublicIp(_ row: TenantMysqlInstance, tenant: TenantItem) {
        guard AppAlert.confirm(title: "绑定公网 IP", message: "确认为该数据库绑定公网 IP？") else { return }
        Task {
            await self.runSheetBusy(flag: \.mysqlBusy) {
                try await self.service.bindMysqlPublicIp(id: row.id)
                self.loadMysql(tenant)
            }
        }
    }

    func resetMysqlAuth(_ row: TenantMysqlInstance, tenant: TenantItem) {
        guard AppAlert.confirm(
            title: "重置数据库密码",
            message: "将重置 \(row.displayName.isEmpty ? "该实例" : row.displayName) 的登录密码，确认？"
        ) else { return }
        Task {
            await self.runSheetBusy(flag: \.mysqlBusy) {
                try await self.service.resetMysqlAuth(id: row.id, tenantId: tenant.id)
                AppAlert.info(title: "成功", message: "密码已重置，请刷新后查看")
                self.loadMysql(tenant)
            }
        }
    }

    func deleteMysql(_ row: TenantMysqlInstance, tenant: TenantItem) {
        guard AppAlert.confirm(
            title: "终止数据库",
            message: "确定终止并删除 \(row.displayName.isEmpty ? "该实例" : row.displayName)？此操作不可恢复。"
        ) else { return }
        Task {
            await self.runSheetBusy(flag: \.mysqlBusy) {
                try await self.service.mysqlAction(tenantId: tenant.id, id: row.id, action: "delete")
                self.loadMysql(tenant)
            }
        }
    }

    func toggleMysqlPasswordReveal(_ id: String) {
        if mysqlRevealedPasswordIds.contains(id) {
            mysqlRevealedPasswordIds.remove(id)
        } else {
            mysqlRevealedPasswordIds.insert(id)
        }
    }

    func copyMysqlOcid(_ row: TenantMysqlInstance) {
        let text = row.dbId.isEmpty ? row.id : row.dbId
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastCenter.shared.success("OCID 已复制")
    }

    /// Sheet 内操作 loading（MainActor 安全；避免 Task 内 defer 触发 isolation 错误）。
    private func runSheetBusy(
        flag: ReferenceWritableKeyPath<TenantsViewModel, Bool>,
        _ work: () async throws -> Void
    ) async {
        self[keyPath: flag] = true
        do {
            try await work()
        } catch {
            ToastCenter.shared.error(error.localizedDescription)
        }
        self[keyPath: flag] = false
    }

    func openRegionSub(_ item: TenantItem) {
        subscribedRegions = []
        unsubscribedRegions = []
        selectedUnsubKeys = []
        regionSummaryText = ""
        regionSubTab = 0
        regionTotalCount = 0
        regionSubscribedCount = 0
        regionUnsubscribedCount = 0
        regionSubParent = nil
        activeSheet = .regionSub(item)
        Task { await refreshRegionSub(item) }
    }

    func closeRegionSub() {
        regionSubParent = nil
        activeSheet = nil
        subscribedRegions = []
        unsubscribedRegions = []
        selectedUnsubKeys = []
    }

    func refreshRegionSub(_ item: TenantItem, refresh: Bool = false) async {
        regionSubLoading = true
        defer { regionSubLoading = false }
        do {
            async let sum = service.regionSummary(tenantId: item.id, refresh: refresh)
            async let sub = service.subscribedRegions(tenantId: item.id, refresh: refresh)
            async let unsub = service.unsubscribedRegions(tenantId: item.id, refresh: refresh)
            let s = try await sum
            subscribedRegions = try await sub
            unsubscribedRegions = try await unsub
            // Backend puts Integer sizes into JSON; JSONSerialization yields NSNumber, not String.
            regionTotalCount = Self.jsonInt(s["totalRegions"])
            regionSubscribedCount = Self.jsonInt(s["subscribedRegions"])
            regionUnsubscribedCount = Self.jsonInt(s["unsubscribedRegions"])
            // Fallback from list lengths if summary keys missing / zeroed incorrectly
            if regionSubscribedCount == 0, !subscribedRegions.isEmpty {
                regionSubscribedCount = subscribedRegions.count
            }
            if regionUnsubscribedCount == 0, !unsubscribedRegions.isEmpty {
                regionUnsubscribedCount = unsubscribedRegions.count
            }
            if regionTotalCount == 0 {
                regionTotalCount = regionSubscribedCount + regionUnsubscribedCount
            }
        } catch {
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    /// Parse JSON number/string values from `JSONSerialization` dictionaries.
    private static func jsonInt(_ any: Any?) -> Int {
        if let n = any as? Int { return n }
        if let n = any as? Int64 { return Int(n) }
        if let n = any as? NSNumber { return n.intValue }
        if let s = any as? String { return Int(s.trimmingCharacters(in: .whitespaces)) ?? 0 }
        return 0
    }

    func toggleUnsubKey(_ key: String) {
        if selectedUnsubKeys.contains(key) { selectedUnsubKeys.remove(key) }
        else { selectedUnsubKeys.insert(key) }
    }

    func subscribeRegions(item: TenantItem, keys: [String]) {
        guard !keys.isEmpty else {
            ToastCenter.shared.error("请先勾选要订阅的区域")
            return
        }
        Task {
            await LoadingHUD.shared.during {
                do {
                    let msg = try await service.subscribeRegions(tenantId: item.id, regionKeys: keys)
                    for k in keys { selectedUnsubKeys.remove(k) }
                    await refreshRegionSub(item)
                    ToastCenter.shared.success(msg.isEmpty ? "订阅成功" : msg)
                } catch {
                    ToastCenter.shared.error(error.localizedDescription)
                }
            }
        }
    }

    func subscribeSelected(_ item: TenantItem) {
        let keys = Array(selectedUnsubKeys)
        subscribeRegions(item: item, keys: keys)
    }

    func openCost(_ item: TenantItem) {
        costParent = item
        costItems = []
        costError = nil
        costFilterPositiveOnly = false
        costChartType = "all"
        costPageState = PageState(page: 0, size: costPageState.size)
        applyCostPreset("month")
        // Web: 进入页后默认本月，需手动点查询（也可自动查一次）
        Task { await queryCost(item) }
    }

    func closeCost() {
        costParent = nil
        costItems = []
        costError = nil
        costLoading = false
        costPageState = PageState(page: 0, size: costPageState.size)
    }

    /// Web `selectCostTimePreset`: today / month / custom
    func applyCostPreset(_ preset: String) {
        costTimePreset = preset
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let now = Date()
        costEnd = f.string(from: now)
        switch preset {
        case "today":
            costStart = f.string(from: now)
        case "custom":
            // 保留当前起止，仅展示日期输入
            if costStart.isEmpty {
                let lastMonth = Calendar.current.date(byAdding: .month, value: -1, to: now) ?? now
                costStart = f.string(from: lastMonth)
            }
        default: // month
            let comps = Calendar.current.dateComponents([.year, .month], from: now)
            costStart = f.string(from: Calendar.current.date(from: comps) ?? now)
            costTimePreset = "month"
        }
    }

    func queryCost(_ item: TenantItem, refresh: Bool = false) async {
        let start = costStart.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = costEnd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !start.isEmpty, !end.isEmpty else {
            ToastCenter.shared.error("请选择时间范围")
            return
        }
        if start > end {
            ToastCenter.shared.error("开始日期不能晚于结束日期")
            return
        }
        costLoading = true
        costError = nil
        defer {
            costLoading = false
            costHasLoadedOnce = true
        }
        do {
            costItems = try await service.queryCost(tenantId: item.id, start: start, end: end, refresh: refresh)
            costPageState.page = 0
            syncCostPagination()
        } catch {
            costError = error.localizedDescription
            costItems = []
            syncCostPagination()
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    func toggleCostPositiveFilter() {
        costFilterPositiveOnly.toggle()
        costPageState.page = 0
        syncCostPagination()
    }

    /// 按筛选结果回填 `PageState` 总数（客户端分页，无服务端请求）。
    func syncCostPagination() {
        costPageState.apply(totalElements: Int64(filteredCostItems.count))
    }

    /// 筛选后的明细（Web toggleCostFilter）。
    var filteredCostItems: [TenantCostItem] {
        if costFilterPositiveOnly {
            return costItems.filter { $0.cost > 0 }
        }
        return costItems
    }

    var costPageItems: [TenantCostItem] {
        let all = filteredCostItems
        let start = costPageState.page * costPageState.size
        guard start < all.count else { return [] }
        let end = min(start + costPageState.size, all.count)
        return Array(all[start..<end])
    }

    // MARK: - Cost aggregations (mirror oci_cost.js)

    var costTotal: Double { costItems.reduce(0) { $0 + $1.cost } }
    var costCompute: Double { costItems.filter { $0.category == .compute }.reduce(0) { $0 + $1.cost } }
    var costStorage: Double { costItems.filter { $0.category == .storage }.reduce(0) { $0 + $1.cost } }
    var costNetwork: Double { costItems.filter { $0.category == .network }.reduce(0) { $0 + $1.cost } }
    var costOther: Double { costItems.filter { $0.category == .other }.reduce(0) { $0 + $1.cost } }

    /// 按日分系列（折线图）。
    var costTrendSeries: (days: [String], compute: [Double], storage: [Double], network: [Double], other: [Double]) {
        var map: [String: (c: Double, s: Double, n: Double, o: Double)] = [:]
        for item in costItems {
            let d = item.day.isEmpty ? "—" : item.day
            var cur = map[d] ?? (0, 0, 0, 0)
            switch item.category {
            case .compute: cur.c += item.cost
            case .storage: cur.s += item.cost
            case .network: cur.n += item.cost
            case .other: cur.o += item.cost
            }
            map[d] = cur
        }
        let days = map.keys.sorted()
        return (
            days,
            days.map { map[$0]?.c ?? 0 },
            days.map { map[$0]?.s ?? 0 },
            days.map { map[$0]?.n ?? 0 },
            days.map { map[$0]?.o ?? 0 }
        )
    }

    func openTrafficPage(_ item: TenantItem) {
        tqRows = []
        tqRegions = []
        tqSelectedRegionIds = []
        tqPeriod = "1d"
        tqThresholdGB = 10240
        trafficParent = item
        applyTrafficPreset("month")
        Task { await prepareTrafficPage(item) }
    }

    func closeTrafficPage() {
        trafficParent = nil
        tqRows = []
        tqRegions = []
        tqSelectedRegionIds = []
    }

    /// Web `selectTimePreset`: today / month / custom.
    func applyTrafficPreset(_ preset: String) {
        tqTimePreset = preset
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let now = Date()
        tqEnd = f.string(from: now)
        switch preset {
        case "today":
            tqStart = f.string(from: now)
        case "custom":
            let lastMonth = Calendar.current.date(byAdding: .month, value: -1, to: now) ?? now
            tqStart = f.string(from: lastMonth)
        default: // month
            let comps = Calendar.current.dateComponents([.year, .month], from: now)
            tqStart = f.string(from: Calendar.current.date(from: comps) ?? now)
            tqTimePreset = "month"
        }
    }

    func toggleTrafficRegion(_ id: String) {
        if tqSelectedRegionIds.contains(id) {
            tqSelectedRegionIds.remove(id)
        } else {
            tqSelectedRegionIds.insert(id)
        }
    }

    func selectAllTrafficRegions() {
        tqSelectedRegionIds = Set(tqRegions.map(\.id).filter { !$0.isEmpty })
        if tqSelectedRegionIds.isEmpty, let t = trafficParent {
            tqSelectedRegionIds = ["\(t.id)"]
        }
    }

    func clearTrafficRegions() {
        tqSelectedRegionIds = []
    }

    private func prepareTrafficPage(_ item: TenantItem) async {
        await LoadingHUD.shared.during {
            do {
                // Load regions (Web loadRegionsData) — do not auto query; wait for manual 查询
                let regions = try await service.listRegions(parentId: item.id)
                tqRegions = regions
                tqSelectedRegionIds = []
                tqRows = []

                // Threshold (Web fetchTrafficAlertThreshold)
                if let th = try? await service.monitorTrafficThreshold(tenantId: item.id) {
                    tqThresholdGB = th > 0 ? th : 10240
                }
            } catch {
                tqRegions = []
                tqSelectedRegionIds = []
                tqRows = []
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    func queryTraffic(_ item: TenantItem) async {
        // Resolve date range from preset (Web getStartDate / getEndDate)
        resolveTrafficDates()

        var ids = Array(tqSelectedRegionIds)
        if ids.isEmpty {
            // Prefer child regions; fall back to parent
            if !tqRegions.isEmpty {
                ToastCenter.shared.error("请选择区域")
                return
            }
            ids = ["\(item.id)"]
        }

        await LoadingHUD.shared.during {
            do {
                if let th = try? await service.monitorTrafficThreshold(tenantId: item.id) {
                    tqThresholdGB = th > 0 ? th : 10240
                }
                tqRows = try await service.instanceTraffic(
                    tenantIds: ids,
                    start: tqStart,
                    end: tqEnd,
                    period: tqPeriod
                )
            } catch {
                tqRows = []
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    private func resolveTrafficDates() {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let now = Date()
        switch tqTimePreset {
        case "today":
            tqStart = f.string(from: now)
            tqEnd = f.string(from: now)
        case "custom":
            // keep tqStart / tqEnd as user-edited
            break
        default: // month
            let comps = Calendar.current.dateComponents([.year, .month], from: now)
            tqStart = f.string(from: Calendar.current.date(from: comps) ?? now)
            tqEnd = f.string(from: now)
        }
    }

    /// 跳转「我的工具 → AI 对话」整页，并预选当前租户（不再用 sheet）。
    func openAI(_ item: TenantItem) {
        closeAIChat()
        FloatingMenuDismiss.all()
        NavigationState.shared.openAiChat(tenantId: item.id)
    }

    func connectAIChat(tenantId: Int64) {
        closeAIChat()
        aiTenantId = tenantId
        guard var comps = URLComponents(string: session.serverURL) else { return }
        comps.scheme = (comps.scheme == "https") ? "wss" : "ws"
        comps.path = "/ws/aiChat"
        comps.query = nil
        guard let url = comps.url else { return }

        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        let sess = URLSession(configuration: cfg)
        aiSession = sess
        let task = sess.webSocketTask(with: url)
        aiWS = task
        task.resume()
        aiStatus = "连接中…"
        receiveAILoop()
        // init after brief delay so socket is open
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self else { return }
            let modelId = self.aiSelectedModelId
            let initMsg: [String: Any] = [
                "type": "init",
                "tenant": ["tenantId": "\(tenantId)", "modelId": modelId]
            ]
            self.sendAIJSON(initMsg)
            self.aiConnected = true
            self.aiStatus = "已连接"
        }
    }

    func sendAIMessage() {
        let text = aiInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard aiConnected else {
            ToastCenter.shared.error("WebSocket 未连接")
            return
        }
        guard !aiSelectedModelId.isEmpty else {
            ToastCenter.shared.error("请选择模型")
            return
        }
        aiLines.append(TenantChatLine(role: "user", text: text))
        aiInput = ""
        sendAIJSON([
            "type": "chat",
            "message": text,
            "modelId": aiSelectedModelId,
            "tenantId": "\(aiTenantId)",
            "useHistory": aiUseHistory
        ])
    }

    func closeAIChat() {
        aiWS?.cancel(with: .goingAway, reason: nil)
        aiWS = nil
        aiSession = nil
        aiConnected = false
    }

    private func sendAIJSON(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let str = String(data: data, encoding: .utf8) else { return }
        aiWS?.send(.string(str)) { err in
            if let err = err {
                DispatchQueue.main.async {
                    ToastCenter.shared.error(err.localizedDescription)
                }
            }
        }
    }

    private func receiveAILoop() {
        aiWS?.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let error):
                DispatchQueue.main.async {
                    self.aiConnected = false
                    self.aiStatus = "断开: \(error.localizedDescription)"
                }
            case .success(let message):
                var text = ""
                switch message {
                case .string(let s): text = s
                case .data(let d): text = String(data: d, encoding: .utf8) ?? ""
                @unknown default: break
                }
                if let data = text.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    DispatchQueue.main.async { self.handleAIMessage(obj) }
                }
                DispatchQueue.main.async { self.receiveAILoop() }
            }
        }
    }

    private func handleAIMessage(_ obj: [String: Any]) {
        let type = obj["type"] as? String ?? ""
        switch type {
        case "init":
            if let status = obj["status"] as? String, status != "success" {
                aiStatus = (obj["message"] as? String) ?? "初始化失败"
            } else {
                aiStatus = "已连接"
                aiConnected = true
            }
        case "chat":
            if let role = obj["role"] as? String, role == "assistant",
               let msg = obj["message"] as? String {
                if let isChunk = obj["isChunk"] as? Bool, isChunk {
                    if let last = aiLines.last, last.role == "ai" {
                        var updated = last
                        updated.text += msg
                        aiLines[aiLines.count - 1] = updated
                    } else {
                        aiLines.append(TenantChatLine(role: "ai", text: msg))
                    }
                } else {
                    aiLines.append(TenantChatLine(role: "ai", text: msg))
                }
            }
        case "chat_end":
            break
        case "error":
            ToastCenter.shared.error((obj["message"] as? String) ?? "AI 错误")
        default:
            break
        }
    }

    // MARK: - Helpers

    private func saveData(_ data: Data, suggested: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggested
        panel.canCreateDirectories = true
        panel.allowedFileTypes = ["json"]
        panel.message = L("导出租户 JSON（含 API 私钥内容，请妥善保管）")
        if panel.runModal() == .OK, let dest = panel.url {
            do {
                try data.write(to: dest, options: .atomic)
                ToastCenter.shared.success("已保存 \(dest.lastPathComponent)")
            } catch {
                ToastCenter.shared.error(error.localizedDescription)
            }
        }
    }

    private func randomPassword() -> String {
        let chars = Array("abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!@#")
        return String((0..<16).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }

    private func prettyJSONValue(_ data: AnyCodableJSON?) -> String {
        guard let data = data else { return "无数据" }
        let obj = jsonBox(data)
        if let d = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted]),
           let s = String(data: d, encoding: .utf8) {
            return s
        }
        return "\(obj)"
    }

    private func jsonBox(_ j: AnyCodableJSON) -> Any {
        switch j {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let n): return n
        case .string(let s): return s
        case .array(let a): return a.map { jsonBox($0) }
        case .object(let o):
            var d: [String: Any] = [:]
            for (k, v) in o { d[k] = jsonBox(v) }
            return d
        }
    }

}



/// Mutable counters for SSE progress (avoids capturing `var` in concurrent closures).
private final class CheckCounters {
    var total = 0
    var processed = 0
}
