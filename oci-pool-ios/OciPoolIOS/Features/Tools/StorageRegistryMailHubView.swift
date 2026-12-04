import SwiftUI
import UIKit

/// 17 · 存储、镜像与邮件服务页（支持 4 模块全真实数据：块存储扩容快照 / 对象存储桶与 PAR / OCIR 容器镜像仓库 / OCI 邮件发件域与记录）
struct StorageRegistryMailHubView: View {
    enum Tab: String, CaseIterable, Hashable {
        case block = "块存储"
        case object = "对象存储"
        case registry = "容器镜像"
        case mail = "邮件服务"
    }

    private struct BucketSelection: Identifiable, Equatable {
        let tenantId: Int64
        let namespace: String
        let bucketName: String
        var id: String { "\(tenantId)-\(bucketName)" }
    }

    let session: AppSession
    let palette: AppPalette

    @State private var tab: Tab
    @State private var selectedTenantId: Int64 = 0
    @State private var isLoading: Bool = false
    @State private var loadError: String? = nil
    @State private var loadSerial: Int = 0
    @State private var loadedVolumesTenantId: Int64 = 0
    @State private var loadedBucketsTenantId: Int64 = 0
    @State private var loadedRegistryTenantId: Int64 = 0

    // 块存储弹窗
    @State private var editingVolume: StorageVolumeItem? = nil
    @State private var backingUpVolume: StorageVolumeItem? = nil

    // 对象存储详情弹窗（显式绑定归属租户与命名空间，杜绝跨租户误点）
    @State private var storageNamespace: String = ""
    @State private var selectedBucket: BucketSelection? = nil

    // 容器镜像 OCIR 状态
    @State private var registryOverview: StorageRegistryMailBackendService.RegistryOverviewModel? = nil
    @State private var selectedRepo: StorageRegistryMailBackendService.RegistryRepoModel? = nil

    // 邮件服务状态
    @State private var emailConfigs: [StorageRegistryMailBackendService.EmailTenantConfigModel] = []
    @State private var emailContacts: [StorageRegistryMailBackendService.EmailContactModel] = []
    @State private var emailRecords: [StorageRegistryMailBackendService.EmailRecordModel] = []

    init(session: AppSession, palette: AppPalette, initialTab: Tab = .block) {
        self.session = session
        self.palette = palette
        _tab = State(initialValue: initialTab)
        _selectedTenantId = State(initialValue: session.tenants.first?.id ?? 0)
    }

    private var activeTenant: TenantItem? {
        session.tenants.first(where: { $0.id == selectedTenantId }) ?? session.tenants.first
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OciSegmentedControl(
                    items: Tab.allCases,
                    selection: $tab,
                    title: { $0.rawValue },
                    palette: palette
                )

                // 租户切换条（邮件服务为全局跨租户视图，其余三项按租户查询）
                if tab != .mail && !session.tenants.isEmpty {
                    HStack {
                        Text(L("目标租户"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        OciFilterSelectChip(
                            sheetTitle: "选择要查看的租户",
                            label: activeTenant.map { "\($0.regionFlag) \($0.name)" } ?? "选择租户",
                            selectedValue: String(activeTenant?.id ?? 0),
                            options: session.tenants.map { t in
                                OciSelectOption(
                                    id: String(t.id),
                                    title: t.name,
                                    subtitle: t.regionCode,
                                    emoji: t.regionFlag,
                                    badge: t.isActive ? "正常" : "异常"
                                )
                            },
                            palette: palette,
                            isActive: true,
                            onSelect: { pickedId in
                                if let tid = Int64(pickedId), tid != selectedTenantId {
                                    resetTenantScopedState()
                                    selectedTenantId = tid
                                }
                            }
                        )
                    }
                }

                if let err = loadError {
                    OciCard(palette: palette, borderColor: palette.dangerBorder) {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(palette.danger)
                            Text(L(err))
                                .font(.system(size: 12))
                                .foregroundStyle(palette.danger)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button(L("重试")) {
                                Task { await loadForCurrentTab(forceRefresh: true) }
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .buttonStyle(.plain)
                        }
                    }
                }

                switch tab {
                case .block:
                    blockStorageSection
                case .object:
                    objectStorageSection
                case .registry:
                    registrySection
                case .mail:
                    mailSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("存储 · 镜像 · 邮件"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await loadForCurrentTab(forceRefresh: true) }
                } label: {
                    Label(L("刷新"), systemImage: "arrow.clockwise")
                }
                .disabled(isLoading)
            }
        }
        .sheet(item: $editingVolume) { vol in
            BlockVolumeEditSheet(
                session: session,
                palette: palette,
                tenantId: activeTenant?.id ?? 0,
                volume: vol
            ) {
                await loadForCurrentTab()
            }
        }
        .sheet(item: $backingUpVolume) { vol in
            BlockVolumeBackupSheet(
                session: session,
                palette: palette,
                tenantId: activeTenant?.id ?? 0,
                volume: vol
            ) {
                await loadForCurrentTab()
            }
        }
        .sheet(item: $selectedBucket) { sel in
            StorageBucketDetailSheet(
                session: session,
                palette: palette,
                tenantId: sel.tenantId,
                namespace: sel.namespace,
                bucketName: sel.bucketName
            )
        }
        .sheet(item: $selectedRepo) { repo in
            RegistryRepoImagesSheet(
                session: session,
                palette: palette,
                tenantId: activeTenant?.id ?? 0,
                endpoint: registryOverview?.registryEndpoint ?? "",
                repo: repo
            )
        }
        .task(id: "\(tab.rawValue)-\(activeTenant?.id ?? 0)") {
            await loadForCurrentTab()
        }
        .refreshable {
            await loadForCurrentTab(forceRefresh: true)
        }
    }

    // MARK: - 1. 块存储

    @ViewBuilder
    private var blockStorageSection: some View {
        let currentTid = activeTenant?.id ?? 0
        let staleOrLoading = !session.isDemoMode && (isLoading || loadedVolumesTenantId != currentTid)
        let displayedVolumes = staleOrLoading ? [] : session.storageVolumes
        let usedGB = displayedVolumes.reduce(0) { $0 + $1.sizeGB }
        OciSectionHeader(
            title: "块存储与引导卷（\(usedGB) / 200 GB 免费池）",
            systemImage: "internaldrive",
            trailingText: staleOrLoading ? "加载中…" : "\(displayedVolumes.count) 卷",
            palette: palette
        )
        if staleOrLoading {
            loadingCard("正在拉取租户块存储与引导卷…")
        } else if displayedVolumes.isEmpty {
            emptyCard("当前租户暂无块存储或引导卷记录")
        } else {
            ForEach(displayedVolumes) { vol in
                OciCard(palette: palette, padding: 13) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Text(L(vol.name))
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            StatusPill(text: vol.kindLabel, tone: vol.kindLabel == "引导卷" ? .accent : .teal, palette: palette)
                        }
                        Text(L("\(vol.sizeGB) GB · 挂载: \(vol.attachedInstance) · VPU \(vol.vpu)"))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                        HStack(spacing: 8) {
                            pillButton("扩容 / 调 VPU") { editingVolume = vol }
                            pillButton("创建快照备份") { backingUpVolume = vol }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 2. 对象存储

    @ViewBuilder
    private var objectStorageSection: some View {
        let currentTid = activeTenant?.id ?? 0
        let staleOrLoading = !session.isDemoMode && (isLoading || loadedBucketsTenantId != currentTid)
        let displayedBuckets = staleOrLoading ? [] : session.storageBuckets
        OciSectionHeader(
            title: "对象存储桶（点击查看对象与 PAR）",
            systemImage: "shippingbox",
            trailingText: staleOrLoading ? "加载中…" : (storageNamespace.isEmpty ? "\(displayedBuckets.count) 桶" : "NS: \(storageNamespace)"),
            palette: palette
        )
        if staleOrLoading {
            loadingCard("正在拉取租户对象存储桶…")
        } else if displayedBuckets.isEmpty {
            emptyCard("当前租户暂无对象存储桶")
        } else {
            ForEach(displayedBuckets, id: \.self) { bucket in
                Button {
                    selectedBucket = BucketSelection(
                        tenantId: currentTid,
                        namespace: storageNamespace,
                        bucketName: bucket
                    )
                } label: {
                    OciCard(palette: palette, padding: 13) {
                        HStack {
                            Image(systemName: "shippingbox.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(palette.accent)
                                .frame(width: 34, height: 34)
                                .background(palette.accentSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L(bucket))
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.textPrimary)
                                Text(L("点击浏览对象文件、预签名 URL 与 PAR"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textTertiary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 3. 容器镜像仓库 (OCIR)

    @ViewBuilder
    private var registrySection: some View {
        let currentTid = activeTenant?.id ?? 0
        let staleOrLoading = !session.isDemoMode && (isLoading || loadedRegistryTenantId != currentTid)
        let displayedOverview = staleOrLoading ? nil : registryOverview
        OciSectionHeader(
            title: "OCI 容器镜像仓库 (OCIR)",
            systemImage: "cube.box",
            trailingText: staleOrLoading ? "同步中…" : "\(displayedOverview?.repositories.count ?? 0) 仓库",
            palette: palette
        )
        if staleOrLoading {
            loadingCard("正在拉取容器镜像仓库总览 (/api/oci/container-registry/overview)…")
        } else if let ov = displayedOverview {
            OciCard(palette: palette, padding: 13) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L(ov.registryEndpoint.isEmpty ? "ocir.io" : ov.registryEndpoint))
                                .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                            Text(L("命名空间：\(ov.namespace.isEmpty ? "—" : ov.namespace) · 区域：\(ov.region.isEmpty ? (activeTenant?.regionCode ?? "—") : ov.region)"))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        StatusPill(text: "\(ov.imageCount) 镜像", tone: .teal, palette: palette, mono: true)
                    }
                    HStack(spacing: 8) {
                        StatusPill(text: "仓库 \(ov.repositoryCount)", tone: .neutral, palette: palette, mono: true)
                        StatusPill(text: "公开 \(ov.publicCount)", tone: .success, palette: palette, mono: true)
                        StatusPill(text: "私有 \(ov.privateCount)", tone: .accent, palette: palette, mono: true)
                        StatusPill(text: "免费额 \(ov.freeLimitGBs)G", tone: .neutral, palette: palette, mono: true)
                    }
                }
            }

            if ov.repositories.isEmpty {
                emptyCard("当前租户下暂无 OCIR 容器镜像仓库")
            } else {
                ForEach(ov.repositories) { repo in
                    Button {
                        selectedRepo = repo
                    } label: {
                        OciCard(palette: palette, padding: 13) {
                            HStack(spacing: 10) {
                                Image(systemName: "shippingbox")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(palette.teal)
                                    .frame(width: 34, height: 34)
                                    .background(palette.tealSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(L(repo.displayName))
                                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(1)
                                        StatusPill(text: repo.isPublic ? "公开" : "私有", tone: repo.isPublic ? .success : .neutral, palette: palette)
                                    }
                                    Text(L("\(repo.imageCount) 个镜像版本 · \(formatBytes(repo.layersSizeInBytes))"))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(palette.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textTertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            emptyCard("暂未获取到容器镜像仓库数据，点击右上角刷新重试")
        }
    }

    // MARK: - 4. 邮件服务 (OCI Email Delivery)

    @ViewBuilder
    private var mailSection: some View {
        OciSectionHeader(
            title: "已开启邮件服务的租户发件域",
            systemImage: "envelope",
            trailingText: isLoading ? "刷新中…" : "\(emailConfigs.count) 租户",
            palette: palette
        )
        if isLoading && emailConfigs.isEmpty {
            loadingCard("正在拉取 OCI 邮件发件域、收件人与发送记录…")
        } else if emailConfigs.isEmpty {
            emptyCard("暂无已开启 OCI 邮件服务的租户（可在 Web/Mac 端完成发件域 DKIM 验证后启用）")
        } else {
            ForEach(emailConfigs) { cfg in
                OciCard(palette: palette, padding: 13) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(L(cfg.tenantName))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            StatusPill(text: cfg.active ? "已启用" : "已停用", tone: cfg.active ? .success : .neutral, palette: palette)
                        }
                        Text(L("发件地址：\(cfg.senderEmail.isEmpty ? cfg.domainName : cfg.senderEmail)"))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                        HStack {
                            Text(L("今日已发 \(cfg.todaySentCount) / \(cfg.dailyEmailLimit)"))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                            Spacer()
                        }
                        OciProgressBar(
                            ratio: min(1, Double(cfg.todaySentCount) / Double(max(1, cfg.dailyEmailLimit))),
                            tint: palette.info,
                            track: palette.tile
                        )
                    }
                }
            }
        }

        OciSectionHeader(title: "收件人联系人 (/email/receive/list)", trailingText: "\(emailContacts.count) 人", palette: palette)
        if emailContacts.isEmpty {
            emptyCard("暂无已保存的邮件收件人")
        } else {
            OciCard(palette: palette, padding: 12) {
                VStack(spacing: 8) {
                    ForEach(emailContacts.prefix(20)) { c in
                        OciRecessedBox(palette: palette, padding: 9) {
                            HStack {
                                Text(L(c.name))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                Text(L(c.email))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                    }
                }
            }
        }

        OciSectionHeader(title: "近期邮件发送记录 (/email/body/list)", trailingText: "\(emailRecords.count) 条", palette: palette)
        if emailRecords.isEmpty {
            emptyCard("暂无邮件发送历史记录")
        } else {
            ForEach(emailRecords.prefix(15)) { rec in
                OciCard(palette: palette, padding: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L(rec.title))
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            StatusPill(
                                text: "成功 \(rec.receiveSuccessTotal)/\(rec.receiveTotal)",
                                tone: rec.receiveFailTotal > 0 ? .warning : .success,
                                palette: palette,
                                mono: true
                            )
                        }
                        Text(L("\(rec.senderEmail) · \(rec.createTime)"))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: - 租户隔离重置 & 按当前 Tab 精确拉取真实数据

    /// 切换目标租户时立即同步清空上一租户缓存与打开的选择态，防止旧资源短暂可见或跨租户误点
    private func resetTenantScopedState() {
        loadSerial += 1
        loadError = nil
        isLoading = true
        loadedVolumesTenantId = 0
        loadedBucketsTenantId = 0
        loadedRegistryTenantId = 0
        session.storageVolumes = []
        session.storageBuckets = []
        storageNamespace = ""
        registryOverview = nil
        editingVolume = nil
        backingUpVolume = nil
        selectedBucket = nil
        selectedRepo = nil
    }

    private func loadForCurrentTab(forceRefresh: Bool = false) async {
        loadError = nil
        guard !session.isDemoMode else {
            isLoading = false
            if tab == .registry && registryOverview == nil {
                registryOverview = .init(region: "ap-tokyo-1", registryEndpoint: "nrt.ocir.io", namespace: "demo-ns", repositoryCount: 1, publicCount: 0, privateCount: 1, imageCount: 2, freeLimitGBs: 500, repositories: [
                    .init(id: "demo-repo", displayName: "oci-pool/server", namespace: "demo-ns", isPublic: false, isImmutable: false, imageCount: 2, layersSizeInBytes: 185_000_000, timeCreated: "2026-11-20", fullPath: "nrt.ocir.io/demo-ns/oci-pool/server")
                ])
            }
            return
        }
        loadSerial += 1
        let reqSerial = loadSerial
        let targetTab = tab
        let targetTid = activeTenant?.id ?? 0
        isLoading = true
        defer {
            if reqSerial == loadSerial {
                isLoading = false
            }
        }
        let svc = StorageRegistryMailBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            switch targetTab {
            case .block:
                guard targetTid > 0 else { return }
                let vols = try await svc.fetchBlockVolumes(tenantId: targetTid, refresh: forceRefresh)
                guard !Task.isCancelled, reqSerial == loadSerial, (activeTenant?.id ?? 0) == targetTid else { return }
                session.storageVolumes = vols
                loadedVolumesTenantId = targetTid
            case .object:
                guard targetTid > 0 else { return }
                async let ns = try? svc.fetchNamespace(tenantId: targetTid)
                let buckets = try await svc.fetchBuckets(tenantId: targetTid, refresh: forceRefresh)
                let resolvedNS = (await ns) ?? ""
                guard !Task.isCancelled, reqSerial == loadSerial, (activeTenant?.id ?? 0) == targetTid else { return }
                storageNamespace = resolvedNS
                session.storageBuckets = buckets
                loadedBucketsTenantId = targetTid
            case .registry:
                guard targetTid > 0 else { return }
                let ov = try await svc.fetchRegistryOverview(tenantId: targetTid, refresh: forceRefresh)
                guard !Task.isCancelled, reqSerial == loadSerial, (activeTenant?.id ?? 0) == targetTid else { return }
                registryOverview = ov
                loadedRegistryTenantId = targetTid
            case .mail:
                async let cfgs = svc.fetchEnabledEmailConfigs()
                async let contacts = try? svc.fetchEmailContacts()
                async let recs = try? svc.fetchEmailRecords()
                let loadedCfgs = try await cfgs
                let loadedContacts = (await contacts) ?? []
                let loadedRecs = (await recs) ?? []
                guard !Task.isCancelled, reqSerial == loadSerial, tab == .mail else { return }
                emailConfigs = loadedCfgs
                emailContacts = loadedContacts
                emailRecords = loadedRecs
            }
        } catch {
            if Task.isCancelled || (error is CancellationError) || reqSerial != loadSerial { return }
            if case APIError.network(let msg) = error, msg.contains("已取消") || msg.lowercased().contains("cancelled") { return }
            if let urlErr = error as? URLError, urlErr.code == .cancelled { return }
            loadError = error.localizedDescription
        }
    }

    private func loadingCard(_ text: String) -> some View {
        OciSkeletonQuotaRows(count: 3, headerHint: text, palette: palette)
    }

    private func emptyCard(_ text: String) -> some View {
        OciCard(palette: palette) {
            Text(L(text))
                .font(.system(size: 13))
                .foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
        }
    }

    private func pillButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(L(title), action: action)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(palette.tile)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .buttonStyle(.plain)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let gb = Double(bytes) / (1024 * 1024 * 1024)
        if gb >= 1 { return String(format: "%.2f GB", gb) }
        let mb = Double(bytes) / (1024 * 1024)
        if mb >= 1 { return String(format: "%.1f MB", mb) }
        return "\(bytes) B"
    }
}

/// 对象存储桶详情弹窗（真实对象列表 + 预签名 URL + PAR 列表与创建）
private struct StorageBucketDetailSheet: View {
    let session: AppSession
    let palette: AppPalette
    let tenantId: Int64
    let namespace: String
    let bucketName: String

    @Environment(\.dismiss) private var dismiss
    @State private var resolvedNS: String = ""
    @State private var objects: [StorageRegistryMailBackendService.StorageObjectModel] = []
    @State private var pars: [StorageRegistryMailBackendService.StorageParModel] = []
    @State private var isLoading: Bool = true
    @State private var errorMsg: String? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if isLoading {
                        ProgressView(L("正在加载对象列表与 PAR…"))
                            .padding(.vertical, 24)
                    } else if let err = errorMsg {
                        OciCard(palette: palette, borderColor: palette.dangerBorder) {
                            Text(L(err))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.danger)
                        }
                    } else {
                        OciSectionHeader(title: "对象列表（\(objects.count) 个）", trailingText: resolvedNS.isEmpty ? nil : "NS: \(resolvedNS)", palette: palette)
                        if objects.isEmpty {
                            OciCard(palette: palette) {
                                Text(L("该存储桶暂无对象文件"))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                            }
                        } else {
                            ForEach(objects) { obj in
                                OciCard(palette: palette, padding: 12) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(L(obj.name))
                                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)
                                            Text(L("\(obj.sizeBytes) B · \(obj.timeModified)"))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        Spacer()
                                        Button(L("预签名")) {
                                            Task { await copyPresigned(obj.name) }
                                        }
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(palette.accentSoft)
                                        .clipShape(Capsule())
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        OciSectionHeader(title: "预认证请求 PAR（\(pars.count) 条）", palette: palette)
                        if pars.isEmpty {
                            OciCard(palette: palette) {
                                Text(L("暂无有效预认证请求 (PAR)"))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                        } else {
                            ForEach(pars) { par in
                                OciCard(palette: palette, padding: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack {
                                            Text(L(par.name))
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(palette.textPrimary)
                                            Spacer()
                                            StatusPill(text: par.accessType, tone: .teal, palette: palette, mono: true)
                                        }
                                        Text(L("到期：\(par.timeExpires)"))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L(bucketName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("关闭")) { dismiss() }
                }
            }
            .task {
                await loadBucketContent()
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func loadBucketContent() async {
        guard !session.isDemoMode else { isLoading = false; return }
        isLoading = true
        defer { isLoading = false }
        let svc = StorageRegistryMailBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let ns = namespace.isEmpty ? (try await svc.fetchNamespace(tenantId: tenantId)) : namespace
            resolvedNS = ns
            async let objs = svc.listObjects(tenantId: tenantId, namespace: ns, bucketName: bucketName)
            async let parList = try? svc.listPars(tenantId: tenantId, namespace: ns, bucketName: bucketName)
            objects = try await objs
            pars = (await parList) ?? []
        } catch {
            errorMsg = error.localizedDescription
        }
    }

    private func copyPresigned(_ objectName: String) async {
        guard !session.isDemoMode else {
            session.toast.show("演示模式：已复制预签名 URL")
            return
        }
        let svc = StorageRegistryMailBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let url = try await svc.presignedURL(tenantId: tenantId, namespace: resolvedNS, bucketName: bucketName, objectName: objectName)
            UIPasteboard.general.string = url
            session.toast.show("已生成并复制 1 小时有效预签名链接")
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }
}

/// OCIR 容器仓库镜像列表弹窗（支持一键复制 `docker pull` 命令）
private struct RegistryRepoImagesSheet: View {
    let session: AppSession
    let palette: AppPalette
    let tenantId: Int64
    let endpoint: String
    let repo: StorageRegistryMailBackendService.RegistryRepoModel

    @Environment(\.dismiss) private var dismiss
    @State private var images: [StorageRegistryMailBackendService.RegistryImageModel] = []
    @State private var isLoading: Bool = true
    @State private var errorMsg: String? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if isLoading {
                        ProgressView(L("正在拉取仓库镜像版本…"))
                            .padding(.vertical, 24)
                    } else if let err = errorMsg {
                        OciCard(palette: palette, borderColor: palette.dangerBorder) {
                            Text(L(err))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.danger)
                        }
                    } else if images.isEmpty {
                        OciCard(palette: palette) {
                            Text(L("该仓库暂无镜像版本"))
                                .font(.system(size: 13))
                                .foregroundStyle(palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 18)
                        }
                    } else {
                        ForEach(images) { img in
                            let pullCmd = img.pullReference.isEmpty
                                ? "docker pull \(endpoint)/\(repo.namespace)/\(repo.displayName):\(img.version)"
                                : "docker pull \(img.pullReference)"
                            OciCard(palette: palette, padding: 12) {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(L("\(img.displayName):\(img.version)"))
                                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(palette.textPrimary)
                                        Spacer()
                                        Button(L("复制 pull")) {
                                            UIPasteboard.general.string = pullCmd
                                            session.toast.show("已复制 docker pull 命令")
                                        }
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(palette.accentSoft)
                                        .clipShape(Capsule())
                                        .buttonStyle(.plain)
                                    }
                                    if !img.digest.isEmpty {
                                        Text(L(img.digest))
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(palette.textTertiary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Text(L("创建时间：\(img.timeCreated)"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L(repo.displayName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("关闭")) { dismiss() }
                }
            }
            .task {
                await loadImages()
            }
            .refreshable {
                await loadImages(forceRefresh: true)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func loadImages(forceRefresh: Bool = false) async {
        guard !session.isDemoMode else { isLoading = false; return }
        isLoading = true
        errorMsg = nil
        defer { isLoading = false }
        let svc = StorageRegistryMailBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            images = try await svc.listRegistryImages(
                tenantId: tenantId,
                repositoryId: repo.id,
                repositoryName: repo.displayName,
                namespace: repo.namespace,
                refresh: forceRefresh
            )
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}
