import SwiftUI
import AppKit

/// 「常用软件」推荐页：精选 AI 应用、AI 编程 CLI 与高频装机工具，支持 Homebrew 一键安装。
public struct RecommendedSoftwareView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var inventoryService: InventoryService
    @ObservedObject private var installer = RecommendedInstallService.shared
    @ObservedObject private var languageManager = LanguageManager.shared
    let searchText: String
    let onInspectInventoryItem: (InventoryItem) -> Void

    @State private var selectedCategory: RecommendedCategory? = nil
    @State private var copiedToken: String? = nil

    public init(
        appState: AppState,
        inventoryService: InventoryService,
        searchText: String,
        onInspectInventoryItem: @escaping (InventoryItem) -> Void
    ) {
        self.appState = appState
        self.inventoryService = inventoryService
        self.searchText = searchText
        self.onInspectInventoryItem = onInspectInventoryItem
    }

    private var hasBrew: Bool {
        BrewPaths.brewPath() != nil
    }

    private var filteredItems: [RecommendedItem] {
        RecommendedCatalog.filter(searchText: searchText, category: selectedCategory)
    }

    private var groupedSections: [(category: RecommendedCategory, items: [RecommendedItem])] {
        RecommendedCategory.allCases.compactMap { category in
            let rows = filteredItems.filter { $0.category == category }
            return rows.isEmpty ? nil : (category, rows)
        }
    }

    private var installedRecommendedCount: Int {
        RecommendedCatalog.all.filter {
            if case .notInstalled = RecommendedCatalog.matchStatus(for: $0, in: inventoryService.items) {
                return false
            }
            return true
        }.count
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSystem.Spacing.l) {
                if !hasBrew {
                    brewMissingBanner
                }

                categoryChips

                if filteredItems.isEmpty {
                    DSEmptyStateView(
                        style: .neutral(systemImage: "magnifyingglass"),
                        title: L10n.tr("recommended.empty.title"),
                        subtitle: selectedCategory != nil ? L10n.tr("recommended.empty.cat_subtitle") : L10n.tr("recommended.empty.kw_subtitle")
                    ) {
                        if selectedCategory != nil {
                            Button(L10n.tr("common.view_all")) { selectedCategory = nil }
                                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                        }
                    }
                    .padding(.top, 24)
                } else {
                    ForEach(groupedSections, id: \.category) { section in
                        VStack(alignment: .leading, spacing: 0) {
                            DSGroupHeader(
                                section.category.displayName,
                                count: section.items.count,
                                systemImage: section.category.systemImage,
                                tint: section.category.tint
                            )
                            VStack(spacing: 0) {
                                ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { DSHairline(leadingInset: 64) }
                                    RecommendedRow(
                                        item: item,
                                        matchStatus: RecommendedCatalog.matchStatus(for: item, in: inventoryService.items),
                                        installStatus: installer.status(for: item),
                                        isBusyElsewhere: installer.activeItemId != nil && installer.activeItemId != item.id,
                                        hasBrew: hasBrew,
                                        copied: copiedToken == item.id,
                                        onInstall: {
                                            Task { await installer.install(item, inventoryService: inventoryService) }
                                        },
                                        onTakeOver: { inv in
                                            onInspectInventoryItem(inv)
                                        },
                                        onCopyCommand: {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(item.installCommand, forType: .string)
                                            copiedToken = item.id
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                                if copiedToken == item.id { copiedToken = nil }
                                            }
                                        }
                                    )
                                }
                            }
                            .dsCard()
                        }
                    }
                }
            }
            .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
            .padding(.bottom, DesignSystem.Spacing.scrollBottomInset)
        }
        .task {
            await inventoryService.ensureLoaded()
        }
    }

    private var brewMissingBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.warning)
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.tr("recommended.no_brew.title"))
                    .font(DesignSystem.Typography.bodyBold)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                Text(L10n.tr("recommended.no_brew.subtitle"))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(L10n.tr("common.open_homepage")) {
                NSWorkspace.shared.open(URL(string: "https://brew.sh")!)
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
        }
        .padding(14)
        .dsTintedCard(DesignSystem.Colors.warning)
    }

    private var categoryChips: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    DSFilterChip(
                        title: L10n.tr("common.all"),
                        count: RecommendedCatalog.all.count,
                        systemImage: "square.stack.3d.up.fill",
                        isOn: selectedCategory == nil
                    ) {
                        selectedCategory = nil
                    }
                    ForEach(RecommendedCategory.allCases) { category in
                        let count = RecommendedCatalog.all.filter { $0.category == category }.count
                        DSFilterChip(
                            title: category.displayName,
                            count: count,
                            systemImage: category.systemImage,
                            isOn: selectedCategory == category
                        ) {
                            selectedCategory = selectedCategory == category ? nil : category
                        }
                    }
                }
                .padding(.vertical, 1)
                .padding(.trailing, 12)
            }
            .frame(minWidth: 0, maxWidth: .infinity)

            Text(L10n.format("recommended.installed_ratio", installedRecommendedCount, RecommendedCatalog.all.count))
                .font(DesignSystem.Typography.meta)
                .monospacedDigit()
                .foregroundStyle(DesignSystem.Colors.textTertiary)
                .fixedSize()
        }
    }
}

private struct RecommendedRow: View {
    let item: RecommendedItem
    let matchStatus: RecommendedMatchStatus
    let installStatus: RecommendedInstallService.InstallStatus
    let isBusyElsewhere: Bool
    let hasBrew: Bool
    let copied: Bool
    let onInstall: () -> Void
    let onTakeOver: (InventoryItem) -> Void
    let onCopyCommand: () -> Void

    @State private var isHovered = false

    private var matchedAppPath: String? {
        guard item.kind == .cask && !item.isCliOnlyCask else { return nil }
        switch matchStatus {
        case .managed(let inv), .manual(let inv): return inv.path
        case .notInstalled: return nil
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            iconView
                .frame(width: DesignSystem.RowMetrics.iconSize, height: DesignSystem.RowMetrics.iconSize)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(DesignSystem.Typography.bodyMedium)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                    DSBadge(
                        neutral: item.kind.displayName,
                        dotColor: EcosystemTheme.color(for: item.kind.sourceColorId)
                    )
                    Text(item.token)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                        .lineLimit(1)
                }

                Text(item.localizedSummary)
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if case .failed(let message) = installStatus {
                    Text(message)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.error)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 8)

            trailingArea
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, DesignSystem.RowMetrics.horizontalPadding)
        .padding(.vertical, 10)
        .background(isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if let url = URL(string: item.homepage), url.scheme?.lowercased() == "https" {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label(L10n.tr("common.open_homepage"), systemImage: "safari")
                }
            }
            Button(action: onCopyCommand) {
                Label(copied ? L10n.tr("common.copied_command") : L10n.tr("common.copy_command"), systemImage: copied ? "checkmark" : "doc.on.doc")
            }
        }
    }

    @ViewBuilder
    private var iconView: some View {
        if let path = matchedAppPath {
            AppIconView(
                name: item.name,
                softwareKind: item.kind == .cask && !item.isCliOnlyCask ? .app : .cli,
                sourceId: item.kind.sourceColorId,
                path: path,
                size: DesignSystem.RowMetrics.iconSize
            )
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(item.category.tint.opacity(0.14))
                Image(systemName: item.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(item.category.tint)
            }
            .frame(width: DesignSystem.RowMetrics.iconSize, height: DesignSystem.RowMetrics.iconSize)
        }
    }

    @ViewBuilder
    private var trailingArea: some View {
        switch installStatus {
        case .installing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(L10n.tr("common.installing"))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
            }
        case .installed:
            DSBadge(neutral: L10n.tr("common.installed"), dotColor: DesignSystem.Colors.success)
        case .failed:
            Button(L10n.tr("common.retry"), action: onInstall)
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                .disabled(!hasBrew || isBusyElsewhere)
        case .idle:
            switch matchStatus {
            case .managed(let inv):
                let isBrew = inv.sourceId == "brew" || inv.sourceId == "brew-formula" || inv.sourceId == "brew-cask"
                DSBadge(
                    neutral: isBrew ? L10n.tr("common.installed") : L10n.format("recommended.installed_via", inv.localizedSourceDisplayName),
                    dotColor: DesignSystem.Colors.success
                )
                .help("\(inv.name) \(inv.version) (\(inv.localizedSourceDisplayName))")
            case .manual(let inv):
                HStack(spacing: 6) {
                    if inv.kind == .cli {
                        DSBadge(L10n.tr("status.local_install"), color: EcosystemTheme.color(for: "local-cli"))
                            .help("\(inv.path ?? inv.name) · \(inv.version)")
                        Button(L10n.tr("common.view")) { onTakeOver(inv) }
                            .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    } else {
                        DSBadge(L10n.tr("status.manual_install"), color: DesignSystem.Colors.warning)
                        Button(L10n.tr("recommended.take_over")) { onTakeOver(inv) }
                            .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    }
                }
            case .notInstalled:
                Button(L10n.tr("common.install"), action: onInstall)
                    .buttonStyle(DSCapsuleButtonStyle(kind: .prominent))
                    .disabled(!hasBrew || isBusyElsewhere)
                    .help(item.installCommand)
            }
        }
    }
}
