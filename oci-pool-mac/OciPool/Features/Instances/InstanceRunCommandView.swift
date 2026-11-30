import SwiftUI
import AppKit

/// OCI Run Command 单条执行记录模型
struct RunCommandExecutionItem: Identifiable, Equatable {
    var id: String { commandId }
    var commandId: String
    var instanceId: String
    var displayName: String
    var deliveryState: String
    var lifecycleState: String
    var timeCreated: String
    var timeUpdated: String
    var exitCode: Int?
    var message: String
    var outputText: String

    var isRunning: Bool {
        let s = lifecycleState.uppercased()
        return s == "ACCEPTED" || s == "IN_PROGRESS"
    }
}

/// OCI Run Command 网络服务，对接 `/api/oci/run-command/*`
struct RunCommandService {
    let baseURL: String
    private let client = APIClient.shared

    func listExecutions(instanceId: String, limit: Int = 20) async throws -> (canExecute: Bool, items: [RunCommandExecutionItem]) {
        let url = try client.makeURL(baseURL, path: "/api/oci/run-command/executions", query: [
            "instanceId": instanceId,
            "limit": "\(limit)"
        ])
        let raw = try await client.getJSON(url)
        let d = try unwrapDict(raw, fallback: "查询远程命令历史失败")
        let canExec = d["canExecute"] as? Bool ?? true
        let arr = d["executions"] as? [[String: Any]] ?? []
        return (canExec, arr.map(parseExecution))
    }

    func getExecution(instanceId: String, commandId: String) async throws -> RunCommandExecutionItem {
        let url = try client.makeURL(baseURL, path: "/api/oci/run-command/execution", query: [
            "instanceId": instanceId,
            "commandId": commandId
        ])
        let raw = try await client.getJSON(url)
        let d = try unwrapDict(raw, fallback: "查询命令执行输出失败")
        return parseExecution(d)
    }

    func execute(instanceId: String, displayName: String, scriptText: String, timeoutSeconds: Int) async throws -> String {
        let url = try client.makeURL(baseURL, path: "/api/oci/run-command/execute")
        let raw = try await client.postJSON(url, body: [
            "instanceId": instanceId,
            "displayName": displayName,
            "scriptText": scriptText,
            "timeoutSeconds": timeoutSeconds
        ])
        let d = try unwrapDict(raw, fallback: "下发远程命令失败")
        return str(d["commandId"])
    }

    func cancel(instanceId: String, commandId: String) async throws {
        let url = try client.makeURL(baseURL, path: "/api/oci/run-command/cancel")
        let raw = try await client.postJSON(url, body: [
            "instanceId": instanceId,
            "commandId": commandId
        ])
        guard let obj = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            throw APIError.serverMessage("取消命令失败")
        }
        if let ok = obj["success"] as? Bool, !ok {
            let msg = str(obj["message"]).isEmpty ? str(obj["msg"]) : str(obj["message"])
            throw APIError.serverMessage(msg.isEmpty ? "取消命令失败" : msg)
        }
    }

    private func unwrapDict(_ raw: Data, fallback: String) throws -> [String: Any] {
        guard let obj = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            throw APIError.serverMessage(fallback)
        }
        if let ok = obj["success"] as? Bool, !ok {
            let msg = str(obj["message"]).isEmpty ? str(obj["msg"]) : str(obj["message"])
            throw APIError.serverMessage(msg.isEmpty ? fallback : msg)
        }
        return (obj["data"] as? [String: Any]) ?? obj
    }

    private func parseExecution(_ d: [String: Any]) -> RunCommandExecutionItem {
        let exitCode: Int? = (d["exitCode"] as? NSNumber)?.intValue
        return RunCommandExecutionItem(
            commandId: str(d["commandId"]),
            instanceId: str(d["instanceId"]),
            displayName: str(d["displayName"]),
            deliveryState: str(d["deliveryState"]),
            lifecycleState: str(d["lifecycleState"]),
            timeCreated: str(d["timeCreated"]),
            timeUpdated: str(d["timeUpdated"]),
            exitCode: exitCode,
            message: str(d["message"]),
            outputText: str(d["outputText"])
        )
    }

    private func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }
}

/// 原生实例 OCI Run Command 免 SSH 远程命令工作台
struct InstanceRunCommandView: View {
    let item: InstanceItem
    let onBack: () -> Void

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var appearance: AppearanceController

    @State private var loading = false
    @State private var errorText: String?
    @State private var canExecute = true
    @State private var executions: [RunCommandExecutionItem] = []
    @State private var selectedId = ""
    @State private var detail: RunCommandExecutionItem?
    @State private var detailLoading = false

    @State private var displayName = "quick-check"
    @State private var timeoutText = "120"
    @State private var scriptText = "uptime && free -h"
    @State private var submitting = false
    @State private var cancelling = false
    @State private var pollTask: Task<Void, Never>?

    private var dark: Bool { appearance.isDarkEffective }
    private var instanceKey: String { item.id.isEmpty ? item.instanceId : item.id }
    private var service: RunCommandService { RunCommandService(baseURL: session.serverURL) }

    private let presets: [(String, String, String)] = [
        ("系统负载", "check-uptime", "uptime && free -h"),
        ("磁盘空间", "check-disk", "df -h"),
        ("监听端口", "check-ports", "ss -tulpn || netstat -tulpn"),
        ("系统日志", "tail-journal", "journalctl -n 40 --no-pager"),
        ("Agent 状态", "check-agent", "systemctl status oracle-cloud-agent --no-pager")
    ]

    var body: some View {
        PageScaffold(
            title: "OCI Run Command · \(item.displayName)",
            subtitle: "免 SSH / 免开 22 端口 · 基于 Oracle Cloud Agent 远程执行 Shell 脚本",
            systemImage: "play.circle",
            iconColor: AppTheme.cyan,
            toolbar: {
                HStack(spacing: 8) {
                    AppButton(title: "返回实例列表", systemImage: "arrow.left", kind: .secondary) {
                        stopPolling()
                        onBack()
                    }
                    AppButton(title: "刷新历史", systemImage: "arrow.clockwise", kind: .secondary, isLoading: loading) {
                        Task { await loadExecutions() }
                    }
                }
            },
            content: {
                VStack(spacing: 12) {
                    if let err = errorText, !err.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(err).font(.system(size: 12))
                            Spacer()
                        }
                        .foregroundColor(AppTheme.danger)
                        .padding(10)
                        .background(AppTheme.dangerSoft(dark))
                        .cornerRadius(8)
                    }

                    composerCard

                    HStack(alignment: .top, spacing: 12) {
                        historyListCard
                            .frame(width: 260)
                        outputTerminalCard
                            .frame(minWidth: 0, maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear { Task { await loadExecutions() } }
        .onDisappear { stopPolling() }
    }

    private var composerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(L("快捷脚本"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppTheme.textTertiary(dark))
                ForEach(Array(presets.enumerated()), id: \.offset) { _, p in
                    Button(action: {
                        displayName = p.1
                        scriptText = p.2
                    }) {
                        Text(L(p.0))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(AppTheme.navIcon(dark))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(AppTheme.bg3(dark))
                            .overlay(RoundedRectangle(cornerRadius: 999).stroke(AppTheme.border(dark), lineWidth: 1))
                            .cornerRadius(999)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                Spacer()
                AppTextField(text: $displayName, placeholder: "任务名称")
                    .frame(width: 130)
                AppTextField(text: $timeoutText, placeholder: "120")
                    .frame(width: 64)
                Text(L("秒")).font(.system(size: 11)).foregroundColor(AppTheme.textTertiary(dark))
            }

            TextEditor(text: $scriptText)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 84)
                .padding(6)
                .background(AppTheme.bg3(dark))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.border(dark), lineWidth: 1))
                .cornerRadius(6)

            HStack {
                Text(L(canExecute ? "目标实例需处于 RUNNING 且已启用 Compute Instance Run Command 插件" : "当前受管租户无执行权限（仅可查看历史）"))
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.textTertiary(dark))
                Spacer()
                AppButton(title: "执行命令", systemImage: "play.fill", kind: .primary, isLoading: submitting) {
                    Task { await runScript() }
                }
                .disabled(!canExecute || scriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    private var historyListCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("执行历史")).font(.system(size: 12, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                Spacer()
                Text("\(executions.count)").font(.system(size: 11, design: .monospaced)).foregroundColor(AppTheme.textTertiary(dark))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark)), alignment: .bottom)

            if executions.isEmpty {
                VStack {
                    Spacer()
                    Text(L(loading ? "正在加载…" : "暂无执行历史"))
                        .font(.system(size: 12)).foregroundColor(AppTheme.textTertiary(dark))
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(executions) { exec in
                            let active = exec.commandId == selectedId
                            Button(action: {
                                selectedId = exec.commandId
                                Task { await loadDetail(exec.commandId) }
                            }) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(exec.displayName.isEmpty ? "unnamed" : exec.displayName)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(active ? AppTheme.sidebarActive : AppTheme.navIcon(dark))
                                            .lineLimit(1)
                                        Spacer()
                                        StatusBadge(text: exec.lifecycleState, tone: stateTone(exec.lifecycleState))
                                    }
                                    Text(exec.timeCreated)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundColor(AppTheme.textTertiary(dark))
                                }
                                .padding(8)
                                .background(active ? AppTheme.sidebarActive.opacity(0.12) : AppTheme.bg3(dark).opacity(0.6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1))
                                .cornerRadius(6)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    private var outputTerminalCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(detail?.displayName.isEmpty == false ? detail!.displayName : L("命令输出预览"))
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(AppTheme.navIcon(dark))
                if let code = detail?.exitCode {
                    StatusBadge(text: "exit=\(code)", tone: code == 0 ? .success : .danger)
                }
                if detailLoading { ProgressView().scaleEffect(0.6) }
                Spacer()
                if let d = detail, d.isRunning, canExecute {
                    AppButton(title: "取消任务", kind: .danger, isLoading: cancelling) {
                        Task { await cancelCurrent() }
                    }
                }
                if let text = detail?.outputText, !text.isEmpty {
                    AppButton(title: "复制输出", systemImage: "doc.on.doc", kind: .secondary) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        ToastCenter.shared.success("✓ 已复制命令输出")
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark)), alignment: .bottom)

            ScrollView {
                let displayOutput: String = {
                    guard let d = detail else { return L("从左侧选择一条历史命令，或在上方输入脚本立即执行。") }
                    if !d.outputText.isEmpty { return d.outputText }
                    if d.isRunning { return L("命令正在云端执行，每 2.5 秒自动轮询刷新输出…") }
                    return d.message.isEmpty ? L("(无输出内容)") : d.message
                }()
                Text(displayOutput)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(AppTheme.navIcon(dark))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(AppTheme.bg3(dark))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    private func stateTone(_ st: String) -> StatusTone {
        switch st.uppercased() {
        case "SUCCEEDED": return .success
        case "FAILED", "TIMED_OUT", "CANCELED": return .danger
        default: return .info
        }
    }

    private func loadExecutions(autoSelectId: String? = nil) async {
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            let res = try await service.listExecutions(instanceId: instanceKey)
            canExecute = res.canExecute
            executions = res.items
            let target = autoSelectId ?? (selectedId.isEmpty ? res.items.first?.commandId : selectedId)
            if let t = target, !t.isEmpty {
                selectedId = t
                await loadDetail(t, silent: true)
            } else {
                detail = nil
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func loadDetail(_ cmdId: String, silent: Bool = false) async {
        if !silent { detailLoading = true }
        defer { if !silent { detailLoading = false } }
        do {
            let d = try await service.getExecution(instanceId: instanceKey, commandId: cmdId)
            detail = d
            if let idx = executions.firstIndex(where: { $0.commandId == cmdId }) {
                executions[idx] = d
            }
            if d.isRunning {
                startPolling(commandId: cmdId)
            } else {
                stopPolling()
            }
        } catch {
            if !silent { ToastCenter.shared.error(error.localizedDescription) }
        }
    }

    private func runScript() async {
        guard !submitting else { return }
        let timeout = min(max(Int(timeoutText.trimmingCharacters(in: .whitespaces)) ?? 120, 10), 3600)
        submitting = true
        defer { submitting = false }
        do {
            let cmdId = try await service.execute(
                instanceId: instanceKey,
                displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
                scriptText: scriptText,
                timeoutSeconds: timeout
            )
            ToastCenter.shared.success("✓ 已下发远程命令，正在等待执行…")
            if !cmdId.isEmpty {
                selectedId = cmdId
                await loadExecutions(autoSelectId: cmdId)
                startPolling(commandId: cmdId)
            } else {
                await loadExecutions()
            }
        } catch {
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    private func cancelCurrent() async {
        guard !selectedId.isEmpty, !cancelling else { return }
        cancelling = true
        defer { cancelling = false }
        do {
            try await service.cancel(instanceId: instanceKey, commandId: selectedId)
            ToastCenter.shared.warn("✓ 已提交取消命令请求")
            await loadDetail(selectedId, silent: true)
        } catch {
            ToastCenter.shared.error(error.localizedDescription)
        }
    }

    private func startPolling(commandId: String) {
        stopPolling()
        pollTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if Task.isCancelled { break }
                if let d = try? await service.getExecution(instanceId: instanceKey, commandId: commandId) {
                    await MainActor.run {
                        if selectedId == commandId {
                            detail = d
                        }
                        if let idx = executions.firstIndex(where: { $0.commandId == commandId }) {
                            executions[idx] = d
                        }
                    }
                    if !d.isRunning { break }
                }
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }
}
