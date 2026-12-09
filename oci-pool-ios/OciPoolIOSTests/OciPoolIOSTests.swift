import XCTest
import SwiftUI
@testable import OciPoolIOS

/// 自定义 URLProtocol 桩，用于离线验证真实 HTTP 报文格式、请求头与错误映射
nonisolated final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class OciPoolIOSTests: XCTestCase {

    // MARK: - 1. 主题与偏好持久化测试

    @MainActor
    func testAppearanceStoreDualStyleAndPersistence() {
        let suiteName = "com.nodewebzsz.ocipool.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppearanceStore(defaults: defaults)
        XCTAssertEqual(store.design, .claude)
        XCTAssertEqual(store.accent, .coral)
        XCTAssertEqual(store.mode, .light)

        // 切换至经典深色并修改强调色，再切回 Claude 时各自强调色独立记忆
        store.selectDesign(.classic, adoptDefaultMode: true)
        XCTAssertEqual(store.design, .classic)
        XCTAssertEqual(store.accent, .green)
        XCTAssertEqual(store.mode, .dark)

        store.accent = .cyan
        store.density = .compact

        store.selectDesign(.claude, adoptDefaultMode: true)
        XCTAssertEqual(store.accent, .coral)
        XCTAssertEqual(store.mode, .light)

        // 持久化回读校验
        let reloaded = AppearanceStore(defaults: defaults)
        XCTAssertEqual(reloaded.design, .claude)
        XCTAssertEqual(reloaded.density, .compact)
        reloaded.selectDesign(.classic)
        XCTAssertEqual(reloaded.accent, .cyan)
    }

    @MainActor
    func testPaletteResolutionForBothThemes() {
        let light = AppPalette.resolve(style: .claude, isDark: false, accentPreset: .coral)
        let dark = AppPalette.resolve(style: .classic, isDark: true, accentPreset: .green)
        XCTAssertFalse(light.isDark)
        XCTAssertTrue(dark.isDark)
        XCTAssertEqual(light.accentHex, "#CC785C")
        XCTAssertEqual(dark.accentHex, "#35C177")
    }

    @MainActor
    func testLocaleTogglePersistenceAndTranslation() {
        let suiteName = "com.nodewebzsz.ocipool.i18n.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            AppI18n.shared.setLocale(.zhCN, defaults: nil)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = AppearanceStore(defaults: defaults)
        XCTAssertEqual(store.locale, .zhCN)
        XCTAssertEqual(L("登录控制台"), "登录控制台")
        XCTAssertEqual(L("界面风格"), "界面风格")

        // 切换至英文并校验持久化与核心/动态翻译
        store.toggleLocale()
        XCTAssertEqual(store.locale, .enUS)
        XCTAssertEqual(AppI18n.shared.locale, .enUS)

        let reloaded = AppearanceStore(defaults: defaults)
        XCTAssertEqual(reloaded.locale, .enUS)

        // 语言自称在英文模式下保持原样，避免用户误切后找不到中文选项
        XCTAssertEqual(L("简体中文"), "简体中文")

        // 登录页、主 Tab 与设置核心词条翻译校验
        let staticSamples = [
            "界面风格", "多租户 Oracle Cloud 池化运维平台", "远程服务端", "管理员凭据",
            "登录控制台", "概览", "实例", "抢机", "租户", "更多", "界面语言", "极速开机"
        ]
        for zh in staticSamples {
            let en = L(zh)
            XCTAssertNotEqual(en, zh, "Expected translation for: \(zh)")
            XCTAssertFalse(AppI18n.containsCJK(en), "Unexpected CJK remaining in '\(en)' for '\(zh)'")
        }

        // 动态正则与多段组合句式翻译校验
        let dynamicSamples = [
            "共 15 台",
            "抢机任务 · 3 项运行中",
            "运行 14d 6h",
            "账龄 365天",
            "有效 7 · 失效 2",
            "多租户网关正常 · 接口延迟 34ms · 共 6 组预开配置",
            "账号 admin 已启用双因素保护，请输入验证器中的 6 位动态口令",
            "轮询间隔 45s · 策略: 全天执行 00:00–24:00 · 智能指数退避",
            "轮询间隔 120s (动态) · 策略: 凌晨时段 01:00–08:00",
            "计划: 白天时段 09:00–18:00",
            "🇯🇵 ap-tokyo-1 (自动轮询)",
            "机房 IP · 原生日本 (AS31898)",
            "正在拉取 Cloudflare 站点与 DNS 解析记录…",
            "演示模式：Telegram Bot 配置已保存",
            "发行方：mfa-oci-pool · 登录校验 6 位动态口令"
        ]
        for zh in dynamicSamples {
            let en = L(zh)
            XCTAssertNotEqual(en, zh, "Expected dynamic translation for: \(zh)")
            XCTAssertFalse(AppI18n.containsCJK(en), "Unexpected CJK remaining in '\(en)' for '\(zh)'")
        }

        // 实例规格配置弹窗、详情 VPU 档位、探针抖动与流量格式化回归校验
        XCTAssertEqual(L("CPU 核心数：4 OCPU"), "CPU Cores: 4 OCPU")
        XCTAssertEqual(L("物理内存：24 GB"), "Memory: 24 GB")
        XCTAssertEqual(L("100 GB · VPU 10 (平衡)"), "100 GB · VPU 10 (Balanced)")
        XCTAssertEqual(L("波动 ±1.8ms"), "Jitter ±1.8ms")
        XCTAssertEqual(L("日均 1.25 GB"), "Avg 1.25 GB/d")
        XCTAssertEqual(L("出站 3.40 GB"), "Out 3.40 GB")
        XCTAssertEqual(L("入站 0.85 GB · 合计 4.25 GB"), "In 0.85 GB · Total 4.25 GB")
        XCTAssertEqual(L("今日 228 次"), "Today 228")
        XCTAssertEqual(L("共 6 组任务"), "6 task groups")
        XCTAssertEqual(L("成功率 6.3%"), "Success 6.3%")
        XCTAssertEqual(L("全局累计尝试"), "All-time attempts")
        XCTAssertEqual(L("当前计数为零"), "Counter is zero")
        XCTAssertEqual(L("当前失败计数"), "Current failure count")
        XCTAssertEqual(L("无报错记录"), "No errors")
        XCTAssertEqual(L("退避中 1 项"), "1 in backoff")
        XCTAssertEqual(L("失败率 6.5%"), "Fail 6.5%")

        // 遍历 DemoDataCatalog 全量策略、告警、说明、消息、日志与规则，断言英文模式下零中文残留
        for task in DemoDataCatalog.bootTasks {
            XCTAssertFalse(AppI18n.containsCJK(L(task.schedulePolicy)), "Policy CJK leak: \(L(task.schedulePolicy))")
            if let warn = task.warningNote {
                XCTAssertFalse(AppI18n.containsCJK(L(warn)), "Warning CJK leak: \(L(warn))")
            }
        }
        for tenant in DemoDataCatalog.tenants {
            XCTAssertFalse(AppI18n.containsCJK(L(tenant.accountTypeLabel)), "Tenant label CJK leak: \(L(tenant.accountTypeLabel))")
            XCTAssertFalse(AppI18n.containsCJK(L(tenant.instanceSummary)), "Tenant summary CJK leak: \(L(tenant.instanceSummary))")
            XCTAssertFalse(AppI18n.containsCJK(L(tenant.publicIpSummary)), "Tenant IP summary CJK leak: \(L(tenant.publicIpSummary))")
        }
        for rule in DemoDataCatalog.securityRules {
            XCTAssertFalse(AppI18n.containsCJK(L(rule.description)), "Security rule CJK leak: \(L(rule.description))")
        }
        for ch in DemoDataCatalog.notifyChannels {
            XCTAssertFalse(AppI18n.containsCJK(L(ch.name)), "Channel name CJK leak: \(L(ch.name))")
            XCTAssertFalse(AppI18n.containsCJK(L(ch.subtitle)), "Channel subtitle CJK leak: \(L(ch.subtitle))")
            XCTAssertFalse(AppI18n.containsCJK(L(ch.eventsLabel)), "Channel events CJK leak: \(L(ch.eventsLabel))")
        }
        for msg in DemoDataCatalog.systemMessages {
            XCTAssertFalse(AppI18n.containsCJK(L(msg.subject)), "Message subject CJK leak: \(L(msg.subject))")
            XCTAssertFalse(AppI18n.containsCJK(L(msg.content)), "Message content CJK leak: \(L(msg.content))")
            XCTAssertFalse(AppI18n.containsCJK(L(msg.timeText)), "Message time CJK leak: \(L(msg.timeText))")
        }
        for log in DemoDataCatalog.openLogs {
            XCTAssertFalse(AppI18n.containsCJK(L(log.message)), "OpenLog CJK leak: \(L(log.message))")
        }

        // 启动参数 --lang=zh / --lang=en 解析校验
        let session = AppSession(defaults: defaults)
        session.applyLaunchArguments(["--lang=zh"], appearance: reloaded)
        XCTAssertEqual(reloaded.locale, .zhCN)
        session.applyLaunchArguments(["--lang=en"], appearance: reloaded)
        XCTAssertEqual(reloaded.locale, .enUS)
    }

    // MARK: - 2. 真实后端 JSON 解码测试

    @MainActor
    func testDashboardStatsAndSystemMetricsDecoding() throws {
        let statsJSON = """
        {
          "totalApiCalls": 14,
          "totalBootInstances": "18",
          "totalAttempts": 4820.0,
          "successfulAttempts": 16,
          "successRate": 98,
          "failCounts": 312
        }
        """.data(using: .utf8)!
        let stats = try JSONDecoder().decode(DashboardStats.self, from: statsJSON)
        XCTAssertEqual(stats.totalApiCalls, 14)
        XCTAssertEqual(stats.totalBootInstances, 18)
        XCTAssertEqual(stats.totalAttempts, 4820)
        XCTAssertEqual(stats.failCounts, 312)

        // 验证 Jackson LocalDateTime 数组格式解析
        let metricsJSON = """
        {
          "cpuUsage": 24.5,
          "cpuPhysicalCount": 4,
          "cpuModel": "Ampere A1",
          "memoryUsage": 42.8,
          "totalMemory": 8192,
          "usedMemory": 3502,
          "diskUsage": 35.5,
          "diskTotal": 85899345920,
          "diskUsed": 30494267801,
          "systemUptime": 1231200,
          "timestamp": [2026, 12, 1, 10, 42, 15]
        }
        """.data(using: .utf8)!
        let metrics = try JSONDecoder().decode(SystemMetrics.self, from: metricsJSON)
        XCTAssertEqual(metrics.timestamp, "2026-12-01 10:42:15")
        XCTAssertEqual(metrics.uptimeText, "运行 14d 6h")
        XCTAssertEqual(metrics.cpuModel, "Ampere A1")
    }

    @MainActor
    func testInstancesListDecoding() throws {
        let json = """
        {
          "content": [
            {
              "id": 101,
              "instanceId": "ocid1.instance.oc1.ap-tokyo-1.abc",
              "displayName": "tokyo-arm-prod-01",
              "regionCode": "ap-tokyo-1",
              "availabilityDomain": "AD-1",
              "tenancyName": "主账号-东京01",
              "shape": "VM.Standard.A1.Flex",
              "state": "RUNNING",
              "ocpus": 4,
              "memoryInGBs": 24,
              "bootVolumeSizeInGBs": 100,
              "vpusPerGB": "10",
              "publicIps": "138.2.45.142",
              "ipv6Addresses": "2603:c020:4:8100::a18f",
              "createTime": "2024-03-12 14:20"
            }
          ]
        }
        """.data(using: .utf8)!
        let list = try InstanceItem.decodeList(from: json)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].displayName, "tokyo-arm-prod-01")
        XCTAssertEqual(list[0].vpusPerGB, 10)
        XCTAssertEqual(list[0].regionFlag, "🇯🇵")
        XCTAssertTrue(list[0].isRunning)
        XCTAssertTrue(list[0].hasIpv6)
    }

    // MARK: - 3. 业务校验器、RFC 6238 TOTP 与脱敏测试

    @MainActor
    func testBootCreateAlwaysFreeAndCostValidator() {
        let freeArm = BootCreateValidator.evaluate(shape: .a1Flex, ocpu: 4, memoryGB: 24, bootVolumeGB: 100)
        XCTAssertTrue(freeArm.isAlwaysFree)
        XCTAssertTrue(freeArm.isGoldenRatioAligned)
        XCTAssertEqual(freeArm.formattedMonthlyUSD, "$0.00")
        XCTAssertNil(freeArm.warningMessage)

        let paidArm = BootCreateValidator.evaluate(shape: .a1Flex, ocpu: 6, memoryGB: 36, bootVolumeGB: 250)
        XCTAssertFalse(paidArm.isAlwaysFree)
        XCTAssertGreaterThan(paidArm.monthlyUSD, 0)
        XCTAssertNotNil(paidArm.warningMessage)

        let freeMicro = BootCreateValidator.evaluate(shape: .e2Micro, ocpu: 1, memoryGB: 1, bootVolumeGB: 50)
        XCTAssertTrue(freeMicro.isAlwaysFree)
        XCTAssertEqual(freeMicro.formattedMonthlyUSD, "$0.00")

        let paidE4 = BootCreateValidator.evaluate(shape: .e4Flex, ocpu: 2, memoryGB: 16, bootVolumeGB: 100)
        XCTAssertFalse(paidE4.isAlwaysFree)
        XCTAssertGreaterThan(paidE4.monthlyUSD, 50)
    }

    @MainActor
    func testDayGapRangeParsing() {
        let allDay = DayGapRange.parse("")
        XCTAssertTrue(allDay.valid && allDay.allDay)

        let morning = DayGapRange.parse("1-8")
        XCTAssertTrue(morning.valid && !morning.allDay)
        XCTAssertEqual(morning.startHour, 1)
        XCTAssertEqual(morning.endHour, 8)

        let invalidCrossDay = DayGapRange.parse("22-6")
        XCTAssertFalse(invalidCrossDay.valid)

        let invalidText = DayGapRange.parse("cron * * *")
        XCTAssertFalse(invalidText.valid)
    }

    @MainActor
    func testTotpRFC6238TestVector() {
        // RFC 6238 Appendix B 官方 SHA-1 测试向量: key = "12345678901234567890" (Base32: GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ), t = 59 -> 287082 (6 位截断)
        let secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        let code = TotpGenerator.code(secretBase32: secret, date: Date(timeIntervalSince1970: 59), period: 30, digits: 6)
        XCTAssertEqual(code, "287082")
        XCTAssertEqual(TotpGenerator.formattedSixDigits(code), "287 082")
    }

    @MainActor
    func testPrivacyMaskerAndRSAPublicKeyExtraction() {
        XCTAssertEqual(PrivacyMasker.maskIP("138.2.45.142"), "138.2.***.***")
        XCTAssertEqual(PrivacyMasker.maskEmail("oracle_prod_jp@example.com"), "orac***@example.com")
        XCTAssertEqual(PrivacyMasker.maskName("主账号-东京01"), "主***1")

        let sampleHTML = """
        <script>window.RSA_PUBLIC_KEY = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8A";</script>
        """
        XCTAssertEqual(RSAHelper.extractPublicKey(from: sampleHTML), "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8A")
    }

    // MARK: - 4. 网络层契约测试（MockURLProtocol）

    @MainActor
    func testAPIClientLoginAndErrorContracts() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let mockSession = URLSession(configuration: config)
        let client = APIClient(session: mockSession)

        // 1) 验证登录表单序列化与成功响应
        MockURLProtocol.handler = { req in
            XCTAssertEqual(req.url?.path, "/perform_login")
            XCTAssertEqual(req.value(forHTTPHeaderField: "X-Requested-With"), "XMLHttpRequest")
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(#"{"success":true,"redirectUrl":"/app"}"#.utf8))
        }
        let loginRes = try await client.performLogin(baseURL: "https://oci.example.com", username: "admin", password: "enc", mfaCode: "123456")
        XCTAssertEqual(loginRes.success, true)

        // 2) 验证 401 自动映射为 APIError.unauthorized
        MockURLProtocol.handler = { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (resp, Data())
        }
        do {
            _ = try await client.getJSON("https://oci.example.com", path: "/oci/list/json")
            XCTFail("Expected unauthorized error")
        } catch let error as APIError {
            XCTAssertEqual(error, .unauthorized)
        }

        // 3) 验证二步验证配置并行拉取
        MockURLProtocol.handler = { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            let body = req.url?.path == "/api/config/mfa-enabled" ? "true" : "false"
            return (resp, Data(body.utf8))
        }
        let factors = await client.fetchLoginFactorConfig(baseURL: "https://oci.example.com")
        XCTAssertTrue(factors.mfaEnabled)
        XCTAssertFalse(factors.messageEnabled)
        XCTAssertTrue(factors.requiresSecondFactor)
    }

    // MARK: - 5. 全量 20 屏路由与演示交互测试

    @MainActor
    func testAllTwentyScreenLaunchRoutes() async {
        let suiteName = "com.nodewebzsz.ocipool.route.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let appearance = AppearanceStore(defaults: defaults)
        let session = AppSession(defaults: defaults)

        for idx in 1...20 {
            let code = String(format: "%02d", idx)
            session.applyLaunchArguments(["--demo", "--style=classic", "--mode=dark", "--screen=\(code)"], appearance: appearance)
            XCTAssertTrue(session.isDemoMode)
            XCTAssertEqual(appearance.design, .classic)
            if idx == 1 {
                XCTAssertEqual(session.authStage, .login)
            } else if idx == 2 {
                if case .twoFactor = session.authStage { } else { XCTFail("Screen 02 should route to twoFactor") }
            } else {
                XCTAssertEqual(session.authStage, .authenticated)
            }
        }

        // 验证演示模式下实例启停与新增抢机任务状态更新
        let firstInst = session.instances[0]
        let initialRunning = firstInst.isRunning
        await session.toggleInstancePower(firstInst)
        XCTAssertEqual(session.instances[0].isRunning, !initialRunning)

        let beforeCount = session.bootTasks.count
        await session.submitNewBootTask(
            tenant: session.tenants[0],
            region: "ap-tokyo-1",
            ad: "AD-1",
            shape: .a1Flex,
            ocpu: 4,
            memoryGB: 24,
            bootVolumeGB: 100,
            loopSeconds: 45,
            dayGap: "1-8"
        )
        XCTAssertEqual(session.bootTasks.count, beforeCount + 1)
    }

    @MainActor
    func testEmptyStateCopyIsLocalizedInEnglish() {
        AppI18n.shared.setLocale(.enUS, defaults: nil)
        defer { AppI18n.shared.setLocale(.zhCN, defaults: nil) }

        let emptyStateCopy = [
            "未找到匹配的租户", "请尝试调整健康状态筛选标签或清空搜索关键词。", "重置筛选条件",
            "未找到匹配的实例", "请尝试调整父租户、子区域、状态筛选或清空搜索关键词。",
            "暂无抢机任务", "查看全部任务", "当前共有 6 组预开任务，可切换至「全部」查看。",
            "当前账号暂无可新增订阅的商用区域（或免费账号受限）", "未找到匹配「singapore」的可订阅区域",
            "暂无近期开机或任务捕获动态，发起抢机后将实时显示在这里。", "正在同步远端总览…",
            "暂无服务配额数据", "近 7 日暂无审计日志", "尚未配置代理出口节点", "暂无运维备忘录"
        ]
        for text in emptyStateCopy {
            XCTAssertFalse(AppI18n.containsCJK(L(text)), "Missing empty-state translation for \(text)")
        }
        XCTAssertEqual(L("重置筛选条件"), "Reset Filters")
        XCTAssertEqual(L("未找到匹配的租户"), "No matching tenants")
    }

    // MARK: - 6. 三态加载状态机与冷启动免登恢复预判测试

    @MainActor
    func testLoadingStateMachineTransitions() {
        let suiteName = "com.nodewebzsz.ocipool.loading.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = RemoteServerStore(defaults: defaults)
        let session = AppSession(serverStore: store, defaults: defaults, launchArguments: [])

        // 默认真实模式且尚未完成首次拉取时，所有数据域均为首屏加载态，非保鲜刷新态
        XCTAssertTrue(session.isInitialLoading(.core))
        XCTAssertTrue(session.isInitialLoading(.proxyRegions))
        XCTAssertFalse(session.isDomainRefreshing(.core))

        // 标记首次加载完成后，再次进入 loading 应判为保鲜刷新态而非首屏加载态
        session.loadedDomains.insert(.core)
        session.loadingDomains.insert(.core)
        XCTAssertFalse(session.isInitialLoading(.core))
        XCTAssertTrue(session.isDomainRefreshing(.core))

        // 进入演示模式后，全部数据域均不应显示首屏骨架态
        session.enterDemoMode()
        for domain in AppDataDomain.allCases {
            XCTAssertFalse(session.isInitialLoading(domain), "Demo mode should not initial-load \(domain)")
            XCTAssertFalse(session.isDomainRefreshing(domain), "Demo mode should not refresh \(domain)")
        }

        // 重置回真实空态后重新进入首屏待加载态
        session.isDemoMode = false
        session.resetToEmptyRealState()
        XCTAssertTrue(session.isInitialLoading(.core))
        XCTAssertTrue(session.loadedDomains.isEmpty)
        XCTAssertTrue(session.loadingDomains.isEmpty)
    }

    @MainActor
    private func verifyRestoreFailure(unauthorized: Bool) async {
        let suite = "restore-failure-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let url = "https://\(suite).example.com"
        let store = RemoteServerStore(defaults: defaults)
        store.activeServerURL = url
        store.saveRememberedSession(.init(token: "test-only", username: "admin", expiresAt: Date().addingTimeInterval(3600), savedAt: Date()), for: url)
        defer {
            store.removeRememberedSession(for: url)
            defaults.removePersistentDomain(forName: suite)
            MockURLProtocol.handler = nil
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        MockURLProtocol.handler = { request in
            if !unauthorized { throw URLError(.notConnectedToInternet) }
            return (HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
        }
        let session = AppSession(apiClient: APIClient(session: URLSession(configuration: config)), serverStore: store, defaults: defaults, launchArguments: [])
        XCTAssertTrue(session.isRestoringSession)
        await session.bootstrapIfNeeded()
        XCTAssertFalse(session.isRestoringSession)
        XCTAssertEqual(session.authStage, .login)
        XCTAssertEqual(store.loadRememberedSession(for: url) == nil, unauthorized)
        if !unauthorized { XCTAssertFalse(session.endpointReachable) }
    }

    @MainActor
    func testRestoreOfflinePreservesRememberedSession() async {
        await verifyRestoreFailure(unauthorized: false)
    }

    @MainActor
    func testRestoreUnauthorizedClearsRememberedSession() async {
        await verifyRestoreFailure(unauthorized: true)
    }

    @MainActor
    func testCancelledRestoreIgnoresLateSuccess() async {
        let suite = "restore-cancel-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let store = RemoteServerStore(defaults: defaults)
        let url = "https://\(suite).example.com"
        store.activeServerURL = url
        store.saveRememberedSession(.init(token: "test-only", username: "admin", expiresAt: Date().addingTimeInterval(3600), savedAt: Date()), for: url)
        defer {
            store.removeRememberedSession(for: url)
            defaults.removePersistentDomain(forName: suite)
            MockURLProtocol.handler = nil
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        MockURLProtocol.handler = { request in
            Thread.sleep(forTimeInterval: 0.35)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, Data("{\"success\":true,\"data\":{}}".utf8))
        }
        let session = AppSession(apiClient: APIClient(session: URLSession(configuration: config)), serverStore: store, defaults: defaults, launchArguments: [])
        let restore = Task { await session.bootstrapIfNeeded() }
        try? await Task.sleep(nanoseconds: 80_000_000)
        session.cancelSessionRestore()
        await restore.value
        XCTAssertFalse(session.isRestoringSession)
        XCTAssertEqual(session.authStage, .login)
        XCTAssertNil(store.loadRememberedSession(for: url))
    }

    @MainActor
    func testCoreRefreshCannotFillDataAfterSessionResetOrServerSwitch() async {
        let suite = "refresh-isolation-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite); MockURLProtocol.handler = nil }
        let store = RemoteServerStore(defaults: defaults)
        store.activeServerURL = "https://old-session.example.com"
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        MockURLProtocol.handler = { request in
            Thread.sleep(forTimeInterval: 0.2)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, Data("{\"success\":true,\"data\":{\"totalApiCalls\":999}}".utf8))
        }
        let session = AppSession(apiClient: APIClient(session: URLSession(configuration: config)), serverStore: store, defaults: defaults, launchArguments: [])
        for switchServer in [false, true] {
            let refresh = Task { await session.refreshAll() }
            try? await Task.sleep(nanoseconds: 60_000_000)
            if switchServer { session.selectRemoteServer("https://new-session.example.com") }
            session.resetToEmptyRealState()
            await refresh.value
            XCTAssertEqual(session.dashboardStats.totalApiCalls, 0)
            XCTAssertTrue(session.loadedDomains.isEmpty)
            XCTAssertFalse(session.endpointReachable)
        }
    }

    @MainActor
    func testColdStartSessionRestorePrecondition() {
        let suiteName = "com.nodewebzsz.ocipool.restore.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let testURL = "https://restore-test-\(UUID().uuidString.prefix(8)).example.com"
        let store = RemoteServerStore(defaults: defaults)
        store.activeServerURL = testURL
        store.saveRememberedSession(
            RememberedSessionRecord(
                token: "test-satoken-value",
                username: "admin",
                expiresAt: Date().addingTimeInterval(3600),
                savedAt: Date()
            ),
            for: testURL
        )
        defer { store.removeRememberedSession(for: testURL) }

        // 正常冷启动：检测到有效免登会话，第 0 帧即预置 isRestoringSession = true 并回填记住的用户名
        let normalSession = AppSession(serverStore: store, defaults: defaults, launchArguments: [])
        XCTAssertTrue(normalSession.isRestoringSession)
        XCTAssertEqual(normalSession.username, "admin")

        // 验证脱敏展示与主动取消逃生入口
        XCTAssertEqual(AppSession.maskedUsername("admin"), "a***n")
        XCTAssertEqual(AppSession.maskedUsername("ab"), "a***")
        XCTAssertEqual(AppSession.maskedUsername(" "), "a***n")

        normalSession.cancelSessionRestore()
        XCTAssertFalse(normalSession.isRestoringSession)
        XCTAssertEqual(normalSession.authStage, .login)
        XCTAssertNil(store.loadRememberedSession(for: testURL))

        // 重新写入免登记录，验证带有 --demo 或 --screen=01 自动化验收启动参数时跳过恢复过渡态
        store.saveRememberedSession(
            RememberedSessionRecord(
                token: "test-satoken-value",
                username: "admin",
                expiresAt: Date().addingTimeInterval(3600),
                savedAt: Date()
            ),
            for: testURL
        )

        let demoLaunchSession = AppSession(serverStore: store, defaults: defaults, launchArguments: ["--demo"])
        XCTAssertFalse(demoLaunchSession.isRestoringSession)

        let screenLaunchSession = AppSession(serverStore: store, defaults: defaults, launchArguments: ["--screen=01"])
        XCTAssertFalse(screenLaunchSession.isRestoringSession)
    }

    @MainActor
    func testTenantDualNameParsingAndPrivacyMaskPersistence() {
        // 1) 同时包含自定义备注别名 defName 与真实租户名 tenancyName，且无 emailAddress（仅含 userName）
        let json = """
        {
          "content": [
            {
              "id": 101,
              "defName": "sg-singapore1-upgrade",
              "tenancyName": "zszcloud01",
              "userName": "SIN_9a8b7c",
              "emailAddress": "",
              "regionEn": "ap-singapore-1",
              "isActive": true
            },
            {
              "id": 102,
              "defName": "jpcloud02",
              "tenancyName": "jpcloud02",
              "userName": "NRT_123456",
              "emailAddress": "",
              "regionEn": "ap-tokyo-1",
              "isActive": true
            }
          ]
        }
        """
        let parsed = TenantsBackendService.parseTenantList(Data(json.utf8))
        XCTAssertEqual(parsed.count, 2)

        // 租户 101：有独立自定义别名 -> 第一行固定显示自定义别名，第二行显示真实租户名（随隐私开关脱敏/展开）
        let t1 = parsed[0]
        XCTAssertEqual(t1.tenancyName, "zszcloud01")
        XCTAssertEqual(t1.customAlias, "sg-singapore1-upgrade")
        XCTAssertEqual(t1.email, "")
        XCTAssertEqual(t1.primaryDisplayTitle(isMasked: true), "sg-singapore1-upgrade")
        XCTAssertEqual(t1.primaryDisplayTitle(isMasked: false), "sg-singapore1-upgrade")
        XCTAssertEqual(t1.secondaryIdentityText(isMasked: true), "z***1")
        XCTAssertEqual(t1.secondaryIdentityText(isMasked: false), "zszcloud01")

        // 租户 102：未设置独立自定义别名（defName == tenancyName）-> 第一行随隐私开关切换，第二行无真实邮箱不重复展示、不出现 "***"
        let t2 = parsed[1]
        XCTAssertEqual(t2.tenancyName, "jpcloud02")
        XCTAssertEqual(t2.distinctCustomAlias, "")
        XCTAssertEqual(t2.primaryDisplayTitle(isMasked: true), "j***2")
        XCTAssertEqual(t2.primaryDisplayTitle(isMasked: false), "jpcloud02")
        XCTAssertNil(t2.secondaryIdentityText(isMasked: true))
        XCTAssertNil(t2.secondaryIdentityText(isMasked: false))

        // 2) 短名称脱敏保留首字符辨识度，非邮箱传入 maskEmail 回退为名称脱敏而非死板 "***"
        XCTAssertEqual(PrivacyMasker.maskName("ab"), "a***")
        XCTAssertEqual(PrivacyMasker.maskEmail("SIN_9a8b7c"), "S***c")

        // 3) AppSession 隐私开关默认值（true）与切换后 UserDefaults 持久化验证
        let suiteName = "ocipool.privacy.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = RemoteServerStore(defaults: defaults)

        let session1 = AppSession(serverStore: store, defaults: defaults, launchArguments: [])
        XCTAssertTrue(session1.isMasked)

        session1.togglePrivacyMask()
        XCTAssertFalse(session1.isMasked)

        let session2 = AppSession(serverStore: store, defaults: defaults, launchArguments: [])
        XCTAssertFalse(session2.isMasked)
    }
}
