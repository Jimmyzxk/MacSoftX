import SwiftUI
import AppKit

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
        if let softwareKind = softwareKind {
            return softwareKind == .app
        }
        if let kind = kind {
            return kind == .cask || kind == .mas || kind == .app
        }
        return false
    }

    private var realAppIcon: NSImage? {
        guard isApp else { return nil }
        if let path = path, !path.isEmpty {
            return AppIconFinder.shared.icon(forPath: path)
        }
        return AppIconFinder.shared.icon(forItemName: name)
    }

    private var cornerRadius: CGFloat {
        if size > 48 {
            return 14.0
        }
        if size <= 24 {
            return 5.0
        }
        return EcosystemTheme.iconTileCornerRadius
    }

    private var monogramFontSize: CGFloat {
        if size > 48 {
            return 24
        }
        if size >= 28 {
            return 13
        }
        return max(8, round(size * 0.44))
    }

    public var body: some View {
        if let icon = realAppIcon {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            // 图标砖采用生态渐变底 + 细微内高光边框（深浅模式下保持立体通透）
            let gradient = EcosystemTheme.gradient(for: sourceId)
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(gradient)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                    )

                Text(EcosystemTheme.monogram(for: name))
                    .font(.system(size: monogramFontSize, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .shadow(color: Color.black.opacity(0.14), radius: 1, y: 0.5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(width: size, height: size)
        }
    }
}
