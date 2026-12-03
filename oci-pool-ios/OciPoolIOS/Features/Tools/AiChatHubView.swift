import SwiftUI
import UIKit

/// 13 · AI 对话与 OCI AI 模型管理（覆盖 aiChat 与 ai 两个真实模块）
struct AiChatHubView: View {
    enum Tab: String, CaseIterable, Hashable {
        case chat = "AI 对话"
        case models = "OCI AI 模型管理"
    }

    let session: AppSession
    let palette: AppPalette

    @State private var tab: Tab = .chat
    @State private var selectedModel: String = "meta.llama-3.3-70b-instruct"
    @State private var inputText: String = ""
    @State private var aiWS = OciWebSocketClient()
    @State private var wsConnected: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                OciSegmentedControl(
                    items: Tab.allCases,
                    selection: $tab,
                    title: { $0.rawValue },
                    icon: { $0 == .chat ? "bubble.left" : "cpu" },
                    palette: palette
                )

                if tab == .chat {
                    let enabledModels = session.aiModels.filter(\.enabled)
                    OciSelectField(
                        title: "切换对话模型",
                        selectedValue: selectedModel,
                        options: enabledModels.map { m in
                            OciSelectOption(
                                id: m.id,
                                title: m.id,
                                subtitle: m.contextLabel,
                                systemImage: "cpu",
                                badge: m.vendor.isEmpty ? nil : m.vendor
                            )
                        },
                        palette: palette,
                        placeholder: "请选择 AI 模型",
                        backgroundColor: palette.card,
                        onSelect: { selectedModel = $0 }
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            ScrollView {
                VStack(spacing: 12) {
                    if tab == .chat {
                        ForEach(session.aiMessages) { msg in
                            if msg.isUser {
                                HStack {
                                    Spacer(minLength: 44)
                                    Text(L(msg.content))
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(palette.onAccent)
                                        .padding(13)
                                        .background(palette.accent)
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                            } else {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "bubble.left")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .frame(width: 30, height: 30)
                                        .background(palette.accentSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(palette.accentBorder, lineWidth: 1))

                                    OciCard(palette: palette, padding: 13) {
                                        VStack(alignment: .leading, spacing: 9) {
                                            Text(L(msg.content))
                                                .font(.system(size: 13))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineSpacing(3)
                                            Divider().overlay(palette.border)
                                            HStack {
                                                Text(L(msg.latencyText ?? "OCI GenAI"))
                                                    .font(.system(size: 11, design: .monospaced))
                                                    .foregroundStyle(palette.textTertiary)
                                                Spacer()
                                                Button {
                                                    UIPasteboard.general.string = msg.content
                                                    session.toast.show("已复制 AI 回复")
                                                } label: {
                                                    Label(L("复制"), systemImage: "doc.on.doc")
                                                        .font(.system(size: 11.5))
                                                        .foregroundStyle(palette.textSecondary)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 当前租户已启用模型快捷启停卡
                        OciSectionHeader(title: "当前租户已启用模型（OCI AI 管理）", trailingText: "全部模型 ›", trailingAction: { tab = .models }, palette: palette)
                        modelsCard(limit: 2)
                    } else {
                        OciSectionHeader(
                            title: "OCI GenAI 模型启停与配额",
                            trailingText: session.tenants.first?.name ?? "未绑定租户",
                            palette: palette
                        )
                        modelsCard(limit: nil)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }

            // 底部发送栏
            if tab == .chat {
                HStack(spacing: 8) {
                    Button {
                        if session.isDemoMode {
                            session.aiMessages = DemoDataCatalog.aiMessages
                        } else {
                            session.aiMessages = []
                        }
                        session.toast.show("已重置对话上下文")
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 14))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 36, height: 36)
                            .background(palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("清空对话"))

                    TextField(L("输入消息，与 OCI GenAI 模型对话..."), text: $inputText)
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.textPrimary)

                    Button {
                        let q = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !q.isEmpty else { return }
                        session.aiMessages.append(AiMessageItem(isUser: true, content: q, latencyText: nil))
                        inputText = ""
                        if session.isDemoMode {
                            session.aiMessages.append(AiMessageItem(
                                isUser: false,
                                content: "已收到请求（模型：\(selectedModel)）。连接真实远程后端后将通过 /ws/aiChat 流式返回。",
                                latencyText: "演示回复 · 0.6s"
                            ))
                        } else if wsConnected, let tenantId = session.tenants.first?.id {
                            aiWS.sendJSON([
                                "type": "chat",
                                "message": q,
                                "modelId": selectedModel,
                                "tenantId": "\(tenantId)",
                                "useHistory": true
                            ])
                        } else {
                            session.toast.show("AI WebSocket (/ws/aiChat) 尚未就绪，正在重连…", isError: true)
                            connectAiWS()
                        }
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.onAccent)
                            .frame(width: 36, height: 36)
                            .background(palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("发送消息"))
                }
                .padding(8)
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(palette.border, lineWidth: 1))
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("AI 对话与模型"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await session.loadAiToolsData()
            if let first = session.aiModels.first(where: \.enabled)?.id {
                selectedModel = first
            }
            if !session.isDemoMode {
                connectAiWS()
            }
        }
        .onDisappear {
            aiWS.disconnect(silent: true)
        }
    }

    private func connectAiWS() {
        guard !session.isDemoMode, let tenantId = session.tenants.first?.id else { return }
        aiWS.onState = { state in
            switch state {
            case .open:
                aiWS.sendJSON([
                    "type": "init",
                    "tenant": ["tenantId": "\(tenantId)", "modelId": selectedModel]
                ])
            case .closed:
                wsConnected = false
            default:
                break
            }
        }
        aiWS.onText = { text in
            guard let obj = JSONParse.object(Data(text.utf8)) else { return }
            let type = JSONParse.string(obj["type"])
            if type == "init" {
                wsConnected = JSONParse.string(obj["status"]) != "error"
            } else if type == "chat", JSONParse.string(obj["role"]) == "assistant" {
                let msg = JSONParse.string(obj["message"])
                guard !msg.isEmpty else { return }
                let isChunk = JSONParse.bool(obj["isChunk"])
                if isChunk, let last = session.aiMessages.last, !last.isUser, last.latencyText == "生成中…" {
                    session.aiMessages[session.aiMessages.count - 1].content += msg
                } else {
                    session.aiMessages.append(AiMessageItem(isUser: false, content: msg, latencyText: isChunk ? "生成中…" : "流式完成"))
                }
            } else if type == "chat_end" {
                if let last = session.aiMessages.last, !last.isUser {
                    session.aiMessages[session.aiMessages.count - 1].latencyText = "流式输出完成"
                }
            } else if type == "error" {
                session.toast.show(JSONParse.nonEmptyString(obj["message"]) ?? "AI 响应失败", isError: true)
            }
        }
        aiWS.connect(baseURL: session.serverURL, path: "/ws/aiChat", apiClient: session.apiClient)
    }

    private func modelsCard(limit: Int?) -> some View {
        let count = limit.map { min($0, session.aiModels.count) } ?? session.aiModels.count
        return OciCard(palette: palette, padding: 0) {
            VStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { idx in
                    let model = session.aiModels[idx]
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L(model.id))
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Text(L("\(model.vendor) · \(model.contextLabel)"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        Toggle(L(model.id), isOn: Binding(
                            get: { session.aiModels[idx].enabled },
                            set: { val in
                                session.aiModels[idx].enabled = val
                                if session.isDemoMode {
                                    session.toast.show("\(model.id) \(val ? "已启用" : "已停用")")
                                } else {
                                    Task {
                                        let svc = AiBackendService(baseURL: session.serverURL, client: session.apiClient)
                                        do {
                                            let msg = try await svc.toggleTelegramAiConfig(modelId: model.id, enabled: val)
                                            session.toast.show(msg)
                                        } catch {
                                            session.toast.show(error.localizedDescription, isError: true)
                                        }
                                    }
                                }
                            }
                        ))
                        .labelsHidden()
                        .tint(palette.success)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    if idx < count - 1 {
                        Divider().overlay(palette.border)
                    }
                }
            }
        }
    }
}
