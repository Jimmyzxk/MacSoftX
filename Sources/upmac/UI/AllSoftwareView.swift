import SwiftUI

/// 「全部软件」：本机软件库存总览。
/// 顶部为概览卡（应用 / 命令行 / 手动安装 + 来源分布条），其下为可选中的来源筛选胶囊，
/// 主体按「应用」「命令行」分组成卡片；点击行在右侧 Inspector 内联展开详情，不再弹出浮窗遮挡主窗口。
public struct AllSoftwareView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var inventoryService: InventoryService
    @ObservedObject private var languageManager = LanguageManager.shared
    let searchText: String
    let categoryFilter: CategoryFilter
    let sortOrder: SortOrder
    @Binding var selectedItemId: String?
    @Binding var selectedSourceFilter: String?
    @Binding var onlyShowUnmanaged: Bool

    /// 仅隐藏横幅，绝不清空 inventoryService.lastErrors（状态诚实性红线）
    @State private var errorBannerHidden = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        appState: AppState,
        inventoryService: InventoryService,
        searchText: String,
        categoryFilter: CategoryFilter,
        sortOrder: SortOrder,
        selectedItemId: Binding<String?> = .constant(nil),
        selectedSourceFilter: Binding<String?> = .constant(nil),
        onlyShowUnmanaged: Binding<Bool> = .constant(false)
    ) {
        self.appState = appState
        self.inventoryService = inventoryService
        self.searchText = searchText
        self.categoryFilter = categoryFilter
        self.sortOrder = sortOrder
        self._selectedItemId = selectedItemId
        self._selectedSourceFilter = selectedSourceFilter
        self._onlyShowUnmanaged = onlyShowUnmanaged
    }

    // MARK: - 过滤（静态，供主窗口键盘导航与跨页提示复用）

    static func filter(
        _ items: [InventoryItem],
        searchText: String,
        category: CategoryFilter,
        sort: SortOrder,
        source: String?,
        onlyUnmanaged: Bool
    ) -> [InventoryItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            let matchesCategory: Bool
            switch category {
            case .all: matchesCategory = true
            case .app: matchesCategory = item.kind == .app
            case .cli: matchesCategory = item.kind == .cli
            }

            let matchesUnmanaged = !onlyUnmanaged || item.status == .unmanaged

            let matchesSource: Bool
            if let source {
                matchesSource = item.sourceDisplayName == source || item.sourceId == source
            } else {
                matchesSource = true
            }

            let matchesSearch: Bool
            if q.isEmpty {
                matchesSearch = true
            } else {
                let matchesKind: Bool
                if item.kind == .app && ("应用".localizedCaseInsensitiveContains(q) || "app".localizedCaseInsensitiveContains(q) || L10n.tr("kind.app").localizedCaseInsensitiveContains(q)) {
                    matchesKind = true
                } else if item.kind == .cli && ("命令行".localizedCaseInsensitiveContains(q) || "cli".localizedCaseInsensitiveContains(q) || L10n.tr("kind.cli").localizedCaseInsensitiveContains(q)) {
                    matchesKind = true
                } else {
                    matchesKind = false
                }
                matchesSearch = item.name.localizedCaseInsensitiveContains(q)
                    || item.sourceDisplayName.localizedCaseInsensitiveContains(q)
                    || item.localizedSourceDisplayName.localizedCaseInsensitiveContains(q)
                    || item.version.localizedCaseInsensitiveContains(q)
                    || matchesKind
                    || (item.path?.localizedCaseInsensitiveContains(q) ?? false)
            }

            return matchesCategory && matchesUnmanaged && matchesSource && matchesSearch
        }
        .sorted { first, second in
            switch sort {
            case .name:
                return first.name.localizedStandardCompare(second.name) == .orderedAscending
            case .source:
                if first.sourceDisplayName != second.sourceDisplayName {
                    return first.sourceDisplayName < second.sourceDisplayName
                }
                return first.name.localizedStandardCompare(second.name) == .orderedAscending
            case .version:
                return first.version.localizedStandardCompare(second.version) == .orderedDescending
            }
        }
    }

    private var filteredItems: [InventoryItem] {
        Self.filter(
            inventoryService.items,
            searchText: searchText,
            category: categoryFilter,
            sort: sortOrder,
            source: selectedSourceFilter,
            onlyUnmanaged: onlyShowUnmanaged
        )
    }

    private var isFiltered: Bool {
        selectedSourceFilter != nil || onlyShowUnmanaged || categoryFilter != .all
            || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 来源统计（按展示名聚合，数量降序）
    private var sourceStats: [(sourceId: String, name: String, count: Int)] {
        var counts: [String: (sourceId: String, count: Int)] = [:]
        for item in inventoryService.items {
            let existing = counts[item.sourceDisplayName]
            counts[item.sourceDisplayName] = (existing?.sourceId ?? item.sourceId, (existing?.count ?? 0) + 1)
        }
        return counts
            .map { (sourceId: $0.value.sourceId, name: $0.key, count: $0.value.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }

    // MARK: - Body

    public var body: some View {
        Group {
            if inventoryService.isLoading && inventoryService.items.isEmpty
                || (inventoryService.items.isEmpty && inventoryService.lastScanDate == nil) {
                loadingPlaceholder
            } else if inventoryService.items.isEmpty && !inventoryService.lastErrors.isEmpty {
                loadFailedState
            } else if inventoryService.items.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        overviewCard
                        if !inventoryService.lastErrors.isEmpty && !errorBannerHidden {
                            errorBanner
                        }
                        sourceChips

                        if filteredItems.isEmpty {
                            searchEmptyState
                                .frame(height: 260)
                        } else {
                            let apps = filteredItems.filter { $0.kind == .app }
                            let clis = filteredItems.filter { $0.kind == .cli }
                            if !apps.isEmpty {
                                itemGroup(title: L10n.tr("kind.apps_group"), systemImage: "square.grid.2x2.fill", tint: EcosystemTheme.apps, items: apps)
                            }
                            if !clis.isEmpty {
                                itemGroup(title: L10n.tr("kind.cli_group"), systemImage: "terminal.fill", tint: EcosystemTheme.homebrew, items: clis)
                            }
                        }
                    }
                    .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
                    .padding(.bottom, DesignSystem.Spacing.scrollBottomInset)
                }
            }
        }
        .task {
            await inventoryService.ensureLoaded()
        }
        .onChange(of: inventoryService.lastErrors.count) { _, _ in
            // 新一轮出现错误时重新亮出横幅
            errorBannerHidden = false
        }
    }

    // MARK: - 概览卡

    private var overviewCard: some View {
        ViewThatFits(in: .horizontal) {
            // 宽屏横排概览卡
            HStack(alignment: .center, spacing: 0) {
                metric(value: inventoryService.items.count, label: L10n.tr("all.metric.installed"), tint: DesignSystem.Colors.textPrimary)
                metricDivider(padding: 18)
                metric(value: inventoryService.appCount, label: L10n.tr("kind.app"), tint: EcosystemTheme.apps)
                metricDivider(padding: 18)
                metric(value: inventoryService.cliCount, label: L10n.tr("kind.cli"), tint: EcosystemTheme.homebrew)
                metricDivider(padding: 18)
                metric(value: inventoryService.orphanCount, label: L10n.tr("status.manual_install"), tint: DesignSystem.Colors.warning)

                Spacer(minLength: 16)

                VStack(alignment: .trailing, spacing: 8) {
                    DSSourceDistributionBar(segments: sourceStats.map { (sourceId: $0.sourceId, count: $0.count) }, height: 8)
                        .frame(width: 220)
                    overviewMetaLabel
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)

            // 窄空间两行布局（打开右侧 Inspector 时自动切换，绝不溢出）
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 0) {
                    metric(value: inventoryService.items.count, label: L10n.tr("all.metric.installed"), tint: DesignSystem.Colors.textPrimary)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    metricDivider(padding: 10)
                    metric(value: inventoryService.appCount, label: L10n.tr("kind.app"), tint: EcosystemTheme.apps)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    metricDivider(padding: 10)
                    metric(value: inventoryService.cliCount, label: L10n.tr("kind.cli"), tint: EcosystemTheme.homebrew)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    metricDivider(padding: 10)
                    metric(value: inventoryService.orphanCount, label: L10n.tr("status.manual_install"), tint: DesignSystem.Colors.warning)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }

                VStack(alignment: .leading, spacing: 6) {
                    DSSourceDistributionBar(segments: sourceStats.map { (sourceId: $0.sourceId, count: $0.count) }, height: 7)
                    overviewMetaLabel
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
        .dsCard()
    }

    private var overviewMetaLabel: some View {
        HStack(spacing: 6) {
            if inventoryService.isLoading {
                ProgressView().controlSize(.mini)
                Text(L10n.tr("all.refreshing"))
            } else if let date = inventoryService.lastScanDate {
                Text(L10n.format("all.sources_updated", sourceStats.count, L10n.formatShortTime(date)))
            } else {
                Text(L10n.format("all.sources_count", sourceStats.count))
            }
        }
        .font(DesignSystem.Typography.meta)
        .foregroundStyle(DesignSystem.Colors.textTertiary)
        .lineLimit(1)
    }

    private func metric(value: Int, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(DesignSystem.Typography.metricMedium)
                .monospacedDigit()
                .foregroundStyle(tint)
                .contentTransition(.numericText())
            Text(label)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
                .lineLimit(1)
        }
        .frame(minWidth: 52, alignment: .leading)
    }

    private func metricDivider(padding: CGFloat) -> some View {
        Rectangle()
            .fill(DesignSystem.Colors.hairline)
            .frame(width: 0.5, height: 32)
            .padding(.horizontal, padding)
    }

    // MARK: - 来源筛选胶囊

    /// 来源胶囊可横向滚动（右缘渐隐提示还有更多），「仅手动安装」与计数固定在右侧，不再被硬裁切
    private var sourceChips: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    DSFilterChip(title: L10n.tr("all.filter.all_sources"), count: inventoryService.items.count, systemImage: "square.stack.3d.up.fill", isOn: selectedSourceFilter == nil && !onlyShowUnmanaged) {
                        selectedSourceFilter = nil
                        onlyShowUnmanaged = false
                    }
                    ForEach(sourceStats, id: \.name) { stat in
                        DSFilterChip(
                            title: L10n.sourceDisplayName(sourceId: stat.sourceId, fallback: stat.name),
                            count: stat.count,
                            dotColor: EcosystemTheme.color(for: stat.sourceId),
                            isOn: selectedSourceFilter == stat.name || selectedSourceFilter == stat.sourceId
                        ) {
                            let isOn = selectedSourceFilter == stat.name || selectedSourceFilter == stat.sourceId
                            selectedSourceFilter = isOn ? nil : stat.name
                        }
                    }
                }
                .padding(.vertical, 1)
                .padding(.trailing, 20)
            }
            .frame(minWidth: 0, maxWidth: .infinity)
            .mask(
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 24)
                }
            )

            Rectangle()
                .fill(DesignSystem.Colors.hairline)
                .frame(width: 0.5, height: 16)

            DSFilterChip(
                title: L10n.tr("all.filter.manual_only"),
                count: inventoryService.orphanCount,
                systemImage: "hand.raised.fill",
                isOn: onlyShowUnmanaged
            ) {
                onlyShowUnmanaged.toggle()
            }
            .fixedSize()
            .layoutPriority(1)

            if isFiltered {
                Text(L10n.format("all.showing_ratio", filteredItems.count, inventoryService.items.count))
                    .font(DesignSystem.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                    .fixedSize()
                    .layoutPriority(1)
            }
        }
    }

    // MARK: - 分组卡片

    private func itemGroup(title: String, systemImage: String, tint: Color, items: [InventoryItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DSGroupHeader(title, count: items.count, systemImage: systemImage, tint: tint)
            LazyVStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { DSHairline(leadingInset: 64) }
                    InventoryRowView(
                        item: item,
                        isSelected: selectedItemId == item.id && appState.pendingDetail != nil,
                        caskLatestVersion: caskLatestVersion(for: item),
                        appState: appState,
                        onSelect: { inspect(item) },
                        onDetail: { inspect(item) }
                    )
                }
            }
            .dsCard()
        }
    }

    /// 若该应用经 cask API 检测出可更新，返回最新版本：path 精确匹配优先，其次名称大小写不敏感
    private func caskLatestVersion(for item: InventoryItem) -> String? {
        if let path = item.path,
           let hit = appState.items.first(where: { $0.externalId == path && $0.infoURL != nil }) {
            return hit.latestVersion
        }
        let lower = item.name.lowercased()
        if let hit = appState.items.first(where: { $0.name.lowercased() == lower && $0.infoURL != nil }) {
            return hit.latestVersion
        }
        return nil
    }

    private func inspect(_ item: InventoryItem) {
        selectedItemId = item.id
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.88)) {
            appState.pendingDetail = .inventory(item: item)
        }
    }

    // MARK: - 错误横幅（关闭只隐藏，不清空错误）

    private var errorBanner: some View {
        let summary = inventoryService.lastErrors.keys.sorted().compactMap { sourceId -> String? in
            guard let msg = inventoryService.lastErrors[sourceId] else { return nil }
            return "\(EcosystemTheme.displayName(for: sourceId))：\(msg)"
        }.joined(separator: "；")

        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.warning)
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.format("all.partial_error", inventoryService.lastErrors.count))
                    .font(DesignSystem.Typography.bodyBold)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                Text(summary)
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            Button(L10n.tr("common.retry")) {
                Task { await inventoryService.refresh() }
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
            Button(L10n.tr("common.dismiss_banner")) {
                errorBannerHidden = true
            }
            .buttonStyle(.borderless)
            .font(DesignSystem.Typography.meta)
            .foregroundStyle(DesignSystem.Colors.textSecondary)
            .help(L10n.tr("all.partial_error.help"))
        }
        .padding(14)
        .dsTintedCard(DesignSystem.Colors.warning)
    }

    // MARK: - 状态页

    private var loadingPlaceholder: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.regular)
            Text(L10n.tr("all.loading.title"))
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundStyle(DesignSystem.Colors.textPrimary)
            Text(L10n.tr("all.loading.subtitle"))
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var loadFailedState: some View {
        DSEmptyStateView(
            style: .error(systemImage: "exclamationmark.triangle.fill"),
            title: L10n.tr("all.failed.title"),
            subtitle: L10n.tr("all.failed.subtitle")
        ) {
            Button {
                Task { await inventoryService.refresh() }
            } label: {
                Label(L10n.tr("all.rescan_inventory"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .prominent, compact: false))
            .padding(.top, DesignSystem.Spacing.xs)
        }
    }

    private var emptyState: some View {
        DSEmptyStateView(
            style: .neutral(systemImage: "shippingbox"),
            title: L10n.tr("all.empty.title"),
            subtitle: L10n.tr("all.empty.subtitle")
        ) {
            Button {
                Task { await inventoryService.refresh() }
            } label: {
                Label(L10n.tr("all.scan_now_inventory"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .prominent, compact: false))
            .padding(.top, DesignSystem.Spacing.xs)
        }
    }

    private var searchEmptyState: some View {
        DSEmptyStateView(
            style: .neutral(systemImage: "magnifyingglass"),
            title: L10n.tr("all.filtered_empty.title"),
            subtitle: (selectedSourceFilter != nil || onlyShowUnmanaged) ? L10n.tr("all.filtered_empty.filtered") : L10n.tr("all.filtered_empty.keyword")
        ) {
            if selectedSourceFilter != nil || onlyShowUnmanaged {
                Button(L10n.tr("common.reset_filters")) {
                    selectedSourceFilter = nil
                    onlyShowUnmanaged = false
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                .padding(.top, DesignSystem.Spacing.xs)
            }
        }
    }
}
