import SwiftUI

/// 「待更新」页
///
/// 结构：顶部概览卡（剩余数 + 来源分布 + 全部更新）→ 告警卡 → 按「能否一键完成」分组的内嵌卡片列表。
/// 分组让用户不用逐行判断：上面一组点「全部更新」即可，下面一组需要自己去应用里/终端里处理，
/// 本次已处理的项沉到最后并保留结果（成功是绿色，交给应用自更新是中性紫色，绝不混同）。
public struct ScanListView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var languageManager = LanguageManager.shared
    private let inventoryService: InventoryService?
    let searchText: String
    let categoryFilter: CategoryFilter
    let sortOrder: SortOrder
    @Binding var selectedItemId: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared: Bool = false
    @State private var copiedMasCommand: Bool = false
    @State private var isMasNoticeDismissed: Bool = false
    @ObservedObject private var masInstaller = MasInstallService.shared

    public init(
        appState: AppState,
        inventoryService: InventoryService? = nil,
        searchText: String,
        categoryFilter: CategoryFilter,
        sortOrder: SortOrder,
        selectedItemId: Binding<String?> = .constant(nil)
    ) {
        self.appState = appState
        self.inventoryService = inventoryService
        self.searchText = searchText
        self.categoryFilter = categoryFilter
        self.sortOrder = sortOrder
        self._selectedItemId = selectedItemId
    }

    // MARK: - 过滤与分组

    static func filter(_ items: [UpdateItem], searchText: String, category: CategoryFilter, sort: SortOrder) -> [UpdateItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            let isAppKind = item.kind == .cask || item.kind == .mas || item.kind == .app
            switch category {
            case .all: break
            case .app: guard isAppKind else { return false }
            case .cli: guard !isAppKind else { return false }
            }
            guard !q.isEmpty else { return true }
            let matchesKind = isAppKind
                ? ("应用".localizedCaseInsensitiveContains(q) || "app".localizedCaseInsensitiveContains(q) || L10n.tr("kind.app").localizedCaseInsensitiveContains(q))
                : ("命令行".localizedCaseInsensitiveContains(q) || "cli".localizedCaseInsensitiveContains(q) || L10n.tr("kind.cli").localizedCaseInsensitiveContains(q))
            return item.name.localizedCaseInsensitiveContains(q) ||
                item.providerId.localizedCaseInsensitiveContains(q) ||
                EcosystemTheme.displayName(for: item.providerId).localizedCaseInsensitiveContains(q) ||
                matchesKind ||
                (item.externalId?.localizedCaseInsensitiveContains(q) ?? false)
        }
        .sorted { first, second in
            switch sort {
            case .name:
                return first.name.localizedStandardCompare(second.name) == .orderedAscending
            case .source:
                if first.providerId != second.providerId { return first.providerId < second.providerId }
                return first.name.localizedStandardCompare(second.name) == .orderedAscending
            case .version:
                return (first.latestVersion ?? "").localizedStandardCompare(second.latestVersion ?? "") == .orderedDescending
            }
        }
    }

    /// 能否走「全部更新」直接完成（与 AppState.updateAll 的筛选口径保持一致）
    static func canDirectUpdate(_ item: UpdateItem) -> Bool {
        guard !item.needsSudo, !item.requiresLogin, !item.isSystemComponent else { return false }
        guard !SelfUpdateService.isSelfUpdateItem(item) else { return false }
        if item.providerId == "apps" && (item.caskToken == nil || item.caskToken?.isEmpty == true) { return false }
        return true
    }

    private var filteredItems: [UpdateItem] {
        Self.filter(appState.items, searchText: searchText, category: categoryFilter, sort: sortOrder)
    }

    private func isCompleted(_ item: UpdateItem) -> Bool {
        switch appState.updateStatuses[item.id] {
        case .success, .handoff: return true
        default: return false
        }
    }

    private var directGroup: [UpdateItem] {
        filteredItems.filter { !isCompleted($0) && Self.canDirectUpdate($0) }
    }

    private var attentionGroup: [UpdateItem] {
        filteredItems.filter { !isCompleted($0) && !Self.canDirectUpdate($0) }
    }

    private var completedGroup: [UpdateItem] {
        filteredItems.filter { isCompleted($0) }
    }

    private var updatableCount: Int {
        appState.pendingItems.filter { Self.canDirectUpdate($0) }.count
    }

    private var detectedMasAppsCount: Int {
        inventoryService?.items.filter({ $0.sourceId == "mas" }).count ?? 0
    }

    private var shouldShowMasBanner: Bool {
        guard !isMasNoticeDismissed else { return false }
        return ToolPaths.mas() == nil
    }

    private var visibleErrors: [(providerId: String, message: String)] {
        appState.lastErrors
            .filter { !appState.scanningProviders.contains($0.key) }
            .sorted { $0.key < $1.key }
            .map { (providerId: $0.key, message: $0.value) }
    }

    // MARK: - Body

    public var body: some View {
        Group {
            if appState.isLoading && appState.items.isEmpty {
                scanningState
            } else if appState.items.isEmpty {
                VStack(spacing: 0) {
                    noticeStack
                        .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
                    // 状态诚实性：全源失败 ≠ 全部最新。errors 非空时显示失败态而非绿色勾。
                    if !appState.lastErrors.isEmpty {
                        allSourcesFailedState
                    } else if appState.canShowLatest {
                        upToDateState
                    } else {
                        notScannedState
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        summaryCard
                        noticeStack

                        if filteredItems.isEmpty {
                            searchEmptyState
                                .frame(height: 260)
                        } else {
                            if !directGroup.isEmpty {
                                itemGroup(title: L10n.tr("scan.group.direct"), systemImage: "bolt.fill", tint: DesignSystem.Colors.accent, items: directGroup)
                            }
                            if !attentionGroup.isEmpty {
                                itemGroup(title: L10n.tr("scan.group.attention"), systemImage: "hand.raised.fill", tint: DesignSystem.Colors.warning, items: attentionGroup)
                            }
                            if !completedGroup.isEmpty {
                                itemGroup(title: L10n.tr("scan.group.completed"), systemImage: "checkmark.circle.fill", tint: DesignSystem.Colors.textTertiary, items: completedGroup)
                            }
                        }
                    }
                    .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
                    .padding(.bottom, DesignSystem.Spacing.scrollBottomInset)
                }
            }
        }
        .alert(L10n.tr("settings.mas.alert.title"), isPresented: $masInstaller.showConfirmDialog) {
            Button(L10n.tr("settings.mas.alert.start")) {
                Task { await masInstaller.runInstall(appState: appState) }
            }
            Button(L10n.tr("common.cancel"), role: .cancel) {}
        } message: {
            Text(L10n.tr("settings.mas.alert.message"))
        }
        .alert(L10n.tr("settings.mas.alert.status_title"), isPresented: Binding(
            get: { masInstaller.errorMessage != nil || masInstaller.successMessage != nil },
            set: { _ in
                masInstaller.errorMessage = nil
                masInstaller.successMessage = nil
            }
        )) {
            Button(L10n.tr("common.ok")) {}
        } message: {
            if let err = masInstaller.errorMessage {
                Text(err)
            } else if let ok = masInstaller.successMessage {
                Text(ok)
            }
        }
    }

    // MARK: - 分组卡片

    private func itemGroup(title: String, systemImage: String, tint: Color, items: [UpdateItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DSGroupHeader(title, count: items.count, systemImage: systemImage, tint: tint)
            // 使用急切布局的 VStack 而非 LazyVStack：待更新数量通常较少，
            // 可避免 macOS SwiftUI 在主窗已打开且后台更新 items 时偶发计数已刷新但行未物化的问题。
            VStack(spacing: 0) {
                ForEach(items) { item in
                    if item.id != items.first?.id { DSHairline(leadingInset: 64) }
                    ScanRowView(
                        item: item,
                        appState: appState,
                        isSelected: selectedItemId == item.id && appState.pendingDetail != nil,
                        onSelect: { inspect(item) },
                        onDetail: { inspect(item) }
                    )
                }
            }
            .dsCard()
        }
    }

    private func inspect(_ item: UpdateItem) {
        selectedItemId = item.id
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.88)) {
            appState.pendingDetail = .scan(item: item)
        }
    }

    // MARK: - 概览卡

    private var breakdownSegments: [(sourceId: String, count: Int)] {
        appState.ecosystemBreakdown
            .map { (sourceId: $0.providerId, count: $0.count) }
            .sorted { $0.count > $1.count }
    }

    private var summaryCard: some View {
        ViewThatFits(in: .horizontal) {
            // 宽屏横排概览卡
            HStack(alignment: .center, spacing: 20) {
                if appState.isUpdatingAll, let prog = appState.updateAllProgress, prog.total > 0 {
                    batchProgressSummary(prog)
                } else {
                    pendingSummary(distributionMaxWidth: 380)
                }

                Spacer(minLength: 12)

                batchActionColumn(alignment: .trailing)
            }
            .padding(20)

            // 窄空间竖排布局（打开 Inspector 后自动切换）
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    if appState.isUpdatingAll, let prog = appState.updateAllProgress, prog.total > 0 {
                        batchProgressSummary(prog)
                    } else {
                        pendingSummaryHeader
                    }
                    Spacer(minLength: 8)
                    batchUpdateButton
                }

                if !appState.isUpdatingAll && appState.remainingCount > 0 {
                    VStack(alignment: .leading, spacing: 8) {
                        DSSourceDistributionBar(segments: breakdownSegments, height: 6)
                        DSWrapLayout(spacing: 12, lineSpacing: 6) {
                            ForEach(breakdownSegments.prefix(6), id: \.sourceId) { seg in
                                DSSourceLegendItem(sourceId: seg.sourceId, name: EcosystemTheme.displayName(for: seg.sourceId), count: seg.count)
                            }
                        }
                    }
                }

                if !appState.isUpdatingAll {
                    Text(batchFootnote)
                        .font(.system(size: 10.5))
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
        }
        .background(
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.card, style: .continuous)
                .fill(DesignSystem.Colors.card)
                .overlay(
                    // 概览卡专属：右上角极淡的强调色光晕，让它与普通列表卡区分开
                    RadialGradient(
                        colors: [Color.accentColor.opacity(0.10), .clear],
                        center: .topTrailing,
                        startRadius: 0,
                        endRadius: 340
                    )
                    .clipShape(RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.card, style: .continuous))
                )
                .shadow(color: DesignSystem.Colors.cardShadow, radius: 3, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.card, style: .continuous)
                .strokeBorder(DesignSystem.Colors.cardStroke, lineWidth: 0.5)
        )
    }

    private var batchUpdateButton: some View {
        Button {
            Task { await appState.updateAll() }
        } label: {
            HStack(spacing: 7) {
                if appState.isUpdatingAll {
                    ProgressView().controlSize(.small).tint(.white)
                    Text(L10n.tr("scan.updating"))
                } else {
                    Image(systemName: "arrow.down.circle.fill")
                    Text(L10n.tr("common.update_all"))
                    if updatableCount > 0 {
                        Text("\(updatableCount)")
                            .monospacedDigit()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.white.opacity(0.22)))
                    }
                }
            }
        }
        .buttonStyle(DSCapsuleButtonStyle(kind: .prominent, compact: false))
        .disabled(appState.isUpdatingAll || updatableCount == 0)
        .help(L10n.tr("scan.update_all.help"))
    }

    private func batchActionColumn(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 8) {
            batchUpdateButton
            Text(batchFootnote)
                .font(.system(size: 10.5))
                .foregroundStyle(DesignSystem.Colors.textTertiary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .frame(maxWidth: 220, alignment: .trailing)
        }
    }

    private var batchFootnote: String {
        let skipped = appState.pendingItems.count - updatableCount
        if updatableCount == 0 && skipped > 0 { return L10n.tr("scan.hero.manual_only") }
        if skipped > 0 { return L10n.format("scan.hero.extra_manual", skipped) }
        return L10n.tr("scan.hero.serial_note")
    }

    private var pendingSummaryHeader: some View {
        let remaining = appState.remainingCount
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(remaining)")
                .font(DesignSystem.Typography.metricHero)
                .monospacedDigit()
                .foregroundStyle(remaining > 0 ? DesignSystem.Colors.textPrimary : DesignSystem.Colors.textSecondary)
                .contentTransition(.numericText())
            VStack(alignment: .leading, spacing: 2) {
                Text(remaining > 0 ? L10n.tr("scan.hero.unit.updates") : L10n.tr("scan.hero.unit.pending"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                Text(summaryDetail)
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func pendingSummary(distributionMaxWidth: CGFloat) -> some View {
        let remaining = appState.remainingCount
        VStack(alignment: .leading, spacing: 10) {
            pendingSummaryHeader

            if remaining > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    DSSourceDistributionBar(segments: breakdownSegments, height: 6)
                        .frame(maxWidth: distributionMaxWidth)
                    DSWrapLayout(spacing: 12, lineSpacing: 6) {
                        ForEach(breakdownSegments.prefix(6), id: \.sourceId) { seg in
                            DSSourceLegendItem(sourceId: seg.sourceId, name: EcosystemTheme.displayName(for: seg.sourceId), count: seg.count)
                        }
                    }
                }
            }
        }
    }

    private var summaryDetail: String {
        let remaining = appState.remainingCount
        if remaining == 0 {
            // 本次列表全部处理完毕；不等于「全部最新」，所以只陈述事实
            let done = completedGroup.count
            return done > 0 ? L10n.format("scan.hero.done_summary", done) : L10n.tr("scan.hero.none_pending")
        }
        let attention = appState.pendingItems.count - updatableCount
        if attention > 0 {
            return L10n.format("scan.hero.mixed_summary", updatableCount, attention)
        }
        return L10n.tr("scan.hero.all_direct")
    }

    private func batchProgressSummary(_ prog: (current: Int, total: Int, currentItemName: String)) -> some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(DesignSystem.Colors.field, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: CGFloat(max(0, prog.current - 1)) / CGFloat(prog.total) + 0.5 / CGFloat(prog.total))
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: prog.current)
                Text("\(prog.current)/\(prog.total)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 58, height: 58)

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.format("scan.progress.current", prog.currentItemName))
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(L10n.format("scan.progress.detail", prog.current, prog.total))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .monospacedDigit()
                    .lineLimit(2)
            }
        }
    }

    // MARK: - 告警与提示

    @ViewBuilder
    private var noticeStack: some View {
        VStack(spacing: 10) {
            if !appState.errorBannerDismissed && !visibleErrors.isEmpty {
                errorBanner
            }
            if !appState.scanningProviders.isEmpty && !appState.items.isEmpty {
                scanningStrip
            }
            if shouldShowMasBanner {
                masMissingBanner
            }
        }
    }

    private var errorBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.warning)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 5) {
                Text(L10n.format("scan.error_banner", visibleErrors.count))
                    .font(DesignSystem.Typography.bodyBold)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                ForEach(visibleErrors, id: \.providerId) { error in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle()
                            .fill(EcosystemTheme.color(for: error.providerId))
                            .frame(width: 5, height: 5)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                        Text(Self.friendlyErrorMessage(providerId: error.providerId, raw: error.message))
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                            .lineLimit(2)
                    }
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 6) {
                Button(L10n.tr("common.rescan")) {
                    Task { await appState.reloadAll() }
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                .disabled(appState.isLoading)

                // 只收起横幅，不清空 lastErrors：「已是最新」等结论仍按真实错误判断
                Button(L10n.tr("common.dismiss_banner")) {
                    appState.errorBannerDismissed = true
                }
                .buttonStyle(.plain)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textTertiary)
            }
        }
        .padding(14)
        .dsTintedCard(DesignSystem.Colors.warning)
    }

    static func friendlyErrorMessage(providerId: String, raw: String) -> String {
        let name = EcosystemTheme.displayName(for: providerId)

        let sep = L10n.currentCode == "zh-Hans" ? "：" : ": "
        // ProviderError 的 errorDescription 已是面向用户的本地化文案，只补来源名
        for known in ["抓取失败", "解析失败", "工具执行失败", "不支持此命令", "超时", "解析返回结果失败", "未找到", "管理员权限", "登录凭据", "fetch failed", "parse failed", "Command failed", "does not support", "Timed out", "Failed to parse", "not found", "Administrator privileges", "Sign-in credentials"] where raw.contains(known) {
            return "\(name)\(sep)\(raw)"
        }

        let lower = raw.lowercased()
        if lower.contains("timed out") || lower.contains("timeout") || lower.contains("timedout") {
            return L10n.format("scan.error.timeout", name)
        }
        if lower.contains("parsing failed") {
            return L10n.format("scan.error.parse", name)
        }
        if lower.contains("not found") || lower.contains("no such file") {
            return L10n.format("scan.error.missing", name)
        }
        if lower.contains("network") || lower.contains("offline") || lower.contains("unreachable") {
            return L10n.format("scan.error.network", name)
        }
        if lower.contains("permission denied") || lower.contains("operation not permitted") {
            return L10n.format("scan.error.permission", name)
        }
        return L10n.format("scan.error.generic", name)
    }

    private var scanningStrip: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            let listSep = L10n.currentCode == "zh-Hans" ? "、" : ", "
            Text(L10n.format("scan.still_checking", appState.scanningProviders.sorted().map { EcosystemTheme.displayName(for: $0) }.joined(separator: listSep)))
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .dsCard(cornerRadius: 10)
    }

    private var masMissingBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "bag.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(EcosystemTheme.appStore))

            VStack(alignment: .leading, spacing: 2) {
                Text(detectedMasAppsCount > 0 ? L10n.format("scan.mas.banner.found", detectedMasAppsCount) : L10n.tr("scan.mas.banner.enable"))
                    .font(DesignSystem.Typography.bodyBold)
                Text(L10n.tr("scan.mas.banner.subtitle"))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            CommandChip(command: "brew install mas", copied: $copiedMasCommand)

            Button {
                masInstaller.promptInstall()
            } label: {
                if masInstaller.isInstalling {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini).tint(.white)
                        Text(L10n.tr("common.installing"))
                    }
                } else {
                    Text(L10n.tr("scan.mas.install_button"))
                }
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .prominent))
            .disabled(masInstaller.isInstalling)

            Button {
                isMasNoticeDismissed = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.tr("common.dismiss_tip"))
            .accessibilityLabel(L10n.tr("common.dismiss_tip"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .dsCard()
    }

    // MARK: - 整页状态

    private var scanningState: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.08)).frame(width: 84, height: 84)
                ProgressView().controlSize(.large)
            }
            Text(L10n.format("scan.checking_sources", appState.providers.count))
                .font(.system(size: 15, weight: .semibold))
            HStack(spacing: 8) {
                ForEach(appState.providers.map(\.id), id: \.self) { id in
                    let scanning = appState.scanningProviders.contains(id)
                    HStack(spacing: 5) {
                        if scanning {
                            ProgressView().controlSize(.mini)
                        } else if appState.lastErrors[id] != nil {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DesignSystem.Colors.warning)
                        } else {
                            Image(systemName: "checkmark").foregroundStyle(DesignSystem.Colors.success)
                        }
                        Text(EcosystemTheme.displayName(for: id))
                    }
                    .font(DesignSystem.Typography.meta.weight(.medium))
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .dsCard(cornerRadius: 12)
                }
            }
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var upToDateState: some View {
        DSEmptyStateView(
            style: .success(systemImage: "checkmark.seal.fill"),
            title: L10n.tr("scan.latest.title"),
            subtitle: appState.lastScanDate.map { L10n.format("scan.latest.subtitle_time", appState.providers.count, L10n.formatShortTime($0)) } ?? L10n.format("scan.latest.subtitle", appState.providers.count)
        )
        .scaleEffect(hasAppeared ? 1.0 : (reduceMotion ? 1.0 : 0.94))
        .opacity(hasAppeared ? 1.0 : 0.0)
        .onAppear {
            if reduceMotion {
                hasAppeared = true
            } else {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.78)) { hasAppeared = true }
            }
        }
    }

    private var notScannedState: some View {
        DSEmptyStateView(
            style: .neutral(systemImage: "arrow.triangle.2.circlepath"),
            title: L10n.tr("scan.idle.title"),
            subtitle: L10n.tr("scan.idle.subtitle")
        ) {
            Button {
                Task { await appState.reloadAll() }
            } label: {
                Label(L10n.tr("common.start_scan"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .prominent, compact: false))
            .disabled(appState.isLoading)
            .padding(.top, 4)
        }
    }

    private var allSourcesFailedState: some View {
        DSEmptyStateView(
            style: .warning(systemImage: "exclamationmark.triangle.fill"),
            title: L10n.tr("scan.failed.title"),
            subtitle: L10n.format("scan.failed.subtitle", appState.lastErrors.count)
        ) {
            Button {
                Task { await appState.reloadAll() }
            } label: {
                Label(L10n.tr("common.rescan"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .secondary, compact: false))
            .disabled(appState.isLoading)
            .padding(.top, 4)
        }
    }

    private var searchEmptyState: some View {
        DSEmptyStateView(
            style: .neutral(systemImage: "magnifyingglass"),
            title: L10n.tr("scan.filtered_empty.title"),
            subtitle: L10n.tr("scan.filtered_empty.subtitle")
        )
    }
}

/// 只读命令展示胶囊：等宽显示 + 一键复制（界面只展示，不执行）
struct CommandChip: View {
    let command: String
    @Binding var copied: Bool

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
        } label: {
            HStack(spacing: 6) {
                Text(command)
                    .font(DesignSystem.Typography.version)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .lineLimit(1)
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(copied ? DesignSystem.Colors.success : DesignSystem.Colors.textTertiary)
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(DesignSystem.Colors.field, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(copied ? L10n.tr("common.copied") : L10n.tr("common.copy_command"))
        .fixedSize()
    }
}
