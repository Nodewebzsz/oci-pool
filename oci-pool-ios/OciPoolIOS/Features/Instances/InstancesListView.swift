import SwiftUI
import UIKit

/// 04 · 实例列表页（单行顶栏、搜索框、级联与状态筛选、实例规格与快捷运维操作）
struct InstancesListView: View {
    enum StateFilter: String, CaseIterable, Hashable {
        case all = "全部"
        case running = "运行中"
        case stopped = "已停止"
    }

    let session: AppSession
    let palette: AppPalette
    let density: DensityMode

    @State private var searchText: String = ""
    @State private var selectedTenant: String = "全部"
    @State private var selectedRegion: String = "全部"
    @State private var stateFilter: StateFilter = .all
    @State private var busyInstanceIds: Set<InstanceItem.ID> = []

    private var isInitialCoreLoading: Bool {
        session.isInitialLoading(.core) && session.instances.isEmpty
    }

    private var filteredInstances: [InstanceItem] {
        session.instances.filter { item in
            let matchState: Bool
            switch stateFilter {
            case .all: matchState = true
            case .running: matchState = item.isRunning
            case .stopped: matchState = !item.isRunning
            }
            let matchTenant = selectedTenant == "全部" || item.tenantName == selectedTenant
            let matchRegion = selectedRegion == "全部" || item.regionCode == selectedRegion
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchQuery = q.isEmpty
                || item.displayName.lowercased().contains(q)
                || item.publicIp.lowercased().contains(q)
                || item.tenantName.lowercased().contains(q)
                || item.instanceId.lowercased().contains(q)
            return matchState && matchTenant && matchRegion && matchQuery
        }
    }

    private var tenantChoices: [String] {
        ["全部"] + Array(Set(session.instances.map(\.tenantName))).sorted()
    }

    private var regionChoices: [String] {
        ["全部"] + Array(Set(session.instances.map(\.regionCode))).sorted()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: density.sectionSpacing) {
                // 单行紧凑顶栏
                HStack(spacing: 8) {
                    BrandMarkView(palette: palette, size: 26)
                    Text(L("实例"))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    StatusPill(text: "共 \(session.instances.count) 台", tone: .neutral, palette: palette)
                    Spacer()

                    Button {
                        session.togglePrivacyMask()
                    } label: {
                        Image(systemName: session.isMasked ? "eye.slash" : "eye")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(session.isMasked ? palette.accent : palette.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(session.isMasked ? palette.accentSoft : palette.tile)
                            .clipShape(Circle())
                            .overlay(
                                Circle().stroke(
                                    session.isMasked ? palette.accent.opacity(0.38) : palette.border,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L(session.isMasked ? "隐私脱敏已开启（点击显示完整名称）" : "隐私脱敏已关闭（点击开启全局脱敏）"))

                    Button {
                        Task { await session.refreshAll() }
                    } label: {
                        Image(systemName: "arrow.trianglehead.2.clockwise")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(palette.tile)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("刷新实例列表"))

                    Button {
                        session.navigationPath.append(.bootCreate(session.tenants.first))
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                            Text(L("快速开机"))
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(palette.accent)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // 搜索框
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.textTertiary)
                    TextField(L("搜索实例名 / IP / 租户 / OCID..."), text: $searchText)
                        .font(.system(size: 13.5))
                        .foregroundStyle(palette.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(palette.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(palette.border, lineWidth: 1)
                )

                // 级联与状态横向筛选胶囊
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        OciFilterSelectChip(
                            sheetTitle: "按父租户筛选",
                            label: selectedTenant == "全部" ? "父租户: 全部" : "租户: \(selectedTenant)",
                            selectedValue: selectedTenant,
                            options: tenantChoices.map { t in
                                OciSelectOption(
                                    id: t,
                                    title: t == "全部" ? "全部父租户" : t,
                                    subtitle: t == "全部" ? "显示所有已接入租户的实例" : "仅查看该租户下的实例",
                                    systemImage: t == "全部" ? "square.grid.2x2" : "building.2"
                                )
                            },
                            palette: palette,
                            isActive: selectedTenant != "全部",
                            onSelect: { selectedTenant = $0 }
                        )

                        OciFilterSelectChip(
                            sheetTitle: "按子区域筛选",
                            label: selectedRegion == "全部" ? "子区域: 全部" : "\(InstanceItem.flag(for: selectedRegion)) \(selectedRegion)",
                            selectedValue: selectedRegion,
                            options: regionChoices.map { r in
                                OciSelectOption(
                                    id: r,
                                    title: r == "全部" ? "全部子区域" : r,
                                    subtitle: r == "全部" ? "跨所有 OCI 区域展示" : "仅筛选该区域实例",
                                    emoji: r == "全部" ? nil : InstanceItem.flag(for: r),
                                    systemImage: r == "全部" ? "globe" : nil
                                )
                            },
                            palette: palette,
                            isActive: selectedRegion != "全部",
                            onSelect: { selectedRegion = $0 }
                        )

                        let runningCount = session.instances.filter(\.isRunning).count
                        let stoppedCount = session.instances.count - runningCount

                        stateChip(filter: .all, label: isInitialCoreLoading ? "全部" : "全部 (\(session.instances.count))", dotColor: nil)
                        stateChip(filter: .running, label: isInitialCoreLoading ? "运行中" : "运行中 (\(runningCount))", dotColor: palette.teal)
                        stateChip(filter: .stopped, label: isInitialCoreLoading ? "已停止" : "已停止 (\(stoppedCount))", dotColor: palette.textTertiary)
                    }
                    .padding(.vertical, 1)
                }

                // 实例卡片列表（严格区分首屏骨架态、无实例空态与筛选无结果态）
                if isInitialCoreLoading {
                    OciSkeletonCardList(count: 3, lineCount: 3, showActionRow: true, palette: palette)
                } else if filteredInstances.isEmpty {
                    if session.instances.isEmpty {
                        OciEmptyStateCard(
                            systemImage: "server.rack",
                            title: "当前暂无云实例",
                            subtitle: "可前往「抢机」发起开机任务，或在「租户」页面同步云端既有实例。",
                            actionTitle: "前往抢机中心",
                            actionSystemImage: "bolt.fill",
                            palette: palette
                        ) {
                            session.selectedTab = .grab
                        }
                    } else {
                        OciEmptyStateCard(
                            systemImage: "line.3.horizontal.decrease.circle",
                            title: "未找到匹配的实例",
                            subtitle: "请尝试调整父租户、子区域、状态筛选或清空搜索关键词。",
                            actionTitle: "重置筛选条件",
                            actionSystemImage: "arrow.counterclockwise",
                            palette: palette
                        ) {
                            searchText = ""
                            selectedTenant = "全部"
                            selectedRegion = "全部"
                            stateFilter = .all
                        }
                    }
                } else {
                    ForEach(filteredInstances) { item in
                        instanceCard(item)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 22)
        }
        .background(palette.canvas.ignoresSafeArea())
        .refreshable {
            await session.refreshAll()
        }
    }

    private func stateChip(filter: StateFilter, label: String, dotColor: Color?) -> some View {
        let active = (stateFilter == filter)
        return Button {
            stateFilter = filter
        } label: {
            HStack(spacing: 5) {
                if let dot = dotColor, !active {
                    Circle().fill(dot).frame(width: 6, height: 6)
                }
                Text(L(label))
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? palette.onAccent : palette.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(active ? palette.accent : palette.card)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(active ? Color.clear : palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func instanceCard(_ item: InstanceItem) -> some View {
        let displayIP = session.isMasked ? PrivacyMasker.maskIP(item.publicIp) : item.publicIp
        let displayTenant = session.isMasked ? PrivacyMasker.maskName(item.tenantName) : item.tenantName

        return OciCard(palette: palette, padding: density.cardPadding) {
            VStack(alignment: .leading, spacing: 10) {
                // 标题行
                HStack(spacing: 8) {
                    Image(systemName: item.isRunning ? "gauge.with.needle" : "power")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(item.isRunning ? palette.teal : palette.textTertiary)
                    Text(L(item.displayName))
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    StatusPill(
                        text: item.state.uppercased(),
                        tone: item.isRunning ? .success : .neutral,
                        palette: palette,
                        showDot: true,
                        mono: true
                    )
                }

                // 区域与所属租户
                HStack(spacing: 6) {
                    Text(L("\(item.regionFlag) \(item.regionCode) (\(item.availabilityDomain))"))
                    Text("·").foregroundStyle(palette.borderStrong)
                    Text(L(displayTenant))
                        .lineLimit(1)
                }
                .font(.system(size: 12))
                .foregroundStyle(palette.textSecondary)

                // 规格内嵌条
                OciRecessedBox(palette: palette, padding: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(L(item.shape))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(item.isRunning ? palette.accent : palette.textPrimary)
                            Text("·").foregroundStyle(palette.textTertiary)
                            Text(L("\(item.ocpus) OCPU"))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                            Text("·").foregroundStyle(palette.textTertiary)
                            Text(L("\(item.memoryInGBs) GB 内存"))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                        }
                        HStack(spacing: 6) {
                            Text(L("\(item.bootVolumeSizeInGBs) GB NVMe"))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                            Text("·").foregroundStyle(palette.textTertiary)
                            Text(L("VPU \(item.vpusPerGB)"))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }

                // IP 与状态行
                HStack(spacing: 7) {
                    Image(systemName: "globe")
                        .font(.system(size: 13))
                        .foregroundStyle(item.isRunning ? palette.teal : palette.textTertiary)
                    Text(L(displayIP))
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(item.isRunning ? palette.textPrimary : palette.textSecondary)
                        .lineLimit(1)
                    if item.isRunning {
                        Button {
                            UIPasteboard.general.string = item.publicIp
                            session.toast.show("已复制公网 IP：\(item.publicIp)")
                        } label: {
                            Text(L("复制"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(palette.accentSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    Text(L(item.hasIpv6 ? "IPv6 已开启" : "无 IPv6"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Spacer()
                    if item.isRunning {
                        HStack(spacing: 4) {
                            Circle().fill(palette.teal).frame(width: 5.5, height: 5.5)
                            Text(L("主 VNIC"))
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.teal)
                        }
                    } else {
                        Text(L("已停止"))
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textTertiary)
                    }
                }

                Text(L("创建时间: \(item.timeCreated)"))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textTertiary)

                Divider().overlay(palette.border.opacity(0.6))

                // 底部快捷操作行
                HStack(spacing: 6) {
                    Button {
                        session.navigationPath.append(.terminal(item, .ssh))
                    } label: {
                        Label(L("终端连接"), systemImage: "terminal")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(item.isRunning ? palette.textPrimary : palette.textTertiary)
                            .padding(.horizontal, 9)
                            .frame(height: 29)
                            .background(palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!item.isRunning)

                    Button {
                        session.navigationPath.append(.instanceDetail(item))
                    } label: {
                        Label(L("网络管理"), systemImage: "arrow.left.arrow.right")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .padding(.horizontal, 9)
                            .frame(height: 29)
                            .background(palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    let isPowerBusy = busyInstanceIds.contains(item.id)
                    Button {
                        guard !isPowerBusy else { return }
                        Task {
                            busyInstanceIds.insert(item.id)
                            defer { busyInstanceIds.remove(item.id) }
                            await session.toggleInstancePower(item)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if isPowerBusy {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(item.isRunning ? palette.danger : palette.onAccent)
                            } else {
                                Image(systemName: item.isRunning ? "power" : "play.fill")
                            }
                            Text(L(isPowerBusy ? "处理中" : (item.isRunning ? "停止" : "启动")))
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(item.isRunning ? palette.danger : palette.onAccent)
                        .padding(.horizontal, 9)
                        .frame(height: 29)
                        .background(item.isRunning ? palette.tile : palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isPowerBusy)

                    Spacer()

                    Button {
                        session.navigationPath.append(.instanceDetail(item))
                    } label: {
                        HStack(spacing: 2) {
                            Text(L("详情"))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .bold))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
