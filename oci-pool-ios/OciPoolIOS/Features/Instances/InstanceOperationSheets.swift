import SwiftUI

/// 复刻 Mac 端 `InstanceSheets.swift`：更换公网 IP（支持指定 CIDR 段或随机切换，展示旧→新 IP）
struct InstanceChangeIpSheet: View {
    let instance: InstanceItem
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var cidrInputs: [String] = [""]
    @State private var isWorking = false
    @State private var resultBanner: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(L(instance.displayName))
                                    .font(.system(size: 14.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                StatusPill(text: instance.publicIp.isEmpty ? "无公网 IP" : instance.publicIp, tone: .teal, palette: palette, mono: true)
                            }
                            Text(L("留空 CIDR 将随机更换新公网 IP（GET /oci/changeIp）；填写目标段将循环匹配指定网段（POST /oci/changeSpecIp）。"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)

                            HStack {
                                Text(L("目标 CIDR 网段（可选）"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                Button {
                                    cidrInputs.append("")
                                } label: {
                                    Label(L("添加网段"), systemImage: "plus")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                }
                                .buttonStyle(.plain)
                            }

                            ForEach(Array(cidrInputs.enumerated()), id: \.offset) { idx, _ in
                                HStack(spacing: 8) {
                                    TextField(L("例如 140.238.0.0/16"), text: Binding(
                                        get: { cidrInputs.indices.contains(idx) ? cidrInputs[idx] : "" },
                                        set: { if cidrInputs.indices.contains(idx) { cidrInputs[idx] = $0 } }
                                    ))
                                    .font(.system(size: 13, design: .monospaced))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(9)
                                    .background(palette.recessed)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(palette.border, lineWidth: 1))

                                    if cidrInputs.count > 1 {
                                        Button {
                                            cidrInputs.remove(at: idx)
                                        } label: {
                                            Image(systemName: "trash")
                                                .foregroundStyle(palette.danger)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            if let banner = resultBanner {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(palette.success)
                                    Text(L(banner))
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(palette.successSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }

                    OciPrimaryButton(title: "执行更换公网 IP", systemImage: "arrow.trianglehead.2.clockwise", isLoading: isWorking, palette: palette) {
                        Task {
                            isWorking = true
                            defer { isWorking = false }
                            let cidrs = cidrInputs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                            if session.isDemoMode {
                                resultBanner = "\(instance.publicIp) → 138.2.\(Int.random(in: 10...240)).\(Int.random(in: 10...240))"
                                session.toast.show("演示模式：公网 IP 已切换")
                                return
                            }
                            let svc = InstancesBackendService(baseURL: session.serverURL, client: session.apiClient)
                            do {
                                let msg = cidrs.isEmpty
                                    ? try await svc.changeIp(localId: instance.id)
                                    : try await svc.changeSpecIp(localId: instance.id, cidrRanges: cidrs)
                                resultBanner = msg
                                session.toast.show(msg)
                                await session.refreshAll()
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("更换公网 IP"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}

/// 复刻 Mac 端 `InstanceSheets.swift`：系统一键 DD 重装 + SSE 实时日志流（`/oci/instance/quickDD`）
struct InstanceQuickDDSheet: View {
    struct OsPreset: Identifiable, Hashable {
        let id: String
        let label: String
        let osType: String
        let osVersion: String
    }

    static let presets: [OsPreset] = [
        OsPreset(id: "debian-12", label: "Debian 12 (Bookworm)", osType: "debian", osVersion: "12"),
        OsPreset(id: "ubuntu-24.04", label: "Ubuntu 24.04 LTS", osType: "ubuntu", osVersion: "24.04"),
        OsPreset(id: "ubuntu-22.04", label: "Ubuntu 22.04 LTS", osType: "ubuntu", osVersion: "22.04"),
        OsPreset(id: "rocky-9", label: "Rocky Linux 9", osType: "rocky", osVersion: "9"),
        OsPreset(id: "alpine-3.20", label: "Alpine Linux 3.20", osType: "alpine", osVersion: "3.20")
    ]

    let instance: InstanceItem
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var selectedPreset: OsPreset = presets[0]
    @State private var ddPassword: String = ""
    @State private var isRunning: Bool = false
    @State private var logLines: [String] = []
    @State private var sseClient = OciSSEClient()

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 11) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L("目标操作系统"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            OciSelectField(
                                title: "选择目标操作系统",
                                selectedValue: selectedPreset.id,
                                options: Self.presets.map {
                                    OciSelectOption(
                                        id: $0.id,
                                        title: $0.label,
                                        subtitle: "\($0.osType) \($0.osVersion)",
                                        systemImage: "opticaldiscdrive"
                                    )
                                },
                                palette: palette,
                                onSelect: { pickedId in
                                    if let match = Self.presets.first(where: { $0.id == pickedId }) {
                                        selectedPreset = match
                                    }
                                }
                            )
                        }

                        SecureField(L("设置重装后的新 root 密码"), text: $ddPassword)
                            .font(.system(size: 13.5, design: .monospaced))
                            .padding(10)
                            .background(palette.recessed)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(palette.border, lineWidth: 1))

                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.danger)
                                .padding(.top, 1)
                            Text(L("高危操作：重装将清空实例全部磁盘数据，需确保实例已配置 SSH 密码且网络可达。"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .padding(10)
                        .background(palette.dangerSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                if !logLines.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(logLines.enumerated()), id: \.offset) { _, line in
                                Text(L(line))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(palette.terminalText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(12)
                    }
                    .frame(maxHeight: 220)
                    .background(palette.terminalBg)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Button {
                    startQuickDD()
                } label: {
                    HStack(spacing: 6) {
                        if isRunning { ProgressView().tint(.white) }
                        Text(L(isRunning ? "正在重装中…" : "开始 DD 重装 (\(selectedPreset.label))"))
                            .font(.system(size: 14, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(ddPassword.trimmingCharacters(in: .whitespaces).isEmpty || isRunning ? palette.danger.opacity(0.45) : palette.danger)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .disabled(ddPassword.trimmingCharacters(in: .whitespaces).isEmpty || isRunning)
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("系统 DD 重装"))
            .navigationBarTitleDisplayMode(.inline)
            .onDisappear {
                sseClient.stop()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) {
                        sseClient.stop()
                        dismiss()
                    }
                }
            }
        }
    }

    private func startQuickDD() {
        let pwd = ddPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pwd.isEmpty else { return }
        logLines = ["▶ 准备重装 \(instance.displayName) → \(selectedPreset.label)…"]
        if session.isDemoMode {
            logLines.append("[demo] 已模拟提交 /oci/instance/quickDD SSE 重装指令")
            session.toast.show("演示模式：已触发系统重装")
            return
        }
        isRunning = true
        sseClient.start(
            baseURL: session.serverURL,
            path: "/oci/instance/quickDD",
            body: [
                "instanceId": instance.id,
                "osType": selectedPreset.osType,
                "osVersion": selectedPreset.osVersion,
                "ddPassword": pwd
            ],
            apiClient: session.apiClient,
            onOpen: {
                logLines.append("● 已连接服务端 SSE 重装流")
            },
            onEvent: { _, payload in
                logLines.append(payload)
            },
            onClose: { err in
                isRunning = false
                if let err {
                    logLines.append("[error] \(err.localizedDescription)")
                    session.toast.show(err.localizedDescription, isError: true)
                } else {
                    logLines.append("✓ 重装流程结束")
                }
            }
        )
    }
}

/// 复刻 Mac 端 `InstanceSheets.swift`：修改 CPU / 内存规格（`/oci/updateConfig`）
struct InstanceResizeConfigSheet: View {
    let instance: InstanceItem
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var cpu: Int = 2
    @State private var memory: Int = 12
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                OciCard(palette: palette) {
                    VStack(spacing: 14) {
                        Stepper(L("CPU 核心数：\(cpu) OCPU"), value: $cpu, in: 1...24)
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        Divider().overlay(palette.border)
                        Stepper(L("物理内存：\(memory) GB"), value: $memory, in: 1...256)
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    }
                }
                OciPrimaryButton(title: "保存规格配置", isLoading: isSaving, palette: palette) {
                    Task {
                        isSaving = true
                        defer { isSaving = false }
                        if !session.isDemoMode {
                            let svc = InstancesBackendService(baseURL: session.serverURL, client: session.apiClient)
                            do {
                                let msg = try await svc.updateConfig(localId: instance.id, cpu: cpu, memory: memory)
                                session.toast.show(msg)
                                await session.refreshAll()
                                dismiss()
                            } catch {
                                session.toast.show(error.localizedDescription, isError: true)
                            }
                        } else {
                            session.toast.show("演示模式：已更新为 \(cpu)C / \(memory)G")
                            dismiss()
                        }
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("修改实例配置"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                cpu = max(1, instance.ocpus)
                memory = max(1, instance.memoryInGBs)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}

/// 独立引导卷在线扩容 / VPU 性能调优弹窗（在 init 中直接注入实例当前真实容量与 VPU，彻底消除默认值覆盖）
struct InstanceBootVolumeSheet: View {
    let instance: InstanceItem
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var sizeGB: Double
    @State private var vpu: Int
    @State private var isSubmitting: Bool = false

    private let minSizeGB: Double
    private let maxSizeGB: Double

    init(instance: InstanceItem, session: AppSession, palette: AppPalette) {
        self.instance = instance
        self.session = session
        self.palette = palette
        let currentGB = max(50, instance.bootVolumeSizeInGBs)
        let currentVpu = max(10, instance.vpusPerGB)
        self.minSizeGB = Double(currentGB)
        self.maxSizeGB = Double(max(200, currentGB + 100))
        _sizeGB = State(initialValue: Double(currentGB))
        _vpu = State(initialValue: currentVpu)
    }

    private var previewPerfText: String {
        guard let perf = InstanceDetailView.estimateBootVolumePerf(diskGB: Int(sizeGB), vpuRaw: vpu) else {
            return "调整后理论估算: —"
        }
        return "调整后理论估算: \(perf.iops.formatted()) IOPS · \(perf.throughput.formatted()) MB/s"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("引导卷容量"))
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(L("当前 \(Int(minSizeGB)) GB · OCI 仅支持在线扩容"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            Text(L("\(Int(sizeGB)) GB"))
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.accent)
                        }
                        Slider(value: $sizeGB, in: minSizeGB...maxSizeGB, step: 10)
                            .tint(palette.accent)

                        Divider().overlay(palette.border.opacity(0.7))

                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("VPU 性能档位"))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            OciSelectField(
                                title: "选择引导卷 VPU 性能档位",
                                selectedValue: String(vpu),
                                options: [
                                    OciSelectOption(id: "10", title: "10 VPU · 平衡性能", subtitle: "标准免费档位 · 适合常规业务", systemImage: "gauge.with.dots.needle.33percent", badge: "FREE"),
                                    OciSelectOption(id: "20", title: "20 VPU · 更高性能", subtitle: "高 IOPS 吞吐 · 数据库/高负载", systemImage: "gauge.with.dots.needle.50percent"),
                                    OciSelectOption(id: "60", title: "60 VPU · 极速性能", subtitle: "超高性能 NVMe 级别吞吐", systemImage: "gauge.with.dots.needle.67percent"),
                                    OciSelectOption(id: "120", title: "120 VPU · 极限性能", subtitle: "峰值吞吐档位（按量计费）", systemImage: "gauge.with.dots.needle.100percent")
                                ],
                                palette: palette,
                                onSelect: { val in
                                    if let parsed = Int(val) { vpu = parsed }
                                }
                            )
                        }

                        OciRecessedBox(palette: palette, padding: 10) {
                            HStack(spacing: 6) {
                                Image(systemName: "gauge.with.needle")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.accent)
                                Text(L(previewPerfText))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                            }
                        }
                    }
                }

                OciPrimaryButton(title: "提交在线扩容 / VPU 调优", isLoading: isSubmitting, palette: palette) {
                    Task {
                        isSubmitting = true
                        let ok = await session.updateInstanceBootVolume(
                            instance,
                            sizeGB: Int64(sizeGB),
                            vpus: vpu
                        )
                        isSubmitting = false
                        if ok { dismiss() }
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("引导卷在线调优"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
    }
}
