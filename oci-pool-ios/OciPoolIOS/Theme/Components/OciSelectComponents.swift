import SwiftUI

/// 统一选择器选项模型（支持国旗/图标、主标题、等宽副标题/代码、右侧徽章）
struct OciSelectOption: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    var subtitle: String = ""
    var emoji: String? = nil
    var systemImage: String? = nil
    var badge: String? = nil
}

/// 统一表单下拉触发框（全宽自适应、绝不挤压截断，点击弹出主题化底部选择器 Sheet）
struct OciSelectField: View {
    let title: String
    let selectedValue: String
    let options: [OciSelectOption]
    let palette: AppPalette
    var placeholder: String = "请选择"
    var allowCustomInput: Bool = false
    var customPlaceholder: String = "输入自定义值"
    var backgroundColor: Color? = nil
    let onSelect: (String) -> Void

    @State private var isPresented: Bool = false

    private var selectedOption: OciSelectOption? {
        options.first(where: { $0.id == selectedValue })
    }

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 9) {
                if let emoji = selectedOption?.emoji {
                    Text(emoji)
                        .font(.system(size: 16))
                } else if let icon = selectedOption?.systemImage {
                    Image(systemName: icon)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    if let opt = selectedOption {
                        Text(L(opt.title))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        if !opt.subtitle.isEmpty {
                            Text(L(opt.subtitle))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                    } else if !selectedValue.isEmpty {
                        Text(L(selectedValue))
                            .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                    } else {
                        Text(L(placeholder))
                            .font(.system(size: 13.5))
                            .foregroundStyle(palette.textTertiary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(backgroundColor ?? palette.recessed)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(palette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isPresented) {
            OciSelectSheet(
                title: title,
                selectedValue: selectedValue,
                options: options,
                palette: palette,
                allowCustomInput: allowCustomInput,
                customPlaceholder: customPlaceholder,
                onSelect: { val in
                    isPresented = false
                    onSelect(val)
                }
            )
        }
    }
}

/// 紧凑胶囊下拉触发器（用于筛选条 / 工具栏，绝不发生文字裁切）
struct OciFilterSelectChip: View {
    let sheetTitle: String
    let label: String
    let selectedValue: String
    let options: [OciSelectOption]
    let palette: AppPalette
    var systemImage: String? = nil
    var isActive: Bool = false
    let onSelect: (String) -> Void

    @State private var isPresented: Bool = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 5) {
                if let icon = systemImage {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isActive ? palette.accent : palette.warning)
                }
                Text(L(label))
                    .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? palette.onAccentSoft : palette.textPrimary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(isActive ? palette.accent : palette.textSecondary)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 11)
            .frame(height: 32)
            .background(isActive ? palette.accentSoft : palette.card)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(isActive ? palette.accentBorder : palette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isPresented) {
            OciSelectSheet(
                title: sheetTitle,
                selectedValue: selectedValue,
                options: options,
                palette: palette,
                allowCustomInput: false,
                customPlaceholder: "",
                onSelect: { val in
                    isPresented = false
                    onSelect(val)
                }
            )
        }
    }
}

/// 主题化底部弹出选择器（原生 List + `.presentationContentInteraction(.scrolls)` 彻底消除上拉手势冲突）
struct OciSelectSheet: View {
    let title: String
    let selectedValue: String
    let options: [OciSelectOption]
    let palette: AppPalette
    var allowCustomInput: Bool = false
    var customPlaceholder: String = "输入自定义值"
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText: String = ""
    @State private var customText: String = ""
    @State private var selectedDetent: PresentationDetent

    init(
        title: String,
        selectedValue: String,
        options: [OciSelectOption],
        palette: AppPalette,
        allowCustomInput: Bool = false,
        customPlaceholder: String = "输入自定义值",
        onSelect: @escaping (String) -> Void
    ) {
        self.title = title
        self.selectedValue = selectedValue
        self.options = options
        self.palette = palette
        self.allowCustomInput = allowCustomInput
        self.customPlaceholder = customPlaceholder
        self.onSelect = onSelect
        _selectedDetent = State(initialValue: options.count > 6 ? .fraction(0.75) : .medium)
    }

    private var filteredOptions: [OciSelectOption] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return options }
        return options.filter {
            $0.title.lowercased().contains(q)
            || $0.subtitle.lowercased().contains(q)
            || $0.id.lowercased().contains(q)
        }
    }

    private var availableDetents: Set<PresentationDetent> {
        options.count > 6 ? [.fraction(0.75), .large] : [.medium, .large]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                // 选项超过 6 项自动启用实时搜索框 + 计数
                if options.count > 6 {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13.5))
                            .foregroundStyle(palette.textTertiary)
                        TextField(L("搜索名称或代码（共 \(options.count) 项）..."), text: $searchText)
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
                    .frame(height: 38)
                    .background(palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(palette.border, lineWidth: 1))
                    .padding(.horizontal, 16)
                }

                // 可选自定义输入栏（例如填写列表之外的 OCI 区域代码）
                if allowCustomInput {
                    HStack(spacing: 8) {
                        TextField(L(customPlaceholder), text: $customText)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 11)
                            .frame(height: 38)
                            .background(palette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(palette.border, lineWidth: 1))

                        Button(L("使用")) {
                            let val = customText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !val.isEmpty else { return }
                            onSelect(val)
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(customText.trimmingCharacters(in: .whitespaces).isEmpty ? palette.accent.opacity(0.4) : palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .disabled(customText.trimmingCharacters(in: .whitespaces).isEmpty)
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                }

                // NOTE: 使用原生 List 替代 ScrollView + VStack，配合 presentationContentInteraction(.scrolls)
                // 让 UIKit Sheet 控制器原生协调上拉滚动、防误触点击、键盘收起与大数据量复用
                if filteredOptions.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 24))
                            .foregroundStyle(palette.textTertiary)
                        Text(L("未找到匹配选项"))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        List {
                            ForEach(filteredOptions) { option in
                                let isSelected = (option.id == selectedValue)
                                Button {
                                    onSelect(option.id)
                                } label: {
                                    HStack(spacing: 11) {
                                        if let emoji = option.emoji {
                                            Text(emoji)
                                                .font(.system(size: 20))
                                                .frame(width: 28)
                                        } else if let icon = option.systemImage {
                                            Image(systemName: icon)
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(isSelected ? palette.accent : palette.textSecondary)
                                                .frame(width: 26)
                                        }

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(L(option.title))
                                                .font(.system(size: 14.5, weight: isSelected ? .bold : .medium))
                                                .foregroundStyle(isSelected ? palette.accent : palette.textPrimary)
                                                .lineLimit(1)
                                            if !option.subtitle.isEmpty {
                                                Text(L(option.subtitle))
                                                    .font(.system(size: 11.5, design: .monospaced))
                                                    .foregroundStyle(palette.textSecondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                        if let badge = option.badge, !badge.isEmpty {
                                            StatusPill(text: badge, tone: isSelected ? .accent : .neutral, palette: palette, mono: true)
                                        }

                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 18))
                                                .foregroundStyle(palette.accent)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(option.id)
                                .listRowBackground(isSelected ? palette.accentSoft.opacity(0.65) : palette.card)
                                .listRowSeparatorTint(palette.border.opacity(0.7))
                                .listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
                            }
                        }
                        .listStyle(.insetGrouped)
                        .scrollContentBackground(.hidden)
                        .scrollDismissesKeyboard(.interactively)
                        .contentMargins(.top, 4, for: .scrollContent)
                        .onAppear {
                            if !selectedValue.isEmpty, filteredOptions.contains(where: { $0.id == selectedValue }) {
                                DispatchQueue.main.async {
                                    proxy.scrollTo(selectedValue, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.top, 6)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) { dismiss() }
                }
            }
        }
        .presentationDetents(availableDetents, selection: $selectedDetent)
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }
}
