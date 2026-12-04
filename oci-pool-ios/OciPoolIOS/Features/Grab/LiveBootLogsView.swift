import SwiftUI

/// 09 · 实时开机日志流页（SSE `/system/streamLogs` 实时追踪、级别过滤、暂停与清空）
struct LiveBootLogsView: View {
    let session: AppSession
    let palette: AppPalette

    @State private var searchText: String = ""
    @State private var selectedLevel: LogLevel = .all
    @State private var isPaused: Bool = false
    @State private var autoScroll: Bool = true

    private var filteredLogs: [OpenLogEntry] {
        session.openLogs.filter { entry in
            let matchLevel = (selectedLevel == .all) || (entry.level == selectedLevel)
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchQuery = q.isEmpty
                || entry.source.lowercased().contains(q)
                || entry.message.lowercased().contains(q)
                || entry.level.rawValue.lowercased().contains(q)
            return matchLevel && matchQuery
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            // 搜索 + SSE 状态条
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textTertiary)
                    TextField(L("过滤租户、区域、错误码 (如 429 / capacity)..."), text: $searchText)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 11)
                .frame(height: 38)
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.border, lineWidth: 1))

                let statusTitle = isPaused ? "已暂停" : (session.isBootLogStreaming ? "SSE" : "连接中")
                let statusTone: PillTone = isPaused ? .warning : (session.isBootLogStreaming ? .success : .neutral)
                StatusPill(
                    text: statusTitle,
                    tone: statusTone,
                    palette: palette,
                    showDot: true,
                    mono: true
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            // 级别筛选胶囊
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    levelChip(.all, count: session.openLogs.count)
                    levelChip(.success, count: session.openLogs.filter { $0.level == .success }.count)
                    levelChip(.warn, count: session.openLogs.filter { $0.level == .warn }.count)
                    levelChip(.error, count: session.openLogs.filter { $0.level == .error }.count)
                    levelChip(.info, count: session.openLogs.filter { $0.level == .info }.count)
                }
                .padding(.horizontal, 16)
            }

            // 深色终端日志流面板
            VStack(spacing: 0) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color(hex: "4ae390"))
                        Text(L("OCI 开机日志流"))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(palette.terminalText)
                        Text("/system/streamLogs")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(palette.terminalMuted)
                    }
                    Spacer()
                    let streamLabel = isPaused ? "已暂停" : (session.isBootLogStreaming ? "已连接" : "连接中…")
                    let streamFg = isPaused ? Color(hex: "f0a34b") : (session.isBootLogStreaming ? Color(hex: "4ae390") : palette.terminalMuted)
                    let streamBg = isPaused ? Color(hex: "291c0e") : (session.isBootLogStreaming ? Color(hex: "0f291e") : Color.white.opacity(0.08))
                    Text(L(streamLabel))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(streamFg)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(streamBg)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(palette.terminalHeaderBg)

                if session.isInitialLoading(.bootLogs) && session.openLogs.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(Color(hex: "4ae390"))
                            Text(L("正在连接实时日志流并回填历史记录…"))
                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.terminalText)
                        }
                        ForEach(0..<6, id: \.self) { idx in
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color.white.opacity(0.12))
                                    .frame(width: 56, height: 11)
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color.white.opacity(0.08))
                                    .frame(maxWidth: idx.isMultiple(of: 2) ? .infinity : 210, maxHeight: 11)
                            }
                            .ociSkeletonPulse()
                        }
                        Spacer()
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else if filteredLogs.isEmpty {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: session.openLogs.isEmpty ? "waveform.path.ecg" : "line.3.horizontal.decrease.circle")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(isPaused ? Color(hex: "f0a34b") : Color(hex: "4ae390").opacity(0.85))

                        Text(L(session.openLogs.isEmpty
                             ? (isPaused ? "日志流已暂停" : (session.isBootLogStreaming ? "SSE 已连接 · 正在监听开机任务日志" : "正在连接开机日志流…"))
                             : "当前筛选条件下无匹配日志"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.terminalText)

                        Text(L(session.openLogs.isEmpty
                             ? "当前服务端日志中暂无抢机/开机任务记录。\n在「抢机」页触发手动开机或启动任务后，日志将实时推送至此。"
                             : "可清空搜索关键词或切换日志级别查看全部记录。"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.terminalMuted)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .padding(.horizontal, 24)

                        HStack(spacing: 10) {
                            if session.openLogs.isEmpty {
                                Button {
                                    session.navigationPath.append(.apiTokenSysLogs(.sysLogs))
                                } label: {
                                    Label(L("查看系统守护日志"), systemImage: "doc.text")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Color(hex: "4ae390"))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Color(hex: "0f291e"))
                                        .clipShape(Capsule())
                                        .overlay(Capsule().stroke(Color(hex: "4ae390").opacity(0.35), lineWidth: 1))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    isPaused = false
                                    session.startBootLogStream()
                                } label: {
                                    Label(L("刷新历史"), systemImage: "arrow.clockwise")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(palette.terminalText)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Color.white.opacity(0.08))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            } else {
                                Button(L("重置筛选")) {
                                    searchText = ""
                                    selectedLevel = .all
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.terminalText)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.1))
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 4)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.terminalBg)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(filteredLogs) { entry in
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 7) {
                                        Text(L(entry.timestamp))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(palette.terminalMuted)
                                        Text(L(entry.level.rawValue))
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(badgeColor(for: entry.level).fg)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(badgeColor(for: entry.level).bg)
                                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        Text(L(entry.source))
                                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                                            .foregroundStyle(palette.terminalMuted)
                                        Spacer()
                                    }
                                    Text(L(entry.message))
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(palette.terminalText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                Divider().overlay(Color.white.opacity(0.08))
                            }
                        }
                    }
                    .background(palette.terminalBg)
                }

                HStack {
                    let latestClock = filteredLogs.first?.timestamp ?? "实时"
                    Label(L("\(latestClock) · \(filteredLogs.count) 条"), systemImage: "clock")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.terminalMuted)
                    Spacer()
                    Button {
                        autoScroll.toggle()
                    } label: {
                        Label(L("自动滚动"), systemImage: autoScroll ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(autoScroll ? Color(hex: "4ae390") : palette.terminalMuted)
                    }
                    .buttonStyle(.plain)

                    Button(L("清空")) {
                        session.openLogs.removeAll()
                        session.toast.show("已清空当前日志视图缓存")
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.terminalMuted)
                    .padding(.leading, 8)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(palette.terminalHeaderBg)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.terminalBorder, lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("实时开机日志"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L(isPaused ? "恢复" : "暂停")) {
                    isPaused.toggle()
                    if isPaused {
                        session.stopBootLogStream()
                    } else {
                        session.startBootLogStream()
                    }
                }
                .font(.system(size: 13, weight: .semibold))
            }
        }
        .onAppear {
            if !isPaused { session.startBootLogStream() }
        }
        .onDisappear {
            session.stopBootLogStream()
        }
    }

    private func levelChip(_ level: LogLevel, count: Int) -> some View {
        let active = (selectedLevel == level)
        let title = level == .all ? "全部 \(count)" : "\(level.rawValue) \(count)"
        return Button {
            selectedLevel = level
        } label: {
            Text(L(title))
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(active ? palette.onAccent : chipForeground(for: level))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(active ? palette.accent : chipBackground(for: level))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func chipBackground(for level: LogLevel) -> Color {
        switch level {
        case .success: return palette.successSoft
        case .warn: return palette.warningSoft
        case .error: return palette.dangerSoft
        case .info, .all: return palette.card
        }
    }

    private func chipForeground(for level: LogLevel) -> Color {
        switch level {
        case .success: return palette.onSuccessSoft
        case .warn: return palette.onWarningSoft
        case .error: return palette.danger
        case .info, .all: return palette.textSecondary
        }
    }

    private func badgeColor(for level: LogLevel) -> (bg: Color, fg: Color) {
        switch level {
        case .success: return (Color(hex: "0f291e"), Color(hex: "4ae390"))
        case .warn: return (Color(hex: "291c0e"), Color(hex: "f0a34b"))
        case .error: return (Color(hex: "2c1416"), Color(hex: "f26d6d"))
        case .info, .all: return (Color(hex: "112238"), Color(hex: "5b8def"))
        }
    }
}
