import SwiftUI
import AppKit

/// 「全部软件」单行：图标 · 名称与来源 · 版本 · 常驻状态与操作。
/// 状态与操作不再依赖悬停才显现：可更新 / 手动安装 / 受管 一眼可辨。
public struct InventoryRowView: View {
    let item: InventoryItem
    let isSelected: Bool
    /// 若经 cask API 检测出可更新，则展示主色「可更新」徽章
    let caskLatestVersion: String?
    let appState: AppState?
    let onSelect: (() -> Void)?
    let onDetail: (() -> Void)?

    @State private var isHovered: Bool = false

    private var isCaskUpdatable: Bool { caskLatestVersion != nil }

    public init(
        item: InventoryItem,
        isSelected: Bool = false,
        caskLatestVersion: String? = nil,
        appState: AppState? = nil,
        onSelect: (() -> Void)? = nil,
        onDetail: (() -> Void)? = nil
    ) {
        self.item = item
        self.isSelected = isSelected
        self.caskLatestVersion = caskLatestVersion
        self.appState = appState
        self.onSelect = onSelect
        self.onDetail = onDetail
    }

    public var body: some View {
        HStack(spacing: 12) {
            AppIconView(
                name: item.name,
                softwareKind: item.kind,
                sourceId: item.sourceId,
                path: item.path,
                size: DesignSystem.RowMetrics.iconSize
            )
            .frame(width: DesignSystem.RowMetrics.iconSize, height: DesignSystem.RowMetrics.iconSize)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(EcosystemTheme.color(for: item.sourceId))
                            .frame(width: DesignSystem.Spacing.dotSize, height: DesignSystem.Spacing.dotSize)
                        Text(item.sourceDisplayName)
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if let path = item.path {
                            Text("·")
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.textTertiary)
                            Text(Self.abbreviated(path))
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.textTertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(minWidth: 96, alignment: .leading)
                        }
                    }

                    HStack(spacing: 5) {
                        Circle()
                            .fill(EcosystemTheme.color(for: item.sourceId))
                            .frame(width: DesignSystem.Spacing.dotSize, height: DesignSystem.Spacing.dotSize)
                        Text(item.sourceDisplayName)
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 8)

            if let latest = caskLatestVersion {
                DSVersionTransition(current: item.version, latest: latest, compressIfNeeded: true)
                    .frame(maxWidth: 168, alignment: .trailing)
            } else {
                Text(item.version)
                    .font(DesignSystem.Typography.version)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 120, alignment: .trailing)
            }

            statusBadge
                .fixedSize()

            Button {
                onDetail?()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : DesignSystem.Colors.textTertiary)
                    .frame(width: 20, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看 \(item.name) 详情")
        }
        .padding(.horizontal, DesignSystem.RowMetrics.horizontalPadding)
        .frame(height: DesignSystem.RowMetrics.rowHeight)
        .background(
            Rectangle()
                .fill(isSelected
                      ? DesignSystem.Colors.rowSelectedBackground
                      : (isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear))
        )
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { onSelect?() }
        .onHover { isHovered = $0 }
        .contextMenu { contextMenuItems }
    }

    // MARK: - 常驻状态徽章

    @ViewBuilder
    private var statusBadge: some View {
        if isCaskUpdatable {
            DSBadge("可更新", color: DesignSystem.Colors.accent, systemImage: "arrow.up")
                .help("检测到新版本 \(caskLatestVersion ?? "")，在详情中查看下载页")
        } else if item.status == .unmanaged {
            DSBadge("手动安装", color: DesignSystem.Colors.warning, systemImage: "hand.raised.fill")
                .help("点选可在右侧检测是否支持由 Homebrew 接管")
        } else {
            DSBadge(neutral: "受管", dotColor: DesignSystem.Colors.success)
                .help("由 \(item.sourceDisplayName) 管理，可在「待更新」中统一升级")
        }
    }

    // MARK: - 右键菜单

    @ViewBuilder
    private var contextMenuItems: some View {
        Button {
            onDetail?()
        } label: {
            Label("查看详情", systemImage: "info.circle")
        }

        Divider()

        if let path = item.path {
            Button {
                NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
            } label: {
                Label("在 Finder 中显示", systemImage: "folder")
            }
        }

        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.name, forType: .string)
        } label: {
            Label("复制名称", systemImage: "doc.on.doc")
        }

        if let path = item.path {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(path, forType: .string)
            } label: {
                Label("复制路径", systemImage: "link")
            }
        }

        Divider()

        if item.status == .unmanaged, let state = appState {
            Menu {
                Button("跳过本次") {
                    state.skipOnce(item: item.ruleItem)
                }
                Button("稍后 7 天") {
                    state.ignore(inventoryItem: item, scope: .until, durationDays: 7)
                }
                Button("永久忽略") {
                    state.ignore(inventoryItem: item, scope: .forever)
                }
            } label: {
                Label("忽略此项", systemImage: "eye.slash")
            }
        }
    }

    /// 把用户主目录缩写成 ~，路径更短更易读
    static func abbreviated(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
