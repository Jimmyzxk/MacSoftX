import SwiftUI
import AppKit

/// 右侧内联 Inspector：替代旧的独立「详情」浮窗，不再遮挡主窗口。
/// 状态诚实性：
/// - 交接（handoff）是中性靛蓝说明，绝不写成「已更新」；
/// - 清单软件只陈述事实（已安装版本 / 来源），不声称「已是最新」；
/// - 命令只读展示 + 复制，永远不会被拼接成 shell 执行。
public struct SoftwareInspectorView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var languageManager = LanguageManager.shared
    let inventoryService: InventoryService?
    let payload: AppState.DetailPayload
    let onClose: (() -> Void)?

    @State private var copiedPath = false
    @State private var copiedName = false
    @State private var copiedCommand = false

    // Homebrew 主动接管状态（支持 --adopt 原地接管 与 --force 覆盖安装）
    private enum CaskLookupState: Equatable {
        case idle, loading, matched(CaskMatch), notFound, failed(String)
    }
    @State private var caskLookupState: CaskLookupState = .idle
    @State private var loadedLookupKey: String = ""
    @State private var selectedInstallMode: CaskInstallMode = .adopt
    @State private var isAdopting = false
    @State private var adoptionOutcome: (path: String, result: UpdateResult)? = nil
    @State private var scanAdoptMessage: String? = nil

    public init(
        appState: AppState,
        inventoryService: InventoryService? = nil,
        payload: AppState.DetailPayload,
        onClose: (() -> Void)? = nil
    ) {
        self.appState = appState
        self.inventoryService = inventoryService
        self.payload = payload
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch payload {
                    case .scan(let item):
                        scanContent(item)
                    case .inventory(let item):
                        inventoryContent(item)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, DesignSystem.Spacing.scrollBottomInset)
            }
        }
        .background(InspectorBackground())
        .clipped()
        .overlay(alignment: .leading) {
            Rectangle().fill(DesignSystem.Colors.hairline).frame(width: 0.5)
        }
        .onChange(of: payload) { oldValue, newValue in
            copiedPath = false
            copiedName = false
            copiedCommand = false
            scanAdoptMessage = nil
            let newPath = Self.payloadPath(newValue)
            if newPath == nil || newPath != adoptionOutcome?.path {
                adoptionOutcome = nil
            }
            if Self.payloadPath(oldValue) != newPath {
                caskLookupState = .idle
                loadedLookupKey = ""
                isAdopting = false
            }
        }
        .task(id: inventoryLookupTaskKey) {
            await loadCaskCandidateIfNeeded()
        }
    }

    private static func payloadPath(_ p: AppState.DetailPayload) -> String? {
        switch p {
        case .scan(let item): return item.externalId
        case .inventory(let item): return item.path
        }
    }

    private var inventoryLookupTaskKey: String {
        guard case .inventory(let item) = payload,
              item.status == .unmanaged,
              item.kind == .app,
              let path = item.path else {
            return ""
        }
        return "\(item.id)|\(path)"
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack {
            Text(L10n.tr("inspector.title"))
                .font(DesignSystem.Typography.groupLabel)
                .foregroundStyle(DesignSystem.Colors.textTertiary)
            Spacer()
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(DesignSystem.Colors.subtleFill))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(L10n.tr("inspector.close.help"))
                .accessibilityLabel(L10n.tr("inspector.close.a11y"))
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 44)
    }

    // MARK: - 待更新软件

    @ViewBuilder
    private func scanContent(_ item: UpdateItem) -> some View {
        let path = Self.matchedAppPath(for: item)
        hero(
            name: item.name,
            kind: item.kind,
            softwareKind: nil,
            sourceId: item.providerId,
            sourceName: EcosystemTheme.displayName(for: item.providerId),
            path: path,
            badges: scanBadges(item)
        )

        versionCard(item)

        scanActionCard(item)

        commandCard(UpgradeCommandHint.text(for: item))

        if let path {
            pathCard(path)
        }

        secondaryActions(name: item.name, path: path)

        ignoreMenu(item)
    }

    private func scanBadges(_ item: UpdateItem) -> [InspectorBadge] {
        var badges: [InspectorBadge] = []
        if item.isSystemComponent { badges.append(InspectorBadge(text: L10n.tr("status.system_component"), color: DesignSystem.Colors.systemBadge)) }
        if item.needsSudo { badges.append(InspectorBadge(text: L10n.tr("status.needs_sudo"), color: DesignSystem.Colors.warning)) }
        if item.requiresLogin { badges.append(InspectorBadge(text: L10n.tr("status.requires_login"), color: DesignSystem.Colors.warning)) }
        if let bump = VersionBump.between(item.currentVersion, item.latestVersion), bump != .patch {
            badges.append(InspectorBadge(text: bump.label, color: bump.color))
        }
        return badges
    }

    private func versionCard(_ item: UpdateItem) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("inspector.current"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                    Text(item.currentVersion)
                        .font(.system(size: 15, weight: .medium, design: .monospaced))
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .fixedSize()
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.accentColor.opacity(0.12)))
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(L10n.tr("inspector.latest"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                    Text(item.latestVersion ?? L10n.tr("common.unknown"))
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                        .foregroundStyle(item.latestVersion == nil ? DesignSystem.Colors.textTertiary : Color.accentColor)
                        .fixedSize()
                }
            }
            .padding(14)

            // 超长版本号改用两行栈式展示，避免横向裁切或挤压箭头
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n.tr("inspector.current"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                    Spacer(minLength: 8)
                    Text(item.currentVersion)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(item.currentVersion)
                }
                DSHairline()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n.tr("inspector.latest"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                    Spacer(minLength: 8)
                    Text(item.latestVersion ?? L10n.tr("common.unknown"))
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(item.latestVersion == nil ? DesignSystem.Colors.textTertiary : Color.accentColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(item.latestVersion ?? L10n.tr("common.unknown"))
                }
            }
            .padding(14)
        }
        .dsCard(cornerRadius: 12)
    }

    // MARK: - 主操作卡（按状态诚实呈现）

    @ViewBuilder
    private func scanActionCard(_ item: UpdateItem) -> some View {
        let status = appState.updateStatuses[item.id] ?? .idle
        let busyElsewhere = appState.isUpdatingAll
            || appState.updateStatuses.contains { $0.key != item.id && $0.value == .updating }

        if item.isSystemComponent {
            noteCard(symbol: "apple.logo", tint: DesignSystem.Colors.systemBadge,
                     title: L10n.tr("inspector.system.title"), detail: L10n.tr("inspector.system.detail"))
        } else if item.requiresLogin {
            noteCard(symbol: "person.crop.circle.badge.exclamationmark", tint: DesignSystem.Colors.warning,
                     title: L10n.tr("inspector.login.title"), detail: L10n.tr("inspector.login.detail"))
        } else if item.needsSudo {
            noteCard(symbol: "lock.fill", tint: DesignSystem.Colors.warning,
                     title: L10n.tr("inspector.sudo.title"), detail: L10n.tr("inspector.sudo.detail"))
        } else {
            switch status {
            case .idle:
                VStack(spacing: 8) {
                    Button {
                        Task { await appState.update(item) }
                    } label: {
                        Label(primaryActionTitle(item), systemImage: primaryActionSymbol(item))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(InspectorPrimaryButtonStyle())
                    .disabled(busyElsewhere)
                    .help(primaryActionHelp(item))

                    if item.takesOverWithBrew, !SelfUpdateService.isSelfUpdateItem(item), let token = item.caskToken {
                        Button {
                            Task { await tryAdoptScanItem(item, token: token) }
                        } label: {
                            HStack(spacing: 5) {
                                if isAdopting {
                                    ProgressView().controlSize(.mini)
                                    Text(L10n.tr("inspector.adopting"))
                                } else {
                                    Label(L10n.tr("inspector.adopt_button"), systemImage: "shippingbox")
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(InspectorSecondaryButtonStyle())
                        .disabled(busyElsewhere || isAdopting)
                        .help(L10n.tr("inspector.adopt_help"))
                    }

                    if item.takesOverWithBrew, !SelfUpdateService.isSelfUpdateItem(item), let infoURL = item.infoURL, let url = URL(string: infoURL) {
                        Button {
                            NSWorkspace.shared.open(url)
                        } label: {
                            Label(L10n.tr("inspector.open_download_page"), systemImage: "safari")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(InspectorSecondaryButtonStyle())
                        .help(infoURL)
                    }

                    if let scanAdoptMessage {
                        Text(scanAdoptMessage)
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if busyElsewhere {
                        Text(L10n.tr("inspector.busy_note"))
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                    } else if SelfUpdateService.isSelfUpdateItem(item) {
                        Text(L10n.tr("inspector.self_update.note"))
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                            .multilineTextAlignment(.center)
                    } else if item.takesOverWithBrew {
                        Text(L10n.tr("inspector.force_note"))
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                            .multilineTextAlignment(.center)
                    }
                }

            case .updating:
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L10n.tr("scan.updating"))
                            .font(DesignSystem.Typography.bodyBold)
                            .foregroundStyle(DesignSystem.Colors.textPrimary)
                        Spacer()
                        if let start = appState.updateStartedAt[item.id] {
                            TimelineView(.periodic(from: start, by: 1)) { context in
                                Text("\(Int(context.date.timeIntervalSince(start)))s")
                                    .font(DesignSystem.Typography.number)
                                    .monospacedDigit()
                                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                            }
                        }
                    }
                    IndeterminateBar().frame(height: 4)
                    Text(item.progressMessage)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                }
                .padding(14)
                .dsTintedCard(Color.accentColor, cornerRadius: 12)

            case .success(let newVersion):
                noteCard(
                    symbol: "checkmark.circle.fill",
                    tint: DesignSystem.Colors.success,
                    title: (newVersion ?? item.latestVersion).map { L10n.format("scan.row.updated_to", $0) } ?? L10n.tr("scan.row.updated"),
                    detail: item.takesOverWithBrew ? L10n.tr("inspector.updated_detail.adopt") : L10n.tr("inspector.updated_detail.done")
                )

            case .handoff(let message):
                // 中性交接：不是「已更新」，只说明已交给外部完成
                noteCard(symbol: "arrow.up.forward.circle.fill", tint: DesignSystem.Colors.handoff,
                         title: L10n.tr("inspector.handoff.title"), detail: message)

            case .failure(let message):
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "xmark.octagon.fill")
                            .foregroundStyle(DesignSystem.Colors.error)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L10n.tr("inspector.update_failed"))
                                .font(DesignSystem.Typography.bodyBold)
                                .foregroundStyle(DesignSystem.Colors.textPrimary)
                            Text(message)
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.textSecondary)
                                .lineLimit(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button {
                        Task { await appState.update(item) }
                    } label: {
                        Label(L10n.tr("common.retry"), systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(InspectorSecondaryButtonStyle())
                    .disabled(busyElsewhere)
                }
                .padding(14)
                .dsTintedCard(DesignSystem.Colors.error, cornerRadius: 12)
            }
        }
    }

    /// 仅「应用」来源且未被 Homebrew 接管时才走下载页 / 打开应用；包管理器与接管项一律「更新」
    private func isManualAppItem(_ item: UpdateItem) -> Bool {
        item.providerId.lowercased() == "apps" && !item.takesOverWithBrew
    }

    private func primaryActionTitle(_ item: UpdateItem) -> String {
        if SelfUpdateService.isSelfUpdateItem(item) {
            return L10n.tr("scan.row.self_update")
        }
        if isManualAppItem(item) {
            if let info = item.infoURL, !info.isEmpty { return L10n.tr("inspector.open_download_page") }
            return L10n.tr("inspector.launch_check")
        }
        return L10n.format("inspector.update_to", item.latestVersion ?? L10n.tr("common.latest_version"))
    }

    private func primaryActionSymbol(_ item: UpdateItem) -> String {
        if isManualAppItem(item) {
            if let info = item.infoURL, !info.isEmpty { return "safari" }
            return "arrow.up.forward.app"
        }
        return "arrow.down.circle.fill"
    }

    private func primaryActionHelp(_ item: UpdateItem) -> String {
        if SelfUpdateService.isSelfUpdateItem(item) { return L10n.tr("scan.row.self_update.help") }
        if item.takesOverWithBrew { return L10n.tr("inspector.cta.help.adopt") }
        if isManualAppItem(item) {
            if let info = item.infoURL, !info.isEmpty { return info }
            return L10n.tr("inspector.cta.help.launch")
        }
        return L10n.format("inspector.cta.help.provider", EcosystemTheme.displayName(for: item.providerId))
    }

    // MARK: - 清单软件

    private func inventoryBadges(_ item: InventoryItem, updatable: Bool) -> [InspectorBadge] {
        var badges: [InspectorBadge] = []
        if item.status == .unmanaged { badges.append(InspectorBadge(text: L10n.tr("status.manual_install"), color: DesignSystem.Colors.warning)) }
        if updatable { badges.append(InspectorBadge(text: L10n.tr("status.updatable"), color: Color.accentColor)) }
        return badges
    }

    private func inventoryFacts(_ item: InventoryItem) -> [InspectorFact] {
        var facts = [
            InspectorFact(label: L10n.tr("inspector.fact.installed_version"), value: item.version, monospaced: true),
            InspectorFact(label: L10n.tr("inspector.fact.kind"), value: L10n.tr(item.kind == .app ? "kind.app" : "kind.cli_tool"), monospaced: false),
            InspectorFact(label: L10n.tr("inspector.fact.source"), value: item.localizedSourceDisplayName, monospaced: false),
            InspectorFact(label: L10n.tr("inspector.fact.management"), value: item.status == .managed ? L10n.format("inspector.fact.managed_by", item.localizedSourceDisplayName) : L10n.tr("inspector.fact.self_managed"), monospaced: false),
        ]
        if let bundleId = item.bundleId {
            facts.append(InspectorFact(label: "Bundle ID", value: bundleId, monospaced: true))
        }
        return facts
    }

    @ViewBuilder
    private func inventoryContent(_ item: InventoryItem) -> some View {
        let caskItem = appState.items.first(where: { $0.externalId == item.path && $0.infoURL != nil })
        let matchedOutcome = (item.path != nil && adoptionOutcome?.path == item.path) ? adoptionOutcome?.result : nil

        hero(
            name: item.name,
            kind: nil,
            softwareKind: item.kind,
            sourceId: item.sourceId,
            sourceName: item.localizedSourceDisplayName,
            path: item.path,
            badges: inventoryBadges(item, updatable: caskItem != nil)
        )

        factsCard(inventoryFacts(item))

        if let outcome = matchedOutcome, outcome.ok {
            noteCard(
                symbol: "checkmark.circle.fill",
                tint: DesignSystem.Colors.success,
                title: L10n.tr("inspector.adopted.title"),
                detail: outcome.message ?? L10n.tr("inspector.adopted.detail")
            )
        } else if item.status == .unmanaged && item.kind == .app {
            homebrewTakeoverSection(for: item, failedOutcome: matchedOutcome)
        }

        if let caskItem, let infoURL = caskItem.infoURL, let url = URL(string: infoURL) {
            VStack(spacing: 8) {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label(L10n.tr("inspector.open_download_page"), systemImage: "safari").frame(maxWidth: .infinity)
                }
                .buttonStyle(InspectorSecondaryButtonStyle())
                .help(infoURL)
                Text(L10n.format("inspector.cask_new_version", caskItem.latestVersion ?? ""))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
            }
        } else if item.status == .unmanaged && item.kind == .app && matchedOutcome?.ok != true {
            if let path = item.path {
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                } label: {
                    Label(L10n.tr("inspector.launch_check"), systemImage: "arrow.up.forward.app").frame(maxWidth: .infinity)
                }
                .buttonStyle(InspectorSecondaryButtonStyle())
            }
        } else if item.source == .localCli || (item.status == .unmanaged && item.kind == .cli) {
            noteCard(
                symbol: "terminal.fill",
                tint: EcosystemTheme.color(for: "local-cli"),
                title: L10n.tr("inspector.local_cli.title"),
                detail: L10n.tr("inspector.local_cli.detail")
            )
        } else if item.status == .unmanaged {
            noteCard(symbol: "hand.raised.fill", tint: DesignSystem.Colors.warning,
                     title: L10n.tr("inspector.self_updater.title"),
                     detail: L10n.tr("inspector.self_updater.detail"))
            if let path = item.path {
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                } label: {
                    Label(L10n.tr("inspector.launch_check"), systemImage: "arrow.up.forward.app").frame(maxWidth: .infinity)
                }
                .buttonStyle(InspectorSecondaryButtonStyle())
            }
        }

        if let path = item.path {
            pathCard(path)
        }

        secondaryActions(name: item.name, path: item.path)

        if item.status == .unmanaged {
            ignoreMenu(item.ruleItem)
        }
    }

    @ViewBuilder
    private func homebrewTakeoverSection(for item: InventoryItem, failedOutcome: UpdateResult?) -> some View {
        if BrewPaths.brewPath() == nil {
            noteCard(
                symbol: "shippingbox",
                tint: DesignSystem.Colors.textSecondary,
                title: L10n.tr("inspector.no_brew.title"),
                detail: L10n.tr("inspector.no_brew.detail")
            )
        } else if let path = item.path, !CaskVersionChecker.isAllowedPath(path) {
            noteCard(
                symbol: "folder.badge.questionmark",
                tint: DesignSystem.Colors.textSecondary,
                title: L10n.tr("inspector.unsupported_path.title"),
                detail: L10n.tr("inspector.unsupported_path.detail")
            )
        } else {
            switch caskLookupState {
            case .idle, .loading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini)
                    Text(L10n.tr("inspector.checking_cask"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                    Spacer(minLength: 0)
                }
                .padding(14)
                .dsCard(cornerRadius: 12)

            case .matched(let match):
                let isOutdated = SparkleVersionComparator.compare(match.latestVersion, item.version) == .orderedDescending
                let versionsDiffer = SparkleVersionComparator.compare(match.latestVersion, item.version) != .orderedSame
                let effectiveMode: CaskInstallMode = match.isPkgInstaller ? .force : selectedInstallMode
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        Text(match.isPkgInstaller ? L10n.tr("inspector.can_adopt_pkg") : L10n.tr("inspector.can_adopt"))
                            .font(DesignSystem.Typography.bodyBold)
                            .foregroundStyle(DesignSystem.Colors.textPrimary)
                        Spacer(minLength: 4)
                        DSBadge(neutral: match.token, dotColor: EcosystemTheme.color(for: "brew-cask"))
                    }

                    HStack(spacing: 6) {
                        if isOutdated {
                            Text(L10n.tr("inspector.cask_detected"))
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.textSecondary)
                            DSVersionTransition(current: item.version, latest: match.latestVersion, compressIfNeeded: true)
                        } else {
                            Text(L10n.format("inspector.local_vs_cask", item.version, match.latestVersion))
                                .font(DesignSystem.Typography.meta)
                                .monospacedDigit()
                                .foregroundStyle(DesignSystem.Colors.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }

                    if match.isPkgInstaller {
                        Text(L10n.tr("inspector.pkg_note"))
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Picker(L10n.tr("inspector.install_mode"), selection: $selectedInstallMode) {
                            ForEach(CaskInstallMode.allCases) { mode in
                                Text(mode.shortLabel).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .disabled(isAdopting)

                        Text(selectedInstallMode.detail)
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)

                        if selectedInstallMode == .adopt && versionsDiffer {
                            Text(L10n.format("inspector.version_mismatch", item.version, match.latestVersion))
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    HStack(alignment: .top, spacing: 8) {
                        Text(effectiveMode.commandDescription(token: match.token))
                            .font(DesignSystem.Typography.version)
                            .foregroundStyle(DesignSystem.Colors.textPrimary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        copyButton(copied: copiedCommand) {
                            copy(effectiveMode.commandDescription(token: match.token))
                            flash($copiedCommand)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(DesignSystem.Colors.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    if let failed = failedOutcome, !failed.ok, let message = failed.message {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(message)
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.error)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                            if !match.isPkgInstaller && selectedInstallMode == .adopt {
                                Button(L10n.tr("inspector.switch_force")) {
                                    selectedInstallMode = .force
                                }
                                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                            }
                        }
                    }

                    Button {
                        Task { await adoptInventoryItem(item, match: match, mode: effectiveMode) }
                    } label: {
                        HStack(spacing: 6) {
                            if isAdopting {
                                ProgressView().controlSize(.mini).tint(.white)
                                Text(effectiveMode == .adopt ? L10n.tr("inspector.adopting") : L10n.tr("inspector.installing_force"))
                            } else {
                                Label(
                                    effectiveMode == .adopt ? L10n.tr("inspector.adopt_action") : L10n.tr("inspector.force_action"),
                                    systemImage: effectiveMode == .adopt ? "shippingbox" : "arrow.down.circle.fill"
                                )
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(InspectorPrimaryButtonStyle())
                    .disabled(isAdopting || appState.isUpdatingAll)
                }
                .padding(14)
                .dsTintedCard(Color.accentColor, cornerRadius: 12)

            case .notFound:
                noteCard(
                    symbol: "hand.raised.fill",
                    tint: DesignSystem.Colors.warning,
                    title: L10n.tr("inspector.self_updater.title"),
                    detail: L10n.tr("inspector.no_cask_match")
                )

            case .failed(let detail):
                VStack(alignment: .leading, spacing: 8) {
                    noteCard(
                        symbol: "wifi.exclamationmark",
                        tint: DesignSystem.Colors.warning,
                        title: L10n.tr("inspector.cask_query_failed"),
                        detail: detail
                    )
                    Button(L10n.tr("inspector.retry_query")) {
                        Task { await loadCaskCandidateIfNeeded(force: true) }
                    }
                    .buttonStyle(InspectorSecondaryButtonStyle())
                }
            }
        }
    }

    private func loadCaskCandidateIfNeeded(force: Bool = false) async {
        guard case .inventory(let item) = payload,
              item.status == .unmanaged,
              item.kind == .app,
              let path = item.path,
              BrewPaths.brewPath() != nil,
              CaskVersionChecker.isAllowedPath(path) else {
            return
        }
        let key = inventoryLookupTaskKey
        // 直接按 key 判重，避免 .task(id:) 先于 .onChange 触发时误跳过新选中应用
        if !force, loadedLookupKey == key, caskLookupState != .idle { return }
        loadedLookupKey = key
        caskLookupState = .loading
        do {
            let match = try await CaskVersionChecker.shared.lookup(
                appName: item.name,
                path: path,
                bundleId: item.bundleId
            )
            guard !Task.isCancelled, loadedLookupKey == key else { return }
            if let match {
                selectedInstallMode = match.isPkgInstaller
                    ? .force
                    : CaskInstaller.recommendedMode(localVersion: item.version, caskVersion: match.latestVersion)
                caskLookupState = .matched(match)
            } else {
                caskLookupState = .notFound
            }
        } catch {
            guard !Task.isCancelled, loadedLookupKey == key else { return }
            caskLookupState = .failed(CaskVersionChecker.describeError(error))
        }
    }

    private func adoptInventoryItem(_ item: InventoryItem, match: CaskMatch, mode: CaskInstallMode) async {
        guard let brewPath = BrewPaths.brewPath(), let path = item.path else { return }
        isAdopting = true
        adoptionOutcome = nil
        defer { isAdopting = false }
        do {
            let result = try await CaskInstaller.install(
                token: match.token,
                appPath: path,
                mode: mode,
                brewPath: brewPath
            )
            adoptionOutcome = (path: path, result: result)
            if result.ok {
                if let inventoryService {
                    await inventoryService.refresh()
                    if let updated = inventoryService.items.first(where: { $0.path == path }) {
                        appState.pendingDetail = .inventory(item: updated)
                    }
                }
                if appState.items.contains(where: { $0.externalId == path }) {
                    await appState.reloadAll()
                }
            }
        } catch {
            adoptionOutcome = (path: path, result: UpdateResult(ok: false, message: error.localizedDescription))
        }
    }

    private func tryAdoptScanItem(_ item: UpdateItem, token: String) async {
        guard let brewPath = BrewPaths.brewPath() else {
            scanAdoptMessage = ProviderError.managerMissing("brew").localizedDescription
            return
        }
        isAdopting = true
        scanAdoptMessage = nil
        defer { isAdopting = false }
        do {
            let result = try await CaskInstaller.install(
                token: token,
                appPath: item.externalId,
                mode: .adopt,
                brewPath: brewPath
            )
            if result.ok {
                if let inventoryService {
                    await inventoryService.refresh()
                }
                await appState.reloadAll()
            } else {
                scanAdoptMessage = result.message ?? L10n.tr("inspector.adopt_failed_fallback")
            }
        } catch {
            scanAdoptMessage = error.localizedDescription
        }
    }

    // MARK: - 通用块

    private func hero(
        name: String,
        kind: Kind?,
        softwareKind: SoftwareKind?,
        sourceId: String,
        sourceName: String,
        path: String?,
        badges: [InspectorBadge]
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AppIconView(name: name, kind: kind, softwareKind: softwareKind, sourceId: sourceId, path: path, size: 64)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 6) {
                Text(name)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.75)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                DSWrapLayout(spacing: 6, lineSpacing: 6) {
                    DSBadge(neutral: sourceName, dotColor: EcosystemTheme.color(for: sourceId))
                    ForEach(badges) { badge in
                        DSBadge(badge.text, color: badge.color)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func noteCard(symbol: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(DesignSystem.Typography.bodyBold)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                Text(detail)
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .dsTintedCard(tint, cornerRadius: 12)
    }

    private func factsCard(_ rows: [InspectorFact]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { DSHairline(leadingInset: 12) }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(row.label)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 8)
                    Text(row.value)
                        .font(row.monospaced ? DesignSystem.Typography.versionMedium : DesignSystem.Typography.meta.weight(.medium))
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
                        .textSelection(.enabled)
                        .help(row.value)
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
            }
        }
        .dsCard(cornerRadius: 12)
    }

    private func commandCard(_ command: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel(L10n.tr("inspector.command"), trailing: L10n.tr("inspector.command.readonly"))
            HStack(alignment: .top, spacing: 8) {
                Text("$")
                    .font(DesignSystem.Typography.versionMedium)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                Text(command)
                    .font(DesignSystem.Typography.version)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                copyButton(copied: copiedCommand) {
                    copy(command)
                    flash($copiedCommand)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(DesignSystem.Colors.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func pathCard(_ path: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel(L10n.tr("inspector.location"), trailing: nil)
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.accentColor.opacity(0.8))
                Text(InventoryRowView.abbreviated(path))
                    .font(DesignSystem.Typography.version)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                copyButton(copied: copiedPath) {
                    copy(path)
                    flash($copiedPath)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(DesignSystem.Colors.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func secondaryActions(name: String, path: String?) -> some View {
        HStack(spacing: 8) {
            if let path {
                Button {
                    NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
                } label: {
                    Label(L10n.tr("common.reveal_in_finder_short"), systemImage: "folder").frame(maxWidth: .infinity)
                }
                .buttonStyle(InspectorSecondaryButtonStyle())
            }
            Button {
                copy(name)
                flash($copiedName)
            } label: {
                Label(copiedName ? L10n.tr("common.copied") : L10n.tr("common.copy_name"), systemImage: copiedName ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(InspectorSecondaryButtonStyle())
        }
    }

    private func ignoreMenu(_ item: UpdateItem) -> some View {
        Menu {
            Button(L10n.tr("common.skip_once")) { appState.skipOnce(item: item) }
            Button(L10n.tr("common.snooze_7d")) { appState.ignore(item: item, scope: .until, durationDays: 7) }
            Button(L10n.tr("common.snooze_30d")) { appState.ignore(item: item, scope: .until, durationDays: 30) }
            Divider()
            Button(L10n.tr("common.ignore_forever")) { appState.ignore(item: item, scope: .forever) }
        } label: {
            Label(L10n.tr("common.ignore_item_ellipsis"), systemImage: "eye.slash")
                .font(DesignSystem.Typography.meta.weight(.medium))
                .foregroundStyle(DesignSystem.Colors.textSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 2)
    }

    private func sectionLabel(_ title: String, trailing: String?) -> some View {
        HStack {
            Text(title)
                .font(DesignSystem.Typography.groupLabel)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
            }
        }
    }

    private func copyButton(copied: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(copied ? DesignSystem.Colors.success : DesignSystem.Colors.textTertiary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(copied ? L10n.tr("common.copied") : L10n.tr("common.copy"))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func flash(_ flag: Binding<Bool>) {
        flag.wrappedValue = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { flag.wrappedValue = false }
    }

    /// externalId 对 apps 来源是应用路径（如 /Applications/Foo.app），优先使用；否则在常见应用目录按名称查找
    static func matchedAppPath(for item: UpdateItem) -> String? {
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

// MARK: - 内部数据结构

struct InspectorBadge: Identifiable {
    let text: String
    let color: Color
    var id: String { text }
}

struct InspectorFact {
    let label: String
    let value: String
    let monospaced: Bool
}

// MARK: - Inspector 背景与按钮样式

private struct InspectorBackground: View {
    var body: some View {
        ZStack {
            VisualEffectBackground(material: .sidebar, blendingMode: .withinWindow)
            DesignSystem.Colors.inspector
        }
    }
}

struct InspectorPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration)
    }

    private struct StyledBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(DesignSystem.Typography.bodyBold)
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
                .minimumScaleFactor(0.82)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LinearGradient(colors: [Color.accentColor.opacity(0.92), Color.accentColor], startPoint: .top, endPoint: .bottom))
                        .shadow(color: Color.accentColor.opacity(isEnabled ? 0.30 : 0), radius: 6, y: 2)
                )
                .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
                .contentShape(Rectangle())
        }
    }
}

struct InspectorSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration)
    }

    private struct StyledBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(DesignSystem.Typography.meta.weight(.semibold))
                .foregroundStyle(DesignSystem.Colors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 8)
                .frame(height: 30)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DesignSystem.Colors.card))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DesignSystem.Colors.cardStroke, lineWidth: 0.5))
                .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
                .contentShape(Rectangle())
        }
    }
}
