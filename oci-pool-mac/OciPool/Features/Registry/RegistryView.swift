import SwiftUI

/// 原生 OCI 容器镜像仓库 (OCIR) 页面，全面使用 AppTheme 语义色，适配 Claude / 经典 × 深浅色
struct RegistryView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigation: NavigationState
    @EnvironmentObject private var appearance: AppearanceController
    @StateObject private var model = RegistryViewModel()

    private var dark: Bool { appearance.isDarkEffective }

    var body: some View {
        PageScaffold(
            title: "OCI 镜像仓库",
            subtitle: "OCI Container Registry (OCIR) · 仓库、标签与 500 GB 免费层容量管理",
            systemImage: "shippingbox",
            iconColor: AppTheme.sidebarActive,
            toolbar: { toolbar },
            content: {
                VStack(spacing: 12) {
                    filterBar
                    if let err = model.errorText, !err.isEmpty {
                        errorBanner(err)
                    }
                    if model.overview != nil {
                        kpiGrid
                    }
                    HStack(alignment: .top, spacing: 12) {
                        repoPanel
                            .frame(minWidth: 260, idealWidth: 310, maxWidth: 350)
                        imagePanel
                            .frame(minWidth: 0, maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear { model.start() }
        .onChange(of: navigation.registryOpenToken) { _ in
            model.consumePendingTenantJump()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ociReloadCurrentPage)) { _ in
            Task { await model.reloadAll(refresh: true) }
        }
        .sheet(item: $model.activeSheet) { sheet in
            RegistrySheetHost(sheet: sheet, model: model)
                .environmentObject(appearance)
        }
    }

    // MARK: - Toolbar & Filter

    private var toolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: "登录指南", systemImage: "terminal", kind: .secondary) {
                model.activeSheet = .dockerGuide
            }
            .disabled(model.overview == nil)

            AppButton(title: "新建仓库", systemImage: "plus", kind: .primary) {
                model.openCreateRepoSheet()
            }
            .disabled(model.tenantIdValue == nil)

            AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary, isLoading: model.loading) {
                Task { await model.reloadAll(refresh: true) }
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 12) {
            Text(L("租户"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppTheme.sidebarText(dark))
            SelectMenu(
                options: model.parentTenants.map {
                    SelectOption(id: $0.id, title: model.tenantLabel($0))
                },
                selection: Binding(
                    get: { model.selectedTenantId.isEmpty ? nil : model.selectedTenantId },
                    set: { model.onTenantChanged($0) }
                ),
                placeholder: "选择 OCI 租户…",
                width: 240,
                allowClear: false,
                searchable: model.parentTenants.count > 5
            )
            if let ov = model.overview, !ov.region.isEmpty {
                StatusBadge(text: ov.region, tone: .info)
            }
            Spacer()
            if let ov = model.overview {
                Toggle(isOn: Binding(
                    get: { ov.isRepositoryCreatedOnFirstPush },
                    set: { model.toggleAutoCreateOnFirstPush($0) }
                )) {
                    Text(L("首次推送自动建仓"))
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textSecondary(dark))
                }
                .toggleStyle(SwitchToggleStyle())
                .disabled(model.configSaving)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.sidebarBg(dark))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppTheme.border(dark), lineWidth: 1)
        )
        .cornerRadius(8)
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text)
                .font(.system(size: 12))
                .lineLimit(2)
            Spacer()
            Button(L("重试")) { Task { await model.reloadAll() } }
                .buttonStyle(PlainButtonStyle())
                .font(.system(size: 12, weight: .semibold))
            Button(action: { model.clearError() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(PlainButtonStyle())
        }
        .foregroundColor(AppTheme.danger)
        .padding(12)
        .background(AppTheme.dangerSoft(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.danger.opacity(0.35), lineWidth: 1))
        .cornerRadius(8)
    }

    // MARK: - KPI Cards

    private var kpiGrid: some View {
        let ov = model.overview!
        let s = ov.summary
        let pct = s.freeUsagePercent
        let barColor: Color = pct >= 90 ? AppTheme.danger : (pct >= 70 ? AppTheme.orange : AppTheme.success)

        return HStack(spacing: 12) {
            kpiCard(
                title: "仓库总数",
                value: "\(s.repositoryCount)",
                sub: "公开 \(s.publicCount) · 私有 \(s.privateCount)",
                accent: AppTheme.sidebarActive
            )
            kpiCard(
                title: "镜像总数",
                value: "\(s.imageCount)",
                sub: "镜像层数 \(s.layerCount)",
                accent: AppTheme.cyan
            )
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L("已用存储（免费 \(s.freeLimitGBs) GB）"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(AppTheme.textSecondary(dark))
                    Spacer()
                    Text(String(format: "%.1f%%", pct))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(barColor)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(RegistryFormat.bytes(s.layersSizeInBytes))
                        .font(.system(size: 17, weight: .bold, design: .monospaced))
                        .foregroundColor(AppTheme.navIcon(dark))
                    Text("/ \(s.freeLimitGBs) GB")
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textTertiary(dark))
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(AppTheme.bg3(dark))
                        RoundedRectangle(cornerRadius: 3)
                            .fill(barColor)
                            .frame(width: max(geo.size.width * CGFloat(pct / 100.0), s.layersSizeInBytes > 0 ? 4 : 0))
                    }
                }
                .frame(height: 5)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 82, maxHeight: 82, alignment: .topLeading)
            .background(AppTheme.sidebarBg(dark))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
            .cornerRadius(8)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L("区域登录端点"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(AppTheme.textSecondary(dark))
                    Spacer()
                    if !ov.registryEndpoint.isEmpty {
                        Button(action: { model.copyText(ov.registryEndpoint, tip: "已复制登录端点") }) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.sidebarActive)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                Text(ov.registryEndpoint.isEmpty ? "—" : ov.registryEndpoint)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundColor(AppTheme.navIcon(dark))
                    .lineLimit(1)
                Text("NS: \(ov.namespace.isEmpty ? "—" : ov.namespace)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(AppTheme.textTertiary(dark))
                    .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 82, maxHeight: 82, alignment: .topLeading)
            .background(AppTheme.sidebarBg(dark))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
            .cornerRadius(8)
        }
    }

    private func kpiCard(title: String, value: String, sub: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L(title))
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(AppTheme.textSecondary(dark))
            Text(value)
                .font(.system(size: 19, weight: .bold, design: .monospaced))
                .foregroundColor(accent)
            Text(L(sub))
                .font(.system(size: 11))
                .foregroundColor(AppTheme.textTertiary(dark))
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 82, maxHeight: 82, alignment: .topLeading)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    // MARK: - Left Pane: Repositories

    private var repoPanel: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                AppTextField(text: $model.repoSearch, placeholder: "搜索仓库名称或 OCID…")
                HStack(spacing: 6) {
                    ForEach(RegistryVisibilityFilter.allCases) { f in
                        let active = model.visibilityFilter == f
                        Button(action: { model.visibilityFilter = f }) {
                            Text(L(f.title))
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                                .foregroundColor(active ? AppTheme.sidebarActive : AppTheme.textSecondary(dark))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(active ? AppTheme.sidebarActive.opacity(0.14) : AppTheme.bg3(dark))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(active ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1)
                                )
                                .cornerRadius(6)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }
            .padding(10)
            .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark)), alignment: .bottom)

            if model.loading && model.overview == nil {
                VStack {
                    Spacer()
                    ProgressView()
                    Text(L("正在加载容器仓库…"))
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textTertiary(dark))
                        .padding(.top, 8)
                    Spacer()
                }
            } else if model.filteredRepos.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Image(systemName: "shippingbox")
                        .font(.system(size: 24))
                        .foregroundColor(AppTheme.textTertiary(dark))
                    Text(L(model.tenantIdValue == nil ? "请先选择 OCI 租户" : "暂无容器镜像仓库"))
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textTertiary(dark))
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(model.filteredRepos) { repo in
                            repoRow(repo)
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

    private func repoRow(_ repo: RegistryRepositoryItem) -> some View {
        let active = model.selectedRepo?.id == repo.id
        return Button(action: { model.selectRepo(repo) }) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(repo.displayName)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(active ? AppTheme.sidebarActive : AppTheme.navIcon(dark))
                        .lineLimit(1)
                    Spacer()
                    StatusBadge(
                        text: repo.isPublic ? "公开" : "私有",
                        tone: repo.isPublic ? .warning : .info
                    )
                }
                HStack {
                    Text(L("\(repo.imageCount) 个镜像"))
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.textSecondary(dark))
                    Spacer()
                    Text(RegistryFormat.bytes(repo.layersSizeInBytes))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(AppTheme.textTertiary(dark))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(active ? AppTheme.sidebarActive.opacity(0.12) : AppTheme.bg3(dark).opacity(0.6))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(active ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1)
            )
            .cornerRadius(7)
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - Right Pane: Images

    private var imagePanel: some View {
        VStack(spacing: 0) {
            if let repo = model.selectedRepo {
                // Repo header
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(repo.displayName)
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundColor(AppTheme.navIcon(dark))
                            StatusBadge(text: repo.isPublic ? "公开" : "私有", tone: repo.isPublic ? .warning : .info)
                            if repo.isImmutable {
                                StatusBadge(text: "不可变", tone: .neutral)
                            }
                        }
                        HStack(spacing: 6) {
                            Text(repo.fullPath)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(AppTheme.textSecondary(dark))
                                .lineLimit(1)
                            Button(action: { model.copyText(repo.fullPath, tip: "已复制仓库 URI") }) {
                                Text(L("复制"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(AppTheme.sidebarActive)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    Spacer()
                    AppButton(
                        title: repo.isPublic ? "设为私有" : "设为公开",
                        systemImage: repo.isPublic ? "lock" : "globe",
                        kind: .secondary
                    ) {
                        model.toggleVisibility(for: repo)
                    }
                    AppButton(title: "删除仓库", systemImage: "trash", kind: .danger) {
                        model.deleteRepo(repo)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark)), alignment: .bottom)

                // Image filter bar
                HStack(spacing: 10) {
                    AppTextField(text: $model.imageSearch, placeholder: "搜索版本 Tag、Digest 或名称…")
                        .frame(width: 260)
                    Spacer()
                    Text(L("\(model.filteredImages.count) / \(model.images.count) 个镜像"))
                        .font(.system(size: 11.5))
                        .foregroundColor(AppTheme.textSecondary(dark))
                    AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary, isLoading: model.imagesLoading) {
                        Task { await model.loadImages(for: repo, refresh: true) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark)), alignment: .bottom)

                if let iErr = model.imagesError, !iErr.isEmpty {
                    Text(iErr)
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.danger)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.dangerSoft(dark))
                }

                // Image list header
                HStack(spacing: 10) {
                    Text(L("版本 Tag")).frame(width: 120, alignment: .leading)
                    Text("Digest").frame(maxWidth: .infinity, alignment: .leading)
                    Text(L("状态")).frame(width: 84, alignment: .leading)
                    Text(L("创建时间")).frame(width: 128, alignment: .leading)
                    Text(L("操作")).frame(width: 186, alignment: .trailing)
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(AppTheme.textTertiary(dark))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(AppTheme.bg3(dark).opacity(0.65))
                .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark)), alignment: .bottom)

                if model.imagesLoading && model.images.isEmpty {
                    VStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.filteredImages.isEmpty {
                    VStack(spacing: 6) {
                        Spacer()
                        Text(L("该仓库下暂无镜像版本"))
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.textTertiary(dark))
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(model.filteredImages) { img in
                                imageRow(img)
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "cube")
                        .font(.system(size: 28))
                        .foregroundColor(AppTheme.textTertiary(dark))
                    Text(L(model.tenantIdValue == nil ? "请先选择 OCI 租户" : "请从左侧选择一个镜像仓库"))
                        .font(.system(size: 13))
                        .foregroundColor(AppTheme.textTertiary(dark))
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    private func imageRow(_ img: RegistryImageItem) -> some View {
        HStack(spacing: 10) {
            Text(img.version.isEmpty ? "untagged" : img.version)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundColor(AppTheme.sidebarActive)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(AppTheme.sidebarActive.opacity(0.12))
                .cornerRadius(5)
                .frame(width: 120, alignment: .leading)

            Text(img.shortDigest)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(AppTheme.textSecondary(dark))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            StatusBadge(text: img.lifecycleState.isEmpty ? "AVAILABLE" : img.lifecycleState, tone: .success)
                .frame(width: 84, alignment: .leading)

            Text(RegistryFormat.date(img.timeCreated))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(AppTheme.textSecondary(dark))
                .frame(width: 128, alignment: .leading)

            HStack(spacing: 6) {
                if !img.pullReference.isEmpty {
                    AppButton(title: "Pull", systemImage: "doc.on.doc", kind: .secondary) {
                        model.copyText("docker pull \(img.pullReference)", tip: "已复制 docker pull 命令")
                    }
                }
                AppButton(title: "详情", systemImage: "info.circle", kind: .secondary) {
                    model.openImageDetail(img)
                }
                AppButton(title: "删除", systemImage: "trash", kind: .danger) {
                    model.deleteImage(img)
                }
            }
            .frame(width: 186, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark).opacity(0.6)), alignment: .bottom)
    }
}
