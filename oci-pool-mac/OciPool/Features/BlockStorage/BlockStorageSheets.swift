import SwiftUI

/// 块存储与快照弹窗集合
struct BlockStorageSheetHost: View {
    let sheet: BlockStorageSheet
    @ObservedObject var model: BlockStorageViewModel
    @EnvironmentObject private var appearance: AppearanceController
    @Environment(\.presentationMode) private var presentationMode

    private var dark: Bool { appearance.isDarkEffective }
    private var primaryText: Color { AppSheetSurface.primaryText(dark) }
    private var mutedText: Color { AppSheetSurface.mutedText(dark) }

    var body: some View {
        switch sheet {
        case .createVolume: createVolumeSheet
        case .editVolume(let isBoot): editVolumeSheet(isBoot: isBoot)
        case .attachVolume: attachVolumeSheet
        case .createBackup(let isBoot): createBackupSheet(isBoot: isBoot)
        case .copyBackup(let isBoot): copyBackupSheet(isBoot: isBoot)
        }
    }

    private func chrome<Content: View, Footer: View>(
        title: String,
        systemImage: String? = nil,
        width: CGFloat = 480,
        height: CGFloat = 390,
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

    private var createVolumeSheet: some View {
        let ads = model.overview?.availabilityDomains ?? []
        let title = model.restoreFromBackupId.isEmpty ? "新建独立数据盘" : "从备份恢复新建数据盘"
        return chrome(title: title, systemImage: "internaldrive", width: 480, height: 420, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "确认创建", kind: .primary, isLoading: model.formBusy) { model.submitCreateVolume() }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                if !model.restoreFromBackupLabel.isEmpty {
                    Text(L("源备份：\(model.restoreFromBackupLabel)"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(AppTheme.sidebarActive)
                }
                FormFieldRow(label: "可用性域 (AD)", required: true) {
                    SelectMenu(
                        options: ads.map { SelectOption(id: $0, title: $0) },
                        selection: Binding(get: { model.newVolAd.isEmpty ? nil : model.newVolAd }, set: { model.newVolAd = $0 ?? "" }),
                        placeholder: "选择可用性域",
                        width: 300,
                        allowClear: false
                    )
                }
                FormFieldRow(label: "数据盘名称") {
                    AppTextField(text: $model.newVolName, placeholder: "留空自动生成")
                }
                HStack(spacing: 12) {
                    FormFieldRow(label: "容量 (GB)", required: true) {
                        AppTextField(text: $model.newVolSizeText, placeholder: "50")
                    }
                    FormFieldRow(label: "性能 (VPUs/GB)") {
                        SelectMenu(
                            options: ["0", "10", "20", "30"].map { SelectOption(id: $0, title: "\($0) VPUs/GB") },
                            selection: Binding(get: { model.newVolVpusText }, set: { model.newVolVpusText = $0 ?? "10" }),
                            placeholder: "10 VPUs/GB",
                            width: 160,
                            allowClear: false
                        )
                    }
                }
                if let err = model.formError, !err.isEmpty {
                    Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark))
                }
            }
        }
    }

    private func editVolumeSheet(isBoot: Bool) -> some View {
        chrome(title: isBoot ? "引导卷扩容 / 调优" : "数据盘扩容 / 调优", systemImage: "slider.horizontal.3", width: 460, height: 340, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "保存修改", kind: .primary, isLoading: model.formBusy) { model.submitEditVolume(isBoot: isBoot) }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                FormFieldRow(label: "显示名称") {
                    AppTextField(text: $model.editTargetName, placeholder: "卷名称")
                }
                HStack(spacing: 12) {
                    FormFieldRow(label: "目标容量 (GB)", required: true) {
                        AppTextField(text: $model.editSizeText, placeholder: "50")
                    }
                    FormFieldRow(label: "性能 (VPUs/GB)") {
                        SelectMenu(
                            options: ["0", "10", "20", "30", "40", "50", "60", "80", "100", "120"].map {
                                SelectOption(id: $0, title: "\($0) VPUs/GB")
                            },
                            selection: Binding(get: { model.editVpusText }, set: { model.editVpusText = $0 ?? "10" }),
                            placeholder: "10 VPUs/GB",
                            width: 160,
                            allowClear: false
                        )
                    }
                }
                if let err = model.formError, !err.isEmpty {
                    Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark))
                }
            }
        }
    }

    private var attachVolumeSheet: some View {
        let candidates = model.attachCandidateInstances(for: model.attachTargetVolume)
        return chrome(title: "挂载数据盘（半虚拟化）", systemImage: "link", width: 480, height: 340, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "确认挂载", kind: .primary, isLoading: model.formBusy) { model.submitAttachVolume() }
                    .disabled(model.attachInstanceId.isEmpty)
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                FormFieldRow(label: "目标计算实例", required: true) {
                    SelectMenu(
                        options: candidates.map { SelectOption(id: $0.id, title: "\($0.displayName) (\($0.lifecycleState))") },
                        selection: Binding(get: { model.attachInstanceId.isEmpty ? nil : model.attachInstanceId }, set: { model.attachInstanceId = $0 ?? "" }),
                        placeholder: candidates.isEmpty ? "当前可用域无可挂载实例" : "选择计算实例",
                        width: 310,
                        allowClear: false
                    )
                }
                Toggle(isOn: $model.attachReadOnly) {
                    Text(L("以只读模式挂载 (Read-Only)")).font(.system(size: 12)).foregroundColor(primaryText)
                }
                Toggle(isOn: $model.attachShareable) {
                    Text(L("允许多实例共享挂载 (Shareable)")).font(.system(size: 12)).foregroundColor(primaryText)
                }
                if let err = model.formError, !err.isEmpty {
                    Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark))
                }
            }
        }
    }

    private func createBackupSheet(isBoot: Bool) -> some View {
        chrome(title: isBoot ? "创建引导卷快照" : "创建数据盘备份", systemImage: "camera", width: 460, height: 320, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "创建快照", kind: .primary, isLoading: model.formBusy) { model.submitCreateBackup(isBoot: isBoot) }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("来源卷：\(model.backupTargetLabel)")).font(.system(size: 12)).foregroundColor(mutedText)
                FormFieldRow(label: "快照名称") {
                    AppTextField(text: $model.backupName, placeholder: "snap-name")
                }
                FormFieldRow(label: "备份模式") {
                    SelectMenu(
                        options: [
                            SelectOption(id: "INCREMENTAL", title: "增量备份 (INCREMENTAL · 省空间)"),
                            SelectOption(id: "FULL", title: "全量备份 (FULL · 独立完整)")
                        ],
                        selection: Binding(get: { model.backupType }, set: { model.backupType = $0 ?? "INCREMENTAL" }),
                        placeholder: "选择备份模式",
                        width: 300,
                        allowClear: false
                    )
                }
                if let err = model.formError, !err.isEmpty {
                    Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark))
                }
            }
        }
    }

    private func copyBackupSheet(isBoot: Bool) -> some View {
        let others = (model.overview?.subscribedRegions ?? []).filter { $0.regionName != model.overview?.region }
        let candidates = others.isEmpty ? (model.overview?.subscribedRegions ?? []) : others
        return chrome(title: "跨区域复制快照", systemImage: "globe", width: 460, height: 320, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "开始复制", kind: .primary, isLoading: model.formBusy) { model.submitCopyBackup(isBoot: isBoot) }
                    .disabled(model.copyDestinationRegion.isEmpty)
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                FormFieldRow(label: "目标订阅区域", required: true) {
                    SelectMenu(
                        options: candidates.map { SelectOption(id: $0.regionName, title: "\($0.regionLabel) (\($0.regionName))") },
                        selection: Binding(get: { model.copyDestinationRegion.isEmpty ? nil : model.copyDestinationRegion }, set: { model.copyDestinationRegion = $0 ?? "" }),
                        placeholder: candidates.isEmpty ? "暂无其他订阅区域" : "选择目标区域",
                        width: 300,
                        allowClear: false
                    )
                }
                FormFieldRow(label: "目标副本名称") {
                    AppTextField(text: $model.copyDisplayName, placeholder: "backup-copy")
                }
                if let err = model.formError, !err.isEmpty {
                    Text(err).font(.system(size: 12)).foregroundColor(AppSheetSurface.accentRed(dark))
                }
            }
        }
    }
}
