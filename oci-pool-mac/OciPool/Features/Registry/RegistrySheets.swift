import SwiftUI

/// OCIR 弹窗集合：新建仓库 / Docker 登录指南 / 镜像详情
struct RegistrySheetHost: View {
    let sheet: RegistrySheet
    @ObservedObject var model: RegistryViewModel
    @EnvironmentObject private var appearance: AppearanceController
    @Environment(\.presentationMode) private var presentationMode

    private var dark: Bool { appearance.isDarkEffective }
    private var primaryText: Color { AppSheetSurface.primaryText(dark) }
    private var mutedText: Color { AppSheetSurface.mutedText(dark) }

    var body: some View {
        switch sheet {
        case .createRepo:
            createRepoSheet
        case .dockerGuide:
            dockerGuideSheet
        case .imageDetail:
            imageDetailSheet
        }
    }

    private func chrome<Content: View, Footer: View>(
        title: String,
        systemImage: String? = nil,
        width: CGFloat = 500,
        height: CGFloat = 420,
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

    // MARK: - 新建仓库

    private var createRepoSheet: some View {
        chrome(title: "新建容器镜像仓库", systemImage: "shippingbox", width: 500, height: 430, footer: {
            HStack(spacing: 10) {
                AppButton(title: "取消", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
                AppButton(title: "创建仓库", kind: .primary, isLoading: model.formBusy) {
                    model.submitCreateRepo()
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                FormFieldRow(label: "仓库名称", required: true) {
                    AppTextField(text: $model.newRepoName, placeholder: "app/backend")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("完整推送地址预览"))
                        .font(.system(size: 11))
                        .foregroundColor(mutedText)
                    Text(model.previewCreateUri)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(primaryText)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppSheetSurface.surface2(dark))
                        .cornerRadius(6)
                }
                Toggle(isOn: $model.newRepoPublic) {
                    Text(L("公开仓库（允许互联网匿名拉取镜像）"))
                        .font(.system(size: 12))
                        .foregroundColor(primaryText)
                }
                Toggle(isOn: $model.newRepoImmutable) {
                    Text(L("不可变镜像标签（禁止覆盖已推送的同名 Tag）"))
                        .font(.system(size: 12))
                        .foregroundColor(primaryText)
                }
                FormFieldRow(label: "README (选填)") {
                    AppTextField(text: $model.newRepoReadme, placeholder: "# 镜像用途说明")
                }
                if let err = model.formError, !err.isEmpty {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundColor(AppSheetSurface.accentRed(dark))
                }
            }
        }
    }

    // MARK: - Docker 登录指南

    private var dockerGuideSheet: some View {
        let ep = model.overview?.registryEndpoint ?? "<region-key>.ocir.io"
        let ns = model.overview?.namespace ?? "<namespace>"
        let path = model.guideRepoPath
        let steps: [(String, String)] = [
            ("1. 登录 OCIR（密码请填写 IAM 用户的 Auth Token）", model.dockerLoginCommand),
            ("2. 为本地镜像打标签", "docker tag my-local-image:latest \(path):v1"),
            ("3. 推送镜像到 OCIR", "docker push \(path):v1"),
            ("4. 拉取镜像", "docker pull \(path):v1")
        ]
        return chrome(title: "Docker / Podman 登录与推送指南", systemImage: "terminal", width: 560, height: 470, footer: {
            AppButton(title: "关闭", kind: .primary) { presentationMode.wrappedValue.dismiss() }
        }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("端点：\(ep)  ·  Namespace：\(ns)\n登录密码请在「租户管理 → 用户管理 → 凭据工作台 → Auth Token」中创建。"))
                        .font(.system(size: 12))
                        .foregroundColor(primaryText)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.infoSoft(dark))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.info.opacity(0.4), lineWidth: 1))
                        .cornerRadius(6)

                    ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(step.0)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(primaryText)
                                Spacer()
                                AppButton(title: "复制", systemImage: "doc.on.doc", kind: .secondary) {
                                    model.copyText(step.1, tip: "已复制命令")
                                }
                            }
                            Text(step.1)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundColor(primaryText)
                                .padding(9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AppSheetSurface.surface2(dark))
                                .cornerRadius(6)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 镜像详情

    private var imageDetailSheet: some View {
        let titleText: String = {
            guard let d = model.imageDetail else { return "镜像详情" }
            if !d.version.isEmpty { return "\(d.repositoryName):\(d.version)" }
            return d.displayName.isEmpty ? "镜像详情" : d.displayName
        }()
        return chrome(title: titleText, systemImage: "info.circle", width: 620, height: 500, footer: {
            AppButton(title: "关闭", kind: .secondary) { presentationMode.wrappedValue.dismiss() }
        }) {
            if model.detailLoading {
                VStack {
                    Spacer()
                    ProgressView()
                    Text(L("正在加载镜像详情…"))
                        .font(.system(size: 12))
                        .foregroundColor(mutedText)
                        .padding(.top, 8)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let d = model.imageDetail {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            detailMetric("镜像层总大小", RegistryFormat.bytes(d.layersSizeInBytes), AppTheme.cyan)
                            detailMetric("Manifest 大小", RegistryFormat.bytes(d.manifestSizeInBytes), AppTheme.info)
                            detailMetric("拉取次数", "\(d.pullCount)", AppTheme.sidebarActive)
                            detailMetric("最后拉取", RegistryFormat.date(d.timeLastPulled), primaryText)
                        }

                        if !d.pullReference.isEmpty {
                            HStack(spacing: 8) {
                                Text("docker pull \(d.pullReference)")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundColor(primaryText)
                                    .lineLimit(1)
                                Spacer()
                                AppButton(title: "复制", systemImage: "doc.on.doc", kind: .secondary) {
                                    model.copyText("docker pull \(d.pullReference)", tip: "已复制拉取命令")
                                }
                            }
                            .padding(10)
                            .background(AppSheetSurface.surface2(dark))
                            .cornerRadius(6)
                        }

                        if !d.versions.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L("关联版本标签 (\(d.versions.count))"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(primaryText)
                                HStack(spacing: 6) {
                                    ForEach(d.versions.prefix(12)) { ver in
                                        StatusBadge(text: ver.version.isEmpty ? "untagged" : ver.version, tone: .info)
                                    }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("镜像层明细 (\(d.layers.count))"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(primaryText)
                            if d.layers.isEmpty {
                                Text(L("暂无层信息"))
                                    .font(.system(size: 12))
                                    .foregroundColor(mutedText)
                            } else {
                                VStack(spacing: 0) {
                                    ForEach(d.layers) { layer in
                                        HStack(spacing: 8) {
                                            Text(layer.digest)
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundColor(primaryText)
                                                .lineLimit(1)
                                            Spacer()
                                            Text(RegistryFormat.bytes(layer.sizeInBytes))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundColor(mutedText)
                                                .frame(width: 72, alignment: .trailing)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .overlay(
                                            Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark).opacity(0.6)),
                                            alignment: .bottom
                                        )
                                    }
                                }
                                .background(AppSheetSurface.surface2(dark))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.border(dark), lineWidth: 1))
                                .cornerRadius(6)
                            }
                        }
                    }
                }
            } else {
                Text(L("暂无详情数据"))
                    .font(.system(size: 12))
                    .foregroundColor(mutedText)
            }
        }
    }

    private func detailMetric(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L(label))
                .font(.system(size: 11))
                .foregroundColor(mutedText)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundColor(color)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppSheetSurface.surface2(dark))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(6)
    }
}
