import SwiftUI
import AppKit

/// 菜单栏玻璃气泡迷你面板（.menuBarExtraStyle(.window)）
///
/// 层级：顶部「状态诚实性」状态卡 → 错误横幅（可收起，不清空 lastErrors）→ 待更新迷你卡片 → 全宽主按钮 + 三个次级动作。
/// 状态诚实性红线：
/// - `lastErrors` 非空时绝不显示「已是最新」或「所有软件均是最新版本」；
/// - 收起错误横幅只隐藏视图，绝不清空 `lastErrors`；
/// - 交给应用自更新 / 已打开下载页（handoff）保持中性色，绝不标「已更新」。
public struct MenuBarBubbleView: View {
    public static let panelWidth: CGFloat = 360

    @ObservedObject var appState: AppState
    @ObservedObject private var selfUpdate = SelfUpdateService.shared
    @ObservedObject private var appearanceManager = AppearanceManager.shared
    @ObservedObject private var languageManager = LanguageManager.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isRefreshHovered: Bool = false
    /// 仅控制横幅可见性；`lastErrors` 本身不受影响
    @State private var errorBannerHidden: Bool = false

    public init(appState: AppState) {
        self.appState = appState
    }

    // MARK: - 顶栏状态

    private enum Tone { case progress, pending, warning, latest, handoff, idle }

    private var handoffCount: Int {
        appState.items.filter { item in
            if case .handoff = appState.updateStatuses[item.id] { return true }
            return false
        }.count
    }

    private var tone: Tone {
        if appState.isLoading && appState.items.isEmpty { return .progress }
        if appState.items.isEmpty && !appState.lastErrors.isEmpty { return .warning }
        if appState.remainingCount > 0 { return .pending }
        if !appState.lastErrors.isEmpty { return .warning }
        if handoffCount > 0 { return .handoff }
        if appState.canShowLatest { return .latest }
        return .idle
    }

    private var headerTitle: String {
        switch tone {
        case .progress: return L10n.tr("bubble.title.progress")
        case .pending: return L10n.format("bubble.title.pending", appState.remainingCount)
        case .warning:
            return appState.items.isEmpty ? L10n.tr("bubble.title.warning.empty") : L10n.tr("bubble.title.warning.partial")
        case .handoff: return L10n.format("bubble.title.handoff", handoffCount)
        case .latest: return L10n.tr("bubble.title.latest")
        case .idle: return L10n.tr("bubble.title.idle")
        }
    }

    private var headerSubtitle: String {
        if appState.isLoading { return L10n.tr("bubble.subtitle.checking") }
        var parts: [String] = []
        if tone == .handoff {
            parts.append(L10n.tr("bubble.subtitle.handoff"))
        }
        if !appState.lastErrors.isEmpty && tone != .warning {
            parts.append(L10n.format("bubble.subtitle.failed", appState.lastErrors.count))
        }
        if let lastScan = appState.lastScanDate {
            parts.append(L10n.format("bubble.subtitle.last_scan", L10n.formatShortTime(lastScan)))
        } else if parts.isEmpty {
            parts.append(L10n.tr("bubble.subtitle.not_scanned"))
        }
        return parts.joined(separator: " · ")
    }

    private var toneColor: Color {
        switch tone {
        case .progress, .idle: return DesignSystem.Colors.textSecondary
        case .pending: return DesignSystem.Colors.accent
        case .warning: return DesignSystem.Colors.warning
        case .handoff: return DesignSystem.Colors.handoff
        case .latest: return DesignSystem.Colors.success
        }
    }

    private var toneSymbol: String {
        switch tone {
        case .progress: return "arrow.triangle.2.circlepath"
        case .pending: return "arrow.down.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .handoff: return "arrow.up.forward.app.fill"
        case .latest: return "checkmark.circle.fill"
        case .idle: return "clock"
        }
    }

    /// 决定气泡内容高度的摘要键，变化时强制 MenuBarPanelConfigurator 重新同步窗口高度
    private var panelContentKey: String {
        "\(appState.items.count)|\(appState.remainingCount)|\(appState.lastErrors.count)|\(appState.isLoading)|\(appState.isUpdatingAll)|\(handoffCount)|\(errorBannerHidden)|\(selfUpdate.availableRelease?.version ?? "")|\(languageManager.resolvedCode)"
    }

    // MARK: - Body

    public var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.m) {
            statusHeader

            if let release = selfUpdate.availableRelease {
                Button {
                    WindowManager.openOrFocusSettingsWindow(openWindow: openWindow)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        Text(L10n.format("bubble.self_update.available", release.version))
                            .font(DesignSystem.Typography.meta.weight(.semibold))
                            .foregroundStyle(DesignSystem.Colors.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(L10n.tr("bubble.self_update.action"))
                            .font(DesignSystem.Typography.meta.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .dsTintedCard(Color.accentColor, cornerRadius: 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if !appState.lastErrors.isEmpty && !appState.items.isEmpty && !errorBannerHidden {
                errorBanner
            }

            content

            footer
        }
        .padding(14)
        .frame(width: Self.panelWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack {
                MenuBarGlassBackdrop(appearance: appearanceManager.appearance)
                DesignSystem.Colors.canvas.opacity(0.62)
            }
            .ignoresSafeArea()
        }
        .background(
            MenuBarPanelConfigurator(
                appearance: appearanceManager.appearance,
                width: Self.panelWidth,
                contentKey: panelContentKey
            )
        )
        .clipped()
        .onChange(of: appState.lastErrors.count) { _, _ in
            // 新一轮出现错误时重新亮出横幅
            errorBannerHidden = false
        }
        .alert(L10n.tr("quit.alert.title"), isPresented: $appState.pendingQuitConfirmation) {
            Button(L10n.tr("quit.alert.confirm"), role: .destructive) {
                NSApplication.shared.terminate(nil)
            }
            Button(L10n.tr("common.cancel"), role: .cancel) {}
        } message: {
            Text(L10n.tr("quit.alert.message"))
        }
    }

    private var statusHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(toneColor.opacity(0.14))
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(toneColor.opacity(0.22), lineWidth: 0.5)
                if tone == .progress {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: toneSymbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(toneColor)
                }
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(headerTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(1)
                Text(headerSubtitle)
                    .font(DesignSystem.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                Task { await appState.reloadAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .symbolEffect(.rotate, options: .repeating, isActive: appState.isLoading && !reduceMotion)
                    .frame(width: 28, height: 28)
                    .background(
                        Circle().fill(isRefreshHovered ? DesignSystem.Colors.rowHoverBackground : DesignSystem.Colors.field)
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { isRefreshHovered = $0 }
            .disabled(appState.isLoading || appState.isUpdatingAll)
            .help(L10n.tr("common.scan_now"))
            .accessibilityLabel(L10n.tr("common.scan_now"))
        }
    }

    private var errorBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.warning)
            Text(L10n.format("bubble.error_banner", appState.lastErrors.count))
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                // 只收起横幅，不清空 lastErrors：顶栏结论仍按真实错误判断
                errorBannerHidden = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.tr("bubble.error_banner.close"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .dsTintedCard(DesignSystem.Colors.warning, cornerRadius: 9)
    }

    // MARK: - 列表区 / 空态 / 失败态

    @ViewBuilder
    private var content: some View {
        if appState.items.isEmpty {
            // 状态诚实性：全源失败 ≠ 全部最新。errors 非空时绝不显示绿色勾。
            if !appState.lastErrors.isEmpty {
                emptyPanel(
                    symbol: "exclamationmark.triangle.fill",
                    tint: DesignSystem.Colors.warning,
                    title: L10n.format("bubble.empty.failed.title", appState.lastErrors.count),
                    subtitle: L10n.tr("bubble.empty.failed.subtitle")
                )
            } else if !appState.canShowLatest {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(appState.isLoading ? L10n.tr("bubble.empty.loading") : L10n.tr("bubble.empty.waiting"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .dsCard(cornerRadius: 10)
            } else {
                emptyPanel(
                    symbol: "checkmark",
                    tint: DesignSystem.Colors.success,
                    title: L10n.tr("bubble.empty.latest.title"),
                    subtitle: L10n.tr("bubble.empty.latest.subtitle")
                )
            }
        } else {
            VStack(spacing: 0) {
                ForEach(Array(appState.items.prefix(5).enumerated()), id: \.element.id) { index, item in
                    if index > 0 { DSHairline(leadingInset: 42) }
                    MiniRowItem(item: item, appState: appState)
                }
                if appState.items.count > 5 {
                    DSHairline()
                    Button {
                        WindowManager.openOrFocusMainWindow(openWindow: openWindow)
                    } label: {
                        HStack(spacing: 4) {
                            Text(L10n.format("bubble.more_items", appState.items.count - 5))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .font(DesignSystem.Typography.meta.weight(.medium))
                        .foregroundStyle(DesignSystem.Colors.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .dsCard(cornerRadius: 10)
        }
    }

    private func emptyPanel(symbol: String, tint: Color, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.14))
                    .frame(width: 40, height: 40)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(DesignSystem.Typography.bodyBold)
                .foregroundStyle(DesignSystem.Colors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 12)
        .dsCard(cornerRadius: 10)
    }

    // MARK: - 底部

    /// 与主窗 ScanListView / AppState.updateAll 同一口径：只统计能一键完成的项目
    private var directUpdateCount: Int {
        appState.pendingItems.filter { ScanListView.canDirectUpdate($0) }.count
    }

    private var manualOnlyCount: Int {
        max(0, appState.pendingItems.count - directUpdateCount)
    }

    private var updateAllHelp: String {
        if directUpdateCount == 0 && manualOnlyCount > 0 { return L10n.tr("bubble.update_all.help.manual_only") }
        if directUpdateCount == 0 { return L10n.tr("bubble.update_all.help.none") }
        return L10n.format("bubble.update_all.help.count", directUpdateCount)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Button {
                Task { await appState.updateAll() }
            } label: {
                HStack(spacing: 6) {
                    if appState.isUpdatingAll {
                        ProgressView().controlSize(.mini).tint(.white)
                        if let prog = appState.updateAllProgress, prog.total > 0 {
                            Text(L10n.format("bubble.updating.progress", prog.current, prog.total)).monospacedDigit()
                        } else {
                            Text(L10n.tr("bubble.updating"))
                        }
                    } else {
                        Image(systemName: "arrow.down.circle.fill")
                        Text(directUpdateCount > 0 ? L10n.format("bubble.update_all.count", directUpdateCount) : L10n.tr("common.update_all"))
                            .monospacedDigit()
                    }
                }
            }
            .buttonStyle(BubblePrimaryButtonStyle())
            .disabled(directUpdateCount == 0 || appState.isUpdatingAll)
            .help(updateAllHelp)

            if !appState.isUpdatingAll, manualOnlyCount > 0 {
                Text(directUpdateCount == 0
                     ? L10n.format("bubble.manual_only.all", manualOnlyCount)
                     : L10n.format("bubble.manual_only.extra", manualOnlyCount))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }

            DSHairline()
                .padding(.top, 2)

            HStack(spacing: 4) {
                BubbleFooterButton(L10n.tr("bubble.footer.open_main"), systemImage: "macwindow") {
                    WindowManager.openOrFocusMainWindow(openWindow: openWindow)
                }
                BubbleFooterButton(L10n.tr("common.settings"), systemImage: "gearshape") {
                    WindowManager.openOrFocusSettingsWindow(openWindow: openWindow)
                }
                BubbleFooterButton(L10n.tr("common.quit"), systemImage: "power") {
                    requestQuit(appState: appState)
                }
            }
        }
    }
}

/// 气泡主按钮：全宽实心强调色胶囊（禁用时降为浅底，深浅模式均可读）
struct BubblePrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BubblePrimaryBody(configuration: configuration)
    }
}

private struct BubblePrimaryBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(DesignSystem.Typography.bodyBold)
            .lineLimit(1)
            .foregroundStyle(isEnabled ? Color.white : DesignSystem.Colors.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isEnabled ? Color.accentColor : DesignSystem.Colors.field)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isEnabled ? Color.white.opacity(0.18) : DesignSystem.Colors.cardStroke, lineWidth: 0.5)
            )
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

/// 气泡底部次级动作（图标 + 文字，hover 浅底，≥28pt 热区）
private struct BubbleFooterButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    @State private var isHovered: Bool = false

    init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .medium))
                Text(title)
                    .font(DesignSystem.Typography.meta.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isHovered ? DesignSystem.Colors.textPrimary : DesignSystem.Colors.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.control, style: .continuous)
                    .fill(isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// 菜单栏迷你行：22pt 图标 + 名称（优先截断）+ 等宽不折行版本 + 尾缀动作
private struct MiniRowItem: View {
    let item: UpdateItem
    @ObservedObject var appState: AppState

    @State private var isHovered: Bool = false

    private var status: AppState.ItemUpdateStatus {
        appState.updateStatuses[item.id] ?? .idle
    }

    private var matchedPath: String? {
        guard item.kind == .cask || item.kind == .mas || item.kind == .app else { return nil }
        return AppIconFinder.shared.findPath(for: item.name, externalId: item.externalId)
    }

    var body: some View {
        HStack(spacing: 10) {
            AppIconView(
                name: item.name,
                kind: item.kind,
                sourceId: item.providerId,
                path: matchedPath,
                size: 22
            )

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                // 长版本号允许压缩与中段截断，严禁撑破 360pt 菜单栏弹窗宽度
                DSVersionTransition(
                    current: item.currentVersion,
                    latest: item.latestVersion,
                    font: .system(size: 10, design: .monospaced),
                    latestFont: .system(size: 10, weight: .semibold, design: .monospaced),
                    compressIfNeeded: true
                )
                .help("\(item.currentVersion) → \(item.latestVersion ?? "?")")
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .layoutPriority(0)

            Spacer(minLength: 4)

            miniActionArea
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var miniActionArea: some View {
        if item.isSystemComponent {
            DSBadge(L10n.tr("status.system_component"), color: DesignSystem.Colors.systemBadge)
                .help(L10n.tr("bubble.badge.system.help"))
        } else if item.requiresLogin {
            DSBadge(neutral: L10n.tr("status.requires_login"))
                .help(L10n.tr("bubble.badge.login.help"))
        } else if item.needsSudo {
            DSBadge(L10n.tr("status.needs_sudo"), color: DesignSystem.Colors.warning)
                .help(L10n.tr("bubble.badge.sudo.help"))
        } else {
            switch status {
            case .idle:
                if SelfUpdateService.isSelfUpdateItem(item) {
                    Button(L10n.tr("common.update")) {
                        Task { await appState.update(item) }
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    .help(L10n.tr("scan.row.self_update.help"))
                } else if item.takesOverWithBrew {
                    Button(L10n.tr("common.update")) {
                        Task { await appState.update(item) }
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    .help(L10n.tr("bubble.row.adopt.help"))
                } else if item.providerId.lowercased() == "apps" {
                    let hasDownloadPage = !(item.infoURL ?? "").isEmpty
                    Button(hasDownloadPage ? L10n.tr("bubble.row.download_page") : L10n.tr("common.open")) {
                        Task { await appState.update(item) }
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    .help(hasDownloadPage ? L10n.tr("bubble.row.download_page.help") : L10n.tr("bubble.row.open.help"))
                } else {
                    Button(L10n.tr("common.update")) {
                        Task { await appState.update(item) }
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    .help(L10n.tr("bubble.row.update.help"))
                }

            case .updating:
                HStack(spacing: 4) {
                    ProgressView().controlSize(.mini)
                    if let start = appState.updateStartedAt[item.id] {
                        TimelineView(.periodic(from: start, by: 1)) { context in
                            let elapsed = Int(context.date.timeIntervalSince(start))
                            Text("\(elapsed)s")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(DesignSystem.Colors.textSecondary)
                                .monospacedDigit()
                        }
                    }
                }

            case .success(let newVersion):
                HStack(spacing: 3) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                    if let ver = newVersion ?? item.latestVersion {
                        Text(ver)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(DesignSystem.Colors.success)

            case .handoff(let message):
                // 中性交接态：不是「已更新」，只说明已交给应用 / 下载页
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up.forward.circle")
                        .font(.system(size: 11, weight: .semibold))
                    Text(message)
                        .font(DesignSystem.Typography.meta)
                        .lineLimit(1)
                        .frame(maxWidth: 84, alignment: .trailing)
                }
                .foregroundStyle(DesignSystem.Colors.handoff)
                .help(message)

            case .failure(let message):
                HStack(spacing: 6) {
                    Text(message)
                        .font(DesignSystem.RowMetrics.badgeFont)
                        .foregroundStyle(DesignSystem.Colors.error)
                        .lineLimit(1)
                        .frame(maxWidth: 64, alignment: .trailing)
                        .help(message)
                    Button(L10n.tr("common.retry")) {
                        Task { await appState.update(item) }
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                }
            }
        }
    }
}

/// 锁定外观的弹窗玻璃底材（防止 MenuBarExtra 首次打开时外层浅色窗口与深色内卡撕裂）
private struct MenuBarGlassBackdrop: NSViewRepresentable {
    let appearance: AppAppearance

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = appearance.nsAppearance
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        let desired = appearance.nsAppearance
        if nsView.appearance != desired {
            nsView.appearance = desired
            nsView.needsDisplay = true
        }
    }
}

/// 修复 macOS SwiftUI MenuBarExtra(.window) 首次弹出时尺寸/缩放异常与跳动：
/// 锁定宽度、禁用首次缩放动画、将 contentSize 与 intrinsic fittingSize 同步并保持顶边锚定在菜单栏下方。
struct MenuBarPanelConfigurator: NSViewRepresentable {
    let appearance: AppAppearance
    let width: CGFloat
    var contentKey: String = ""

    static func targetSize(fittingHeight: CGFloat, maxAvailableHeight: CGFloat, width: CGFloat) -> NSSize {
        let clampedMax = max(160, maxAvailableHeight)
        let height = min(clampedMax, max(120, ceil(fittingHeight)))
        return NSSize(width: width, height: height)
    }

    /// macOS 27 上 MenuBarExtraHostingView.fittingSize 恒返回 (0, 0)，
    /// 优先使用 SwiftUI 实际布局给内容视图（ConfiguringView）的 bounds.height；
    /// 仅当 bounds.height 尚未就绪时才回退到 contentView.fittingSize。
    static func preferredFittingHeight(contentFittingHeight: CGFloat, viewBoundsHeight: CGFloat) -> CGFloat {
        if viewBoundsHeight > 20 { return viewBoundsHeight }
        return contentFittingHeight
    }

    static func anchoredFrame(oldFrame: NSRect, targetSize: NSSize, visibleFrame: NSRect?) -> NSRect {
        var origin = NSPoint(
            x: oldFrame.origin.x,
            y: oldFrame.maxY - targetSize.height
        )
        if let visible = visibleFrame {
            if origin.x + targetSize.width > visible.maxX {
                origin.x = visible.maxX - targetSize.width
            }
            if origin.x < visible.minX {
                origin.x = visible.minX
            }
            if origin.y < visible.minY {
                origin.y = visible.minY
            }
            if origin.y + targetSize.height > visible.maxY {
                origin.y = visible.maxY - targetSize.height
            }
        }
        return NSRect(origin: origin, size: targetSize)
    }

    func makeNSView(context: Context) -> NSView {
        ConfiguringView(appearance: appearance, width: width, contentKey: contentKey)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? ConfiguringView else { return }
        let changed = view.appearanceSetting != appearance
            || view.panelWidth != width
            || view.contentKey != contentKey
        view.appearanceSetting = appearance
        view.panelWidth = width
        view.contentKey = contentKey
        if changed {
            view.scheduleSync()
        }
    }

    private final class ConfiguringView: NSView {
        var appearanceSetting: AppAppearance
        var panelWidth: CGFloat
        var contentKey: String
        private var isSyncing = false
        private var syncScheduled = false

        init(appearance: AppAppearance, width: CGFloat, contentKey: String) {
            self.appearanceSetting = appearance
            self.panelWidth = width
            self.contentKey = contentKey
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            // 最早时机同步外观，防止 MenuBarExtra 首次打开时外层玻璃仍以系统浅色绘制一帧
            if let newWindow, !AppearanceManager.isStatusBarWindow(newWindow) {
                let desired = appearanceSetting.nsAppearance
                newWindow.appearance = desired
                newWindow.contentView?.appearance = desired
                if newWindow.level == .popUpMenu {
                    newWindow.animationBehavior = .none
                }
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            syncWindow()
            scheduleSync()
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            scheduleSync()
        }

        override func layout() {
            super.layout()
            scheduleSync()
        }

        func scheduleSync() {
            guard !syncScheduled else { return }
            syncScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.syncScheduled = false
                self.syncWindow()
            }
        }

        private func syncWindow() {
            guard !isSyncing,
                  let window = self.window,
                  !AppearanceManager.isStatusBarWindow(window),
                  let contentView = window.contentView else {
                return
            }
            isSyncing = true
            defer { isSyncing = false }

            // 1. 外观仅作用于弹窗内容窗口，绝不污染顶部状态栏图标窗口
            let desiredAppearance = appearanceSetting.nsAppearance
            if window.appearance != desiredAppearance {
                window.appearance = desiredAppearance
                contentView.appearance = desiredAppearance
                window.viewsNeedDisplay = true
                window.displayIfNeeded()
                window.invalidateShadow()
            }

            // 2. 仅针对 MenuBarExtra 弹窗窗口禁用缩放动画与手动拉伸
            guard window.level == .popUpMenu else { return }
            if window.animationBehavior != .none {
                window.animationBehavior = .none
            }
            if window.styleMask.contains(.resizable) {
                window.styleMask.remove(.resizable)
            }
            if window.isMovable {
                window.isMovable = false
            }

            // 3. 先完成子树布局，优先读取 ConfiguringView 实际高度（兼容 macOS 27 下
            //    MenuBarExtraHostingView.fittingSize 恒为 0 且窗口不随 contentMinSize 下降收缩的缺陷），
            //    保持顶边锚定在菜单栏下缘，消除上下透明空白带。
            contentView.layoutSubtreeIfNeeded()
            let screenVisible = (window.screen ?? NSScreen.main)?.visibleFrame
            let maxHeight = screenVisible.map { $0.height - 24 } ?? 720
            let measuredHeight = MenuBarPanelConfigurator.preferredFittingHeight(
                contentFittingHeight: contentView.fittingSize.height,
                viewBoundsHeight: self.bounds.height
            )
            guard measuredHeight > 20 else { return }

            let target = MenuBarPanelConfigurator.targetSize(
                fittingHeight: measuredHeight,
                maxAvailableHeight: maxHeight,
                width: panelWidth
            )
            let currentSize = window.contentRect(forFrameRect: window.frame).size
            guard abs(currentSize.width - target.width) > 0.5 || abs(currentSize.height - target.height) > 0.5 else {
                return
            }

            let targetMin = NSSize(width: panelWidth, height: min(120, target.height))
            let targetMax = NSSize(width: panelWidth, height: max(160, maxHeight))
            if window.contentMinSize != targetMin {
                window.contentMinSize = targetMin
            }
            if window.contentMaxSize != targetMax {
                window.contentMaxSize = targetMax
            }

            let targetFrameSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: target)).size
            let newFrame = MenuBarPanelConfigurator.anchoredFrame(
                oldFrame: window.frame,
                targetSize: targetFrameSize,
                visibleFrame: window.isVisible ? screenVisible : nil
            )
            window.setFrame(newFrame, display: true, animate: false)
            window.invalidateShadow()
        }
    }
}
