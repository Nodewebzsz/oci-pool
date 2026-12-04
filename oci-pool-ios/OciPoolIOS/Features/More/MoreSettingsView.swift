import SwiftUI
import UIKit

/// 12 · 更多与外观设置页（AI 助手横幅、实时双主题/色彩/6 强调色/密度切换、全量 27 模块工具入口）
struct MoreSettingsView: View {
    let session: AppSession
    let appearance: AppearanceStore
    let palette: AppPalette
    let density: DensityMode

    @State private var showDiagnosticSheet: Bool = false
    @State private var isCheckingUpdate: Bool = false
    @State private var serverVersionText: String = ""

    private var regionBadge: String? {
        session.regionHealths.isEmpty ? nil : "\(session.regionHealths.count) 区域"
    }

    private var probeBadge: String? {
        let valid = session.networkProbes.map(\.latencyMs).filter { $0 > 0 }
        guard let best = valid.min() else { return nil }
        return "\(best)ms 最优"
    }

    private var proxyBadge: String? {
        guard !session.proxyNodes.isEmpty else { return nil }
        let online = session.proxyNodes.filter(\.isOnline).count
        return "\(online)/\(session.proxyNodes.count) 在线"
    }

    private var notifyBadge: String? {
        guard !session.notifyChannels.isEmpty else { return nil }
        let enabled = session.notifyChannels.filter(\.enabled).count
        return "\(enabled)/\(session.notifyChannels.count) 启用"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: density.sectionSpacing) {
                // 顶栏
                HStack(spacing: 8) {
                    BrandMarkView(palette: palette, size: 28)
                    Text(L("更多"))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    StatusPill(text: AppVersion.current, tone: .accent, palette: palette, mono: true)
                    Spacer()
                    Button {
                        if session.isDemoMode {
                            Task { await session.signOut() }
                        } else {
                            Task { await session.probeServer() }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(session.isDemoMode ? palette.warning : palette.success).frame(width: 6, height: 6)
                            Text(L(session.isDemoMode ? "切换远程" : "远程后端"))
                                .foregroundStyle(palette.textSecondary)
                            if !session.isDemoMode && session.endpointLatencyMs > 0 {
                                Text(L("\(session.endpointLatencyMs)ms"))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.onSuccessSoft)
                            }
                        }
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(palette.card)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        session.navigationPath.append(.messageCenter)
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "bell")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 32, height: 32)
                                .background(palette.card)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(palette.border, lineWidth: 1))
                            if session.unreadMessageCount > 0 {
                                Text(L(session.unreadMessageCount > 99 ? "99+" : "\(session.unreadMessageCount)"))
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4)
                                    .frame(minWidth: 15, minHeight: 15)
                                    .background(palette.danger)
                                    .clipShape(Capsule())
                                    .offset(x: 4, y: -3)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("站内消息中心"))

                    Text("AD")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.onAccent)
                        .frame(width: 30, height: 30)
                        .background(palette.accent)
                        .clipShape(Circle())
                }

                // AI 运维助手入口卡片
                Button {
                    session.navigationPath.append(.aiChat)
                } label: {
                    OciCard(palette: palette, padding: 13) {
                        HStack(spacing: 12) {
                            Image(systemName: "bubble.left.fill")
                                .font(.system(size: 17))
                                .foregroundStyle(palette.onAccent)
                                .frame(width: 42, height: 42)
                                .background(palette.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(L("AI 运维助手"))
                                        .font(.system(size: 14.5, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                    StatusPill(text: "Beta", tone: .accent, palette: palette, mono: true)
                                }
                                Text(L("OCI GenAI 多模型对话 · 租户模型启停管理"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textTertiary)
                        }
                    }
                }
                .buttonStyle(.plain)

                // 外观与设计风格（实时切换，立即持久化至本机 UserDefaults）
                OciSectionHeader(title: "外观与设计风格", systemImage: "paintpalette.fill", trailingText: "● 本机已保存", palette: palette)
                OciCard(palette: palette, padding: 14) {
                    VStack(spacing: 14) {
                        // 双风格切换卡
                        HStack(spacing: 10) {
                            styleOptionCard(
                                style: .claude,
                                dots: [Color(hex: "f5f0e8"), Color(hex: "cc785c"), Color(hex: "faf9f5")]
                            )
                            styleOptionCard(
                                style: .classic,
                                dots: [Color(hex: "0d1216"), Color(hex: "35c177"), Color(hex: "232a2f")]
                            )
                        }

                        // 色彩模式（浅色 / 深色 / 跟随系统）
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("色彩模式"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.textSecondary)
                            OciSegmentedControl(
                                items: AppAppearanceMode.allCases,
                                selection: Bindable(appearance).mode,
                                title: { $0.title },
                                palette: palette
                            )
                        }

                        // 6 组强调色圆点
                        VStack(spacing: 8) {
                            HStack {
                                Text(L("主色强调调色板"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Text("\(L(appearance.accent.title)) \(appearance.accent.hexString)")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.accent)
                            }

                            HStack {
                                ForEach(AccentPreset.allCases) { preset in
                                    let selected = (appearance.accent == preset)
                                    Button {
                                        withAnimation(.snappy(duration: 0.2)) {
                                            appearance.accent = preset
                                        }
                                    } label: {
                                        ZStack {
                                            Circle()
                                                .fill(preset.color)
                                                .frame(width: 32, height: 32)
                                            if selected {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 13, weight: .bold))
                                                    .foregroundStyle(preset == .green && palette.isDark ? Color(hex: "04150c") : .white)
                                                Circle()
                                                    .stroke(preset.color.opacity(0.45), lineWidth: 2.5)
                                                    .frame(width: 40, height: 40)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .frame(maxWidth: .infinity)
                                    .accessibilityLabel(L(preset.title))
                                }
                            }
                        }

                        // 排版密度
                        HStack {
                            Text(L("排版密度"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            OciSegmentedControl(
                                items: DensityMode.allCases,
                                selection: Bindable(appearance).density,
                                title: { $0.title },
                                palette: palette
                            )
                            .frame(width: 192)
                        }

                        // 界面语言（简体中文 / English，使用母语自称避免误切后无法辨识）
                        HStack {
                            Text(L("界面语言"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            OciSegmentedControl(
                                items: AppLocale.allCases,
                                selection: Bindable(appearance).locale,
                                title: { $0.displayTitle },
                                palette: palette
                            )
                            .frame(width: 192)
                        }
                    }
                }

                // 云资源与网络
                OciSectionHeader(title: "云资源与网络", palette: palette)
                OciCard(palette: palette, padding: 0) {
                    VStack(spacing: 0) {
                        menuRow(icon: "globe", tint: palette.accent, bg: palette.accentSoft, title: "区域健康与延迟测速", subtitle: "全球区域健康测速 · 本机公网链路直测", badge: regionBadge, tone: .neutral) {
                            session.navigationPath.append(.proxyRegions(.regions))
                        }
                        rowDivider
                        menuRow(icon: "network", tint: palette.teal, bg: palette.tealSoft, title: "网络质量（VPS 探针）", subtitle: "ICMP / TCP 双向丢包与抖动走势", badge: probeBadge, tone: .teal) {
                            session.navigationPath.append(.networkVps(.probe))
                        }
                        rowDivider
                        menuRow(icon: "internaldrive", tint: palette.warning, bg: palette.warningSoft, title: "块存储 · 对象存储 · 镜像仓库", subtitle: "引导卷扩容与备份 · OCIR 容器镜像同步", badge: nil, tone: .neutral) {
                            session.navigationPath.append(.storageRegistryMail(.block))
                        }
                        rowDivider
                        menuRow(icon: "envelope", tint: palette.info, bg: palette.infoSoft, title: "邮件服务与 VPS 资源列表", subtitle: "OCI Email 传递配置 · 跨租户服务器清单", badge: nil, tone: .neutral) {
                            session.navigationPath.append(.storageRegistryMail(.mail))
                        }
                    }
                }

                // 代理池与域名 CDN
                OciSectionHeader(title: "代理池与域名 CDN", palette: palette)
                OciCard(palette: palette, padding: 0) {
                    VStack(spacing: 0) {
                        menuRow(icon: "shuffle", tint: palette.teal, bg: palette.tealSoft, title: "代理池管理", subtitle: "住宅代理轮换 · API 智能防封降频保护", badge: proxyBadge, tone: .success) {
                            session.navigationPath.append(.proxyRegions(.proxy))
                        }
                        rowDivider
                        menuRow(icon: "cloud", tint: palette.warning, bg: palette.warningSoft, title: "Cloudflare · EdgeOne DNS", subtitle: "双平台 DNS 联动 · 动态 IP 变更秒级广播", badge: nil, tone: .neutral) {
                            session.navigationPath.append(.domainCdn)
                        }
                    }
                }

                // 我的工具与系统安全
                OciSectionHeader(title: "我的工具与系统安全", palette: palette)
                OciCard(palette: palette, padding: 0) {
                    VStack(spacing: 0) {
                        menuRow(icon: "bell", tint: palette.accent, bg: palette.accentSoft, title: "消息通知渠道", subtitle: "Telegram · Bark · 钉钉 · 飞书", badge: notifyBadge, tone: .neutral) {
                            session.navigationPath.append(.notifySecurity(.notify))
                        }
                        rowDivider
                        menuRow(icon: "book", tint: palette.textSecondary, bg: palette.tile, title: "备忘录 · MFA 备份 · 数据迁移", subtitle: "全量租户配置冷备 · 离线加密码表", badge: nil, tone: .neutral) {
                            session.navigationPath.append(.mfaMemoMigration)
                        }
                        rowDivider
                        menuRow(icon: "checkmark.shield", tint: palette.onSuccessSoft, bg: palette.successSoft, title: "安全与 MFA 双因素", subtitle: "TOTP 双因素认证 · IP 白名单与登录恢复", badge: nil, tone: .success) {
                            session.navigationPath.append(.notifySecurity(.security))
                        }
                        rowDivider
                        menuRow(icon: "key", tint: palette.violet, bg: palette.violetSoft, title: "API Token 与系统日志", subtitle: "\(session.serverURL) · 守护进程调试", badge: nil, tone: .neutral) {
                            session.navigationPath.append(.apiTokenSysLogs(.token))
                        }
                    }
                }

                // 底部快捷操作与版本签名
                HStack(spacing: 14) {
                    Button {
                        Task { await checkVersion() }
                    } label: {
                        HStack(spacing: 5) {
                            if isCheckingUpdate {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(palette.accent)
                            }
                            Text(L(isCheckingUpdate ? "正在检查…" : "检查更新"))
                        }
                    }
                    .disabled(isCheckingUpdate)
                    .foregroundStyle(palette.textSecondary)
                    Text("|").foregroundStyle(palette.borderStrong)
                    Button(L("诊断报告")) {
                        showDiagnosticSheet = true
                    }
                    .foregroundStyle(palette.textSecondary)
                    Text("|").foregroundStyle(palette.borderStrong)
                    Button(L("退出登录")) { Task { await session.signOut() } }
                        .foregroundStyle(palette.danger)
                }
                .font(.system(size: 12.5, weight: .medium))
                .buttonStyle(.plain)
                .padding(.top, 4)

                HStack(spacing: 5) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 11))
                    Text(L("OCI-Pool iOS \(AppVersion.current)\(serverVersionText.isEmpty ? "" : " · 服务端 \(serverVersionText)") · 端侧私钥硬件级隔离"))
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(palette.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 22)
        }
        .background(palette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showDiagnosticSheet) {
            DiagnosticReportSheet(session: session, appearance: appearance, palette: palette, serverVersion: serverVersionText)
        }
    }

    private func checkVersion() async {
        if session.isDemoMode {
            session.toast.show("演示模式：客户端 \(AppVersion.current) 已是最新")
            return
        }
        isCheckingUpdate = true
        defer { isCheckingUpdate = false }
        let svc = ApiTokenSysLogsBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let res = try await svc.checkServerVersion()
            serverVersionText = res.currentVersion
            guard !res.currentVersion.isEmpty else {
                session.toast.show("服务端版本暂不可用", isError: true)
                return
            }
            if res.needUpdate {
                session.toast.show("发现服务端新版本：\(res.currentVersion) → \(res.latestVersion)（\(res.deployType)）")
            } else {
                session.toast.show("服务端已是最新版本 \(res.currentVersion)（\(res.deployType)）")
            }
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private var rowDivider: some View {
        Divider().overlay(palette.border.opacity(0.8)).padding(.leading, 58)
    }

    private func styleOptionCard(style: AppDesignStyle, dots: [Color]) -> some View {
        let selected = (appearance.design == style)
        return Button {
            withAnimation(.snappy(duration: 0.25)) {
                appearance.selectDesign(style, adoptDefaultMode: true)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L(style.title))
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(selected ? palette.onAccentSoft : palette.textPrimary)
                    Spacer()
                    if selected {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 18, height: 18)
                            .overlay(
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(palette.onAccent)
                            )
                    }
                }
                HStack(spacing: 6) {
                    ForEach(Array(dots.enumerated()), id: \.offset) { _, dot in
                        Circle()
                            .fill(dot)
                            .frame(width: 15, height: 15)
                            .overlay(Circle().stroke(palette.borderStrong, lineWidth: 0.8))
                    }
                }
                Text(L(style.subtitle))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? palette.accentSoft : palette.recessed)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? palette.accent : palette.border, lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func menuRow(
        icon: String,
        tint: Color,
        bg: Color,
        title: String,
        subtitle: String,
        badge: String?,
        tone: PillTone,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(bg)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(L(title))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Text(L(subtitle))
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if let badge {
                    StatusPill(text: badge, tone: tone, palette: palette)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textTertiary)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
        }
        .buttonStyle(.plain)
    }
}

/// 客户端运行诊断报告弹窗（实时汇聚真实连接与数据状态，支持一键复制）
private struct DiagnosticReportSheet: View {
    let session: AppSession
    let appearance: AppearanceStore
    let palette: AppPalette
    let serverVersion: String

    @Environment(\.dismiss) private var dismiss

    private var reportText: String {
        let onlineProxies = session.proxyNodes.filter(\.isOnline).count
        let runningInstances = session.instances.filter(\.isRunning).count
        let runningTasks = session.bootTasks.filter(\.isRunning).count
        return """
        OCI-Pool iOS 诊断报告
        ────────────────────────
        客户端版本: \(AppVersion.current)
        服务端版本: \(serverVersion.isEmpty ? "未检测" : serverVersion)
        运行模式: \(session.isDemoMode ? "离线演示模式" : "真实远程后端")
        远程地址: \(session.serverURL)
        通信状态: \(session.endpointReachable ? "在线" : "未探测") (\(session.endpointLatencyMs) ms)
        主题风格: \(appearance.design.title) · \(appearance.mode.title) · \(appearance.accent.title)
        界面语言: \(appearance.locale.displayTitle)
        ────────────────────────
        纳管租户: \(session.tenants.count) 个（正常 \(session.tenants.filter(\.isActive).count)）
        纳管实例: \(session.instances.count) 台（运行中 \(runningInstances)）
        预开任务: \(session.bootTasks.count) 个（运行中 \(runningTasks)）
        代理池节点: \(onlineProxies)/\(session.proxyNodes.count) 在线
        实时流状态: Boot SSE=\(session.isBootLogStreaming ? "已连接" : "空闲") · SysLog SSE=\(session.isSystemLogStreaming ? "已连接" : "空闲")
        """
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    OciCard(palette: palette) {
                        Text(L(reportText))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }

                    OciPrimaryButton(title: "复制诊断报告", systemImage: "doc.on.doc", palette: palette) {
                        UIPasteboard.general.string = reportText
                        session.toast.show("已复制客户端诊断报告到剪贴板")
                        dismiss()
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("客户端诊断报告"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
