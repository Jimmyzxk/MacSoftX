import SwiftUI
import AppKit

/// 软件图标：应用优先取真实图标；命令行工具 / 找不到图标的项目绘制「终端玻璃砖」
///
/// 终端玻璃砖替代旧版纯色方块：中性浅/深底 + 生态色细描边与顶部光泽，
/// 中心是等宽小写简称（像在终端里敲出的命令名），右下角是来源生态符号角标。
/// 颜色只出现在描边、文字与角标上，一屏几十个 CLI 也不会变成一面彩色马赛克。
public struct AppIconView: View {
    let name: String
    let kind: Kind?
    let softwareKind: SoftwareKind?
    let sourceId: String
    let path: String?
    let size: CGFloat

    public init(
        name: String,
        kind: Kind? = nil,
        softwareKind: SoftwareKind? = nil,
        sourceId: String,
        path: String? = nil,
        size: CGFloat = EcosystemTheme.iconSize
    ) {
        self.name = name
        self.kind = kind
        self.softwareKind = softwareKind
        self.sourceId = sourceId
        self.path = path
        self.size = size
    }

    private var isApp: Bool {
        if let softwareKind { return softwareKind == .app }
        if let kind { return kind == .cask || kind == .mas || kind == .app }
        return false
    }

    private var realAppIcon: NSImage? {
        guard isApp else { return nil }
        if let path, !path.isEmpty {
            return AppIconFinder.shared.icon(forPath: path)
        }
        return AppIconFinder.shared.icon(forItemName: name)
    }

    public var body: some View {
        if let icon = realAppIcon {
            // macOS 应用图标自带圆角与投影，不再二次裁切（避免把图标阴影剪成白边）
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else if isApp {
            AppPlaceholderTile(sourceId: sourceId, size: size)
        } else {
            TerminalGlyphTile(name: name, sourceId: sourceId, size: size)
        }
    }
}

/// 命令行工具图标砖
struct TerminalGlyphTile: View {
    let name: String
    let sourceId: String
    let size: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    private var radius: CGFloat { size * 0.24 }
    private var tint: Color { EcosystemTheme.color(for: sourceId) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color(white: 0.20), Color(white: 0.13)]
                        : [Color(white: 0.99), Color(white: 0.93)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            // 生态色微光：只在顶部染一层很淡的色，保留识别度又不刺眼
            shape.fill(
                LinearGradient(
                    colors: [tint.opacity(colorScheme == .dark ? 0.26 : 0.16), tint.opacity(0.0)],
                    startPoint: .top,
                    endPoint: .center
                )
            )
            shape.strokeBorder(
                LinearGradient(
                    colors: [tint.opacity(0.55), tint.opacity(0.18)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: max(0.5, size / 48)
            )

            // 终端提示符 + 等宽简称
            HStack(spacing: size * 0.02) {
                Text("›")
                    .font(.system(size: size * 0.30, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint.opacity(0.85))
                Text(EcosystemTheme.monogram(for: name))
                    .font(.system(size: size * 0.31, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DesignSystem.Colors.textPrimary.opacity(0.86))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .offset(y: -size * 0.03)

            if size >= 28 {
                Image(systemName: EcosystemTheme.sourceSymbol(for: sourceId))
                    .font(.system(size: size * 0.20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: size * 0.36, height: size * 0.36)
                    .background(Circle().fill(tint))
                    .overlay(Circle().strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.25 : 0.9), lineWidth: max(1, size / 40)))
                    .offset(x: size * 0.36, y: size * 0.36)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.3 : 0.08), radius: size / 36, y: size / 72)
        .accessibilityHidden(true)
    }
}

/// 应用图标缺失（未安装到 /Applications 或路径变化）时的占位：浅色窗口剪影砖
struct AppPlaceholderTile: View {
    let sourceId: String
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        ZStack {
            shape.fill(EcosystemTheme.color(for: sourceId).opacity(0.14))
            shape.strokeBorder(EcosystemTheme.color(for: sourceId).opacity(0.30), lineWidth: 0.5)
            Image(systemName: "app.dashed")
                .font(.system(size: size * 0.48, weight: .regular))
                .foregroundStyle(EcosystemTheme.color(for: sourceId))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
