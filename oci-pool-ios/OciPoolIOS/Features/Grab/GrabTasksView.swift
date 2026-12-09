import SwiftUI

/// 07 · 抢机任务（预开列表）：4 格调度汇总、状态筛选、任务卡与手动开机/启停控制
struct GrabTasksView: View {
    enum TaskTab: String, CaseIterable, Hashable {
        case all = "全部"
        case running = "运行中"
        case paused = "已暂停"
        case done = "已完成"
    }

    let session: AppSession
    let palette: AppPalette
    let density: DensityMode

    @State private var selectedTab: TaskTab = .running
    @State private var showBatchActionsSheet: Bool = false
    @State private var busyTaskIds: Set<Int64> = []

    private var isInitialCoreLoading: Bool {
        session.isInitialLoading(.core) && session.bootTasks.isEmpty
    }

    private var filteredTasks: [BootTaskItem] {
        switch selectedTab {
        case .all: return session.bootTasks
        case .running: return session.bootTasks.filter(\.isRunning)
        case .paused: return session.bootTasks.filter { $0.status == .queued }
        case .done: return session.bootTasks.filter { $0.status == .done }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: density.sectionSpacing) {
                // 单行紧凑顶栏
                HStack(spacing: 7) {
                    Text(L("预开列表"))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    StatusPill(
                        text: "运行中 \(session.bootTasks.filter(\.isRunning).count)",
                        tone: .success,
                        palette: palette,
                        showDot: true
                    )
                    Spacer()

                    Button {
                        showBatchActionsSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(L("批量"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: 31)
                        .background(palette.tile)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        session.navigationPath.append(.liveBootLogs)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "terminal")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(L("日志"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: 31)
                        .background(palette.tile)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        session.navigationPath.append(.bootCreate(session.tenants.first))
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                            Text(L("新建"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 11)
                        .frame(height: 31)
                        .background(palette.accent)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // 4 格调度概览卡片（实时聚合 session.bootTasks）
                let runningTotal = session.bootTasks.filter(\.isRunning).count
                let pausedTotal = session.bootTasks.filter { $0.status == .queued }.count
                let doneTotal = session.bootTasks.filter { $0.status == .done }.count
                let todaySum = session.bootTasks.reduce(0) { $0 + $1.todayAttempts }
                let successSum = session.bootTasks.reduce(0) { $0 + $1.successCount }
                let failSum = session.bootTasks.reduce(0) { $0 + $1.failCount }

                OciCard(palette: palette, padding: 12) {
                    HStack(spacing: 0) {
                        summaryCol(title: "调度组", value: "\(session.bootTasks.count)", unit: "组", color: palette.textPrimary)
                        dividerLine
                        summaryCol(title: "运行中", value: "\(runningTotal)", unit: "个", color: palette.onSuccessSoft)
                        dividerLine
                        summaryCol(title: "今日尝试", value: "\(todaySum)", unit: "", color: palette.textPrimary)
                        dividerLine
                        VStack(spacing: 4) {
                            Text(L("成功 / 失败"))
                                .font(.system(size: 11))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                            HStack(spacing: 2) {
                                Text(L("\(successSum)")).foregroundStyle(palette.onSuccessSoft)
                                Text("/").foregroundStyle(palette.textTertiary)
                                Text(L("\(failSum)")).foregroundStyle(palette.warning)
                            }
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                // 状态分段筛选
                OciSegmentedControl(
                    items: TaskTab.allCases,
                    selection: $selectedTab,
                    title: { tab in
                        switch tab {
                        case .all: return "全部 (\(session.bootTasks.count))"
                        case .running: return "运行中 (\(runningTotal))"
                        case .paused: return "已暂停 (\(pausedTotal))"
                        case .done: return "已完成 (\(doneTotal))"
                        }
                    },
                    palette: palette
                )

                // 任务卡片列表（首屏骨架态与真实空态分离）
                if isInitialCoreLoading {
                    OciSkeletonCardList(count: 3, lineCount: 3, showActionRow: true, palette: palette)
                } else if filteredTasks.isEmpty {
                    if session.bootTasks.isEmpty {
                        OciEmptyStateCard(
                            systemImage: "bolt.slash",
                            title: "暂无抢机任务",
                            subtitle: "可下拉刷新远程后端，或点击下方按钮新建自动化开机任务。",
                            actionTitle: "新建抢机任务",
                            actionSystemImage: "plus",
                            palette: palette
                        ) {
                            session.navigationPath.append(.bootCreate(session.tenants.first))
                        }
                    } else {
                        OciEmptyStateCard(
                            systemImage: "line.3.horizontal.decrease.circle",
                            title: "当前筛选下暂无抢机任务",
                            subtitle: "当前共有 \(session.bootTasks.count) 组预开任务，可切换至「全部」查看。",
                            actionTitle: "查看全部任务",
                            actionSystemImage: "list.bullet",
                            palette: palette
                        ) {
                            selectedTab = .all
                        }
                    }
                } else {
                    ForEach(filteredTasks) { task in
                        taskCard(task)
                    }
                }

                // 底部风控提示
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textTertiary)
                    Text(L("已启用跨租户 API 请求抖动保护 · 降低封号与限流风险"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.textTertiary)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 22)
        }
        .background(palette.canvas.ignoresSafeArea())
        .refreshable {
            await session.refreshAll()
        }
        .ociActionSheet(
            isPresented: $showBatchActionsSheet,
            title: "批量调度抢机任务",
            subtitle: "共 \(session.bootTasks.count) 组预开配置",
            items: [
                OciActionSheetItem(title: "批量启动全部任务", subtitle: "调用 /boot/batchStart 启动全部待命任务", systemImage: "play.fill") {
                    Task { await session.batchBootAction(start: true) }
                },
                OciActionSheetItem(title: "批量暂停全部任务", subtitle: "调用 /boot/batchStop 暂停全部运行中任务", systemImage: "pause.fill", isDestructive: true) {
                    Task { await session.batchBootAction(start: false) }
                }
            ],
            palette: palette
        )
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(palette.border.opacity(0.8))
            .frame(width: 1, height: 32)
    }

    private func summaryCol(title: String, value: String, unit: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(L(title))
                .font(.system(size: 11))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(L(value))
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(color)
                if !unit.isEmpty {
                    Text(L(unit))
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func taskCard(_ task: BootTaskItem) -> some View {
        OciCard(palette: palette, padding: density.cardPadding) {
            VStack(alignment: .leading, spacing: 10) {
                // 标题与状态
                HStack(spacing: 6) {
                    Text(L(session.isMasked ? PrivacyMasker.maskName(task.tenantName) : task.tenantName))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Text("·").foregroundStyle(palette.textTertiary)
                    Text(L(task.taskName))
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    StatusPill(
                        text: task.status.rawValue,
                        tone: statusTone(for: task.status),
                        palette: palette,
                        showDot: task.status != .backoff
                    )
                }

                // 区域 + 架构
                HStack(spacing: 7) {
                    Text(L("\(task.regionFlag) \(task.regionCode) (\(task.availabilityDomains))"))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                    Text(L(task.architecture))
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }

                // 单行规格条
                OciRecessedBox(palette: palette, padding: 9) {
                    Text(L(task.specSummary))
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }

                // 容量退避告警条（若有）
                if let warn = task.warningNote {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.warning)
                            .padding(.top, 1)
                        Text(L(warn))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.onWarningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.warningSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.warning.opacity(0.35), lineWidth: 1))
                }

                // 尝试统计与策略
                HStack {
                    if task.todayAttempts > 0 || task.yesterdayAttempts > 0 {
                        HStack(spacing: 4) {
                            Text(L("昨日 \(task.yesterdayAttempts) · 今日 \(task.todayAttempts)"))
                                .foregroundStyle(palette.textSecondary)
                            Text("·").foregroundStyle(palette.textTertiary)
                            Text(L("失败 \(task.failCount)"))
                                .foregroundStyle(palette.warning)
                            Text("·").foregroundStyle(palette.textTertiary)
                            Text(L("成功 \(task.successCount)"))
                                .foregroundStyle(palette.onSuccessSoft)
                        }
                    } else {
                        Text(L("昨日 0 · 今日 0 · 调度池就绪"))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    Text(L(task.status == .queued ? "待唤醒" : (task.status == .backoff ? "退避 \(task.loopIntervalSeconds)s" : "\(task.loopIntervalSeconds)s / 轮")))
                        .foregroundStyle(task.status == .backoff ? palette.warning : (task.status == .running ? palette.accent : palette.textTertiary))
                }
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.85)

                Text(L(task.schedulePolicy))
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                // 底部 4 个操作按钮
                let isTaskBusy = busyTaskIds.contains(task.id)
                HStack(spacing: 6) {
                    Button {
                        guard !isTaskBusy else { return }
                        Task {
                            busyTaskIds.insert(task.id)
                            defer { busyTaskIds.remove(task.id) }
                            await session.toggleBootTask(task)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if isTaskBusy {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(task.isRunning ? palette.warning : palette.onSuccessSoft)
                            } else {
                                Image(systemName: task.isRunning ? "pause.circle" : "play")
                            }
                            Text(L(isTaskBusy ? "处理中" : (task.isRunning ? "停止" : "启动")))
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(task.isRunning ? palette.warning : palette.onSuccessSoft)
                        .frame(maxWidth: .infinity)
                        .frame(height: 31)
                        .background(task.isRunning ? palette.warningSoft : palette.successSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isTaskBusy)

                    Button {
                        guard !isTaskBusy else { return }
                        Task {
                            busyTaskIds.insert(task.id)
                            defer { busyTaskIds.remove(task.id) }
                            await session.triggerManualBoot(task)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if isTaskBusy {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(palette.accent)
                            } else {
                                Image(systemName: "bolt")
                            }
                            Text(L("手动开机"))
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 31)
                        .background(palette.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isTaskBusy)

                    Button {
                        session.navigationPath.append(.bootEdit(task))
                    } label: {
                        Label(L("配置"), systemImage: "info.circle")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 31)
                            .background(palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        session.navigationPath.append(.liveBootLogs)
                    } label: {
                        Label(L("日志"), systemImage: "doc.text")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 31)
                            .background(palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func statusTone(for status: BootTaskStatus) -> PillTone {
        switch status {
        case .running: return .success
        case .backoff: return .warning
        case .queued: return .neutral
        case .done: return .teal
        }
    }
}
