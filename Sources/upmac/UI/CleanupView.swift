import SwiftUI
import AppKit

public enum CleanupSubSection: String, CaseIterable, Identifiable {
    case software = "可卸载软件"
    case leftovers = "发现的残留"
    public var id: String { rawValue }
}

/// 清理页（两区块：可卸载软件 + 发现的残留孤儿文件）
/// 严格遵循 docs/07 §2、docs/08 状态诚实性原则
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
    @State private var isProcessing: Bool = false
    @State private var showTrashConfirmAlert: Bool = false
    @State private var cleanupResultBanner: String? = nil
    @State private var outcome: CleanupOutcome = .success
    private var resultColor: Color {
        switch outcome {
        case .success: return DesignSystem.Colors.success
        case .partial: return DesignSystem.Colors.warning
        case .failure: return DesignSystem.Colors.error
        }
    }
    @State private var isSuspectedExpanded: Bool = false

    // 悬浮行状态
    @State private var hoveredItemId: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(appState: AppState, inventoryService: InventoryService) {
        self.appState = appState
        self.inventoryService = inventoryService
    }

    // 过滤掉系统保护应用的可卸载项
    private var filteredSoftware: [InventoryItem] {
        inventoryService.items.filter { item in
            // 排除 Apple 核心应用（com.apple. 或 /System 目录）
            if let bid = item.bundleId, bid.hasPrefix("com.apple.") { return false }
            if let path = item.path, path.hasPrefix("/System") { return false }

            // 分类过滤
            switch categoryFilter {
            case .all: break
            case .app:
                guard item.kind == .app else { return false }
            case .cli:
                guard item.kind == .cli else { return false }
            }

            // 搜索过滤
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return item.name.lowercased().contains(q) ||
                   item.sourceDisplayName.lowercased().contains(q) ||
                   (item.bundleId?.lowercased().contains(q) ?? false)
        }
    }

    private var confirmedLeftovers: [LeftoverItem] {
        leftovers.filter { $0.confidence == .confirmed }
    }

    private var suspectedLeftovers: [LeftoverItem] {
        leftovers.filter { $0.confidence == .suspected || $0.confidence == .toConfirm }
    }

    private var safeLeftovers: [LeftoverItem] {
        leftovers.filter { $0.category == .safe }
    }

    private var cautionLeftovers: [LeftoverItem] {
        leftovers.filter { $0.category == .caution }
    }

    private var selectedLeftoversCount: Int {
        leftovers.filter { $0.isSelected }.count
    }

    private var selectedLeftoversSize: Int64 {
        leftovers.filter { $0.isSelected }.reduce(0) { $0 + $1.sizeInBytes }
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 顶部子分段选择器与工具条
            headerToolbar

            // 结果通知条（若有）
            if let banner = cleanupResultBanner {
                HStack(spacing: DesignSystem.Spacing.s) {
                    Image(systemName: outcome == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(resultColor)
                    Text(banner)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                    Spacer()
                    Button {
                        cleanupResultBanner = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭通知")
                }
                .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
                .padding(.vertical, 7)
                .background(resultColor.opacity(0.12))
                .overlay(alignment: .bottom) { DSHairline() }
            }

            // 主体内容
            Group {
                switch activeSection {
                case .software:
                    softwareListView
                case .leftovers:
                    leftoversListView
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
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
            Text("将把已选的 \(selectedLeftoversCount) 项残留文件（共 \(ByteCountFormatter.string(fromByteCount: selectedLeftoversSize, countStyle: .file))）移入废纸篓。\n文件可随时在 macOS 废纸篓中还原。")
        }
    }

    // MARK: - 1. 顶部工具条（与主列表 16pt 基准线严格对齐，segmented Picker 隐藏空标签消除左侧偏移）
    private var headerToolbar: some View {
        HStack(spacing: DesignSystem.Spacing.m) {
            Picker("清理视图", selection: $activeSection) {
                Text("可卸载软件 (\(filteredSoftware.count))").tag(CleanupSubSection.software)
                Text("发现的残留 (\(leftovers.count))").tag(CleanupSubSection.leftovers)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 268)

            Spacer(minLength: 8)

            if activeSection == .software {
                // 搜索框（与主工具栏同款风格）
                HStack(spacing: DesignSystem.Spacing.xs) {
                    Image(systemName: "magnifyingglass")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                    TextField("搜索软件名称或来源", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(DesignSystem.Typography.body)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.textSecondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清除搜索")
                    }
                }
                .padding(.horizontal, DesignSystem.Spacing.s)
                .padding(.vertical, DesignSystem.Spacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                        .fill(DesignSystem.Colors.subtleFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                        .strokeBorder(DesignSystem.Colors.hairline, lineWidth: 0.5)
                )
                .frame(width: 176)

                // 分类选择
                Picker("类别", selection: $categoryFilter) {
                    ForEach(CategoryFilter.allCases) { cat in
                        Text(cat.rawValue).tag(cat)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 148)
            } else {
                Button {
                    Task {
                        await scanLeftovers()
                    }
                } label: {
                    Label("立即扫描", systemImage: "arrow.clockwise")
                        .symbolEffect(.rotate, options: .repeating, isActive: isScanningLeftovers && !reduceMotion)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isScanningLeftovers || isProcessing)
            }
        }
        .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
        .padding(.vertical, DesignSystem.Spacing.s)
        .background(DesignSystem.Colors.barBackground)
        .overlay(alignment: .bottom) { DSHairline() }
    }

    // MARK: - 2. 区块 A：可卸载软件列表（与 Scan/Inventory 共享 56pt 行高、36pt 图标与 16pt 对齐基线）
    @ViewBuilder
    private var softwareListView: some View {
        if filteredSoftware.isEmpty {
            DSEmptyStateView(
                style: .neutral(systemImage: "magnifyingglass"),
                title: "未找到可卸载软件",
                subtitle: searchText.isEmpty ? "当前分类下暂无可卸载项目" : "尝试换个关键词或切换分类"
            )
        } else {
            ScrollView {
                LazyVStack(spacing: DesignSystem.Spacing.rowSpacing) {
                    ForEach(filteredSoftware) { item in
                        softwareRow(item)
                    }
                }
                .padding(DesignSystem.Spacing.listOuterPadding)
            }
        }
    }

    @ViewBuilder
    private func softwareRow(_ item: InventoryItem) -> some View {
        let isHovered = hoveredItemId == item.id

        HStack(spacing: DesignSystem.Spacing.m) {
            // 图标 36pt（与 ScanRowView / InventoryRowView 统一）
            AppIconView(
                name: item.name,
                softwareKind: item.kind,
                sourceId: item.sourceId,
                path: item.path,
                size: DesignSystem.RowMetrics.iconSize
            )

            // 两行结构（行 1：名称 13pt medium；行 2：来源 · 等宽版本 · 路径）
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 4) {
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

                    if let path = item.path {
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

            Spacer(minLength: 8)

            // Hover 显现「卸载」按钮（占位稳态 opacity，行布局不跳动）
            Button {
                selectedItemForUninstall = item
            } label: {
                Label("卸载", systemImage: "trash")
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignSystem.Colors.error)
            .controlSize(.small)
            .disabled(isProcessing || UninstallService.shared.resolveUninstallMethod(for: item).unavailableReason != nil)
            .help(UninstallService.shared.resolveUninstallMethod(for: item).unavailableReason ?? "卸载")
            .opacity(isHovered ? 1.0 : 0.0)
            .allowsHitTesting(isHovered)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: isHovered)
        }
        .padding(.horizontal, DesignSystem.RowMetrics.horizontalPadding)
        .frame(height: DesignSystem.RowMetrics.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                .fill(isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                hoveredItemId = item.id
            } else if hoveredItemId == item.id {
                hoveredItemId = nil
            }
        }
    }

    // MARK: - 3. 区块 B：发现的残留列表
    private var leftoversListView: some View {
        VStack(spacing: 0) {
            if isScanningLeftovers {
                VStack(spacing: DesignSystem.Spacing.m) {
                    Spacer()
                    ProgressView()
                        .controlSize(.regular)
                    Text("正在扫描孤儿残留文件…")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if inventoryService.loadState != .complete {
                Text(inventoryService.isLoading ? "正在核对软件库存…" : "软件库存不完整，已暂停残留清理。请重新扫描。")
                    .foregroundStyle(DesignSystem.Colors.warning)
                Button("重新扫描") {
                    Task { await inventoryService.refresh(); await scanLeftovers() }
                }.disabled(inventoryService.isLoading)
            } else if leftovers.isEmpty {
                DSEmptyStateView(
                    style: .success(systemImage: "checkmark.shield.fill"),
                    title: "未发现孤儿残留文件",
                    subtitle: "规则库中暂未检测到已卸载软件遗留的无主配置或缓存"
                )
            } else {
                // 顶部统计条：确认残留 N 项 / 疑似 M 项（分开关，疑似默认折叠，宁缺毋滥原则）
                HStack(spacing: DesignSystem.Spacing.m) {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.accent)
                        Text("确认残留 \(confirmedLeftovers.count) 项")
                            .font(DesignSystem.Typography.bodyBold)
                            .monospacedDigit()
                            .foregroundStyle(DesignSystem.Colors.textPrimary)
                    }

                    Text("·").foregroundStyle(DesignSystem.Colors.textTertiary)

                    HStack(spacing: 6) {
                        Image(systemName: "questionmark.circle.fill")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.warning)
                        Text("疑似 \(suspectedLeftovers.count) 项")
                            .font(DesignSystem.Typography.bodyMedium)
                            .monospacedDigit()
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                    }

                    Spacer()

                    // 疑似项折叠开关（默认折叠）
                    if !suspectedLeftovers.isEmpty {
                        Button {
                            isSuspectedExpanded.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Text(isSuspectedExpanded ? "收起疑似项" : "展开疑似项 (\(suspectedLeftovers.count))")
                                Image(systemName: isSuspectedExpanded ? "chevron.up" : "chevron.down")
                            }
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
                .padding(.vertical, DesignSystem.Spacing.s)
                .background(DesignSystem.Colors.barBackground)
                .overlay(alignment: .bottom) { DSHairline() }

                ScrollView {
                    VStack(alignment: .leading, spacing: DesignSystem.Spacing.l) {
                        // 1. 确认残留分组（应用已卸载+名字强匹配，默认勾选安全项）
                        if !confirmedLeftovers.isEmpty {
                            leftoverCategoryGroup(
                                title: "确认残留（明确已卸载软件的日志与缓存，可安全清理）",
                                category: .safe,
                                items: confirmedLeftovers
                            )
                        }

                        // 2. 疑似残留分组（默认折叠，包含配置偏好或待核验项，默认不勾选）
                        if isSuspectedExpanded && !suspectedLeftovers.isEmpty {
                            leftoverCategoryGroup(
                                title: "疑似与待确认残留（含偏好配置或弱线索项，清理将丢失历史配置）",
                                category: .caution,
                                items: suspectedLeftovers
                            )
                        }
                    }
                    .padding(DesignSystem.Spacing.contentHorizontal)
                }

                // 底部移除确认操作条
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已选 \(selectedLeftoversCount) 项 · 共 \(ByteCountFormatter.string(fromByteCount: selectedLeftoversSize, countStyle: .file))")
                            .font(DesignSystem.Typography.bodyBold)
                            .monospacedDigit()
                            .foregroundStyle(DesignSystem.Colors.textPrimary)

                        Text("安全红线：所有清理一律移入废纸篓，可放回原处")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                    }

                    Spacer()

                    Button {
                        showTrashConfirmAlert = true
                    } label: {
                        if isTrashingLeftovers {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("移入废纸篓", systemImage: "trash.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignSystem.Colors.error)
                    .disabled(isProcessing || isTrashingLeftovers || selectedLeftoversCount == 0)
                }
                .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
                .padding(.vertical, 10)
                .background(DesignSystem.Colors.barBackground)
                .overlay(alignment: .top) { DSHairline() }
            }
        }
    }

    @ViewBuilder
    private func leftoverCategoryGroup(
        title: String,
        category: LeftoverCategory,
        items: [LeftoverItem]
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.s) {
            HStack {
                Text(title)
                    .font(DesignSystem.Typography.meta.weight(.semibold))
                    .foregroundStyle(category == .safe ? DesignSystem.Colors.accent : DesignSystem.Colors.warning)

                Spacer()

                Button(items.allSatisfy { $0.isSelected } ? "取消全选" : "全选") {
                    let shouldSelect = !items.allSatisfy { $0.isSelected }
                    for item in items {
                        if let idx = leftovers.firstIndex(where: { $0.id == item.id }) {
                            leftovers[idx].isSelected = shouldSelect
                        }
                    }
                }
                .buttonStyle(.plain)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.accent)
            }
            .padding(.horizontal, DesignSystem.Spacing.xs)

            VStack(spacing: DesignSystem.Spacing.rowSpacing) {
                ForEach(items) { item in
                    leftoverRow(item)
                }
            }
            .padding(6)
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

    private func confidenceColor(_ confidence: LeftoverConfidence) -> Color {
        switch confidence {
        case .confirmed:
            return DesignSystem.Colors.accent
        case .suspected:
            return DesignSystem.Colors.warning
        case .toConfirm:
            return DesignSystem.Colors.textSecondary
        }
    }

    @ViewBuilder
    private func leftoverRow(_ item: LeftoverItem) -> some View {
        HStack(spacing: DesignSystem.Spacing.s) {
            Toggle("", isOn: Binding(
                get: { item.isSelected },
                set: { newValue in
                    if let idx = leftovers.firstIndex(where: { $0.id == item.id }) {
                        leftovers[idx].isSelected = newValue
                    }
                }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(DesignSystem.Typography.bodyMedium)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    DSBadge(neutral: item.inferredAppName)
                    DSBadge(item.confidence.rawValue, color: confidenceColor(item.confidence))
                }

                Text(item.path)
                    .font(DesignSystem.Typography.version)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let reason = item.inferenceReason {
                    HStack(spacing: 4) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 10))
                        Text(reason)
                            .font(DesignSystem.Typography.meta)
                    }
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                    .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Text(item.formattedSize)
                .font(DesignSystem.Typography.version)
                .monospacedDigit()
                .foregroundStyle(DesignSystem.Colors.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, DesignSystem.Spacing.s)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                .fill(item.isSelected ? DesignSystem.Colors.accent.opacity(0.06) : Color.clear)
        )
    }

    // 扫描孤儿残留
    private func scanLeftovers() async {
        if isProcessing { return }
        isProcessing = true
        isScanningLeftovers = true
        defer {
            isScanningLeftovers = false
            isProcessing = false
        }
        leftovers = await inventoryService.leftovers()
    }

    // 批量清理已选孤儿残留
    private func trashSelectedLeftovers() {
        if isProcessing || isTrashingLeftovers { return }
        isProcessing = true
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
            isProcessing = false
            await scanLeftovers()
        }
    }
}
