import SwiftUI
import UIKit

/// 05 · 实例详情页（Hero + 6 宫格运维操作、弹性网络与 IP 质量、7 天探针趋势、引导卷 VPU、高危终止）
struct InstanceDetailView: View {
    enum ProbeProto: String, CaseIterable, Hashable {
        case icmp = "ICMP"
        case tcp = "TCP"
        case http = "HTTP"
    }

    let instance: InstanceItem
    let session: AppSession
    let palette: AppPalette

    @State private var probeProto: ProbeProto = .icmp
    @State private var showTerminateSheet: Bool = false
    @State private var terminateCode: String = ""
    @State private var terminateCodeSent: Bool = false
    @State private var showRenameAlert: Bool = false
    @State private var renameDraft: String = ""
    @State private var showVolumeSheet: Bool = false
    @State private var showChangeIpSheet: Bool = false
    @State private var showQuickDDSheet: Bool = false
    @State private var showResizeConfigSheet: Bool = false
    @State private var vnicSummary = InstanceVnicSummary()
    @State private var isLoadingVnic: Bool = false
    @State private var ipReputation = IpReputationSnapshot()
    @State private var isLoadingReputation: Bool = false
    @State private var ipReputationError: String? = nil
    @State private var probeSnapshot = InstanceProbeSnapshot()
    @State private var isLoadingProbe: Bool = false
    @State private var isRunningProbeNow: Bool = false

    private var liveInstance: InstanceItem {
        session.instances.first(where: { $0.id == instance.id }) ?? instance
    }

    private var currentProbeMetric: InstanceProbeTaskMetric? {
        probeSnapshot.metricsByProto[probeProto.rawValue]
    }

    private var vpuTierLabel: String {
        switch liveInstance.vpusPerGB {
        case ..<20: return "平衡"
        case 20..<60: return "更高"
        case 60..<120: return "极速"
        default: return "极限"
        }
    }

    /// 按 Oracle Cloud Block Volume 官方公式动态估算持续 IOPS 与吞吐（与 Web / Mac 三端完全一致）
    static func estimateBootVolumePerf(diskGB: Int, vpuRaw: Int?) -> (vpu: Int, iops: Int, throughput: Int)? {
        guard diskGB > 0 else { return nil }
        let vpu = max(0, min(120, vpuRaw ?? 10))
        let iopsPerGB: Double
        let maxIops: Int
        let mbPerGB: Double
        let maxMB: Int
        if vpu == 0 {
            iopsPerGB = 2; maxIops = 3_000; mbPerGB = 0.24; maxMB = 24
        } else if vpu <= 10 {
            iopsPerGB = 60; maxIops = 25_000; mbPerGB = 0.48; maxMB = 480
        } else if vpu <= 20 {
            iopsPerGB = 75; maxIops = 35_000; mbPerGB = 0.68; maxMB = 480
        } else {
            iopsPerGB = 75.0 + Double(vpu - 20) * 1.5
            mbPerGB = iopsPerGB * 0.008
            maxIops = 300_000
            maxMB = 2_680
        }
        let estIops = min(maxIops, Int((Double(diskGB) * iopsPerGB).rounded()))
        let estMB = min(maxMB, Int((Double(diskGB) * mbPerGB).rounded()))
        return (vpu, estIops, estMB)
    }

    private var bootVolumePerformanceText: String {
        guard let perf = Self.estimateBootVolumePerf(
            diskGB: liveInstance.bootVolumeSizeInGBs,
            vpuRaw: liveInstance.vpusPerGB
        ) else {
            return "理论性能估算: —"
        }
        return "理论估算: \(perf.iops.formatted()) IOPS · \(perf.throughput.formatted()) MB/s"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                // 1. Hero 与 6 宫格运维动作卡片
                OciCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(L(liveInstance.displayName))
                                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Button {
                                        renameDraft = liveInstance.displayName
                                        showRenameAlert = true
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(L("重命名实例"))
                                }
                                Text(L("\(liveInstance.regionFlag) \(liveInstance.regionCode) (\(liveInstance.availabilityDomain)) · \(session.isMasked ? PrivacyMasker.maskName(liveInstance.tenantName) : liveInstance.tenantName)"))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            StatusPill(
                                text: liveInstance.state.uppercased(),
                                tone: liveInstance.isRunning ? .success : .neutral,
                                palette: palette,
                                showDot: true,
                                mono: true
                            )
                        }

                        // 单行等宽规格内嵌条
                        OciRecessedBox(palette: palette, padding: 10) {
                            HStack(spacing: 6) {
                                Text(L(liveInstance.shape))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.accent)
                                Text("·").foregroundStyle(palette.textTertiary)
                                Text(L("\(liveInstance.ocpus) OCPU"))
                                Text("·").foregroundStyle(palette.textTertiary)
                                Text(L("\(liveInstance.memoryInGBs) GB"))
                                Text("·").foregroundStyle(palette.textTertiary)
                                Text(L(liveInstance.architecture))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        }

                        // 6 大真实运维操作（3×2 宫格）
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            actionTile(title: "启停 / 重启", icon: "power", tint: palette.accent, bg: palette.accentSoft) {
                                Task { await session.toggleInstancePower(liveInstance) }
                            }
                            actionTile(title: "终端 SSH", icon: "terminal", tint: palette.teal, bg: palette.tealSoft) {
                                session.navigationPath.append(.terminal(liveInstance, .ssh))
                            }
                            actionTile(title: "调整规格", icon: "cpu", tint: palette.warning, bg: palette.warningSoft) {
                                showResizeConfigSheet = true
                            }
                            actionTile(title: "远程命令", icon: "chevron.left.forwardslash.chevron.right", tint: palette.accent, bg: palette.accentSoft) {
                                session.navigationPath.append(.terminal(liveInstance, .runCommand))
                            }
                            actionTile(title: "换 IP / CIDR", icon: "network", tint: palette.teal, bg: palette.tealSoft) {
                                showChangeIpSheet = true
                            }
                            actionTile(title: "DD / 救援", icon: "lifepreserver", tint: palette.danger, bg: palette.dangerSoft) {
                                showQuickDDSheet = true
                            }
                        }
                    }
                }

                // 2. 弹性网络与 VNIC 实时状态卡片
                OciCard(palette: palette) {
                    VStack(spacing: 11) {
                        HStack {
                            Label(L("弹性网络与 VNIC"), systemImage: "globe")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            let vnicBadge = vnicSummary.loaded
                                ? (vnicSummary.totalVnicCount > 0 ? "VNIC \(vnicSummary.activeVnicCount)/\(vnicSummary.totalVnicCount)" : "主网卡")
                                : (isLoadingVnic ? "加载 VNIC…" : "主网卡")
                            StatusPill(text: vnicBadge, tone: vnicSummary.totalVnicCount > 0 ? .teal : .neutral, palette: palette, mono: true)
                        }

                        // 公网 IPv4 + 一键换 IP
                        OciRecessedBox(palette: palette, padding: 11) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        Text(L("公网 IPv4"))
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(palette.textSecondary)
                                        Circle().fill(liveInstance.publicIp.isEmpty ? palette.textTertiary : palette.success).frame(width: 6, height: 6)
                                    }
                                    HStack(spacing: 6) {
                                        let shownIpv4 = liveInstance.publicIp.isEmpty
                                            ? "未分配公网 IP"
                                            : (session.isMasked ? PrivacyMasker.maskIP(liveInstance.publicIp) : liveInstance.publicIp)
                                        Text(L(shownIpv4))
                                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                                            .foregroundStyle(palette.textPrimary)
                                        if !liveInstance.publicIp.isEmpty {
                                            Button {
                                                UIPasteboard.general.string = liveInstance.publicIp
                                                session.toast.show("IPv4 地址已复制")
                                            } label: {
                                                Text(L("复制"))
                                                    .font(.system(size: 10.5, weight: .semibold))
                                                    .foregroundStyle(palette.accent)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(palette.accentSoft)
                                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                                Spacer()
                                Button {
                                    showChangeIpSheet = true
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "arrow.trianglehead.2.clockwise")
                                            .font(.system(size: 11, weight: .bold))
                                        Text(L("一键换 IP"))
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .foregroundStyle(palette.onAccent)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(palette.accent)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // 双栈 IPv6
                        OciRecessedBox(palette: palette, padding: 11) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(L("双栈 IPv6"))
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(palette.textSecondary)
                                        StatusPill(
                                            text: liveInstance.hasIpv6 ? "已开启" : "未开启",
                                            tone: liveInstance.hasIpv6 ? .success : .neutral,
                                            palette: palette,
                                            showDot: liveInstance.hasIpv6
                                        )
                                    }
                                    let shownIpv6 = liveInstance.hasIpv6
                                        ? (session.isMasked ? PrivacyMasker.maskIP(liveInstance.ipv6Address) : liveInstance.ipv6Address)
                                        : "未分配 IPv6 地址"
                                    Text(L(shownIpv6))
                                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if liveInstance.hasIpv6 {
                                    Button {
                                        UIPasteboard.general.string = liveInstance.ipv6Address
                                        session.toast.show("IPv6 地址已复制")
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                            .font(.system(size: 14))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(L("复制 IPv6 地址"))
                                } else {
                                    Button {
                                        Task { await session.enableInstanceIPv6(liveInstance) }
                                    } label: {
                                        Text(L("开启 IPv6"))
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(palette.teal)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(palette.tealSoft)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // 方案 B：统一后端 IP 纯净度评分卡（GET /api/oci/ip-reputation）
                        ipReputationBox

                        // 入口 1：管理附属 VNIC 与 IPv6（二级完整管理页 24）
                        Button {
                            session.navigationPath.append(.instanceVnicManage(liveInstance))
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "network.badge.shield.half.filled")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(palette.teal)
                                    .frame(width: 32, height: 32)
                                    .background(palette.tealSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("管理附属 VNIC 与 IPv6"))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    let subText = vnicSummary.loaded
                                        ? "\(max(1, vnicSummary.totalVnicCount)) 块网卡 · \(vnicSummary.totalIpv6Count) 个 IPv6 · 增删附属网卡"
                                        : "主/附属网卡拓扑 · 增删多 IPv6 地址"
                                    Text(L(subText))
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 10)
                            .background(palette.recessed)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        // 入口 2：安全组与防火墙端口放行（跳转所属租户安全规则 23）
                        Button {
                            if let matchedTenant = session.tenants.first(where: { $0.id == liveInstance.tenantId || $0.name == liveInstance.tenantName }) ?? session.tenants.first {
                                session.navigationPath.append(.tenantQuota(matchedTenant, .security))
                            } else {
                                session.toast.show("暂未匹配到所属租户信息", isError: true)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "shield.lefthalf.filled")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 32, height: 32)
                                    .background(palette.accentSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L("安全组与防火墙端口放行"))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Text(L("快捷放行 SSH / HTTP / HTTPS / 自定义端口"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 10)
                            .background(palette.recessed)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 3. VPS 探针 · 7 天趋势（真实 `/api/network-quality/overview` + `/history`）
                OciCard(palette: palette) {
                    VStack(spacing: 11) {
                        HStack {
                            Label(L("VPS 探针 · 7 天趋势"), systemImage: "waveform.path.ecg")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            HStack(spacing: 2) {
                                ForEach(ProbeProto.allCases, id: \.self) { proto in
                                    let active = (probeProto == proto)
                                    Button {
                                        probeProto = proto
                                    } label: {
                                        Text(L(proto.rawValue))
                                            .font(.system(size: 11, weight: active ? .bold : .medium, design: .monospaced))
                                            .foregroundStyle(active ? palette.accent : palette.textSecondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(active ? palette.card : Color.clear)
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(2)
                            .background(palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.border, lineWidth: 1))
                        }

                        if isLoadingProbe && !probeSnapshot.loaded {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text(L("正在查询该实例的 7 天网络质量探针数据…"))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 22)
                        } else if let metric = currentProbeMetric, !metric.historyPoints.isEmpty {
                            HStack {
                                Text(L("\(metric.taskName) · \(metric.target)"))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                                if let jitter = metric.jitterMs {
                                    Text(L(String(format: "波动 ±%.1fms", jitter)))
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.warning)
                                }
                            }

                            OciRecessedBox(palette: palette, padding: 11) {
                                VStack(spacing: 6) {
                                    HStack {
                                        Text(L("LATENCY (RTT) · \(metric.sampleCount) 次采样"))
                                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                                            .foregroundStyle(palette.textSecondary)
                                        Spacer()
                                        StatusPill(
                                            text: metric.currentMs.map { String(format: "当前 %.0fms", $0) } ?? "无数据",
                                            tone: .accent,
                                            palette: palette,
                                            showDot: true,
                                            mono: true
                                        )
                                    }
                                    SmoothAreaChartView(
                                        values: metric.historyPoints,
                                        lineColor: palette.accent,
                                        gridColor: palette.borderStrong,
                                        height: 76
                                    )
                                    HStack {
                                        Text(L("7天前"))
                                        Spacer()
                                        Text(L("近 168 小时真实采样"))
                                        Spacer()
                                        Text(L("最新"))
                                            .fontWeight(.semibold)
                                            .foregroundStyle(palette.accent)
                                    }
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(palette.textTertiary)
                                }
                            }

                            HStack(spacing: 8) {
                                probeStatBox(
                                    title: "平均延迟",
                                    value: metric.avgMs.map { String(format: "%.0fms", $0) } ?? "—",
                                    valueColor: palette.textPrimary
                                )
                                probeStatBox(
                                    title: "丢包率",
                                    value: metric.lossPercent.map { String(format: "%.1f%%", $0) } ?? "—",
                                    valueColor: (metric.lossPercent ?? 0) <= 1 ? palette.onSuccessSoft : palette.danger
                                )
                                probeStatBox(
                                    title: "可用率",
                                    value: metric.availabilityPercent.map { String(format: "%.2f%%", $0) } ?? "—",
                                    valueColor: palette.textPrimary
                                )
                            }

                            Button {
                                runCurrentProbeNow(taskId: metric.id)
                            } label: {
                                HStack(spacing: 5) {
                                    if isRunningProbeNow { ProgressView().controlSize(.small) }
                                    Image(systemName: "bolt.horizontal")
                                    Text(L(isRunningProbeNow ? "正在触发探针采样…" : "立即执行一次 \(probeProto.rawValue) 采样"))
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(palette.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(palette.accentSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .disabled(isRunningProbeNow)
                            .buttonStyle(.plain)
                        } else {
                            // 未安装探针或暂无该协议采样任务时，诚实展示真实状态而非假曲线
                            OciRecessedBox(palette: palette, padding: 14) {
                                VStack(spacing: 8) {
                                    HStack(spacing: 6) {
                                        StatusPill(
                                            text: probeSnapshot.agentStatusLabel,
                                            tone: probeSnapshot.agentStatus == "online" ? .success : .neutral,
                                            palette: palette,
                                            showDot: true
                                        )
                                        if !probeSnapshot.agentVersion.isEmpty {
                                            Text(L("v\(probeSnapshot.agentVersion)"))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(palette.textTertiary)
                                        }
                                        Spacer()
                                    }
                                    Text(L("该实例暂无 \(probeProto.rawValue) 历史探针采样数据。安装监控探针并在「网络与 VPS 探针」绑定检测任务后，此处将自动展示真实 7 天延迟曲线与丢包率。"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .fixedSize(horizontal: false, vertical: true)

                                    HStack(spacing: 8) {
                                        Button(L("前往网络探针管理")) {
                                            session.navigationPath.append(.networkVps(.probe))
                                        }
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(palette.accentSoft)
                                        .clipShape(Capsule())
                                        .buttonStyle(.plain)

                                        Button(L("重新拉取")) {
                                            Task { await loadRealProbeData() }
                                        }
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(palette.textSecondary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(palette.card)
                                        .clipShape(Capsule())
                                        .buttonStyle(.plain)
                                        Spacer()
                                    }
                                }
                            }
                        }
                    }
                }

                // 4. 引导卷与存储性能（真实 OCI BootVolume VPU 字段 + 官方公式估算）
                OciCard(palette: palette) {
                    VStack(spacing: 11) {
                        HStack {
                            Label(L("引导卷与存储性能"), systemImage: "internaldrive")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            StatusPill(text: "VPU \(liveInstance.vpusPerGB)", tone: .success, palette: palette, mono: true)
                            StatusPill(text: "OCI Block", tone: .warning, palette: palette)
                        }

                        OciRecessedBox(palette: palette, padding: 11) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L("\(liveInstance.bootVolumeSizeInGBs) GB · VPU \(liveInstance.vpusPerGB) (\(vpuTierLabel))"))
                                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(palette.textPrimary)
                                        Text(L(bootVolumePerformanceText))
                                            .font(.system(size: 11))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "gauge.with.needle")
                                        .font(.system(size: 15))
                                        .foregroundStyle(palette.accent)
                                        .frame(width: 32, height: 32)
                                        .background(palette.accentSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }

                                HStack {
                                    Text(L("性能档位 VPU \(liveInstance.vpusPerGB) / 120"))
                                    Spacer()
                                    Text(L("卷容量 \(liveInstance.bootVolumeSizeInGBs) GB"))
                                }
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)

                                OciProgressBar(
                                    ratio: max(0.08, Double(liveInstance.vpusPerGB) / 120.0),
                                    tint: palette.accent,
                                    track: palette.tile
                                )
                            }
                        }

                        Button {
                            showVolumeSheet = true
                        } label: {
                            HStack {
                                Label(L("在线扩容 / 调优 VPU 性能"), systemImage: "slider.horizontal.3")
                                    .font(.system(size: 13, weight: .semibold))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(palette.onAccentSoft)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 11)
                            .background(palette.accentSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.accentBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(L("资源 OCID"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Button {
                                    UIPasteboard.general.string = liveInstance.instanceId
                                    session.toast.show("完整 OCID 已复制")
                                } label: {
                                    Label(L("复制完整 OCID"), systemImage: "doc.on.doc")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                }
                                .buttonStyle(.plain)
                            }
                            Text(L(liveInstance.instanceId))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(palette.recessed)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(palette.border, lineWidth: 1))
                        }
                    }
                }

                // 5. 高危操作（终止实例，强制验证码二次确认）
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("高危操作"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.danger)
                        .padding(.horizontal, 2)

                    OciCard(palette: palette, borderColor: palette.dangerBorder) {
                        VStack(alignment: .leading, spacing: 10) {
                            Button {
                                terminateCode = ""
                                terminateCodeSent = false
                                showTerminateSheet = true
                            } label: {
                                Label(L("终止实例 (Terminate)"), systemImage: "trash")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(palette.danger)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(palette.dangerSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.dangerBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            Text(L("高危操作：终止实例前将自动发送消息验证码进行二次确认（支持保留或删除引导卷，释放关联公网 IP）。"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L(liveInstance.displayName))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showRenameAlert) {
            OciTextInputSheetView(
                title: "重命名实例",
                message: "将调用 /oci/updateName 更新 OCI 云端显示名称。",
                placeholder: "输入新实例名称",
                confirmTitle: "确认修改",
                text: $renameDraft,
                palette: palette,
                onConfirm: {
                    showRenameAlert = false
                    Task { await session.renameInstance(liveInstance, newName: renameDraft) }
                },
                onCancel: {
                    showRenameAlert = false
                }
            )
            .presentationDetents([.height(220)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(22)
        }
        .sheet(isPresented: $showChangeIpSheet) {
            InstanceChangeIpSheet(instance: liveInstance, session: session, palette: palette)
        }
        .sheet(isPresented: $showQuickDDSheet) {
            InstanceQuickDDSheet(instance: liveInstance, session: session, palette: palette)
        }
        .sheet(isPresented: $showResizeConfigSheet) {
            InstanceResizeConfigSheet(instance: liveInstance, session: session, palette: palette)
        }
        .sheet(isPresented: $showVolumeSheet) {
            InstanceBootVolumeSheet(instance: liveInstance, session: session, palette: palette)
        }
        .sheet(isPresented: $showTerminateSheet) {
            NavigationStack {
                VStack(spacing: 16) {
                    OciCard(palette: palette, borderColor: palette.dangerBorder) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L("终止实例：\(liveInstance.displayName)"))
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(palette.danger)
                            Text(L("为防止误删生产节点，需先向管理员通道下发一次性验证码，再提交终止指令。"))
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textSecondary)

                            Button {
                                Task {
                                    if await session.sendTerminateVerificationCode(liveInstance) {
                                        terminateCodeSent = true
                                    }
                                }
                            } label: {
                                Text(L(terminateCodeSent ? "重新发送验证码" : "发送终止验证码"))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(palette.accentSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            TextField(L("输入 6 位销毁验证码"), text: $terminateCode)
                                .font(.system(size: 15, weight: .semibold, design: .monospaced))
                                .keyboardType(.numberPad)
                                .padding(10)
                                .background(palette.recessed)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    Button {
                        Task {
                            let ok = await session.terminateInstance(liveInstance, verificationCode: terminateCode)
                            if ok {
                                showTerminateSheet = false
                                if !session.navigationPath.isEmpty {
                                    session.navigationPath.removeLast()
                                }
                            }
                        }
                    } label: {
                        Text(L("确认永久终止实例"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(terminateCode.trimmingCharacters(in: .whitespaces).isEmpty ? palette.danger.opacity(0.4) : palette.danger)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(terminateCode.trimmingCharacters(in: .whitespaces).isEmpty)
                    .buttonStyle(.plain)
                    Spacer()
                }
                .padding(16)
                .background(palette.canvas.ignoresSafeArea())
                .navigationTitle(L("二次验证销毁实例"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("取消")) { showTerminateSheet = false }
                    }
                }
            }
        }
        .task(id: liveInstance.id) {
            async let vnic: () = loadRealVnicData()
            async let rep: () = loadIpReputation(refresh: false)
            async let probe: () = loadRealProbeData()
            _ = await (vnic, rep, probe)
        }
        .refreshable {
            await session.refreshAll()
            async let vnic: () = loadRealVnicData(forceRefresh: true)
            async let rep: () = loadIpReputation(refresh: false)
            async let probe: () = loadRealProbeData()
            _ = await (vnic, rep, probe)
        }
    }

    @ViewBuilder
    private var ipReputationBox: some View {
        let scoreColor: Color = {
            if !ipReputation.loaded { return palette.textSecondary }
            guard ipReputation.riskEvaluated, let score = ipReputation.score else {
                return palette.warning
            }
            if score >= 85 { return palette.onSuccessSoft }
            if score >= 65 { return palette.teal }
            if score >= 45 { return palette.warning }
            return palette.danger
        }()

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: (ipReputation.loaded && !ipReputation.riskEvaluated) ? "exclamationmark.shield.fill" : "checkmark.shield.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(scoreColor)
                    if ipReputation.loaded {
                        if ipReputation.riskEvaluated, let score = ipReputation.score {
                            Text(L("IP 纯净度评分 \(score)/100 · \(ipReputation.scoreLevel)"))
                                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        } else {
                            Text(L("IP 归属画像 · \(ipReputation.scoreLevel)"))
                                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                    } else if isLoadingReputation {
                        Text(L("正在检测 IP 纯净度与滥用分…"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    } else if ipReputationError != nil {
                        Text(L("IP 纯净度检测暂不可用"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(palette.warning)
                    } else {
                        Text(L(liveInstance.publicIp.isEmpty ? "无公网 IP · 暂不可检测" : "IP 纯净度待检测"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                Spacer()
                Button {
                    Task { await loadIpReputation(refresh: true) }
                } label: {
                    HStack(spacing: 3) {
                        if isLoadingReputation {
                            ProgressView().controlSize(.mini)
                        } else {
                            Text(L(ipReputationError != nil ? "重试" : "重新检测"))
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5))
                        }
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
                }
                .disabled(isLoadingReputation || liveInstance.publicIp.isEmpty)
                .buttonStyle(.plain)
            }

            if let err = ipReputationError, !ipReputation.loaded {
                Text(L("原因：\(err)（如后端尚未升级至含 /api/oci/ip-reputation 的版本，更新重启后即可显示实时评分）"))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if ipReputation.loaded {
                let typeAndNative: String = {
                    let asnSuffix = ipReputation.asn.isEmpty ? "" : " (\(ipReputation.asn))"
                    if !ipReputation.nativeLabel.isEmpty {
                        return "\(ipReputation.ipType) · \(ipReputation.nativeLabel)\(asnSuffix)"
                    }
                    return "\(ipReputation.ipType)\(asnSuffix)"
                }()

                HStack(spacing: 7) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(ipReputation.isNative == true ? palette.success : palette.warning)
                            .frame(width: 6, height: 6)
                        Text(L(typeAndNative))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.border, lineWidth: 1))

                    if ipReputation.riskEvaluated, let abuseScore = ipReputation.abuseScore {
                        HStack(spacing: 4) {
                            Image(systemName: abuseScore <= 15 ? "checkmark.shield" : "exclamationmark.shield")
                                .font(.system(size: 10.5))
                            Text(L("滥用分 \(abuseScore) (\(ipReputation.riskLevel))"))
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        .foregroundStyle(abuseScore <= 15 ? palette.onSuccessSoft : (abuseScore <= 40 ? palette.warning : palette.danger))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.border, lineWidth: 1))
                    } else {
                        HStack(spacing: 4) {
                            Image(systemName: "shield.slash")
                                .font(.system(size: 10.5))
                            Text(L("风险指标缺失 (\(ipReputation.riskLevel))"))
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        .foregroundStyle(palette.warning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(palette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.border, lineWidth: 1))
                    }
                }

                if !ipReputation.provider.isEmpty || !ipReputation.org.isEmpty {
                    HStack(spacing: 6) {
                        Text(L(ipReputation.org.isEmpty ? "数据源: \(ipReputation.provider)" : "\(ipReputation.org) · 数据源: \(ipReputation.provider)"))
                            .lineLimit(1)
                        Spacer()
                        Text(L(ipReputation.cached ? "缓存命中" : "实时检测"))
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                }
            }
        }
        .padding(11)
        .background(palette.tile.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.border, lineWidth: 1))
    }

    private func loadIpReputation(refresh: Bool) async {
        let ip = liveInstance.publicIp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ip.isEmpty else { return }
        ipReputationError = nil
        if session.isDemoMode {
            ipReputation = DemoDataCatalog.demoIpReputation(for: ip)
            if refresh {
                session.toast.show("演示模式：已完成 IP 纯净度重新检测")
            }
            return
        }
        isLoadingReputation = true
        defer { isLoadingReputation = false }
        let svc = IpReputationBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let snap = try await svc.inspectIp(ip, refresh: refresh)
            ipReputation = snap
            ipReputationError = nil
            if refresh {
                if snap.riskEvaluated, let score = snap.score {
                    session.toast.show("IP 纯净度已刷新：\(score)/100（\(snap.scoreLevel)）")
                } else {
                    session.toast.show("IP 归属已刷新：\(snap.scoreLevel)（\(snap.riskLevel)）")
                }
            }
        } catch {
            ipReputationError = error.localizedDescription
            if refresh {
                session.toast.show(error.localizedDescription, isError: true)
            }
        }
    }

    private func loadRealVnicData(forceRefresh: Bool = false) async {
        if session.isDemoMode {
            vnicSummary = InstanceVnicSummary(
                primaryName: "primary-vnic-0",
                privateIp: "10.0.0.18",
                totalVnicCount: 1,
                activeVnicCount: 1,
                totalIpv6Count: liveInstance.hasIpv6 ? 1 : 0,
                loaded: true
            )
            return
        }
        isLoadingVnic = true
        defer { isLoadingVnic = false }
        let svc = NetworkVpsBackendService(baseURL: session.serverURL, client: session.apiClient)
        if let summary = try? await svc.fetchInstanceVnicSummary(ociInstanceId: liveInstance.instanceId, refresh: forceRefresh) {
            vnicSummary = summary
        } else {
            vnicSummary.loaded = true
        }
    }

    private func loadRealProbeData() async {
        if session.isDemoMode {
            probeSnapshot = InstanceProbeSnapshot(
                agentStatus: "online",
                agentVersion: "2.1.0",
                agentInstanceId: liveInstance.id,
                metricsByProto: [
                    "ICMP": InstanceProbeTaskMetric(
                        id: "demo-icmp",
                        taskName: "演示 ICMP 探针",
                        protocolType: "ICMP",
                        target: "223.5.5.5",
                        revision: "1",
                        currentMs: 34,
                        avgMs: 40,
                        jitterMs: 1.4,
                        lossPercent: 0,
                        availabilityPercent: 99.98,
                        historyPoints: [46, 44, 42, 45, 39, 37, 35, 34],
                        sampleCount: 168
                    )
                ],
                loaded: true
            )
            return
        }
        isLoadingProbe = true
        defer { isLoadingProbe = false }
        let svc = NetworkVpsBackendService(baseURL: session.serverURL, client: session.apiClient)
        if let snap = try? await svc.fetchInstanceProbeSnapshot(
            localId: liveInstance.id,
            ociInstanceId: liveInstance.instanceId,
            displayName: liveInstance.displayName,
            publicIp: liveInstance.publicIp
        ) {
            probeSnapshot = snap
        } else {
            probeSnapshot.loaded = true
        }
    }

    private func runCurrentProbeNow(taskId: String) {
        if session.isDemoMode {
            session.toast.show("演示模式：已触发即时探针采样")
            return
        }
        Task {
            isRunningProbeNow = true
            defer { isRunningProbeNow = false }
            let svc = NetworkVpsBackendService(baseURL: session.serverURL, client: session.apiClient)
            let targetInstId = probeSnapshot.agentInstanceId.isEmpty ? liveInstance.id : probeSnapshot.agentInstanceId
            do {
                let msg = try await svc.runProbeTaskNow(taskId: taskId, instanceId: targetInstId)
                session.toast.show(msg)
                await loadRealProbeData()
            } catch {
                session.toast.show(error.localizedDescription, isError: true)
            }
        }
    }

    private func actionTile(title: String, icon: String, tint: Color, bg: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 32, height: 32)
                    .background(bg)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(L(title))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(palette.recessed)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.border.opacity(0.85), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func probeStatBox(title: String, value: String, valueColor: Color) -> some View {
        OciRecessedBox(palette: palette, padding: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L(title))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                Text(L(value))
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(valueColor)
            }
        }
    }
}
