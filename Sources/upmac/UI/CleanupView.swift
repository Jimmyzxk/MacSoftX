import SwiftUI
import AppKit

public enum CleanupSubSection: String, CaseIterable, Identifiable {
    case software = "可卸载软件"
    case leftovers = "发现的残留"
    public var id: String { rawValue }
}

/// 清理页（两区块：可卸载软件 + 发现的残留孤儿文件）
/// 严格遵循 docs/07 §2、docs/08 状态诚实性原则：
/// - 库存未完整加载（`loadState != .complete`）时绝不展示「确认残留」，只给出暂停说明；
/// - 不可卸载项（`unavailableReason`）禁用按钮并在行内写明原因；
/// - 清理前先 `recheck` 复核，再由 LeftoverScanner 一律移入废纸篓（可还原）。
public struct CleanupView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var inventoryService: InventoryService

    @State private var activeSection: CleanupSubSection = .software
    @State private var searchText: String = ""
    @State private var categoryFilter: CategoryFilter = .all

    // 卸载弹窗
    @State private var selectedItemForUninstall: InventoryItem? = nil

    // 残留扫描状态
    @State private var leftovers: [LeftoverItem] = []
    @State private var isScanningLeftovers: Bool = false
    @State private var isTrashingLeftovers: Bool = false
    @State private var showTrashConfirmAlert: Bool = false
    @State private var cleanupResultBanner: String? = nil
    @State private var outcome: CleanupOutcome = .success
    @State private var isSuspectedExpanded: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(appState: AppState, inventoryService: InventoryService) {
        self.appState = appState
        self.inventoryService = inventoryService
    }

    private var resultColor: Color {
        switch outcome {
        case .success: return DesignSystem.Colors.success
        case .partial: return DesignSystem.Colors.warning
        case .failure: return DesignSystem.Colors.error
        }
    }

    // MARK: - 数据

    /// 过滤掉系统保护应用的可卸载项
    private var filteredSoftware: [InventoryItem] {
        inventoryService.items.filter { item in
            // 排除 Apple 核心应用（com.apple. 或 /System 目录）
            if let bid = item.bundleId, bid.hasPrefix("com.apple.") { return false }
            if let path = item.path, path.hasPrefix("/System") { return false }

            switch categoryFilter {
            case .all: break
            case .app:
                guard item.kind == .app else { return false }
            case .cli:
                guard item.kind == .cli else { return false }
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return item.name.lowercased().contains(q) ||
                   item.sourceDisplayName.lowercased().contains(q) ||
                   (item.bundleId?.lowercased().contains(q) ?? false)
        }
    }

    /// 库存是否已完整加载（残留判定的唯一前提）
    private var isInventoryComplete: Bool {
        inventoryService.loadState == .complete
    }

    private var confirmedLeftovers: [LeftoverItem] {
        leftovers.filter { $0.confidence == .confirmed }
    }

    private var suspectedLeftovers: [LeftoverItem] {
        leftovers.filter { $0.confidence == .suspected || $0.confidence == .toConfirm }
    }

    private var selectedLeftoversCount: Int {
        leftovers.filter { $0.isSelected }.count
    }

    private var selectedLeftoversSize: Int64 {
        leftovers.filter { $0.isSelected }.reduce(0) { $0 + $1.sizeInBytes }
    }

    private var totalLeftoversSize: Int64 {
        leftovers.reduce(0) { $0 + $1.sizeInBytes }
    }

    /// 分段标签上的残留计数：库存不完整时不给出数字，避免暗示「已确认」
    private var leftoverTabCount: Int? {
        isInventoryComplete ? leftovers.count : nil
    }

    // MARK: - Body

    public var body: some View {
        VStack(spacing: 0) {
            headerToolbar

            if let banner = cleanupResultBanner {
                resultBanner(banner)
                    .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
                    .padding(.bottom, DesignSystem.Spacing.m)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Group {
                switch activeSection {
                case .software:
                    softwareListView
                case .leftovers:
                    leftoversListView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: cleanupResultBanner)
        .sheet(item: $selectedItemForUninstall) { item in
            UninstallPlanSheet(item: item) {
                Task {
                    await inventoryService.refresh()
                    await scanLeftovers()
                }
            }
        }
        .task {
            await inventoryService.ensureLoaded()
            if leftovers.isEmpty {
                await scanLeftovers()
            }
        }
        .alert("确认移入废纸篓？", isPresented: $showTrashConfirmAlert) {
            Button("移入废纸篓", role: .destructive) {
                trashSelectedLeftovers()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将把已选的 \(selectedLeftoversCount) 项残留文件（共 \(ByteCountFormatter.string(fromByteCount: selectedLeftoversSize, countStyle: .file))）移入废纸篓。\n清理前会重新核对库存与文件状态，文件可随时在 macOS 废纸篓中还原。")
        }
    }

    // MARK: - 顶部工具条

    private var headerToolbar: some View {
        HStack(spacing: 10) {
            DSPillTabs(
                options: [
                    (value: CleanupSubSection.software, title: CleanupSubSection.software.rawValue, count: filteredSoftware.count),
                    (value: CleanupSubSection.leftovers, title: CleanupSubSection.leftovers.rawValue, count: leftoverTabCount)
                ],
                selection: $activeSection
            )

            Spacer(minLength: 8)

            if activeSection == .software {
                DSSearchField(placeholder: "搜索软件名称或来源", text: $searchText, width: 200)

                DSPillTabs(
                    options: CategoryFilter.allCases.map { (value: $0, title: $0.rawValue, count: nil) },
                    selection: $categoryFilter
                )
            } else {
                Button {
                    Task { await scanLeftovers() }
                } label: {
                    Label("重新扫描", systemImage: "arrow.clockwise")
                        .symbolEffect(.rotate, options: .repeating, isActive: isScanningLeftovers && !reduceMotion)
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary, compact: false))
                .disabled(isScanningLeftovers || isTrashingLeftovers)
                .help("重新扫描孤儿残留")
            }
        }
        .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
        .padding(.bottom, DesignSystem.Spacing.m)
    }

    private func resultBanner(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: outcome == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(resultColor)
            Text(text)
                .font(DesignSystem.Typography.bodyMedium)
                .foregroundStyle(DesignSystem.Colors.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 8)
            Button {
                cleanupResultBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭通知")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .dsTintedCard(resultColor, cornerRadius: 10)
    }

    // MARK: - 区块 A：可卸载软件

    @ViewBuilder
    private var softwareListView: some View {
        if inventoryService.items.isEmpty && inventoryService.isLoading {
            loadingState(title: "正在整理已安装软件…")
        } else if filteredSoftware.isEmpty {
            DSEmptyStateView(
                style: .neutral(systemImage: "magnifyingglass"),
                title: "未找到可卸载软件",
                subtitle: searchText.isEmpty ? "当前分类下暂无可卸载项目" : "尝试换个关键词或切换分类"
            )
        } else {
            let apps = filteredSoftware.filter { $0.kind == .app }
            let clis = filteredSoftware.filter { $0.kind == .cli }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    safetyNote(
                        systemImage: "shield.lefthalf.filled",
                        text: "卸载前会先展示完整方案：包管理器安装的软件使用对应命令卸载，其余应用移入废纸篓，系统内置应用已自动排除。"
                    )
                    if !apps.isEmpty {
                        softwareGroup(title: "应用", systemImage: "square.grid.2x2.fill", tint: EcosystemTheme.apps, items: apps)
                    }
                    if !clis.isEmpty {
                        softwareGroup(title: "命令行工具", systemImage: "terminal.fill", tint: EcosystemTheme.homebrew, items: clis)
                    }
                }
                .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
                .padding(.bottom, DesignSystem.Spacing.scrollBottomInset)
            }
        }
    }

    private func softwareGroup(title: String, systemImage: String, tint: Color, items: [InventoryItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DSGroupHeader(title, count: items.count, systemImage: systemImage, tint: tint)
            LazyVStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { DSHairline(leadingInset: 64) }
                    CleanupSoftwareRow(
                        item: item,
                        unavailableReason: UninstallService.shared.resolveUninstallMethod(for: item).unavailableReason,
                        // 只有「移入废纸篓」进行中才锁定行按钮；后台扫描残留不影响卸载入口
                        isBusy: isTrashingLeftovers,
                        onUninstall: { selectedItemForUninstall = item }
                    )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.card, style: .continuous))
            .dsCard()
        }
    }

    // MARK: - 区块 B：发现的残留

    @ViewBuilder
    private var leftoversListView: some View {
        if isScanningLeftovers {
            loadingState(title: "正在扫描孤儿残留文件…")
        } else if !isInventoryComplete {
            // 库存不完整：无法判断谁「已卸载」，必须暂停残留判定
            DSEmptyStateView(
                style: .warning(systemImage: "exclamationmark.shield.fill"),
                title: inventoryService.isLoading ? "正在核对软件库存…" : "软件库存不完整，已暂停残留清理",
                subtitle: inventoryService.isLoading
                    ? "库存核对完成后才会判定残留，避免把仍在使用的软件数据误判为残留。"
                    : "部分来源未能读取，无法确认哪些软件已卸载。请重新扫描库存后再试。"
            ) {
                Button {
                    Task { await inventoryService.refresh(); await scanLeftovers() }
                } label: {
                    Label("重新扫描", systemImage: "arrow.clockwise")
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary, compact: false))
                .disabled(inventoryService.isLoading || isScanningLeftovers || isTrashingLeftovers)
                .padding(.top, 4)
            }
        } else if leftovers.isEmpty {
            DSEmptyStateView(
                style: .success(systemImage: "checkmark.shield.fill"),
                title: "未发现孤儿残留文件",
                subtitle: "规则库中暂未检测到已卸载软件遗留的无主配置或缓存"
            )
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        leftoverOverviewCard

                        if !confirmedLeftovers.isEmpty {
                            leftoverGroup(
                                title: "确认残留",
                                subtitle: "软件已卸载且名称强匹配，日志与缓存默认勾选",
                                systemImage: "checkmark.seal.fill",
                                tint: DesignSystem.Colors.accent,
                                items: confirmedLeftovers
                            )
                        }

                        if !suspectedLeftovers.isEmpty {
                            if isSuspectedExpanded {
                                leftoverGroup(
                                    title: "疑似与待确认",
                                    subtitle: "含偏好配置或弱线索，清理将丢失历史配置，默认不勾选",
                                    systemImage: "questionmark.circle.fill",
                                    tint: DesignSystem.Colors.warning,
                                    items: suspectedLeftovers
                                )
                            } else {
                                suspectedCollapsedCard
                            }
                        }
                    }
                    .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
                    .padding(.bottom, DesignSystem.Spacing.scrollBottomInset)
                }

                trashActionBar
            }
        }
    }

    private var leftoverOverviewCard: some View {
        HStack(alignment: .center, spacing: 0) {
            overviewMetric(value: "\(confirmedLeftovers.count)", label: "确认残留", tint: DesignSystem.Colors.accent)
            metricDivider
            overviewMetric(value: "\(suspectedLeftovers.count)", label: "疑似 / 待确认", tint: DesignSystem.Colors.warning)
            metricDivider
            overviewMetric(value: ByteCountFormatter.string(fromByteCount: totalLeftoversSize, countStyle: .file), label: "合计占用", tint: DesignSystem.Colors.textPrimary)

            Spacer(minLength: 24)

            VStack(alignment: .trailing, spacing: 4) {
                Label("只移入废纸篓，可随时还原", systemImage: "arrow.uturn.backward.circle")
                    .font(DesignSystem.Typography.meta.weight(.medium))
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                Text("清理前会重新核对库存与文件变化")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .dsCard()
    }

    private func overviewMetric(value: String, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(DesignSystem.Typography.metricMedium)
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .contentTransition(.numericText())
            Text(label)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
        }
        .frame(minWidth: 64, alignment: .leading)
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(DesignSystem.Colors.hairline)
            .frame(width: 0.5, height: 32)
            .padding(.horizontal, 18)
    }

    private var suspectedCollapsedCard: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                isSuspectedExpanded = true
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "questionmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text("另有 \(suspectedLeftovers.count) 项疑似残留已折叠")
                        .font(DesignSystem.Typography.bodyMedium)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                    Text("线索较弱或包含偏好配置，宁缺毋滥，默认不参与清理")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                }
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Text("展开查看")
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .font(DesignSystem.Typography.meta.weight(.semibold))
                .foregroundStyle(DesignSystem.Colors.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dsTintedCard(DesignSystem.Colors.warning)
    }

    private func leftoverGroup(
        title: String,
        subtitle: String,
        systemImage: String,
        tint: Color,
        items: [LeftoverItem]
    ) -> some View {
        let allSelected = items.allSatisfy { $0.isSelected }
        let isSuspectedGroup = items.contains { $0.confidence != .confirmed }
        return VStack(alignment: .leading, spacing: 0) {
            DSGroupHeader(title, count: items.count, systemImage: systemImage, tint: tint) {
                HStack(spacing: 12) {
                    Text(subtitle)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if isSuspectedGroup {
                        Button("收起") {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                                isSuspectedExpanded = false
                            }
                        }
                        .buttonStyle(.plain)
                        .font(DesignSystem.Typography.meta.weight(.semibold))
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                    }
                    Button(allSelected ? "取消全选" : "全选") {
                        setSelection(!allSelected, for: items)
                    }
                    .buttonStyle(.plain)
                    .font(DesignSystem.Typography.meta.weight(.semibold))
                    .foregroundStyle(DesignSystem.Colors.accent)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { DSHairline(leadingInset: 42) }
                    CleanupLeftoverRow(
                        item: item,
                        confidenceColor: confidenceColor(item.confidence),
                        isSelected: Binding(
                            get: { item.isSelected },
                            set: { newValue in
                                if let idx = leftovers.firstIndex(where: { $0.id == item.id }) {
                                    leftovers[idx].isSelected = newValue
                                }
                            }
                        )
                    )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.card, style: .continuous))
            .dsCard()
        }
    }

    private var trashActionBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("已选 \(selectedLeftoversCount) 项 · 共 \(ByteCountFormatter.string(fromByteCount: selectedLeftoversSize, countStyle: .file))")
                    .font(DesignSystem.Typography.bodyBold)
                    .monospacedDigit()
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                Text("安全红线：所有清理一律移入废纸篓，可放回原处")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
            }

            Spacer(minLength: 12)

            Button {
                showTrashConfirmAlert = true
            } label: {
                if isTrashingLeftovers {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("正在核对并清理…")
                    }
                } else {
                    Label("移入废纸篓", systemImage: "trash")
                }
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .destructive, compact: false))
            .disabled(isScanningLeftovers || isTrashingLeftovers || selectedLeftoversCount == 0 || !isInventoryComplete)
        }
        .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
        .padding(.vertical, 12)
        .background(DesignSystem.Colors.card.opacity(0.92))
        .overlay(alignment: .top) { DSHairline() }
    }

    // MARK: - 共用小部件

    private func safetyNote(systemImage: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.accent)
            Text(text)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .dsTintedCard(DesignSystem.Colors.accent, cornerRadius: 10)
    }

    private func loadingState(title: String) -> some View {
        VStack(spacing: DesignSystem.Spacing.m) {
            ProgressView()
                .controlSize(.regular)
            Text(title)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func confidenceColor(_ confidence: LeftoverConfidence) -> Color {
        switch confidence {
        case .confirmed: return DesignSystem.Colors.accent
        case .suspected: return DesignSystem.Colors.warning
        case .toConfirm: return DesignSystem.Colors.textSecondary
        }
    }

    private func setSelection(_ selected: Bool, for items: [LeftoverItem]) {
        for item in items {
            if let idx = leftovers.firstIndex(where: { $0.id == item.id }) {
                leftovers[idx].isSelected = selected
            }
        }
    }

    // MARK: - 行为

    /// 扫描孤儿残留（库存不完整时 InventoryService 会直接返回空集）
    private func scanLeftovers() async {
        if isScanningLeftovers { return }
        isScanningLeftovers = true
        defer { isScanningLeftovers = false }
        leftovers = await inventoryService.leftovers()
    }

    /// 批量清理已选孤儿残留：先复核，复核通过才移入废纸篓
    private func trashSelectedLeftovers() {
        if isTrashingLeftovers || isScanningLeftovers { return }
        isTrashingLeftovers = true
        let selection = leftovers
        Task {
            if let verified = await inventoryService.recheck(selection) {
                let result = await LeftoverScanner.shared.trashLeftovers(verified)
                outcome = result.outcome
                cleanupResultBanner = result.summary
            } else {
                outcome = .failure
                cleanupResultBanner = "库存不完整或文件发生变化，已停止清理，请重新核对。"
            }
            isTrashingLeftovers = false
            await scanLeftovers()
        }
    }
}

// MARK: - 可卸载软件行

private struct CleanupSoftwareRow: View {
    let item: InventoryItem
    let unavailableReason: String?
    let isBusy: Bool
    let onUninstall: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: DesignSystem.Spacing.m) {
            AppIconView(
                name: item.name,
                softwareKind: item.kind,
                sourceId: item.sourceId,
                path: item.path,
                size: DesignSystem.RowMetrics.iconSize
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 5) {
                    Circle()
                        .fill(EcosystemTheme.color(for: item.sourceId))
                        .frame(width: DesignSystem.Spacing.dotSize, height: DesignSystem.Spacing.dotSize)
                    Text(item.sourceDisplayName)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Text("·")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                    Text(item.version)
                        .font(DesignSystem.Typography.version)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    if let reason = unavailableReason {
                        Text("·")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                        Label(reason, systemImage: "lock.fill")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.warning)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else if let path = item.path {
                        Text("·")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                        Text(path)
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 8)

            Button(action: onUninstall) {
                Label("卸载", systemImage: "trash")
            }
            .buttonStyle(DSCapsuleButtonStyle(kind: .destructive))
            .disabled(isBusy || unavailableReason != nil)
            .help(unavailableReason ?? "查看卸载方案")
            .accessibilityHint(unavailableReason ?? "打开卸载方案")
        }
        .padding(.horizontal, DesignSystem.RowMetrics.horizontalPadding)
        .frame(height: DesignSystem.RowMetrics.rowHeight)
        .background(isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
        .clipped()
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

// MARK: - 残留行

private struct CleanupLeftoverRow: View {
    let item: LeftoverItem
    let confidenceColor: Color
    @Binding var isSelected: Bool

    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Toggle("", isOn: $isSelected)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .accessibilityLabel("选择 \(item.name)")

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(DesignSystem.Typography.bodyMedium)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    DSBadge(neutral: item.inferredAppName)
                    DSBadge(item.confidence.rawValue, color: confidenceColor)
                    DSBadge(neutral: item.category.rawValue)
                }

                Text(item.path)
                    .font(DesignSystem.Typography.version)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                if let reason = item.inferenceReason {
                    Label(reason, systemImage: "info.circle")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Text(item.formattedSize)
                .font(DesignSystem.Typography.versionMedium)
                .monospacedDigit()
                .foregroundStyle(isSelected ? DesignSystem.Colors.textPrimary : DesignSystem.Colors.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, DesignSystem.RowMetrics.horizontalPadding)
        .padding(.vertical, 10)
        .background(
            isSelected
                ? DesignSystem.Colors.rowSelectedBackground.opacity(0.55)
                : (isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}
