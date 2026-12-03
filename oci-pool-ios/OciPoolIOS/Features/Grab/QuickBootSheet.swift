import SwiftUI

/// F7 · 极速开机轻量预设弹窗（对齐原型 22 底部弹窗：ARM 4C24G Always Free 满配 vs AMD E2.1.Micro 保活 + 高级工作台直达）
struct QuickBootSheet: View {
    enum Preset: String, CaseIterable, Identifiable {
        case armFull
        case amdMicro

        var id: String { rawValue }

        var title: String {
            switch self {
            case .armFull: return "ARM 满配"
            case .amdMicro: return "AMD 保活"
            }
        }

        var badge: String {
            switch self {
            case .armFull: return "Always Free 推荐"
            case .amdMicro: return "轻量稳态"
            }
        }

        var shape: ComputeShape {
            switch self {
            case .armFull: return .a1Flex
            case .amdMicro: return .e2Micro
            }
        }

        var ocpu: Int { self == .armFull ? 4 : 1 }
        var memoryGB: Int { self == .armFull ? 24 : 1 }
        var diskGB: Int { 50 }

        var specSummary: String {
            switch self {
            case .armFull: return "VM.Standard.A1.Flex · 4 OCPU / 24 GB / 50 GB"
            case .amdMicro: return "VM.Standard.E2.1.Micro · 1 OCPU / 1 GB / 50 GB"
            }
        }
    }

    let tenant: TenantItem
    let preferredRegion: String?
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var selectedPreset: Preset = .armFull
    @State private var loopSeconds: Int = 45
    @State private var isSubmitting: Bool = false

    private var targetRegion: String {
        let raw = (preferredRegion?.isEmpty == false) ? preferredRegion! : tenant.regionCode
        return InstanceItem.canonicalRegionCode(from: raw)
    }

    private var displayTenantName: String {
        session.isMasked ? PrivacyMasker.maskName(tenant.name) : tenant.name
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                // 目标租户与区域胶囊（遵循全局脱敏开关）
                OciRecessedBox(palette: palette, padding: 11) {
                    HStack(spacing: 10) {
                        Text(L(InstanceItem.flag(for: targetRegion)))
                            .font(.system(size: 20))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L(displayTenantName))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Text(L("目标区域: \(targetRegion) · 自动适配 Ubuntu 24.04 官方镜像"))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        StatusPill(text: "$0.00/月", tone: .success, palette: palette, mono: true)
                    }
                }

                // 2 大 Always Free 黄金预设卡
                VStack(spacing: 9) {
                    ForEach(Preset.allCases) { preset in
                        let active = (selectedPreset == preset)
                        Button {
                            selectedPreset = preset
                        } label: {
                            HStack(spacing: 11) {
                                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 18))
                                    .foregroundStyle(active ? palette.accent : palette.textTertiary)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(L(preset.title))
                                            .font(.system(size: 14.5, weight: .bold))
                                            .foregroundStyle(palette.textPrimary)
                                        StatusPill(text: preset.badge, tone: preset == .armFull ? .success : .teal, palette: palette)
                                    }
                                    Text(L(preset.specSummary))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Spacer()
                            }
                            .padding(12)
                            .background(active ? palette.accentSoft : palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(active ? palette.accent : palette.border, lineWidth: active ? 1.5 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 轮询间隔微调条
                OciRecessedBox(palette: palette, padding: 10) {
                    HStack {
                        Text(L("轮询探测间隔"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach([30, 45, 60], id: \.self) { sec in
                                let picked = (loopSeconds == sec)
                                Button(L("\(sec)s")) {
                                    loopSeconds = sec
                                }
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(picked ? palette.onAccent : palette.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(picked ? palette.accent : palette.card)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // 提交按钮
                OciPrimaryButton(
                    title: "⚡ 立即启动\(selectedPreset.title)任务",
                    systemImage: "bolt.fill",
                    isLoading: isSubmitting,
                    palette: palette
                ) {
                    Task { await submitQuickBoot() }
                }

                // 切换至高级开机工作台
                Button {
                    dismiss()
                    session.navigationPath.append(.bootCreate(tenant))
                } label: {
                    HStack(spacing: 4) {
                        Text(L("需要自定义镜像、时段或磁盘大小？前往高级开机工作台"))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.accent)
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("极速开机预设"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submitQuickBoot() async {
        isSubmitting = true
        defer { isSubmitting = false }

        let images = await session.querySystemImages(tenantId: tenant.id, shape: selectedPreset.shape)
        let preferredImg = images.first(where: { $0.displayName.localizedCaseInsensitiveContains("ubuntu") && $0.operatingSystemVersion.contains("24") })
            ?? images.first(where: { $0.displayName.localizedCaseInsensitiveContains("ubuntu") })
            ?? images.first

        let ok = await session.submitNewBootTask(
            tenant: tenant,
            region: targetRegion,
            ad: "自动轮询",
            shape: selectedPreset.shape,
            ocpu: selectedPreset.ocpu,
            memoryGB: selectedPreset.memoryGB,
            bootVolumeGB: selectedPreset.diskGB,
            loopSeconds: loopSeconds,
            dayGap: "",
            rootPassword: "",
            image: preferredImg
        )
        if ok {
            dismiss()
        }
    }
}
