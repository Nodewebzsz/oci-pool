import SwiftUI
import AppKit

/// Instance modals（表单类弹层；SSH / 控制台 / 网络管理走 InstancesView 整页）。
struct InstanceSheetHost: View {
    let sheet: InstanceSheet
    @ObservedObject var model: InstancesViewModel
    @EnvironmentObject private var appearance: AppearanceController
    @EnvironmentObject private var session: AppSession
    @Environment(\.presentationMode) private var presentationMode

    private var dark: Bool { appearance.isDarkEffective }
    private var primaryText: Color { AppSheetSurface.primaryText(dark) }
    private var mutedText: Color { AppSheetSurface.mutedText(dark) }

    var body: some View {
        switch sheet {
        case .detail(let item):
            InstanceDetailSheetView(item: item, model: model)
                .environmentObject(appearance)
                .environmentObject(session)
        case .securityRules(let item):
            InstanceSecurityRulesSheetView(item: item)
                .environmentObject(appearance)
                .environmentObject(session)
        case .updateName(let item):
            editTextSheet(
                title: "修改实例名称",
                systemImage: "tag",
                label: "新名称",
                item: item,
                save: { model.submitUpdateName(item) }
            )
        case .updateRemark(let item):
            editTextSheet(
                title: "修改备注",
                systemImage: "note.text",
                label: "备注",
                item: item,
                save: { model.submitUpdateRemark(item) }
            )
        case .updateConfig(let item):
            configSheet(item)
        case .updateBoot(let item):
            bootSheet(item)
        case .updateVpu(let item):
            vpuSheet(item)
        case .changeIp(let item):
            changeIpSheet(item)
        case .terminate(let item):
            terminateSheet(item)
        case .osReset(let item):
            osResetSheet(item)
        case .ddLog(let item):
            ddLogSheet(item)
        }
    }

    // MARK: - Chrome

    private func chrome<Content: View, Footer: View>(
        title: String,
        systemImage: String? = nil,
        width: CGFloat = 440,
        height: CGFloat = 280,
        @ViewBuilder footer: () -> Footer,
        @ViewBuilder content: () -> Content
    ) -> some View {
        AppSheetChrome(
            title: title,
            systemImage: systemImage,
            width: width,
            height: height,
            fixedSize: true,
            onClose: { presentationMode.wrappedValue.dismiss() },
            footer: footer,
            content: content
        )
    }

    private func instanceHeader(_ item: InstanceItem) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(AppTheme.sidebarActive.opacity(0.14))
                    .frame(width: 32, height: 32)
                Image(systemName: "server.rack")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppTheme.sidebarActive)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(L(item.displayName.isEmpty ? "—" : item.displayName))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(primaryText)
                    .lineLimit(1)
                Text(L("\(item.regionName.isEmpty ? "—" : item.regionName) · \(item.stateLabel)"))
                    .font(.system(size: 11))
                    .foregroundColor(mutedText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(AppSheetSurface.panelBg(dark))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(AppSheetSurface.border(dark), lineWidth: 1)
        )
    }

    private func formErrorLine() -> some View {
        Group {
            if let err = model.formError, !err.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                    Text(L(err))
                        .font(.system(size: 12))
                }
                .foregroundColor(AppSheetSurface.accentRed(dark))
            }
        }
    }

    // MARK: - Text edit

    private func editTextSheet(
        title: String,
        systemImage: String,
        label: String,
        item: InstanceItem,
        save: @escaping () -> Void
    ) -> some View {
        chrome(title: title, systemImage: systemImage, width: 440, height: 300, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "保存", kind: .primary, isLoading: model.formBusy, action: save)
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                instanceHeader(item)
                FormFieldRow(label: label, required: true) {
                    AppTextField(text: $model.formText, placeholder: label, leadingSystemImage: systemImage)
                }
                formErrorLine()
            }
        }
    }

    // MARK: - Config / Boot / VPU

    private func configSheet(_ item: InstanceItem) -> some View {
        chrome(title: "修改配置", systemImage: "cpu", width: 440, height: 360, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "保存", kind: .primary, isLoading: model.formBusy) {
                    model.submitUpdateConfig(item)
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                instanceHeader(item)
                Text(L("当前 \(item.cpuAndMem)"))
                    .font(.system(size: 12))
                    .foregroundColor(mutedText)
                FormFieldRow(label: "CPU 核心数 (1–24)", required: true) {
                    AppTextField(text: $model.formCpu, placeholder: "CPU", leadingSystemImage: "cpu")
                }
                FormFieldRow(label: "内存 GB (1–256)", required: true) {
                    AppTextField(text: $model.formMemory, placeholder: "内存", leadingSystemImage: "rectangle.compress.vertical")
                }
                formErrorLine()
            }
        }
    }

    private func bootSheet(_ item: InstanceItem) -> some View {
        chrome(title: "扩容引导卷", systemImage: "externaldrive", width: 440, height: 320, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "扩容", kind: .primary, isLoading: model.formBusy) {
                    model.submitUpdateBoot(item)
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                instanceHeader(item)
                Text(L("当前：\(item.bootVolumeSizeInGBs) GB · 仅支持扩容"))
                    .font(.system(size: 12))
                    .foregroundColor(mutedText)
                FormFieldRow(label: "目标大小 GB（≥47）", required: true) {
                    AppTextField(text: $model.formBootSize, placeholder: "大小", leadingSystemImage: "externaldrive")
                }
                formErrorLine()
            }
        }
    }

    private func vpuSheet(_ item: InstanceItem) -> some View {
        chrome(title: "修改 VPU", systemImage: "slider.horizontal.3", width: 460, height: 340, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "保存", kind: .primary, isLoading: model.formBusy) {
                    model.submitUpdateVpu(item)
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                instanceHeader(item)
                Text(L("当前 VPU：\(item.vpusPerGB) · 范围 0–120，步长 10"))
                    .font(.system(size: 12))
                    .foregroundColor(mutedText)
                // 对齐 Web range 滑块
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("VPUs / GB")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(primaryText)
                        Spacer()
                        Text(L(model.formVpu))
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundColor(AppTheme.sidebarActive)
                            .frame(minWidth: 36, alignment: .trailing)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(Int(model.formVpu) ?? 0) },
                            set: { model.formVpu = "\(Int(($0 / 10).rounded() * 10))" }
                        ),
                        in: 0...120,
                        step: 10
                    )
                    .accentColor(AppTheme.sidebarActive)
                    HStack {
                        ForEach([0, 30, 60, 90, 120], id: \.self) { v in
                            Text(L("\(v)"))
                                .font(.system(size: 10))
                                .foregroundColor(mutedText)
                            if v < 120 { Spacer(minLength: 0) }
                        }
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(AppSheetSurface.panelBg(dark))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(AppSheetSurface.border(dark), lineWidth: 1)
                )
                formErrorLine()
            }
        }
    }

    // MARK: - Change IP

    private func changeIpSheet(_ item: InstanceItem) -> some View {
        chrome(title: "更换公网 IP", systemImage: "arrow.triangle.2.circlepath", width: 480, height: 420, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary, enabled: !model.formBusy) {
                    presentationMode.wrappedValue.dismiss()
                }
                AppButton(title: "更换", kind: .primary, isLoading: model.formBusy) {
                    model.submitChangeIp(item)
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                instanceHeader(item)
                Text(L("当前 IPv4：\(item.publicIps.isEmpty ? "—" : item.publicIps)"))
                    .font(.system(size: 12))
                    .foregroundColor(mutedText)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L("目标 CIDR（可选，留空随机）"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(primaryText)
                        Spacer()
                        AppButton(title: "添加", systemImage: "plus", kind: .secondary) {
                            model.addCidrLine()
                        }
                    }
                    ForEach(Array(model.formCidrLines.enumerated()), id: \.offset) { idx, _ in
                        HStack(spacing: 8) {
                            AppTextField(
                                text: Binding(
                                    get: {
                                        guard model.formCidrLines.indices.contains(idx) else { return "" }
                                        return model.formCidrLines[idx]
                                    },
                                    set: { newVal in
                                        guard model.formCidrLines.indices.contains(idx) else { return }
                                        model.formCidrLines[idx] = newVal
                                    }
                                ),
                                placeholder: "例如 10.0.0.0/24",
                                leadingSystemImage: "network"
                            )
                            if model.formCidrLines.count > 1 {
                                Button(action: { model.removeCidrLine(at: idx) }) {
                                    Image(systemName: "trash")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(AppSheetSurface.accentRed(dark))
                                        .frame(width: 32, height: 32)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8)
                                                .fill(AppSheetSurface.accentRed(dark).opacity(0.12))
                                        )
                                }
                                .buttonStyle(PlainButtonStyle())
                                .help(L("删除此行"))
                            }
                        }
                    }
                }

                if let result = model.changeIpResult {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(AppTheme.sidebarActive)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("IP 切换成功"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(primaryText)
                            Text(L("\(result.oldIp.isEmpty ? "—" : result.oldIp) → \(result.newIp)"))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(AppTheme.sidebarActive)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(AppTheme.sidebarActive.opacity(0.12))
                    .cornerRadius(10)
                }

                formErrorLine()
            }
        }
    }

    // MARK: - Terminate

    private func terminateSheet(_ item: InstanceItem) -> some View {
        chrome(title: "终止实例", systemImage: "xmark.octagon", width: 460, height: 360, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(
                    title: "确认终止",
                    kind: .danger,
                    isLoading: model.formBusy,
                    enabled: model.terminateCodeSent
                ) {
                    model.submitTerminate(item)
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                instanceHeader(item)
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(AppSheetSurface.accentRed(dark))
                    Text(L("将永久终止云端实例，此操作不可恢复。"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(AppSheetSurface.accentRed(dark))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppSheetSurface.accentRed(dark).opacity(0.1))
                .cornerRadius(10)

                AppButton(
                    title: model.terminateCodeSent ? "重新发送验证码" : "发送验证码",
                    systemImage: "envelope",
                    kind: .secondary,
                    isLoading: model.formBusy
                ) {
                    model.sendTerminateCode(item)
                }
                FormFieldRow(label: "验证码", required: true) {
                    AppTextField(text: $model.formVerifyCode, placeholder: "输入验证码", leadingSystemImage: "lock")
                }
                formErrorLine()
            }
        }
    }

    // MARK: - OS Reset

    private func osResetSheet(_ item: InstanceItem) -> some View {
        chrome(title: "系统重装", systemImage: "arrow.counterclockwise", width: 480, height: 460, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "开始重装", kind: .danger, isLoading: model.formBusy) {
                    model.submitOsReset(item)
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                instanceHeader(item)
                FormFieldRow(label: "目标系统", required: true) {
                    SelectMenu(
                        options: InstanceDDOsOptions.all,
                        selection: Binding(
                            get: { model.ddOsId.isEmpty ? nil : model.ddOsId },
                            set: { model.ddOsId = $0 ?? "" }
                        ),
                        placeholder: "选择操作系统…",
                        width: 400
                    )
                }
                FormFieldRow(label: "新 root 密码", required: true) {
                    AppTextField(
                        text: $model.ddPassword,
                        placeholder: "新密码",
                        secure: true,
                        leadingSystemImage: "key"
                    )
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("注意"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppSheetSurface.accentRed(dark))
                    Text(L("重装将覆盖磁盘数据；依赖 reinstall 脚本，请确保实例已配置 SSH 密码且网络可达。"))
                        .font(.system(size: 11))
                        .foregroundColor(mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppSheetSurface.accentRed(dark).opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(AppSheetSurface.accentRed(dark).opacity(0.35), lineWidth: 1)
                )
                .cornerRadius(10)
                formErrorLine()
            }
        }
    }

    private func ddLogSheet(_ item: InstanceItem) -> some View {
        chrome(title: "重装日志 — \(item.displayName)", systemImage: "terminal", width: 640, height: 480, footer: {
            HStack(spacing: 10) {
                if model.ddRunning {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.7)
                        Text(L("执行中…"))
                            .font(.system(size: 12))
                            .foregroundColor(mutedText)
                    }
                    Spacer()
                } else {
                    Spacer()
                    AppButton(title: "关闭", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                }
            }
        }) {
            ScrollView {
                ScrollViewReader { proxy in
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(model.ddLogLines.enumerated()), id: \.offset) { idx, line in
                            Text(L(line))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(primaryText.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(idx)
                        }
                    }
                    .padding(12)
                    .onChange(of: model.ddLogLines.count) { _ in
                        if let last = model.ddLogLines.indices.last {
                            withAnimation {
                                proxy.scrollTo(last, anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(dark ? Color(hex: "161820") : Color(hex: "0f172a").opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(AppSheetSurface.border(dark), lineWidth: 1)
            )
        }
    }

}

// MARK: - 实例详情 + IP 纯净度检测 + 引导卷性能估算

private struct InstanceDetailSheetView: View {
    let item: InstanceItem
    @ObservedObject var model: InstancesViewModel
    @EnvironmentObject private var appearance: AppearanceController
    @Environment(\.presentationMode) private var presentationMode

    private var dark: Bool { appearance.isDarkEffective }
    private var primaryText: Color { AppSheetSurface.primaryText(dark) }
    private var mutedText: Color { AppSheetSurface.mutedText(dark) }

    private var cleanPublicIp: String {
        let s = item.publicIps.trimmingCharacters(in: .whitespacesAndNewlines)
        return (s.isEmpty || s == "—" || s == "-") ? "" : s
    }

    var body: some View {
        AppSheetChrome(
            title: item.displayName.isEmpty ? "实例详情" : item.displayName,
            subtitle: "\(item.regionName.isEmpty ? item.regionCode : item.regionName) · \(item.stateLabel)",
            systemImage: "server.rack",
            width: 600,
            height: 620,
            fixedSize: true,
            onClose: { presentationMode.wrappedValue.dismiss() },
            footer: { footerActions },
            content: {
                VStack(alignment: .leading, spacing: 14) {
                    statusStrip
                    specCard
                    networkCard
                    ipReputationCard
                    ocidCard
                }
            }
        )
    }

    private var footerActions: some View {
        HStack(spacing: 8) {
            if item.isRunning {
                AppButton(title: "停止", systemImage: "stop.fill", kind: .secondary) {
                    presentationMode.wrappedValue.dismiss()
                    model.confirmStop(item)
                }
            } else if item.isStopped {
                AppButton(title: "启动", systemImage: "play.fill", kind: .primary) {
                    presentationMode.wrappedValue.dismiss()
                    model.confirmStart(item)
                }
            }
            AppButton(title: "安全规则", systemImage: "shield", kind: .secondary) {
                model.openSecurityRules(item)
            }
            AppButton(title: "网络管理", systemImage: "network", kind: .secondary) {
                presentationMode.wrappedValue.dismiss()
                model.openVnic(item)
            }
            AppButton(title: "SSH", systemImage: "terminal", kind: .secondary) {
                presentationMode.wrappedValue.dismiss()
                model.openSSH(item)
            }
            Spacer(minLength: 0)
            AppButton(title: "关闭", kind: .secondary) {
                presentationMode.wrappedValue.dismiss()
            }
        }
    }

    private var statusStrip: some View {
        HStack(spacing: 8) {
            StatusBadge(
                text: item.stateLabel,
                tone: item.isRunning ? .success : (item.isStopped ? .neutral : .warning)
            )
            if !item.architecture.isEmpty {
                StatusBadge(text: item.architecture, tone: item.architecture.uppercased() == "ARM" ? .info : .neutral)
            }
            if !item.shape.isEmpty {
                Text(L(item.shape))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(mutedText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if !item.createDateText.isEmpty && item.createDateText != "—" {
                Text(L("创建：\(item.createDateText)"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(mutedText)
            }
        }
    }

    private var specCard: some View {
        let perf = item.estimatedBootVolumePerf
        let diskText = item.bootVolumeSizeInGBs > 0 ? "\(item.bootVolumeSizeInGBs) GB" : "—"
        let vpuVal = item.vpusPerGB.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "10" : item.vpusPerGB
        let perfText: String = {
            guard let perf = perf else { return "\(vpuVal) VPU · —" }
            let nf = NumberFormatter()
            nf.numberStyle = .decimal
            nf.locale = Locale(identifier: "en_US")
            let iopsStr = nf.string(from: NSNumber(value: perf.iops)) ?? "\(perf.iops)"
            let mbStr = nf.string(from: NSNumber(value: perf.throughput)) ?? "\(perf.throughput)"
            return "\(perf.vpu) VPU · 理论估算 \(iopsStr) IOPS · \(mbStr) MB/s"
        }()
        let tenantText: String = {
            guard !item.tenancyName.isEmpty else { return "—" }
            return model.namesHidden ? item.maskedTenancyName : item.tenancyName
        }()
        return detailSection(title: "基础规格与引导卷") {
            VStack(spacing: 8) {
                kvRow("所属租户", tenantText,
                      "所属区域", item.regionName.isEmpty ? (item.regionCode.isEmpty ? "—" : item.regionCode) : item.regionName)
                kvRow("规格配置", item.cpuAndMem,
                      "可用域 (AD)", item.availabilityDomain.isEmpty ? "—" : item.availabilityDomain)
                kvRow("引导卷容量", diskText,
                      "VPU / 理论性能估算", perfText)
                if !item.remark.isEmpty && item.remark != "未设置" {
                    kvSingleRow("备注", item.remark)
                }
            }
        }
    }

    private var networkCard: some View {
        return detailSection(title: "网络信息") {
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    kvBlock(label: "公网 IPv4", value: cleanPublicIp.isEmpty ? "—" : cleanPublicIp, mono: true, highlight: !cleanPublicIp.isEmpty)
                    kvBlock(label: "内网 IP", value: item.privateIps.isEmpty ? "—" : item.privateIps, mono: true)
                }
                HStack(spacing: 12) {
                    kvBlock(label: "IPv6", value: item.hasIpv6 ? item.ipv6Addresses : "未启用", mono: item.hasIpv6)
                    kvBlock(label: "引导卷 ID", value: item.bootVolumeId.isEmpty ? "—" : item.bootVolumeId, mono: true)
                }
            }
        }
    }

    private var ipReputationCard: some View {
        detailSection(title: "IP 纯净度评估", trailing: {
            if !cleanPublicIp.isEmpty {
                AppButton(
                    title: model.ipReputationLoading ? "检测中" : "重新检测",
                    systemImage: "arrow.clockwise",
                    kind: .secondary,
                    isLoading: model.ipReputationLoading,
                    enabled: !model.ipReputationLoading
                ) {
                    model.loadIpReputation(ip: cleanPublicIp, refresh: true)
                }
            }
        }) {
            if cleanPublicIp.isEmpty {
                Text(L("当前实例暂无公网 IPv4，无法执行纯净度检测。"))
                    .font(.system(size: 12))
                    .foregroundColor(mutedText)
            } else if model.ipReputationLoading && model.ipReputation == nil {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.75)
                    Text(L("正在检测 \(cleanPublicIp) 纯净度与滥用风险…"))
                        .font(.system(size: 12))
                        .foregroundColor(mutedText)
                }
                .padding(.vertical, 6)
            } else if let err = model.ipReputationError, !err.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(AppSheetSurface.accentRed(dark))
                    Text(L(err))
                        .font(.system(size: 12))
                        .foregroundColor(AppSheetSurface.accentRed(dark))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if let rep = model.ipReputation {
                ipReputationBody(rep)
            } else {
                Text(L("点击右上角「重新检测」获取实时 IP 纯净度评估。"))
                    .font(.system(size: 12))
                    .foregroundColor(mutedText)
            }
        }
    }

    @ViewBuilder
    private func ipReputationBody(_ rep: InstanceIpReputation) -> some View {
        let scoreColor: Color = {
            guard let s = rep.score else { return AppTheme.orange }
            if s >= 80 { return AppTheme.success }
            if s >= 50 { return AppTheme.orange }
            return AppTheme.danger
        }()
        let nativeLabel: String = {
            if let n = rep.isNative { return n ? "原生 IP" : "广播 IP" }
            return "未知"
        }()

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("纯净度评分"))
                        .font(.system(size: 10.5))
                        .foregroundColor(mutedText)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(L(rep.score != nil ? "\(rep.score!)" : "—"))
                            .font(.system(size: 22, weight: .bold, design: .monospaced))
                            .foregroundColor(scoreColor)
                        if rep.score != nil {
                            Text(L("/ 100"))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(mutedText)
                        }
                    }
                    Text(L(rep.level.isEmpty ? (rep.riskEvaluated ? "已评估" : "风险受限") : rep.level))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(scoreColor)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(scoreColor.opacity(0.12)))

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        if !rep.type.isEmpty {
                            repPill(rep.type, color: AppTheme.info)
                        }
                        repPill(nativeLabel, color: rep.isNative == true ? AppTheme.success : AppTheme.orange)
                        if !rep.country.isEmpty {
                            repPill(rep.country, color: AppTheme.cyan)
                        }
                        if let abuse = rep.abuseScore {
                            repPill("滥用 \(abuse)", color: abuse >= 50 ? AppTheme.danger : (abuse >= 20 ? AppTheme.orange : AppTheme.success))
                        }
                    }
                    HStack(spacing: 8) {
                        if !rep.asn.isEmpty {
                            Text(L(rep.asn))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(primaryText)
                        }
                        if !rep.org.isEmpty {
                            Text(L(rep.org))
                                .font(.system(size: 11))
                                .foregroundColor(mutedText)
                                .lineLimit(1)
                        }
                    }
                    HStack(spacing: 8) {
                        if !rep.provider.isEmpty {
                            Text(L("来源：\(rep.provider)"))
                                .font(.system(size: 10.5))
                                .foregroundColor(mutedText)
                        }
                        Text(L(rep.cached ? "缓存命中" : "实时检测"))
                            .font(.system(size: 10.5))
                            .foregroundColor(rep.cached ? mutedText : AppTheme.sidebarActive)
                    }
                }
                Spacer(minLength: 0)
            }

            if !rep.riskEvaluated, !rep.riskMessage.isEmpty {
                Text(L(rep.riskMessage))
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func repPill(_ text: String, color: Color) -> some View {
        Text(L(text))
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(color.opacity(0.14)))
    }

    private var ocidCard: some View {
        detailSection(title: "OCID") {
            HStack(spacing: 8) {
                Text(L(item.instanceId.isEmpty ? "—" : item.instanceId))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(mutedText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                AppButton(title: "复制", systemImage: "doc.on.doc", kind: .secondary, enabled: !item.instanceId.isEmpty) {
                    model.copyText(item.instanceId, label: "OCID")
                }
            }
        }
    }

    private func detailSection<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        detailSection(title: title, trailing: { EmptyView() }, content: content)
    }

    private func detailSection<Trailing: View, Content: View>(
        title: String,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L(title))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(primaryText)
                Spacer(minLength: 8)
                trailing()
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(AppSheetSurface.panelBg(dark)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppSheetSurface.border(dark), lineWidth: 1))
    }

    private func kvRow(_ k1: String, _ v1: String, _ k2: String, _ v2: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            kvBlock(label: k1, value: v1, mono: false)
            kvBlock(label: k2, value: v2, mono: false)
        }
    }

    private func kvSingleRow(_ label: String, _ value: String) -> some View {
        kvBlock(label: label, value: value, mono: false)
    }

    private func kvBlock(label: String, value: String, mono: Bool, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L(label))
                .font(.system(size: 10.5))
                .foregroundColor(mutedText)
            Text(L(value))
                .font(mono ? .system(size: 11.5, weight: .medium, design: .monospaced) : .system(size: 12, weight: .medium))
                .foregroundColor(highlight ? AppTheme.cyan : primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 实例上下文安全规则入口（复用 TenantSheetHost.securityRules）

private struct InstanceSecurityRulesSheetView: View {
    let item: InstanceItem
    @EnvironmentObject private var appearance: AppearanceController
    @EnvironmentObject private var session: AppSession
    @StateObject private var rulesModel = TenantsViewModel()

    private var targetTenant: TenantItem {
        var t = TenantItem()
        t.id = item.tenantId > 0 ? item.tenantId : (Int64(item.tenantIdStr) ?? 0)
        t.tenantId = item.tenantIdStr.isEmpty ? "\(t.id)" : item.tenantIdStr
        t.tenancyName = item.tenancyName
        t.userName = item.userName
        t.region = item.regionCode.isEmpty ? item.regionName : item.regionCode
        return t
    }

    var body: some View {
        let t = targetTenant
        return TenantSheetHost(sheet: .securityRules(t), model: rulesModel)
            .environmentObject(appearance)
            .environmentObject(session)
            .onAppear {
                rulesModel.rulesTab = "ingress"
                rulesModel.ingressRules = []
                rulesModel.egressRules = []
                rulesModel.showAddRule = false
                rulesModel.loadSecurityRules(t)
            }
    }
}
