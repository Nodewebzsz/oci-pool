import SwiftUI

/// 03 · 系统监控（概览）：5 项真实 KPI、号池主账号画像、宿主机遥测、快捷运维动作、实时开机动态
struct MonitorDashboardView: View {
    let session: AppSession
    var appearance: AppearanceStore? = nil
    let palette: AppPalette
    let density: DensityMode

    private var isInitialCoreLoading: Bool {
        session.isInitialLoading(.core)
            && session.instances.isEmpty
            && session.tenants.isEmpty
            && session.dashboardStats.totalApiCalls == 0
            && session.dashboardStats.totalBootInstances == 0
    }

    var body: some View {
        ScrollView {
            VStack(spacing: density.sectionSpacing) {
                // 顶栏（品牌 Logo + 概览 + 语言/通知/头像）
                HStack(spacing: 8) {
                    BrandMarkView(palette: palette, size: 28)
                    Text(L("概览"))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text("OCI-POOL")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.onAccentSoft)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(palette.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Spacer()
                    if let appearance {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                appearance.toggleLocale()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "globe")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.accent)
                                Text(appearance.locale.shortLabel)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.textPrimary)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .background(palette.card)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .accessibilityLabel(L("切换界面语言"))
                    }
                    Button {
                        session.navigationPath.append(.messageCenter)
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "bell")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 34, height: 34)
                                .background(palette.card)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(palette.border, lineWidth: 1))
                            if session.unreadMessageCount > 0 {
                                Text(L(session.unreadMessageCount > 99 ? "99+" : "\(session.unreadMessageCount)"))
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4.5)
                                    .frame(minWidth: 16, minHeight: 16)
                                    .background(palette.danger)
                                    .clipShape(Capsule())
                                    .offset(x: 4, y: -3)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("站内消息中心"))

                    Button {
                        session.selectedTab = .more
                    } label: {
                        Image(systemName: "person.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.onAccent)
                            .frame(width: 34, height: 34)
                            .background(palette.accent)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("更多与外观设置"))
                }

                // 态势标题区（首屏加载态、离线态与正常运行态清晰分离）
                VStack(alignment: .leading, spacing: 6) {
                    let runningTaskCount = session.bootTasks.filter(\.isRunning).count
                    let engineText: String = {
                        if isInitialCoreLoading {
                            return "正在同步远端总览…"
                        }
                        if !session.isDemoMode && !session.endpointReachable {
                            return "远程后端 · 离线"
                        }
                        if runningTaskCount > 0 {
                            return "抢机任务 · \(runningTaskCount) 项运行中"
                        }
                        return "抢机引擎 · 待命 (0 运行)"
                    }()
                    let engineTone: PillTone = {
                        if isInitialCoreLoading { return .info }
                        if !session.isDemoMode && !session.endpointReachable { return .danger }
                        return runningTaskCount > 0 ? .success : .neutral
                    }()
                    HStack(spacing: 8) {
                        StatusPill(text: engineText, tone: engineTone, palette: palette, showDot: true)
                        OciDelayedInlineSpinner(
                            isActive: session.isDomainRefreshing(.core),
                            text: "同步中",
                            palette: palette
                        )
                    }
                    Text(L("集群运维态势"))
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    HStack(spacing: 5) {
                        Image(systemName: "cloud")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.teal)
                        if isInitialCoreLoading {
                            Text(L("正在连接远程控制面并拉取集群指标与遥测…"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.textSecondary)
                        } else {
                            let rttText = session.endpointLatencyMs > 0 ? "接口延迟 \(session.endpointLatencyMs)ms" : "实时同步中"
                            let schedText = runningTaskCount > 0 ? " · \(runningTaskCount) 项任务调度中" : " · 共 \(session.bootTasks.count) 组预开配置"
                            Text(L("多租户网关\(session.endpointReachable || session.isDemoMode ? "正常" : "异常") · \(rttText)\(schedText)"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isInitialCoreLoading {
                    OciSkeletonKpiGrid(columns: 2, count: 4, palette: palette)
                    OciSkeletonKpiGrid(columns: 3, count: 3, palette: palette)
                    OciSkeletonQuotaRows(count: 3, headerHint: "正在拉取宿主机实时遥测与吞吐曲线…", palette: palette)
                } else {
                // 5 项真实 KPI（上 2 大卡 + 下 3 小卡）
                HStack(spacing: 10) {
                    OciCard(palette: palette, padding: 13) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(L("总 API 数"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Image(systemName: "person.2")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 28, height: 28)
                                    .background(palette.accentSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            Text(L("\(session.dashboardStats.totalApiCalls)"))
                                .font(.system(size: 26, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                            let portraitTotal = session.tenantPortrait.activeCount + session.tenantPortrait.invalidCount
                            let apiStatusText = portraitTotal > 0
                                ? (session.tenantPortrait.invalidCount > 0
                                    ? "有效 \(session.tenantPortrait.activeCount) · 失效 \(session.tenantPortrait.invalidCount)"
                                    : "有效主账号 \(session.tenantPortrait.activeCount) 个")
                                : "主账号凭据总数"
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(session.tenantPortrait.invalidCount > 0 ? palette.warning : palette.teal)
                                    .frame(width: 6, height: 6)
                                Text(L(apiStatusText))
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                        }
                    }

                    OciCard(palette: palette, padding: 13) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(L("总 BOOT 实例数"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "server.rack")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.teal)
                                    .frame(width: 28, height: 28)
                                    .background(palette.tealSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            HStack(alignment: .lastTextBaseline, spacing: 4) {
                                Text(L("\(session.dashboardStats.totalBootInstances)"))
                                    .font(.system(size: 26, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.textPrimary)
                                Text(L("台"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            let runningCount = session.instances.filter(\.isRunning).count
                            let stoppedCount = max(0, session.instances.count - runningCount)
                            HStack(spacing: 4) {
                                Text(L("云实例 \(runningCount) 运行"))
                                    .foregroundStyle(palette.accent)
                                if stoppedCount > 0 {
                                    Text("·")
                                        .foregroundStyle(palette.textTertiary)
                                    Text(L("\(stoppedCount) 停"))
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        }
                    }
                }

                HStack(spacing: 9) {
                    let stats = session.dashboardStats
                    let attemptsFoot = stats.totalAttempts > 0 ? "全局累计尝试" : "暂无尝试"
                    let attemptsTone: PillTone = stats.totalAttempts > 0 ? .teal : .neutral

                    let exactRate: Double = stats.totalAttempts > 0
                        ? (Double(stats.successfulAttempts) / Double(stats.totalAttempts)) * 100.0
                        : Double(stats.successRate)
                    let rateFoot: String = (stats.totalAttempts > 0 || stats.successRate > 0)
                        ? String(format: "成功率 %.1f%%", min(100.0, max(0.0, exactRate)))
                        : "暂无尝试"
                    let rateTone: PillTone = stats.successfulAttempts > 0 ? .success : .neutral

                    let failFoot = stats.failCounts <= 0 ? "当前计数为零" : "当前失败计数"
                    let failTone: PillTone = stats.failCounts <= 0 ? .teal : .warning

                    kpiSmallCard(title: "总抢机次数", value: formatNumber(stats.totalAttempts), footText: attemptsFoot, tone: attemptsTone)
                    kpiSmallCard(title: "抢机成功次数", value: formatNumber(stats.successfulAttempts), footText: rateFoot, tone: rateTone)
                    kpiSmallCard(title: "抢机失败次数", value: formatNumber(stats.failCounts), footText: failFoot, tone: failTone)
                }

                // 号池主账号画像（/boot/tenant-portrait）
                OciCard(palette: palette, padding: density.cardPadding) {
                    VStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(palette.accent)
                                .frame(width: 26, height: 26)
                                .background(palette.accentSoft)
                                .clipShape(Circle())
                            Text(L("号池主账号画像"))
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            StatusPill(text: "有效 \(session.tenantPortrait.activeCount) 个", tone: .success, palette: palette)
                            StatusPill(text: "失效 \(session.tenantPortrait.invalidCount) 个", tone: .warning, palette: palette)
                        }

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                            portraitTile(
                                title: "升级号占比",
                                value: String(format: "%.1f%%", session.tenantPortrait.upgradedPercent),
                                detail: "升级 \(session.tenantPortrait.upgradedCount) · 免费 \(session.tenantPortrait.freeCount)"
                            )
                            portraitTile(
                                title: "企业 / 个人主体",
                                value: "\(session.tenantPortrait.corporateCount) / \(session.tenantPortrait.personalCount)",
                                detail: "主体类型已识别"
                            )
                            portraitTile(
                                title: "老号率 (≥180天)",
                                value: String(format: "%.1f%%", session.tenantPortrait.oldHalfYearPercent),
                                detail: "满半年 \(session.tenantPortrait.oldHalfYearCount) · 满一年 \(session.tenantPortrait.oldOneYearCount)"
                            )
                            portraitTile(
                                title: "多区号占比 (≥2区)",
                                value: String(format: "%.1f%%", session.tenantPortrait.multiRegionPercent),
                                detail: "多区扩展 \(session.tenantPortrait.multiRegionCount) 个"
                            )
                        }
                    }
                }

                // 宿主机实时遥测（/boot/stats）
                OciCard(palette: palette, padding: density.cardPadding) {
                    VStack(spacing: 12) {
                        HStack {
                            Label(L("宿主机实时遥测"), systemImage: "cpu")
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            StatusPill(text: session.systemMetrics.uptimeText, tone: .neutral, palette: palette, mono: true)
                        }

                        metricRow(
                            title: "中央处理器 (CPU)",
                            percentText: String(format: "%.1f%%", session.systemMetrics.cpuUsage),
                            detail: "\(session.systemMetrics.cpuPhysicalCount)核 · \(session.systemMetrics.cpuModel)",
                            ratio: session.systemMetrics.cpuUsage / 100.0,
                            tint: palette.accent
                        )
                        metricRow(
                            title: "物理内存 (RAM)",
                            percentText: String(format: "%.1f%%", session.systemMetrics.memoryUsage),
                            detail: session.systemMetrics.memoryDetailText,
                            ratio: session.systemMetrics.memoryUsage / 100.0,
                            tint: palette.teal
                        )
                        metricRow(
                            title: "存储空间 (NVMe)",
                            percentText: String(format: "%.1f%%", session.systemMetrics.diskUsage),
                            detail: session.systemMetrics.diskDetailText,
                            ratio: session.systemMetrics.diskUsage / 100.0,
                            tint: palette.warning
                        )

                        OciRecessedBox(palette: palette, padding: 11) {
                            VStack(spacing: 6) {
                                HStack {
                                    Label(L("实时网络吞吐"), systemImage: "arrow.up.arrow.down")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    HStack(spacing: 6) {
                                        Text(L("↑ \(session.systemMetrics.uploadSpeedText)"))
                                            .foregroundStyle(palette.accent)
                                        Text("·").foregroundStyle(palette.textTertiary)
                                        Text(L("↓ \(session.systemMetrics.downloadSpeedText)"))
                                            .foregroundStyle(palette.teal)
                                    }
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                }
                                let dlSeries = session.networkDownloadHistory.count >= 2
                                    ? session.networkDownloadHistory
                                    : [session.systemMetrics.downloadSpeedKBps, session.systemMetrics.downloadSpeedKBps]
                                let ulSeries = session.networkUploadHistory.count >= 2
                                    ? session.networkUploadHistory
                                    : [session.systemMetrics.uploadSpeedKBps, session.systemMetrics.uploadSpeedKBps]
                                SmoothAreaChartView(
                                    values: dlSeries,
                                    secondaryValues: ulSeries,
                                    lineColor: palette.teal,
                                    secondaryColor: palette.accent,
                                    gridColor: palette.borderStrong,
                                    height: 62
                                )
                            }
                        }
                    }
                }
                } // end if !isInitialCoreLoading

                // 快捷运维动作
                VStack(spacing: 9) {
                    OciSectionHeader(
                        title: "快捷运维动作",
                        trailingText: "刷新数据",
                        trailingAction: { Task { await session.refreshAll() } },
                        palette: palette
                    )

                    HStack(spacing: 9) {
                        quickActionButton(title: "一键开机", icon: "paperplane.fill", primary: true, tint: palette.accent) {
                            session.navigationPath.append(.bootCreate(session.tenants.first))
                        }
                        quickActionButton(title: "区域测速", icon: "gauge.with.needle", primary: false, tint: palette.teal) {
                            session.navigationPath.append(.proxyRegions(.regions))
                        }
                        quickActionButton(title: "IP 质量", icon: "checkmark.shield", primary: false, tint: palette.warning) {
                            session.navigationPath.append(.networkVps(.ipQuality))
                        }
                        quickActionButton(title: "AI 诊断", icon: "sparkles", primary: false, tint: palette.accent) {
                            session.navigationPath.append(.aiChat)
                        }
                    }
                }

                // 最新开机与捕获动态
                OciCard(palette: palette, padding: density.cardPadding) {
                    VStack(spacing: 10) {
                        HStack {
                            Label(L("最新开机与捕获动态"), systemImage: "terminal")
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Button {
                                session.navigationPath.append(.liveBootLogs)
                            } label: {
                                HStack(spacing: 2) {
                                    Text(L("全部日志"))
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.accent)
                            }
                            .buttonStyle(.plain)
                        }

                        if isInitialCoreLoading && session.openLogs.isEmpty {
                            VStack(spacing: 8) {
                                ForEach(0..<2, id: \.self) { _ in
                                    OciRecessedBox(palette: palette, padding: 10) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            OciSkeletonBlock(width: 140, height: 11, palette: palette)
                                            OciSkeletonBlock(height: 11, palette: palette)
                                        }
                                    }
                                }
                            }
                        } else if session.openLogs.isEmpty {
                            OciRecessedBox(palette: palette, padding: 12) {
                                HStack(spacing: 8) {
                                    Image(systemName: "text.alignleft")
                                        .font(.system(size: 13))
                                        .foregroundStyle(palette.textTertiary)
                                    Text(L("暂无近期开机或任务捕获动态，发起抢机后将实时显示在这里。"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                        } else {
                            ForEach(session.openLogs.prefix(3)) { entry in
                                OciRecessedBox(palette: palette, padding: 10) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(spacing: 6) {
                                            StatusPill(
                                                text: entry.level.rawValue,
                                                tone: pillTone(for: entry.level),
                                                palette: palette,
                                                mono: true
                                            )
                                            Text(L(entry.source))
                                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)
                                            Spacer()
                                            Text(L(entry.timestamp))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(palette.textTertiary)
                                        }
                                        Text(L(entry.message))
                                            .font(.system(size: 12))
                                            .foregroundStyle(palette.textSecondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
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
        .task(id: session.isDemoMode) {
            guard !session.isDemoMode else { return }
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled || session.isDemoMode { break }
                tick += 1
                if tick % 4 == 0 {
                    await session.refreshAll()
                } else {
                    await session.refreshSystemMetrics()
                }
            }
        }
    }

    private func kpiSmallCard(title: String, value: String, footText: String, tone: PillTone) -> some View {
        let dotColor: Color = {
            switch tone {
            case .success: return palette.success
            case .teal:    return palette.teal
            case .warning: return palette.warning
            case .danger:  return palette.danger
            case .accent:  return palette.accent
            case .info:    return palette.info
            case .neutral: return palette.textTertiary.opacity(0.75)
            }
        }()
        let footColor: Color = {
            switch tone {
            case .success: return palette.onSuccessSoft
            case .warning: return palette.onWarningSoft
            case .danger:  return palette.danger
            case .teal, .accent, .info: return palette.textSecondary
            case .neutral: return palette.textTertiary
            }
        }()

        return OciCard(palette: palette, padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L(title))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(L(value))
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 5) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 5.5, height: 5.5)
                    Text(L(footText))
                        .font(.system(size: 10.5, weight: tone == .neutral ? .regular : .medium))
                        .foregroundStyle(footColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
    }

    private func portraitTile(title: String, value: String, detail: String) -> some View {
        OciRecessedBox(palette: palette, padding: 11) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L(title))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                Text(L(value))
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)
                Text(L(detail))
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }

    private func metricRow(title: String, percentText: String, detail: String, ratio: Double, tint: Color) -> some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(L(title))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Text(L(percentText))
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)
                Text(L(detail))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
            }
            OciProgressBar(ratio: ratio, tint: tint, track: palette.tile)
        }
    }

    private func quickActionButton(title: String, icon: String, primary: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(primary ? palette.onAccent : tint)
                Text(L(title))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(primary ? palette.onAccent : palette.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(primary ? palette.accent : palette.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(primary ? Color.clear : palette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func pillTone(for level: LogLevel) -> PillTone {
        switch level {
        case .success: return .success
        case .warn: return .warning
        case .error: return .danger
        case .info, .all: return .neutral
        }
    }

    private func formatNumber(_ value: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
