import SwiftUI
import AppKit

/// 待更新行（卡片内 60pt）
///
/// 旧版操作按钮默认透明、要悬停才出现；现在每一行的「下一步能做什么」都常驻可见：
/// 可直接更新 → 实心「更新」；需在应用内更新 → 「打开应用」；有下载页 → 「下载页」；
/// 需管理员 / 需登录 / 系统组件 → 直接写明原因，不给一个点了没反应的按钮。
public struct ScanRowView: View {
    let item: UpdateItem
    @ObservedObject var appState: AppState
    let isSelected: Bool
    let onSelect: (() -> Void)?
    let onDetail: (() -> Void)?

    @State private var isHovered: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        item: UpdateItem,
        appState: AppState,
        isSelected: Bool = false,
        onSelect: (() -> Void)? = nil,
        onDetail: (() -> Void)? = nil
    ) {
        self.item = item
        self.appState = appState
        self.isSelected = isSelected
        self.onSelect = onSelect
        self.onDetail = onDetail
    }

    private var status: AppState.ItemUpdateStatus {
        appState.updateStatuses[item.id] ?? .idle
    }

    private var matchedAppPath: String? {
        guard item.kind == .cask || item.kind == .mas || item.kind == .app else { return nil }
        return AppIconFinder.shared.findPath(for: item.name, externalId: item.externalId)
    }

    /// 是否有其他更新在进行（AppState 同一时间只允许一个更新任务）
    private var isBusyElsewhere: Bool {
        appState.isUpdatingAll || appState.updateStatuses.values.contains(.updating)
    }

    public var body: some View {
        HStack(spacing: 12) {
            AppIconView(
                name: item.name,
                kind: item.kind,
                sourceId: item.providerId,
                path: matchedAppPath,
                size: DesignSystem.RowMetrics.iconSize
            )
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(DesignSystem.Typography.bodyBold)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if item.isSystemComponent {
                        DSBadge(L10n.tr("status.system_component"), color: DesignSystem.Colors.systemBadge)
                    } else if item.needsSudo {
                        DSBadge(L10n.tr("status.needs_sudo"), color: DesignSystem.Colors.warning, systemImage: "lock.fill")
                    }
                    if item.requiresLogin {
                        DSBadge(neutral: L10n.tr("status.requires_login"), systemImage: "person.crop.circle")
                    }
                }

                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(EcosystemTheme.color(for: item.providerId))
                            .frame(width: DesignSystem.Spacing.dotSize, height: DesignSystem.Spacing.dotSize)
                        Text(EcosystemTheme.displayName(for: item.providerId))
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                            .lineLimit(1)
                    }
                    .fixedSize()

                    DSVersionTransition(
                        current: item.currentVersion,
                        latest: item.latestVersion ?? "?",
                        compressIfNeeded: true
                    )
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(DesignSystem.Colors.field, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .help("\(item.currentVersion) → \(item.latestVersion ?? "?")")

                    if let bump = VersionBump.between(item.currentVersion, item.latestVersion), bump != .patch {
                        Text(bump.label)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(bump.color)
                            .fixedSize()
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                actionArea

                Button {
                    onDetail?()
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 14))
                        .foregroundStyle(isSelected ? DesignSystem.Colors.accent : DesignSystem.Colors.textTertiary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.tr("scan.row.details.help"))
                .accessibilityLabel(L10n.format("scan.row.details.a11y", item.name))
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, DesignSystem.RowMetrics.horizontalPadding)
        .frame(minHeight: DesignSystem.RowMetrics.rowHeight)
        .background(rowBackground)
        .clipped()
        .overlay(alignment: .bottom) {
            if case .updating = status {
                IndeterminateBar()
                    .frame(height: 2)
                    .padding(.horizontal, 14)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onSelect?() }
        .onHover { isHovered = $0 }
        .contextMenu { contextMenuItems }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: status)
    }

    private var rowBackground: Color {
        if isSelected { return DesignSystem.Colors.rowSelectedBackground }
        if isHovered { return DesignSystem.Colors.rowHoverBackground }
        return .clear
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        Button {
            onDetail?()
        } label: {
            Label(L10n.tr("common.view_details"), systemImage: "info.circle")
        }

        Divider()

        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(UpgradeCommandHint.text(for: item), forType: .string)
        } label: {
            Label(L10n.tr("scan.row.copy_upgrade_command"), systemImage: "doc.on.doc")
        }

        Menu {
            Button(L10n.tr("common.skip_once")) { appState.skipOnce(item: item) }
            Button(L10n.tr("common.snooze_7d")) { appState.ignore(item: item, scope: .until, durationDays: 7) }
            Button(L10n.tr("common.ignore_forever")) { appState.ignore(item: item, scope: .forever) }
        } label: {
            Label(L10n.tr("common.ignore_item"), systemImage: "eye.slash")
        }

        if let path = matchedAppPath {
            Button {
                NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
            } label: {
                Label(L10n.tr("common.reveal_in_finder"), systemImage: "folder")
            }
        }

        Divider()

        Button {
            Task { await appState.reloadAll() }
        } label: {
            Label(L10n.tr("common.scan_now"), systemImage: "arrow.clockwise")
        }
    }

    @ViewBuilder
    private var actionArea: some View {
        switch status {
        case .updating:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                if let start = appState.updateStartedAt[item.id] {
                    TimelineView(.periodic(from: start, by: 1)) { context in
                        Text(L10n.format("scan.row.updating_elapsed", Int(context.date.timeIntervalSince(start))))
                            .font(DesignSystem.Typography.meta.weight(.medium))
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                            .monospacedDigit()
                    }
                } else {
                    Text(L10n.tr("scan.updating"))
                        .font(DesignSystem.Typography.meta.weight(.medium))
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                }
            }
            .fixedSize()

        case .success(let newVersion):
            ResultPill(
                symbol: "checkmark.circle.fill",
                text: (newVersion ?? item.latestVersion).map { L10n.format("scan.row.updated_to", $0) } ?? L10n.tr("scan.row.updated"),
                tint: DesignSystem.Colors.success
            )

        case .handoff(let message):
            // 交给应用自更新：中性色，不使用「已更新」字样
            ResultPill(symbol: "arrow.up.forward.app", text: message, tint: DesignSystem.Colors.handoff)
                .help(message)

        case .failure(let message):
            HStack(spacing: 8) {
                Label {
                    Text(message).lineLimit(1)
                } icon: {
                    Image(systemName: "exclamationmark.circle.fill")
                }
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.error)
                .frame(maxWidth: 180, alignment: .trailing)
                .help(message)

                Button(L10n.tr("common.retry")) {
                    Task { await appState.update(item) }
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                .disabled(isBusyElsewhere)
            }

        case .idle:
            idleAction
        }
    }

    @ViewBuilder
    private var idleAction: some View {
        if item.isSystemComponent {
            Text(L10n.tr("scan.row.system_note"))
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textTertiary)
                .help(L10n.tr("scan.row.system_help"))
        } else if item.needsSudo {
            Text(L10n.tr("scan.row.sudo_note"))
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textTertiary)
                .help(L10n.tr("scan.row.sudo_help"))
        } else if item.requiresLogin {
            Text(L10n.tr("scan.row.login_note"))
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textTertiary)
        } else if SelfUpdateService.isSelfUpdateItem(item) {
            Button(L10n.tr("scan.row.self_update")) {
                Task { await appState.update(item) }
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
            .disabled(isBusyElsewhere)
            .help(L10n.tr("scan.row.self_update.help"))
        } else if item.takesOverWithBrew {
            Button(L10n.tr("common.update")) {
                Task { await appState.update(item) }
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .prominent))
            .disabled(isBusyElsewhere)
            .help(L10n.tr("scan.row.adopt_help"))
        } else if item.providerId.lowercased() == "apps" {
            if let infoURL = item.infoURL, !infoURL.isEmpty {
                Button {
                    Task { await appState.update(item) }
                } label: {
                    Label(L10n.tr("scan.row.download_page"), systemImage: "arrow.up.right")
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                .disabled(isBusyElsewhere)
                .help(infoURL)
            } else {
                Button {
                    Task { await appState.update(item) }
                } label: {
                    Label(L10n.tr("scan.row.open_app"), systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                .disabled(isBusyElsewhere)
                .help(L10n.tr("scan.row.open_app_help"))
            }
        } else {
            Button(L10n.tr("common.update")) {
                Task { await appState.update(item) }
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .prominent))
            .disabled(isBusyElsewhere)
        }
    }
}

/// 结果胶囊（成功 / 交接）
struct ResultPill: View {
    let symbol: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(DesignSystem.Typography.meta.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(Capsule(style: .continuous).fill(tint.opacity(0.11)))
        .frame(maxWidth: 220, alignment: .trailing)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 行底部不确定进度条（Provider 不回报百分比，只表达「正在进行」）
struct IndeterminateBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -0.4

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.accentColor.opacity(0.14))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: proxy.size.width * 0.35)
                    .offset(x: proxy.size.width * phase)
            }
            .clipShape(Capsule())
        }
        .onAppear {
            guard !reduceMotion else { phase = 0.3; return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                phase = 0.65
            }
        }
    }
}

/// 升级命令提示文本：仅用于界面只读展示与复制，永远不会被拼成 shell 执行
enum UpgradeCommandHint {
    static func text(for item: UpdateItem) -> String {
        if item.takesOverWithBrew, let token = item.caskToken {
            return "brew install --cask --force \(token)"
        }
        switch item.providerId.lowercased() {
        case "brew", "homebrew":
            return item.kind == .cask ? "brew upgrade --cask \(item.caskToken ?? item.name)" : "brew upgrade \(item.name)"
        case "mas":
            return "mas upgrade \(item.externalId ?? item.name)"
        case "apps":
            return "open \"\(item.externalId ?? item.name)\""
        case "npm":
            return "npm install -g \(item.name)@latest"
        case "gem", "rubygems":
            return "gem update \(item.name)"
        case "uv":
            return "uv tool upgrade \(item.name)"
        default:
            return "\(item.providerId) upgrade \(item.name)"
        }
    }
}
