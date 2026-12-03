import SwiftUI

/// 统一底部操作菜单项（替代原生大号字号 Menu 浮窗，严格对齐页面 13.5pt 排版层级）
struct OciActionSheetItem: Identifiable {
    let id: String
    let title: String
    var subtitle: String? = nil
    let systemImage: String
    var isDestructive: Bool = false
    let action: () -> Void

    init(
        id: String? = nil,
        title: String,
        subtitle: String? = nil,
        systemImage: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.id = id ?? title
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.isDestructive = isDestructive
        self.action = action
    }
}

/// 统一设计系统底部操作菜单（Claude 浅色 / Classic 深色自适应，字号与主页面完全协调）
struct OciActionSheetView: View {
    let title: String
    var subtitle: String? = nil
    let items: [OciActionSheetItem]
    let palette: AppPalette
    let onDismiss: () -> Void

    private var normalItems: [OciActionSheetItem] { items.filter { !$0.isDestructive } }
    private var destructiveItems: [OciActionSheetItem] { items.filter(\.isDestructive) }

    /// 根据条目数量动态计算紧凑高度，避免空旷或滚动截断
    static func preferredHeight(for items: [OciActionSheetItem], hasSubtitle: Bool) -> CGFloat {
        let normal = items.filter { !$0.isDestructive }
        let destructive = items.filter(\.isDestructive)
        let headerH: CGFloat = hasSubtitle ? 62 : 48
        let normalH: CGFloat = normal.isEmpty ? 0 : CGFloat(normal.count) * 48 + 8
        let destructiveH: CGFloat = destructive.isEmpty ? 0 : CGFloat(destructive.count) * 48 + 18
        let bottomPad: CGFloat = 28
        return min(560, max(200, headerH + normalH + destructiveH + bottomPad))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 顶部紧凑标题栏
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L(title))
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(L(subtitle))
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(palette.tile)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("关闭菜单"))
            }

            // 常规操作分组卡
            if !normalItems.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(normalItems.enumerated()), id: \.element.id) { idx, item in
                        actionRow(item)
                        if idx < normalItems.count - 1 {
                            Divider()
                                .overlay(palette.border.opacity(0.65))
                                .padding(.leading, 48)
                        }
                    }
                }
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.border, lineWidth: 1))
            }

            // 危险操作独立分组卡
            if !destructiveItems.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(destructiveItems.enumerated()), id: \.element.id) { idx, item in
                        actionRow(item)
                        if idx < destructiveItems.count - 1 {
                            Divider()
                                .overlay(palette.dangerBorder.opacity(0.5))
                                .padding(.leading, 48)
                        }
                    }
                }
                .background(palette.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(palette.dangerBorder, lineWidth: 1))
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(palette.canvas.ignoresSafeArea())
    }

    private func actionRow(_ item: OciActionSheetItem) -> some View {
        Button {
            onDismiss()
            // 延迟一帧执行动作，避免连续弹出二级 Sheet 时被 SwiftUI 吞掉
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                item.action()
            }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(item.isDestructive ? palette.danger : palette.accent)
                    .frame(width: 28, height: 28)
                    .background(item.isDestructive ? palette.dangerSoft : palette.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(L(item.title))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(item.isDestructive ? palette.danger : palette.textPrimary)
                        .lineLimit(1)
                    if let sub = item.subtitle, !sub.isEmpty {
                        Text(L(sub))
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(item.isDestructive ? palette.danger.opacity(0.6) : palette.textTertiary)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 统一底部确认框（替代原生飘移且字号过大的 confirmationDialog，固定底部滑出、字号与页面协调一致）
struct OciConfirmDialogView: View {
    let title: String
    let message: String
    var detailMono: String? = nil
    let confirmTitle: String
    var cancelTitle: String = "取消"
    var isDestructive: Bool = true
    let palette: AppPalette
    let onConfirm: () -> Void
    let onCancel: () -> Void

    static func preferredHeight(message: String, hasDetailMono: Bool) -> CGFloat {
        let extraLines = CGFloat(max(0, (message.count - 36) / 24)) * 18
        let monoH: CGFloat = hasDetailMono ? 44 : 0
        return min(340, max(206, 198 + extraLines + monoH))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: isDestructive ? "exclamationmark.triangle.fill" : "questionmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isDestructive ? palette.danger : palette.accent)
                    .frame(width: 34, height: 34)
                    .background(isDestructive ? palette.dangerSoft : palette.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(L(title))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !message.isEmpty {
                        Text(L(message))
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textSecondary)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }

            if let mono = detailMono, !mono.isEmpty {
                Text(L(mono))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.recessed)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))
            }

            HStack(spacing: 10) {
                Button {
                    onCancel()
                } label: {
                    Text(L(cancelTitle))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    onConfirm()
                } label: {
                    Text(L(confirmTitle))
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(isDestructive ? .white : palette.onAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(isDestructive ? palette.danger : palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(palette.canvas.ignoresSafeArea())
    }
}

/// 统一底部单字段输入弹窗（替代原生大号 .alert TextField，视觉与字体大小完全统一）
struct OciTextInputSheetView: View {
    let title: String
    let message: String
    let placeholder: String
    let confirmTitle: String
    @Binding var text: String
    let palette: AppPalette
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L(title))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.textPrimary)
                if !message.isEmpty {
                    Text(L(message))
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                }
            }

            TextField(L(placeholder), text: $text)
                .font(.system(size: 13.5, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(palette.recessed)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.border, lineWidth: 1))

            HStack(spacing: 10) {
                Button {
                    onCancel()
                } label: {
                    Text(L("取消"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(palette.tile)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)

                let disabled = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button {
                    onConfirm()
                } label: {
                    Text(L(confirmTitle))
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(disabled ? palette.accent.opacity(0.4) : palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .disabled(disabled)
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(palette.canvas.ignoresSafeArea())
    }
}

// MARK: - 统一 View 扩展（一键挂载，严格固定底部位置与字号）

extension View {
    func ociActionSheet(
        isPresented: Binding<Bool>,
        title: String,
        subtitle: String? = nil,
        items: [OciActionSheetItem],
        palette: AppPalette
    ) -> some View {
        let height = OciActionSheetView.preferredHeight(for: items, hasSubtitle: subtitle?.isEmpty == false)
        return sheet(isPresented: isPresented) {
            OciActionSheetView(
                title: title,
                subtitle: subtitle,
                items: items,
                palette: palette,
                onDismiss: { isPresented.wrappedValue = false }
            )
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(22)
        }
    }

    func ociConfirmDialog(
        isPresented: Binding<Bool>,
        title: String,
        message: String,
        detailMono: String? = nil,
        confirmTitle: String,
        cancelTitle: String = "取消",
        isDestructive: Bool = true,
        palette: AppPalette,
        onConfirm: @escaping () -> Void
    ) -> some View {
        let height = OciConfirmDialogView.preferredHeight(message: message, hasDetailMono: detailMono?.isEmpty == false)
        return sheet(isPresented: isPresented) {
            OciConfirmDialogView(
                title: title,
                message: message,
                detailMono: detailMono,
                confirmTitle: confirmTitle,
                cancelTitle: cancelTitle,
                isDestructive: isDestructive,
                palette: palette,
                onConfirm: {
                    isPresented.wrappedValue = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                        onConfirm()
                    }
                },
                onCancel: {
                    isPresented.wrappedValue = false
                }
            )
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(22)
        }
    }
}
