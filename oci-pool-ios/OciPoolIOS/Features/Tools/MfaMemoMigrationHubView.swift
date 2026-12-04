import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins
import UniformTypeIdentifiers

/// 19 · MFA 备份、加密备忘录与全量数据迁移页（真实 RFC 6238 TOTP 动态口令 + CoreImage 二维码弹窗 + 加密迁移导入弹窗）
struct MfaMemoMigrationHubView: View {
    enum Tab: String, CaseIterable, Hashable {
        case mfa = "MFA 备份"
        case memo = "加密备忘录"
        case migration = "数据迁移"
    }

    let session: AppSession
    let palette: AppPalette

    @State private var tab: Tab = .mfa
    @State private var showAddMfaSheet: Bool = false
    @State private var showCreateMemoSheet: Bool = false
    @State private var selectedMemo: MemoItem? = nil
    @State private var qrMfaItem: MfaVaultItem? = nil
    @State private var showImportMigrationSheet: Bool = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let remaining = TotpGenerator.remainingSeconds(date: now)
            let progress = Double(remaining) / 30.0

            ScrollView {
                VStack(spacing: 14) {
                    OciSegmentedControl(
                        items: Tab.allCases,
                        selection: $tab,
                        title: { $0.rawValue },
                        palette: palette
                    )

                    switch tab {
                    case .mfa:
                        OciSectionHeader(title: "离线 MFA 令牌库（每 30 秒自动刷新）", systemImage: "iphone", trailingText: "\(remaining)s", palette: palette)
                        if session.isInitialLoading(.mfaMemo) && session.mfaVault.isEmpty {
                            OciSkeletonCardList(count: 2, lineCount: 2, palette: palette)
                        } else if session.mfaVault.isEmpty {
                            OciEmptyStateCard(
                                systemImage: "lock.shield",
                                title: "暂无保存的 MFA 令牌",
                                subtitle: "点击右上角「+ 密钥」可粘贴 otpauth:// 链接导入，支持离线 30 秒动态口令。",
                                actionTitle: "添加 MFA 密钥",
                                actionSystemImage: "plus",
                                palette: palette
                            ) {
                                showAddMfaSheet = true
                            }
                        } else {
                            ForEach(session.mfaVault) { item in
                                let rawCode = TotpGenerator.code(secretBase32: item.secretBase32, date: now)
                                let formatted = TotpGenerator.formattedSixDigits(rawCode)
                                OciCard(palette: palette, padding: 14) {
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(L(item.title))
                                                    .font(.system(size: 14.5, weight: .bold))
                                                    .foregroundStyle(palette.textPrimary)
                                                Text(L("发行方: \(item.issuer)"))
                                                    .font(.system(size: 11.5, design: .monospaced))
                                                    .foregroundStyle(palette.textSecondary)
                                            }
                                            Spacer()
                                            Button {
                                                qrMfaItem = item
                                            } label: {
                                                Image(systemName: "qrcode")
                                                    .font(.system(size: 14))
                                                    .foregroundStyle(palette.textPrimary)
                                                    .frame(width: 34, height: 34)
                                                    .background(palette.tile)
                                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel(L("查看二维码"))

                                            Button {
                                                UIPasteboard.general.string = rawCode
                                                session.toast.show("已复制动态口令：\(rawCode)")
                                            } label: {
                                                Image(systemName: "doc.on.doc")
                                                    .font(.system(size: 14))
                                                    .foregroundStyle(palette.accent)
                                                    .frame(width: 34, height: 34)
                                                    .background(palette.accentSoft)
                                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel(L("复制动态口令"))
                                        }

                                        HStack(alignment: .center) {
                                            Text(L(formatted))
                                                .font(.system(size: 28, weight: .bold, design: .monospaced))
                                                .tracking(2)
                                                .foregroundStyle(palette.accent)
                                            Spacer()
                                            OciProgressBar(
                                                ratio: progress,
                                                tint: remaining <= 5 ? palette.danger : palette.teal,
                                                track: palette.tile,
                                                height: 6
                                            )
                                            .frame(width: 82)
                                        }
                                    }
                                }
                            }
                        }

                        Text(L("支持直接粘贴 otpauth://totp/... 链接智能识别导入"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 2)

                    case .memo:
                        OciSectionHeader(title: "运维备忘录（\(session.memos.count) 篇加密笔记）", systemImage: "book", trailingText: "+ 新建", trailingAction: {
                            showCreateMemoSheet = true
                        }, palette: palette)
                        if session.isInitialLoading(.mfaMemo) && session.memos.isEmpty {
                            OciSkeletonCardList(count: 2, lineCount: 2, palette: palette)
                        } else if session.memos.isEmpty {
                            OciEmptyStateCard(
                                systemImage: "note.text",
                                title: "暂无运维备忘录",
                                subtitle: "点击下方按钮新建加密运维笔记，安全留存服务器信息与排查记录。",
                                actionTitle: "新建备忘录",
                                actionSystemImage: "plus",
                                palette: palette
                            ) {
                                showCreateMemoSheet = true
                            }
                        } else {
                            ForEach(session.memos) { memo in
                                Button {
                                    selectedMemo = memo
                                } label: {
                                    OciCard(palette: palette, padding: 14) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Label(L(memo.title), systemImage: memo.pinned ? "pin.fill" : "doc.text")
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundStyle(palette.textPrimary)
                                                    .lineLimit(1)
                                                Spacer()
                                                Text(L(memo.updatedAt))
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(palette.textTertiary)
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 11, weight: .semibold))
                                                    .foregroundStyle(palette.textTertiary)
                                            }
                                            if !memo.preview.isEmpty {
                                                Text(L(memo.preview))
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(palette.textSecondary)
                                                    .lineLimit(3)
                                                    .multilineTextAlignment(.leading)
                                            }
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }

                    case .migration:
                        OciSectionHeader(title: "全量数据迁移与冷备", systemImage: "arrow.left.arrow.right", palette: palette)
                        OciCard(palette: palette, padding: 14) {
                            VStack(alignment: .leading, spacing: 11) {
                                Text(L("一键打包租户密钥、抢机配置、代理池、通知渠道与 MFA 备份为 AES 加密归档，支持跨服务器无损迁移。"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)

                                HStack(spacing: 10) {
                                    Button {
                                        if session.isDemoMode {
                                            session.toast.show("已生成 AES 全量加密迁移归档 (/migration)")
                                        } else {
                                            Task {
                                                let svc = MfaMemoMigrationBackendService(baseURL: session.serverURL, client: session.apiClient)
                                                do {
                                                    let bytes = try await svc.exportEncryptedMigration()
                                                    session.toast.show("已导出加密迁移归档（\(bytes) 字节）")
                                                } catch {
                                                    session.toast.show(error.localizedDescription, isError: true)
                                                }
                                            }
                                        }
                                    } label: {
                                        Label(L("导出加密包"), systemImage: "arrow.down.to.line")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(palette.onAccent)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 40)
                                            .background(palette.accent)
                                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        showImportMigrationSheet = true
                                    } label: {
                                        Label(L("导入恢复"), systemImage: "arrow.up.to.line")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(palette.textPrimary)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 40)
                                            .background(palette.tile)
                                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.borderStrong, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L("MFA · 备忘录 · 迁移"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("+ 密钥")) {
                    showAddMfaSheet = true
                }
                .font(.system(size: 13, weight: .semibold))
            }
        }
        .sheet(isPresented: $showAddMfaSheet) {
            MfaAddKeySheet(session: session, palette: palette)
        }
        .sheet(isPresented: $showCreateMemoSheet) {
            MemoCreateSheet(session: session, palette: palette)
        }
        .sheet(item: $selectedMemo) { memo in
            MemoDetailSheet(memo: memo, session: session, palette: palette)
        }
        .sheet(item: $qrMfaItem) { item in
            MfaQrCodeSheet(item: item, session: session, palette: palette)
        }
        .sheet(isPresented: $showImportMigrationSheet) {
            MigrationImportSheet(session: session, palette: palette)
        }
        .task {
            await session.loadMfaMemoMigrationData()
        }
        .refreshable {
            await session.loadMfaMemoMigrationData()
        }
    }
}

/// MFA otpauth:// 真实二维码展示弹窗（CoreImage CIQRCodeGenerator 原生无损渲染）
private struct MfaQrCodeSheet: View {
    let item: MfaVaultItem
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss

    private var otpauthURI: String {
        let issuerEnc = item.issuer.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? item.issuer
        let labelEnc = "\(item.issuer):\(item.title)".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? item.title
        return "otpauth://totp/\(labelEnc)?secret=\(item.secretBase32)&issuer=\(issuerEnc)&digits=6&period=30"
    }

    private func generateQRImage(from text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let ctx = CIContext()
        guard let cg = ctx.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                OciCard(palette: palette, padding: 18) {
                    VStack(spacing: 12) {
                        Text(L(item.title))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Text(L("发行方：\(item.issuer)"))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)

                        if let uiImg = generateQRImage(from: otpauthURI) {
                            Image(uiImage: uiImg)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 210, height: 210)
                                .padding(12)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        Text(L("使用 1Password / Google Authenticator / Apple 密码扫码即可导入"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = item.secretBase32
                        session.toast.show("已复制 Base32 密钥")
                    } label: {
                        Label(L("复制 Base32 密钥"), systemImage: "key")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(palette.tile)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        UIPasteboard.general.string = otpauthURI
                        session.toast.show("已复制 otpauth:// 链接")
                    } label: {
                        Label(L("复制 otpauth 链接"), systemImage: "doc.on.doc")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.onAccent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(palette.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(16)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("MFA 迁移二维码"))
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

/// 全量数据迁移加密包导入恢复弹窗（支持系统文件选择器 + POST /migration/importEncrypted）
private struct MigrationImportSheet: View {
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var showFileImporter: Bool = false
    @State private var selectedFileName: String = ""
    @State private var selectedFileData: Data? = nil
    @State private var masterKey: String = ""
    @State private var isUploading: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    OciCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 11) {
                            Text(L("选择本地 .enc 加密归档"))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(palette.textPrimary)

                            Button {
                                showFileImporter = true
                            } label: {
                                HStack {
                                    Image(systemName: selectedFileData == nil ? "doc.badge.plus" : "checkmark.circle.fill")
                                        .foregroundStyle(selectedFileData == nil ? palette.accent : palette.onSuccessSoft)
                                    Text(L(selectedFileName.isEmpty ? "从“文件”选取迁移归档 (.enc)…" : "\(selectedFileName)（\(selectedFileData?.count ?? 0) 字节）"))
                                        .font(.system(size: 12.5, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(12)
                                .background(palette.recessed)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            Text(L("解密主密钥（可选，导出响应头 X-MASTER-KEY）"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                            SecureField(L("留空则使用服务端默认主密钥"), text: $masterKey)
                                .font(.system(size: 13, design: .monospaced))
                                .padding(11)
                                .background(palette.recessed)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
                        }
                    }

                    OciPrimaryButton(
                        title: isUploading ? "正在导入并解密恢复…" : "上传并恢复归档 (/migration/importEncrypted)",
                        systemImage: "arrow.up.to.line",
                        palette: palette
                    ) {
                        Task { await submitImport() }
                    }
                    .disabled(isUploading || (selectedFileData == nil && !session.isDemoMode))
                    .opacity((isUploading || (selectedFileData == nil && !session.isDemoMode)) ? 0.55 : 1.0)
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L("导入加密迁移归档"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("关闭")) { dismiss() }
                }
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.data, .item]) { result in
                switch result {
                case .success(let url):
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        selectedFileName = url.lastPathComponent
                        selectedFileData = data
                    } else {
                        session.toast.show("无法读取所选迁移文件", isError: true)
                    }
                case .failure(let err):
                    session.toast.show(err.localizedDescription, isError: true)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submitImport() async {
        if session.isDemoMode {
            session.toast.show("演示模式：已导入加密迁移归档并恢复配置")
            dismiss()
            return
        }
        guard let data = selectedFileData else { return }
        isUploading = true
        defer { isUploading = false }
        let svc = MfaMemoMigrationBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.importEncryptedMigration(
                fileName: selectedFileName.isEmpty ? "migration.enc" : selectedFileName,
                fileData: data,
                masterKey: masterKey
            )
            session.toast.show(msg)
            await session.refreshAll()
            dismiss()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }
}

/// 运维备忘录完整详情、编辑与删除弹窗（只读查看完整内容 + 编辑 PUT /api/memos/{id} + 删除 DELETE /api/memos/{id}）
private struct MemoDetailSheet: View {
    let memo: MemoItem
    let session: AppSession
    let palette: AppPalette

    @Environment(\.dismiss) private var dismiss
    @State private var isEditing: Bool = false
    @State private var titleDraft: String
    @State private var summaryDraft: String
    @State private var contentDraft: String
    @State private var isBusy: Bool = false
    @State private var showDeleteConfirm: Bool = false

    init(memo: MemoItem, session: AppSession, palette: AppPalette) {
        self.memo = memo
        self.session = session
        self.palette = palette
        _titleDraft = State(initialValue: memo.title)
        _summaryDraft = State(initialValue: memo.summary)
        _contentDraft = State(initialValue: memo.content.isEmpty ? memo.preview : memo.content)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if isEditing {
                        OciCard(palette: palette) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(L("标题"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                TextField(L("笔记标题"), text: $titleDraft)
                                    .textFieldStyle(.roundedBorder)

                                Text(L("摘要（可选）"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                TextField(L("简要摘要"), text: $summaryDraft)
                                    .textFieldStyle(.roundedBorder)

                                Text(L("完整正文"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(palette.textSecondary)
                                TextEditor(text: $contentDraft)
                                    .font(.system(size: 13))
                                    .frame(minHeight: 200)
                                    .padding(6)
                                    .background(palette.recessed)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }

                        OciPrimaryButton(title: isBusy ? "保存中…" : "保存修改", systemImage: "checkmark", isLoading: isBusy, palette: palette) {
                            Task { await saveEdit() }
                        }
                    } else {
                        OciCard(palette: palette, padding: 15) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(L(titleDraft))
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    if memo.pinned {
                                        StatusPill(text: "置顶", tone: .accent, palette: palette)
                                    }
                                }
                                if !memo.updatedAt.isEmpty {
                                    Text(L("更新于 \(memo.updatedAt)"))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(palette.textTertiary)
                                }
                                if !summaryDraft.isEmpty && summaryDraft != contentDraft {
                                    OciRecessedBox(palette: palette, padding: 10) {
                                        Text(L(summaryDraft))
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(palette.textSecondary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                Divider().overlay(palette.border)
                                Text(L(contentDraft.isEmpty ? "（无正文内容）" : contentDraft))
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineSpacing(4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                UIPasteboard.general.string = contentDraft
                                session.toast.show("已复制备忘录正文")
                            } label: {
                                Label(L("复制全文"), systemImage: "doc.on.doc")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                    .background(palette.tile)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            Button {
                                showDeleteConfirm = true
                            } label: {
                                Label(L("删除"), systemImage: "trash")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.danger)
                                    .frame(width: 96)
                                    .frame(height: 40)
                                    .background(palette.dangerSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L(isEditing ? "编辑备忘录" : "备忘录详情"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L(isEditing ? "取消编辑" : "关闭")) {
                        if isEditing { isEditing = false } else { dismiss() }
                    }
                }
                if !isEditing {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(L("编辑")) { isEditing = true }
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
            }
            .ociConfirmDialog(
                isPresented: $showDeleteConfirm,
                title: "确认删除这篇备忘录？",
                message: "删除后将无法恢复该篇备忘录内容。",
                detailMono: memo.title,
                confirmTitle: "删除备忘录",
                isDestructive: true,
                palette: palette
            ) {
                Task { await performDelete() }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func saveEdit() async {
        let cleanTitle = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            session.toast.show("请输入笔记标题", isError: true)
            return
        }
        isBusy = true
        defer { isBusy = false }
        if session.isDemoMode {
            if let idx = session.memos.firstIndex(where: { $0.id == memo.id }) {
                session.memos[idx].title = cleanTitle
                session.memos[idx].summary = summaryDraft
                session.memos[idx].content = contentDraft
                session.memos[idx].preview = summaryDraft.isEmpty ? contentDraft : summaryDraft
            }
            session.toast.show("演示模式：备忘录已更新")
            isEditing = false
            return
        }
        let svc = MfaMemoMigrationBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.updateMemo(id: memo.id, title: cleanTitle, summary: summaryDraft, content: contentDraft)
            session.toast.show(msg)
            await session.loadMfaMemoMigrationData()
            isEditing = false
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }

    private func performDelete() async {
        isBusy = true
        defer { isBusy = false }
        if session.isDemoMode {
            session.memos.removeAll { $0.id == memo.id }
            session.toast.show("演示模式：备忘录已删除")
            dismiss()
            return
        }
        let svc = MfaMemoMigrationBackendService(baseURL: session.serverURL, client: session.apiClient)
        do {
            let msg = try await svc.deleteMemo(id: memo.id)
            session.toast.show(msg)
            await session.loadMfaMemoMigrationData()
            dismiss()
        } catch {
            session.toast.show(error.localizedDescription, isError: true)
        }
    }
}
