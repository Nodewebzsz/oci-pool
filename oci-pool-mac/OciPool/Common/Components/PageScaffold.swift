import SwiftUI

/// Standard page chrome — Web `main(padding:16)` + `PageHeader` 卡（bg-1 · border · radius 8 · padding 14px 20px）。
/// 内容区紧随其后；可选 footer（分页）通铺钉在页面最底部。
struct PageScaffold<Toolbar: View, Content: View, Footer: View>: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String? = nil
    /// 页头图标色（Web 各页不同：如 实例=cyan / 开机=orange / 邮箱=cyan / 存储=info / AI=violet），默认强调色
    var iconColor: Color? = nil
    /// 面包屑父级路径名称（如「租户管理」）
    var parentTitle: String? = nil
    /// 点击面包屑父级路径的回调
    var onParentClick: (() -> Void)? = nil
    @ViewBuilder var toolbar: () -> Toolbar
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    @EnvironmentObject private var appearance: AppearanceController
    @Environment(\.colorScheme) private var colorScheme
    private var dark: Bool { appearance.isDarkEffective || colorScheme == .dark }

    private var resolvedIconColor: Color { iconColor ?? AppTheme.sidebarActive }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                headerCard
                content()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 16)
            footer()
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background(AppTheme.pageBg(dark))
    }

    /// Web PageHeader（ui.jsx）：bg-1 卡 · border · radius 8 · padding 14px 20px · 图标 32(18% 底) · 标题 17/600
    private var headerCard: some View {
        Group {
            if #available(macOS 13.0, *) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        headerTitle.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 16)
                        toolbar().fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        headerTitle
                        toolbar().frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    headerTitle
                    ScrollView(.horizontal, showsIndicators: true) { toolbar() }
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(AppTheme.sidebarBg(dark))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(AppTheme.border(dark), lineWidth: 1)
        )
        .cornerRadius(8)
        .padding(.bottom, 14)
    }

    private var headerTitle: some View {
            HStack(spacing: 12) {
                if let systemImage = systemImage {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(resolvedIconColor.opacity(0.18))
                            .frame(width: 32, height: 32)
                        Image(systemName: systemImage)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(resolvedIconColor)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    // 支持面包屑导航结构：父级与当前标题同字体同字号，通过颜色与字重区分主次层级
                    if let parent = parentTitle, let onBack = onParentClick {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Button(action: onBack) {
                                Text(L(parent))
                                    .font(AppTypography.breadcrumbParent)
                                    .foregroundColor(AppTheme.textSecondary(dark))
                                    .tracking(AppTheme.isClaude ? -0.2 : 0)
                            }
                            .buttonStyle(PlainButtonStyle())
                            .onHover { inside in
                                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                            }
                            Text("/")
                                .font(AppTypography.breadcrumbSeparator)
                                .foregroundColor(AppTheme.textTertiary(dark).opacity(0.65))
                            Text(L(title))
                                .font(AppTypography.breadcrumbTitle)
                                .foregroundColor(AppTheme.navIcon(dark))
                                .tracking(-0.2)
                        }
                    } else {
                        Text(L(title))
                            .font(AppTypography.pageTitle)
                            .foregroundColor(AppTheme.navIcon(dark))
                            .tracking(-0.2)
                    }
                    if let subtitle = subtitle {
                        Text(L(subtitle))
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.textTertiary(dark))
                            .lineLimit(1)
                    }
                }
                .lineLimit(1)
            }
    }
}

extension PageScaffold where Toolbar == EmptyView, Footer == EmptyView {
    init(title: String, subtitle: String? = nil, systemImage: String? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(
            title: title,
            subtitle: subtitle,
            systemImage: systemImage,
            toolbar: { EmptyView() },
            content: content,
            footer: { EmptyView() }
        )
    }
}

extension PageScaffold where Footer == EmptyView {
    init(title: String, subtitle: String? = nil, systemImage: String? = nil, iconColor: Color? = nil,
         parentTitle: String? = nil, onParentClick: (() -> Void)? = nil,
         @ViewBuilder toolbar: @escaping () -> Toolbar,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(
            title: title,
            subtitle: subtitle,
            systemImage: systemImage,
            iconColor: iconColor,
            parentTitle: parentTitle,
            onParentClick: onParentClick,
            toolbar: toolbar,
            content: content,
            footer: { EmptyView() }
        )
    }
}

/// 统一错误横幅：重试 / 额外操作 / 关闭（xmark）。
/// 规则：错误必须允许用户主动关闭，避免上一次的报错滞留在页面上（见 tools/ui-loading-state-lint.test.mjs）。
struct AppErrorBanner: View {
    struct Action {
        let title: String
        let run: () -> Void
    }

    let text: String
    var extraActions: [Action] = []
    var onRetry: (() -> Void)?
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(L(text))
                .font(.system(size: 12))
                .lineLimit(2)
            Spacer()
            ForEach(extraActions.indices, id: \.self) { idx in
                Button(L(extraActions[idx].title)) { extraActions[idx].run() }
                    .buttonStyle(PlainButtonStyle())
                    .font(.system(size: 12, weight: .semibold))
            }
            if let onRetry = onRetry {
                Button(L("重试")) { onRetry() }
                    .buttonStyle(PlainButtonStyle())
                    .font(.system(size: 12, weight: .semibold))
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppTheme.danger.opacity(0.8))
                    .padding(4)
            }
            .buttonStyle(PlainButtonStyle())
            .help(L("关闭提示"))
        }
        .foregroundColor(AppTheme.danger)
        .padding(12)
        .background(AppTheme.danger.opacity(0.1))
        .cornerRadius(8)
    }
}
