import SwiftUI
import UIKit

/// 08 · 新建开机工作台（Always Free 守护、ARM 1:6 配比、真实 TIME_PRESETS 时段、实时美元月费预估）
struct BootCreateWorkbenchView: View {
    enum ArchTab: String, CaseIterable, Hashable {
        case arm = "ARM (Ampere)"
        case amd = "AMD (x86)"
    }

    enum AuthMethod: String, CaseIterable, Hashable {
        case ssh = "SSH 密钥"
        case password = "Root 密码"
    }

    enum SchedulePreset: String, CaseIterable, Hashable {
        case allDay = ""
        case earlyMorning = "1-8"
        case daytime = "9-18"
        case night = "18-24"

        var title: String {
            switch self {
            case .allDay: return "全天执行 (0–24点)"
            case .earlyMorning: return "凌晨时段 (1–8点)"
            case .daytime: return "白天时段 (9–18点)"
            case .night: return "夜间/自定义 (18–24点)"
            }
        }

        var subtitle: String {
            switch self {
            case .allDay: return "全天 24 小时持续轮询"
            case .earlyMorning: return "仅 1-8 点低峰尝试"
            case .daytime: return "仅 9-18 点工作时段执行"
            case .night: return "支持起始-结束小时 (如 1-8)"
            }
        }

        var icon: String {
            switch self {
            case .allDay: return "checkmark.circle"
            case .earlyMorning: return "clock"
            case .daytime: return "sun.max"
            case .night: return "slider.horizontal.3"
            }
        }
    }

    let initialTenant: TenantItem?
    let editingTask: BootTaskItem?
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTenantId: Int64?
    @State private var selectedAD: String = "AD-1"
    @State private var archTab: ArchTab
    @State private var shape: ComputeShape
    @State private var ocpu: Int
    @State private var memoryGB: Int
    @State private var bootVolumeGB: Double
    @State private var authMethod: AuthMethod
    @State private var schedulePreset: SchedulePreset
    @State private var loopSeconds: Int
    @State private var isSubmitting: Bool = false
    @State private var systemImages: [SystemImageOption] = []
    @State private var systemImagesRequest: UUID?
    @State private var isLoadingImages: Bool = false
    @State private var didLoadImagesOnce: Bool = false
    @State private var selectedImage: SystemImageOption? = nil
    @State private var rootPasswordDraft: String
    @State private var didApplyInitialTenant: Bool = false

    private var isEditing: Bool { editingTask != nil }

    init(
        initialTenant: TenantItem?,
        editingTask: BootTaskItem? = nil,
        session: AppSession,
        palette: AppPalette
    ) {
        self.initialTenant = initialTenant
        self.editingTask = editingTask
        self.session = session
        self.palette = palette
        _selectedTenantId = State(initialValue: initialTenant?.id)
        if let task = editingTask {
            let isArm = task.architecture.uppercased().contains("ARM")
            _archTab = State(initialValue: isArm ? .arm : .amd)
            _shape = State(initialValue: isArm ? .a1Flex : .e2Micro)
            _ocpu = State(initialValue: max(1, task.ocpu))
            _memoryGB = State(initialValue: max(1, task.memoryGB))
            _bootVolumeGB = State(initialValue: Double(max(47, task.diskGB)))
            _loopSeconds = State(initialValue: max(10, task.loopIntervalSeconds))
            let matchedPreset = SchedulePreset.allCases.first(where: { $0.rawValue == task.dayGap }) ?? .allDay
            _schedulePreset = State(initialValue: matchedPreset)
            _authMethod = State(initialValue: task.rootPassword.isEmpty ? .ssh : .password)
            _rootPasswordDraft = State(initialValue: task.rootPassword.isEmpty ? RootPasswordGenerator.generate() : task.rootPassword)
        } else {
            _archTab = State(initialValue: .arm)
            _shape = State(initialValue: .a1Flex)
            _ocpu = State(initialValue: 4)
            _memoryGB = State(initialValue: 24)
            _bootVolumeGB = State(initialValue: 100)
            _loopSeconds = State(initialValue: 45)
            _schedulePreset = State(initialValue: .allDay)
            _authMethod = State(initialValue: .ssh)
            _rootPasswordDraft = State(initialValue: RootPasswordGenerator.generate())
        }
    }

    /// 完整可选租户列表：若从多区租户的子区域（如首尔）跳转进来，保留该子区域记录置于首位，绝不静默回落到其它账号
    private var selectableTenants: [TenantItem] {
        var list = session.tenants
        if let initT = initialTenant, !list.contains(where: { $0.id == initT.id }) {
            list.insert(initT, at: 0)
        }
        return list
    }

    private var activeTenant: TenantItem {
        let pool = selectableTenants
        if let chosenId = selectedTenantId, let found = pool.first(where: { $0.id == chosenId }) {
            return found
        }
        if let initT = initialTenant {
            return initT
        }
        return pool.first ?? DemoDataCatalog.tenants[0]
    }

    private var costEstimate: BootCostEstimate {
        BootCreateValidator.evaluate(
            shape: shape,
            ocpu: ocpu,
            memoryGB: memoryGB,
            bootVolumeGB: Int(bootVolumeGB)
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 14) {
                    // Always Free 智能守护横幅
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(palette.onSuccessSoft)
                            .frame(width: 30, height: 30)
                            .background(palette.successSoft)
                            .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(L("Always Free 额度智能守护已启动"))
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                StatusPill(text: "零扣费保障", tone: .success, palette: palette)
                            }
                            Text(L("实时计算算力与存储配比，精准阻断超出永久免费额度的意外扣费配置。"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .padding(13)
                    .background(palette.successSoft.opacity(palette.isDark ? 0.85 : 0.75))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.success.opacity(0.35), lineWidth: 1))

                    // F7 极速预设一键填充条（仅新建模式展示）
                    if !isEditing {
                        HStack(spacing: 8) {
                            Button {
                                archTab = .arm
                                shape = .a1Flex
                                ocpu = 4
                                memoryGB = 24
                                bootVolumeGB = 50
                                loopSeconds = 45
                                schedulePreset = .allDay
                                session.toast.show("已一键填充 ARM 4C24G Always Free 满配")
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 11, weight: .bold))
                                    Text(L("ARM 4C24G 满配"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundStyle(palette.accent)
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .background(palette.accentSoft)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(palette.accentBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            Button {
                                archTab = .amd
                                shape = .e2Micro
                                ocpu = 1
                                memoryGB = 1
                                bootVolumeGB = 50
                                loopSeconds = 45
                                schedulePreset = .allDay
                                session.toast.show("已一键填充 AMD E2.1.Micro 保活预设")
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "cpu")
                                        .font(.system(size: 11, weight: .bold))
                                    Text(L("AMD Micro 保活"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundStyle(palette.teal)
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .background(palette.tealSoft)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(palette.teal.opacity(0.35), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // 1. 目标环境与可用区
                    let apiHint = session.endpointLatencyMs > 0 ? "● API 通信延迟 \(session.endpointLatencyMs)ms" : "● 后端在线"
                    OciSectionHeader(title: "目标环境与可用区", trailingText: apiHint, palette: palette)
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 11) {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(L("目标租户"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                    Spacer()
                                    StatusPill(text: "已授权", tone: .success, palette: palette)
                                }
                                if !isEditing && selectableTenants.count > 1 {
                                    OciSelectField(
                                        title: "选择目标租户",
                                        selectedValue: String(activeTenant.id),
                                        options: selectableTenants.map { t in
                                            OciSelectOption(
                                                id: String(t.id),
                                                title: session.isMasked ? PrivacyMasker.maskName(t.name) : t.name,
                                                subtitle: t.regionCode,
                                                emoji: t.regionFlag,
                                                badge: t.accountTypeLabel.isEmpty ? nil : t.accountTypeLabel
                                            )
                                        },
                                        palette: palette,
                                        onSelect: { pickedId in
                                            if let parsed = Int64(pickedId) {
                                                selectedTenantId = parsed
                                            }
                                        }
                                    )
                                } else {
                                    HStack(spacing: 10) {
                                        Text(L(activeTenant.regionFlag))
                                            .font(.system(size: 18))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(L(session.isMasked ? PrivacyMasker.maskName(activeTenant.name) : activeTenant.name))
                                                .font(.system(size: 13.5, weight: .bold))
                                                .foregroundStyle(palette.textPrimary)
                                            Text(L(activeTenant.regionCode))
                                                .font(.system(size: 11.5, design: .monospaced))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(palette.recessed)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.border, lineWidth: 1))
                                }
                            }

                            if isEditing {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(L("可用域 (Availability Domain)"))
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(palette.textSecondary)
                                        Spacer()
                                        StatusPill(text: "原任务固定", tone: .neutral, palette: palette)
                                    }
                                    HStack(spacing: 10) {
                                        Image(systemName: "building.columns")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(palette.textSecondary)
                                        Text(L(editingTask?.availabilityDomains ?? "自动轮询"))
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(palette.textPrimary)
                                        Spacer()
                                        Text(L("\(activeTenant.regionFlag) \(activeTenant.regionCode)"))
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(palette.recessed)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.border, lineWidth: 1))
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(L("可用域 (Availability Domain)"))
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(palette.textSecondary)
                                        Spacer()
                                        Text(L("\(activeTenant.regionFlag) \(activeTenant.regionCode)"))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(palette.textTertiary)
                                    }
                                    OciSelectField(
                                        title: "选择目标可用域",
                                        selectedValue: selectedAD,
                                        options: [
                                            OciSelectOption(id: "AD-1", title: "AD-1 可用域", subtitle: "Availability Domain 1", systemImage: "building.columns"),
                                            OciSelectOption(id: "AD-2", title: "AD-2 可用域", subtitle: "Availability Domain 2", systemImage: "building.columns"),
                                            OciSelectOption(id: "AD-3", title: "AD-3 可用域", subtitle: "Availability Domain 3", systemImage: "building.columns"),
                                            OciSelectOption(id: "自动轮询", title: "自动轮询全部可用域", subtitle: "按区域下全部 AD 自动切换探测", systemImage: "arrow.trianglehead.2.clockwise", badge: "推荐")
                                        ],
                                        palette: palette,
                                        onSelect: { selectedAD = $0 }
                                    )
                                }

                                OciRecessedBox(palette: palette, padding: 10) {
                                    HStack(alignment: .top, spacing: 7) {
                                        Image(systemName: "lightbulb")
                                            .font(.system(size: 13))
                                            .foregroundStyle(palette.warning)
                                        Text(L("支持指定目标可用域（AD-1 / AD-2 / AD-3）或选择自动轮询该区域全部可用域。"))
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                }
                            }
                        }
                    }

                    // 2. 计算规格
                    OciSectionHeader(title: "计算规格 (SHAPE CONFIGURATION)", trailingText: isEditing ? "编辑算力与磁盘" : "ARM 黄金配比 1:6", palette: palette)
                    OciCard(palette: palette) {
                        VStack(spacing: 11) {
                            if isEditing {
                                // 编辑模式（/boot/updateBoot）不支持变更架构与 Shape，锁定展示以与提交参数严格一致
                                OciRecessedBox(palette: palette, padding: 11) {
                                    HStack(spacing: 10) {
                                        Image(systemName: "cpu")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(palette.accent)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(L(shape.rawValue))
                                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                                .foregroundStyle(palette.textPrimary)
                                            Text(L("\(editingTask?.architecture ?? (shape.isARM ? "ARM64 Ampere" : "AMD x86")) · 架构与机型创建后不可修改"))
                                                .font(.system(size: 11))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        Spacer()
                                        StatusPill(text: "已锁定", tone: .neutral, palette: palette)
                                    }
                                }
                            } else {
                                OciSegmentedControl(
                                    items: ArchTab.allCases,
                                    selection: $archTab,
                                    title: { $0.rawValue },
                                    icon: { _ in "cpu" },
                                    palette: palette
                                )
                                .onChange(of: archTab) { _, next in
                                    if next == .arm {
                                        shape = .a1Flex; ocpu = 4; memoryGB = 24
                                    } else {
                                        shape = .e2Micro; ocpu = 1; memoryGB = 1
                                    }
                                }

                                // 3 列 Shape 卡片（单行无竖排挤压）
                                HStack(spacing: 8) {
                                    ForEach(ComputeShape.allCases) { item in
                                        let active = (shape == item)
                                        Button {
                                            shape = item
                                            archTab = item.isARM ? .arm : .amd
                                            if item == .a1Flex { ocpu = 4; memoryGB = 24 }
                                            else if item == .e2Micro { ocpu = 1; memoryGB = 1 }
                                            else { ocpu = 2; memoryGB = 16 }
                                        } label: {
                                            VStack(alignment: .leading, spacing: 5) {
                                                HStack(spacing: 4) {
                                                    Text(L(item.shortTitle))
                                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                        .foregroundStyle(active ? palette.accent : palette.textPrimary)
                                                        .lineLimit(1)
                                                    if item == .a1Flex {
                                                        Text("FREE")
                                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                                            .foregroundStyle(palette.onAccent)
                                                            .padding(.horizontal, 4)
                                                            .padding(.vertical, 1.5)
                                                            .background(palette.success)
                                                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                                    }
                                                }
                                                Text(L(item.subtitle))
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(palette.textSecondary)
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.85)
                                            }
                                            .padding(10)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(active ? palette.accentSoft : palette.tile)
                                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                    .stroke(active ? palette.accent : palette.border, lineWidth: active ? 1.5 : 1)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }

                            // OCPU 步进器
                            stepperBox(
                                title: "OCPU 算力核心",
                                badge: shape == .a1Flex ? "Ampere® Altra™" : "AMD EPYC",
                                valueText: "\(ocpu) 核",
                                hint: "有效区间: 1 – 80 核 · 免费额度上限 4 核",
                                onMinus: {
                                    if ocpu > 1 {
                                        ocpu -= 1
                                        if shape == .a1Flex { memoryGB = ocpu * 6 }
                                    }
                                },
                                onPlus: {
                                    if ocpu < 80 {
                                        ocpu += 1
                                        if shape == .a1Flex { memoryGB = min(512, ocpu * 6) }
                                    }
                                }
                            )

                            // 内存步进器
                            stepperBox(
                                title: "物理内存 (RAM)",
                                badge: "对齐 1:6 配比",
                                valueText: "\(memoryGB) GB",
                                hint: "有效区间: 1 – 512 GB · 1 OCPU 对齐 6 GB (免费上限 24 GB)",
                                onMinus: { if memoryGB > 1 { memoryGB -= 1 } },
                                onPlus: { if memoryGB < 512 { memoryGB += 1 } }
                            )

                            // 系统引导卷滑块
                            OciRecessedBox(palette: palette, padding: 11) {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(L("系统引导卷容量"))
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(palette.textPrimary)
                                        Spacer()
                                        Text(L("\(Int(bootVolumeGB)) GB"))
                                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(palette.accent)
                                    }
                                    Slider(value: $bootVolumeGB, in: 50...250, step: 10)
                                        .tint(palette.accent)
                                    Text(L("有效区间: 50 – 32,768 GB · 建议 100 GB (免费总上限 200 GB)"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }

                            // 实时免费守护反馈条
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: costEstimate.isAlwaysFree ? "checkmark.seal" : "exclamationmark.triangle")
                                    .foregroundStyle(costEstimate.isAlwaysFree ? palette.onSuccessSoft : palette.warning)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L(costEstimate.isAlwaysFree
                                         ? "ARM 1:6 黄金配比已对齐 · 完全处于 Always Free 免费额度内"
                                         : (costEstimate.warningMessage ?? "当前配置将产生按量费用")))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(costEstimate.isAlwaysFree ? palette.onSuccessSoft : palette.onWarningSoft)
                                    Text(L("剩余配额利用: \(ocpu)/4 OCPU · 引导卷: \(Int(bootVolumeGB))/200 GB · \(costEstimate.isAlwaysFree ? "无隐性扣费风险" : "按量计费")"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(costEstimate.isAlwaysFree ? palette.successSoft : palette.warningSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                    }

                    // 3. 操作系统与访问凭证
                    OciSectionHeader(title: isEditing ? "访问凭证与 Root 密码" : "操作系统与访问凭证", trailingText: shape.isARM ? "Architecture: aarch64" : "Architecture: x86_64", palette: palette)
                    OciCard(palette: palette) {
                        VStack(spacing: 11) {
                            if isEditing {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "opticaldiscdrive")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack {
                                            Text(L("沿用原任务系统镜像"))
                                                .font(.system(size: 13.5, weight: .bold))
                                                .foregroundStyle(palette.textPrimary)
                                            Spacer()
                                            StatusPill(text: "不可修改", tone: .neutral, palette: palette)
                                        }
                                        Text(L("编辑模式仅提交 OCPU、内存、引导卷、Root 密码、抢机时段与轮询间隔"))
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                }
                            } else if !session.isDemoMode && systemImages.isEmpty && (isLoadingImages || !didLoadImagesOnce) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(L("系统镜像 (OS Image)"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.textSecondary)
                                    HStack(spacing: 10) {
                                        ProgressView()
                                            .controlSize(.small)
                                            .tint(palette.accent)
                                        Text(L("正在拉取 \(shape.isARM ? "ARM64" : "AMD x86") 官方系统镜像…"))
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(palette.textSecondary)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 46)
                                    .background(palette.tile)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .stroke(palette.border, lineWidth: 1)
                                    )
                                }
                            } else if !systemImages.isEmpty {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(L("系统镜像 (OS Image)"))
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(palette.textSecondary)
                                        Spacer()
                                        if !session.isDemoMode {
                                            Button {
                                                Task { await loadSystemImages(forceRefresh: true) }
                                            } label: {
                                                HStack(spacing: 4) {
                                                    if isLoadingImages {
                                                        ProgressView()
                                                            .controlSize(.mini)
                                                            .tint(palette.accent)
                                                    } else {
                                                        Image(systemName: "arrow.clockwise")
                                                            .font(.system(size: 10.5, weight: .semibold))
                                                    }
                                                    Text(L(isLoadingImages ? "刷新中…" : "刷新镜像"))
                                                        .font(.system(size: 11, weight: .semibold))
                                                }
                                                .foregroundStyle(palette.accent)
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(isLoadingImages)
                                        }
                                    }
                                    OciSelectField(
                                        title: "选择系统镜像",
                                        selectedValue: selectedImage?.id ?? systemImages.first?.id ?? "",
                                        options: systemImages.map { img in
                                            OciSelectOption(
                                                id: img.id,
                                                title: img.displayName,
                                                subtitle: "\(img.operatingSystem) \(img.operatingSystemVersion)",
                                                systemImage: "opticaldiscdrive"
                                            )
                                        },
                                        palette: palette,
                                        onSelect: { pickedId in
                                            selectedImage = systemImages.first(where: { $0.id == pickedId })
                                        }
                                    )
                                }
                            } else {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "terminal")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(L(selectedImage?.displayName ?? "Canonical Ubuntu 24.04 LTS"))
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(palette.textPrimary)
                                            Spacer()
                                            Text(L("官方源"))
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(palette.teal)
                                        }
                                        Text(L("官方最新构建 Minimal 精简内核 · \(shape.isARM ? "aarch64" : "x86_64") 架构"))
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                }
                            }

                            HStack {
                                Text(L("认证鉴权方式"))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                OciSegmentedControl(
                                    items: AuthMethod.allCases,
                                    selection: $authMethod,
                                    title: { $0.rawValue },
                                    palette: palette
                                )
                                .frame(width: 176)
                            }

                            OciRecessedBox(palette: palette, padding: 10) {
                                HStack {
                                    Image(systemName: authMethod == .ssh ? "key" : "lock")
                                        .foregroundStyle(palette.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L(authMethod == .ssh ? "后端托管 SSH 公钥（自动注入）" : rootPasswordDraft))
                                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Text(L(authMethod == .ssh ? "ED25519 · 开机时自动写入 authorized_keys" : "16 位强随机密码 · 点击右侧可复制或重生成"))
                                            .font(.system(size: 11))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    Spacer()
                                    if authMethod == .password {
                                        Button {
                                            UIPasteboard.general.string = rootPasswordDraft
                                            session.toast.show("已复制 Root 强密码")
                                        } label: {
                                            Image(systemName: "doc.on.doc")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(palette.textSecondary)
                                                .frame(width: 28, height: 28)
                                                .background(palette.card)
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.border, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(L("复制 Root 密码"))

                                        Button(L("重新生成")) {
                                            rootPasswordDraft = RootPasswordGenerator.generate()
                                            session.toast.show("已生成新的 16 位强 Root 密码")
                                        }
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(palette.card)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.border, lineWidth: 1))
                                    } else {
                                        Text(L("自动载入"))
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(palette.teal)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(palette.tealSoft)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                    }

                    // 4. 抢机时段与轮询调度（严格对齐后端 TIME_PRESETS）
                    OciSectionHeader(title: "抢机时段与轮询调度", trailingText: "智能避障机制", palette: palette)
                    OciCard(palette: palette) {
                        VStack(spacing: 11) {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(SchedulePreset.allCases, id: \.self) { preset in
                                    let active = (schedulePreset == preset)
                                    Button {
                                        schedulePreset = preset
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 5) {
                                                Image(systemName: preset.icon)
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(active ? palette.accent : palette.textSecondary)
                                                Text(L(preset.title))
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(active ? palette.accent : palette.textPrimary)
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.85)
                                            }
                                            Text(L(preset.subtitle))
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(palette.textSecondary)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.85)
                                        }
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(active ? palette.accentSoft : palette.tile)
                                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                .stroke(active ? palette.accent : palette.border, lineWidth: active ? 1.5 : 1)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            OciRecessedBox(palette: palette, padding: 11) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L("轮询探测间隔"))
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(palette.textPrimary)
                                        Text(L("推荐 30–60s 避免触发速率限制"))
                                            .font(.system(size: 11))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    Spacer()
                                    OciFilterSelectChip(
                                        sheetTitle: "选择轮询探测间隔",
                                        label: "\(loopSeconds) 秒",
                                        selectedValue: String(loopSeconds),
                                        options: [
                                            OciSelectOption(id: "30", title: "30 秒", subtitle: "高频探测 · 放货响应最快", systemImage: "timer"),
                                            OciSelectOption(id: "45", title: "45 秒", subtitle: "平衡探测 · 推荐默认值", systemImage: "timer", badge: "推荐"),
                                            OciSelectOption(id: "60", title: "60 秒", subtitle: "稳健探测 · 降低限流风险", systemImage: "timer"),
                                            OciSelectOption(id: "90", title: "90 秒", subtitle: "低频探测 · 适合长期挂机", systemImage: "timer"),
                                            OciSelectOption(id: "120", title: "120 秒", subtitle: "极低频探测 · 最省配额", systemImage: "timer")
                                        ],
                                        palette: palette,
                                        systemImage: "timer",
                                        onSelect: { val in
                                            if let sec = Int(val) { loopSeconds = sec }
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 16)
            }

            // 固定底部提交条：实时美元月费预估 + 启动抢机按钮
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("预估消耗"))
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textSecondary)
                        HStack(alignment: .lastTextBaseline, spacing: 3) {
                            Text(L(costEstimate.formattedMonthlyUSD))
                                .font(.system(size: 17, weight: .bold, design: .monospaced))
                                .foregroundStyle(costEstimate.isAlwaysFree ? palette.onSuccessSoft : palette.warning)
                            Text(L(costEstimate.isAlwaysFree ? "/ 月 (Always Free)" : "/ 月 (估算)"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button {
                        Task {
                            isSubmitting = true
                            let ok: Bool
                            if let task = editingTask {
                                ok = await session.updateBootTask(
                                    id: task.id,
                                    ocpu: ocpu,
                                    memoryGB: memoryGB,
                                    diskGB: Int(bootVolumeGB),
                                    loopSeconds: loopSeconds,
                                    rootPassword: authMethod == .password ? rootPasswordDraft : task.rootPassword,
                                    dayGap: schedulePreset.rawValue
                                )
                            } else {
                                ok = await session.submitNewBootTask(
                                    tenant: activeTenant,
                                    region: activeTenant.regionCode,
                                    ad: selectedAD,
                                    shape: shape,
                                    ocpu: ocpu,
                                    memoryGB: memoryGB,
                                    bootVolumeGB: Int(bootVolumeGB),
                                    loopSeconds: loopSeconds,
                                    dayGap: schedulePreset.rawValue,
                                    rootPassword: rootPasswordDraft,
                                    image: selectedImage
                                )
                            }
                            isSubmitting = false
                            if ok { dismiss() }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isEditing ? "checkmark.circle.fill" : "bolt.fill")
                            Text(L(isEditing ? "保存任务配置" : "校验并启动抢机"))
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 18)
                        .frame(height: 44)
                        .background(palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSubmitting)
                }

                Text(L(isEditing
                     ? "编辑保存将调用 /boot/updateBoot 直接更新原任务 #\(editingTask?.id ?? 0)，不会新建重复任务。"
                     : "任务创建后由系统守护进程后台接管，放货成功将通过 Telegram / Bark 毫秒级通知。"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.textTertiary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .background(palette.card)
            .overlay(alignment: .top) {
                Rectangle().fill(palette.border).frame(height: 1)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L(isEditing ? "编辑抢机配置 #\(editingTask?.id ?? 0)" : "新建开机工作台"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isEditing {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await loadSystemImages(forceRefresh: true) }
                    } label: {
                        Label(L("刷新"), systemImage: "arrow.clockwise")
                    }
                    .disabled(systemImagesRequest != nil)
                }
            }
        }
        .onAppear {
            if !didApplyInitialTenant {
                didApplyInitialTenant = true
                if let initT = initialTenant {
                    selectedTenantId = initT.id
                } else {
                    selectedTenantId = session.tenants.first?.id
                }
            }
        }
        .task(id: "\(activeTenant.id)-\(shape.rawValue)") {
            await loadSystemImages()
        }
    }

    private func loadSystemImages(forceRefresh: Bool = false) async {
        guard !isEditing else { return }
        let tenantID = activeTenant.id
        let targetShape = shape
        let request = UUID()
        systemImagesRequest = request
        isLoadingImages = true
        defer {
            if systemImagesRequest == request {
                systemImagesRequest = nil
                isLoadingImages = false
                if !Task.isCancelled {
                    didLoadImagesOnce = true
                }
            }
        }

        let images = await session.querySystemImages(tenantId: tenantID, shape: targetShape, refresh: forceRefresh)
        guard !Task.isCancelled, systemImagesRequest == request, activeTenant.id == tenantID, shape == targetShape else { return }
        systemImages = images
        selectedImage = images.first(where: { $0.id == selectedImage?.id }) ?? images.first
    }

    private func stepperBox(
        title: String,
        badge: String,
        valueText: String,
        hint: String,
        onMinus: @escaping () -> Void,
        onPlus: @escaping () -> Void
    ) -> some View {
        OciRecessedBox(palette: palette, padding: 11) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    HStack(spacing: 6) {
                        Text(L(title))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text(L(badge))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.teal)
                            .lineLimit(1)
                    }
                    Spacer()
                    HStack(spacing: 10) {
                        Button(action: onMinus) {
                            Image(systemName: "minus")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(.plain)

                        Text(L(valueText))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .frame(minWidth: 44)

                        Button(action: onPlus) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(palette.card)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(palette.border, lineWidth: 1))
                }

                Text(L(hint))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}
