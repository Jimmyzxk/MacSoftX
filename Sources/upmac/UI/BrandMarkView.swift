import SwiftUI
import AppKit

/// 纯 SwiftUI 矢量循环双箭头剪影（上弧+下弧+双箭头，C2 核心徽记与菜单栏同款）
public struct BrandDualArrowsView: View {
    public var color: Color

    public init(color: Color = .white) {
        self.color = color
    }

    public var body: some View {
        GeometryReader { proxy in
            let s = min(proxy.size.width, proxy.size.height)
            let scale = s / 32.0
            let ox = (proxy.size.width - s) / 2
            let oy = (proxy.size.height - s) / 2

            ZStack {
                // 1. 上弧与下弧（贝塞尔平滑圆弧）
                Path { path in
                    // 上弧：从 (25.6, 10.2) 经顶部拱形扫向 (7.0, 12.2)
                    path.move(to: brandPoint(25.6, 10.2, ox: ox, oy: oy, scale: scale))
                    path.addQuadCurve(
                        to: brandPoint(7.0, 12.2, ox: ox, oy: oy, scale: scale),
                        control: brandPoint(16.3, 1.0, ox: ox, oy: oy, scale: scale)
                    )

                    // 下弧：从 (6.4, 21.8) 经底部拱形扫向 (25.0, 19.8)
                    path.move(to: brandPoint(6.4, 21.8, ox: ox, oy: oy, scale: scale))
                    path.addQuadCurve(
                        to: brandPoint(25.0, 19.8, ox: ox, oy: oy, scale: scale),
                        control: brandPoint(15.7, 31.0, ox: ox, oy: oy, scale: scale)
                    )
                }
                .stroke(color, style: StrokeStyle(lineWidth: max(1.2, 3.4 * scale), lineCap: .round))

                // 2. 上下箭头三角（实心填充）
                Path { path in
                    // 上箭头三角
                    path.move(to: brandPoint(26.6, 3.9, ox: ox, oy: oy, scale: scale))
                    path.addLine(to: brandPoint(27.2, 13.0, ox: ox, oy: oy, scale: scale))
                    path.addLine(to: brandPoint(18.3, 9.8, ox: ox, oy: oy, scale: scale))
                    path.closeSubpath()

                    // 下箭头三角
                    path.move(to: brandPoint(5.4, 28.1, ox: ox, oy: oy, scale: scale))
                    path.addLine(to: brandPoint(4.8, 19.0, ox: ox, oy: oy, scale: scale))
                    path.addLine(to: brandPoint(13.7, 22.2, ox: ox, oy: oy, scale: scale))
                    path.closeSubpath()
                }
                .fill(color)
            }
        }
    }
}

/// 菜单栏同款循环箭头剪影（SwiftUI Path 直接绘制，Color.primary 黑色/白色自动适配系统明暗菜单栏）
public struct MenuBarCycleIcon: View {
    public var size: CGFloat

    public init(size: CGFloat = 16) {
        self.size = size
    }

    public var body: some View {
        BrandDualArrowsView(color: .primary)
            .frame(width: size, height: size)
    }
}

/// 品牌徽记（侧栏 / 设置 / 关于页共用）
///
/// 与 `design/concepts/appicon-v2.svg` 及 `Assets/AppIcon.icns` 完全同源：
/// `.colorful` 直接绘制 v2 应用图标矢量；`.silhouette` 为单色剪影（三层面板 + 上行箭头）。
public struct BrandMarkView: View {
    public enum Style {
        case colorful    // appicon-v2 全彩矢量
        case silhouette  // 单色剪影：菜单栏模板或单色印刷场景
    }

    public var size: CGFloat
    public var style: Style

    public init(size: CGFloat = 28, style: Style = .colorful) {
        self.size = size
        self.style = style
    }

    public init(size: CGFloat = 28, includeBase: Bool) {
        self.size = size
        self.style = .colorful
    }

    public var body: some View {
        switch style {
        case .colorful:
            BrandAppIconView(size: size)
        case .silhouette:
            Canvas { ctx, canvas in
                BrandIconGeometry.drawSilhouette(in: &ctx, side: min(canvas.width, canvas.height))
            }
            .frame(width: size, height: size)
            .accessibilityLabel("Macsoft X")
        }
    }
}

/// appicon-v2 应用图标的透明矢量复刻（与 design/concepts/appicon-v2.svg 逐层一致）
///
/// SVG 画布 1024、主体 824×824 位于 (100,100)；这里以主体为坐标系（824 单位）等比缩放，
/// 全部矢量绘制、背景完全透明，任意尺寸与深浅模式下都不会出现白底或白边。
public struct BrandAppIconView: View {
    public var size: CGFloat

    public init(size: CGFloat = 32) {
        self.size = size
    }

    public var body: some View {
        Canvas { ctx, canvas in
            BrandIconGeometry.drawIcon(in: &ctx, side: min(canvas.width, canvas.height))
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.30), radius: max(0.6, size * 0.024), y: max(0.4, size * 0.019))
        .accessibilityLabel("Macsoft X")
    }
}

/// appicon-v2 几何与配色（单位：主体 824 坐标）
public enum BrandIconGeometry {
    static let unit: CGFloat = 824

    struct Pane {
        let rect: CGRect
        let radius: CGFloat
        let fillTop: (Color, Double)
        let fillBottom: (Color, Double)
        let edgeOpacity: Double
        let edgeWidth: CGFloat
        let shadow: Bool
    }

    static let panes: [Pane] = [
        Pane(rect: CGRect(x: 252, y: 146, width: 320, height: 280), radius: 52,
             fillTop: (hex(0xC9D8EE), 0.20), fillBottom: (hex(0xC9D8EE), 0.05),
             edgeOpacity: 0.55, edgeWidth: 3, shadow: false),
        Pane(rect: CGRect(x: 196, y: 202, width: 432, height: 320), radius: 62,
             fillTop: (hex(0xD3E2F6), 0.28), fillBottom: (hex(0xD3E2F6), 0.08),
             edgeOpacity: 0.75, edgeWidth: 3, shadow: true),
        Pane(rect: CGRect(x: 136, y: 272, width: 552, height: 412), radius: 76,
             fillTop: (hex(0xE4EEFB), 0.40), fillBottom: (hex(0xA9BEDC), 0.18),
             edgeOpacity: 1.0, edgeWidth: 4, shadow: true)
    ]

    static let arrowPoints: [CGPoint] = [
        CGPoint(x: 412, y: 330), CGPoint(x: 538, y: 452), CGPoint(x: 458, y: 452),
        CGPoint(x: 458, y: 546), CGPoint(x: 366, y: 546), CGPoint(x: 366, y: 452),
        CGPoint(x: 286, y: 452)
    ]

    static let trackRect = CGRect(x: 218, y: 600, width: 388, height: 26)
    static let progressRect = CGRect(x: 218, y: 600, width: 268, height: 26)

    static func baseGradient(_ k: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(
            Gradient(stops: [
                .init(color: hex(0x3C4759), location: 0),
                .init(color: hex(0x232A36), location: 0.52),
                .init(color: hex(0x131820), location: 1)
            ]),
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: 0, y: unit * k)
        )
    }

    static func scaled(_ r: CGRect, _ k: CGFloat) -> CGRect {
        CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k)
    }

    static func arrowPath(_ k: CGFloat) -> Path {
        Path { p in
            p.addLines(arrowPoints.map { CGPoint(x: $0.x * k, y: $0.y * k) })
            p.closeSubpath()
        }
    }

    static func drawIcon(in ctx: inout GraphicsContext, side: CGFloat) {
        let k = side / unit
        let bodyRect = CGRect(x: 0, y: 0, width: side, height: side)
        let body = Path(roundedRect: bodyRect, cornerRadius: 185 * k)

        // 1. 深板岩底座 + 左上冷光
        ctx.fill(body, with: baseGradient(k))
        var inner = ctx
        inner.clip(to: body)
        inner.fill(Path(bodyRect), with: .radialGradient(
            Gradient(stops: [
                .init(color: Color.white.opacity(0.17), location: 0),
                .init(color: Color.white.opacity(0), location: 0.55)
            ]),
            center: CGPoint(x: 0.32 * side, y: 0.04 * side),
            startRadius: 0,
            endRadius: 0.95 * side
        ))

        // 2. 三层磨砂玻璃
        for pane in panes {
            let rect = scaled(pane.rect, k)
            let path = Path(roundedRect: rect, cornerRadius: pane.radius * k)
            if pane.shadow {
                var shadowCtx = inner
                shadowCtx.addFilter(.shadow(color: hex(0x05080F).opacity(0.40), radius: 16 * k, x: 0, y: 12 * k))
                shadowCtx.fill(path, with: baseGradient(k))
            }
            inner.fill(path, with: .linearGradient(
                Gradient(colors: [pane.fillTop.0.opacity(pane.fillTop.1), pane.fillBottom.0.opacity(pane.fillBottom.1)]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            ))
            inner.stroke(path, with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color.white.opacity(0.70 * pane.edgeOpacity), location: 0),
                    .init(color: Color.white.opacity(0.16 * pane.edgeOpacity), location: 0.5),
                    .init(color: Color.white.opacity(0.24 * pane.edgeOpacity), location: 1)
                ]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            ), lineWidth: pane.edgeWidth * k)
        }

        // 3. 上行箭头
        let arrow = arrowPath(k)
        let arrowShading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [Color.white, hex(0xD4E6FF)]),
            startPoint: CGPoint(x: 0, y: 330 * k),
            endPoint: CGPoint(x: 0, y: 546 * k)
        )
        // 阴影加在外层上下文：箭头整体作为一层合成，避免描边阴影压暗填充
        var arrowCtx = inner
        arrowCtx.addFilter(.shadow(color: hex(0x0A1630).opacity(0.45), radius: 9 * k, x: 0, y: 6 * k))
        arrowCtx.drawLayer { layer in
            layer.fill(arrow, with: arrowShading)
            layer.stroke(arrow, with: arrowShading, style: StrokeStyle(lineWidth: 22 * k, lineJoin: .round))
        }

        // 4. 进度轨道
        let track = scaled(trackRect, k)
        let progress = scaled(progressRect, k)
        inner.fill(Path(roundedRect: track, cornerRadius: track.height / 2), with: .color(Color.white.opacity(0.18)))
        inner.fill(Path(roundedRect: progress, cornerRadius: progress.height / 2), with: .linearGradient(
            Gradient(colors: [hex(0x7CC6FF), hex(0x3F82F4)]),
            startPoint: CGPoint(x: progress.minX, y: 0),
            endPoint: CGPoint(x: progress.maxX, y: 0)
        ))

        // 5. 内缘高光
        let rimRect = bodyRect.insetBy(dx: 1.5 * k, dy: 1.5 * k)
        ctx.stroke(Path(roundedRect: rimRect, cornerRadius: 183.5 * k), with: .linearGradient(
            Gradient(stops: [
                .init(color: Color.white.opacity(0.36), location: 0),
                .init(color: Color.white.opacity(0.07), location: 0.30),
                .init(color: Color.white.opacity(0.12), location: 1)
            ]),
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: 0, y: side)
        ), lineWidth: max(0.5, 3 * k))
    }

    static func drawSilhouette(in ctx: inout GraphicsContext, side: CGFloat) {
        let s = side / 18.0
        let topRect = CGRect(x: 5 * s, y: 1.5 * s, width: 8 * s, height: 1.5 * s)
        let midRect = CGRect(x: 3.5 * s, y: 4 * s, width: 11 * s, height: 2 * s)
        let frontRect = CGRect(x: 2 * s, y: 7 * s, width: 14 * s, height: 10 * s)

        ctx.fill(Path(roundedRect: topRect, cornerRadius: 0.75 * s), with: .color(.primary))
        ctx.fill(Path(roundedRect: midRect, cornerRadius: 1.0 * s), with: .color(.primary))

        var frontAndArrow = Path(roundedRect: frontRect, cornerRadius: 2.4 * s)
        let arrowPts: [(CGFloat, CGFloat)] = [
            (9.0, 8.3), (12.8, 12.1), (10.4, 12.1),
            (10.4, 15.4), (7.6, 15.4), (7.6, 12.1), (5.2, 12.1)
        ]
        frontAndArrow.addLines(arrowPts.map { CGPoint(x: $0.0 * s, y: $0.1 * s) })
        frontAndArrow.closeSubpath()
        ctx.fill(frontAndArrow, with: .color(.primary), style: FillStyle(eoFill: true))
    }

    /// 在 CoreGraphics 上下文中绘制 18×18 坐标系的菜单栏模板剪影（三层叠加 + 镂空上行箭头）
    static func drawMenuBarTemplate(in ctx: CGContext, size: CGFloat) {
        let s = size / 18.0
        ctx.saveGState()
        // 翻转 Y 轴为 top-down 坐标系，确保与 SVG / SwiftUI 上下方向一致
        ctx.translateBy(x: 0, y: size)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))

        // 1. 顶层叠片
        let topPath = CGPath(
            roundedRect: CGRect(x: 5 * s, y: 1.5 * s, width: 8 * s, height: 1.5 * s),
            cornerWidth: 0.75 * s,
            cornerHeight: 0.75 * s,
            transform: nil
        )
        ctx.addPath(topPath)
        ctx.fillPath()

        // 2. 中层叠片
        let midPath = CGPath(
            roundedRect: CGRect(x: 3.5 * s, y: 4 * s, width: 11 * s, height: 2 * s),
            cornerWidth: 1.0 * s,
            cornerHeight: 1.0 * s,
            transform: nil
        )
        ctx.addPath(midPath)
        ctx.fillPath()

        // 3. 前层卡片 + 内部镂空上行箭头（evenOdd 规则挖空中心箭头）
        let frontAndArrow = CGMutablePath()
        frontAndArrow.addRoundedRect(
            in: CGRect(x: 2 * s, y: 7 * s, width: 14 * s, height: 10 * s),
            cornerWidth: 2.4 * s,
            cornerHeight: 2.4 * s
        )
        let arrowPts: [(CGFloat, CGFloat)] = [
            (9.0, 8.3), (12.8, 12.1), (10.4, 12.1),
            (10.4, 15.4), (7.6, 15.4), (7.6, 12.1), (5.2, 12.1)
        ]
        frontAndArrow.move(to: CGPoint(x: arrowPts[0].0 * s, y: arrowPts[0].1 * s))
        for pt in arrowPts.dropFirst() {
            frontAndArrow.addLine(to: CGPoint(x: pt.0 * s, y: pt.1 * s))
        }
        frontAndArrow.closeSubpath()

        ctx.addPath(frontAndArrow)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()
    }

    /// 生成供 macOS 顶部菜单栏使用的 Template NSImage（内含 1x 18×18 与 2x 36×36 清晰位图）
    public static func makeMenuBarTemplateImage(pointSize: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize))
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        for scale in [1, 2] {
            let pixelSide = Int(round(pointSize * CGFloat(scale)))
            guard let ctx = CGContext(
                data: nil,
                width: pixelSide,
                height: pixelSide,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                continue
            }
            ctx.clear(CGRect(x: 0, y: 0, width: pixelSide, height: pixelSide))
            drawMenuBarTemplate(in: ctx, size: CGFloat(pixelSide))
            if let cgImage = ctx.makeImage() {
                let rep = NSBitmapImageRep(cgImage: cgImage)
                rep.size = NSSize(width: pointSize, height: pointSize)
                image.addRepresentation(rep)
            }
        }

        image.isTemplate = true
        return image
    }

    static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0
        )
    }
}

/// 品牌字标：克制的单色文字，不再使用彩虹渐变
public struct BrandWordmark: View {
    public var fontSize: CGFloat

    public init(fontSize: CGFloat = 15) {
        self.fontSize = fontSize
    }

    public var body: some View {
        HStack(spacing: fontSize * 0.22) {
            Text("Macsoft")
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.textPrimary)
            Text("X")
                .font(.system(size: fontSize, weight: .heavy))
                .foregroundStyle(DesignSystem.Colors.accent)
        }
        .tracking(-0.3)
        .fixedSize()
    }
}

// MARK: - 矢量缩放坐标转换私有助手
private func brandPoint(_ x: CGFloat, _ y: CGFloat, ox: CGFloat, oy: CGFloat, scale: CGFloat) -> CGPoint {
    CGPoint(x: ox + x * scale, y: oy + y * scale)
}

