import SwiftUI
import AppKit

/// Macsoft X 设计系统 Token 唯一出口
///
/// 视觉方向「Quiet Glass」：贴合 macOS Sequoia / Tahoe 原生质感——
/// 半透明侧栏 + 浅灰画布 + 白色内嵌分组卡片（System Settings 同款层级），
/// 颜色只用来表达状态与来源，不做装饰性渐变；唯一强调色是系统 accentColor。
public enum DesignSystem {

    /// 深浅模式自适应颜色构造（避免在视图里散落 colorScheme 三元判断）
    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }

    // MARK: - 颜色语义
    public enum Colors {
        /// 主操作（唯一强调色，跟随系统强调色）
        public static let accent = Color.accentColor
        /// 错误（系统红）
        public static let error = Color.red
        /// 警示（系统橙）
        public static let warning = Color.orange
        /// 成功（系统绿）
        public static let success = Color.green
        /// 中性交接态（交给应用自更新 / 已打开下载页）：刻意不用绿色，避免被读成「已更新」
        public static let handoff = DesignSystem.dynamic(
            light: DesignSystem.rgb(88, 86, 214),
            dark: DesignSystem.rgb(150, 148, 255)
        )
        /// 系统组件徽章（深浅模式自适应蓝灰，确保 WCAG AA 对比度）
        public static let systemBadge = DesignSystem.dynamic(
            light: NSColor(srgbRed: 0.24, green: 0.46, blue: 0.68, alpha: 1.0),
            dark: NSColor(srgbRed: 0.52, green: 0.76, blue: 0.96, alpha: 1.0)
        )

        /// 文本层级
        public static let textPrimary = Color.primary
        public static let textSecondary = Color.secondary
        public static let textTertiary = Color.primary.opacity(0.42)

        /// 兼容旧调用：卡片浅底 / 徽章浅底 / 操作栏底色
        public static let cardBackground = Color.primary.opacity(0.04)
        public static let subtleFill = Color.primary.opacity(0.06)
        public static let barBackground = Color(nsColor: .controlBackgroundColor).opacity(0.55)

        /// 行 hover / 选中 / 发丝线
        public static let rowHoverBackground = Color.primary.opacity(0.045)
        public static let rowSelectedBackground = Color.accentColor.opacity(0.12)
        public static let hairline = Color.primary.opacity(0.08)

        // MARK: 表面层级（画布 < 卡片 < 浮层）
        /// 主内容画布：比卡片略深一档，让白卡片自然浮起
        public static let canvas = DesignSystem.dynamic(
            light: DesignSystem.rgb(244, 245, 247),
            dark: DesignSystem.rgb(27, 28, 31)
        )
        /// 内嵌分组卡片
        public static let card = DesignSystem.dynamic(
            light: DesignSystem.rgb(255, 255, 255),
            dark: DesignSystem.rgb(38, 39, 43)
        )
        /// 卡片描边（深色下用白色微光描边替代阴影）
        public static let cardStroke = DesignSystem.dynamic(
            light: NSColor(white: 0, alpha: 0.075),
            dark: NSColor(white: 1, alpha: 0.09)
        )
        /// 侧栏着色层（叠在系统 sidebar 材质之上；材质不可用时它本身就是完整底色）
        public static let sidebarTint = DesignSystem.dynamic(
            light: DesignSystem.rgb(234, 236, 241, 0.78),
            dark: DesignSystem.rgb(32, 33, 37, 0.80)
        )
        /// 检查器面板底色
        public static let inspector = DesignSystem.dynamic(
            light: DesignSystem.rgb(250, 250, 252),
            dark: DesignSystem.rgb(33, 34, 38)
        )
        /// 输入框底色
        public static let field = DesignSystem.dynamic(
            light: NSColor(white: 0, alpha: 0.05),
            dark: NSColor(white: 1, alpha: 0.07)
        )
        /// 卡片投影（仅浅色模式可见）
        public static let cardShadow = DesignSystem.dynamic(
            light: NSColor(white: 0, alpha: 0.07),
            dark: NSColor(white: 0, alpha: 0.22)
        )
    }

    // MARK: - 圆角 Tokens
    public enum CornerRadius {
        /// 大卡片：14pt（与 System Settings 分组卡一致）
        public static let card: CGFloat = 14
        /// 图标砖 / 行 hover：8pt
        public static let tile: CGFloat = 8
        /// 控件（按钮、输入框）：7pt
        public static let control: CGFloat = 7
        /// 胶囊
        public static let capsule: CGFloat = 999
    }

    // MARK: - 间距与尺寸 Tokens
    public enum Spacing {
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
        public static let xl: CGFloat = 24

        /// 内容画布水平边距：24pt（卡片两侧留白，层次感来自留白而非分割线）
        public static let contentHorizontal: CGFloat = 24
        /// 可滚动内容底部留白：避免下一组标题被底部状态栏半遮挡
        public static let scrollBottomInset: CGFloat = 56
        /// 兼容旧调用
        public static let listOuterPadding: CGFloat = 8

        public static let rowHeight: CGFloat = 60
        public static let iconSize: CGFloat = 36
        public static let rowSpacing: CGFloat = 2
        public static let dotSize: CGFloat = 6
        public static let minTouchTarget: CGFloat = 28

        /// 侧栏宽度 / 检查器宽度
        public static let sidebarWidth: CGFloat = 228
        public static let inspectorWidth: CGFloat = 318
    }

    // MARK: - 列表行布局度量
    public enum RowMetrics {
        public static let rowHeight: CGFloat = 60
        public static let iconSize: CGFloat = 36
        public static let leadingPadding: CGFloat = 14
        /// 卡片内行水平内边距
        public static let horizontalPadding: CGFloat = 14
        public static let badgeFont = Font.system(size: 10, weight: .semibold)
        public static let badgeHorizontalPadding: CGFloat = 6
        public static let badgeVerticalPadding: CGFloat = 2
        public static let badgeCornerRadius: CGFloat = 5
        public static let badgeFontAlternative = Font.system(size: 10, weight: .medium, design: .rounded)
    }

    // MARK: - 字体标尺
    public enum Typography {
        /// 大数字（概览卡主数字）
        public static let metricLarge = Font.system(size: 34, weight: .bold, design: .rounded)
        public static let metricHero = Font.system(size: 44, weight: .bold, design: .rounded)
        public static let metricMedium = Font.system(size: 22, weight: .semibold, design: .rounded)

        /// 页面标题
        public static let pageTitle = Font.system(size: 22, weight: .bold)
        public static let largeTitle = Font.system(size: 26, weight: .bold)

        /// 区块头
        public static let sectionHeader = Font.system(size: 13, weight: .semibold)
        public static let headline = Font.system(size: 13, weight: .semibold)
        /// 卡片分组小标题（全大写式小号字，System Settings 风格）
        public static let groupLabel = Font.system(size: 11, weight: .semibold)

        /// 正文
        public static let body = Font.system(size: 13, weight: .regular)
        public static let bodyMedium = Font.system(size: 13, weight: .medium)
        public static let bodyBold = Font.system(size: 13, weight: .semibold)
        public static let subheadline = Font.system(size: 13, weight: .regular)

        /// 元信息
        public static let meta = Font.system(size: 11, weight: .regular)
        public static let caption = Font.system(size: 11, weight: .regular)
        public static let caption2 = Font.system(size: 11, weight: .regular)
        public static let footnote = Font.system(size: 11, weight: .regular)

        /// 徽章与版本
        public static let badge = Font.system(size: 11, weight: .medium, design: .rounded)
        public static let version = Font.system(size: 11, weight: .regular, design: .monospaced)
        public static let versionMedium = Font.system(size: 11, weight: .semibold, design: .monospaced)
        public static let number = Font.system(size: 11, weight: .medium, design: .rounded)
    }
}

// MARK: - 表面修饰器

extension View {
    /// 内嵌分组卡片表面（白卡 + 发丝描边 + 极轻投影）
    func dsCard(cornerRadius: CGFloat = DesignSystem.CornerRadius.card) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(DesignSystem.Colors.card)
                    .shadow(color: DesignSystem.Colors.cardShadow, radius: 2, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(DesignSystem.Colors.cardStroke, lineWidth: 0.5)
            )
    }

    /// 语义色调卡片（告警 / 成功 / 交接说明等横幅）
    func dsTintedCard(_ tint: Color, cornerRadius: CGFloat = DesignSystem.CornerRadius.card) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(tint.opacity(0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(tint.opacity(0.22), lineWidth: 0.5)
            )
    }
}

// MARK: - 共享基础视觉原语

/// 统一细分割线
public struct DSHairline: View {
    let leadingInset: CGFloat

    public init(leadingInset: CGFloat = 0) {
        self.leadingInset = leadingInset
    }

    public var body: some View {
        Rectangle()
            .fill(DesignSystem.Colors.hairline)
            .frame(height: 0.5)
            .padding(.leading, leadingInset)
    }
}

/// 统一语义徽章（同语义同色同形）
public struct DSBadge: View {
    let text: String
    let foreground: Color
    let background: Color
    let systemImage: String?
    let dotColor: Color?

    public init(_ text: String, color: Color, systemImage: String? = nil) {
        self.text = text
        self.foreground = color
        self.background = color.opacity(0.13)
        self.systemImage = systemImage
        self.dotColor = nil
    }

    public init(neutral text: String, systemImage: String? = nil, dotColor: Color? = nil) {
        self.text = text
        self.foreground = DesignSystem.Colors.textSecondary
        self.background = DesignSystem.Colors.subtleFill
        self.systemImage = systemImage
        self.dotColor = dotColor
    }

    public var body: some View {
        HStack(spacing: 4) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 5, height: 5)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 9, weight: .semibold))
            }
            Text(text)
                .font(DesignSystem.RowMetrics.badgeFont)
                .lineLimit(1)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, DesignSystem.RowMetrics.badgeHorizontalPadding)
        .padding(.vertical, DesignSystem.RowMetrics.badgeVerticalPadding)
        .background(background, in: RoundedRectangle(cornerRadius: DesignSystem.RowMetrics.badgeCornerRadius, style: .continuous))
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// 统一版本号过渡展示（等宽、禁止折行；新版本用强调色突出）
public struct DSVersionTransition: View {
    let current: String
    let latest: String?
    let font: Font
    let latestFont: Font
    let compressIfNeeded: Bool

    public init(
        current: String,
        latest: String?,
        font: Font = DesignSystem.Typography.version,
        latestFont: Font = DesignSystem.Typography.versionMedium,
        compressIfNeeded: Bool = false
    ) {
        self.current = current
        self.latest = latest
        self.font = font
        self.latestFont = latestFont
        self.compressIfNeeded = compressIfNeeded
    }

    public var body: some View {
        let row = HStack(spacing: 4) {
            Text(current)
                .font(font)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .minimumScaleFactor(compressIfNeeded ? 0.8 : 1.0)

            if let latest {
                Image(systemName: "arrow.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(DesignSystem.Colors.textTertiary)

                Text(latest)
                    .font(latestFont)
                    .foregroundStyle(DesignSystem.Colors.accent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(compressIfNeeded ? 0.8 : 1.0)
            }
        }
        if compressIfNeeded {
            ViewThatFits(in: .horizontal) {
                row.fixedSize(horizontal: true, vertical: false)
                row
            }
        } else {
            row.fixedSize(horizontal: true, vertical: false)
        }
    }
}

/// 语义化版本跨度：只在两端都能解析为数字段时才给出结论（界面不猜测）
enum VersionBump {
    case major, minor, patch

    var label: String {
        switch self {
        case .major: return L10n.tr("bump.major")
        case .minor: return L10n.tr("bump.minor")
        case .patch: return L10n.tr("bump.patch")
        }
    }

    var color: Color {
        switch self {
        case .major: return DesignSystem.Colors.warning
        case .minor: return DesignSystem.Colors.accent
        case .patch: return DesignSystem.Colors.textSecondary
        }
    }

    static func between(_ current: String, _ latest: String?) -> VersionBump? {
        guard let latest else { return nil }
        func parts(_ v: String) -> [Int]? {
            let trimmed = v.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            let core = trimmed.split(whereSeparator: { $0 == "-" || $0 == "+" || $0 == "_" || $0 == "," }).first.map(String.init) ?? trimmed
            let nums = core.split(separator: ".").map { Int($0) }
            guard !nums.isEmpty, nums.allSatisfy({ $0 != nil }) else { return nil }
            return nums.compactMap { $0 }
        }
        guard let a = parts(current), let b = parts(latest) else { return nil }
        let get: ([Int], Int) -> Int = { $1 < $0.count ? $0[$1] : 0 }
        if get(b, 0) > get(a, 0) { return .major }
        if get(b, 0) < get(a, 0) { return nil }
        if get(b, 1) > get(a, 1) { return .minor }
        if get(b, 1) < get(a, 1) { return nil }
        for idx in 2..<max(a.count, b.count, 3) where get(b, idx) != get(a, idx) {
            return get(b, idx) > get(a, idx) ? .patch : nil
        }
        return nil
    }
}

/// 卡片分组标题（小号半粗 + 计数）
struct DSGroupHeader<Trailing: View>: View {
    let title: String
    let count: Int?
    let systemImage: String?
    let tint: Color
    let trailing: Trailing

    init(_ title: String, count: Int? = nil, systemImage: String? = nil, tint: Color = DesignSystem.Colors.textSecondary, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.count = count
        self.systemImage = systemImage
        self.tint = tint
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(DesignSystem.Typography.groupLabel)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
            if let count {
                Text("\(count)")
                    .font(DesignSystem.Typography.number)
                    .monospacedDigit()
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
    }
}

extension DSGroupHeader where Trailing == EmptyView {
    init(_ title: String, count: Int? = nil, systemImage: String? = nil, tint: Color = DesignSystem.Colors.textSecondary) {
        self.init(title, count: count, systemImage: systemImage, tint: tint) { EmptyView() }
    }
}

/// 来源分布条：把待更新/清单数量按生态拆成一条分段胶囊，一眼看出「更新都来自哪里」
struct DSSourceDistributionBar: View {
    let segments: [(sourceId: String, count: Int)]
    var height: CGFloat = 6

    var body: some View {
        let total = max(1, segments.reduce(0) { $0 + $1.count })
        GeometryReader { proxy in
            let spacing: CGFloat = 2
            let usable = max(0, proxy.size.width - spacing * CGFloat(max(0, segments.count - 1)))
            HStack(spacing: spacing) {
                ForEach(segments, id: \.sourceId) { seg in
                    Capsule(style: .continuous)
                        .fill(EcosystemTheme.color(for: seg.sourceId))
                        .frame(width: max(height, usable * CGFloat(seg.count) / CGFloat(total)))
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule(style: .continuous))
    }
}

/// 来源图例（色点 + 名称 + 数量）
struct DSSourceLegendItem: View {
    let sourceId: String
    let name: String
    let count: Int

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(EcosystemTheme.color(for: sourceId))
                .frame(width: 7, height: 7)
            Text(name)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
            Text("\(count)")
                .font(DesignSystem.Typography.number)
                .monospacedDigit()
                .foregroundStyle(DesignSystem.Colors.textPrimary)
        }
        .fixedSize()
    }
}

/// 统一搜索框
struct DSSearchField: View {
    let placeholder: String
    @Binding var text: String
    var width: CGFloat = 220
    var focus: FocusState<Bool>.Binding?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DesignSystem.Colors.textTertiary)

            field
                .textFieldStyle(.plain)
                .font(DesignSystem.Typography.body)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.tr("common.clear_search"))
            }
        }
        .padding(.horizontal, 9)
        .frame(minWidth: 110, idealWidth: width, maxWidth: width, minHeight: 28, maxHeight: 28)
        .background(DesignSystem.Colors.field, in: RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.control, style: .continuous)
                .strokeBorder(DesignSystem.Colors.cardStroke, lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private var field: some View {
        if let focus {
            TextField(placeholder, text: $text).focused(focus)
        } else {
            TextField(placeholder, text: $text)
        }
    }
}

/// 胶囊式分段标签（替代系统 segmented 灰条，选中态白色浮起）
struct DSPillTabs<Value: Hashable>: View {
    let options: [(value: Value, title: String, count: Int?)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    HStack(spacing: 5) {
                        Text(option.title)
                            .font(DesignSystem.Typography.bodyMedium)
                        if let count = option.count {
                            Text("\(count)")
                                .font(DesignSystem.Typography.number)
                                .monospacedDigit()
                                .foregroundStyle(isOn ? DesignSystem.Colors.accent : DesignSystem.Colors.textTertiary)
                        }
                    }
                    .foregroundStyle(isOn ? DesignSystem.Colors.textPrimary : DesignSystem.Colors.textSecondary)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background {
                        if isOn {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(DesignSystem.Colors.card)
                                .shadow(color: Color.black.opacity(0.08), radius: 1.5, y: 0.5)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(DesignSystem.Colors.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .fixedSize()
    }
}

/// 可选中筛选胶囊（来源 / 手动安装）
struct DSFilterChip: View {
    let title: String
    var count: Int? = nil
    var dotColor: Color? = nil
    var systemImage: String? = nil
    let isOn: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let dotColor {
                    Circle().fill(dotColor).frame(width: 6, height: 6)
                } else if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 10, weight: .semibold))
                }
                Text(title)
                    .font(DesignSystem.Typography.meta.weight(.medium))
                if let count {
                    Text("\(count)")
                        .font(DesignSystem.Typography.number)
                        .monospacedDigit()
                        .foregroundStyle(isOn ? Color.accentColor : DesignSystem.Colors.textTertiary)
                }
            }
            .foregroundStyle(isOn ? DesignSystem.Colors.textPrimary : DesignSystem.Colors.textSecondary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(
                Capsule(style: .continuous)
                    .fill(isOn ? Color.accentColor.opacity(0.14) : (isHovered ? DesignSystem.Colors.rowHoverBackground : DesignSystem.Colors.card))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(isOn ? Color.accentColor.opacity(0.45) : DesignSystem.Colors.cardStroke, lineWidth: isOn ? 1 : 0.5)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// 主操作胶囊按钮样式（行内「更新」等）：实心强调色，常驻可见，不再靠悬停盲找
struct DSCapsuleButtonStyle: ButtonStyle {
    enum Kind { case prominent, secondary, destructive }
    var kind: Kind = .prominent
    var compact: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        CapsuleBody(configuration: configuration, kind: kind, compact: compact)
    }

    private struct CapsuleBody: View {
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        let compact: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(compact ? DesignSystem.Typography.meta.weight(.semibold) : DesignSystem.Typography.bodyBold)
                .lineLimit(1)
                .foregroundStyle(foreground)
                .padding(.horizontal, compact ? 12 : 16)
                .frame(minHeight: compact ? 24 : 32)
                .background(Capsule(style: .continuous).fill(fill))
                .overlay(Capsule(style: .continuous).strokeBorder(stroke, lineWidth: kind == .destructive ? 0.75 : 0.5))
                .opacity(opacity)
                .contentShape(Capsule())
                .fixedSize()
        }

        /// 危险操作禁用时改为中性灰底，而不是把红色调淡成难以辨认的粉色
        private var opacity: Double {
            if !isEnabled { return kind == .destructive ? 1 : 0.45 }
            return configuration.isPressed ? 0.78 : 1
        }

        private var foreground: Color {
            switch kind {
            case .prominent: return .white
            case .secondary: return DesignSystem.Colors.textPrimary
            case .destructive: return isEnabled ? DSCapsuleButtonStyle.destructiveText : DesignSystem.Colors.textTertiary
            }
        }

        private var fill: Color {
            switch kind {
            case .prominent: return Color.accentColor
            case .secondary: return DesignSystem.Colors.field
            case .destructive: return isEnabled ? DSCapsuleButtonStyle.destructiveFill : DesignSystem.Colors.field
            }
        }

        private var stroke: Color {
            switch kind {
            case .prominent: return Color.white.opacity(0.18)
            case .secondary: return DesignSystem.Colors.cardStroke
            case .destructive: return isEnabled ? DSCapsuleButtonStyle.destructiveStroke : DesignSystem.Colors.cardStroke
            }
        }
    }

    /// 危险按钮配色：浅色用更深的砖红保证白底对比度，深色用提亮的珊瑚红
    static let destructiveText = DesignSystem.dynamic(
        light: DesignSystem.rgb(196, 30, 22),
        dark: DesignSystem.rgb(255, 128, 118)
    )
    static let destructiveFill = DesignSystem.dynamic(
        light: DesignSystem.rgb(230, 40, 30, 0.10),
        dark: DesignSystem.rgb(255, 90, 80, 0.20)
    )
    static let destructiveStroke = DesignSystem.dynamic(
        light: DesignSystem.rgb(210, 35, 25, 0.38),
        dark: DesignSystem.rgb(255, 110, 100, 0.45)
    )
}

/// 统一空态 / 错误态
public struct DSEmptyStateView<Action: View>: View {
    public enum Style {
        case neutral(systemImage: String)
        case success(systemImage: String)
        case warning(systemImage: String)
        case error(systemImage: String)
    }

    let style: Style
    let title: String
    let subtitle: String?
    let action: Action

    public init(
        style: Style,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder action: () -> Action
    ) {
        self.style = style
        self.title = title
        self.subtitle = subtitle
        self.action = action()
    }

    public var body: some View {
        VStack(spacing: DesignSystem.Spacing.m) {
            Spacer(minLength: 0)

            emblem

            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.textPrimary)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
                }
            }

            action

            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignSystem.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var tint: Color {
        switch style {
        case .neutral: return DesignSystem.Colors.textSecondary
        case .success: return DesignSystem.Colors.success
        case .warning: return DesignSystem.Colors.warning
        case .error: return DesignSystem.Colors.error
        }
    }

    private var symbol: String {
        switch style {
        case .neutral(let s), .success(let s), .warning(let s), .error(let s): return s
        }
    }

    private var emblem: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.10))
                .frame(width: 72, height: 72)
            Circle()
                .fill(tint.opacity(0.14))
                .frame(width: 50, height: 50)
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(tint)
        }
    }
}

public extension DSEmptyStateView where Action == EmptyView {
    init(style: Style, title: String, subtitle: String? = nil) {
        self.init(style: style, title: title, subtitle: subtitle) {
            EmptyView()
        }
    }
}

/// 生态色板与来源映射
public enum EcosystemTheme {
    public static let systemAccent = DesignSystem.Colors.accent

    // MARK: - 生态色板（只用于色点 / 分布条 / 命令行图标砖的识别色，不做大面积铺色）
    public static let homebrew = Color(red: 0.93, green: 0.58, blue: 0.20)
    public static let appStore = Color(red: 0.10, green: 0.50, blue: 0.98)
    public static let apps = Color(red: 0.36, green: 0.42, blue: 0.95)
    public static let npm = Color(red: 0.86, green: 0.22, blue: 0.24)
    public static let pip = Color(red: 0.86, green: 0.68, blue: 0.10)
    public static let cargo = Color(red: 0.80, green: 0.42, blue: 0.20)
    public static let gem = Color(red: 0.78, green: 0.16, blue: 0.34)
    public static let standalone = Color(red: 0.45, green: 0.55, blue: 0.65)
    public static let fallback = Color.secondary

    public static let heroGradient = LinearGradient(
        colors: [Color(red: 0.15, green: 0.55, blue: 0.98), Color(red: 0.05, green: 0.38, blue: 0.86)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static let rowHeight: CGFloat = DesignSystem.Spacing.rowHeight
    public static let iconSize: CGFloat = DesignSystem.Spacing.iconSize
    public static let dotSize: CGFloat = DesignSystem.Spacing.dotSize
    public static let cardCornerRadius: CGFloat = DesignSystem.CornerRadius.card
    public static let iconTileCornerRadius: CGFloat = DesignSystem.CornerRadius.tile
    public static let heroCornerRadius: CGFloat = DesignSystem.CornerRadius.card

    /// 更新源对应的生态识别色
    public static func color(for providerId: String) -> Color {
        switch providerId.lowercased() {
        case "brew", "homebrew", "brew-formula", "brew-cask", "homebrew formula", "homebrew cask":
            return homebrew
        case "mas", "appstore", "app store":
            return appStore
        case "apps", "应用":
            return apps
        case "npm", "pnpm", "yarn", "bun":
            return npm
        case "pip", "pipx", "uv", "python", "pip / uv":
            return pip
        case "cargo", "rust":
            return cargo
        case "gem", "rubygems", "ruby":
            return gem
        case "standalone", "app", "手动安装":
            return standalone
        case "local-cli", "本地 cli":
            return Color(red: 0.34, green: 0.56, blue: 0.72)
        default:
            return fallback
        }
    }

    /// 生态渐变色对 (start, end)
    public static func gradientColors(for providerId: String) -> (Color, Color) {
        let base = color(for: providerId)
        return (base.opacity(0.95), base)
    }

    /// 生态渐变
    public static func gradient(for providerId: String) -> LinearGradient {
        let (start, end) = gradientColors(for: providerId)
        return LinearGradient(colors: [start, end], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// 生态源的用户友好展示名称（返回值被测试与 Provider 依赖，禁止修改）
    public static func displayName(for providerId: String) -> String {
        switch providerId.lowercased() {
        case "brew", "homebrew":
            return "Homebrew"
        case "brew-formula":
            return "Homebrew Formula"
        case "brew-cask":
            return "Homebrew Cask"
        case "mas", "appstore", "app store":
            return "App Store"
        case "apps":
            return L10n.tr("source.apps")
        case "npm":
            return "npm"
        case "pip", "pipx", "uv":
            return "pip / uv"
        case "cargo":
            return "Cargo"
        case "gem":
            return "RubyGems"
        case "standalone", "app":
            return L10n.tr("source.apps")
        case "local-cli":
            return L10n.tr("source.local_cli")
        default:
            return providerId.uppercased()
        }
    }

    /// 生态 SF Symbol（命令行图标砖角标 / 检查器来源标识）
    public static func symbol(for providerId: String, kind: Kind) -> String {
        switch providerId.lowercased() {
        case "apps":
            return "macwindow"
        case "mas", "appstore", "app store":
            return "bag.fill"
        case "brew", "homebrew", "brew-formula", "brew-cask":
            switch kind {
            case .formula, .cli: return "mug.fill"
            case .cask, .app: return "macwindow"
            case .mas: return "bag.fill"
            }
        case "npm":
            return "shippingbox.fill"
        case "pip", "pipx", "uv":
            return "puzzlepiece.extension.fill"
        case "cargo":
            return "gearshape.2.fill"
        case "gem":
            return "suit.diamond.fill"
        default:
            switch kind {
            case .formula, .cli: return "terminal.fill"
            case .cask, .app: return "macwindow"
            case .mas: return "bag.fill"
            }
        }
    }

    /// 按来源 ID（不区分 Kind）取生态符号
    static func sourceSymbol(for sourceId: String) -> String {
        switch sourceId.lowercased() {
        case "brew", "homebrew", "brew-formula": return "mug.fill"
        case "brew-cask": return "macwindow"
        case "mas", "appstore", "app store": return "bag.fill"
        case "npm": return "shippingbox.fill"
        case "pip", "pipx", "uv": return "puzzlepiece.extension.fill"
        case "cargo": return "gearshape.2.fill"
        case "gem": return "suit.diamond.fill"
        case "local-cli": return "terminal.fill"
        default: return "terminal.fill"
        }
    }

    /// 命令行工具的 1-2 字母 Monogram 简称
    public static func monogram(for name: String) -> String {
        let clean = name.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let parts = clean.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == "." || $0 == "/" || $0 == "@" }).filter { !$0.isEmpty }
        if parts.count >= 2 {
            let first = parts[0].prefix(1)
            let second = parts[1].prefix(1)
            return "\(first)\(second)".lowercased()
        } else if clean.count >= 2 {
            return String(clean.prefix(2)).lowercased()
        } else if clean.count == 1 {
            return clean.lowercased()
        }
        return ">"
    }
}

/// 自动换行流式布局（用于徽章、来源图例等窄空间防溢出）
struct DSWrapLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rows: [(width: CGFloat, height: CGFloat)] = []
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            let clampedWidth = min(size.width, maxWidth)
            let addWidth = rowWidth == 0 ? clampedWidth : spacing + clampedWidth
            if rowWidth > 0 && rowWidth + addWidth > maxWidth + 0.5 {
                rows.append((rowWidth, rowHeight))
                rowWidth = clampedWidth
                rowHeight = size.height
            } else {
                rowWidth += addWidth
                rowHeight = max(rowHeight, size.height)
            }
        }
        if rowWidth > 0 || rowHeight > 0 {
            rows.append((rowWidth, rowHeight))
        }

        let totalWidth = (proposal.width?.isFinite == true) ? (proposal.width ?? 0) : (rows.map(\.width).max() ?? 0)
        let totalHeight = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * lineSpacing
        return CGSize(width: totalWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            let clampedWidth = min(size.width, bounds.width)
            if x > bounds.minX && x + clampedWidth > bounds.maxX + 0.5 {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            view.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: clampedWidth, height: size.height)
            )
            x += clampedWidth + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
