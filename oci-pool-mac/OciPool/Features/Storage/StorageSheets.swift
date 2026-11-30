import SwiftUI
import AppKit

/// Storage modals: create bucket / presigned URL / upload progress.
struct StorageSheetHost: View {
    let sheet: StorageSheet
    @ObservedObject var model: StorageViewModel
    @EnvironmentObject private var appearance: AppearanceController
    @Environment(\.presentationMode) private var presentationMode

    private var dark: Bool { appearance.isDarkEffective }
    private var primaryText: Color { AppSheetSurface.primaryText(dark) }
    private var mutedText: Color { AppSheetSurface.mutedText(dark) }

    var body: some View {
        switch sheet {
        case .createBucket:
            createBucketSheet
        case .bucketSettings:
            bucketSettingsSheet
        case .createPar:
            createParSheet
        case .parCreatedResult:
            parCreatedResultSheet
        case .presigned:
            presignedSheet
        case .uploadProgress:
            uploadSheet
        }
    }

    private func chrome<Content: View, Footer: View>(
        title: String,
        systemImage: String? = nil,
        width: CGFloat = 440,
        height: CGFloat = 320,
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

    // MARK: - Create bucket

    private var createBucketSheet: some View {
        chrome(title: "创建存储桶", systemImage: "externaldrive.badge.plus", width: 440, height: 300, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "创建", kind: .primary, isLoading: model.formBusy) {
                    model.submitCreateBucket()
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                FormFieldRow(label: "桶名称", required: true) {
                    AppTextField(text: $model.newBucketName, placeholder: "my-bucket-name")
                }
                FormFieldRow(label: "访问类型") {
                    SelectMenu(
                        options: StorageAccessType.allCases.map {
                            SelectOption(id: $0.rawValue, title: $0.title)
                        },
                        selection: Binding(
                            get: { model.newBucketAccess.rawValue },
                            set: { raw in
                                if let raw = raw, let v = StorageAccessType(rawValue: raw) {
                                    model.newBucketAccess = v
                                }
                            }
                        ),
                        placeholder: "选择访问类型",
                        width: 280,
                        allowClear: false
                    )
                }
                if let err = model.formError, !err.isEmpty {
                    Text(L(err))
                        .font(.system(size: 12))
                        .foregroundColor(AppSheetSurface.accentRed(dark))
                }
                Text(L("名称需全局唯一，仅小写字母、数字、连字符。"))
                    .font(.system(size: 11))
                    .foregroundColor(mutedText)
            }
        }
    }

    // MARK: - Bucket settings

    private var bucketSettingsSheet: some View {
        chrome(title: "存储桶属性配置", systemImage: "slider.horizontal.3", width: 460, height: 340, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "保存", kind: .primary, isLoading: model.formBusy) {
                    model.submitBucketSettings()
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                FormFieldRow(label: "访问类型") {
                    SelectMenu(
                        options: StorageAccessType.allCases.map { SelectOption(id: $0.rawValue, title: $0.title) },
                        selection: Binding(
                            get: { model.editBucketAccess.rawValue },
                            set: { raw in
                                if let raw = raw, let v = StorageAccessType(rawValue: raw) {
                                    model.editBucketAccess = v
                                }
                            }
                        ),
                        placeholder: "选择访问类型",
                        width: 300,
                        allowClear: false
                    )
                }
                FormFieldRow(label: "对象版本控制") {
                    SelectMenu(
                        options: StorageBucketVersioning.allCases.map { SelectOption(id: $0.rawValue, title: $0.title) },
                        selection: Binding(
                            get: { model.editBucketVersioning.rawValue },
                            set: { raw in
                                if let raw = raw, let v = StorageBucketVersioning(rawValue: raw) {
                                    model.editBucketVersioning = v
                                }
                            }
                        ),
                        placeholder: "选择版本控制策略",
                        width: 300,
                        allowClear: false
                    )
                }
                FormFieldRow(label: "自动分层") {
                    SelectMenu(
                        options: StorageBucketAutoTiering.allCases.map { SelectOption(id: $0.rawValue, title: $0.title) },
                        selection: Binding(
                            get: { model.editBucketAutoTiering.rawValue },
                            set: { raw in
                                if let raw = raw, let v = StorageBucketAutoTiering(rawValue: raw) {
                                    model.editBucketAutoTiering = v
                                }
                            }
                        ),
                        placeholder: "选择自动分层策略",
                        width: 300,
                        allowClear: false
                    )
                }
                if let err = model.formError, !err.isEmpty {
                    Text(L(err))
                        .font(.system(size: 12))
                        .foregroundColor(AppSheetSurface.accentRed(dark))
                }
            }
        }
    }

    // MARK: - Create PAR

    private var createParSheet: some View {
        let presets: [(String, String)] = [("1h", "1"), ("24h", "24"), ("7d", "168"), ("30d", "720"), ("1y", "8760")]
        return chrome(title: "创建预认证请求 (PAR)", systemImage: "link", width: 520, height: 430, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "创建", kind: .primary, isLoading: model.formBusy) {
                    model.submitCreatePar()
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                FormFieldRow(label: "名称") {
                    AppTextField(text: $model.newParName, placeholder: "留空自动生成，例如 share-release")
                }
                FormFieldRow(label: "访问权限", required: true) {
                    SelectMenu(
                        options: StorageParAccessType.allCases.map { SelectOption(id: $0.rawValue, title: $0.title) },
                        selection: Binding(
                            get: { model.newParAccessType.rawValue },
                            set: { raw in
                                if let raw = raw, let v = StorageParAccessType(rawValue: raw) {
                                    model.newParAccessType = v
                                }
                            }
                        ),
                        placeholder: "选择访问权限",
                        width: 340,
                        allowClear: false
                    )
                }
                FormFieldRow(label: "目标对象 / 前缀", required: model.newParAccessType.isSingleObject) {
                    AppTextField(
                        text: $model.newParObjectName,
                        placeholder: model.newParAccessType.isSingleObject
                            ? "必填：输入完整对象名，例如 path/file.zip"
                            : "可选：留空表示整桶，或填写对象前缀"
                    )
                }
                if !model.newParAccessType.isSingleObject {
                    FormFieldRow(label: "允许列举对象") {
                        SelectMenu(
                            options: StorageParListingAction.allCases.map { SelectOption(id: $0.rawValue, title: $0.title) },
                            selection: Binding(
                                get: { model.newParListingAction.rawValue },
                                set: { raw in
                                    if let raw = raw, let v = StorageParListingAction(rawValue: raw) {
                                        model.newParListingAction = v
                                    }
                                }
                            ),
                            placeholder: "选择列举策略",
                            width: 340,
                            allowClear: false
                        )
                    }
                }
                FormFieldRow(label: "有效期（小时）") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            ForEach(presets, id: \.0) { item in
                                let active = model.newParHoursText == item.1
                                Button(action: { model.newParHoursText = item.1 }) {
                                    Text(item.0)
                                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(active ? AppTheme.sidebarActive.opacity(0.16) : AppSheetSurface.surface2(dark))
                                        .foregroundColor(active ? AppTheme.sidebarActive : primaryText)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5)
                                                .stroke(active ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1)
                                        )
                                        .cornerRadius(5)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                        AppTextField(text: $model.newParHoursText, placeholder: "24")
                            .frame(width: 120)
                    }
                }
                if let err = model.formError, !err.isEmpty {
                    Text(L(err))
                        .font(.system(size: 12))
                        .foregroundColor(AppSheetSurface.accentRed(dark))
                }
            }
        }
    }

    // MARK: - Created PAR One-Time URL Result

    private var parCreatedResultSheet: some View {
        let fullUrl = model.createdParResult?.fullUrl ?? ""
        return chrome(title: "PAR 创建成功（链接仅展示一次）", systemImage: "key", width: 540, height: 320, footer: {
            HStack(spacing: 10) {
                AppButton(title: "复制链接", kind: .primary, enabled: !fullUrl.isEmpty) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(fullUrl, forType: .string)
                    ToastCenter.shared.success("✓ 已复制 PAR 访问链接")
                }
                AppButton(title: "关闭", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("安全提示：完整 PAR 访问 URL 仅在此处展示一次，关闭弹窗后 OCI 不再返回明文链接，请立即复制保存。"))
                    .font(.system(size: 12))
                    .foregroundColor(primaryText)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.orangeSoft(dark))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.orange, lineWidth: 1))
                    .cornerRadius(6)

                Text(L("PAR Full URL"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(mutedText)

                ScrollView {
                    Text(fullUrl)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(primaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
                .padding(10)
                .background(AppSheetSurface.surface2(dark))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.border(dark), lineWidth: 1))
                .cornerRadius(6)
            }
        }
    }

    // MARK: - Presigned

    private var presignedSheet: some View {
        chrome(title: "获取预签名链接", systemImage: "link", width: 520, height: 320, footer: {
            HStack(spacing: 10) {
                AppButton(title: "复制链接", kind: .secondary, enabled: !model.presignedURLText.isEmpty) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.presignedURLText, forType: .string)
                }
                AppButton(title: "关闭", kind: .primary) { presentationMode.wrappedValue.dismiss() }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                // Web：有效期(小时) 1-168 + hint
                HStack(spacing: 10) {
                    Text(L("有效期(小时)")).font(.system(size: 12, weight: .medium)).foregroundColor(primaryText)
                    AppTextField(text: $model.presignedHoursText, placeholder: "24")
                        .frame(width: 80)
                    Text(L("建议 ≤ 168 小时(7 天)· 超时后链接自动失效"))
                        .font(.system(size: 11))
                        .foregroundColor(mutedText)
                }
                Text(L("预签名 URL(只读)"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(mutedText)
                if model.presignedURLText.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView().scaleEffect(0.8)
                        Text(L("生成中…"))
                            .font(.system(size: 12))
                            .foregroundColor(mutedText)
                        Spacer()
                    }
                    .padding(.vertical, 24)
                } else {
                    ScrollView {
                        Text(L(model.presignedURLText))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(primaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                    .padding(10)
                    .background(AppSheetSurface.surface2(dark))
                    .cornerRadius(8)
                }
            }
        }
    }

    // MARK: - Upload

    private var uploadSheet: some View {
        chrome(title: "上传文件", systemImage: "arrow.up.circle", width: 480, height: 420, footer: {
            HStack(spacing: 10) {
                if model.uploadFinished {
                    AppButton(title: "完成", kind: .primary) { model.closeUploadSheet() }
                } else {
                    AppButton(title: "取消", kind: .secondary) { model.cancelUpload() }
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(model.uploadTasks) { task in
                            uploadRow(task)
                        }
                    }
                }
                .frame(maxHeight: 260)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(L("总体进度"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(mutedText)
                        Spacer()
                        Text(L("\(model.uploadOverallPercent)%"))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(primaryText)
                    }
                    progressBar(model.uploadOverallPercent, failed: false)
                }
            }
        }
    }

    private func uploadRow(_ task: StorageUploadTask) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L(task.fileName))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(primaryText)
                    .lineLimit(1)
                Spacer()
                Text(L(task.statusText))
                    .font(.system(size: 11))
                    .foregroundColor(task.failed ? AppSheetSurface.accentRed(dark) : mutedText)
            }
            progressBar(task.percent, failed: task.failed)
        }
    }

    private func progressBar(_ percent: Int, failed: Bool) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(AppTheme.border(dark).opacity(0.5))
                Capsule()
                    .fill(failed ? AppSheetSurface.accentRed(dark) : AppTheme.sidebarActive)
                    .frame(width: max(4, geo.size.width * CGFloat(min(100, max(0, percent))) / 100))
            }
        }
        .frame(height: 5)
    }
}
