import XCTest
import AppKit
import SwiftUI
@testable import upmac

final class ScanListViewRefreshTests: XCTestCase {
    private final class MutableProvider: UpdateProvider, @unchecked Sendable {
        let id: String
        let displayName: String
        var nextItems: [UpdateItem]
        var delayMs: UInt64

        init(id: String, displayName: String, delayMs: UInt64 = 10, items: [UpdateItem] = []) {
            self.id = id
            self.displayName = displayName
            self.delayMs = delayMs
            self.nextItems = items
        }

        func isAvailable() async -> Bool { true }
        func fetchOutdated() async throws -> [UpdateItem] {
            if delayMs > 0 {
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
            }
            return nextItems
        }
        func update(_ item: UpdateItem) async throws -> UpdateResult {
            UpdateResult(ok: true, newVersion: item.latestVersion)
        }
    }

    private func findScrollView(in view: NSView) -> NSScrollView? {
        if let sv = view as? NSScrollView { return sv }
        for sub in view.subviews {
            if let hit = findScrollView(in: sub) { return hit }
        }
        return nil
    }

    @MainActor
    func testScanListUpdatesEagerlyAfterBackgroundScan() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let tmpState = FileManager.default.temporaryDirectory
            .appendingPathComponent("upmac-scan-refresh-\(UUID().uuidString).json").path
        defer { try? FileManager.default.removeItem(atPath: tmpState) }

        let brew = MutableProvider(id: "brew", displayName: "Homebrew", delayMs: 20, items: [])
        let npm = MutableProvider(id: "npm", displayName: "npm", delayMs: 40, items: [])
        let state = AppState(providers: [brew, npm], statePath: tmpState)

        let view = ScanListView(
            appState: state,
            searchText: "",
            categoryFilter: .all,
            sortOrder: .source
        )
        .preferredColorScheme(.dark)

        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000, width: 760, height: 700),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: NSSize(width: 760, height: 700))
        window.contentView = hosting
        window.orderBack(nil)

        // 首轮空扫描 → 处于「一切都是最新的」，无列表 ScrollView
        await state.reloadAll()
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(state.remainingCount, 0)
        XCTAssertNil(findScrollView(in: hosting))

        // 次轮扫出 2 项待更新（模拟主窗已打开且非 key 状态下收到更新）
        let item1 = UpdateItem(providerId: "brew", name: "kettu", currentVersion: "0.1.103", latestVersion: "0.1.106", kind: .cask)
        let item2 = UpdateItem(providerId: "npm", name: "codex-acp", currentVersion: "2.17.0", latestVersion: "2.18.0", kind: .cli)
        brew.nextItems = [item1]
        npm.nextItems = [item2]
        await state.reloadAll()
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(state.remainingCount, 2)

        let filtered = ScanListView.filter(state.items, searchText: "", category: .all, sort: .source)
        XCTAssertEqual(filtered.map(\.id).sorted(), [item1.id, item2.id].sorted())

        // VStack 急切布局：ScrollView 文档高度必须已覆盖概览卡 + 2 条行高，而非仅剩空概览卡
        let sv = try XCTUnwrap(findScrollView(in: hosting))
        let docHeight2 = sv.documentView?.frame.height ?? 0
        XCTAssertGreaterThan(docHeight2, 320, "2 项更新的列表应已急切展开，实际 docHeight=\(docHeight2)")

        // 第三轮在原列表基础上再新增 2 项，文档高度应同步增长约 2 行（≥ 100pt）
        brew.nextItems.append(UpdateItem(providerId: "brew", name: "workbuddy-ai", currentVersion: "5.12.5", latestVersion: "5.13.4", kind: .cask))
        npm.nextItems.append(UpdateItem(providerId: "npm", name: "codebuddy-code", currentVersion: "2.191.6", latestVersion: "2.191.9", kind: .cli))
        await state.reloadAll()
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(state.remainingCount, 4)

        let docHeight4 = findScrollView(in: hosting)?.documentView?.frame.height ?? 0
        XCTAssertGreaterThanOrEqual(docHeight4 - docHeight2, 100, "新增 2 项后列表高度应立即增长，2项=\(docHeight2), 4项=\(docHeight4)")
    }

    func testScanListUsesEagerVStackForGroups() throws {
        let path = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/upmac/UI/ScanListView.swift")
        let source = try String(contentsOf: path, encoding: .utf8)
        XCTAssertFalse(source.contains("LazyVStack("), "ScanListView 分组卡片不应使用 LazyVStack，避免后台更新时计数已刷新但列表行未物化")
    }
}
