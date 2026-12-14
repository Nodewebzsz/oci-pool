import SwiftUI

extension QuotaCacheMode {
    var title: String {
        switch self {
        case .economical: L("节省", en: "Economy")
        case .smart: L("智能", en: "Smart")
        case .realtime: L("实时", en: "Live")
        }
    }

    var explanation: String {
        switch self {
        case .economical:
            L("到期后继续显示历史数据。首次查询、手动刷新、资源变更或重试缺失项时请求 OCI。",
              en: "Keep expired data. Query OCI on first use, manual refresh, resource changes or retries for missing items.")
        case .smart:
            L("访问时先显示历史数据，后台更新已过期的项目。", en: "Show existing data first and update expired items in the background.")
        case .realtime:
            L("访问时等待已过期的项目更新完成。", en: "Wait for expired items to update before displaying results.")
        }
    }
}

struct QuotaCacheSettingsView: View {
    let service: TenantsBackendService
    let tenantID: Int64
    let palette: AppPalette
    let onSave: (QuotaCacheMode) -> Void
    let onClear: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var stats: QuotaCacheStats?
    @State private var mode = QuotaCacheMode.economical
    @State private var days = ""
    @State private var minutes = ""
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var clearAll = false
    @State private var confirmingClear = false
    @State private var cleared = false

    private var draft: QuotaCacheSettings {
        QuotaCacheSettings(mode: mode, catalogDays: Int(days) ?? 0, usageMinutes: Int(minutes) ?? 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let stats {
                    policySection
                    statistics(stats)
                    Section {
                        Button(L("清除当前账号缓存", en: "Clear this account’s cache"), role: .destructive) {
                            clearAll = false
                            confirmingClear = true
                        }
                        Button(L("清除全部账号缓存", en: "Clear cache for all accounts"), role: .destructive) {
                            clearAll = true
                            confirmingClear = true
                        }
                    }
                    .listRowBackground(palette.card)
                } else if !busy {
                    Section {
                        Text(L("请确认后端支持配额缓存设置。", en: "Check that the server supports quota cache settings."))
                        Button(L("重试")) { Task { await perform(.load) } }
                    }
                    .listRowBackground(palette.card)
                }
            }
            .disabled(busy)
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(palette.canvas)
            .foregroundStyle(palette.textPrimary)
            .safeAreaInset(edge: .top) {
                if busy {
                    ProgressView().padding()
                } else if let errorMessage {
                    Text(errorMessage).foregroundStyle(palette.danger).padding()
                } else if cleared {
                    Text(L("配额缓存已清除", en: "Quota cache cleared")).foregroundStyle(palette.teal).padding()
                }
            }
            .navigationTitle(L("配额缓存设置", en: "Quota cache settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }.disabled(busy && stats != nil)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("保存")) { Task { await perform(.save) } }
                        .disabled(busy || stats == nil || !draft.isValid || draft == stats?.settings)
                }
            }
            .alert(clearAll ? L("清除全部账号的配额缓存？", en: "Clear quota cache for all accounts?")
                   : L("清除当前账号所有区域的配额缓存？", en: "Clear this account’s quota cache in all regions?"),
                   isPresented: $confirmingClear) {
                Button(L("清除"), role: .destructive) {
                    let scope: QuotaCacheScope = clearAll ? .all : .tenant(tenantID)
                    Task { await perform(.clear(scope)) }
                }
                Button(L("取消"), role: .cancel) {}
            } message: {
                Text(L("下次查询将重新请求 OCI。", en: "The next query will contact OCI again."))
            }
        }
        .tint(palette.accent)
        .interactiveDismissDisabled(busy && stats != nil)
        .task { await perform(.load) }
    }

    private var policySection: some View {
        Section {
            Picker(L("刷新模式", en: "Refresh mode"), selection: Binding(get: { mode }, set: { newMode in
                guard newMode != mode else { return }
                mode = newMode
                minutes = newMode == .realtime ? "30" : "1440"
            })) {
                ForEach(QuotaCacheMode.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            Text(mode.explanation).font(.footnote).foregroundStyle(palette.textSecondary)
            duration(L("目录有效期（天）", en: "Catalog (days)"), range: "1–365", value: $days)
            duration(L("用量有效期（分钟）", en: "Usage (minutes)"), range: "1–525600", value: $minutes)
        } header: {
            Text(L("适用于连接此后端的所有客户端", en: "Applies to all clients on this server"))
        } footer: {
            if !draft.isValid {
                Text(L("请输入 1–365 天和 1–525600 分钟的整数。", en: "Enter whole numbers from 1–365 days and 1–525600 minutes."))
                    .foregroundStyle(palette.danger)
            }
        }
        .listRowBackground(palette.card)
    }

    private func duration(_ title: String, range: String, value: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField(range, text: value)
                .accessibilityLabel(title)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numberPad)
                .frame(width: 108)
        }
    }

    private func statistics(_ stats: QuotaCacheStats) -> some View {
        Section(L("后端缓存统计", en: "Server cache statistics")) {
            LabeledContent(L("服务快照", en: "Snapshots"), value: String(stats.snapshots))
            LabeledContent(L("缓存大小", en: "Cache size"), value: ByteCountFormatter.string(fromByteCount: stats.bytes, countStyle: .file))
            LabeledContent(L("最近同步", en: "Last sync"), value: stats.lastSync > 0
                           ? Date(timeIntervalSince1970: Double(stats.lastSync) / 1000).formatted()
                           : L("暂无记录", en: "Never"))
            LabeledContent(L("累计 OCI 调用次数", en: "Total OCI calls"), value: String(stats.ociCalls))
        }
        .listRowBackground(palette.card)
    }

    private enum Operation {
        case load, save, clear(QuotaCacheScope)
    }

    private func perform(_ operation: Operation) async {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        cleared = false
        defer { busy = false }
        do {
            switch operation {
            case .load:
                let result = try await service.fetchQuotaCache()
                stats = result
                mode = result.settings.mode
                days = String(result.settings.catalogDays)
                minutes = String(result.settings.usageMinutes)
            case .save:
                let result = try await service.saveQuotaCache(draft)
                onSave(result.settings.mode)
                dismiss()
            case .clear(let scope):
                stats = try await service.clearQuotaCache(scope)
                cleared = true
                onClear()
            }
        } catch is DecodingError {
            errorMessage = L("无法读取配额缓存设置，请检查后端版本。", en: "Cannot read cache settings. Check the server version.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
