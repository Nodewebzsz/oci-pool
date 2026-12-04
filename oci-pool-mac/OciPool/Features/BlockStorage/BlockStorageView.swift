import SwiftUI

/// 原生 OCI 块存储与快照管理页面，全面使用 AppTheme 语义色，适配 Claude / 经典 × 深浅色
struct BlockStorageView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var navigation: NavigationState
    @EnvironmentObject private var appearance: AppearanceController
    @StateObject private var model = BlockStorageViewModel()

    private var dark: Bool { appearance.isDarkEffective }

    var body: some View {
        PageScaffold(
            title: "OCI 块存储",
            subtitle: "OCI Block Storage · 独立数据盘、引导卷、快照与 200 GB / 5 快照免费配额",
            systemImage: "internaldrive",
            iconColor: AppTheme.cyan,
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
                    mainTableCard
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onAppear { model.start() }
        .onChange(of: navigation.blockStorageOpenToken) { _ in
            model.consumePendingTenantJump()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ociReloadCurrentPage)) { _ in
            Task { await model.reloadAll(refresh: true) }
        }
        .sheet(item: $model.activeSheet) { sheet in
            BlockStorageSheetHost(sheet: sheet, model: model)
                .environmentObject(appearance)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            AppButton(title: "新建数据盘", systemImage: "plus", kind: .primary) {
                model.openCreateVolume()
            }
            .disabled(model.overview == nil || !model.canManage)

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
                StatusBadge(text: ov.regionLabel.isEmpty ? ov.region : "\(ov.regionLabel) (\(ov.region))", tone: .info)
            }
            Spacer()
            AppTextField(text: $model.search, placeholder: "搜索卷名称、实例或 AD…")
                .frame(width: 220)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).font(.system(size: 12)).lineLimit(2)
            Spacer()
            Button(L("重试")) { Task { await model.reloadAll() } }
                .buttonStyle(PlainButtonStyle())
                .font(.system(size: 12, weight: .semibold))
            Button(action: { model.clearError() }) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(PlainButtonStyle())
        }
        .foregroundColor(AppTheme.danger)
        .padding(12)
        .background(AppTheme.dangerSoft(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.danger.opacity(0.35), lineWidth: 1))
        .cornerRadius(8)
    }

    private var kpiGrid: some View {
        let s = model.overview!.summary
        let sPct = s.storagePercent
        let bPct = s.backupPercent
        let sColor: Color = sPct >= 100 ? AppTheme.danger : (sPct >= 80 ? AppTheme.orange : AppTheme.success)
        let bColor: Color = bPct >= 100 ? AppTheme.danger : (bPct >= 80 ? AppTheme.orange : AppTheme.success)

        return HStack(spacing: 12) {
            progressKpi(
                title: "总块存储（免费 \(s.freeStorageLimitGb) GB）",
                value: "\(s.totalStorageGb) GB",
                tail: "/ \(s.freeStorageLimitGb) GB",
                badge: String(format: "%.0f%%", sPct),
                percent: sPct,
                barColor: sColor
            )
            simpleKpi("独立数据盘", "\(s.blockVolumeCount) 块", "已挂载 \(s.attachedBlockVolumeCount) · \(s.blockVolumeTotalGb) GB", AppTheme.cyan)
            simpleKpi("引导卷", "\(s.bootVolumeCount) 块", "游离未挂载 \(s.unattachedBootVolumeCount) · \(s.bootVolumeTotalGb) GB", AppTheme.info)
            progressKpi(
                title: "快照备份（免费 \(s.freeBackupLimit) 个）",
                value: "\(s.totalBackupUniqueGb) GB",
                tail: "唯一占用",
                badge: "\(s.totalBackupCount)/\(s.freeBackupLimit)",
                percent: bPct,
                barColor: bColor
            )
        }
    }

    private func simpleKpi(_ title: String, _ value: String, _ sub: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L(title)).font(.system(size: 11, weight: .medium)).foregroundColor(AppTheme.textSecondary(dark))
            Text(L(value)).font(.system(size: 18, weight: .bold, design: .monospaced)).foregroundColor(color)
            Text(L(sub)).font(.system(size: 11)).foregroundColor(AppTheme.textTertiary(dark)).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 82, maxHeight: 82, alignment: .topLeading)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    private func progressKpi(title: String, value: String, tail: String, badge: String, percent: Double, barColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L(title)).font(.system(size: 11, weight: .medium)).foregroundColor(AppTheme.textSecondary(dark)).lineLimit(1)
                Spacer()
                Text(badge).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundColor(barColor)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.system(size: 17, weight: .bold, design: .monospaced)).foregroundColor(AppTheme.navIcon(dark))
                Text(L(tail)).font(.system(size: 11)).foregroundColor(AppTheme.textTertiary(dark))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(AppTheme.bg3(dark))
                    RoundedRectangle(cornerRadius: 3).fill(barColor)
                        .frame(width: max(geo.size.width * CGFloat(percent / 100.0), percent > 0 ? 4 : 0))
                }
            }
            .frame(height: 5)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 82, maxHeight: 82, alignment: .topLeading)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    private var mainTableCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(BlockStorageTab.allCases) { tab in
                    let active = model.activeTab == tab
                    let count: Int = {
                        switch tab {
                        case .blockVolumes: return model.overview?.blockVolumes.count ?? 0
                        case .bootVolumes: return model.overview?.bootVolumes.count ?? 0
                        case .bootBackups: return model.overview?.bootVolumeBackups.count ?? 0
                        case .volumeBackups: return model.overview?.volumeBackups.count ?? 0
                        }
                    }()
                    Button(action: { model.activeTab = tab }) {
                        Text("\(tab.title) (\(count))")
                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                            .foregroundColor(active ? AppTheme.sidebarActive : AppTheme.textSecondary(dark))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(active ? AppTheme.sidebarActive.opacity(0.14) : AppTheme.bg3(dark))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? AppTheme.sidebarActive : AppTheme.border(dark), lineWidth: 1))
                            .cornerRadius(6)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark)), alignment: .bottom)

            if model.loading && model.overview == nil {
                VStack {
                    Spacer()
                    ProgressView()
                    Text(L("正在加载块存储与快照…")).font(.system(size: 12)).foregroundColor(AppTheme.textTertiary(dark)).padding(.top, 8)
                    Spacer()
                }
            } else {
                switch model.activeTab {
                case .blockVolumes: blockVolumesList
                case .bootVolumes: bootVolumesList
                case .bootBackups: backupsList(model.filteredBootBackups, isBoot: true)
                case .volumeBackups: backupsList(model.filteredVolumeBackups, isBoot: false)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.sidebarBg(dark))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.border(dark), lineWidth: 1))
        .cornerRadius(8)
    }

    private func stateTone(_ st: String) -> StatusTone {
        switch st.uppercased() {
        case "AVAILABLE", "ATTACHED": return .success
        case "PROVISIONING", "CREATING", "ATTACHING", "RESTORING": return .info
        case "FAULTY", "TERMINATING": return .danger
        default: return .neutral
        }
    }

    private var blockVolumesList: some View {
        let rows = model.filteredBlockVolumes
        return Group {
            if rows.isEmpty {
                emptyBox("暂无独立数据盘")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { vol in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(vol.displayName).font(.system(size: 12.5, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                                    Text(vol.availabilityDomain).font(.system(size: 10.5, design: .monospaced)).foregroundColor(AppTheme.textTertiary(dark))
                                }
                                .frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(vol.sizeInGBs) GB").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundColor(AppTheme.navIcon(dark))
                                    Text(L(vol.vpusLabel)).font(.system(size: 10.5)).foregroundColor(AppTheme.textSecondary(dark))
                                }
                                .frame(width: 120, alignment: .leading)

                                VStack(alignment: .leading, spacing: 2) {
                                    if vol.attached {
                                        Text(vol.attachedInstanceName).font(.system(size: 12, weight: .medium)).foregroundColor(AppTheme.navIcon(dark)).lineLimit(1)
                                        Text(vol.device.isEmpty ? "Paravirtualized" : vol.device).font(.system(size: 10.5, design: .monospaced)).foregroundColor(AppTheme.textTertiary(dark))
                                    } else {
                                        Text(L("未挂载")).font(.system(size: 11.5)).foregroundColor(AppTheme.textTertiary(dark))
                                    }
                                }
                                .frame(width: 150, alignment: .leading)

                                StatusBadge(text: vol.lifecycleState, tone: stateTone(vol.lifecycleState))
                                    .frame(width: 90, alignment: .leading)

                                HStack(spacing: 6) {
                                    if vol.attached {
                                        AppButton(title: "卸载", kind: .secondary) { model.detachVolume(vol) }.disabled(!model.canManage)
                                    } else {
                                        AppButton(title: "挂载", kind: .secondary) { model.openAttachVolume(vol) }.disabled(!model.canManage)
                                    }
                                    AppButton(title: "扩容", kind: .secondary) {
                                        model.openEditVolume(id: vol.id, name: vol.displayName, size: vol.sizeInGBs, vpus: vol.vpusPerGB, isBoot: false)
                                    }.disabled(!model.canManage)
                                    AppButton(title: "备份", kind: .secondary) {
                                        model.openCreateBackup(id: vol.id, name: vol.displayName, isBoot: false)
                                    }.disabled(!model.canManage)
                                    AppButton(title: "删除", kind: .danger) { model.deleteBlockVolume(vol) }
                                        .disabled(!model.canManage || vol.attached)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark).opacity(0.6)), alignment: .bottom)
                        }
                    }
                }
            }
        }
    }

    private var bootVolumesList: some View {
        let rows = model.filteredBootVolumes
        return Group {
            if rows.isEmpty {
                emptyBox("暂无引导卷")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { bv in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(bv.displayName).font(.system(size: 12.5, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                                    Text(bv.availabilityDomain).font(.system(size: 10.5, design: .monospaced)).foregroundColor(AppTheme.textTertiary(dark))
                                }
                                .frame(minWidth: 170, maxWidth: .infinity, alignment: .leading)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(bv.sizeInGBs) GB").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundColor(AppTheme.navIcon(dark))
                                    Text(L(bv.vpusLabel)).font(.system(size: 10.5)).foregroundColor(AppTheme.textSecondary(dark))
                                }
                                .frame(width: 120, alignment: .leading)

                                Group {
                                    if bv.attached {
                                        Text(bv.attachedInstanceName).font(.system(size: 12, weight: .medium)).foregroundColor(AppTheme.navIcon(dark)).lineLimit(1)
                                    } else {
                                        StatusBadge(text: "游离未挂载", tone: .warning)
                                    }
                                }
                                .frame(width: 150, alignment: .leading)

                                StatusBadge(text: bv.lifecycleState, tone: stateTone(bv.lifecycleState))
                                    .frame(width: 90, alignment: .leading)

                                HStack(spacing: 6) {
                                    AppButton(title: "扩容", kind: .secondary) {
                                        model.openEditVolume(id: bv.id, name: bv.displayName, size: bv.sizeInGBs, vpus: bv.vpusPerGB, isBoot: true)
                                    }.disabled(!model.canManage)
                                    AppButton(title: "快照", kind: .secondary) {
                                        model.openCreateBackup(id: bv.id, name: bv.displayName, isBoot: true)
                                    }.disabled(!model.canManage)
                                    AppButton(title: "删除", kind: .danger) { model.deleteBootVolume(bv) }
                                        .disabled(!model.canDeleteBoot || bv.attached)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark).opacity(0.6)), alignment: .bottom)
                        }
                    }
                }
            }
        }
    }

    private func backupsList(_ rows: [BlockBackupItem], isBoot: Bool) -> some View {
        Group {
            if rows.isEmpty {
                emptyBox("暂无快照备份记录")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { b in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(b.displayName).font(.system(size: 12.5, weight: .semibold)).foregroundColor(AppTheme.navIcon(dark))
                                    Text(L("来源：\(b.sourceVolumeName.isEmpty ? "—" : b.sourceVolumeName)"))
                                        .font(.system(size: 11)).foregroundColor(AppTheme.textSecondary(dark))
                                }
                                .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)

                                StatusBadge(text: b.type.isEmpty ? "INCREMENTAL" : b.type, tone: b.type.uppercased() == "FULL" ? .warning : .info)
                                    .frame(width: 110, alignment: .leading)

                                Text(L("\(b.sizeInGBs) GB / 唯一 \(b.uniqueSizeInGBs) GB"))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundColor(AppTheme.textSecondary(dark))
                                    .frame(width: 150, alignment: .leading)

                                Text(b.timeCreated)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(AppTheme.textTertiary(dark))
                                    .frame(width: 145, alignment: .leading)

                                HStack(spacing: 6) {
                                    if !isBoot {
                                        AppButton(title: "恢复新盘", kind: .secondary) { model.openCreateVolume(fromBackup: b) }
                                            .disabled(!model.canManage)
                                    }
                                    AppButton(title: "跨区复制", kind: .secondary) { model.openCopyBackup(b) }
                                        .disabled(!model.canManage)
                                    AppButton(title: "删除", kind: .danger) { model.deleteBackup(b) }
                                        .disabled(!model.canManage)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.border(dark).opacity(0.6)), alignment: .bottom)
                        }
                    }
                }
            }
        }
    }

    private func emptyBox(_ text: String) -> some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: "internaldrive").font(.system(size: 24)).foregroundColor(AppTheme.textTertiary(dark))
            Text(L(text)).font(.system(size: 12)).foregroundColor(AppTheme.textTertiary(dark))
            Spacer()
        }
    }
}
