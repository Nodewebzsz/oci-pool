import SwiftUI
import AppKit

/// 原生 IP 质量管理（对齐 Web `/system/ipSettings` · `ip_settings.ftl`）。
///
/// **Mac 原生 UI 基准页**：后续设置/配置类页面布局与模块卡片样式以此为准。
/// 规范见 `tasks/macos-ui-standard.md`；组件见 `ModuleSettingsCard` / `EqualHeightCardRow`。
struct IpQualityView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var appearance: AppearanceController
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var model = IpQualityViewModel()
    @StateObject private var probeModel = NetworkQualityViewModel()
    @State private var mode: QualityViewMode = .probe
    @State private var selectedRepProvider: IpReputationKeyProvider = .ipapi_is
    @State private var showRepKeyPlain: Bool = false

    private enum QualityViewMode: String, CaseIterable, Identifiable {
        case probe
        case reputation
        case legacy

        var id: String { rawValue }

        var label: String {
            switch self {
            case .probe: return "探针网络质量"
            case .reputation: return "纯净度数据源"
            case .legacy: return "旧版三网中转"
            }
        }
    }

    private var dark: Bool { appearance.mode == .system ? colorScheme == .dark : (appearance.mode == .dark) }
    private var controlRadius: CGFloat { AppTheme.isClaude ? 8 : 5 }
    private var segmentRadius: CGFloat { AppTheme.isClaude ? 6 : 4 }

    private let cardMinHeight: CGFloat = 380

    var body: some View {
        PageScaffold(
            title: "IP 质量管理",
            subtitle: mode == .probe
                ? "独立远端探针网络质量监测 · 支持 ICMP / TCP / HTTP 延迟与丢包趋势"
                : (mode == .reputation
                    ? "公网 IP 纯净度与风险数据源配置 · 支持免 Key 智能补全与多平台 API Key"
                    : "旧版三网中转检测配置 · 保障新分配 IP 的可用性"),
            systemImage: "shield",
            iconColor: AppTheme.info,
            toolbar: { toolbar },
            content: {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if mode == .probe {
                            NetworkQualityWorkbenchView(model: probeModel)
                        } else if mode == .reputation {
                            if let err = model.errorText, !err.isEmpty {
                                errorBanner(err)
                                    .padding(.bottom, 4)
                            }
                            ipReputationCard
                        } else {
                            if let err = model.errorText, !err.isEmpty {
                                errorBanner(err)
                                    .padding(.bottom, 4)
                            }
                            // 1 + 3 优雅排版：顶部通栏策略配置 + 底部三大运营商探针并排
                            ipCheckCard
                            carriersRow
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear {
            probeModel.start()
            model.start()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ociReloadCurrentPage)) { _ in
            Task {
                if mode == .probe {
                    await probeModel.reload()
                } else {
                    await model.reload()
                }
            }
        }
        .environmentObject(appearance)
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        AdaptivePageToolbar {
            HStack(spacing: 4) {
                ForEach(QualityViewMode.allCases) { item in
                    let active = mode == item
                    Button(action: {
                        mode = item
                        Task {
                            if item == .probe {
                                await probeModel.reload()
                            } else {
                                await model.reload()
                            }
                        }
                    }) {
                        Text(L(item.label))
                            .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                            .foregroundColor(active ? appearance.accent.accentFg(dark) : AppTheme.textSecondary(dark))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: segmentRadius)
                                    .fill(active ? AppTheme.sidebarActive : Color.clear)
                            )
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: controlRadius).fill(AppTheme.sidebarHover(dark)))
            .overlay(
                RoundedRectangle(cornerRadius: controlRadius)
                    .stroke(AppTheme.border(dark), lineWidth: 1)
            )

            AppButton(
                title: "刷新",
                systemImage: "arrow.clockwise",
                kind: .secondary,
                isLoading: mode == .probe ? probeModel.isLoading : model.isLoading
            ) {
                Task {
                    if mode == .probe {
                        await probeModel.reload()
                    } else {
                        await model.reload()
                    }
                }
            }
        }
    }

    // MARK: - IP reputation provider & API keys card（对齐 Web 纯净度数据源配置）

    private var ipReputationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            ipReputationHeader
            Divider()
                .background(AppTheme.border(dark).opacity(0.6))
            ipReputationProviderSection
            ipReputationKeyEditorSection
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.sidebarBg(dark))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(AppTheme.border(dark).opacity(0.8), lineWidth: 1)
        )
    }

    private var ipReputationHeader: some View {
        let rep = model.ipReputation
        let hasAnyKey = rep.configuredCount > 0
        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(AppTheme.sidebarActive.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: "key.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppTheme.sidebarActive)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(L("IP 纯净度数据源与 API Key"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(dark ? Color.white.opacity(0.95) : Color.primary)
                    Text(hasAnyKey ? "已配置 \(rep.configuredCount) 项 Key" : "免 Key 智能模式")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(hasAnyKey ? AppTheme.sidebarActive : AppTheme.textSecondary(dark))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(hasAnyKey ? AppTheme.sidebarActive.opacity(0.15) : AppTheme.bg3(dark))
                        )
                        .overlay(
                            Capsule()
                                .stroke(hasAnyKey ? AppTheme.sidebarActive.opacity(0.35) : AppTheme.border(dark).opacity(0.8), lineWidth: 1)
                        )
                }
                Text("零配置默认使用免 Key 的 ipquery.io → proxycheck.io 获取风险指标；填写面板 Key 可解锁更高精度与原生/广播识别（优先级高于环境变量）")
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.textTertiary(dark))
            }

            Spacer()

            AppButton(
                title: "保存数据源配置",
                systemImage: "square.and.arrow.down",
                kind: .primary,
                isLoading: model.savingKey == "ipReputation"
            ) {
                model.saveIpReputation()
            }
        }
    }

    private var ipReputationProviderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("1. 优先主数据源策略")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(dark ? Color.white.opacity(0.9) : Color.primary)

            HStack(spacing: 8) {
                ForEach(IpReputationProviderMode.allCases) { item in
                    ipReputationModeButton(item)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.system(size: 11.5))
                    .foregroundColor(AppTheme.info)
                Text(model.repPreferredProvider.summary)
                    .font(.system(size: 11.5))
                    .foregroundColor(AppTheme.textSecondary(dark))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(AppTheme.sidebarHover(dark)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.border(dark).opacity(0.7), lineWidth: 1))
        }
    }

    private func ipReputationModeButton(_ item: IpReputationProviderMode) -> some View {
        let selected = model.repPreferredProvider == item
        return Button(action: {
            model.repPreferredProvider = item
            if item == .ipapi_is { selectedRepProvider = .ipapi_is }
            if item == .proxycheck { selectedRepProvider = .proxycheck }
        }) {
            Text(item.label)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .foregroundColor(selected ? AppTheme.sidebarActive : AppTheme.textSecondary(dark))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: controlRadius)
                        .fill(selected ? AppTheme.sidebarActive.opacity(0.14) : AppTheme.sidebarHover(dark))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: controlRadius)
                        .stroke(selected ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1)
                )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var ipReputationKeyEditorSection: some View {
        let activeProvider = selectedRepProvider
        let activeInfo = repKeyMeta(for: activeProvider)
        return VStack(alignment: .leading, spacing: 10) {
            Text("2. API Key 配置与获取入口（切换下方服务查看对应获取地址）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(dark ? Color.white.opacity(0.9) : Color.primary)

            HStack(spacing: 8) {
                ForEach(IpReputationKeyProvider.allCases) { item in
                    ipReputationKeyTabButton(item)
                }
                Spacer()
            }

            ipReputationKeyDetailBox(activeProvider: activeProvider, activeInfo: activeInfo)
        }
    }

    private func ipReputationKeyTabButton(_ item: IpReputationKeyProvider) -> some View {
        let selected = selectedRepProvider == item
        let meta = repKeyMeta(for: item)
        let dirty = !repInputBinding(for: item).wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || repClearBinding(for: item).wrappedValue
        let dotColor: Color = selected
            ? appearance.accent.accentFg(dark)
            : (meta.configured ? AppTheme.sidebarActive : AppTheme.textTertiary(dark))
        return Button(action: {
            selectedRepProvider = item
            showRepKeyPlain = false
        }) {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                Text(item.name)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                if dirty {
                    Text("• 待保存")
                        .font(.system(size: 10))
                        .opacity(0.85)
                }
            }
            .foregroundColor(selected ? appearance.accent.accentFg(dark) : AppTheme.textSecondary(dark))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: controlRadius)
                    .fill(selected ? AppTheme.sidebarActive : AppTheme.sidebarHover(dark))
            )
            .overlay(
                RoundedRectangle(cornerRadius: controlRadius)
                    .stroke(selected ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func ipReputationKeyDetailBox(
        activeProvider: IpReputationKeyProvider,
        activeInfo: (configured: Bool, masked: String, source: String)
    ) -> some View {
        let inputBind = repInputBinding(for: activeProvider)
        let clearBind = repClearBinding(for: activeProvider)
        let placeholder = clearBind.wrappedValue
            ? "保存后将清空面板中已保存的密钥"
            : (activeInfo.configured
                ? "已配置（\(activeInfo.masked)），留空保持不变；输入新值可覆盖"
                : "请输入 \(activeProvider.name) API Key")
        let statusText = repSourceLabel(activeInfo.source) + (activeInfo.masked.isEmpty ? "" : " · \(activeInfo.masked)")

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(activeProvider.name)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(dark ? Color.white.opacity(0.95) : Color.primary)
                        Text(activeProvider.role)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(AppTheme.textSecondary(dark))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(AppTheme.sidebarBg(dark)))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(AppTheme.border(dark), lineWidth: 1))
                        Text(statusText)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(activeInfo.configured ? AppTheme.sidebarActive : AppTheme.textTertiary(dark))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(activeInfo.configured ? AppTheme.sidebarActive.opacity(0.14) : AppTheme.sidebarBg(dark)))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(activeInfo.configured ? AppTheme.sidebarActive.opacity(0.4) : AppTheme.border(dark), lineWidth: 1))
                    }
                    Text(activeProvider.summary)
                        .font(.system(size: 11.5))
                        .foregroundColor(AppTheme.textSecondary(dark))
                    Text("额度说明：\(activeProvider.quota) · \(activeProvider.guide)")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textTertiary(dark))
                }

                Spacer(minLength: 8)

                Button(action: {
                    if let url = URL(string: activeProvider.signupURL) {
                        NSWorkspace.shared.open(url)
                    }
                }) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(activeProvider.signupLabel)
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundColor(AppTheme.sidebarActive)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(AppTheme.sidebarBg(dark)))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.sidebarActive.opacity(0.75), lineWidth: 1))
                }
                .buttonStyle(PlainButtonStyle())
            }

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Group {
                        if showRepKeyPlain {
                            TextField(placeholder, text: inputBind)
                        } else {
                            SecureField(placeholder, text: inputBind)
                        }
                    }
                    .textFieldStyle(PlainTextFieldStyle())
                    .font(.system(size: 12, design: .monospaced))
                    .disabled(clearBind.wrappedValue)

                    Button(action: { showRepKeyPlain.toggle() }) {
                        Image(systemName: showRepKeyPlain ? "eye.slash" : "eye")
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.textTertiary(dark))
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 6).fill(AppTheme.sidebarBg(dark)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.border(dark), lineWidth: 1))
                .opacity(clearBind.wrappedValue ? 0.55 : 1)

                if activeInfo.source == "db" {
                    Toggle("清空已保存 Key", isOn: Binding(
                        get: { clearBind.wrappedValue },
                        set: { checked in
                            clearBind.wrappedValue = checked
                            if checked { inputBind.wrappedValue = "" }
                        }
                    ))
                    .toggleStyle(CheckboxToggleStyle())
                    .font(.system(size: 11.5))
                    .foregroundColor(clearBind.wrappedValue ? AppTheme.danger : AppTheme.textSecondary(dark))
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 8).fill(AppTheme.sidebarHover(dark)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark).opacity(0.8), lineWidth: 1))
    }

    private func repKeyMeta(for provider: IpReputationKeyProvider) -> (configured: Bool, masked: String, source: String) {
        let r = model.ipReputation
        switch provider {
        case .ipapi_is: return (r.ipapiIsConfigured, r.ipapiIsMasked, r.ipapiIsSource)
        case .abuseipdb: return (r.abuseIpDbConfigured, r.abuseIpDbMasked, r.abuseIpDbSource)
        case .ipqs: return (r.ipqsConfigured, r.ipqsMasked, r.ipqsSource)
        case .proxycheck: return (r.proxyCheckConfigured, r.proxyCheckMasked, r.proxyCheckSource)
        }
    }

    private func repInputBinding(for provider: IpReputationKeyProvider) -> Binding<String> {
        switch provider {
        case .ipapi_is: return $model.repIpapiIsKey
        case .abuseipdb: return $model.repAbuseIpDbKey
        case .ipqs: return $model.repIpqsKey
        case .proxycheck: return $model.repProxyCheckKey
        }
    }

    private func repClearBinding(for provider: IpReputationKeyProvider) -> Binding<Bool> {
        switch provider {
        case .ipapi_is: return $model.repClearIpapiIsKey
        case .abuseipdb: return $model.repClearAbuseIpDbKey
        case .ipqs: return $model.repClearIpqsKey
        case .proxycheck: return $model.repClearProxyCheckKey
        }
    }

    private func repSourceLabel(_ src: String) -> String {
        switch src {
        case "db": return "面板已配置"
        case "env": return "环境变量生效"
        default: return "未配置"
        }
    }

    // MARK: - IP check card (通栏全局策略配置)

    private var ipCheckCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 头部：图标 + 标题 + 状态胶囊 + 开关
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(AppTheme.info.opacity(0.14))
                        .frame(width: 32, height: 32)
                    Image(systemName: "shield.checkerboard")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(AppTheme.info)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(L("IP 质量检测全局配置"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(dark ? Color.white.opacity(0.95) : Color.primary)
                        Text(L(model.ipCheckEnabled ? "已启用" : "未启用"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(model.ipCheckEnabled ? AppTheme.sidebarActive : AppTheme.textTertiary(dark))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(model.ipCheckEnabled ? AppTheme.sidebarActive.opacity(0.15) : AppTheme.bg3(dark))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(model.ipCheckEnabled ? AppTheme.sidebarActive.opacity(0.35) : AppTheme.border(dark).opacity(0.8), lineWidth: 1)
                            )
                    }
                    Text(L("定期检测所有实例的公网 IP 质量，确保链路通畅可用"))
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textTertiary(dark))
                }

                Spacer()

                Toggle("", isOn: $model.ipCheckEnabled)
                    .labelsHidden()
                    .toggleStyle(SwitchToggleStyle(tint: AppTheme.sidebarActive))
            }

            Divider()
                .background(AppTheme.border(dark).opacity(0.6))

            // 核心参数：检测周期 + 业务提示 + 保存按钮
            HStack(alignment: .center, spacing: 16) {
                HStack(spacing: 8) {
                    Text(L("检测周期:"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(dark ? Color.white.opacity(0.85) : Color.primary)

                    SelectMenu(
                        options: model.intervalOptions,
                        selection: Binding(
                            get: { "\(model.checkInterval)" },
                            set: { model.checkInterval = Int($0 ?? "6") ?? 6 }
                        ),
                        placeholder: "选择周期",
                        width: 130,
                        allowClear: false,
                        searchable: false
                    )
                }

                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textTertiary(dark))
                    Text(L("按设定小时周期自动执行检测；当所有启用的运营商探针均检测不可达时，系统将自动分配更换新公网 IP。"))
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textTertiary(dark))
                        .lineLimit(2)
                }

                Spacer(minLength: 12)

                AppButton(
                    title: "保存全局配置",
                    systemImage: "square.and.arrow.down",
                    kind: .primary,
                    isLoading: model.savingKey == "ipCheck"
                ) {
                    model.saveIpCheck()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.sidebarBg(dark))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(AppTheme.border(dark).opacity(0.8), lineWidth: 1)
        )
    }

    // MARK: - Carriers row (三大运营商并排)

    private var carriersRow: some View {
        HStack(alignment: .top, spacing: 12) {
            vpsCard(.telecom)
            vpsCard(.unicom)
            vpsCard(.mobile)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - VPS card

    private func vpsCard(_ carrier: IpCarrier) -> some View {
        let binding = model.binding(for: carrier)
        let hasHost = !binding.serverIp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasUser = !binding.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let canSubmit = hasHost && hasUser

        let accent: Color = {
            switch carrier {
            case .telecom: return AppTheme.sidebarActive // 绿色
            case .unicom: return AppTheme.orange        // 橙色
            case .mobile: return AppTheme.danger        // 红色
            }
        }()

        return ModuleSettingsCard(
            title: carrier.title,
            subtitle: carrier.subtitle,
            systemImage: carrier.systemImage,
            accent: accent,
            enabled: Binding(
                get: { model.binding(for: carrier).enabled },
                set: { newVal in
                    var v = model.binding(for: carrier)
                    v.enabled = newVal
                    model.update(carrier, v)
                }
            ),
            minHeight: 330
        ) {
            FormFieldRow(label: "服务器地址 *") {
                AppTextField(
                    text: Binding(
                        get: { model.binding(for: carrier).serverIp },
                        set: { newVal in
                            var v = model.binding(for: carrier)
                            v.serverIp = newVal
                            model.update(carrier, v)
                        }
                    ),
                    placeholder: "IP 或域名",
                    leadingSystemImage: "server.rack"
                )
            }
            HStack(spacing: 10) {
                FormFieldRow(label: "用户名 *") {
                    AppTextField(
                        text: Binding(
                            get: { model.binding(for: carrier).username },
                            set: { newVal in
                                var v = model.binding(for: carrier)
                                v.username = newVal
                                model.update(carrier, v)
                            }
                        ),
                        placeholder: "root",
                        leadingSystemImage: "person"
                    )
                }
                FormFieldRow(label: "SSH 端口") {
                    AppTextField(
                        text: Binding(
                            get: { "\(model.binding(for: carrier).sshPort)" },
                            set: { newVal in
                                var v = model.binding(for: carrier)
                                let digits = newVal.filter { $0.isNumber }
                                let port = Int(digits) ?? 0
                                v.sshPort = min(max(port == 0 && digits.isEmpty ? 22 : port, 0), 65535)
                                if v.sshPort == 0 { v.sshPort = 22 }
                                model.update(carrier, v)
                            }
                        ),
                        placeholder: "22",
                        leadingSystemImage: "number"
                    )
                }
            }
            FormFieldRow(label: "SSH 密码") {
                AppTextField(
                    text: Binding(
                        get: { model.binding(for: carrier).password },
                        set: { newVal in
                            var v = model.binding(for: carrier)
                            v.password = newVal
                            model.update(carrier, v)
                        }
                    ),
                    placeholder: "留空使用密钥认证",
                    secure: true,
                    leadingSystemImage: "key"
                )
            }
        } footer: {
            HStack(spacing: 8) {
                AppButton(
                    title: "测试连接",
                    systemImage: "zap",
                    kind: .secondary,
                    isLoading: model.savingKey == "test-\(carrier.rawValue)",
                    enabled: canSubmit
                ) {
                    model.testVPS(carrier)
                }
                AppButton(
                    title: "保存配置",
                    systemImage: "square.and.arrow.down",
                    kind: .primary,
                    isLoading: model.savingKey == carrier.rawValue,
                    enabled: canSubmit
                ) {
                    model.saveVPS(carrier)
                }
            }
        }
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(AppTheme.danger)
            Text(L(text)).font(.system(size: 12))
            Spacer()
            Button(L("重试")) { Task { await model.reload() } }
                .buttonStyle(PlainButtonStyle())
        }
        .foregroundColor(AppTheme.danger)
        .padding(12)
        .background(AppTheme.danger.opacity(0.1))
        .cornerRadius(8)
    }
}
