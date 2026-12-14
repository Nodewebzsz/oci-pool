import XCTest
import Security
@testable import OciPoolIOS

/// 隔离式网络 Mock，用于验证 iOS 客户端与真实 oci-server 控制器的精确协议契约
nonisolated final class ContractURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (resp, data) = try handler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class BackendContractTests: XCTestCase {
    @MainActor
    private func makeMockClient() -> APIClient {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [ContractURLProtocol.self]
        return APIClient(session: URLSession(configuration: cfg), cookieStorage: HTTPCookieStorage())
    }

    private func jsonResponse(_ url: URL, status: Int = 200, json: String) -> (HTTPURLResponse, Data) {
        let resp = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (resp, Data(json.utf8))
    }

    @MainActor
    func testClientDisplayVersionMatchesInstalledBundle() {
        let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        XCTAssertNotNil(installed)
        XCTAssertEqual(AppVersion.current, "v" + (installed ?? ""))
        XCTAssertEqual(AppVersion.display(" v-2.3.45 "), "v2.3.45")
        XCTAssertEqual(AppVersion.display(nil), "未知版本")
    }

    @MainActor
    func testAvailableRegionsDistinguishesEmptyListFromInvalidResponse() async throws {
        let client = makeMockClient()
        let service = TenantGovernanceBackendService(baseURL: "https://regions-test.invalid", client: client)
        defer { ContractURLProtocol.handler = nil }

        ContractURLProtocol.handler = { request in self.jsonResponse(request.url!, json: "[]") }
        let emptyRegions = try await service.fetchUnsubscribedRegions(tenantId: 7)
        XCTAssertTrue(emptyRegions.isEmpty)

        for response in [#"{"success":false}"#, #"[{"key":"SIN"}]"#] {
            ContractURLProtocol.handler = { request in self.jsonResponse(request.url!, json: response) }
            do {
                _ = try await service.fetchUnsubscribedRegions(tenantId: 7)
                XCTFail("An invalid region response must not be treated as an empty result")
            } catch {
                XCTAssertTrue(error is APIError)
            }
        }
    }

    @MainActor
    func testMissingServerVersionDoesNotUseClientVersion() async throws {
        let client = makeMockClient()
        ContractURLProtocol.handler = { req in
            self.jsonResponse(req.url!, json: "{}")
        }
        let service = ApiTokenSysLogsBackendService(baseURL: "https://version-test.invalid", client: client)
        let version = try await service.checkServerVersion()
        XCTAssertEqual(version.currentVersion, "")
        XCTAssertEqual(version.latestVersion, "")
    }

    /// Spring 表单解码会先把字面量 + 转为空格，捕获最终请求而非仅检查编码辅助函数。
    @MainActor
    func testBootSaveFormPreservesPasswordAndUnicodeFields() async throws {
        let client = makeMockClient()
        let fields = [
            "tenantId": "1",
            "rootPassword": "Aa+Bb/Cc== &中文%",
            "remark": "租户 +/=&% 🚀",
            "meta+key": "空 格"
        ]
        var capturedBody: String?
        ContractURLProtocol.handler = { req in
            XCTAssertEqual(req.httpMethod, "POST")
            XCTAssertEqual(req.url?.path, "/tenants/boot/save")
            XCTAssertTrue(req.value(forHTTPHeaderField: "Content-Type")?.contains("application/x-www-form-urlencoded") == true)
            var data = req.httpBody ?? Data()
            if let stream = req.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count <= 0 { break }
                    data.append(buffer, count: count)
                }
            }
            capturedBody = String(data: data, encoding: .utf8)
            return self.jsonResponse(req.url!, json: #"{"success":true,"message":"已创建"}"#)
        }
        defer { ContractURLProtocol.handler = nil }

        let service = BootBackendService(baseURL: "https://remote.oci-pool.test", client: client)
        _ = try await service.saveBootInstance(fields: fields)

        let body = try XCTUnwrap(capturedBody)
        XCTAssertTrue(body.contains("rootPassword=Aa%2BBb/Cc%3D%3D%20%26"), body)
        var decoded: [String: String] = [:]
        for pair in body.split(separator: "&", omittingEmptySubsequences: false) {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            XCTAssertEqual(parts.count, 2)
            guard parts.count == 2 else { continue }
            let key = String(parts[0]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding
            let value = String(parts[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding
            decoded[try XCTUnwrap(key)] = try XCTUnwrap(value)
        }
        XCTAssertEqual(decoded, fields)
    }

    @MainActor
    func testQuickBootDefaultPasswordUsesStrongGenerator() async throws {
        let client = makeMockClient()
        var password: String?
        ContractURLProtocol.handler = { req in
            if req.url?.path == "/tenants/boot/save" {
                var data = req.httpBody ?? Data()
                if let stream = req.httpBodyStream {
                    stream.open()
                    defer { stream.close() }
                    var buffer = [UInt8](repeating: 0, count: 4096)
                    while stream.hasBytesAvailable {
                        let count = stream.read(&buffer, maxLength: buffer.count)
                        if count <= 0 { break }
                        data.append(buffer, count: count)
                    }
                }
                var components = URLComponents()
                components.percentEncodedQuery = String(data: data, encoding: .utf8)
                for item in components.queryItems ?? [] where item.name == "rootPassword" {
                    password = item.value
                }
            }
            return self.jsonResponse(req.url!, json: #"{"success":true,"data":[]}"#)
        }
        defer { ContractURLProtocol.handler = nil }
        let session = AppSession(apiClient: client)
        let created = await session.submitNewBootTask(
            tenant: DemoDataCatalog.tenants[0], region: "ap-singapore-1", ad: "自动轮询",
            shape: .a1Flex, ocpu: 4, memoryGB: 24, bootVolumeGB: 50,
            loopSeconds: 45, dayGap: "", rootPassword: ""
        )
        XCTAssertTrue(created)
        let generated = try XCTUnwrap(password)
        XCTAssertEqual(generated.count, 16)
        XCTAssertTrue(generated.contains(where: { $0.isUppercase }))
        XCTAssertTrue(generated.contains(where: { $0.isLowercase }))
        XCTAssertTrue(generated.contains(where: { $0.isNumber }))
        XCTAssertTrue(generated.contains(where: { "!@#$%^&*-_+".contains($0) }))
    }

    @MainActor
    func testQuickDdStreamKeepsPasswordInPostBodyAndParsesEvents() async throws {
        defer {
            ContractURLProtocol.handler = nil
        }
        let closed = expectation(description: "SSE completed")
        let payload = ["instanceId": "77", "osType": "debian", "osVersion": "12", "ddPassword": "Aa+Bb/&中文"]
        var events: [String] = []
        ContractURLProtocol.handler = { req in
            XCTAssertEqual(req.httpMethod, "POST")
            XCTAssertNil(req.url?.query)
            XCTAssertEqual(req.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertEqual(self.requestBodyJSON(req) as? [String: String], payload)
            let response = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (response, Data("event: log\ndata: installing\n\nevent: success\ndata: finished\n\n".utf8))
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ContractURLProtocol.self]
        let stream = OciSSEClient(session: URLSession(configuration: config))
        stream.start(baseURL: "https://stream.oci-pool.test", path: "/oci/instance/quickDD", body: payload,
                     onOpen: {}, onEvent: { event, data in events.append("\(event):\(data)") },
                     onClose: { error in
                         XCTAssertNil(error)
                         closed.fulfill()
                     })
        await fulfillment(of: [closed], timeout: 5)
        stream.stop()
        XCTAssertEqual(events, ["log:installing", "success:finished"])
    }

    @MainActor
    func testRememberedSessionsPersistOutsidePreferencesAndRemainServerIsolated() throws {
        let suite = "oci-keychain-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let firstURL = "https://\(UUID().uuidString).example.test"
        let secondURL = "https://\(UUID().uuidString).example.test"
        let store = RemoteServerStore(defaults: defaults)
        defer {
            store.removeRememberedSession(for: firstURL)
            store.removeRememberedSession(for: secondURL)
        }
        let first = RememberedSessionRecord(token: "first-secret", username: "one", expiresAt: Date().addingTimeInterval(3600), savedAt: Date())
        let second = RememberedSessionRecord(token: "second-secret", username: "two", expiresAt: Date().addingTimeInterval(3600), savedAt: Date())
        store.saveRememberedSession(first, for: firstURL)
        store.saveRememberedSession(second, for: secondURL)
        XCTAssertNil(defaults.object(forKey: "oci_remembered_sessions_v1"))
        var attributes: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "com.nodewebzsz.ocipool.ios.remembered-sessions",
            kSecAttrAccount: firstURL,
            kSecReturnAttributes: true
        ] as CFDictionary, &attributes)
        XCTAssertEqual(status, errSecSuccess)
        XCTAssertEqual((attributes as? [String: Any])?[kSecAttrAccessible as String] as? String,
                       kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        let reopened = RemoteServerStore(defaults: defaults)
        XCTAssertEqual(reopened.loadRememberedSession(for: firstURL), first)
        XCTAssertEqual(reopened.loadRememberedSession(for: secondURL), second)
        reopened.removeRememberedSession(for: firstURL)
        XCTAssertNil(store.loadRememberedSession(for: firstURL))
        XCTAssertEqual(store.loadRememberedSession(for: secondURL), second)
    }

    @MainActor
    func testRememberedSessionsMigrateLegacyPreferencesWithoutLosingToken() throws {
        let suite = "oci-keychain-migration-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = "https://\(UUID().uuidString).example.test"
        let record = RememberedSessionRecord(token: "legacy-secret", username: "admin", expiresAt: Date().addingTimeInterval(3600), savedAt: Date())
        defaults.set(try JSONEncoder().encode([url: record]), forKey: "oci_remembered_sessions_v1")
        let store = RemoteServerStore(defaults: defaults)
        defer { store.removeRememberedSession(for: url) }
        XCTAssertEqual(store.loadRememberedSession(for: url), record)
        XCTAssertNil(defaults.object(forKey: "oci_remembered_sessions_v1"))
        XCTAssertEqual(RemoteServerStore(defaults: defaults).loadRememberedSession(for: url), record)
    }

    // MARK: - 1. 远程地址规范化、30天免登记录与 WebSocket URL 构造

    @MainActor
    func testRemoteServerURLNormalizationAndWebSocketMapping() throws {
        XCTAssertEqual(RemoteServerStore.normalizeURL("  oci.example.com/  "), "https://oci.example.com")
        XCTAssertEqual(RemoteServerStore.normalizeURL("127.0.0.1:19857/"), "http://127.0.0.1:19857")
        XCTAssertEqual(RemoteServerStore.normalizeURL("192.168.1.50:19856"), "http://192.168.1.50:19856")
        XCTAssertEqual(RemoteServerStore.normalizeURL("https://pool.my.org///"), "https://pool.my.org")

        let wss = try OciWebSocketURL.make(baseHTTP: "https://pool.my.org", path: "/ws/ssh")
        XCTAssertEqual(wss.absoluteString, "wss://pool.my.org/ws/ssh")
        let ws = try OciWebSocketURL.make(baseHTTP: "http://127.0.0.1:19857", path: "/ws/aiChat")
        XCTAssertEqual(ws.absoluteString, "ws://127.0.0.1:19857/ws/aiChat")
    }

    // MARK: - 2. 概览接口 APIEnvelope 拆壳（修复原解码全 0 Bug）

    @MainActor
    func testDashboardEnvelopeUnwrapping() async throws {
        let client = makeMockClient()
        ContractURLProtocol.handler = { req in
            let url = req.url!
            switch url.path {
            case "/boot/dashboard-stats":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"totalApiCalls":14,"totalBootInstances":18,"totalAttempts":24890,"successfulAttempts":127,"successRate":98,"failCounts":612}}
                """)
            case "/boot/stats":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"cpuUsage":18.5,"cpuPhysicalCount":4,"cpuModel":"Ampere A1","memoryUsage":42.7,"totalMemory":8192,"usedMemory":3500,"diskUsage":35.5,"diskTotal":85899345920,"diskUsed":30494267801,"uploadSpeed":1024,"downloadSpeed":4096,"systemUptime":86400,"timestamp":"2026-12-01 10:00:00"}}
                """)
            case "/boot/tenant-portrait":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"totalMainTenants":12,"inactiveCount":2,"upgradedCount":5,"freeCount":7,"corporateCount":3,"personalCount":9,"overHalfYearCount":10,"overOneYearCount":6,"multiRegionCount":8}}
                """)
            default:
                return self.jsonResponse(url, status: 404, json: "{}")
            }
        }

        let svc = DashboardBackendService(baseURL: "https://remote.oci-pool.test", client: client)
        let stats = try await svc.fetchDashboardStats()
        let metrics = try await svc.fetchSystemMetrics()
        let portrait = try await svc.fetchTenantPortrait()

        XCTAssertEqual(stats.totalApiCalls, 14)
        XCTAssertEqual(stats.totalBootInstances, 18)
        XCTAssertEqual(stats.successRate, 98)
        XCTAssertEqual(metrics.cpuUsage, 18.5, accuracy: 0.01)
        XCTAssertEqual(metrics.cpuPhysicalCount, 4)
        XCTAssertEqual(portrait.activeCount, 12)
        XCTAssertEqual(portrait.invalidCount, 2)
        XCTAssertEqual(portrait.upgradedCount, 5)
        XCTAssertEqual(portrait.oldHalfYearCount, 10)
        XCTAssertEqual(portrait.oldOneYearCount, 6)
        XCTAssertEqual(InstanceItem.flag(for: "新加坡"), "🇸🇬")
        XCTAssertEqual(InstanceItem.flag(for: "圣何塞"), "🇺🇸")
        XCTAssertEqual(InstanceItem.flag(for: "春川"), "🇰🇷")
    }

    // MARK: - 3. 换 IP 契约（GET /oci/changeIp?tenantId=<Long>）

    @MainActor
    func testChangeIPUsesGetAndTenantIdQueryParam() async throws {
        let client = makeMockClient()
        var capturedMethod: String?
        var capturedQuery: String?

        ContractURLProtocol.handler = { req in
            capturedMethod = req.httpMethod
            capturedQuery = req.url?.query
            return self.jsonResponse(req.url!, json: #"{"success":true,"message":"IP 已切换至 138.2.99.10"}"#)
        }

        let svc = InstancesBackendService(baseURL: "https://remote.oci-pool.test", client: client)
        let msg = try await svc.changeIp(localId: "10086")
        XCTAssertEqual(capturedMethod, "GET")
        XCTAssertEqual(capturedQuery, "tenantId=10086")
        XCTAssertTrue(msg.contains("138.2.99.10"))
    }

    // MARK: - 4. 抢机启停/手动/建机契约（GET ?bootId= 与 POST Form /tenants/boot/save）

    @MainActor
    func testBootStartStopManualAndSaveContracts() async throws {
        let client = makeMockClient()
        var recorded: [(method: String, path: String, query: String?, contentType: String?)] = []

        ContractURLProtocol.handler = { req in
            recorded.append((
                req.httpMethod ?? "",
                req.url?.path ?? "",
                req.url?.query,
                req.value(forHTTPHeaderField: "Content-Type")
            ))
            return self.jsonResponse(req.url!, json: #"{"success":true,"message":"OK"}"#)
        }

        let svc = BootBackendService(baseURL: "https://remote.oci-pool.test", client: client)
        _ = try await svc.startBoot(bootId: 77)
        _ = try await svc.stopBoot(bootId: 77)
        _ = try await svc.manualBoot(bootId: 77)
        _ = try await svc.saveBootInstance(fields: [
            "tenantId": "1",
            "ocpu": "4",
            "memory": "24",
            "disk": "100",
            "architecture": "ARM",
            "loopTime": "45",
            "instanceCount": "1",
            "rootPassword": "Password#123",
            "imageId": "ocid1.image.test",
            "operatingSystem": "Canonical Ubuntu",
            "operatingSystemVersion": "24.04",
            "dayGap": "",
            "notifyFlag": "NO",
            "cloudType": "1"
        ])

        XCTAssertEqual(recorded.count, 4)
        XCTAssertEqual(recorded[0].method, "GET")
        XCTAssertEqual(recorded[0].path, "/boot/startBoot")
        XCTAssertEqual(recorded[0].query, "bootId=77")
        XCTAssertEqual(recorded[1].method, "GET")
        XCTAssertEqual(recorded[1].path, "/boot/stopBoot")
        XCTAssertEqual(recorded[1].query, "bootId=77")
        XCTAssertEqual(recorded[2].method, "GET")
        XCTAssertEqual(recorded[2].path, "/boot/manualBoot")
        XCTAssertEqual(recorded[2].query, "bootId=77")
        XCTAssertEqual(recorded[3].method, "POST")
        XCTAssertEqual(recorded[3].path, "/tenants/boot/save")
        XCTAssertTrue(recorded[3].contentType?.contains("application/x-www-form-urlencoded") == true)
    }

    // MARK: - 5. 真实模式与演示模式严格数据隔离（真实模式不混入演示假数据）

    @MainActor
    func testRealModeDoesNotLeakDemoCatalogData() async {
        let client = makeMockClient()
        ContractURLProtocol.handler = { req in
            let url = req.url!
            switch url.path {
            case "/boot/dashboard-stats":
                return self.jsonResponse(url, json: #"{"success":true,"data":{"totalApiCalls":1,"totalBootInstances":0,"totalAttempts":0,"successfulAttempts":0,"successRate":0,"failCounts":0}}"#)
            case "/boot/stats":
                return self.jsonResponse(url, json: #"{"success":true,"data":{"cpuUsage":5.0,"cpuPhysicalCount":2,"cpuModel":"TestCPU","memoryUsage":20.0,"totalMemory":4096,"usedMemory":800,"diskUsage":10.0,"diskTotal":10737418240,"diskUsed":1073741824,"uploadSpeed":10,"downloadSpeed":20,"systemUptime":3600}}"#)
            case "/boot/tenant-portrait":
                return self.jsonResponse(url, json: #"{"success":true,"data":{"activeCount":1,"invalidCount":0,"upgradedCount":0,"freeCount":1,"corporateCount":0,"personalCount":1,"oldHalfYearCount":0,"oldOneYearCount":0,"multiRegionCount":0}}"#)
            case "/system/openLogs/json":
                return self.jsonResponse(url, json: #"{"lines":["[INFO] 10:00:00 boot engine ready"]}"#)
            case "/oci/list/json":
                return self.jsonResponse(url, json: #"{"content":[]}"#)
            case "/boot/fullBootList/json":
                return self.jsonResponse(url, json: #"{"content":[]}"#)
            case "/tenants/list/json":
                return self.jsonResponse(url, json: #"{"content":[{"id":99,"defName":"真实测试租户","regionEn":"ap-singapore-1","isActive":true}]}"#)
            default:
                return self.jsonResponse(url, json: "{}")
            }
        }

        let suiteName = "oci-pool-contract-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let store = RemoteServerStore(defaults: defaults)
        store.activeServerURL = "https://real-backend.test"

        let session = AppSession(apiClient: client, serverStore: store, defaults: defaults)
        // 验证初始真实态为空（不预填 DemoDataCatalog）
        XCTAssertTrue(session.instances.isEmpty)
        XCTAssertTrue(session.tenants.isEmpty)

        await session.refreshAll()
        XCTAssertEqual(session.dashboardStats.totalApiCalls, 1)
        XCTAssertTrue(session.instances.isEmpty)
        XCTAssertEqual(session.tenants.count, 1)
        XCTAssertEqual(session.tenants.first?.name, "真实测试租户")
        XCTAssertEqual(session.openLogs.count, 1)
    }

    // MARK: - 6. 二级工具页真实服务契约解析（代理 / 区域 / 通知 / API Token）

    @MainActor
    func testSecondaryToolsRealResponseParsing() async throws {
        let client = makeMockClient()
        ContractURLProtocol.handler = { req in
            let url = req.url!
            switch url.path {
            case "/vpnProxy/pageList":
                return self.jsonResponse(url, json: #"{"success":true,"data":{"content":[{"id":5,"name":"JP-SOCKS5","proxyType":"SOCKS5","host":"10.0.0.8","port":1080,"latencyMs":25,"enabled":true,"forceProxy":true}]}}"#)
            case "/resource/arm-data":
                return self.jsonResponse(url, json: #"{"success":true,"data":{"armRecords":[{"regionCode":"ap-tokyo-1","isOpen":true,"openCount":3,"latencyMs":31}],"regionMap":{"ap-tokyo-1":"日本东京"}}}"#)
            case "/api/system/notifyConfigs":
                return self.jsonResponse(url, json: #"{"success":true,"data":{"telegram":{"enabled":true},"bark":{"enabled":false},"dingTalk":{"enabled":true},"feishu":{"enabled":false}}}"#)
            case "/api/system/apiTokenConfigs":
                return self.jsonResponse(url, json: #"{"success":true,"data":{"enabled":true,"remark":"Prod Token","maskedToken":"oci_pat_****9999"}}"#)
            default:
                return self.jsonResponse(url, json: "{}")
            }
        }

        let proxySvc = ProxyRegionsBackendService(baseURL: "https://remote.oci-pool.test", client: client)
        let proxies = try await proxySvc.fetchProxies()
        let regions = try await proxySvc.fetchRegionHealths()
        XCTAssertEqual(proxies.first?.endpoint, "10.0.0.8:1080")
        XCTAssertEqual(proxies.first?.modeLabel, "强制代理")
        XCTAssertEqual(regions.first?.name, "日本东京")
        XCTAssertEqual(regions.first?.hasStockToday, true)

        let notifySvc = NotifySecurityBackendService(baseURL: "https://remote.oci-pool.test", client: client)
        let channels = try await notifySvc.fetchNotifyChannels()
        XCTAssertEqual(channels.filter(\.enabled).count, 2)

        let tokenSvc = ApiTokenSysLogsBackendService(baseURL: "https://remote.oci-pool.test", client: client)
        let tokens = try await tokenSvc.fetchApiTokens()
        XCTAssertEqual(tokens.first?.maskedToken, "oci_pat_****9999")
    }

    // MARK: - 7. 忘记密码三步完整链路（/api/send-reset-code -> /api/verify-reset-code -> /api/reset-password）

    @MainActor
    func testPasswordResetThreeStepContract() async throws {
        let client = makeMockClient()
        var paths: [String] = []
        ContractURLProtocol.handler = { req in
            let url = req.url!
            paths.append(url.path)
            switch url.path {
            case "/api/send-reset-code":
                return self.jsonResponse(url, json: #"{"success":true,"message":"验证码已发送到您的通知终端"}"#)
            case "/api/verify-reset-code":
                return self.jsonResponse(url, json: #"{"success":true,"data":{"resetToken":"tok_abc123","expiresIn":600}}"#)
            case "/api/reset-password":
                return self.jsonResponse(url, json: #"{"success":true,"message":"密码重置成功，新密码已发送到您的通知终端"}"#)
            default:
                return self.jsonResponse(url, status: 404, json: "{}")
            }
        }

        let sendMsg = try await client.sendResetCode(baseURL: "https://remote.oci-pool.test", username: "admin")
        let token = try await client.verifyResetCode(baseURL: "https://remote.oci-pool.test", username: "admin", code: "123456")
        let resetMsg = try await client.resetPassword(baseURL: "https://remote.oci-pool.test", username: "admin", resetToken: token)

        XCTAssertEqual(paths, ["/api/send-reset-code", "/api/verify-reset-code", "/api/reset-password"])
        XCTAssertTrue(sendMsg.contains("验证码"))
        XCTAssertEqual(token, "tok_abc123")
        XCTAssertTrue(resetMsg.contains("密码重置成功"))
    }

    // MARK: - 8. Mac 同款 OCI Config 一键粘贴解析器测试

    @MainActor
    func testOciConfigParserExtractsFieldsAndPemBlock() {
        let sample = """
        [DEFAULT]
        user=ocid1.user.oc1..aaaauser1234
        fingerprint=aa:bb:cc:dd:ee:ff
        tenancy=ocid1.tenancy.oc1..aaaaten9876
        region=ap-singapore-1
        key_file=~/.oci/key.pem
        -----BEGIN PRIVATE KEY-----
        MIIEvQIBADANBgkqhkiG9w0BAQEFAASC
        -----END PRIVATE KEY-----
        """
        let parsed = OciConfigParser.parse(sample)
        XCTAssertEqual(parsed.parsedFieldCount, 5)
        XCTAssertEqual(parsed.userOCID, "ocid1.user.oc1..aaaauser1234")
        XCTAssertEqual(parsed.fingerprint, "aa:bb:cc:dd:ee:ff")
        XCTAssertEqual(parsed.tenancyOCID, "ocid1.tenancy.oc1..aaaaten9876")
        XCTAssertEqual(parsed.region, "ap-singapore-1")
        XCTAssertTrue(parsed.privateKeyPEM.hasPrefix("-----BEGIN PRIVATE KEY-----"))
        XCTAssertEqual(parsed.suggestedName, "ap-singapore-1-9876")
    }

    // MARK: - 9. 代理池 /vpnProxy/pageList 对齐后端与 Mac 字段（availableStatus / lastLatencyMs / proxyHost / proxyPort / customName / tenantIds）

    @MainActor
    func testVpnProxyPageListMatchesBackendAndMacContract() async throws {
        let client = makeMockClient()
        ContractURLProtocol.handler = { req in
            let url = req.url!
            if url.path == "/vpnProxy/pageList" {
                return self.jsonResponse(url, json: #"""
                {
                  "success": true,
                  "data": {
                    "content": [
                      {
                        "id": 37,
                        "proxyType": "SOCKS5",
                        "proxyHost": "103.84.10.12",
                        "proxyPort": 1080,
                        "customName": "日本住宅-01",
                        "availableStatus": 1,
                        "forceProxy": 1,
                        "tenantIds": [101, 102],
                        "tenantName": "jp-main 等2个",
                        "location": "日本 · 东京",
                        "lastExitIp": "103.84.10.12",
                        "lastLatencyMs": 42,
                        "lastCheckedAt": [2026, 12, 1, 5, 18, 0],
                        "lastCheckError": ""
                      },
                      {
                        "id": 36,
                        "proxyType": "SOCKS5",
                        "proxyHost": "45.142.8.88",
                        "proxyPort": 2080,
                        "customName": "",
                        "availableStatus": 1,
                        "forceProxy": 0,
                        "tenantIds": [],
                        "lastLatencyMs": null,
                        "lastCheckError": ""
                      },
                      {
                        "id": 35,
                        "proxyType": "HTTP",
                        "proxyHost": "198.51.100.2",
                        "proxyPort": 3128,
                        "availableStatus": 0,
                        "lastCheckError": "connect timed out"
                      }
                    ]
                  }
                }
                """#)
            }
            return self.jsonResponse(url, status: 404, json: "{}")
        }

        let svc = ProxyRegionsBackendService(baseURL: "https://remote.oci-pool.test", client: client)
        let proxies = try await svc.fetchProxies()
        XCTAssertEqual(proxies.count, 3)

        XCTAssertEqual(proxies[0].name, "日本住宅-01")
        XCTAssertEqual(proxies[0].endpoint, "103.84.10.12:1080")
        XCTAssertTrue(proxies[0].isOnline)
        XCTAssertEqual(proxies[0].latencyMs, 42)
        XCTAssertEqual(proxies[0].boundTenants, 2)
        XCTAssertEqual(proxies[0].tenantLabel, "jp-main 等2个")
        XCTAssertEqual(proxies[0].modeLabel, "强制代理")
        XCTAssertEqual(proxies[0].location, "日本 · 东京")
        XCTAssertEqual(proxies[0].lastExitIp, "103.84.10.12")
        XCTAssertEqual(proxies[0].lastCheckedAt, "12-01 05:18")

        // customName 为空时回退为 "SOCKS5 host:port"，无绑定为"全局共享"，availableStatus=1 仍为在线
        XCTAssertEqual(proxies[1].name, "SOCKS5 45.142.8.88:2080")
        XCTAssertTrue(proxies[1].isOnline)
        XCTAssertNil(proxies[1].latencyMs)
        XCTAssertEqual(proxies[1].tenantLabel, "全局共享")

        // availableStatus=0 且有 lastCheckError 才判离线
        XCTAssertFalse(proxies[2].isOnline)
        XCTAssertEqual(proxies[2].lastCheckError, "connect timed out")
    }

    // MARK: - 10. 流式 VT100/ANSI/OSC 终端缓冲区测试（验证 zsh 提示符与分包重绘无乱码）

    @MainActor
    func testTerminalStreamBufferStripsZshAnsiOscAndHandlesRedraw() {
        var buf = TerminalStreamBuffer()
        let esc = "\u{001B}"
        let bel = "\u{0007}"
        // 模拟截图里真实的 zsh 提示符 + OSC 标题 + bracketed paste + 分包语法高亮重绘
        buf.feed("\(esc)]2;root@k3s-master:~\(bel)\(esc)]1;~\(bel)")
        buf.feed("\(esc)[0m\(esc)[27m\(esc)[24m\(esc)[J\(esc)[00m\(esc)[35mroot\(esc)[36m@\(esc)[33mk3s-master\(esc)[31m:\(esc)[36m~\(esc)[31m|\(esc)[39m\(esc)[00m\(esc)[36m⇒\(esc)[39m \(esc)[K\(esc)[?1h\(esc)=\(esc)[?2004h")
        // 分包输入 "d" 后 zsh 光标左移 1 格用绿色重绘 "df -h /"
        buf.feed("d")
        buf.feed("\(esc)[1D\(esc)[32mdf -h /\(esc)[0m\(esc)[?1l\(esc)>\(esc)[?2004l\r\n")
        buf.feed("Filesystem      Size  Used Avail Use% Mounted on\r\n")
        buf.feed("/dev/sda1        96G   48G   49G  50% /\r\n")

        XCTAssertEqual(buf.windowTitle, "root@k3s-master:~")
        let rendered = buf.lines.map(\.plainText).joined(separator: "\n")
        XCTAssertFalse(rendered.contains("[0m"))
        XCTAssertFalse(rendered.contains("[?2004h"))
        XCTAssertFalse(rendered.contains("]2;"))
        XCTAssertTrue(rendered.contains("root@k3s-master:~|⇒ df -h /"))
        XCTAssertTrue(rendered.contains("/dev/sda1        96G   48G   49G  50% /"))
    }

    // MARK: - 11. 租户流量统计与趋势契约测试（/monitor/api/instances/traffic & /trend）

    @MainActor
    func testTenantTrafficAndTrendContracts() async throws {
        let client = makeMockClient()
        let baseURL = "http://127.0.0.1:9856"
        var hitPaths: [String] = []

        ContractURLProtocol.handler = { req in
            let url = req.url!
            let path = url.path
            hitPaths.append(path)
            if path == "/monitor/api/instances/traffic" {
                return self.jsonResponse(url, json: """
                [{"instanceId":"ocid1.inst.1","displayName":"arm-main","region":"us-sanjose-1","publicIp":"165.1.65.29","state":"RUNNING","ingressBytes":2147483648,"egressBytes":10737418240,"totalBytes":12884901888}]
                """)
            }
            if path == "/monitor/api/instances/traffic/trend" {
                return self.jsonResponse(url, json: """
                {"dates":["11-25","11-26","11-27"],"egressData":[10.5,12.0,13.5],"ingressData":[2.0,2.5,3.0]}
                """)
            }
            return self.jsonResponse(url, status: 404, json: "{}")
        }

        let svc = TenantsBackendService(baseURL: baseURL, client: client)
        let list = try await svc.fetchTraffic(tenantId: 42, startDate: "2026-11-25", endDate: "2026-12-01")
        let trend = try await svc.fetchTrafficTrend(tenantId: 42, startDate: "2026-11-25", endDate: "2026-12-01")

        XCTAssertEqual(hitPaths, ["/monitor/api/instances/traffic", "/monitor/api/instances/traffic/trend"])
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].displayName, "arm-main")
        XCTAssertEqual(list[0].egressGB, 10.0, accuracy: 0.01)
        XCTAssertEqual(list[0].ingressGB, 2.0, accuracy: 0.01)
        XCTAssertEqual(trend.egressGBPoints, [10.5, 12.0, 13.5])
        XCTAssertEqual(trend.averageDailyEgressGB, 12.0, accuracy: 0.01)
    }

    // MARK: - 12. 通知渠道保存、安全设置、IP 白名单与封禁契约测试

    @MainActor
    func testNotifyAndSecuritySettingsContracts() async throws {
        let client = makeMockClient()
        let baseURL = "http://127.0.0.1:9856"
        var recorded: [(String, String)] = []

        ContractURLProtocol.handler = { req in
            let url = req.url!
            let path = url.path
            recorded.append((req.httpMethod ?? "GET", path))
            switch path {
            case "/api/system/securitySettingsConfigs":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"currentUsername":"admin","channelNotifyEnabled":true,"mfa":{"enabled":true,"issuer":"OCI-Pool Verify"},"turnstile":{"enabled":false}}}
                """)
            case "/api/system/updateMfaConfig":
                return self.jsonResponse(url, json: #"{"success":true,"message":"MFA 配置已更新"}"#)
            case "/api/security/telegram-recovery/status":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"telegramEnabled":true,"telegramPrivateChatValid":true,"boundChatIdMasked":"12***89","hasActiveCode":true}}
                """)
            case "/api/security/ip-whitelist", "/api/security/ip-whitelist/save":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"enabled":true,"effectiveEnabled":true,"allowLoopback":true,"currentIp":"127.0.0.1","currentIpAllowed":true,"entries":[{"cidr":"127.0.0.1/32","remark":"本机","createdAt":"2026-12-01"}],"blockedTotal":0,"recentBlocked":[]}}
                """)
            case "/api/system/ip-bans":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"items":[{"id":"99","ipAddress":"8.8.8.8","source":"login","reason":"暴力尝试","status":1,"createTime":"2026-12-01 08:00:00"}],"total":1,"page":1,"size":20}}
                """)
            case "/api/system/ip-bans/99/unban":
                return self.jsonResponse(url, json: #"{"success":true,"message":"已解除封禁"}"#)
            case "/api/system/updateTelegramConfig":
                return self.jsonResponse(url, json: #"{"success":true,"message":"Telegram 已保存"}"#)
            default:
                return self.jsonResponse(url, status: 404, json: "{}")
            }
        }

        let svc = NotifySecurityBackendService(baseURL: baseURL, client: client)
        let sec = try await svc.fetchSecurityOverview()
        XCTAssertEqual(sec.currentUsername, "admin")
        XCTAssertTrue(sec.mfaEnabled)

        let mfaMsg = try await svc.updateMfa(enabled: true, issuer: "OCI-Pool Verify")
        XCTAssertEqual(mfaMsg, "MFA 配置已更新")

        let tgRec = try await svc.fetchTelegramRecoveryStatus()
        XCTAssertTrue(tgRec.telegramPrivateChatValid)
        XCTAssertEqual(tgRec.boundChatIdMasked, "12***89")

        let wl = try await svc.fetchIpWhitelistDetail()
        XCTAssertTrue(wl.enabled)
        XCTAssertEqual(wl.entries.count, 1)
        let savedWl = try await svc.saveIpWhitelist(enabled: true, allowLoopback: true, entries: wl.entries)
        XCTAssertEqual(savedWl.entries.first?.cidr, "127.0.0.1/32")

        let bans = try await svc.fetchIpBans()
        XCTAssertEqual(bans.count, 1)
        XCTAssertTrue(bans[0].isActive)
        let unbanMsg = try await svc.unbanIp(id: "99")
        XCTAssertEqual(unbanMsg, "已解除封禁")

        let detail = NotifySecurityBackendService.NotifyChannelDetail(id: "telegram", enabled: true, botToken: "t", chatId: "c", chatName: "n")
        let tgSaveMsg = try await svc.saveNotifyDetail(detail)
        XCTAssertEqual(tgSaveMsg, "Telegram 已保存")
        XCTAssertEqual(recorded.count, 8)
    }

    // MARK: - 13. 块存储扩容/快照、IP 检测配置、迁移导入、OpenAPI 与版本检查契约测试

    @MainActor
    func testStorageIpConfigMigrationOpenApiAndVersionContracts() async throws {
        let client = makeMockClient()
        let baseURL = "http://127.0.0.1:9856"
        var lastMultipartCT = ""
        var bootVolumeSize = 80

        ContractURLProtocol.handler = { req in
            let url = req.url!
            let path = url.path
            switch path {
            case "/api/oci/block-storage/overview":
                XCTAssertFalse(url.query?.contains("refresh") == true)
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"bootVolumes":[{"id":"ocid1.bv.1","sizeInGBs":\(bootVolumeSize)}]}}
                """)
            case "/api/oci/block-storage/boot-volume/update":
                bootVolumeSize = try XCTUnwrap(self.requestBodyJSON(req)["sizeInGBs"] as? Int)
                return self.jsonResponse(url, json: #"{"success":true,"message":"引导卷已更新"}"#)
            case "/api/oci/block-storage/boot-backup/create":
                return self.jsonResponse(url, json: #"{"success":true,"message":"备份已创建"}"#)
            case "/api/system/ipSettingsConfigs":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"ipCheck":{"enabled":true,"checkInterval":4},"ipReputation":{"preferredProvider":"ipquery","ipapiIsConfigured":true,"ipapiIsMasked":"ab12****ef89","ipapiIsSource":"db","abuseIpDbConfigured":false,"abuseIpDbMasked":"","abuseIpDbSource":"none"},"telecom":{"enabled":true,"serverIp":"1.1.1.1","username":"root","sshPort":22},"unicom":{"enabled":false,"serverIp":"2.2.2.2","username":"root","sshPort":22},"mobile":{"enabled":false,"serverIp":"","username":"root","sshPort":22}}}
                """)
            case "/api/system/updateIpCheckConfig":
                return self.jsonResponse(url, json: #"{"success":true,"message":"IP 定时检测配置已保存"}"#)
            case "/api/system/updateIpReputationConfig":
                return self.jsonResponse(url, json: """
                {"success":true,"message":"IP 纯净度数据源与 API Key 已保存并刷新缓存","data":{"preferredProvider":"auto","ipapiIsConfigured":true,"ipapiIsMasked":"newk****9999","ipapiIsSource":"db"}}
                """)
            case "/system/vps/saveConfig":
                return self.jsonResponse(url, json: #"{"success":true,"message":"移动 VPS 配置已保存"}"#)
            case "/migration/importEncrypted":
                lastMultipartCT = req.value(forHTTPHeaderField: "Content-Type") ?? ""
                return self.jsonResponse(url, json: #"{"success":true,"message":"导入恢复完成"}"#)
            case "/api/system/openApiSpec":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"openapi":"3.0.3","info":{"title":"OCI Pool Manager Open API","version":"1.0.0"},"endpoints":[{"method":"GET","path":"/oci-pool/open-api/v1/models","summary":"模型列表","group":"AI"}]}}
                """)
            case "/api/version/check":
                return self.jsonResponse(url, json: """
                {"currentVersion":"1.2.46","latestVersion":"1.2.46","deployType":"jar","needUpdate":false}
                """)
            default:
                return self.jsonResponse(url, status: 404, json: "{}")
            }
        }
        defer { ContractURLProtocol.handler = nil }

        let storageSvc = StorageRegistryMailBackendService(baseURL: baseURL, client: client)
        let initial = try await storageSvc.fetchBlockVolumes(tenantId: 1)
        XCTAssertEqual(initial.first?.sizeGB, 80)
        let uMsg = try await storageSvc.updateVolume(tenantId: 1, volumeId: "ocid1.bv.1", isBoot: true, displayName: "arm-boot", sizeInGBs: 120, vpusPerGB: 120)
        XCTAssertEqual(uMsg, "引导卷已更新")
        let updated = try await storageSvc.fetchBlockVolumes(tenantId: 1)
        XCTAssertEqual(updated.first?.sizeGB, 120)
        let bMsg = try await storageSvc.createBackup(tenantId: 1, volumeId: "ocid1.bv.1", isBoot: true, displayName: "bak-1", type: "INCREMENTAL")
        XCTAssertEqual(bMsg, "备份已创建")

        let netSvc = NetworkVpsBackendService(baseURL: baseURL, client: client)
        let ipSnap = try await netSvc.fetchIpQualityConfigs()
        XCTAssertTrue(ipSnap.ipCheckEnabled)
        XCTAssertEqual(ipSnap.checkIntervalHours, 4)
        XCTAssertEqual(ipSnap.ipReputation.preferredProvider, "ipquery")
        XCTAssertTrue(ipSnap.ipReputation.ipapiIsConfigured)
        XCTAssertEqual(ipSnap.ipReputation.ipapiIsMasked, "ab12****ef89")
        XCTAssertEqual(ipSnap.ipReputation.ipapiIsSource, "db")
        XCTAssertEqual(ipSnap.nodes.first?.serverIp, "1.1.1.1")
        let checkMsg = try await netSvc.updateIpCheckConfig(enabled: true, checkInterval: 6)
        XCTAssertEqual(checkMsg, "IP 定时检测配置已保存")
        let repUpdate = try await netSvc.updateIpReputationConfig(
            preferredProvider: "auto",
            ipapiIsKey: "newkey-9999", clearIpapiIsKey: false,
            abuseIpDbKey: "", clearAbuseIpDbKey: false,
            ipqsKey: "", clearIpqsKey: false,
            proxyCheckKey: "", clearProxyCheckKey: false
        )
        XCTAssertEqual(repUpdate.config?.preferredProvider, "auto")
        XCTAssertEqual(repUpdate.config?.ipapiIsMasked, "newk****9999")
        var mobileNode = ipSnap.nodes[2]
        mobileNode.serverIp = "3.3.3.3"
        let vpsMsg = try await netSvc.saveCarrierVps(mobileNode)
        XCTAssertEqual(vpsMsg, "移动 VPS 配置已保存")

        let migSvc = MfaMemoMigrationBackendService(baseURL: baseURL, client: client)
        let migMsg = try await migSvc.importEncryptedMigration(fileName: "backup.enc", fileData: Data("ENCBYTES".utf8), masterKey: "secret-key")
        XCTAssertEqual(migMsg, "导入恢复完成")
        XCTAssertTrue(lastMultipartCT.contains("multipart/form-data; boundary="))

        let apiSvc = ApiTokenSysLogsBackendService(baseURL: baseURL, client: client)
        let spec = try await apiSvc.fetchOpenApiSpec()
        XCTAssertEqual(spec.endpoints.count, 1)
        XCTAssertTrue(spec.prettyJSON.contains("3.0.3"))

        let ver = try await apiSvc.checkServerVersion()
        XCTAssertEqual(ver.currentVersion, "1.2.46")
        XCTAssertFalse(ver.needUpdate)
    }

    // MARK: - 14. 抢机任务编辑、DNS 上游 500 错态保留、容器镜像/邮件/对象桶/备忘编辑与 Telegram 回填契约测试

    @MainActor
    func testBootUpdateDnsErrorRegistryEmailMemoAndTelegramHydrationContracts() async throws {
        let client = makeMockClient()
        let baseURL = "http://127.0.0.1:9856"
        var capturedUpdateBody = ""

        ContractURLProtocol.handler = { req in
            let url = req.url!
            switch url.path {
            case "/boot/updateBoot":
                if let body = req.httpBody {
                    capturedUpdateBody = String(data: body, encoding: .utf8) ?? ""
                } else if let stream = req.httpBodyStream {
                    stream.open()
                    var data = Data()
                    var buf = [UInt8](repeating: 0, count: 4096)
                    while stream.hasBytesAvailable {
                        let n = stream.read(&buf, maxLength: buf.count)
                        if n <= 0 { break }
                        data.append(buf, count: n)
                    }
                    stream.close()
                    capturedUpdateBody = String(data: data, encoding: .utf8) ?? ""
                }
                return self.jsonResponse(url, json: #"{"success":true,"message":"任务配置已更新"}"#)
            case "/dns/cloudflare/api/zones":
                return self.jsonResponse(url, status: 500, json: #"{"success":false,"message":"获取所有Zone失败: 500 Internal Server Error"}"#)
            case "/api/oci/container-registry/overview":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"region":"ap-singapore-1","registryEndpoint":"sin.ocir.io","namespace":"axdemo","summary":{"repositoryCount":1,"publicCount":0,"privateCount":1,"imageCount":3,"freeLimitGBs":500},"repositories":[{"id":"r1","displayName":"app/api","namespace":"axdemo","isPublic":false,"imageCount":3,"layersSizeInBytes":104857600}]}}
                """)
            case "/email/tenant/list":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"content":[{"id":11,"tenantId":1,"tenantName":"sg-main","domainName":"mail.demo.org","senderEmail":"noreply@mail.demo.org","active":true,"dailyEmailLimit":200,"todaySentCount":12}]}}
                """)
            case "/oci/storage/objects":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"items":[{"name":"backup.tar.gz","size":2048,"timeModified":"2026-12-01 09:00:00"}]}}
                """)
            case "/api/memos/7":
                if req.httpMethod == "PUT" {
                    return self.jsonResponse(url, json: #"{"success":true,"message":"备忘录已更新"}"#)
                }
                return self.jsonResponse(url, json: #"{"success":true,"message":"备忘录已删除"}"#)
            case "/api/system/notifyConfigs":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"telegram":{"enabled":true,"botToken":"123456:REAL_TOKEN","chatId":"73000040","chatName":"我的机器人"},"bark":{"enabled":false},"dingTalk":{"enabled":false},"feishu":{"enabled":false}}}
                """)
            default:
                return self.jsonResponse(url, status: 404, json: "{}")
            }
        }

        // 1. 抢机任务编辑更新原任务（/boot/updateBoot）
        let bootSvc = BootBackendService(baseURL: baseURL, client: client)
        let updMsg = try await bootSvc.updateBoot(id: 108, ocpu: 2, memory: 12, disk: 80, loopTime: 60, rootPassword: "Strong#Password1", dayGap: "1-8")
        XCTAssertEqual(updMsg, "任务配置已更新")
        XCTAssertTrue(capturedUpdateBody.contains("108"))
        XCTAssertTrue(capturedUpdateBody.contains("1-8"))

        // 2. DNS 上游 500 保留明确错误信息，而非伪装为无站点
        let session = AppSession(apiClient: client)
        session.isDemoMode = false
        session.serverURL = baseURL
        await session.loadDomainCdnData(isEdgeOne: false)
        XCTAssertNotNil(session.domainErrorMessage)
        XCTAssertTrue(session.domainErrorMessage?.contains("500") == true)

        // 3. 容器镜像、邮件与对象存储对象列表
        let stSvc = StorageRegistryMailBackendService(baseURL: baseURL, client: client)
        let reg = try await stSvc.fetchRegistryOverview(tenantId: 1)
        XCTAssertEqual(reg.registryEndpoint, "sin.ocir.io")
        XCTAssertEqual(reg.repositories.count, 1)
        let emails = try await stSvc.fetchEnabledEmailConfigs()
        XCTAssertEqual(emails.first?.senderEmail, "noreply@mail.demo.org")
        let objs = try await stSvc.listObjects(tenantId: 1, namespace: "axdemo", bucketName: "bak")
        XCTAssertEqual(objs.first?.name, "backup.tar.gz")

        // 4. 备忘录更新与删除
        let memoSvc = MfaMemoMigrationBackendService(baseURL: baseURL, client: client)
        let memoUpdMsg = try await memoSvc.updateMemo(id: "7", title: "新标题", summary: "摘要", content: "完整内容")
        let memoDelMsg = try await memoSvc.deleteMemo(id: "7")
        XCTAssertEqual(memoUpdMsg, "备忘录已更新")
        XCTAssertEqual(memoDelMsg, "备忘录已删除")

        // 5. Telegram 凭据字段准确解析回填
        let notifySvc = NotifySecurityBackendService(baseURL: baseURL, client: client)
        let details = try await notifySvc.fetchNotifyDetails()
        XCTAssertEqual(details["telegram"]?.enabled, true)
        XCTAssertEqual(details["telegram"]?.botToken, "123456:REAL_TOKEN")
        XCTAssertEqual(details["telegram"]?.chatId, "73000040")
        XCTAssertEqual(details["telegram"]?.chatName, "我的机器人")
    }

    // MARK: - 15. F0 方案 B 统一 IP 纯净度检测契约测试（GET /api/oci/ip-reputation）

    @MainActor
    func testIpReputationContract() async throws {
        let client = makeMockClient()
        var capturedQueries: [String] = []
        ContractURLProtocol.handler = { req in
            let url = req.url!
            capturedQueries.append(url.query ?? "")
            return self.jsonResponse(url, json: """
            {
              "success": true,
              "data": {
                "ip": "138.2.45.142",
                "score": 92,
                "scoreLevel": "极佳",
                "ipType": "机房 IP",
                "isNative": true,
                "nativeLabel": "原生日本",
                "countryCode": "JP",
                "countryName": "日本",
                "city": "Tokyo",
                "asn": "AS31898",
                "org": "Oracle Corporation",
                "abuseScore": 0,
                "riskLevel": "极低风险",
                "riskEvaluated": true,
                "datacenter": true,
                "proxy": false,
                "vpn": false,
                "tor": false,
                "abuser": false,
                "provider": "ipapi.is",
                "cached": true,
                "checkedAt": "2026-12-02 10:00:00"
              }
            }
            """)
        }

        let svc = IpReputationBackendService(baseURL: "http://127.0.0.1:19857", client: client)
        let snap = try await svc.inspectIp("138.2.45.142", refresh: true)
        XCTAssertTrue(snap.riskEvaluated)
        XCTAssertEqual(snap.score, 92)
        XCTAssertEqual(snap.scoreLevel, "极佳")
        XCTAssertEqual(snap.ipType, "机房 IP")
        XCTAssertEqual(snap.isNative, true)
        XCTAssertEqual(snap.nativeLabel, "原生日本")
        XCTAssertEqual(snap.asn, "AS31898")
        XCTAssertEqual(snap.abuseScore, 0)
        XCTAssertEqual(snap.provider, "ipapi.is")
        XCTAssertTrue(snap.cached)
        XCTAssertTrue(capturedQueries.first?.contains("ip=138.2.45.142") == true)
        XCTAssertTrue(capturedQueries.first?.contains("refresh=true") == true)

        // 验证风险受限响应（缺少风险指标时 score/abuseScore 为 nil，不得误填 0/极低风险）
        let limited = IpReputationBackendService.parseSnapshot([
            "ip": "165.1.65.29",
            "score": NSNull(),
            "scoreLevel": "风险受限",
            "ipType": "机房 IP",
            "nativeLabel": "美国",
            "countryCode": "US",
            "countryName": "美国",
            "asn": "AS31898",
            "org": "Oracle Corporation",
            "abuseScore": NSNull(),
            "riskLevel": "风险未知",
            "riskEvaluated": false,
            "datacenter": true,
            "provider": "ipapi.is"
        ])
        XCTAssertFalse(limited.riskEvaluated)
        XCTAssertNil(limited.score)
        XCTAssertNil(limited.abuseScore)
        XCTAssertEqual(limited.scoreLevel, "风险受限")
        XCTAssertEqual(limited.riskLevel, "风险未知")
        XCTAssertEqual(limited.asn, "AS31898")
        XCTAssertEqual(limited.org, "Oracle Corporation")
        XCTAssertEqual(limited.nativeLabel, "美国")
    }

    private func requestBodyJSON(_ req: URLRequest) -> [String: Any] {
        var data = req.httpBody
        if data == nil, let stream = req.httpBodyStream {
            stream.open()
            var collected = Data()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                collected.append(buf, count: n)
            }
            stream.close()
            data = collected
        }
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return obj
    }

    @MainActor
    func testQuotaCacheSettingsAndClearScopes() async throws {
        let service = TenantsBackendService(baseURL: "https://quota.test", client: makeMockClient())
        var paths: [String] = []
        var bodies: [[String: Any]] = []
        ContractURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            paths.append("\(request.httpMethod!) \(url.path)")
            XCTAssertNil(url.query)
            bodies.append(self.requestBodyJSON(request))
            return self.jsonResponse(url, json: """
                {"settings":{"mode":"smart","catalogDays":14,"usageMinutes":120},
                 "snapshots":2,"bytes":1234,"lastSync":1700000000000,"ociCalls":30}
                """)
        }
        defer { ContractURLProtocol.handler = nil }

        let stats = try await service.fetchQuotaCache()
        XCTAssertEqual(stats.settings, QuotaCacheSettings(mode: .smart, catalogDays: 14, usageMinutes: 120))
        XCTAssertEqual(stats.snapshots, 2)
        XCTAssertEqual(stats.bytes, 1234)
        XCTAssertEqual(stats.lastSync, 1_700_000_000_000)
        XCTAssertEqual(stats.ociCalls, 30)
        _ = try await service.saveQuotaCache(stats.settings)
        _ = try await service.clearQuotaCache(.tenant(9007199254740993))
        _ = try await service.clearQuotaCache(.all)
        XCTAssertEqual(paths, [
            "GET /api/system/quota-cache", "POST /api/system/quota-cache",
            "POST /api/system/quota-cache/clear", "POST /api/system/quota-cache/clear"
        ])
        guard bodies.count == 4 else { return }
        XCTAssertTrue(bodies[0].isEmpty)
        XCTAssertEqual(bodies[1]["mode"] as? String, "smart")
        XCTAssertEqual(bodies[1]["catalogDays"] as? Int, 14)
        XCTAssertEqual(bodies[1]["usageMinutes"] as? Int, 120)
        XCTAssertEqual(bodies[2] as? [String: String], ["tenantId": "9007199254740993"])
        XCTAssertEqual(bodies[3] as? [String: Bool], ["all": true])
    }

    @MainActor
    func testQuotaCacheDurationBounds() {
        for (days, minutes, valid) in [(1, 1, true), (365, 525600, true), (0, 1, false),
                                       (366, 1, false), (7, 0, false), (7, 525601, false)] {
            let settings = QuotaCacheSettings(mode: .realtime, catalogDays: days, usageMinutes: minutes)
            XCTAssertEqual(settings.isValid, valid)
        }
    }

    @MainActor
    func testQuotaSnapshotDistinguishesUnavailableFromZeroUsage() async throws {
        let service = TenantsBackendService(baseURL: "https://quota.test", client: makeMockClient())
        defer { ContractURLProtocol.handler = nil }
        ContractURLProtocol.handler = { request in
            self.jsonResponse(request.url!, json: """
                {"source":"DATABASE","cacheMode":"smart","cached":true,"cachedAt":1700000000000,
                 "refreshing":true,"partial":true,"stale":true,"ociCalls":0,"items":[
                  {"name":"cores","used":0,"total":4,"available":4,"found":true,"stale":true},
                  {"name":"memory","found":false,"error":"配额数据暂不可用"}]}
                """)
        }
        let page = try await service.fetchQuotaPage(tenantId: 7)
        XCTAssertEqual(page.source, "DATABASE")
        XCTAssertEqual(page.cacheMode, .smart)
        XCTAssertEqual(page.cachedAt, 1_700_000_000_000)
        XCTAssertEqual(page.ociCalls, 0)
        XCTAssertTrue(page.refreshing && page.stale && page.partial)
        XCTAssertEqual(page.items.map(\.found), [true, false])
        XCTAssertEqual(page.items.first?.used, 0)
        XCTAssertEqual(page.items.first?.stale, true)

        ContractURLProtocol.handler = { request in
            self.jsonResponse(request.url!, json: #"[{"name":"cores","used":1,"limit":4}]"#)
        }
        let legacy = try await service.fetchQuotaPage(tenantId: 7)
        XCTAssertEqual(legacy.items.first?.found, true)
        XCTAssertEqual(legacy.items.first?.available, 3)
        XCTAssertNil(legacy.source)
        XCTAssertNil(legacy.ociCalls)

        ContractURLProtocol.handler = { request in
            self.jsonResponse(request.url!, json: #"{"items":[],"error":"配额目录暂不可用"}"#)
        }
        do {
            _ = try await service.fetchQuotaPage(tenantId: 7)
            XCTFail("Expected the server error to be surfaced")
        } catch {
            XCTAssertEqual(error as? APIError, .serverMessage("配额目录暂不可用"))
        }
    }

    @MainActor
    func testOCIReadsUseQueryRefreshOnlyForExplicitReload() async throws {
        let baseURL = "https://refresh.oci-pool.test"
        let client = makeMockClient()
        var queries: [String: [[String: String]]] = [:]
        ContractURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            XCTAssertEqual(req.httpMethod, "GET")
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            var query: [String: String] = [:]
            for item in items {
                query[item.name] = item.value
            }
            XCTAssertEqual(items.count, query.count)
            queries[url.path, default: []].append(query)
            switch url.path {
            case "/ai/models":
                return self.jsonResponse(url, json: #"{"success":true,"models":[{"id":"model-1"}]}"#)
            case "/tenants/region-summary":
                return self.jsonResponse(url, json: #"{"totalRegions":2,"subscribedRegions":1,"unsubscribedRegions":1}"#)
            case "/tenants/unsubscribed-regions", "/tenants/security-rules", "/tenants/oracle-users":
                return self.jsonResponse(url, json: "[]")
            case "/tenants/quota":
                return self.jsonResponse(url, json: #"{"items":[{"name":"core-count","total":4,"used":1,"available":3}],"page":0}"#)
            default:
                return self.jsonResponse(url, json: #"{"success":true,"data":{}}"#)
            }
        }
        defer { ContractURLProtocol.handler = nil }

        let ai = AiBackendService(baseURL: baseURL, client: client)
        let governance = TenantGovernanceBackendService(baseURL: baseURL, client: client)
        let tenants = TenantsBackendService(baseURL: baseURL, client: client)
        let storage = StorageRegistryMailBackendService(baseURL: baseURL, client: client)
        let network = NetworkVpsBackendService(baseURL: baseURL, client: client)
        let models = try await ai.fetchModels(tenantId: 10)
        XCTAssertEqual(models.map(\.id), ["model-1"])
        _ = try await governance.fetchRegionSummary(tenantId: 10)
        _ = try await governance.fetchUnsubscribedRegions(tenantId: 10)
        let quotas = try await tenants.fetchQuota(tenantId: 10, service: "block-storage")
        XCTAssertEqual(quotas.first?.limit, 4)
        _ = try await governance.fetchSecurityRules(tenantId: 10, type: "ingress")
        _ = try await governance.fetchOracleUsers(tenantId: 10)
        _ = try await governance.fetchUserApiKeys(tenantId: 10, userId: "user-1")
        _ = try await governance.fetchUserCredentialsSummary(tenantId: 10, userId: "user-1")
        _ = try await storage.fetchBlockVolumes(tenantId: 10)
        _ = try await storage.fetchBuckets(tenantId: 10)
        _ = try await storage.fetchRegistryOverview(tenantId: 10)
        _ = try await storage.listRegistryImages(tenantId: 10, repositoryId: "repo-1", repositoryName: "app", namespace: "ns")
        _ = try await network.fetchInstanceVnicSummary(ociInstanceId: "instance-1")

        _ = try await ai.fetchModels(tenantId: 10, refresh: true)
        _ = try await governance.fetchRegionSummary(tenantId: 10, refresh: true)
        _ = try await governance.fetchUnsubscribedRegions(tenantId: 10, refresh: true)
        _ = try await tenants.fetchQuota(tenantId: 10, service: "block-storage", refresh: true)
        _ = try await governance.fetchSecurityRules(tenantId: 10, type: "ingress", refresh: true)
        _ = try await governance.fetchOracleUsers(tenantId: 10, refresh: true)
        _ = try await governance.fetchUserApiKeys(tenantId: 10, userId: "user-1", refresh: true)
        _ = try await governance.fetchUserCredentialsSummary(tenantId: 10, userId: "user-1", refresh: true)
        _ = try await storage.fetchBlockVolumes(tenantId: 10, refresh: true)
        _ = try await storage.fetchBuckets(tenantId: 10, refresh: true)
        _ = try await storage.fetchRegistryOverview(tenantId: 10, refresh: true)
        _ = try await storage.listRegistryImages(tenantId: 10, repositoryId: "repo-1", repositoryName: "app", namespace: "ns", refresh: true)
        _ = try await network.fetchInstanceVnicSummary(ociInstanceId: "instance-1", refresh: true)

        let tenant = ["tenantId": "10"]
        let user = ["tenantId": "10", "userId": "user-1"]
        let expected = [
            "/ai/models": tenant,
            "/tenants/region-summary": tenant,
            "/tenants/unsubscribed-regions": tenant,
            "/tenants/quota": ["tenantId": "10", "serviceName": "block-storage", "page": "0", "pageSize": "50"],
            "/tenants/security-rules": ["tenantId": "10", "type": "ingress"],
            "/tenants/oracle-users": tenant,
            "/tenants/oracle-users/api-keys": user,
            "/tenants/oracle-users/credentials": user,
            "/api/oci/block-storage/overview": tenant,
            "/oci/storage/buckets": ["tenantId": "10", "limit": "20"],
            "/api/oci/container-registry/overview": tenant,
            "/api/oci/container-registry/images": ["tenantId": "10", "repositoryId": "repo-1", "repositoryName": "app", "namespace": "ns"],
            "/oci/vnic/loadData": ["instanceId": "instance-1"]
        ]
        XCTAssertEqual(Set(queries.keys), Set(expected.keys))
        for (path, query) in expected {
            var forced = query
            forced["refresh"] = "true"
            XCTAssertEqual(queries[path], [query, forced], path)
        }
    }

    @MainActor
    func testCostAndSystemImagesUseBooleanRefreshInJSONBody() async throws {
        let baseURL = "https://refresh.oci-pool.test"
        let client = makeMockClient()
        var bodies: [String: [[String: Any]]] = [:]
        ContractURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            XCTAssertEqual(req.httpMethod, "POST")
            XCTAssertNil(url.query)
            XCTAssertEqual(req.value(forHTTPHeaderField: "Content-Type"), "application/json; charset=utf-8")
            bodies[url.path, default: []].append(self.requestBodyJSON(req))
            if url.path == "/cost/query" {
                return self.jsonResponse(url, json: #"{"success":true,"data":[{"service":"Compute","computedAmount":1.25}]}"#)
            }
            return self.jsonResponse(url, json: #"{"success":true,"data":[{"imageId":"image-1"}]}"#)
        }
        defer { ContractURLProtocol.handler = nil }

        let tenants = TenantsBackendService(baseURL: baseURL, client: client)
        let boot = BootBackendService(baseURL: baseURL, client: client)
        let costs = try await tenants.fetchCost(tenantId: 10, startDate: "2026-11-01", endDate: "2026-11-30")
        XCTAssertEqual(costs.first?.amount, 1.25)
        _ = try await tenants.fetchCost(tenantId: 10, startDate: "2026-11-01", endDate: "2026-11-30", refresh: true)
        let images = try await boot.querySystemImages(tenantId: 10, shapeType: "ARM")
        XCTAssertEqual(images.map(\.id), ["image-1"])
        _ = try await boot.querySystemImages(tenantId: 10, shapeType: "ARM", refresh: true)

        let expected = [
            "/cost/query": ["tenantId": "10", "startDate": "2026-11-01", "endDate": "2026-11-30"],
            "/tenants/querySystemImages": ["tenantId": "10", "shapeType": "ARM"]
        ]
        XCTAssertEqual(Set(bodies.keys), Set(expected.keys))
        for (path, fields) in expected {
            let requests = try XCTUnwrap(bodies[path])
            XCTAssertEqual(requests.count, 2, path)
            XCTAssertNil(requests.first?["refresh"], path)
            XCTAssertEqual(requests.last?["refresh"] as? Bool, true, path)
            for request in requests {
                XCTAssertEqual(request.compactMapValues { $0 as? String }, fields, path)
            }
        }
    }

    // MARK: - 16. F1 站内消息中心全链路真实契约测试（/sysMessage/* 按 businessId 与分页）

    @MainActor
    func testSystemMessageContracts() async throws {
        let client = makeMockClient()
        var paths: [String] = []
        var getBody: [String: Any] = [:]
        var delBody: [String: Any] = [:]
        ContractURLProtocol.handler = { req in
            let url = req.url!
            paths.append(url.path)
            switch url.path {
            case "/sysMessage/countUnread":
                return self.jsonResponse(url, json: #"{"success":true,"data":9}"#)
            case "/sysMessage/list":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"content":[{"id":101,"businessId":"186274901234","messageType":"BOOT_SUCCESS","subject":"抢机成功","content":"4C24G 已创建","readStatus":0,"createTime":"2026-12-02 10:00:00"}],"totalElements":76,"totalPages":2}}
                """)
            case "/sysMessage/get":
                getBody = self.requestBodyJSON(req)
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"id":101,"businessId":"186274901234","messageType":"BOOT_SUCCESS","subject":"抢机成功","content":"完整正文","readStatus":1,"createTime":"2026-12-02 10:00:00"}}
                """)
            case "/sysMessage/read":
                return self.jsonResponse(url, json: #"{"success":true,"message":"已全部标记为已读"}"#)
            case "/sysMessage/del":
                delBody = self.requestBodyJSON(req)
                return self.jsonResponse(url, json: #"{"success":true,"message":"消息已删除"}"#)
            case "/sysMessage/clear":
                return self.jsonResponse(url, json: #"{"success":true,"message":"已清空全部消息"}"#)
            default:
                return self.jsonResponse(url, status: 404, json: "{}")
            }
        }

        let svc = SystemMessageBackendService(baseURL: "http://127.0.0.1:19857", client: client)
        let unread = try await svc.countUnread()
        XCTAssertEqual(unread, 9)
        let page = try await svc.listPage(page: 1, size: 50)
        XCTAssertEqual(page.items.count, 1)
        XCTAssertEqual(page.totalElements, 76)
        XCTAssertEqual(page.totalPages, 2)
        XCTAssertFalse(page.items[0].isRead)

        let detail = try await svc.getDetail(businessId: "186274901234")
        XCTAssertEqual(getBody["businessId"] as? String, "186274901234")
        XCTAssertNil(getBody["id"])
        XCTAssertTrue(detail.isRead)
        XCTAssertEqual(detail.content, "完整正文")

        _ = try await svc.markAllRead()
        _ = try await svc.delete(businessId: "186274901234", id: 101)
        XCTAssertEqual(delBody["businessId"] as? String, "186274901234")
        _ = try await svc.clearAll()
        XCTAssertEqual(paths, [
            "/sysMessage/countUnread",
            "/sysMessage/list",
            "/sysMessage/get",
            "/sysMessage/read",
            "/sysMessage/del",
            "/sysMessage/clear"
        ])
    }

    // MARK: - 17. F2 租户区域列表与订阅真实契约测试（cnName 与 regionKeys）

    @MainActor
    func testTenantRegionAndSubscriptionContracts() async throws {
        let client = makeMockClient()
        var subBody: [String: Any] = [:]
        ContractURLProtocol.handler = { req in
            let url = req.url!
            switch url.path {
            case "/tenants/regionList/json":
                return self.jsonResponse(url, json: """
                [{"id":88,"regionEn":"ap-tokyo-1","regionNameCh":"日本东京","isHomeRegion":true,"status":"READY","openBootFlag":true}]
                """)
            case "/tenants/region-summary":
                XCTAssertFalse(url.query?.contains("refresh") == true)
                let count = subBody.isEmpty ? 1 : 2
                return self.jsonResponse(url, json: """
                {"totalRegions":44,"subscribedRegions":\(count),"unsubscribedRegions":\(44 - count)}
                """)
            case "/tenants/unsubscribed-regions":
                // 严格使用后端 TenantController.java:363 真实返回结构 {key, name, cnName}
                return self.jsonResponse(url, json: """
                [{"key":"SIN","name":"ap-singapore-1","cnName":"新加坡"}]
                """)
            case "/tenants/subscribe-regions":
                subBody = self.requestBodyJSON(req)
                return self.jsonResponse(url, json: #"{"success":true,"message":"区域订阅请求已提交"}"#)
            default:
                return self.jsonResponse(url, status: 404, json: "{}")
            }
        }
        defer { ContractURLProtocol.handler = nil }

        let svc = TenantGovernanceBackendService(baseURL: "http://127.0.0.1:19857", client: client)
        let regions = try await svc.fetchTenantRegions(tenantId: 1)
        XCTAssertEqual(regions.first?.id, 88)
        XCTAssertEqual(regions.first?.regionCode, "ap-tokyo-1")
        let sum = try await svc.fetchRegionSummary(tenantId: 1)
        XCTAssertEqual(sum.totalRegions, 44)
        let unsub = try await svc.fetchUnsubscribedRegions(tenantId: 1)
        XCTAssertEqual(unsub.first?.regionCode, "ap-singapore-1")
        XCTAssertEqual(unsub.first?.regionKey, "SIN")
        XCTAssertEqual(unsub.first?.regionName, "新加坡")
        let subMsg = try await svc.subscribeRegions(tenantId: 1, regionKeys: ["SIN"])
        XCTAssertTrue(subMsg.contains("订阅"))
        XCTAssertEqual(subBody["regionKeys"] as? [String], ["SIN"])
        XCTAssertNil(subBody["regionNames"])
        let updated = try await svc.fetchRegionSummary(tenantId: 1)
        XCTAssertEqual(updated.subscribedRegions, 2)
    }

    // MARK: - 18. F3 租户安全规则查询（必填 type）、添加告警 warning 与删除契约测试

    @MainActor
    func testSecurityRuleContracts() async throws {
        let client = makeMockClient()
        var capturedQueries: [String] = []
        var ruleAdded = false
        ContractURLProtocol.handler = { req in
            let url = req.url!
            if url.path == "/tenants/security-rules" && req.httpMethod == "GET" {
                capturedQueries.append(url.query ?? "")
                let isEgress = (url.query ?? "").contains("type=egress")
                if ruleAdded && !isEgress {
                    return self.jsonResponse(url, json: #"[{"id":"sr-3","type":"ingress","protocol":"6","source":"0.0.0.0/0","ports":"22"}]"#)
                }
                return self.jsonResponse(url, json: isEgress
                    ? #"[{"id":"sr-2","type":"出站","protocol":"all","source":"0.0.0.0/0","ports":"ALL"}]"#
                    : #"[{"id":"sr-1","type":"入站","protocol":"6","source":"0.0.0.0/0","ports":"443"}]"#
                )
            }
            if url.path == "/tenants/security-rules" && req.httpMethod == "POST" {
                ruleAdded = true
                // 严格对齐 SecurityRuleDTO 真实返回体（含后端危险规则 warning）
                return self.jsonResponse(url, json: """
                {"id":"sr-3","type":"ingress","protocol":"6","source":"0.0.0.0/0","ports":"22","warning":"该规则面向全網开放，可能将服务器暴露于公网攻击面"}
                """)
            }
            if url.path == "/tenants/security-rules/sr-1" && req.httpMethod == "DELETE" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            }
            return self.jsonResponse(url, status: 404, json: "{}")
        }
        defer { ContractURLProtocol.handler = nil }

        let svc = TenantGovernanceBackendService(baseURL: "http://127.0.0.1:19857", client: client)
        let ingress = try await svc.fetchSecurityRules(tenantId: 1, type: "ingress")
        let egress = try await svc.fetchSecurityRules(tenantId: 1, type: "egress")
        XCTAssertTrue(capturedQueries[0].contains("tenantId=1") && capturedQueries[0].contains("type=ingress"))
        XCTAssertTrue(capturedQueries[1].contains("tenantId=1") && capturedQueries[1].contains("type=egress"))
        XCTAssertEqual(ingress.first?.direction, "ingress")
        XCTAssertEqual(egress.first?.direction, "egress")

        let added = try await svc.addSecurityRule(tenantId: 1, direction: "ingress", protocolCode: "6", sourceCidr: "0.0.0.0/0", ports: "22")
        XCTAssertNotNil(added.warning)
        XCTAssertTrue(added.warning?.contains("公网攻击面") == true)
        let updated = try await svc.fetchSecurityRules(tenantId: 1, type: "ingress")
        XCTAssertEqual(updated.first?.id, "sr-3")
        XCTAssertFalse(capturedQueries.last?.contains("refresh") == true)

        let delMsg = try await svc.deleteSecurityRule(ruleId: "sr-1", tenantId: 1)
        XCTAssertEqual(delMsg, "安全规则已删除")
    }

    // MARK: - 19. F4 实例附属 VNIC 创建（必填 ipv6CountPerVnic）与 IPv6 契约测试

    @MainActor
    func testVnicManagementContracts() async throws {
        let client = makeMockClient()
        var createBody: [String: Any] = [:]
        var readPaths: [String] = []
        ContractURLProtocol.handler = { req in
            let url = req.url!
            switch url.path {
            case "/oci/vnic/loadData", "/oci/vnic/refresh":
                XCTAssertEqual(req.httpMethod, "GET")
                XCTAssertEqual(url.query, "instanceId=ocid1.instance.1")
                readPaths.append(url.path)
                let attachments = createBody.isEmpty ? "" : #",{"vnicId":"ocid1.vnic.2"},{"vnicId":"ocid1.vnic.3"}"#
                return self.jsonResponse(url, json: """
                {
                  "success": true,
                  "data": {
                    "vnicList": [
                      {"vnicId":"ocid1.vnic.1","vnicDisplayName":"primary-0","privateIp":"10.0.0.18","publicIp":"138.2.45.142","subnetId":"ocid1.sub.1","lifecycleState":"AVAILABLE","ipv6Addresses":["2603:c020::1"],"isPrimary":true}\(attachments)
                    ]
                  }
                }
                """)
            case "/oci/vnic/create":
                createBody = self.requestBodyJSON(req)
                return self.jsonResponse(url, json: #"{"success":true,"message":"附属 VNIC 创建成功"}"#)
            case "/oci/vnic/delete", "/oci/vnic/createIpv6", "/oci/vnic/deleteIpv6", "/oci/vnic/deleteAllSecondary":
                return self.jsonResponse(url, json: #"{"success":true,"message":"操作成功"}"#)
            default:
                return self.jsonResponse(url, status: 404, json: "{}")
            }
        }
        defer { ContractURLProtocol.handler = nil }

        let svc = VnicDetailBackendService(baseURL: "http://127.0.0.1:19857", client: client)
        let data = try await svc.loadData(ociInstanceId: "ocid1.instance.1")
        XCTAssertEqual(data.totalVnicCount, 1)
        let refreshed = try await svc.refreshData(ociInstanceId: "ocid1.instance.1")
        XCTAssertEqual(refreshed.totalVnicCount, 1)
        _ = try await svc.createSecondaryVnic(ociInstanceId: "ocid1.instance.1", subnetId: "ocid1.sub.1", count: 2, ipv6CountPerVnic: 1)
        XCTAssertEqual(createBody["instanceId"] as? String, "ocid1.instance.1")
        XCTAssertEqual(createBody["subnetId"] as? String, "ocid1.sub.1")
        XCTAssertEqual(createBody["vnicCount"] as? Int, 2)
        XCTAssertEqual(createBody["ipv6CountPerVnic"] as? Int, 1)
        let updated = try await svc.loadData(ociInstanceId: "ocid1.instance.1")
        XCTAssertEqual(updated.totalVnicCount, 3)
        XCTAssertEqual(readPaths, ["/oci/vnic/loadData", "/oci/vnic/refresh", "/oci/vnic/loadData"])
        _ = try await svc.createIpv6(ociInstanceId: "ocid1.instance.1", vnicId: "ocid1.vnic.1", count: 1)
        _ = try await svc.deleteIpv6(ociInstanceId: "ocid1.instance.1", vnicId: "ocid1.vnic.1", ipv6Address: "2603:c020::1")
        _ = try await svc.deleteVnic(ociInstanceId: "ocid1.instance.1", vnicId: "ocid1.vnic.1")
        _ = try await svc.deleteAllSecondary(ociInstanceId: "ocid1.instance.1")
    }

    // MARK: - 20. F5 IAM 用户（真实 UserRes.java 字段）与 API 密钥（OciUserApiKeyResp.java）契约测试

    @MainActor
    func testTenantIamAndApiKeyContracts() async throws {
        let client = makeMockClient()
        var userCreated = false
        var keyCreated = false
        ContractURLProtocol.handler = { req in
            let url = req.url!
            switch url.path {
            case "/tenants/oracle-users":
                if req.httpMethod == "GET" {
                    XCTAssertFalse(url.query?.contains("refresh") == true)
                    let newUser = userCreated ? #",{"id":"ocid1.user.3","username":"new-bot","active":true}"# : ""
                    // 严格使用 UserRes.java 真实字段：username / domain / active / canManage / canResetPassword / canDelete
                    return self.jsonResponse(url, json: """
                    [
                      {"id":"ocid1.user.1","username":"oracleidentitycloudservice/admin@oci.test","email":"admin@oci.test","lifecycleState":"ACTIVE","domain":"oracleidentitycloudservice","active":true,"canManage":false,"canResetPassword":false,"canDelete":false},
                      {"id":"ocid1.user.2","username":"ops-bot","email":"bot@oci.test","lifecycleState":"ACTIVE","domain":"Default","active":false,"canManage":true,"canResetPassword":true,"canDelete":true}\(newUser)
                    ]
                    """)
                }
                userCreated = true
                return self.jsonResponse(url, json: #"{"username":"new-bot","email":"n@oci.test","password":"Init#Password9"}"#)
            case "/tenants/oracle-users/api-keys":
                XCTAssertFalse(url.query?.contains("refresh") == true)
                let newKey = keyCreated ? #",{"keyId":"k2","fingerprint":"dd:ee:ff","deletable":true}"# : ""
                // 严格使用 OciUserApiKeyResp.java 真实字段：currentPanelKey / deletable / protectedReason
                return self.jsonResponse(url, json: """
                {"success":true,"data":[{"keyId":"k1","fingerprint":"aa:bb:cc","lifecycleState":"ACTIVE","timeCreated":"2026-01-01 00:00:00","currentPanelKey":true,"deletable":false,"protectedReason":"当前面板正在使用该密钥，禁止吊销"}\(newKey)]}
                """)
            case "/tenants/oracle-users/api-keys/create":
                keyCreated = true
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"fingerprint":"dd:ee:ff","privateKeyPem":"-----BEGIN RSA PRIVATE KEY-----\\nTEST\\n-----END RSA PRIVATE KEY-----","generated":true}}
                """)
            case "/tenants/oracle-users/resetPassword":
                return self.jsonResponse(url, json: #"{"success":true,"data":{"password":"OneTime#Password1"}}"#)
            case "/tenants/oracle-users/credentials":
                return self.jsonResponse(url, json: """
                {"success":true,"data":{"customerSecretKeys":[{"id":"s1"}],"authTokens":[{"id":"t1"},{"id":"t2"}],"capabilities":{"canUseConsolePassword":true,"canUseApiKeys":true}}}
                """)
            default:
                return self.jsonResponse(url, json: #"{"success":true,"message":"OK"}"#)
            }
        }
        defer { ContractURLProtocol.handler = nil }

        let svc = TenantGovernanceBackendService(baseURL: "http://127.0.0.1:19857", client: client)
        let users = try await svc.fetchOracleUsers(tenantId: 1)
        XCTAssertEqual(users.count, 2)
        XCTAssertEqual(users[0].name, "oracleidentitycloudservice/admin@oci.test")
        XCTAssertTrue(users[0].isCurrentPanelUser)
        XCTAssertFalse(users[0].canDelete)
        XCTAssertEqual(users[1].name, "ops-bot")
        XCTAssertTrue(users[1].isInactive)
        XCTAssertFalse(users[1].isCurrentPanelUser)
        XCTAssertTrue(users[1].canManage && users[1].canResetPassword && users[1].canDelete)

        let createdUser = try await svc.createOracleUser(tenantId: 1, username: "new-bot", email: "n@oci.test")
        XCTAssertEqual(createdUser.password, "Init#Password9")
        let updatedUsers = try await svc.fetchOracleUsers(tenantId: 1)
        XCTAssertEqual(updatedUsers.last?.name, "new-bot")

        let keys = try await svc.fetchUserApiKeys(tenantId: 1, userId: "ocid1.user.1")
        XCTAssertEqual(keys.first?.isCurrentPanelKey, true)
        XCTAssertEqual(keys.first?.deletable, false)
        XCTAssertEqual(keys.first?.protectedReason, "当前面板正在使用该密钥，禁止吊销")

        let createdKey = try await svc.createUserApiKey(tenantId: 1, userId: "ocid1.user.1")
        XCTAssertEqual(createdKey.fingerprint, "dd:ee:ff")
        XCTAssertTrue(createdKey.privateKeyPem?.contains("BEGIN RSA PRIVATE KEY") == true)
        let updatedKeys = try await svc.fetchUserApiKeys(tenantId: 1, userId: "ocid1.user.1")
        XCTAssertEqual(updatedKeys.map(\.fingerprint), ["aa:bb:cc", "dd:ee:ff"])
        let pwd = try await svc.resetOracleUserPassword(tenantId: 1, userId: "ocid1.user.2", userName: "ops-bot")
        XCTAssertEqual(pwd, "OneTime#Password1")
        let creds = try await svc.fetchUserCredentialsSummary(tenantId: 1, userId: "ocid1.user.1")
        XCTAssertEqual(creds.secretKeysCount, 1)
        XCTAssertEqual(creds.authTokensCount, 2)
    }

    // MARK: - 21. F6 租户改名（defName）与验证码安全导出（X-Verify-Code Header）真实契约测试

    @MainActor
    func testTenantMaintenanceAndExportContracts() async throws {
        let client = makeMockClient()
        var renameBody: [String: Any] = [:]
        var exportVerifyHeader: String?
        var exportQuery: String?
        ContractURLProtocol.handler = { req in
            let url = req.url!
            switch url.path {
            case "/tenants/updateCustomName":
                renameBody = self.requestBodyJSON(req)
                return self.jsonResponse(url, json: #"{"success":true,"message":"更新成功"}"#)
            case "/tenants/syncOci":
                return self.jsonResponse(url, json: #"{"status":"success"}"#)
            case "/tenants/checkStatus":
                return self.jsonResponse(url, json: #"{"success":true,"message":"租户正常"}"#)
            case "/tenants/verify/sendExportCode":
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
            case "/tenants/exportByTenant":
                exportVerifyHeader = req.value(forHTTPHeaderField: "X-Verify-Code")
                exportQuery = url.query
                let resp = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: [
                        "Content-Type": "application/octet-stream",
                        "Content-Disposition": "attachment; filename=\"tenant-tokyo.json\""
                    ]
                )!
                return (resp, Data("{\"tenant\":\"tokyo\"}".utf8))
            case "/tenants/deleteApi":
                return self.jsonResponse(url, json: #"{"success":true,"message":"租户已删除"}"#)
            default:
                return self.jsonResponse(url, status: 404, json: "{}")
            }
        }

        let svc = TenantGovernanceBackendService(baseURL: "http://127.0.0.1:19857", client: client)
        let renameMsg = try await svc.updateCustomName(tenantId: 1, customName: "东京新别名")
        XCTAssertEqual(renameBody["defName"] as? String, "东京新别名")
        XCTAssertNil(renameBody["customName"])
        XCTAssertEqual(renameMsg, "更新成功")

        let syncMsg = try await svc.syncTenantInstances(tenantId: 1)
        let statusMsg = try await svc.checkAccountStatus(tenantId: 1)
        let codeMsg = try await svc.sendExportVerificationCode()
        XCTAssertFalse(syncMsg.isEmpty)
        XCTAssertEqual(statusMsg, "租户正常")
        XCTAssertTrue(codeMsg.contains("验证码"))

        let exported = try await svc.exportTenantConfig(tenantId: 1, verifyCode: "886622")
        XCTAssertEqual(exportVerifyHeader, "886622")
        XCTAssertEqual(exportQuery, "id=1")
        XCTAssertEqual(exported.fileName, "tenant-tokyo.json")
        XCTAssertTrue(String(data: exported.data, encoding: .utf8)?.contains("tokyo") == true)
        let deleteMsg = try await svc.deleteTenant(tenantId: 1)
        XCTAssertEqual(deleteMsg, "租户已删除")
    }

    // MARK: - 22. F7 极速开机预设与真实镜像 DTO（ImageInfoRes.imageId）解析测试

    @MainActor
    func testQuickBootPresetPayload() async throws {
        let client = makeMockClient()
        ContractURLProtocol.handler = { req in
            let url = req.url!
            if url.path == "/tenants/querySystemImages" {
                // 严格使用后端 ImageInfoRes.java 真实字段 imageId（非 id）
                return self.jsonResponse(url, json: """
                {"success":true,"data":[{"cloudType":1,"imageId":"ocid1.image.oc1.sin.ubuntu2404","operatingSystem":"Canonical Ubuntu","operatingSystemVersion":"24.04","architecture":"ARM","alwaysFreeEligible":true}]}
                """)
            }
            return self.jsonResponse(url, status: 404, json: "{}")
        }

        let bootSvc = BootBackendService(baseURL: "http://127.0.0.1:19857", client: client)
        let images = try await bootSvc.querySystemImages(tenantId: 88, shapeType: "ARM")
        XCTAssertEqual(images.count, 1)
        XCTAssertEqual(images[0].id, "ocid1.image.oc1.sin.ubuntu2404")
        XCTAssertEqual(images[0].operatingSystem, "Canonical Ubuntu")
        XCTAssertEqual(images[0].operatingSystemVersion, "24.04")

        let armPreset = QuickBootSheet.Preset.armFull
        XCTAssertEqual(armPreset.shape, .a1Flex)
        XCTAssertEqual(armPreset.ocpu, 4)
        XCTAssertEqual(armPreset.memoryGB, 24)
        XCTAssertEqual(armPreset.diskGB, 50)
        let armEst = BootCreateValidator.evaluate(shape: armPreset.shape, ocpu: armPreset.ocpu, memoryGB: armPreset.memoryGB, bootVolumeGB: armPreset.diskGB)
        XCTAssertTrue(armEst.isAlwaysFree)

        let amdPreset = QuickBootSheet.Preset.amdMicro
        XCTAssertEqual(amdPreset.shape, .e2Micro)
        XCTAssertEqual(amdPreset.ocpu, 1)
        XCTAssertEqual(amdPreset.memoryGB, 1)
        XCTAssertEqual(amdPreset.diskGB, 50)
        let amdEst = BootCreateValidator.evaluate(shape: amdPreset.shape, ocpu: amdPreset.ocpu, memoryGB: amdPreset.memoryGB, bootVolumeGB: amdPreset.diskGB)
        XCTAssertTrue(amdEst.isAlwaysFree)
    }

    // MARK: - 23. R01 非托管模式当前面板用户保护 & R06 后端中文区域名规范还原回归测试

    @MainActor
    func testNonManagedPanelUserProtectionAndCanonicalRegionCodes() async throws {
        let client = makeMockClient()
        ContractURLProtocol.handler = { req in
            let url = req.url!
            switch url.path {
            case "/tenants/list/json":
                // 后端 Tenant.tenantId 即当前面板 API 用户 OCID，region 可能为中文
                return self.jsonResponse(url, json: """
                {"content":[{"id":10,"defName":"sg-main","region":"新加坡","tenantId":"ocid1.user.oc1..paneluser01","isActive":true}]}
                """)
            case "/tenants/oracle-users":
                // 非托管模式下后端返回全 true 权限且旧版不带 currentPanelUser
                return self.jsonResponse(url, json: """
                [
                  {"id":"ocid1.user.oc1..paneluser01","username":"admin@sg.test","email":"admin@sg.test","lifecycleState":"ACTIVE","domain":"Default","active":true,"canManage":true,"canResetPassword":true,"canDelete":true},
                  {"id":"ocid1.user.oc1..other02","username":"sub-user","email":"sub@sg.test","lifecycleState":"ACTIVE","domain":"Default","active":true,"canManage":true,"canResetPassword":true,"canDelete":true}
                ]
                """)
            case "/tenants/regionList/json":
                // 真实后端 TenantServiceImpl.regionList 不带 regionEn，直接将 region 置为中文
                return self.jsonResponse(url, json: """
                [{"id":10,"region":"圣何塞","isHomeRegion":true},{"id":88,"region":"首尔","isHomeRegion":false}]
                """)
            default:
                return self.jsonResponse(url, status: 404, json: "{}")
            }
        }

        let tSvc = TenantsBackendService(baseURL: "http://127.0.0.1:9856", client: client)
        let tenants = try await tSvc.list()
        XCTAssertEqual(tenants.count, 1)
        XCTAssertEqual(tenants[0].apiUserOcid, "ocid1.user.oc1..paneluser01")
        XCTAssertEqual(tenants[0].regionCode, "ap-singapore-1")

        let gSvc = TenantGovernanceBackendService(baseURL: "http://127.0.0.1:9856", client: client)
        let users = try await gSvc.fetchOracleUsers(tenantId: 10, panelUserOcid: tenants[0].apiUserOcid)
        XCTAssertEqual(users.count, 2)
        // 当前面板用户即使在非托管模式全 true 响应下也必须受保护，禁止禁用/删除/重置密码
        XCTAssertTrue(users[0].isCurrentPanelUser)
        XCTAssertFalse(users[0].canManage)
        XCTAssertFalse(users[0].canResetPassword)
        XCTAssertFalse(users[0].canDelete)
        // 非当前用户保持正常权限
        XCTAssertFalse(users[1].isCurrentPanelUser)
        XCTAssertTrue(users[1].canManage && users[1].canResetPassword && users[1].canDelete)

        // R06：无 regionEn 时仍将中文“圣何塞 / 首尔”还原为标准 OCI 区域代码
        let regions = try await gSvc.fetchTenantRegions(tenantId: 10)
        XCTAssertEqual(regions.count, 2)
        XCTAssertEqual(regions[0].regionCode, "us-sanjose-1")
        XCTAssertEqual(regions[0].regionName, "圣何塞")
        XCTAssertEqual(regions[1].id, 88)
        XCTAssertEqual(regions[1].regionCode, "ap-seoul-1")
        XCTAssertEqual(regions[1].regionName, "首尔")
    }
}
