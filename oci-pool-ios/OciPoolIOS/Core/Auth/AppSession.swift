import Foundation
import Observation

/// 底部 5 大主标签页（严格对齐原型顺序：概览 / 实例 / 抢机 / 租户 / 更多）
enum MainTab: String, CaseIterable, Identifiable {
    case monitor
    case instances
    case grab
    case tenants
    case more

    var id: String { rawValue }

    var title: String {
        switch self {
        case .monitor: return "概览"
        case .instances: return "实例"
        case .grab: return "抢机"
        case .tenants: return "租户"
        case .more: return "更多"
        }
    }

    var systemImage: String {
        switch self {
        case .monitor: return "waveform.path.ecg"
        case .instances: return "server.rack"
        case .grab: return "bolt.fill"
        case .tenants: return "person.2.fill"
        case .more: return "gearshape.fill"
        }
    }
}

/// 二级路由页面枚举（覆盖全部二级详情与工具页面，显式携带目标 Tab/模式，避免落入错误默认子页）
enum AppRoute: Hashable {
    case instanceDetail(InstanceItem)
    case instanceVnicManage(InstanceItem)
    case terminal(InstanceItem, TerminalRunCommandView.Mode = .ssh)
    case bootCreate(TenantItem?)
    case bootEdit(BootTaskItem)
    case liveBootLogs
    case tenantQuota(TenantItem, TenantQuotaHubView.SubPage = .quota)
    case messageCenter
    case aiChat
    case proxyRegions(ProxyRegionsHubView.Tab = .proxy)
    case networkVps(NetworkVpsHubView.Tab = .probe)
    case domainCdn
    case storageRegistryMail(StorageRegistryMailHubView.Tab = .block)
    case notifySecurity(NotifySecurityHubView.Tab = .notify)
    case mfaMemoMigration
    case apiTokenSysLogs(ApiTokenSysLogsHubView.Tab = .token)
}

/// 认证状态机（遵循单一状态源，避免非法状态组合）
enum AuthStage: Equatable {
    case login
    case twoFactor(username: String, password: String, rememberMe: Bool, factorConfig: LoginFactorConfig)
    case authenticated
}

/// 按需数据域枚举（用于严格区分首屏加载态、静默保鲜刷新态与真实空态）
enum AppDataDomain: String, CaseIterable, Hashable {
    case core           // 概览 + 实例 + 抢机任务 + 租户 + 未读数（refreshAll）
    case bootLogs       // 实时开机日志历史（openLogs）
    case aiTools        // AI 模型列表（aiModels）
    case proxyRegions   // 代理池与区域测速（proxyNodes / regionHealths）
    case networkVps     // 三网探针（networkProbes）
    case storageMail    // 块存储与对象桶概览
    case notifySecurity // 通知渠道与白名单摘要
    case mfaMemo        // MFA 保险箱与备忘录
    case apiTokenLogs   // OpenAPI 令牌与系统日志
}

/// 全局应用会话与数据仓库（支持 Mac 同款远程地址管理、30 天免登恢复、全量真实后端接口与离线演示模式隔离）
@Observable
final class AppSession {
    let apiClient: APIClient
    let serverStore: RemoteServerStore
    let toast = ToastCenter()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let privacyMaskDefaultsKey = "oci_privacy_masked"

    // 流式客户端（开机日志 SSE / 系统日志 SSE / 租户健康巡检 SSE）
    private let bootLogSSE = OciSSEClient()
    private let systemLogSSE = OciSSEClient()
    private let tenantHealthSSE = OciSSEClient()

    // MARK: - 认证与远程连接状态
    var serverURL: String {
        didSet {
            let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != serverURL { serverURL = trimmed }
            if oldValue != serverURL {
                dataGeneration &+= 1
                restoreGeneration &+= 1
            }
        }
    }
    var savedServers: [String] = []
    var username: String
    var authStage: AuthStage = .login
    var isDemoMode: Bool = false
    var isRestoringSession: Bool = false
    var restoreStatusText: String = "正在校验免登凭证并预热集群概览…"
    @ObservationIgnored private var restoreGeneration: Int = 0
    @ObservationIgnored private var dataGeneration: Int = 0
    var endpointLatencyMs: Int = 0
    var endpointReachable: Bool = false
    var endpointStatusNote: String = "未探测"
    var selectedTab: MainTab = .monitor
    var navigationPath: [AppRoute] = []

    // MARK: - 全局业务数据状态（真实模式下严格由后端驱动，演示模式下由 DemoDataCatalog 填充）
    var isMasked: Bool = true {
        didSet {
            defaults.set(isMasked, forKey: privacyMaskDefaultsKey)
        }
    }
    var isRefreshing: Bool = false
    /// 正在请求中的数据域集合
    var loadingDomains: Set<AppDataDomain> = []
    /// 已完成至少一次首屏拉取的数据域集合
    var loadedDomains: Set<AppDataDomain> = []
    var isBootLogStreaming: Bool = false
    var isSystemLogStreaming: Bool = false
    var dashboardStats: DashboardStats = DashboardStats()
    var systemMetrics: SystemMetrics = SystemMetrics()
    var tenantPortrait: TenantPortrait = TenantPortrait()
    var networkUploadHistory: [Double] = []
    var networkDownloadHistory: [Double] = []
    var instances: [InstanceItem] = []
    var bootTasks: [BootTaskItem] = []
    var openLogs: [OpenLogEntry] = []
    var tenants: [TenantItem] = []
    var aiModels: [AiModelToggleItem] = []
    var aiMessages: [AiMessageItem] = []
    var proxyNodes: [ProxyNodeItem] = []
    var regionHealths: [RegionHealthItem] = []
    var networkProbes: [NetworkProbeItem] = []
    var dnsZones: [DnsZoneItem] = []
    var dnsRecords: [DnsRecordItem] = []
    var activeZoneId: String = ""
    var activeZoneName: String = ""
    var domainProviderConfig = DomainProviderConfigModel()
    var domainIsLoading: Bool = false
    var domainErrorMessage: String? = nil
    private var domainRequestSerial: Int = 0
    #if DEBUG
    private var pendingLiveScreenCode: String? = nil
    #endif
    var storageVolumes: [StorageVolumeItem] = []
    var storageBuckets: [String] = []
    var notifyChannels: [NotifyChannelItem] = []
    var ipWhitelistSummary: String = ""
    var mfaVault: [MfaVaultItem] = []
    var memos: [MemoItem] = []
    var apiTokens: [ApiTokenItem] = []
    var systemLogs: [OpenLogEntry] = []
    /// 站内消息中心未读总数（驱动顶栏铃铛红点与数字角标）
    var unreadMessageCount: Int = 0

    init(
        apiClient: APIClient = .shared,
        serverStore: RemoteServerStore = .shared,
        defaults: UserDefaults = .standard,
        launchArguments: [String] = ProcessInfo.processInfo.arguments
    ) {
        self.apiClient = apiClient
        self.serverStore = serverStore
        self.defaults = defaults
        self.serverURL = serverStore.activeServerURL
        self.savedServers = serverStore.savedServers
        self.username = defaults.string(forKey: "oci_username") ?? "admin"
        // NOTE: 对齐 Web(shell.jsx) 与 macOS(AppSession)：默认开启全局隐私脱敏并持久化用户切换偏好
        if defaults.object(forKey: privacyMaskDefaultsKey) != nil {
            self.isMasked = defaults.bool(forKey: privacyMaskDefaultsKey)
        } else {
            self.isMasked = true
        }

        // NOTE: 首帧渲染早于 SwiftUI .task 启动；若存在有效免登会话且未通过启动参数指定演示或固定页面，
        // 预先置为恢复态以彻底消除冷启动时登录表单闪现 1 帧的问题。
        let bypassRestore = launchArguments.contains("--demo")
            || launchArguments.contains(where: { $0.hasPrefix("--screen=") })
        let normalized = RemoteServerStore.normalizeURL(serverStore.activeServerURL)
        if !bypassRestore,
           !normalized.isEmpty,
           let saved = serverStore.loadRememberedSession(for: normalized) {
            self.isRestoringSession = true
            if !saved.username.isEmpty {
                self.username = saved.username
            }
        }
    }

    /// 一键静默切换全局隐私脱敏开关（同步持久化至 UserDefaults，不弹 Toast 干扰操作）
    func togglePrivacyMask() {
        isMasked.toggle()
    }

    /// 脱敏展示用户名（用于欢迎过渡页，如 admin -> a***n）
    static func maskedUsername(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "a***n" }
        if trimmed.count <= 2 {
            return "\(trimmed.prefix(1))***"
        }
        return "\(trimmed.prefix(1))***\(trimmed.suffix(1))"
    }

    /// 主动取消当前 30 天免登恢复并清理本地免登凭据，平滑回到登录页切换服务端或重新登录
    @MainActor
    func cancelSessionRestore() {
        restoreGeneration &+= 1
        dataGeneration &+= 1
        let targetURL = RemoteServerStore.normalizeURL(serverURL)
        if !targetURL.isEmpty {
            serverStore.removeRememberedSession(for: targetURL)
            apiClient.clearCookies(for: targetURL)
        }
        isRestoringSession = false
        authStage = .login
    }

    // MARK: - 三态加载查询（首屏骨架态 / 已有数据保鲜刷新态 / 真实空态）

    /// 是否处于某数据域的首次加载阶段（演示模式下始终为 false）
    func isInitialLoading(_ domain: AppDataDomain) -> Bool {
        !isDemoMode && !loadedDomains.contains(domain)
    }

    /// 是否处于某数据域已有数据后的静默保鲜刷新阶段
    func isDomainRefreshing(_ domain: AppDataDomain) -> Bool {
        !isDemoMode && loadingDomains.contains(domain) && loadedDomains.contains(domain)
    }

    // MARK: - 远程地址管理（对齐 Mac 端远程接入方式）

    func selectRemoteServer(_ rawURL: String) {
        let normalized = RemoteServerStore.normalizeURL(rawURL)
        guard !normalized.isEmpty else { return }
        serverURL = normalized
        serverStore.activeServerURL = normalized
        savedServers = serverStore.savedServers
        endpointReachable = false
        endpointLatencyMs = 0
        endpointStatusNote = "待探测"
    }

    func removeSavedServer(_ rawURL: String) {
        serverStore.removeSavedServer(rawURL)
        savedServers = serverStore.savedServers
    }

    /// 启动时尝试恢复 30 天免登会话（对齐 Web / Mac 端：RTT 测速 + 最小优雅驻留 + 首屏并行预热 + 逃生取消）
    func bootstrapIfNeeded() async {
        guard authStage == .login, !isDemoMode else {
            isRestoringSession = false
            return
        }
        let targetURL = RemoteServerStore.normalizeURL(serverURL)
        guard !targetURL.isEmpty,
              let saved = serverStore.loadRememberedSession(for: targetURL) else {
            isRestoringSession = false
            return
        }

        restoreGeneration &+= 1
        let gen = restoreGeneration
        let startedAt = Date()
        isRestoringSession = true
        restoreStatusText = "正在校验免登凭证并预热集群概览…"
        if !saved.username.isEmpty {
            username = saved.username
        }

        apiClient.restoreSaTokenCookie(saved.token, expiresAt: saved.expiresAt, for: targetURL)
        let pingStart = Date()
        let validation = await apiClient.validateSession(baseURL: targetURL)
        let rttMs = max(1, Int(Date().timeIntervalSince(pingStart) * 1000))

        guard gen == restoreGeneration, isRestoringSession else { return }

        switch validation {
        case .valid:
            if !saved.username.isEmpty {
                username = saved.username
                UserDefaults.standard.set(saved.username, forKey: "oci_username")
            }
            endpointLatencyMs = rttMs
            endpointReachable = true
            endpointStatusNote = "连接正常"
            isDemoMode = false
            restoreStatusText = "会话有效 · 正在并行预热集群概览…"

            resetToEmptyRealState()
            loadingDomains.insert(.core)

            // 并行预热核心监控数据：快网在 650ms 窗口内直出真实指标，慢网不阻塞进入主页
            let prewarmTask = Task {
                await self.refreshAll()
            }
            let minDwell: TimeInterval = 0.42
            let maxPrewarmWait: TimeInterval = 0.65
            let waitStart = Date()
            while !Task.isCancelled && gen == restoreGeneration {
                let totalElapsed = Date().timeIntervalSince(startedAt)
                let prewarmElapsed = Date().timeIntervalSince(waitStart)
                let coreReady = loadedDomains.contains(.core)
                if totalElapsed >= minDwell && (coreReady || prewarmElapsed >= maxPrewarmWait) {
                    break
                }
                try? await Task.sleep(nanoseconds: 35_000_000)
            }

            guard gen == restoreGeneration else {
                prewarmTask.cancel()
                return
            }

            authStage = .authenticated
            isRestoringSession = false
            #if DEBUG
            if let liveCode = pendingLiveScreenCode {
                pendingLiveScreenCode = nil
                applyScreenCode(liveCode)
            }
            #endif
        case .unauthorized:
            serverStore.removeRememberedSession(for: targetURL)
            apiClient.clearCookies(for: targetURL)
            let remain = 0.30 - Date().timeIntervalSince(startedAt)
            if remain > 0.01 {
                try? await Task.sleep(nanoseconds: UInt64(remain * 1_000_000_000))
            }
            guard gen == restoreGeneration else { return }
            isRestoringSession = false
            toast.show("30 天免登会话已失效，请重新登录", isError: true)
        case .unreachable:
            endpointReachable = false
            endpointStatusNote = "远程服务暂不可达"
            let remain = 0.30 - Date().timeIntervalSince(startedAt)
            if remain > 0.01 {
                try? await Task.sleep(nanoseconds: UInt64(remain * 1_000_000_000))
            }
            guard gen == restoreGeneration else { return }
            isRestoringSession = false
            toast.show("远程服务暂不可达，请检查网络或切换服务端", isError: true)
        }
    }

    // MARK: - 端点探测与登录流程

    func probeServer() async {
        let normalized = RemoteServerStore.normalizeURL(serverURL)
        guard !normalized.isEmpty else {
            endpointReachable = false
            endpointStatusNote = "请输入远程服务地址"
            toast.show("请先填写远程后端服务地址", isError: true)
            return
        }
        serverURL = normalized
        serverStore.activeServerURL = normalized
        savedServers = serverStore.savedServers

        let res = await apiClient.probeEndpoint(baseURL: normalized)
        endpointReachable = res.reachable
        endpointLatencyMs = res.latencyMs
        endpointStatusNote = res.message
        if res.reachable {
            toast.show("远程后端连通正常 · \(res.latencyMs)ms")
        } else {
            toast.show(res.message, isError: true)
        }
    }

    func signIn(password: String, rememberMe: Bool) async {
        let cleanURL = RemoteServerStore.normalizeURL(serverURL)
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty, !cleanUser.isEmpty, !password.isEmpty else {
            toast.show("请完整填写远程后端地址、管理员账号与登录密码", isError: true)
            return
        }

        serverURL = cleanURL
        serverStore.activeServerURL = cleanURL
        savedServers = serverStore.savedServers
        UserDefaults.standard.set(cleanUser, forKey: "oci_username")

        // 先探测服务端是否开启 TOTP / 消息验证码
        let factorConfig = await apiClient.fetchLoginFactorConfig(baseURL: cleanURL)
        if factorConfig.requiresSecondFactor {
            authStage = .twoFactor(username: cleanUser, password: password, rememberMe: rememberMe, factorConfig: factorConfig)
            return
        }

        await executeLogin(
            username: cleanUser,
            password: password,
            rememberMe: rememberMe,
            verificationCode: nil,
            mfaCode: nil
        )
    }

    func completeTwoFactor(code: String, isTotp: Bool) async {
        guard case let .twoFactor(user, pass, remember, _) = authStage else { return }
        if isDemoMode {
            authStage = .authenticated
            toast.show("二次验证通过（演示模式）")
            return
        }
        await executeLogin(
            username: user,
            password: pass,
            rememberMe: remember,
            verificationCode: isTotp ? nil : code,
            mfaCode: isTotp ? code : nil
        )
    }

    func enterDemoMode() {
        dataGeneration &+= 1
        restoreGeneration &+= 1
        stopAllStreams()
        isDemoMode = true
        endpointReachable = true
        endpointLatencyMs = 28
        endpointStatusNote = "演示预览"
        loadDemoCatalog()
        authStage = .authenticated
        toast.show("已进入演示预览模式（\(AppVersion.current)）")
    }

    func signOut() async {
        dataGeneration &+= 1
        restoreGeneration &+= 1
        stopAllStreams()
        let base = RemoteServerStore.normalizeURL(serverURL)
        if !isDemoMode, !base.isEmpty {
            serverStore.removeRememberedSession(for: base)
            await apiClient.performLogout(baseURL: base)
        }
        isDemoMode = false
        navigationPath = []
        selectedTab = .monitor
        resetToEmptyRealState()
        authStage = .login
        toast.show("已安全退出登录")
    }

    private func executeLogin(
        username: String,
        password: String,
        rememberMe: Bool,
        verificationCode: String?,
        mfaCode: String?
    ) async {
        let base = RemoteServerStore.normalizeURL(serverURL)
        do {
            let html = try await apiClient.getHTML(base, path: "/login")
            let encrypted: String
            if let pubKey = RSAHelper.extractPublicKey(from: html),
               let cipher = RSAHelper.encrypt(plainText: password, publicKeyBase64: pubKey) {
                encrypted = cipher
            } else {
                encrypted = password
            }
            _ = try await apiClient.performLogin(
                baseURL: base,
                username: username,
                password: encrypted,
                verificationCode: verificationCode,
                mfaCode: mfaCode,
                rememberMe: rememberMe
            )
            persistRememberedSessionIfNeeded(username: username, rememberMe: rememberMe, baseURL: base)
            isDemoMode = false
            endpointReachable = true
            resetToEmptyRealState()
            loadingDomains.insert(.core)
            authStage = .authenticated
            await refreshAll()
            #if DEBUG
            if let liveCode = pendingLiveScreenCode {
                pendingLiveScreenCode = nil
                applyScreenCode(liveCode)
            }
            #endif
        } catch {
            toast.show(error.localizedDescription, isError: true)
        }
    }

    private func persistRememberedSessionIfNeeded(username: String, rememberMe: Bool, baseURL: String) {
        if !rememberMe {
            serverStore.removeRememberedSession(for: baseURL)
            return
        }
        guard let cookie = apiClient.saTokenCookie(for: baseURL), !cookie.value.isEmpty else { return }
        let expires = cookie.expiresDate ?? Date().addingTimeInterval(RemoteServerStore.rememberMeDurationSeconds)
        serverStore.saveRememberedSession(
            RememberedSessionRecord(token: cookie.value, username: username, expiresAt: expires, savedAt: Date()),
            for: baseURL
        )
    }

    // MARK: - 真实模式与演示模式严格数据隔离

    func resetToEmptyRealState() {
        dataGeneration &+= 1
        isRefreshing = false
        loadingDomains.removeAll()
        loadedDomains.removeAll()
        dashboardStats = DashboardStats()
        systemMetrics = SystemMetrics(
            cpuUsage: 0, cpuPhysicalCount: 0, cpuModel: "等待遥测",
            memoryUsage: 0, totalMemoryMB: 0, usedMemoryMB: 0,
            diskUsage: 0, diskTotalBytes: 0, diskUsedBytes: 0,
            uploadSpeedKBps: 0, downloadSpeedKBps: 0, systemUptimeSeconds: 0, timestamp: ""
        )
        tenantPortrait = TenantPortrait()
        networkUploadHistory = []
        networkDownloadHistory = []
        instances = []
        bootTasks = []
        openLogs = []
        tenants = []
        aiModels = []
        aiMessages = []
        proxyNodes = []
        regionHealths = []
        networkProbes = []
        dnsZones = []
        dnsRecords = []
        activeZoneId = ""
        activeZoneName = ""
        storageVolumes = []
        storageBuckets = []
        notifyChannels = []
        mfaVault = []
        memos = []
        apiTokens = []
        systemLogs = []
        unreadMessageCount = 0
    }

    func loadDemoCatalog() {
        loadingDomains.removeAll()
        loadedDomains = Set(AppDataDomain.allCases)
        dashboardStats = DemoDataCatalog.dashboardStats
        systemMetrics = DemoDataCatalog.systemMetrics
        tenantPortrait = DemoDataCatalog.tenantPortrait
        networkUploadHistory = [920, 1120, 1640, 1230, 2250, 1430, 1940]
        networkDownloadHistory = [1840, 2460, 3890, 2560, 5020, 3170, 4300]
        instances = DemoDataCatalog.instances
        bootTasks = DemoDataCatalog.bootTasks
        openLogs = DemoDataCatalog.openLogs
        tenants = DemoDataCatalog.tenants
        aiModels = DemoDataCatalog.aiModels
        aiMessages = DemoDataCatalog.aiMessages
        proxyNodes = DemoDataCatalog.proxyNodes
        regionHealths = DemoDataCatalog.regionHealths
        networkProbes = DemoDataCatalog.networkProbes
        dnsZones = [
            DnsZoneItem(id: "demo-z1", name: "example.com", status: "active"),
            DnsZoneItem(id: "demo-z2", name: "oci-node.net", status: "active")
        ]
        activeZoneId = "demo-z1"
        activeZoneName = "example.com"
        dnsRecords = DemoDataCatalog.dnsRecords
        storageVolumes = DemoDataCatalog.storageVolumes
        storageBuckets = ["oci-pool-backups"]
        notifyChannels = DemoDataCatalog.notifyChannels
        mfaVault = DemoDataCatalog.mfaVault
        memos = DemoDataCatalog.memos
        apiTokens = DemoDataCatalog.apiTokens
        systemLogs = DemoDataCatalog.systemLogs
        unreadMessageCount = DemoDataCatalog.systemMessages.filter { !$0.isRead }.count
    }

    // MARK: - 核心主链路真实数据刷新（03 概览 / 04 实例 / 07 抢机 / 09 日志 / 10 租户）

    func refreshAll() async {
        guard !isDemoMode else {
            toast.show("演示数据已刷新")
            return
        }
        let generation = dataGeneration
        let base = RemoteServerStore.normalizeURL(serverURL)
        let isCurrent = {
            generation == self.dataGeneration && base == RemoteServerStore.normalizeURL(self.serverURL) && !self.isDemoMode
        }
        isRefreshing = true
        loadingDomains.insert(.core)
        defer {
            if isCurrent() {
                isRefreshing = false
                loadingDomains.remove(.core)
                if !Task.isCancelled { loadedDomains.insert(.core) }
            }
        }

        let start = Date()
        let dashSvc = DashboardBackendService(baseURL: base, client: apiClient)
        let instSvc = InstancesBackendService(baseURL: base, client: apiClient)
        let bootSvc = BootBackendService(baseURL: base, client: apiClient)
        let tenantSvc = TenantsBackendService(baseURL: base, client: apiClient)
        let msgSvc = SystemMessageBackendService(baseURL: base, client: apiClient)

        async let statsTask = try? dashSvc.fetchDashboardStats()
        async let metricsTask = try? dashSvc.fetchSystemMetrics()
        async let portraitTask = try? dashSvc.fetchTenantPortrait()
        async let logsTask = try? dashSvc.fetchOpenLogLines(lines: 200)
        async let instTask = try? instSvc.list(page: 0, size: 200)
        async let bootTask = try? bootSvc.list(page: 0, size: 100)
        async let tenantTask = try? tenantSvc.list(page: 0, size: 200, cloudType: 1)
        async let unreadTask = try? msgSvc.countUnread()

        let (stats, metrics, portrait, logs, instanceList, tasks, tenantList, unread) = await
            (statsTask, metricsTask, portraitTask, logsTask, instTask, bootTask, tenantTask, unreadTask)
        guard isCurrent(), !Task.isCancelled else { return }

        if let s = stats {
            dashboardStats = s
            endpointLatencyMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
            endpointReachable = true
        }
        if let m = metrics {
            applySystemMetrics(m)
        }
        if let p = portrait { tenantPortrait = p }
        if let l = logs { openLogs = l }
        if let list = instanceList { instances = list }
        if let tasks = tasks { bootTasks = tasks }
        if let tList = tenantList {
            tenants = enrichTenants(tList, with: instances, bootTasks: bootTasks)
        }
        if let unread = unread {
            unreadMessageCount = max(0, unread)
        }
    }

    /// 独立刷新未读站内消息数（用于消息中心读写后的轻量角标同步）
    func refreshUnreadMessageCount() async {
        guard !isDemoMode, authStage == .authenticated else { return }
        let base = RemoteServerStore.normalizeURL(serverURL)
        let msgSvc = SystemMessageBackendService(baseURL: base, client: apiClient)
        if let count = try? await msgSvc.countUnread() {
            unreadMessageCount = max(0, count)
        }
    }

    /// 仅刷新宿主机实时遥测（`/boot/stats`），供概览页定时轮询驱动实时网络吞吐波形（单位统一为 KB/s）
    func refreshSystemMetrics() async {
        guard !isDemoMode, authStage == .authenticated else { return }
        let base = RemoteServerStore.normalizeURL(serverURL)
        let dashSvc = DashboardBackendService(baseURL: base, client: apiClient)
        if let m = try? await dashSvc.fetchSystemMetrics() {
            applySystemMetrics(m)
        }
    }

    private func applySystemMetrics(_ m: SystemMetrics) {
        systemMetrics = m
        networkUploadHistory.append(max(0, m.uploadSpeedKBps))
        networkDownloadHistory.append(max(0, m.downloadSpeedKBps))
        if networkUploadHistory.count > 24 { networkUploadHistory.removeFirst() }
        if networkDownloadHistory.count > 24 { networkDownloadHistory.removeFirst() }
    }

    /// 用已拉取的实例与抢机任务动态聚合每个租户的 ARM OCPU / 存储卷 / 活跃实例统计
    private func enrichTenants(_ list: [TenantItem], with instances: [InstanceItem], bootTasks: [BootTaskItem]) -> [TenantItem] {
        list.map { tenant in
            var t = tenant
            let owned = instances.filter {
                $0.tenantId == tenant.id
                    || $0.tenantName == tenant.name
                    || $0.tenantName == tenant.resolvedTenancyName
            }
            let armUsed = owned.filter { $0.architecture.uppercased().contains("ARM") || $0.shape.contains("A1") }
                .reduce(0) { $0 + $1.ocpus }
            let diskUsed = owned.reduce(0) { $0 + $1.bootVolumeSizeInGBs }
            let taskCount = bootTasks.filter {
                ($0.tenantName == tenant.name || $0.tenantName == tenant.resolvedTenancyName) && $0.isRunning
            }.count
            t.armOcpuUsed = armUsed
            t.bootVolumeUsedGB = diskUsed
            t.instanceCount = owned.count
            t.activeTaskCount = max(t.activeTaskCount, taskCount)
            if !owned.isEmpty {
                let running = owned.filter(\.isRunning).count
                t.instanceSummary = "\(owned.count) 台（\(running) 运行中）"
            }
            return t
        }
    }

    // MARK: - 实例真实运维操作（04 / 05）

    func toggleInstancePower(_ instance: InstanceItem) async {
        let targetRunning = !instance.isRunning
        if !isDemoMode {
            let svc = InstancesBackendService(baseURL: serverURL, client: apiClient)
            do {
                let msg = targetRunning
                    ? try await svc.startInstance(localId: instance.id)
                    : try await svc.stopInstance(localId: instance.id)
                toast.show(msg)
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return
            }
        } else {
            toast.show(targetRunning ? "已向 \(instance.displayName) 发送启动指令" : "已向 \(instance.displayName) 发送停止指令")
        }
        if let idx = instances.firstIndex(where: { $0.id == instance.id }) {
            instances[idx].state = targetRunning ? "RUNNING" : "STOPPED"
        }
    }

    func rotatePublicIP(_ instance: InstanceItem) async {
        if !isDemoMode {
            let svc = InstancesBackendService(baseURL: serverURL, client: apiClient)
            do {
                let msg = try await svc.changeIp(localId: instance.id)
                toast.show(msg)
                await refreshAll()
                return
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return
            }
        }
        toast.show("已提交 \(instance.displayName) 弹性公网 IP 轮换任务")
    }

    func enableInstanceIPv6(_ instance: InstanceItem) async {
        if !isDemoMode {
            let svc = InstancesBackendService(baseURL: serverURL, client: apiClient)
            do {
                let msg = try await svc.enableIpv6(localId: instance.id)
                toast.show(msg)
                await refreshAll()
                return
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return
            }
        }
        toast.show("已开启 \(instance.displayName) 双栈 IPv6")
    }

    func renameInstance(_ instance: InstanceItem, newName: String) async {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if !isDemoMode {
            let svc = InstancesBackendService(baseURL: serverURL, client: apiClient)
            do {
                let msg = try await svc.updateName(localId: instance.id, newName: clean)
                toast.show(msg)
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return
            }
        } else {
            toast.show("实例名称已更新为 \(clean)")
        }
        if let idx = instances.firstIndex(where: { $0.id == instance.id }) {
            instances[idx].displayName = clean
        }
    }

    @discardableResult
    func updateInstanceBootVolume(_ instance: InstanceItem, sizeGB: Int64, vpus: Int?) async -> Bool {
        let sizeChanged = sizeGB > Int64(instance.bootVolumeSizeInGBs)
        let vpuChanged = (vpus != nil && vpus != instance.vpusPerGB)
        guard sizeChanged || vpuChanged else {
            toast.show("引导卷容量与 VPU 未发生变化")
            return false
        }
        if !isDemoMode {
            let svc = InstancesBackendService(baseURL: serverURL, client: apiClient)
            do {
                var messages: [String] = []
                if sizeChanged {
                    let msg = try await svc.updateBootVolume(localId: instance.id, sizeGB: sizeGB)
                    messages.append(msg)
                }
                if vpuChanged, let vpus {
                    guard !instance.bootVolumeId.isEmpty else {
                        throw APIError.serverMessage("当前实例未同步引导卷 OCID，无法修改 VPU")
                    }
                    let msg = try await svc.updateVpu(
                        bootVolumeId: instance.bootVolumeId,
                        tenantId: "\(instance.tenantId)",
                        instanceDetailId: instance.id,
                        vpus: vpus
                    )
                    messages.append(msg)
                }
                toast.show(messages.isEmpty ? "引导卷配置已更新" : messages.joined(separator: " · "))
                await refreshAll()
                return true
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return false
            }
        }
        if let idx = instances.firstIndex(where: { $0.id == instance.id }) {
            instances[idx].bootVolumeSizeInGBs = Int(sizeGB)
            if let vpus { instances[idx].vpusPerGB = vpus }
        }
        toast.show("引导卷已更新为 \(sizeGB) GB · VPU \(vpus ?? instance.vpusPerGB)")
        return true
    }

    func sendTerminateVerificationCode(_ instance: InstanceItem) async -> Bool {
        guard !isDemoMode else {
            toast.show("演示模式：销毁验证码 668899 已下发")
            return true
        }
        let svc = InstancesBackendService(baseURL: serverURL, client: apiClient)
        do {
            let msg = try await svc.sendTerminateCode(localId: instance.id)
            toast.show(msg)
            return true
        } catch {
            toast.show(error.localizedDescription, isError: true)
            return false
        }
    }

    func terminateInstance(_ instance: InstanceItem, verificationCode: String) async -> Bool {
        if !isDemoMode {
            let svc = InstancesBackendService(baseURL: serverURL, client: apiClient)
            do {
                let msg = try await svc.terminateInstance(localId: instance.id, code: verificationCode)
                toast.show(msg)
                instances.removeAll { $0.id == instance.id }
                return true
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return false
            }
        }
        instances.removeAll { $0.id == instance.id }
        toast.show("已提交销毁指令：\(instance.displayName)")
        return true
    }

    // MARK: - 抢机任务与实时开机日志 SSE（07 / 08 / 09）

    func toggleBootTask(_ task: BootTaskItem) async {
        let shouldStart = !task.isRunning
        if !isDemoMode {
            let svc = BootBackendService(baseURL: serverURL, client: apiClient)
            do {
                let msg = shouldStart
                    ? try await svc.startBoot(bootId: task.id)
                    : try await svc.stopBoot(bootId: task.id)
                toast.show(msg)
                await refreshAll()
                return
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return
            }
        }
        if let idx = bootTasks.firstIndex(where: { $0.id == task.id }) {
            bootTasks[idx].status = shouldStart ? .running : .queued
        }
        toast.show(shouldStart ? "已启动抢机任务：\(task.taskName)" : "已暂停抢机任务：\(task.taskName)")
    }

    func triggerManualBoot(_ task: BootTaskItem) async {
        if !isDemoMode {
            let svc = BootBackendService(baseURL: serverURL, client: apiClient)
            do {
                let msg = try await svc.manualBoot(bootId: task.id)
                toast.show(msg)
                return
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return
            }
        }
        if let idx = bootTasks.firstIndex(where: { $0.id == task.id }) {
            bootTasks[idx].todayAttempts += 1
        }
        toast.show("已触发手动探测开机：\(task.tenantName)")
    }

    func batchBootAction(start: Bool) async {
        if !isDemoMode {
            let svc = BootBackendService(baseURL: serverURL, client: apiClient)
            do {
                let msg = start ? try await svc.batchStart() : try await svc.batchStop()
                toast.show(msg)
                await refreshAll()
                return
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return
            }
        }
        for i in bootTasks.indices where bootTasks[i].status != .done {
            bootTasks[i].status = start ? .running : .queued
        }
        toast.show(start ? "已批量启动全部抢机任务" : "已批量暂停全部抢机任务")
    }

    func querySystemImages(tenantId: Int64, shape: ComputeShape, refresh: Bool = false) async -> [SystemImageOption] {
        guard !isDemoMode else {
            return [
                SystemImageOption(id: "demo-ubuntu-2404", displayName: "Canonical Ubuntu 24.04 Minimal", operatingSystem: "Canonical Ubuntu", operatingSystemVersion: "24.04"),
                SystemImageOption(id: "demo-ubuntu-2204", displayName: "Canonical Ubuntu 22.04", operatingSystem: "Canonical Ubuntu", operatingSystemVersion: "22.04"),
                SystemImageOption(id: "demo-oracle-9", displayName: "Oracle Linux 9", operatingSystem: "Oracle Linux", operatingSystemVersion: "9")
            ]
        }
        let svc = BootBackendService(baseURL: serverURL, client: apiClient)
        let shapeType = shape.isARM ? "ARM" : "AMD"
        return (try? await svc.querySystemImages(tenantId: tenantId, shapeType: shapeType, refresh: refresh)) ?? []
    }

    func submitNewBootTask(
        tenant: TenantItem,
        region: String,
        ad: String,
        shape: ComputeShape,
        ocpu: Int,
        memoryGB: Int,
        bootVolumeGB: Int,
        loopSeconds: Int,
        dayGap: String,
        rootPassword: String = "",
        image: SystemImageOption? = nil
    ) async -> Bool {
        if !isDemoMode {
            let svc = BootBackendService(baseURL: serverURL, client: apiClient)
            let pwd = rootPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? RootPasswordGenerator.generate()
                : rootPassword
            let fields: [String: String] = [
                "tenantId": "\(tenant.id)",
                "ocpu": "\(ocpu)",
                "memory": "\(memoryGB)",
                "disk": "\(bootVolumeGB)",
                "architecture": shape.isARM ? "ARM" : "AMD",
                "loopTime": "\(loopSeconds)",
                "instanceCount": "1",
                "rootPassword": pwd,
                "imageId": image?.id ?? "",
                "operatingSystem": image?.operatingSystem ?? "Canonical Ubuntu",
                "operatingSystemVersion": image?.operatingSystemVersion ?? "24.04",
                "dayGap": dayGap,
                "notifyFlag": "NO",
                "cloudType": "1"
            ]
            do {
                let msg = try await svc.saveBootInstance(fields: fields)
                toast.show(msg)
                await refreshAll()
                return true
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return false
            }
        }
        let nextId = (bootTasks.map(\.id).max() ?? 10) + 1
        let range = DayGapRange.parse(dayGap)
        let policyLabel = range.allDay ? "全天执行 00:00–24:00" : String(format: "%02d:00–%02d:00", range.startHour, range.endHour)
        let item = BootTaskItem(
            id: nextId,
            tenantName: tenant.name,
            taskName: "\(shape.shortTitle)-\(ocpu)C\(memoryGB)G",
            regionCode: region,
            regionFlag: tenant.regionFlag,
            availabilityDomains: ad,
            architecture: shape.isARM ? "ARM64 Ampere" : "AMD x86",
            specSummary: "\(shape.rawValue) · \(ocpu)C · \(memoryGB)G · \(bootVolumeGB)G NVMe",
            status: .running,
            yesterdayAttempts: 0,
            todayAttempts: 1,
            failCount: 0,
            successCount: 0,
            loopIntervalSeconds: loopSeconds,
            schedulePolicy: "轮询间隔 \(loopSeconds)s · 策略: \(policyLabel)",
            warningNote: nil
        )
        bootTasks.insert(item, at: 0)
        toast.show("已校验并启动抢机任务（\(tenant.name)）")
        return true
    }

    /// 编辑既有抢机任务配置（`POST /boot/updateBoot`，更新原任务而非误入新建流程）
    func updateBootTask(
        id: Int64,
        ocpu: Int,
        memoryGB: Int,
        diskGB: Int,
        loopSeconds: Int,
        rootPassword: String,
        dayGap: String
    ) async -> Bool {
        if !isDemoMode {
            let svc = BootBackendService(baseURL: serverURL, client: apiClient)
            do {
                let msg = try await svc.updateBoot(
                    id: id,
                    ocpu: ocpu,
                    memory: memoryGB,
                    disk: diskGB,
                    loopTime: loopSeconds,
                    rootPassword: rootPassword,
                    dayGap: dayGap
                )
                toast.show(msg)
                await refreshAll()
                return true
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return false
            }
        }
        if let idx = bootTasks.firstIndex(where: { $0.id == id }) {
            let range = DayGapRange.parse(dayGap)
            let policyLabel = range.allDay ? "全天执行 00:00–24:00" : String(format: "%02d:00–%02d:00", range.startHour, range.endHour)
            bootTasks[idx].ocpu = ocpu
            bootTasks[idx].memoryGB = memoryGB
            bootTasks[idx].diskGB = diskGB
            bootTasks[idx].loopIntervalSeconds = loopSeconds
            bootTasks[idx].dayGap = dayGap
            bootTasks[idx].rootPassword = rootPassword
            bootTasks[idx].schedulePolicy = "轮询间隔 \(loopSeconds)s · 策略: \(policyLabel)"
        }
        toast.show("演示模式：已更新任务 #\(id) 配置")
        return true
    }

    func startBootLogStream() {
        guard !isDemoMode else { isBootLogStreaming = true; return }
        let base = RemoteServerStore.normalizeURL(serverURL)
        loadingDomains.insert(.bootLogs)
        Task {
            defer {
                loadingDomains.remove(.bootLogs)
                if !Task.isCancelled {
                    loadedDomains.insert(.bootLogs)
                }
            }
            let svc = DashboardBackendService(baseURL: base, client: apiClient)
            if let history = try? await svc.fetchOpenLogLines(lines: 300) {
                openLogs = history
            }
        }
        bootLogSSE.start(
            baseURL: base,
            path: "/system/streamLogs",
            query: ["isBootLog": "true"],
            apiClient: apiClient,
            onOpen: { [weak self] in
                self?.isBootLogStreaming = true
            },
            onEvent: { [weak self] _, payload in
                guard let self else { return }
                let entry = DashboardBackendService.parseLogLine(payload)
                self.openLogs.insert(entry, at: 0)
                if self.openLogs.count > 400 { self.openLogs.removeLast() }
            },
            onClose: { [weak self] _ in
                self?.isBootLogStreaming = false
            }
        )
    }

    func stopBootLogStream() {
        bootLogSSE.stop()
        isBootLogStreaming = false
    }

    // MARK: - 租户巡检与导入（10 / 11）

    func runTenantHealthCheck() {
        guard !isDemoMode else {
            toast.show("演示模式：14 个租户健康巡检完成")
            return
        }
        toast.show("已启动全量租户健康巡检流…")
        tenantHealthSSE.start(
            baseURL: serverURL,
            path: "/tenants/checkAccountsStream",
            apiClient: apiClient,
            onOpen: {},
            onEvent: { [weak self] event, payload in
                if event == "complete" || event == "done" {
                    self?.toast.show("全量租户健康巡检已完成")
                    Task { await self?.refreshAll() }
                } else if !payload.isEmpty, let obj = JSONParse.object(Data(payload.utf8)),
                          let msg = JSONParse.nonEmptyString(obj["message"]) {
                    self?.toast.show(msg)
                }
            },
            onClose: { [weak self] error in
                if let error {
                    self?.toast.show("巡检中断：\(error.localizedDescription)", isError: true)
                }
            }
        )
    }

    func importTenantAPI(
        customName: String,
        userOCID: String,
        fingerprint: String,
        tenancyOCID: String,
        region: String,
        privateKeyPEM: String
    ) async -> Bool {
        if !isDemoMode {
            let svc = TenantsBackendService(baseURL: serverURL, client: apiClient)
            do {
                let msg = try await svc.importTenant(
                    customName: customName,
                    userOCID: userOCID,
                    fingerprint: fingerprint,
                    tenancyOCID: tenancyOCID,
                    region: region,
                    privateKeyPEM: privateKeyPEM
                )
                toast.show(msg)
                await refreshAll()
                return true
            } catch {
                toast.show(error.localizedDescription, isError: true)
                return false
            }
        }
        toast.show("演示模式：已导入租户 \(customName)")
        return true
    }

    // MARK: - 二级工具页（13–20）按需加载真实后端数据

    func loadAiToolsData(refresh: Bool = false) async {
        guard !isDemoMode else { return }
        loadingDomains.insert(.aiTools)
        defer {
            loadingDomains.remove(.aiTools)
            if !Task.isCancelled { loadedDomains.insert(.aiTools) }
        }
        let svc = AiBackendService(baseURL: serverURL, client: apiClient)
        if let firstTenant = tenants.first, let models = try? await svc.fetchModels(tenantId: firstTenant.id, refresh: refresh), !models.isEmpty {
            aiModels = models
        } else if let configs = try? await svc.fetchTelegramAiConfigs() {
            aiModels = configs
        }
    }

    func loadProxyRegionsData() async {
        guard !isDemoMode else { return }
        loadingDomains.insert(.proxyRegions)
        defer {
            loadingDomains.remove(.proxyRegions)
            if !Task.isCancelled { loadedDomains.insert(.proxyRegions) }
        }
        let svc = ProxyRegionsBackendService(baseURL: serverURL, client: apiClient)
        async let proxies = try? svc.fetchProxies()
        async let regions = try? svc.fetchRegionHealths()
        if let p = await proxies { proxyNodes = p }
        if let r = await regions { regionHealths = r }
    }

    func loadNetworkVpsData() async {
        guard !isDemoMode else { return }
        loadingDomains.insert(.networkVps)
        defer {
            loadingDomains.remove(.networkVps)
            if !Task.isCancelled { loadedDomains.insert(.networkVps) }
        }
        let svc = NetworkVpsBackendService(baseURL: serverURL, client: apiClient)
        if let probes = try? await svc.fetchOverview() {
            networkProbes = probes
        }
    }

    /// 切换服务商 Tab 时立即同步清空上一页域名、记录与错误状态，避免残留前一页数据或错误提示
    func resetDomainCdnState() {
        domainRequestSerial += 1
        domainIsLoading = false
        domainErrorMessage = nil
        dnsZones = []
        activeZoneId = ""
        activeZoneName = ""
        dnsRecords = []
    }

    func loadDomainCdnData(isEdgeOne: Bool, preferredZoneId: String? = nil) async {
        guard !isDemoMode else {
            domainErrorMessage = nil
            domainIsLoading = false
            return
        }
        domainRequestSerial += 1
        let serial = domainRequestSerial
        domainIsLoading = true
        domainErrorMessage = nil
        if preferredZoneId == nil {
            dnsZones = []
            activeZoneId = ""
            activeZoneName = ""
            dnsRecords = []
        }
        let svc = DomainCdnBackendService(baseURL: serverURL, client: apiClient)
        do {
            let res = isEdgeOne
                ? try await svc.fetchEdgeOneRecordsWithZone(preferredZoneId: preferredZoneId)
                : try await svc.fetchCloudflareRecordsWithZone(preferredZoneId: preferredZoneId)
            guard !Task.isCancelled, serial == domainRequestSerial else { return }
            domainIsLoading = false
            domainErrorMessage = nil
            dnsZones = res.zones
            activeZoneId = res.zoneId
            activeZoneName = res.zoneName
            dnsRecords = res.records
        } catch {
            guard !Task.isCancelled, serial == domainRequestSerial else { return }
            domainIsLoading = false
            // 保留精确的后端/上游错误信息，严禁伪装成“未配置/无站点”
            domainErrorMessage = error.localizedDescription
            dnsZones = []
            activeZoneId = ""
            activeZoneName = ""
            dnsRecords = []
        }
    }

    func selectDnsZone(zoneId: String, isEdgeOne: Bool) async {
        guard let target = dnsZones.first(where: { $0.id == zoneId }) else { return }
        domainRequestSerial += 1
        let serial = domainRequestSerial
        domainIsLoading = true
        domainErrorMessage = nil
        activeZoneId = target.id
        activeZoneName = target.name
        dnsRecords = []
        guard !isDemoMode else { domainIsLoading = false; return }
        let svc = DomainCdnBackendService(baseURL: serverURL, client: apiClient)
        do {
            let records = isEdgeOne
                ? try await svc.fetchEdgeOneRecords(zoneId: target.id)
                : try await svc.fetchCloudflareRecords(zoneId: target.id)
            guard !Task.isCancelled, serial == domainRequestSerial else { return }
            domainIsLoading = false
            dnsRecords = records
        } catch {
            guard !Task.isCancelled, serial == domainRequestSerial else { return }
            domainIsLoading = false
            domainErrorMessage = error.localizedDescription
            toast.show(error.localizedDescription, isError: true)
        }
    }

    func loadDomainProviderConfigs() async {
        guard !isDemoMode else { return }
        let svc = DomainCdnBackendService(baseURL: serverURL, client: apiClient)
        if let cfg = try? await svc.fetchProviderConfigs() {
            domainProviderConfig = cfg
        }
    }

    func loadStorageRegistryMailData() async {
        guard !isDemoMode else { return }
        loadingDomains.insert(.storageMail)
        defer {
            loadingDomains.remove(.storageMail)
            if !Task.isCancelled { loadedDomains.insert(.storageMail) }
        }
        guard let firstTenant = tenants.first else { return }
        let svc = StorageRegistryMailBackendService(baseURL: serverURL, client: apiClient)
        async let vols = try? svc.fetchBlockVolumes(tenantId: firstTenant.id)
        async let buckets = try? svc.fetchBuckets(tenantId: firstTenant.id)
        if let v = await vols { storageVolumes = v }
        if let b = await buckets { storageBuckets = b }
    }

    func loadNotifySecurityData() async {
        guard !isDemoMode else { return }
        loadingDomains.insert(.notifySecurity)
        defer {
            loadingDomains.remove(.notifySecurity)
            if !Task.isCancelled { loadedDomains.insert(.notifySecurity) }
        }
        let svc = NotifySecurityBackendService(baseURL: serverURL, client: apiClient)
        if let channels = try? await svc.fetchNotifyChannels() {
            notifyChannels = channels
        }
        if let summary = try? await svc.fetchIpWhitelistSummary() {
            ipWhitelistSummary = summary
        }
    }

    func loadMfaMemoMigrationData() async {
        guard !isDemoMode else { return }
        loadingDomains.insert(.mfaMemo)
        defer {
            loadingDomains.remove(.mfaMemo)
            if !Task.isCancelled { loadedDomains.insert(.mfaMemo) }
        }
        let svc = MfaMemoMigrationBackendService(baseURL: serverURL, client: apiClient)
        async let keys = try? svc.fetchMfaKeys()
        async let memoList = try? svc.fetchMemos()
        if let k = await keys { mfaVault = k }
        if let m = await memoList { memos = m }
    }

    func loadApiTokenSysLogsData() async {
        guard !isDemoMode else { return }
        loadingDomains.insert(.apiTokenLogs)
        defer {
            loadingDomains.remove(.apiTokenLogs)
            if !Task.isCancelled { loadedDomains.insert(.apiTokenLogs) }
        }
        let svc = ApiTokenSysLogsBackendService(baseURL: serverURL, client: apiClient)
        async let tokens = try? svc.fetchApiTokens()
        async let logs = try? svc.fetchSystemLogs(lines: 200)
        if let t = await tokens { apiTokens = t }
        if let l = await logs { systemLogs = l }
    }

    func startSystemLogStream() {
        guard !isDemoMode else { isSystemLogStreaming = true; return }
        systemLogSSE.start(
            baseURL: serverURL,
            path: "/system/streamLogs",
            query: ["isBootLog": "false"],
            apiClient: apiClient,
            onOpen: { [weak self] in self?.isSystemLogStreaming = true },
            onEvent: { [weak self] _, payload in
                guard let self else { return }
                let entry = DashboardBackendService.parseLogLine(payload)
                self.systemLogs.insert(entry, at: 0)
                if self.systemLogs.count > 400 { self.systemLogs.removeLast() }
            },
            onClose: { [weak self] _ in self?.isSystemLogStreaming = false }
        )
    }

    func stopSystemLogStream() {
        systemLogSSE.stop()
        isSystemLogStreaming = false
    }

    func stopAllStreams() {
        bootLogSSE.stop()
        systemLogSSE.stop()
        tenantHealthSSE.stop()
        isBootLogStreaming = false
        isSystemLogStreaming = false
    }

    // MARK: - 模拟器自动化验收启动参数解析

    func applyLaunchArguments(_ args: [String], appearance: AppearanceStore) {
        if args.contains("--demo") {
            isDemoMode = true
            isRestoringSession = false
            endpointReachable = true
            endpointLatencyMs = 28
            loadDemoCatalog()
        }
        for arg in args {
            if arg.hasPrefix("--style="), let style = AppDesignStyle(rawValue: String(arg.dropFirst(8))) {
                appearance.selectDesign(style, adoptDefaultMode: true)
            }
            if arg.hasPrefix("--mode="), let mode = AppAppearanceMode(rawValue: String(arg.dropFirst(7))) {
                appearance.mode = mode
            }
            if arg.hasPrefix("--lang="), let loc = AppLocale(flexibleRaw: String(arg.dropFirst(7))) {
                appearance.locale = loc
            }
            if arg.hasPrefix("--locale="), let loc = AppLocale(flexibleRaw: String(arg.dropFirst(9))) {
                appearance.locale = loc
            }
            if arg.hasPrefix("--server=") {
                selectRemoteServer(String(arg.dropFirst(9)))
            }
            if arg.hasPrefix("--screen=") {
                isRestoringSession = false
                let code = String(arg.dropFirst(9))
                applyScreenCode(code)
            }
            #if DEBUG
            if arg.hasPrefix("--live-screen=") {
                pendingLiveScreenCode = String(arg.dropFirst(14))
            }
            #endif
        }
    }

    private func applyScreenCode(_ code: String) {
        switch code {
        case "01":
            authStage = .login
        case "02":
            authStage = .twoFactor(
                username: "admin",
                password: "demo",
                rememberMe: true,
                factorConfig: LoginFactorConfig(messageEnabled: true, mfaEnabled: true)
            )
        case "03":
            authStage = .authenticated; selectedTab = .monitor; navigationPath = []
        case "04":
            authStage = .authenticated; selectedTab = .instances; navigationPath = []
        case "05":
            authStage = .authenticated; selectedTab = .instances
            navigationPath = instances.first.map { [.instanceDetail($0)] } ?? []
        case "06":
            authStage = .authenticated; selectedTab = .instances
            navigationPath = instances.first.map { [.terminal($0, .ssh)] } ?? []
        case "06-runcmd":
            authStage = .authenticated; selectedTab = .instances
            navigationPath = instances.first.map { [.terminal($0, .runCommand)] } ?? []
        case "07":
            authStage = .authenticated; selectedTab = .grab; navigationPath = []
        case "08":
            authStage = .authenticated; selectedTab = .grab
            navigationPath = [.bootCreate(tenants.first)]
        case "08-edit":
            authStage = .authenticated; selectedTab = .grab
            navigationPath = bootTasks.first.map { [.bootEdit($0)] } ?? [.bootCreate(tenants.first)]
        case "09":
            authStage = .authenticated; selectedTab = .grab
            navigationPath = [.liveBootLogs]
        case "10":
            authStage = .authenticated; selectedTab = .tenants; navigationPath = []
        case "11":
            authStage = .authenticated; selectedTab = .tenants
            navigationPath = tenants.first.map { [.tenantQuota($0, .quota)] } ?? []
        case "11-cost":
            authStage = .authenticated; selectedTab = .tenants
            navigationPath = tenants.first.map { [.tenantQuota($0, .cost)] } ?? []
        case "11-traffic":
            authStage = .authenticated; selectedTab = .tenants
            navigationPath = tenants.first.map { [.tenantQuota($0, .traffic)] } ?? []
        case "11-audit":
            authStage = .authenticated; selectedTab = .tenants
            navigationPath = tenants.first.map { [.tenantQuota($0, .audit)] } ?? []
        case "12":
            authStage = .authenticated; selectedTab = .more; navigationPath = []
        case "13":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.aiChat]
        case "14":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.proxyRegions(.proxy)]
        case "14-regions":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.proxyRegions(.regions)]
        case "15":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.networkVps(.probe)]
        case "15-ip":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.networkVps(.ipQuality)]
        case "16":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.domainCdn]
        case "17":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.storageRegistryMail(.block)]
        case "17-registry":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.storageRegistryMail(.registry)]
        case "17-mail":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.storageRegistryMail(.mail)]
        case "18":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.notifySecurity(.notify)]
        case "18-sec":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.notifySecurity(.security)]
        case "19":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.mfaMemoMigration]
        case "20":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.apiTokenSysLogs(.token)]
        case "20-logs":
            authStage = .authenticated; selectedTab = .more; navigationPath = [.apiTokenSysLogs(.sysLogs)]
        case "21":
            authStage = .authenticated; selectedTab = .monitor; navigationPath = [.messageCenter]
        case "22":
            authStage = .authenticated; selectedTab = .tenants
            navigationPath = tenants.first.map { [.tenantQuota($0, .regions)] } ?? []
        case "23":
            authStage = .authenticated; selectedTab = .tenants
            navigationPath = tenants.first.map { [.tenantQuota($0, .security)] } ?? []
        case "24":
            authStage = .authenticated; selectedTab = .instances
            navigationPath = instances.first.map { [.instanceVnicManage($0)] } ?? []
        case "25":
            authStage = .authenticated; selectedTab = .tenants
            navigationPath = tenants.first.map { [.tenantQuota($0, .iam)] } ?? []
        default:
            break
        }
    }
}
