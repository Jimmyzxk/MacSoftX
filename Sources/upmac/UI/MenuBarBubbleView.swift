import SwiftUI
import AppKit

/// 菜单栏玻璃气泡迷你面板（.menuBarExtraStyle(.window)）
/// 参考 Raycast/iStat Menus 信息层级：顶部紧凑状态行 + 列表 32pt 行 + 全宽主按钮
public struct MenuBarBubbleView: View {
    @ObservedObject var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isRefreshHovered: Bool = false

    public init(appState: AppState) {
        self.appState = appState
    }

    private var headerTitle: String {
        if appState.isLoading && appState.items.isEmpty {
            return "正在扫描…"
        }
        if appState.items.isEmpty && !appState.lastErrors.isEmpty {
            return "本次扫描未完成"
        }
        if appState.remainingCount == 0 {
            return appState.canShowLatest ? "已是最新" : "尚未完成扫描"
        }
        return "\(appState.remainingCount) 项待更新"
    }

    public var body: some View {
        VStack(spacing: DesignSystem.Spacing.m) {
            // MARK: - 顶部紧凑状态行：左状态标题（诚实区分无更新/扫描失败）右时间 + 刷新钮
            HStack(alignment: .center, spacing: DesignSystem.Spacing.s) {
                Text(headerTitle)
                    .font(DesignSystem.Typography.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(DesignSystem.Colors.textPrimary)

                Spacer(minLength: 4)

                if appState.isLoading {
                    Text("扫描中…")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                } else if let lastScan = appState.lastScanDate {
                    Text("上次扫描 \(lastScan.formatted(date: .omitted, time: .shortened))")
                        .font(DesignSystem.Typography.meta)
                        .monospacedDigit()
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                }

                Button {
                    Task { await appState.reloadAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(DesignSystem.Typography.meta.weight(.medium))
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .symbolEffect(.rotate, options: .repeating, isActive: appState.isLoading && !reduceMotion)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: DesignSystem.RowMetrics.badgeCornerRadius)
                                .fill(isRefreshHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isRefreshHovered = $0 }
                .disabled(appState.isLoading || appState.isUpdatingAll)
                .help("立即扫描")
                .accessibilityLabel("立即扫描")
            }

            DSHairline()

            // MARK: - 列表区 / 空态 / 失败态
            if appState.items.isEmpty {
                // 状态诚实性：全源失败 ≠ 全部最新。errors 非空时绝不显示绿色勾。
                if !appState.lastErrors.isEmpty {
                    VStack(spacing: DesignSystem.Spacing.s) {
                        ZStack {
                            Circle()
                                .fill(DesignSystem.Colors.warning.opacity(0.15))
                                .frame(width: 36, height: 36)
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(DesignSystem.Colors.warning)
                        }
                        Text("\(appState.lastErrors.count) 个来源获取失败，请检查网络或对应工具")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DesignSystem.Spacing.m)
                } else if !appState.canShowLatest {
                    ProgressView().controlSize(.small)
                } else {
                    // docs/09 §5：绿勾与顶栏「已是最新 / 上次扫描」不重复堆叠文字
                    VStack(spacing: DesignSystem.Spacing.s) {
                        ZStack {
                            Circle()
                                .fill(DesignSystem.Colors.success.opacity(0.14))
                                .frame(width: 36, height: 36)
                            Image(systemName: "checkmark")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(DesignSystem.Colors.success)
                        }
                        Text("所有软件均已更新至最新版本")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DesignSystem.Spacing.m)
                }
            } else {
                VStack(spacing: DesignSystem.Spacing.rowSpacing) {
                    ForEach(appState.items.prefix(5)) { item in
                        MiniRowItem(item: item, appState: appState)
                    }
                    if appState.items.count > 5 {
                        Button {
                            WindowManager.openOrFocusMainWindow(openWindow: openWindow)
                        } label: {
                            Text("还有 \(appState.items.count - 5) 项，点击打开主窗查看")
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.textTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DesignSystem.Spacing.xs)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            DSHairline()

            // MARK: - 底部：主按钮全宽 + 次排三个均匀文字钮（带 hover 底块与充足热区）
            VStack(spacing: DesignSystem.Spacing.s) {
                Button {
                    Task { await appState.updateAll() }
                } label: {
                    if appState.isUpdatingAll {
                        HStack(spacing: 5) {
                            ProgressView().controlSize(.mini)
                            if let prog = appState.updateAllProgress, prog.total > 0 {
                                Text("更新中 \(prog.current)/\(prog.total)…")
                                    .monospacedDigit()
                            } else {
                                Text("更新中…")
                            }
                        }
                        .font(DesignSystem.Typography.bodyMedium)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                    } else {
                        Text("全部更新")
                            .font(DesignSystem.Typography.bodyMedium)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignSystem.Colors.accent)
                .disabled(appState.remainingCount == 0 || appState.isUpdatingAll)

                HStack(spacing: DesignSystem.Spacing.xs) {
                    BubbleFooterButton("打开主窗") {
                        WindowManager.openOrFocusMainWindow(openWindow: openWindow)
                    }
                    BubbleFooterButton("设置") {
                        WindowManager.openOrFocusSettingsWindow(openWindow: openWindow)
                    }
                    BubbleFooterButton("退出") {
                        requestQuit(appState: appState)
                    }
                }
            }
        }
        .padding(DesignSystem.Spacing.l)
        .frame(width: 348)
        .alert("有更新正在进行", isPresented: $appState.pendingQuitConfirmation) {
            Button("仍然退出", role: .destructive) {
                NSApplication.shared.terminate(nil)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出将中断正在进行的更新。确定要退出吗？")
        }
    }
}

/// 气泡底部轻量文字钮（带 hover 反馈与 ≥26pt 热区，去灰底凸起）
private struct BubbleFooterButton: View {
    let title: String
    let action: () -> Void
    @State private var isHovered: Bool = false

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(isHovered ? DesignSystem.Colors.textPrimary : DesignSystem.Colors.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                        .fill(isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// 菜单栏迷你行：20pt 图标 + 名称（优先截断）+ 等宽不折行版本胶囊 + 尾缀动作，悬停显浅底
private struct MiniRowItem: View {
    let item: UpdateItem
    @ObservedObject var appState: AppState

    @State private var isHovered: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var status: AppState.ItemUpdateStatus {
        appState.updateStatuses[item.id] ?? .idle
    }

    private var matchedPath: String? {
        guard item.kind == .cask || item.kind == .mas || item.kind == .app else { return nil }
        return AppIconFinder.shared.findPath(for: item.name, externalId: item.externalId)
    }

    var body: some View {
        HStack(spacing: DesignSystem.Spacing.s) {
            AppIconView(
                name: item.name,
                kind: item.kind,
                sourceId: item.providerId,
                path: matchedPath,
                size: 20
            )

            Text(item.name)
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundStyle(DesignSystem.Colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(0)

            Spacer(minLength: 4)

            // 版本变迁等宽禁折行：横向紧张时始终截断名称而非版本号
            HStack(spacing: 2) {
                Text(item.currentVersion)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .lineLimit(1)
                if let latest = item.latestVersion {
                    Text("→")
                        .font(.system(size: 9))
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                        .lineLimit(1)
                    Text(latest)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(DesignSystem.Colors.subtleFill, in: RoundedRectangle(cornerRadius: DesignSystem.RowMetrics.badgeCornerRadius))

            miniActionArea
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
        .padding(.horizontal, DesignSystem.Spacing.s)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                .fill(isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var miniActionArea: some View {
        if item.isSystemComponent {
            DSBadge("系统组件", color: DesignSystem.Colors.systemBadge)
                .help("macOS 自带组件，随系统更新")
        } else if item.requiresLogin {
            DSBadge(neutral: "需登录")
                .help("需要登录账户后方可更新")
        } else if item.needsSudo {
            DSBadge("需管理员", color: DesignSystem.Colors.warning)
                .help("需要管理员提权，请在终端中使用 sudo 命令执行更新")
        } else {
            switch status {
            case .idle:
                if let token = item.caskToken, !token.isEmpty {
                    Button("更新") {
                        Task { await appState.update(item) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("通过 Homebrew 下载并安装新版本，应用会先退出，更新后由 Homebrew 接管管理")
                } else if item.providerId.lowercased() == "apps" {
                    Button("更新") {
                        Task { await appState.update(item) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("将启动该应用并触发其内置更新检查")
                } else {
                    Button("更新") {
                        Task { await appState.update(item) }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                    .tint(DesignSystem.Colors.accent)
                    .help("立即更新")
                }

            case .updating:
                HStack(spacing: 4) {
                    ProgressView().controlSize(.mini)
                    if let start = appState.updateStartedAt[item.id] {
                        TimelineView(.periodic(from: start, by: 1)) { context in
                            let elapsed = Int(context.date.timeIntervalSince(start))
                            Text("\(elapsed)s")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(DesignSystem.Colors.textTertiary)
                                .monospacedDigit()
                        }
                    }
                }

            case .success(let newVersion):
                HStack(spacing: 3) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.success)
                    if let ver = newVersion ?? item.latestVersion {
                        Text(ver)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(DesignSystem.Colors.success)
                            .lineLimit(1)
                    }
                }

            case .handoff(let message):
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up.forward.circle")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                    Text(message)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: 72, alignment: .trailing)
                }

            case .failure(let message):
                HStack(spacing: 4) {
                    Text(message)
                        .font(DesignSystem.RowMetrics.badgeFont)
                        .foregroundStyle(DesignSystem.Colors.error)
                        .lineLimit(1)
                        .frame(maxWidth: 64, alignment: .trailing)
                    Button("重试") {
                        Task { await appState.update(item) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }
    }
}
