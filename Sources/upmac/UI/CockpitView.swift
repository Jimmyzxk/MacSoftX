import SwiftUI
import AppKit

public enum NavigationTab: Hashable {
    case scan
    case allSoftware
    case recommended
    case cleanup
    case ignored
}

public enum CategoryFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case app = "应用"
    case cli = "命令行"
    public var id: String { rawValue }
}

public enum SortOrder: String, CaseIterable, Identifiable {
    case name = "名称"
    case source = "来源"
    case version = "版本"
    public var id: String { rawValue }
}

/// 主窗：三栏「侧栏 · 内容画布 · 检查器」
///
/// 旧版依赖 NavigationSplitView + NSToolbar：侧栏被锁死不可折叠、还要延迟从 NSToolbar
/// 里摘掉折叠按钮。新版改为自绘三栏：
/// - 侧栏：系统 sidebar 材质 + 中性着色层（不再是不透明蓝绿渐变），顶部是交通灯区与品牌、
///   一张诚实的扫描状态卡，下面是 System Settings 风格的彩色小图标导航；
/// - 内容：标题栏隐藏后，页面标题、搜索、排序、扫描直接放进画布顶部，标题即导航；
/// - 检查器：点击任一行在右侧滑出详情，不再弹出独立浮窗遮挡主窗。
public struct CockpitView: View {
    @ObservedObject public var appState: AppState
    @StateObject private var inventoryService: InventoryService
    @ObservedObject private var selfUpdate = SelfUpdateService.shared

    @State private var selectedTab: NavigationTab = .scan
    @State private var searchText: String = ""
    @State private var categoryFilter: CategoryFilter = .all
    @State private var sortOrder: SortOrder = .source

    @State private var selectedScanItemId: String? = nil
    @State private var selectedInventoryItemId: String? = nil
    @State private var selectedSourceFilter: String? = nil
    @State private var showOnlyManualInstall: Bool = false
    @State private var pendingInspectorAfterTabSwitch: AppState.DetailPayload? = nil

    @FocusState private var isSearchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openWindow) private var openWindow

    public init(appState: AppState, inventoryService: InventoryService? = nil) {
        self.appState = appState
        self._inventoryService = StateObject(wrappedValue: inventoryService ?? InventoryService())
    }

    /// 仅供离屏预览 / 截图注入初始页
    init(appState: AppState, inventoryService: InventoryService, initialTab: NavigationTab) {
        self.appState = appState
        self._inventoryService = StateObject(wrappedValue: inventoryService)
        self._selectedTab = State(initialValue: initialTab)
    }

    private var isLoading: Bool {
        switch selectedTab {
        case .scan: return appState.isLoading
        case .allSoftware, .recommended: return inventoryService.isLoading
        case .cleanup, .ignored: return false
        }
    }

    private var isInspectorVisible: Bool { appState.pendingDetail != nil }

    // MARK: - 过滤结果（键盘导航与跨页提示共用）

    private var filteredScanItems: [UpdateItem] {
        ScanListView.filter(appState.items, searchText: searchText, category: categoryFilter, sort: sortOrder)
    }

    private var filteredInventoryItems: [InventoryItem] {
        AllSoftwareView.filter(
            inventoryService.items,
            searchText: searchText,
            category: categoryFilter,
            sort: sortOrder,
            source: selectedSourceFilter,
            onlyUnmanaged: showOnlyManualInstall
        )
    }

    private var allSoftwareSearchMatchCount: Int {
        guard !searchText.isEmpty else { return 0 }
        return AllSoftwareView.filter(inventoryService.items, searchText: searchText, category: .all, sort: .name, source: nil, onlyUnmanaged: false).count
    }

    private var scanSearchMatchCount: Int {
        guard !searchText.isEmpty else { return 0 }
        return ScanListView.filter(appState.items, searchText: searchText, category: .all, sort: .name).count
    }

    private func moveSelection(delta: Int) {
        guard !isSearchFocused else { return }
        if selectedTab == .scan {
            let list = filteredScanItems
            guard !list.isEmpty else { return }
            let next: UpdateItem
            if let currentId = selectedScanItemId, let idx = list.firstIndex(where: { $0.id == currentId }) {
                next = list[min(max(0, idx + delta), list.count - 1)]
            } else {
                next = delta > 0 ? list[0] : list[list.count - 1]
            }
            selectedScanItemId = next.id
            if isInspectorVisible { appState.pendingDetail = .scan(item: next) }
        } else if selectedTab == .allSoftware {
            let list = filteredInventoryItems
            guard !list.isEmpty else { return }
            let next: InventoryItem
            if let currentId = selectedInventoryItemId, let idx = list.firstIndex(where: { $0.id == currentId }) {
                next = list[min(max(0, idx + delta), list.count - 1)]
            } else {
                next = delta > 0 ? list[0] : list[list.count - 1]
            }
            selectedInventoryItemId = next.id
            if isInspectorVisible { appState.pendingDetail = .inventory(item: next) }
        }
    }

    private func select(_ tab: NavigationTab, source: String? = nil, manual: Bool = false) {
        selectedTab = tab
        selectedSourceFilter = source
        showOnlyManualInstall = manual
        if tab == .allSoftware || tab == .recommended {
            Task { await inventoryService.ensureLoaded() }
        }
    }

    private func closeInspector() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.88)) {
            appState.pendingDetail = nil
        }
    }

    /// 扫描结果变更时异步标记主窗口重新布局与绘制，防止后台/非 key 状态下内容停留在旧帧
    private func scheduleMainWindowRedraw() {
        DispatchQueue.main.async {
            guard let window = NSApp?.windows.first(where: { WindowManager.isMainWindow($0) && $0.isVisible }),
                  let contentView = window.contentView else { return }
            contentView.needsLayout = true
            contentView.needsDisplay = true
            window.viewsNeedDisplay = true
        }
    }

    public var body: some View {
        GeometryReader { proxy in
            let compactSidebar = isInspectorVisible && proxy.size.width < 1160
            HStack(spacing: 0) {
                sidebarPane(width: compactSidebar ? 196 : DesignSystem.Spacing.sidebarWidth)

                contentPane
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()

                if let payload = appState.pendingDetail {
                    SoftwareInspectorView(
                        appState: appState,
                        inventoryService: inventoryService,
                        payload: payload,
                        onClose: closeInspector
                    )
                    .frame(width: DesignSystem.Spacing.inspectorWidth)
                    .clipped()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.88), value: isInspectorVisible)
        .frame(minWidth: 980, minHeight: 640)
        .background(DesignSystem.Colors.canvas.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .top)
        .background { shortcutsOverlay }
        .background {
            WindowAccessor { window in
                // 标题只用于 WindowManager 防多开匹配；标题栏本身隐藏，品牌由侧栏承担
                window.title = "Macsoft X"
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.titlebarSeparatorStyle = .none
                window.styleMask.insert(.fullSizeContentView)
                window.isMovableByWindowBackground = false
                window.appearance = AppearanceManager.shared.appearance.nsAppearance
            }
        }
        .onChange(of: selectedTab) { _, newTab in
            // 跨页「去接管」时保留目标检查器，普通切页则收起检查器避免展示上一页对象
            if let pending = pendingInspectorAfterTabSwitch {
                pendingInspectorAfterTabSwitch = nil
                appState.pendingDetail = pending
            } else {
                appState.pendingDetail = nil
            }
            if newTab == .allSoftware || newTab == .recommended {
                Task { await inventoryService.ensureLoaded() }
            }
        }
        .onChange(of: appState.items.map(\.id)) { _, _ in
            scheduleMainWindowRedraw()
        }
        .onChange(of: appState.scanState) { _, _ in
            scheduleMainWindowRedraw()
        }
        .task {
            selfUpdate.scheduleInitialCheckIfNeeded()
            await inventoryService.ensureLoaded()
        }
        .alert("有更新正在进行", isPresented: $appState.pendingQuitConfirmation) {
            Button("仍然退出", role: .destructive) {
                NSApplication.shared.terminate(nil)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出将中断正在进行的更新。确定要退出吗？")
        }
    }

    // MARK: - 侧栏

    private func sidebarPane(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // 交通灯区（标题栏已隐藏，此处保留拖拽热区）
            Color.clear
                .frame(height: 38)
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())

            HStack(spacing: 10) {
                BrandAppIconView(size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    BrandWordmark(fontSize: 14)
                    Text("软件更新中心")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)

            SidebarStatusCard(appState: appState) {
                select(.scan)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    SidebarSectionLabel("资料库")

                    SidebarNavRow(
                        title: "待更新",
                        symbol: "arrow.down",
                        tint: Color.accentColor,
                        isSelected: selectedTab == .scan,
                        count: appState.remainingCount,
                        emphasizeCount: true
                    ) { select(.scan) }

                    SidebarNavRow(
                        title: "全部软件",
                        symbol: "square.grid.2x2.fill",
                        tint: Color(red: 0.36, green: 0.40, blue: 0.92),
                        isSelected: selectedTab == .allSoftware && !showOnlyManualInstall,
                        count: inventoryService.items.count
                    ) { select(.allSoftware) }

                    SidebarNavRow(
                        title: "手动安装",
                        symbol: "hand.point.up.left.fill",
                        tint: Color(red: 0.47, green: 0.55, blue: 0.64),
                        isSelected: selectedTab == .allSoftware && showOnlyManualInstall,
                        count: inventoryService.orphanCount
                    ) { select(.allSoftware, manual: true) }

                    SidebarNavRow(
                        title: "常用软件",
                        symbol: "sparkles",
                        tint: Color(red: 0.62, green: 0.36, blue: 0.94),
                        isSelected: selectedTab == .recommended,
                        count: RecommendedCatalog.all.count
                    ) { select(.recommended) }

                    SidebarSectionLabel("维护")
                        .padding(.top, 12)

                    SidebarNavRow(
                        title: "卸载与清理",
                        symbol: "trash.fill",
                        tint: Color(red: 0.95, green: 0.33, blue: 0.40),
                        isSelected: selectedTab == .cleanup,
                        count: nil
                    ) { select(.cleanup) }

                    SidebarNavRow(
                        title: "已忽略",
                        symbol: "eye.slash.fill",
                        tint: Color(red: 0.56, green: 0.56, blue: 0.60),
                        isSelected: selectedTab == .ignored,
                        count: appState.ignoreRules.count
                    ) { select(.ignored) }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
            .scrollIndicators(.hidden)

            sidebarFooter
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .clipped()
        .background(SidebarBackground())
        .overlay(alignment: .trailing) {
            Rectangle().fill(DesignSystem.Colors.hairline).frame(width: 0.5)
        }
    }

    private var sidebarFooter: some View {
        VStack(spacing: 0) {
            if let release = selfUpdate.availableRelease {
                Button {
                    WindowManager.openOrFocusSettingsWindow(openWindow: openWindow)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        Text("发现新版 v\(release.version)")
                            .font(DesignSystem.Typography.meta.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Color.accentColor.opacity(0.8))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .dsTintedCard(Color.accentColor, cornerRadius: 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .help("打开设置并一键更新 Macsoft X")
            }

            DSHairline()
                .padding(.horizontal, 14)
            HStack(spacing: 8) {
                SidebarFooterButton(title: "设置", symbol: "gearshape") {
                    WindowManager.openOrFocusSettingsWindow(openWindow: openWindow)
                }
                .help("打开设置 (⌘,)")

                Spacer(minLength: 4)

                Text(AppVersion.display)
                    .font(DesignSystem.Typography.version)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    // MARK: - 内容画布

    private var pageTitle: String {
        switch selectedTab {
        case .scan: return "待更新"
        case .allSoftware:
            if showOnlyManualInstall { return "手动安装" }
            if let source = selectedSourceFilter { return source }
            return "全部软件"
        case .recommended: return "常用软件"
        case .cleanup: return "卸载与清理"
        case .ignored: return "已忽略"
        }
    }

    private var pageSubtitle: String {
        switch selectedTab {
        case .scan:
            if appState.isLoading {
                let n = appState.scanningProviders.count
                return n > 0 ? "正在检查 \(n) 个来源…" : "正在扫描…"
            }
            if let last = appState.lastScanDate {
                return "上次扫描 \(last.formatted(date: .omitted, time: .shortened)) · \(appState.providers.count) 个来源"
            }
            return "尚未扫描"
        case .allSoftware:
            if inventoryService.isLoading { return "正在整理软件清单…" }
            if showOnlyManualInstall {
                return "点选应用，在右侧检测是否可由 Homebrew 接管"
            }
            return "\(inventoryService.appCount) 个应用 · \(inventoryService.cliCount) 个命令行工具 · 覆盖 \(inventoryService.coveredSourcesCount) 个来源"
        case .recommended:
            return "精选 AI 应用、开发工具与常用软件，通过 Homebrew 一键安装"
        case .cleanup:
            return "所有删除一律移入废纸篓，随时可以放回原处"
        case .ignored:
            return appState.ignoreRules.isEmpty ? "被忽略的更新会出现在这里" : "\(appState.ignoreRules.count) 条忽略规则"
        }
    }

    private var contentPane: some View {
        VStack(spacing: 0) {
            pageHeader

            if !searchText.isEmpty {
                if selectedTab == .scan && allSoftwareSearchMatchCount > scanSearchMatchCount {
                    crossPageJumpBanner(title: "全部软件中有 \(allSoftwareSearchMatchCount) 项匹配「\(searchText)」", targetTab: .allSoftware)
                } else if selectedTab == .allSoftware && scanSearchMatchCount > allSoftwareSearchMatchCount {
                    crossPageJumpBanner(title: "待更新中有 \(scanSearchMatchCount) 项匹配「\(searchText)」", targetTab: .scan)
                }
            }

            Group {
                switch selectedTab {
                case .scan:
                    ScanListView(
                        appState: appState,
                        inventoryService: inventoryService,
                        searchText: searchText,
                        categoryFilter: categoryFilter,
                        sortOrder: sortOrder,
                        selectedItemId: $selectedScanItemId
                    )
                case .allSoftware:
                    AllSoftwareView(
                        appState: appState,
                        inventoryService: inventoryService,
                        searchText: searchText,
                        categoryFilter: categoryFilter,
                        sortOrder: sortOrder,
                        selectedItemId: $selectedInventoryItemId,
                        selectedSourceFilter: $selectedSourceFilter,
                        onlyShowUnmanaged: $showOnlyManualInstall
                    )
                case .recommended:
                    RecommendedSoftwareView(
                        appState: appState,
                        inventoryService: inventoryService,
                        searchText: searchText
                    ) { inv in
                        searchText = ""
                        selectedSourceFilter = nil
                        showOnlyManualInstall = false
                        selectedInventoryItemId = inv.id
                        pendingInspectorAfterTabSwitch = .inventory(item: inv)
                        selectedTab = .allSoftware
                    }
                case .cleanup:
                    CleanupView(appState: appState, inventoryService: inventoryService)
                case .ignored:
                    ignoredRulesView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            bottomStatusBar
        }
    }

    private var pageHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(pageTitle)
                    .font(DesignSystem.Typography.largeTitle)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(pageSubtitle)
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minWidth: 0, alignment: .leading)

            Spacer(minLength: 8)

            if selectedTab == .scan || selectedTab == .allSoftware || selectedTab == .recommended {
                DSSearchField(
                    placeholder: selectedTab == .recommended ? "搜索推荐软件或命令行工具" : "搜索名称、来源或路径",
                    text: $searchText,
                    width: isInspectorVisible ? 160 : 220,
                    focus: $isSearchFocused
                )
                .help("搜索 (⌘F)")

                if selectedTab == .scan || selectedTab == .allSoftware {
                    Menu {
                        Picker("类别", selection: $categoryFilter) {
                            ForEach(CategoryFilter.allCases) { filter in
                                Text(filter.rawValue).tag(filter)
                            }
                        }
                        .pickerStyle(.inline)

                        Picker("排序", selection: $sortOrder) {
                            ForEach(SortOrder.allCases) { order in
                                Text("按\(order.rawValue)排序").tag(order)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        HeaderIconLabel(
                            symbol: categoryFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill",
                            isActive: categoryFilter != .all
                        )
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(categoryFilter == .all ? "筛选与排序" : "筛选：\(categoryFilter.rawValue)")
                }

                Button {
                    triggerScan()
                } label: {
                    let buttonTitle: String = {
                        switch selectedTab {
                        case .scan: return "检查更新"
                        case .allSoftware: return "重新整理"
                        default: return "刷新状态"
                        }
                    }()
                    Label(buttonTitle, systemImage: "arrow.clockwise")
                        .symbolEffect(.rotate, options: .repeating, isActive: isLoading && !reduceMotion)
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary, compact: false))
                .disabled(isLoading)
                .help("立即扫描 (⌘R)")
            }
        }
        .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
        .padding(.top, 20)
        .padding(.bottom, 14)
        .background {
            Color.clear
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
        }
    }

    private func triggerScan() {
        Task {
            if selectedTab == .scan {
                await appState.reloadAll()
            } else if selectedTab == .allSoftware || selectedTab == .recommended {
                await inventoryService.refresh()
            }
        }
    }

    private func crossPageJumpBanner(title: String, targetTab: NavigationTab) -> some View {
        Button {
            select(targetTab)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.accent)
                Text(title)
                    .font(DesignSystem.Typography.meta.weight(.medium))
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(1)
                Spacer()
                Text("前往")
                    .font(DesignSystem.Typography.meta.weight(.semibold))
                    .foregroundStyle(DesignSystem.Colors.accent)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(DesignSystem.Colors.accent)
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            .dsTintedCard(DesignSystem.Colors.accent, cornerRadius: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
        .padding(.bottom, 10)
    }

    // MARK: - 底部状态栏

    private var bottomStatusBar: some View {
        HStack(spacing: 6) {
            switch selectedTab {
            case .scan:
                if appState.isLoading {
                    ProgressView().controlSize(.mini)
                    Text("正在扫描：\(appState.scanningProviders.sorted().map { EcosystemTheme.displayName(for: $0) }.joined(separator: "、"))")
                        .lineLimit(1)
                } else if !appState.lastErrors.isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DesignSystem.Colors.warning)
                    Text("\(appState.lastErrors.count) 个来源未完成扫描，结果可能不完整")
                } else if appState.lastScanDate != nil {
                    Image(systemName: "checkmark.circle").foregroundStyle(DesignSystem.Colors.textTertiary)
                    Text("\(appState.providers.count) 个来源均已完成扫描")
                } else {
                    Text("尚未扫描")
                }
            case .allSoftware:
                if inventoryService.isLoading {
                    ProgressView().controlSize(.mini)
                    Text("正在整理软件清单…")
                } else if let last = inventoryService.lastScanDate {
                    Text("清单整理于 \(last.formatted(date: .omitted, time: .shortened)) · 共 \(inventoryService.items.count) 项")
                } else {
                    Text("清单尚未整理")
                }
            case .recommended:
                Image(systemName: "checkmark.shield").foregroundStyle(DesignSystem.Colors.textTertiary)
                Text("全部推荐软件均通过 Homebrew 官方源安装，不会静默提权")
            case .cleanup:
                Image(systemName: "lock.shield").foregroundStyle(DesignSystem.Colors.textTertiary)
                Text("删除前逐项核验路径与库存完整性，所有文件只会移入废纸篓")
            case .ignored:
                Text("恢复后，下次扫描会重新列出这些更新")
            }

            Spacer(minLength: 8)

            if (selectedTab == .scan || selectedTab == .allSoftware) && !isInspectorVisible {
                Text("↑↓ 选择 · ⌘F 搜索 · ⌘R 扫描")
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                    .lineLimit(1)
            }
        }
        .font(DesignSystem.Typography.meta)
        .monospacedDigit()
        .foregroundStyle(DesignSystem.Colors.textSecondary)
        .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
        .frame(height: 30)
        .overlay(alignment: .top) { DSHairline() }
    }

    // MARK: - 已忽略

    private var ignoredRulesView: some View {
        Group {
            if appState.ignoreRules.isEmpty {
                DSEmptyStateView(
                    style: .neutral(systemImage: "eye.slash"),
                    title: "没有被忽略的软件",
                    subtitle: "在待更新列表中右键某一项，或在详情面板里选择「忽略」"
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        DSGroupHeader("忽略规则", count: appState.ignoreRules.count) {
                            Button("全部恢复") { appState.restoreAll() }
                                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                        }
                        LazyVStack(spacing: 0) {
                            ForEach(Array(appState.ignoreRules.enumerated()), id: \.element.id) { index, rule in
                                if index > 0 { DSHairline(leadingInset: 64) }
                                IgnoredRuleRow(rule: rule) {
                                    appState.restore(rule: rule)
                                }
                            }
                        }
                        .dsCard()
                    }
                    .padding(.horizontal, DesignSystem.Spacing.contentHorizontal)
                    .padding(.bottom, DesignSystem.Spacing.scrollBottomInset)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 快捷键

    private var shortcutsOverlay: some View {
        Group {
            Button("") { isSearchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
            Button("") { select(.scan) }
                .keyboardShortcut("1", modifiers: .command)
            Button("") { select(.allSoftware) }
                .keyboardShortcut("2", modifiers: .command)
            Button("") { select(.cleanup) }
                .keyboardShortcut("3", modifiers: .command)
            Button("") { if !isLoading { triggerScan() } }
                .keyboardShortcut("r", modifiers: .command)
            Button("") { closeInspector() }
                .keyboardShortcut(.escape, modifiers: [])
            Button("") { moveSelection(delta: -1) }
                .keyboardShortcut(.upArrow, modifiers: [])
            Button("") { moveSelection(delta: 1) }
                .keyboardShortcut(.downArrow, modifiers: [])
        }
        .opacity(0)
        .allowsHitTesting(false)
    }
}

// MARK: - 侧栏组件

/// 侧栏底：系统 sidebar 材质（真实窗口里透出桌面）+ 中性着色层（离屏渲染或材质失效时依旧完整）
private struct SidebarBackground: View {
    var body: some View {
        ZStack {
            VisualEffectBackground(material: .sidebar, blendingMode: .withinWindow)
            DesignSystem.Colors.sidebarTint
        }
    }
}

private struct SidebarSectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(DesignSystem.Colors.textTertiary)
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 4)
    }
}

/// 侧栏导航行：System Settings 风格彩色小图标砖
private struct SidebarNavRow: View {
    let title: String
    let symbol: String
    let tint: Color
    let isSelected: Bool
    let count: Int?
    var emphasizeCount: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(LinearGradient(colors: [tint.opacity(0.88), tint], startPoint: .top, endPoint: .bottom))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                    )

                Text(title)
                    .font(DesignSystem.Typography.body.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let count, count > 0 {
                    if emphasizeCount {
                        Text("\(count)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .frame(minWidth: 20, minHeight: 18)
                            .background(Capsule().fill(Color.accentColor))
                    } else {
                        Text("\(count)")
                            .font(DesignSystem.Typography.number)
                            .monospacedDigit()
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                    }
                }
            }
            .padding(.leading, 6)
            .padding(.trailing, 8)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.15) : (isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 侧栏状态卡：一眼看出「现在需不需要处理」，措辞严格按扫描结果，不夸大
private struct SidebarStatusCard: View {
    @ObservedObject var appState: AppState
    let onTap: () -> Void

    private enum Tone { case progress, pending, warning, latest, idle }

    private var tone: Tone {
        if appState.isLoading && appState.items.isEmpty { return .progress }
        if appState.remainingCount > 0 { return .pending }
        if !appState.lastErrors.isEmpty { return .warning }
        if appState.canShowLatest { return .latest }
        return .idle
    }

    private var title: String {
        switch tone {
        case .progress: return "正在检查更新"
        case .pending: return "\(appState.remainingCount) 项更新可用"
        case .warning: return appState.items.isEmpty ? "本次扫描未完成" : "部分来源扫描失败"
        case .latest: return "已是最新"
        case .idle: return "尚未完成扫描"
        }
    }

    private var subtitle: String {
        if appState.isLoading { return "正在扫描 \(appState.scanningProviders.count) 个来源…" }
        if tone == .warning { return "\(appState.lastErrors.count) 个来源获取失败" }
        if let last = appState.lastScanDate { return "上次扫描 \(last.formatted(date: .omitted, time: .shortened))" }
        return "点击开始扫描"
    }

    private var tint: Color {
        switch tone {
        case .progress, .idle: return DesignSystem.Colors.textSecondary
        case .pending: return DesignSystem.Colors.accent
        case .warning: return DesignSystem.Colors.warning
        case .latest: return DesignSystem.Colors.success
        }
    }

    private var symbol: String {
        switch tone {
        case .progress: return "arrow.triangle.2.circlepath"
        case .pending: return "arrow.down.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .latest: return "checkmark.seal.fill"
        case .idle: return "clock"
        }
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Group {
                        if tone == .progress {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: symbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(tint)
                        }
                    }
                    .frame(width: 20, height: 20)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(DesignSystem.Typography.bodyBold)
                            .foregroundStyle(DesignSystem.Colors.textPrimary)
                            .monospacedDigit()
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }

                if tone == .pending {
                    DSSourceDistributionBar(segments: appState.ecosystemBreakdown.map { (sourceId: $0.providerId, count: $0.count) }, height: 5)
                }
            }
            .padding(11)
            .dsCard(cornerRadius: 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SidebarFooterButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 13))
                Text(title)
                    .font(DesignSystem.Typography.body)
            }
            .foregroundStyle(DesignSystem.Colors.textSecondary)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// 页头图标按钮外观（筛选菜单）
private struct HeaderIconLabel: View {
    let symbol: String
    let isActive: Bool

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(isActive ? DesignSystem.Colors.accent : DesignSystem.Colors.textSecondary)
            .frame(width: 30, height: 28)
            .background(DesignSystem.Colors.field, in: RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.control, style: .continuous)
                    .strokeBorder(DesignSystem.Colors.cardStroke, lineWidth: 0.5)
            )
            .contentShape(Rectangle())
    }
}

/// 已忽略规则行
private struct IgnoredRuleRow: View {
    let rule: IgnoreRule
    let onRestore: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        HStack(spacing: DesignSystem.Spacing.m) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(EcosystemTheme.color(for: rule.providerId).opacity(0.12))
                Image(systemName: "eye.slash")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(EcosystemTheme.color(for: rule.providerId))
            }
            .frame(width: DesignSystem.RowMetrics.iconSize, height: DesignSystem.RowMetrics.iconSize)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.name)
                        .font(DesignSystem.Typography.bodyBold)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if rule.scope == .forever {
                        DSBadge("永久忽略", color: DesignSystem.Colors.warning)
                    } else if let until = rule.until {
                        DSBadge(neutral: "至 \(until.formatted(date: .numeric, time: .omitted))", systemImage: "clock")
                    }
                }

                HStack(spacing: 5) {
                    Circle()
                        .fill(EcosystemTheme.color(for: rule.providerId))
                        .frame(width: DesignSystem.Spacing.dotSize, height: DesignSystem.Spacing.dotSize)
                    Text(EcosystemTheme.displayName(for: rule.providerId))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                    Text("·").foregroundStyle(DesignSystem.Colors.textTertiary)
                    Text("添加于 \(rule.createdAt.formatted(date: .numeric, time: .omitted))")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                        .monospacedDigit()
                }
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button("恢复") { onRestore() }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
        }
        .padding(.horizontal, DesignSystem.RowMetrics.horizontalPadding)
        .frame(height: DesignSystem.RowMetrics.rowHeight)
        .background(isHovered ? DesignSystem.Colors.rowHoverBackground : Color.clear)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

// MARK: - AppKit 桥接

/// NSVisualEffectView 包装（侧栏真实材质）
struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// 原生窗口属性配置器
public struct WindowAccessor: NSViewRepresentable {
    public let configure: (NSWindow) -> Void

    public init(configure: @escaping (NSWindow) -> Void) {
        self.configure = configure
    }

    public func makeNSView(context: Context) -> NSView {
        WindowConfiguringView(configure: configure)
    }

    public func updateNSView(_ nsView: NSView, context: Context) {
        if let configuringView = nsView as? WindowConfiguringView {
            configuringView.configure = configure
        }
        if let window = nsView.window {
            configure(window)
        }
    }

    private final class WindowConfiguringView: NSView {
        var configure: (NSWindow) -> Void

        init(configure: @escaping (NSWindow) -> Void) {
            self.configure = configure
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                configure(window)
            }
        }
    }
}
