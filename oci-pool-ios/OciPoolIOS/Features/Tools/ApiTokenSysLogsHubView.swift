import SwiftUI
import UIKit

/// 20 · API Token 与系统守护日志页（OpenAPI v1 接入令牌 + 服务端系统日志追踪）
struct ApiTokenSysLogsHubView: View {
    enum Tab: String, CaseIterable, Hashable {
        case token = "API Token"
        case sysLogs = "系统守护日志"
    }

    let session: AppSession
    let palette: AppPalette

    @State private var tab: Tab

    init(session: AppSession, palette: AppPalette, initialTab: Tab = .token) {
        self.session = session
        self.palette = palette
        _tab = State(initialValue: initialTab)
    }
    @State private var revealToken: Bool = false
    @State private var showOpenApiSheet: Bool = false
    @State private var openApiSpec: ApiTokenSysLogsBackendService.OpenApiSpecSnapshot? = nil
    @State private var openApiInitialToken: String = ""
    @State private var isLoadingSpec: Bool = false
    @State private var isGeneratingToken: Bool = false

    private var isInitialTokenLoading: Bool {
        session.isInitialLoading(.apiTokenLogs) && session.apiTokens.isEmpty
    }

    private var isInitialLogsLoading: Bool {
        session.isInitialLoading(.apiTokenLogs) && session.systemLogs.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OciSegmentedControl(
                    items: Tab.allCases,
                    selection: $tab,
                    title: { $0.rawValue },
                    icon: { $0 == .token ? "key" : "doc.text" },
                    palette: palette
                )

                if tab == .token {
                    // 开发者接入令牌（OpenAPI v1）
                    OciSectionHeader(title: "开发者接入令牌 (OpenAPI v1)", trailingText: isGeneratingToken ? "生成中…" : "+ 新建令牌", trailingAction: {
                        guard !isGeneratingToken else { return }
                        if session.isDemoMode {
                            session.toast.show("已创建新的 OpenAPI v1 接入令牌")
                        } else {
                            Task {
                                isGeneratingToken = true
                                defer { isGeneratingToken = false }
                                let svc = ApiTokenSysLogsBackendService(baseURL: session.serverURL, client: session.apiClient)
                                do {
                                    let token = try await svc.generateApiToken()
                                    session.apiTokens = [token]
                                    session.toast.show("已生成新 API Token")
                                } catch {
                                    session.toast.show(error.localizedDescription, isError: true)
                                }
                            }
                        }
                    }, palette: palette)

                if isInitialTokenLoading {
                    OciSkeletonCardList(count: 1, lineCount: 2, showActionRow: true, palette: palette)
                } else if let token = session.apiTokens.first {
                    OciCard(palette: palette, padding: 14) {
                        VStack(spacing: 11) {
                            HStack(spacing: 10) {
                                Image(systemName: "key")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(palette.violet)
                                    .frame(width: 38, height: 38)
                                    .background(palette.violetSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L(token.name))
                                        .font(.system(size: 14.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                    Text(L("创建于 \(token.createdAt) · \(token.expiryLabel)"))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Spacer()
                                StatusPill(text: "已启用", tone: .success, palette: palette)
                            }

                            OciRecessedBox(palette: palette, padding: 11) {
                                HStack {
                                    Text(L(revealToken ? token.fullToken : token.maskedToken))
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button {
                                        revealToken.toggle()
                                    } label: {
                                        Image(systemName: revealToken ? "eye.slash" : "eye")
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(L(revealToken ? "隐藏令牌" : "显示令牌"))

                                    Button {
                                        UIPasteboard.general.string = token.fullToken
                                        session.toast.show("已复制 API Token")
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                            .foregroundStyle(palette.accent)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.leading, 8)
                                    .accessibilityLabel(L("复制 API Token"))
                                }
                            }

                            HStack(spacing: 9) {
                                Button {
                                    let tok = token.fullToken.isEmpty ? "<YOUR_API_TOKEN>" : token.fullToken
                                    let base = RemoteServerStore.normalizeURL(session.serverURL)
                                    let cmd = "curl -sS -H \"Authorization: Bearer \(tok)\" \"\(base)/oci-pool/open-api/v1/models\""
                                    UIPasteboard.general.string = cmd
                                    openApiInitialToken = tok
                                    showOpenApiSheet = true
                                    session.toast.show("已复制 OpenAPI v1 cURL 示例")
                                    Task { await loadOpenApiSpec(copyJSON: false) }
                                } label: {
                                    Label(L("查看 cURL 示例"), systemImage: "chevron.left.forwardslash.chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(palette.tile)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    openApiInitialToken = token.fullToken
                                    showOpenApiSheet = true
                                    Task { await loadOpenApiSpec(copyJSON: true) }
                                } label: {
                                    Label(L(isLoadingSpec ? "拉取中…" : "导出 OpenAPI JSON"), systemImage: "arrow.down.to.line")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .background(palette.tile)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    OciCard(palette: palette, padding: 16) {
                        VStack(spacing: 10) {
                            Image(systemName: "key.slash")
                                .font(.system(size: 24))
                                .foregroundStyle(palette.textTertiary)
                            Text(L("尚未生成 OpenAPI v1 接入令牌"))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Text(L("点击右上角「生成 Token」即可签发 Bearer 令牌，供第三方客户端或自动化脚本安全调用 AI 与存储开放接口。"))
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textSecondary)
                                .multilineTextAlignment(.center)
                            Button {
                                openApiInitialToken = ""
                                showOpenApiSheet = true
                                Task { await loadOpenApiSpec(copyJSON: false) }
                            } label: {
                                Label(L("查看 OpenAPI 3.0 接入文档"), systemImage: "doc.text.magnifyingglass")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 14)
                                    .frame(height: 36)
                                    .background(palette.accentSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                }
                }

                if tab == .sysLogs {
                    // 服务端系统日志
                    OciSectionHeader(title: "服务端系统日志", systemImage: "doc.text", trailingText: "刷新日志", trailingAction: {
                        Task { await session.loadApiTokenSysLogsData() }
                    }, palette: palette)

                    VStack(spacing: 0) {
                        HStack {
                            Text(L("logs/application.log · \(session.systemLogs.count) 条"))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(palette.terminalMuted)
                            Spacer()
                            HStack(spacing: 5) {
                                Circle().fill(Color(hex: "4ae390")).frame(width: 6, height: 6)
                                Text(L("实时追踪"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color(hex: "4ae390"))
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(palette.terminalHeaderBg)

                        if isInitialLogsLoading {
                            VStack(alignment: .leading, spacing: 11) {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(Color(hex: "4ae390"))
                                    Text(L("正在拉取服务端系统守护日志…"))
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundStyle(palette.terminalText)
                                }
                                ForEach(0..<5, id: \.self) { idx in
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.white.opacity(0.09))
                                        .frame(maxWidth: idx.isMultiple(of: 2) ? .infinity : 220, maxHeight: 11)
                                        .ociSkeletonPulse()
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.terminalBg)
                        } else if session.systemLogs.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "doc.text")
                                    .font(.system(size: 20))
                                    .foregroundStyle(palette.terminalMuted)
                                Text(L("暂无系统运行日志"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.terminalText)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                            .background(palette.terminalBg)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(session.systemLogs) { entry in
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(spacing: 7) {
                                            Text(L(entry.timestamp))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(palette.terminalMuted)
                                            Text(L(entry.level.rawValue))
                                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                .foregroundStyle(entry.level == .error ? Color(hex: "f26d6d") : (entry.level == .warn ? Color(hex: "f0a34b") : Color(hex: "5b8def")))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(entry.level == .error ? Color(hex: "2c1416") : (entry.level == .warn ? Color(hex: "291c0e") : Color(hex: "112238")))
                                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                            Text(L(entry.source))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(palette.terminalMuted)
                                                .lineLimit(1)
                                            Spacer()
                                        }
                                        Text(L(entry.message))
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(palette.terminalText)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    Divider().overlay(Color.white.opacity(0.08))
                                }
                            }
                            .background(palette.terminalBg)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.terminalBorder, lineWidth: 1))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("API Token 与系统日志"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("生成 Token")) {
                    if session.isDemoMode {
                        session.toast.show("演示模式：已生成 OpenAPI v1 接入令牌")
                    } else {
                        Task {
                            let svc = ApiTokenSysLogsBackendService(baseURL: session.serverURL, client: session.apiClient)
                            do {
                                let token = try await svc.generateApiToken()
                                session.apiTokens = [token]
                                session.toast.show("已生成新 API Token")
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    }
                }
                .font(.system(size: 12.5, weight: .semibold))
            }
        }
        .sheet(isPresented: $showOpenApiSheet) {
            OpenApiDocSheet(
                baseURL: session.serverURL,
                token: openApiInitialToken,
                spec: openApiSpec,
                isLoading: isLoadingSpec,
                session: session,
                palette: palette
            )
        }
        .task {
            await session.loadApiTokenSysLogsData()
            session.startSystemLogStream()
        }
        .onDisappear {
            session.stopSystemLogStream()
        }
        .refreshable {
            await session.loadApiTokenSysLogsData()
        }
    }

    private func loadOpenApiSpec(copyJSON: Bool) async {
        if session.isDemoMode {
            let demoSpec = ApiTokenSysLogsBackendService.OpenApiSpecSnapshot(
                title: "OCI Pool Manager Open API",
                version: "1.0.0",
                endpoints: [
                    .init(method: "GET", path: "/oci-pool/open-api/v1/models", summary: "获取兼容 OpenAI 标准模型列表", group: "AI", sampleBody: nil),
                    .init(method: "POST", path: "/oci-pool/open-api/v1/chat/completions", summary: "OpenAI 兼容对话补全", group: "AI", sampleBody: "{\"model\":\"meta.llama-3.3-70b-instruct\",\"messages\":[{\"role\":\"user\",\"content\":\"Ping\"}]}")
                ],
                prettyJSON: "{\"openapi\":\"3.0.3\",\"info\":{\"title\":\"OCI Pool Manager Open API\",\"version\":\"1.0.0\"}}"
            )
            openApiSpec = demoSpec
            if copyJSON {
                UIPasteboard.general.string = demoSpec.prettyJSON
                session.toast.show("已复制 OpenAPI 3.0.3 JSON 规范")
            }
            return
        }
        isLoadingSpec = true
        defer { isLoadingSpec = false }
        let svc = ApiTokenSysLogsBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let spec = try await svc.fetchOpenApiSpec()
            openApiSpec = spec
            if copyJSON {
                UIPasteboard.general.string = spec.prettyJSON
                session.toast.show("已拉取并复制 OpenAPI 3.0.3 JSON 规范（\(spec.endpoints.count) 个接口）")
            }
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }
}

/// OpenAPI 3.0.3 实时规范与 cURL 示例弹窗（直连 GET /api/system/openApiSpec）
private struct OpenApiDocSheet: View {
    let baseURL: String
    let token: String
    let spec: ApiTokenSysLogsBackendService.OpenApiSpecSnapshot?
    let isLoading: Bool
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss

    private var curlExample: String {
        let tok = token.isEmpty ? "<YOUR_API_TOKEN>" : token
        let root = RemoteServerStore.normalizeURL(baseURL)
        return "curl -sS -H \"Authorization: Bearer \(tok)\" \\\n  \"\(root)/oci-pool/open-api/v1/models\""
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(L("cURL 快速调用示例"))
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                Button(L("复制")) {
                                    UIPasteboard.general.string = curlExample
                                    session.toast.show("已复制 cURL 命令")
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .buttonStyle(.plain)
                            }
                            Text(L(curlExample))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(palette.recessed)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .textSelection(.enabled)
                        }
                    }

                    if let spec {
                        OciCard(palette: palette) {
                            VStack(alignment: .leading, spacing: 9) {
                                HStack {
                                    Text(L("\(spec.title) · v\(spec.version)"))
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    Button(L("复制 JSON")) {
                                        UIPasteboard.general.string = spec.prettyJSON
                                        session.toast.show("已复制完整 OpenAPI JSON")
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .buttonStyle(.plain)
                                }
                                ForEach(spec.endpoints) { ep in
                                    OciRecessedBox(palette: palette, padding: 9) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                StatusPill(text: ep.method, tone: ep.method == "POST" ? .accent : .teal, palette: palette, mono: true)
                                                Text(L(ep.path))
                                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(palette.textPrimary)
                                                    .lineLimit(1)
                                            }
                                            if !ep.summary.isEmpty {
                                                Text(L(ep.summary))
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(palette.textSecondary)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } else if isLoading {
                        ProgressView(L("正在拉取 OpenAPI 3.0.3 规范…"))
                            .padding(.vertical, 20)
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("OpenAPI v1 接入文档"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
