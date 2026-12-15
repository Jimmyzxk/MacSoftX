import SwiftUI
import AppKit

/// 软件详情独立浮窗（默认 380×520）
/// 严格遵循 docs/08 §6.6 状态诚实性：废弃「受管/游离」用词，不声称任何未经核验的「已是最新」
public struct DetailFloatingView: View {
    @ObservedObject public var appState: AppState
    @State private var copiedPath: Bool = false
    @State private var copiedName: Bool = false

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        Group {
            if let payload = appState.pendingDetail {
                ScrollView {
                    VStack(alignment: .leading, spacing: DesignSystem.Spacing.l) {
                        switch payload {
                        case .scan(let item):
                            scanDetailContent(item: item)
                        case .inventory(let item):
                            inventoryDetailContent(item: item)
                        }
                    }
                    .padding(DesignSystem.Spacing.xl)
                }
            } else {
                emptyGuidanceView
            }
        }
        .frame(minWidth: 360, idealWidth: 380, maxWidth: 440, minHeight: 480, idealHeight: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            DispatchQueue.main.async {
                if let window = NSApp.windows.first(where: { $0.title == "详情" }) {
                    WindowManager.centerDetailWindowRelativeToMainWindow(detailWindow: window)
                }
            }
        }
        .onChange(of: appState.pendingDetail) { _, _ in
            copiedPath = false
            copiedName = false
            DispatchQueue.main.async {
                if let window = NSApp.windows.first(where: { $0.title == "详情" }) {
                    WindowManager.centerDetailWindowRelativeToMainWindow(detailWindow: window)
                }
            }
        }
    }

    // MARK: - 扫描待更新软件详情
    @ViewBuilder
    private func scanDetailContent(item: UpdateItem) -> some View {
        // 头部：72pt 大图标 + 名称 + 来源徽章
        headerView(
            name: item.name,
            kind: item.kind,
            softwareKind: nil,
            sourceId: item.providerId,
            sourceDisplayName: EcosystemTheme.displayName(for: item.providerId),
            path: matchedAppPath(for: item),
            isManualInstall: false
        )

        DSHairline()

        // 版本信息（当前 → 最新，有更新时高亮，等宽禁折行）
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.s) {
            Text("版本升级")
                .font(DesignSystem.Typography.meta.weight(.semibold))
                .foregroundStyle(DesignSystem.Colors.textSecondary)

            HStack(spacing: DesignSystem.Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("当前版本")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                    Text(item.currentVersion)
                        .font(DesignSystem.Typography.version)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.accent)
                    .padding(.horizontal, 4)

                VStack(alignment: .leading, spacing: 2) {
                    Text("最新可用")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                    Text(item.latestVersion ?? "?")
                        .font(DesignSystem.Typography.versionMedium)
                        .foregroundStyle(DesignSystem.Colors.accent)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 4)

                if item.isSystemComponent {
                    DSBadge("系统组件", color: DesignSystem.Colors.systemBadge)
                } else {
                    DSBadge("待更新", color: DesignSystem.Colors.accent)
                }
            }
            .padding(DesignSystem.Spacing.m)
            .background(
                RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                    .fill(DesignSystem.Colors.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                    .strokeBorder(DesignSystem.Colors.hairline, lineWidth: 0.5)
            )
        }

        // 路径卡片（等宽 11pt + 复制按钮）
        if let path = matchedAppPath(for: item) {
            pathCardView(path: path)
        }

        DSHairline()

        // 操作按钮组：主操作独占一行，次要操作并排平分宽度，避免三按钮纵向堆叠
        VStack(spacing: DesignSystem.Spacing.s) {
            scanActionButtons(item: item)

            secondaryActionRow(name: item.name, path: matchedAppPath(for: item))
        }
    }

    // MARK: - 清单软件详情（诚实陈述，不声称更新结论）
    @ViewBuilder
    private func inventoryDetailContent(item: InventoryItem) -> some View {
        // 头部：72pt 大图标 + 名称 + 来源徽章（若是手动安装则展示「手动安装」徽章，来源本身即表达管辖）
        headerView(
            name: item.name,
            kind: nil,
            softwareKind: item.kind,
            sourceId: item.sourceId,
            sourceDisplayName: item.sourceDisplayName,
            path: item.path,
            isManualInstall: item.status == .unmanaged
        )

        DSHairline()

        // 已安装版本卡片（诚实陈述事实，不声称已是最新）
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.s) {
            Text("安装信息")
                .font(DesignSystem.Typography.meta.weight(.semibold))
                .foregroundStyle(DesignSystem.Colors.textSecondary)

            HStack(spacing: DesignSystem.Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已安装版本")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                    Text(item.version)
                        .font(DesignSystem.Typography.versionMedium)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 4)

                DSBadge(
                    neutral: item.kind == .app ? "应用" : "命令行",
                    systemImage: item.kind == .app ? "app.fill" : "terminal.fill"
                )
            }
            .padding(DesignSystem.Spacing.m)
            .background(
                RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                    .fill(DesignSystem.Colors.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                    .strokeBorder(DesignSystem.Colors.hairline, lineWidth: 0.5)
            )
        }

        // 路径卡片
        if let path = item.path {
            pathCardView(path: path)
        }

        DSHairline()

        // 操作按钮组（主操作全宽，次要操作并排）
        VStack(spacing: DesignSystem.Spacing.s) {
            // 若经 cask 检测出可更新，优先展示主色「打开下载页」
            if let caskItem = appState.items.first(where: { $0.externalId == item.path && $0.infoURL != nil }), let infoURL = caskItem.infoURL, let url = URL(string: infoURL) {
                VStack(spacing: 6) {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("打开下载页", systemImage: "arrow.up.forward.app")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .help(infoURL)
                    Text("检测到新版本 \(caskItem.latestVersion ?? "")，点击打开下载页")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            } else if item.status == .unmanaged {
                VStack(spacing: 6) {
                    Button {
                        if let path = item.path {
                            NSWorkspace.shared.open(URL(fileURLWithPath: path))
                        }
                    } label: {
                        Label("启动并检查更新", systemImage: "arrow.up.forward.app")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .help("此类应用由自身携带的更新器管理，Macsoft X 无法代查更新")

                    Text("此类应用由自身携带的更新器管理，Macsoft X 无法代查更新")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            }

            secondaryActionRow(name: item.name, path: item.path)
        }
    }

    // MARK: - 次要操作并排区（Finder + 复制名称，始终平分宽度）
    private func secondaryActionRow(name: String, path: String?) -> some View {
        HStack(spacing: DesignSystem.Spacing.s) {
            if let path {
                Button {
                    NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
                } label: {
                    Label("在 Finder 中显示", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(name, forType: .string)
                copiedName = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    copiedName = false
                }
            } label: {
                Label(copiedName ? "已复制" : "复制名称", systemImage: copiedName ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
        }
    }

    // MARK: - 通用头部
    private func headerView(
        name: String,
        kind: Kind?,
        softwareKind: SoftwareKind?,
        sourceId: String,
        sourceDisplayName: String,
        path: String?,
        isManualInstall: Bool
    ) -> some View {
        HStack(spacing: DesignSystem.Spacing.l) {
            AppIconView(
                name: name,
                kind: kind,
                softwareKind: softwareKind,
                sourceId: sourceId,
                path: path,
                size: 64
            )

            VStack(alignment: .leading, spacing: 6) {
                Text(name)
                    .font(DesignSystem.Typography.pageTitle)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)

                HStack(spacing: 6) {
                    DSBadge(neutral: sourceDisplayName, dotColor: EcosystemTheme.color(for: sourceId))

                    if isManualInstall {
                        DSBadge("手动安装", color: DesignSystem.Colors.warning)
                    }
                }
            }
        }
    }

    // MARK: - 路径卡片
    private func pathCardView(path: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("文件路径")
                    .font(DesignSystem.Typography.meta.weight(.semibold))
                    .foregroundStyle(DesignSystem.Colors.textSecondary)

                Spacer()

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(path, forType: .string)
                    copiedPath = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedPath = false
                    }
                } label: {
                    Label(copiedPath ? "已复制" : "复制", systemImage: copiedPath ? "checkmark" : "doc.on.doc")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(copiedPath ? DesignSystem.Colors.success : DesignSystem.Colors.textSecondary)
                }
                .buttonStyle(.borderless)
            }

            Text(path)
                .font(DesignSystem.Typography.version)
                .foregroundStyle(DesignSystem.Colors.textPrimary)
                .lineLimit(3)
                .truncationMode(.middle)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                        .fill(DesignSystem.Colors.cardBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                        .strokeBorder(DesignSystem.Colors.hairline, lineWidth: 0.5)
                )
        }
    }

    // MARK: - 扫描更新操作组
    @ViewBuilder
    private func scanActionButtons(item: UpdateItem) -> some View {
        let status = appState.updateStatuses[item.id] ?? .idle

        if item.isSystemComponent {
            HStack {
                Spacer()
                Text("macOS 自带组件，随系统更新")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.systemBadge)
                Spacer()
            }
            .padding(.vertical, 6)
        } else if item.requiresLogin {
            HStack {
                Spacer()
                Text("需登录账户后方可在 App Store 更新")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                Spacer()
            }
            .padding(.vertical, 6)
        } else if item.needsSudo {
            HStack {
                Spacer()
                Text("需要管理员提权，请在终端中使用 sudo 更新")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.warning)
                Spacer()
            }
            .padding(.vertical, 6)
        } else {
            switch status {
            case .idle:
                if let token = item.caskToken, !token.isEmpty {
                    VStack(spacing: DesignSystem.Spacing.s) {
                        Button {
                            Task { await appState.update(item) }
                        } label: {
                            Label("更新", systemImage: "arrow.triangle.2.circlepath")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                        .help("通过 Homebrew 下载并安装新版本，应用会先退出，更新后由 Homebrew 接管管理")
                        if let infoURL = item.infoURL, let url = URL(string: infoURL) {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Label("打开下载页", systemImage: "arrow.up.forward.app")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .help(infoURL)
                        }
                    }
                } else if let infoURL = item.infoURL, !infoURL.isEmpty {
                    VStack(spacing: 6) {
                        Button {
                            Task { await appState.update(item) }
                        } label: {
                            Label("打开下载页", systemImage: "arrow.up.forward.app")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                        .help(infoURL)
                        if let latest = item.latestVersion {
                            Text("检测到新版本 \(latest)")
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.textSecondary)
                        }
                    }
                } else if item.providerId.lowercased() == "apps" {
                    Button {
                        Task { await appState.update(item) }
                    } label: {
                        Label("启动并检查更新", systemImage: "arrow.up.forward.app")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .help("将启动该应用并触发其内置更新检查")
                } else {
                    Button {
                        Task { await appState.update(item) }
                    } label: {
                        Label("更新", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                }

            case .updating:
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.s) {
                    Text("正在更新 \(item.name)…")
                        .font(DesignSystem.Typography.bodyMedium)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)

                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(DesignSystem.Colors.accent)

                    HStack(spacing: 6) {
                        DSVersionTransition(
                            current: item.currentVersion,
                            latest: item.latestVersion ?? "?"
                        )
                        Spacer()
                        if let start = appState.updateStartedAt[item.id] {
                            TimelineView(.periodic(from: start, by: 1)) { context in
                                let elapsed = Int(context.date.timeIntervalSince(start))
                                Text("已进行 \(elapsed)s")
                                    .font(DesignSystem.Typography.meta)
                                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                                    .monospacedDigit()
                            }
                        }
                    }

                    Text(
                        (item.caskToken != nil && !(item.caskToken?.isEmpty ?? true))
                            ? "通过 Homebrew 下载中，完成后由 Homebrew 接管后续更新"
                            : "正在通过 \(EcosystemTheme.displayName(for: item.providerId)) 执行更新…"
                    )
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                }
                .padding(DesignSystem.Spacing.m)
                .background(
                    RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                        .fill(DesignSystem.Colors.cardBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                        .strokeBorder(DesignSystem.Colors.hairline, lineWidth: 0.5)
                )

            case .success(let newVersion):
                VStack(spacing: DesignSystem.Spacing.s) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(DesignSystem.Colors.success)
                        .symbolEffect(.bounce, value: newVersion ?? item.latestVersion)
                    if let ver = newVersion ?? item.latestVersion {
                        Text("已更新 → \(ver)")
                            .font(DesignSystem.Typography.versionMedium)
                            .foregroundStyle(DesignSystem.Colors.success)
                            .lineLimit(1)
                    } else {
                        Text("已更新")
                            .font(DesignSystem.Typography.bodyMedium)
                            .foregroundStyle(DesignSystem.Colors.success)
                    }
                    if let token = item.caskToken, !token.isEmpty {
                        Text("已由 Homebrew 接管后续更新")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSystem.Spacing.s)

            case .handoff(let message):
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.forward.circle")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                    Text(message)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSystem.Spacing.s)

            case .failure(let msg):
                VStack(spacing: DesignSystem.Spacing.s) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(DesignSystem.Colors.error)
                    Text(msg)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.error)
                        .lineLimit(3)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)

                    Button {
                        Task { await appState.update(item) }
                    } label: {
                        Label("重试", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                }
                .padding(.vertical, DesignSystem.Spacing.xs)
            }
        }
    }

    // MARK: - 空态引导
    private var emptyGuidanceView: some View {
        DSEmptyStateView(
            style: .neutral(systemImage: "info.circle"),
            title: "未选择软件",
            subtitle: "在主窗列表中单击或双击任意软件，即可在此查看完整的版本与路径信息"
        )
    }

    private func matchedAppPath(for item: UpdateItem) -> String? {
        // externalId 对 apps 来源是应用路径（如 /Applications/Foo.app），不是 bundleId，
        // 直接喂给 urlForApplication(withBundleIdentifier:) 永远返回 nil。
        if let externalId = item.externalId,
           externalId.hasSuffix(".app"),
           FileManager.default.fileExists(atPath: externalId) {
            return externalId
        }
        let appDirs = ["/Applications", (NSHomeDirectory() as NSString).appendingPathComponent("Applications")]
        for dir in appDirs {
            let direct = (dir as NSString).appendingPathComponent("\(item.name).app")
            if FileManager.default.fileExists(atPath: direct) { return direct }
        }
        return nil
    }
}
