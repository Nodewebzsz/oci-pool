import SwiftUI

/// 原生对象存储（对齐 Web `/oci/storage/page` · `oci_object_storage.ftl`）。
struct StorageView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var appearance: AppearanceController
    @StateObject private var model = StorageViewModel()

    private var dark: Bool { appearance.isDarkEffective }

    var body: some View {
        PageScaffold(
            title: "OCI 对象存储",
            subtitle: "OCI Object Storage · 存储桶与对象管理",
            systemImage: "externaldrive",
            iconColor: AppTheme.info,
            toolbar: { toolbar },
            content: {
                VStack(spacing: 0) {
                    filterBar
                        .padding(.bottom, 12)
                    if let err = model.errorText, !err.isEmpty {
                        errorBanner(err)
                            .padding(.bottom, 12)
                    }
                    if model.selectedTenantId.isEmpty == false {
                        kpiGrid
                            .padding(.bottom, 12)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        bucketPanel
                            .frame(minWidth: 260, idealWidth: 320, maxWidth: 380)
                        objectPanel
                            .frame(minWidth: 0, maxWidth: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear { model.start() }
        .onReceive(NotificationCenter.default.publisher(for: .ociReloadCurrentPage)) { _ in
            Task { await model.reloadAll(refresh: true) }
        }
        .sheet(item: $model.activeSheet) { sheet in
            StorageSheetHost(sheet: sheet, model: model)
                .environmentObject(appearance)
        }
        .environmentObject(appearance)
    }

    // MARK: - Toolbar / filter

    private var toolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary) {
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
                placeholder: "选择租户…",
                width: 220,
                allowClear: true,
                searchable: model.parentTenants.count > 5
            )
            Spacer()
            AppButton(title: "刷新桶", systemImage: "arrow.clockwise", kind: .secondary) {
                model.refreshBuckets(refresh: true)
            }
        }
        .padding(.horizontal, 16)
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
            Text(L(text))
                .font(.system(size: 12))
                .lineLimit(2)
            Spacer()
            Button(L("重试")) { Task { await model.reloadAll() } }
                .buttonStyle(PlainButtonStyle())
                .font(.system(size: 12, weight: .semibold))
            Button(action: { model.clearError() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppTheme.danger.opacity(0.8))
                    .padding(4)
            }
            .buttonStyle(PlainButtonStyle())
            .help(L("关闭提示"))
        }
        .foregroundColor(AppTheme.danger)
        .padding(12)
        .background(AppTheme.danger.opacity(0.1))
        .cornerRadius(8)
    }

    // MARK: - Bucket panel

    private var bucketPanel: some View {
        panelCard {
            panelHeader(
                title: "存储桶",
                systemImage: "externaldrive.fill",
                trailing: {
                    AppButton(title: "新建", systemImage: "plus", kind: .primary) {
                        model.openCreateBucket()
                    }
                }
            )

            SearchField(
                text: $model.bucketSearch,
                placeholder: "搜索存储桶名...",
                fillsWidth: true
            )

            Group {
                if model.selectedTenantId.isEmpty {
                    EmptyStateView(
                        icon: "externaldrive",
                        title: "请选择租户",
                        subtitle: "先在上方选择 OCI 租户以查看存储桶"
                    )
                    .frame(minHeight: 180)
                } else if (!model.hasLoadedOnce || model.bucketsLoading) && model.buckets.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        ProgressView()
                        Text(L("正在加载存储桶…"))
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.sidebarText(dark))
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.filteredBuckets.isEmpty {
                    EmptyStateView(
                        icon: "externaldrive",
                        title: "暂无存储桶",
                        subtitle: "点击右上角「创建」新建存储桶"
                    )
                    .frame(minHeight: 180)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(model.filteredBuckets) { b in
                                bucketRow(b)
                                Divider().opacity(0.3)
                            }
                            if model.hasMoreBuckets && model.bucketSearch.trimmingCharacters(in: .whitespaces).isEmpty {
                                Button(action: { model.loadMoreBuckets() }) {
                                    HStack {
                                        Spacer()
                                        if model.bucketsLoading {
                                            ProgressView().scaleEffect(0.7)
                                        }
                                        Text(L("加载更多"))
                                            .font(.system(size: 12, weight: .medium))
                                        Spacer()
                                    }
                                    .padding(.vertical, 10)
                                    .foregroundColor(AppTheme.sidebarActive)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                    .opacity(model.bucketsLoading ? 0.6 : 1.0)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func bucketRow(_ b: StorageBucketItem) -> some View {
        let active = model.selectedBucket?.name == b.name
        return HStack(alignment: .center, spacing: 8) {
            Button(action: { model.selectBucket(b) }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L(b.name))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(dark ? Color.white.opacity(0.92) : Color.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if !b.createdText.isEmpty {
                            Text(L(b.createdText))
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.sidebarText(dark))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())

            StatusBadge(text: b.accessLabel, tone: b.accessTone)

            Button(action: { model.deleteBucket(b) }) {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppTheme.danger)
                    .padding(6)
                    .background(AppTheme.danger.opacity(0.12))
                    .cornerRadius(6)
            }
            .buttonStyle(PlainButtonStyle())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(active ? AppTheme.sidebarActive.opacity(0.12) : Color.clear)
        .overlay(
            // Web：选中桶 3px accent 左边条
            Rectangle()
                .fill(active ? AppTheme.sidebarActive : Color.clear)
                .frame(width: 3)
                .padding(.vertical, 6),
            alignment: .leading
        )
        .cornerRadius(6)
    }

    // MARK: - Object & PAR panel

    private var objectPanel: some View {
        panelCard {
            panelHeader(
                title: objectTitle,
                systemImage: model.rightTab == .par ? "link" : "folder",
                trailing: {
                    if model.selectedBucket != nil {
                        HStack(spacing: 6) {
                            AppButton(title: "桶配置", systemImage: "slider.horizontal.3", kind: .secondary) {
                                model.openBucketSettings()
                            }
                            if model.rightTab == .objects {
                                AppButton(title: "上传", systemImage: "arrow.up", kind: .primary) {
                                    model.pickAndUpload()
                                }
                                AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary) {
                                    model.refreshObjects()
                                    Task { await model.loadBucketDetail() }
                                }
                            } else {
                                AppButton(title: "新建 PAR", systemImage: "plus", kind: .primary) {
                                    model.openCreatePar()
                                }
                                AppButton(title: "刷新", systemImage: "arrow.clockwise", kind: .secondary) {
                                    model.refreshParList()
                                }
                            }
                        }
                    }
                }
            )

            if model.selectedBucket != nil {
                rightTabBar
                if let detail = model.bucketDetail {
                    bucketDetailStrip(detail)
                }
            }

            Group {
                if model.selectedBucket == nil {
                    EmptyStateView(
                        icon: "hand.point.left",
                        title: "选择左侧存储桶",
                        subtitle: "查看并管理桶中的对象与预认证请求 (PAR)"
                    )
                    .frame(minHeight: 220)
                } else if model.rightTab == .par {
                    parPanelContent
                } else {
                    VStack(spacing: 0) {
                        objectHeader
                        ZStack {
                            if model.objectsLoading && model.objects.isEmpty {
                                VStack(spacing: 10) {
                                    Spacer()
                                    ProgressView()
                                    Text(L("正在加载对象列表…"))
                                        .font(.system(size: 12))
                                        .foregroundColor(AppTheme.sidebarText(dark))
                                    Spacer()
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else if model.objects.isEmpty {
                                EmptyStateView(
                                    icon: "doc",
                                    title: "桶内暂无对象",
                                    subtitle: "点击「上传」添加文件",
                                    actionTitle: "上传文件",
                                    action: { model.pickAndUpload() }
                                )
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                ScrollView {
                                    VStack(spacing: 0) {
                                        ForEach(model.objects) { o in
                                            objectRow(o)
                                            Divider().opacity(0.3)
                                        }
                                    }
                                }
                                .opacity(model.objectsLoading ? 0.6 : 1.0)
                            }

                            if model.objectsLoading && !model.objects.isEmpty {
                                VStack(spacing: 8) {
                                    ProgressView().scaleEffect(0.85)
                                    Text(L("更新中…"))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(AppTheme.sidebarText(dark))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 8).fill(AppTheme.sidebarBg(dark).opacity(0.85)))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
                            }
                        }
                        objectPager
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var rightTabBar: some View {
        HStack(spacing: 6) {
            ForEach(StorageRightTab.allCases) { tab in
                let active = model.rightTab == tab
                let count = tab == .objects ? model.objects.count : model.parActiveCount
                Button(action: { model.rightTab = tab }) {
                    HStack(spacing: 5) {
                        Text(L(tab.title))
                            .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        Text("\(count)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(active ? AppTheme.sidebarActive : AppTheme.bg3(dark))
                            .foregroundColor(active ? Color.white : AppTheme.textSecondary(dark))
                            .cornerRadius(99)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(active ? AppTheme.sidebarActive.opacity(0.14) : Color.clear)
                    .foregroundColor(active ? AppTheme.sidebarActive : AppTheme.textSecondary(dark))
                    .cornerRadius(6)
                }
                .buttonStyle(PlainButtonStyle())
            }
            Spacer()
        }
        .padding(3)
        .background(AppTheme.pageBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(7)
    }

    private func bucketDetailStrip(_ detail: StorageBucketDetail) -> some View {
        let pct = detail.freeUsagePercent
        let barColor: Color = pct >= 85 ? AppTheme.danger : (pct >= 60 ? AppTheme.orange : AppTheme.sidebarActive)
        return HStack(spacing: 12) {
            HStack(spacing: 10) {
                detailChip(label: "存储层", value: detail.storageTier)
                detailChip(label: "版本控制", value: detail.versioning)
                detailChip(label: "自动分层", value: detail.autoTiering)
                detailChip(label: "容量估算", value: "\(detail.approximateCount) objs · \(detail.sizeText)")
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Text(L("20 GB 免费参考"))
                    .font(.system(size: 10.5))
                    .foregroundColor(AppTheme.textTertiary(dark))
                ZStack(alignment: .leading) {
                    Capsule().fill(AppTheme.bg3(dark))
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(3, CGFloat(pct / 100.0) * 68))
                }
                .frame(width: 68, height: 6)
                Text(String(format: "%.1f%%", pct))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(AppTheme.sidebarText(dark))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(AppTheme.pageBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(6)
    }

    private func detailChip(label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(L(label) + ":")
                .font(.system(size: 11))
                .foregroundColor(AppTheme.textTertiary(dark))
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(AppTheme.navIcon(dark))
        }
    }

    private var parPanelContent: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                SearchField(
                    text: $model.parPrefixSearch,
                    placeholder: "按对象前缀筛选 PAR…",
                    fillsWidth: false
                )
                .frame(width: 240)
                AppButton(title: "查询", systemImage: "magnifyingglass", kind: .secondary) {
                    model.refreshParList()
                }
                Spacer()
                Text(L("生效中: \(model.parActiveCount)  ·  已过期: \(model.parExpiredCount)"))
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.textSecondary(dark))
            }

            HStack(spacing: 0) {
                Text(L("名称 / ID")).frame(maxWidth: .infinity, alignment: .leading)
                Text(L("作用范围")).frame(width: 130, alignment: .leading)
                Text(L("权限类型")).frame(width: 145, alignment: .center)
                Text(L("过期时间")).frame(width: 125, alignment: .center)
                Text(L("状态")).frame(width: 66, alignment: .center)
                Text(L("操作")).frame(width: 64, alignment: .center)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(AppTheme.textSecondary(dark))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(AppTheme.pageBg(dark))
            .cornerRadius(6)

            if model.parLoading && model.parItems.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    ProgressView()
                    Text(L("正在加载 PAR 列表…"))
                        .font(.system(size: 12))
                        .foregroundColor(AppTheme.textSecondary(dark))
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.parItems.isEmpty {
                EmptyStateView(
                    icon: "link",
                    title: "暂无预认证请求",
                    subtitle: "点击「新建 PAR」创建单对象或整桶读写外链",
                    actionTitle: "新建 PAR",
                    action: { model.openCreatePar() }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.parItems) { par in
                            parRow(par)
                            Divider().opacity(0.3)
                        }
                    }
                }
                .opacity(model.parLoading ? 0.6 : 1.0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func parRow(_ par: StorageParItem) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(par.name.isEmpty ? "—" : par.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppTheme.navIcon(dark))
                    .lineLimit(1)
                Text(par.id)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(AppTheme.textTertiary(dark))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(L(par.scopeText))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(AppTheme.sidebarText(dark))
                    .lineLimit(1)
                if par.bucketListingAction == "ListObjects" {
                    Text("ListObjects")
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(AppTheme.infoSoft(dark))
                        .foregroundColor(AppTheme.info)
                        .cornerRadius(4)
                }
            }
            .frame(width: 130, alignment: .leading)

            Text(par.accessType)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(par.isWriteAccess ? AppTheme.orangeSoft(dark) : AppTheme.cyanSoft(dark))
                .foregroundColor(par.isWriteAccess ? AppTheme.orange : AppTheme.cyan)
                .cornerRadius(4)
                .frame(width: 145, alignment: .center)

            Text(par.expiresText)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(AppTheme.textSecondary(dark))
                .frame(width: 125, alignment: .center)

            StatusBadge(
                text: par.expired ? "已过期" : "生效中",
                tone: par.expired ? .neutral : .success
            )
            .frame(width: 66, alignment: .center)

            Button(action: { model.deletePar(par) }) {
                Text(L("吊销"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppTheme.danger)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppTheme.dangerSoft(dark))
                    .cornerRadius(5)
            }
            .buttonStyle(PlainButtonStyle())
            .frame(width: 64, alignment: .center)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, appearance.density.rowPadding)
    }

    private var objectTitle: String {
        if let b = model.selectedBucket {
            return "对象列表 / \(b.name)"
        }
        return "对象列表"
    }

    private var objectHeader: some View {
        HStack(spacing: 0) {
            Text(L("名称")).frame(maxWidth: .infinity, alignment: .leading)
            Text(L("大小")).frame(width: 88, alignment: .center)
            Text(L("修改时间")).frame(maxWidth: .infinity, alignment: .leading)
            Text(L("操作")).frame(width: 160, alignment: .center)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundColor(AppTheme.sidebarText(dark))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(AppTheme.pageBg(dark).opacity(0.5))
    }

    private func objectRow(_ o: StorageObjectItem) -> some View {
        HStack(spacing: 0) {
            Text(L(o.name))
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(dark ? Color.white.opacity(0.9) : Color.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(L(o.name))

            Text(L(o.sizeText))
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(AppTheme.sidebarText(dark))
                .frame(width: 88, alignment: .center)

            Text(L(o.modifiedText))
                .font(.system(size: 11))
                .foregroundColor(AppTheme.sidebarText(dark))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(L(o.modifiedText))

            HStack(spacing: 4) {
                if o.isPreviewable {
                    iconBtn("eye", help: "预览") { model.previewObject(o) }
                }
                iconBtn("arrow.down", help: "下载") { model.downloadObject(o) }
                iconBtn("link", help: "预签名链接") { model.openPresigned(o) }
                iconBtn("trash", help: "删除", danger: true) { model.deleteObject(o) }
            }
            .frame(width: 160, alignment: .center)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, appearance.density.rowPadding)
    }

    private func iconBtn(_ system: String, help: String, danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(danger ? AppTheme.danger : AppTheme.sidebarActive)
                .padding(6)
                .background(
                    (danger ? AppTheme.danger : AppTheme.sidebarActive).opacity(0.12)
                )
                .cornerRadius(6)
        }
        .buttonStyle(PlainButtonStyle())
        .help(L(help))
    }

    private var objectPager: some View {
        HStack(spacing: 10) {
            Text(L(model.objectPageLabel))
                .font(.system(size: 11))
                .foregroundColor(AppTheme.sidebarText(dark))
            Spacer()
            Button(action: { model.objectPrevPage() }) {
                Label(L("上一页"), systemImage: "chevron.left")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(model.objectPageIndex <= 0)
            .opacity(model.objectPageIndex <= 0 ? 0.35 : 1)

            Button(action: { model.objectNextPage() }) {
                HStack(spacing: 4) {
                    Text(L("下一页")).font(.system(size: 11, weight: .medium))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(!model.objectHasNext)
            .opacity(model.objectHasNext ? 1 : 0.35)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(AppTheme.border(dark).opacity(0.5)),
            alignment: .top
        )
    }

    // MARK: - Shared

    private func panelCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.sidebarBg(dark))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppTheme.border(dark), lineWidth: 1)
        )
        .cornerRadius(8)
    }

    private func panelHeader<Trailing: View>(
        title: String,
        systemImage: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppTheme.sidebarActive)
            Text(L(title))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(dark ? Color.white.opacity(0.9) : Color.primary)
                .lineLimit(1)
            Spacer()
            trailing()
        }
    }

    // MARK: - KPI（对齐 Web obj.kpi.* 4 卡与 InstancesView 标准卡片）

    private var kpiGrid: some View {
        let buckets = model.buckets
        let publicCount = buckets.filter { $0.publicAccess != "NoPublicAccess" && !$0.publicAccess.isEmpty }.count
        let ns = model.namespace.isEmpty ? (model.selectedBucket?.namespace ?? "—") : model.namespace
        let objectCountText: String = {
            if model.selectedBucket != nil {
                return model.objectsLoading ? "..." : "\(model.objects.count)"
            }
            return "—"
        }()
        return HStack(alignment: .top, spacing: 12) {
            kpiCard(icon: "externaldrive", color: AppTheme.info,
                    label: "存储桶数量", value: "\(buckets.count)")
            kpiCard(icon: "shippingbox", color: AppTheme.cyan,
                    label: "对象总数", value: objectCountText)
            kpiCard(icon: "globe",
                    color: publicCount > 0 ? AppTheme.orange : AppTheme.sidebarText(dark),
                    label: "公开访问桶", value: "\(publicCount)")
            kpiCard(icon: "number", color: AppTheme.violet,
                    label: "Namespace", value: ns.isEmpty ? "—" : ns)
        }
    }

    private func kpiCard(icon: String, color: Color, label: String, value: String) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(color.opacity(0.18))
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(L(label))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(AppTheme.textTertiary(dark))
                    .lineLimit(1)
                Text(L(value))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(AppTheme.navIcon(dark))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.sidebarBg(dark))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppTheme.border(dark), lineWidth: 1)
        )
        .cornerRadius(8)
    }

    private var loadingBox: some View {
        HStack {
            Spacer()
            ProgressView().scaleEffect(0.8)
            Text(L("加载中…"))
                .font(.system(size: 12))
                .foregroundColor(AppTheme.sidebarText(dark))
            Spacer()
        }
        .padding(.vertical, 48)
    }
}
