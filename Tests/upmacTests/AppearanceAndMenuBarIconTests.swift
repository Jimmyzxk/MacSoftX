import XCTest
import AppKit
import SwiftUI
@testable import upmac

final class AppearanceAndMenuBarIconTests: XCTestCase {

    func testMakeMenuBarTemplateImageSpecsAndPixels() throws {
        let img = BrandIconGeometry.makeMenuBarTemplateImage(pointSize: 18)
        XCTAssertEqual(img.size, NSSize(width: 18, height: 18))
        XCTAssertTrue(img.isTemplate)

        let bitmapReps = img.representations.compactMap { $0 as? NSBitmapImageRep }
        let rep1x = bitmapReps.first { $0.pixelsWide == 18 && $0.pixelsHigh == 18 }
        let rep2x = bitmapReps.first { $0.pixelsWide == 36 && $0.pixelsHigh == 36 }
        XCTAssertNotNil(rep1x, "应包含 18×18 (@1x) 位图表示")
        XCTAssertNotNil(rep2x, "应包含 36×36 (@2x) 位图表示")

        let rep = try XCTUnwrap(rep2x)

        // 外边距左上角 (0, 0) 应完全透明
        let corner = try XCTUnwrap(rep.colorAt(x: 0, y: 0))
        XCTAssertLessThan(corner.alphaComponent, 0.01)

        // 顶部 (x=3pt -> 6px, y=2pt -> 4px) 位于顶层叠片 (x=5..13pt) 之外，必须透明；
        // 同时确认图像没有上下颠倒（若颠倒则此处落在前层卡片 x=2..16pt 内变为实心）
        let topLeftMargin = try XCTUnwrap(rep.colorAt(x: 6, y: 4))
        XCTAssertLessThan(topLeftMargin.alphaComponent, 0.05)

        // 顶层叠片中心 (x=9pt -> 18px, y=2pt -> 4px) 应为实心纯黑
        let topStrip = try XCTUnwrap(rep.colorAt(x: 18, y: 4))
        XCTAssertGreaterThan(topStrip.alphaComponent, 0.95)
        XCTAssertLessThan(topStrip.redComponent, 0.05)

        // 顶层与中层之间的间隙 (x=9pt -> 18px, y=3.5pt -> 7px) 应透明
        let topGap = try XCTUnwrap(rep.colorAt(x: 18, y: 7))
        XCTAssertLessThan(topGap.alphaComponent, 0.05)

        // 前层卡片实心区域 (x=4pt -> 8px, y=12pt -> 24px) 应为实心纯黑
        let frontSolid = try XCTUnwrap(rep.colorAt(x: 8, y: 24))
        XCTAssertGreaterThan(frontSolid.alphaComponent, 0.95)

        // 箭头镂空中心 (x=9pt -> 18px, y=12pt -> 24px) 应完全透明
        let arrowCutout = try XCTUnwrap(rep.colorAt(x: 18, y: 24))
        XCTAssertLessThan(arrowCutout.alphaComponent, 0.05)
    }

    @MainActor
    func testIsStatusBarWindowClassification() {
        let statusWin = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 32, height: 24),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        statusWin.level = .statusBar
        XCTAssertTrue(AppearanceManager.isStatusBarWindow(statusWin))

        let normalWin = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        normalWin.level = .normal
        XCTAssertFalse(AppearanceManager.isStatusBarWindow(normalWin))

        let popupWin = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 240),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        popupWin.level = .popUpMenu
        XCTAssertFalse(AppearanceManager.isStatusBarWindow(popupWin))
    }

    func testAppAppearanceNSAppearanceMapping() {
        XCTAssertNil(AppAppearance.system.nsAppearance)
        XCTAssertEqual(AppAppearance.light.nsAppearance?.name, .aqua)
        XCTAssertEqual(AppAppearance.dark.nsAppearance?.name, .darkAqua)
    }

    func testMenuBarPanelSizerTargetSizeAndTopAnchor() {
        // 高度低于下限时钳制到 120，高于可用空间时钳制到 maxAvailableHeight
        XCTAssertEqual(
            MenuBarPanelConfigurator.targetSize(fittingHeight: 40, maxAvailableHeight: 700, width: 360),
            NSSize(width: 360, height: 120)
        )
        XCTAssertEqual(
            MenuBarPanelConfigurator.targetSize(fittingHeight: 276.2, maxAvailableHeight: 700, width: 360),
            NSSize(width: 360, height: 277)
        )
        XCTAssertEqual(
            MenuBarPanelConfigurator.targetSize(fittingHeight: 950, maxAvailableHeight: 700, width: 360),
            NSSize(width: 360, height: 700)
        )

        // 变更高度时顶边 maxY 保持锚定，同时不超出屏幕右边界
        let old = NSRect(x: 2300, y: 1008, width: 360, height: 400)
        let visible = NSRect(x: 0, y: 0, width: 2560, height: 1411)
        let anchored = MenuBarPanelConfigurator.anchoredFrame(
            oldFrame: old,
            targetSize: NSSize(width: 360, height: 277),
            visibleFrame: visible
        )
        XCTAssertEqual(anchored.maxY, old.maxY)
        XCTAssertEqual(anchored.size, NSSize(width: 360, height: 277))
        XCTAssertEqual(anchored.maxX, visible.maxX)
    }

    func testMenuBarPanelPreferredFittingHeight() {
        // macOS 27 下 MenuBarExtraHostingView.fittingSize 恒为 0，应优先采信 ConfiguringView.bounds.height
        XCTAssertEqual(
            MenuBarPanelConfigurator.preferredFittingHeight(contentFittingHeight: 0, viewBoundsHeight: 288),
            288
        )
        XCTAssertEqual(
            MenuBarPanelConfigurator.preferredFittingHeight(contentFittingHeight: 462, viewBoundsHeight: 288),
            288
        )
        // bounds 尚未布局完成（<= 20）时回退到 contentView.fittingSize
        XCTAssertEqual(
            MenuBarPanelConfigurator.preferredFittingHeight(contentFittingHeight: 343, viewBoundsHeight: 0),
            343
        )
        XCTAssertEqual(
            MenuBarPanelConfigurator.preferredFittingHeight(contentFittingHeight: 0, viewBoundsHeight: 0),
            0
        )
    }

    @MainActor
    func testMenuBarBubbleShrinksFromTallErrorStateToEmptyErrorState() {
        let tmpState = FileManager.default.temporaryDirectory
            .appendingPathComponent("upmac-bubble-shrink-\(UUID().uuidString).json").path
        defer { try? FileManager.default.removeItem(atPath: tmpState) }
        let state = AppState(providers: [], statePath: tmpState)
        state.items = (0..<6).map { i in
            UpdateItem(providerId: "brew", name: "app-\(i)", currentVersion: "1.0.0", latestVersion: "2.0.0", kind: .cask)
        }
        state.lastErrors = ["npm": "timeout"]
        state.lastScanDate = Date()

        let hosting = NSHostingView(rootView: MenuBarBubbleView(appState: state).preferredColorScheme(.dark))
        hosting.frame = NSRect(origin: .zero, size: NSSize(width: MenuBarBubbleView.panelWidth, height: 600))
        hosting.layoutSubtreeIfNeeded()
        let tallHeight = hosting.fittingSize.height
        XCTAssertGreaterThan(tallHeight, 420)

        state.items = []
        hosting.layoutSubtreeIfNeeded()
        let shortHeight = hosting.fittingSize.height
        XCTAssertLessThan(shortHeight, 330)
        XCTAssertGreaterThan(shortHeight, 240)

        let target = MenuBarPanelConfigurator.targetSize(
            fittingHeight: MenuBarPanelConfigurator.preferredFittingHeight(
                contentFittingHeight: 0,
                viewBoundsHeight: shortHeight
            ),
            maxAvailableHeight: 1289,
            width: MenuBarBubbleView.panelWidth
        )
        XCTAssertEqual(target.width, MenuBarBubbleView.panelWidth)
        XCTAssertEqual(target.height, ceil(shortHeight))
    }

    @MainActor
    func testMenuBarBubbleDoesNotOverflowWidthWithLongVersions() {
        let tmpState = FileManager.default.temporaryDirectory
            .appendingPathComponent("upmac-bubble-test-\(UUID().uuidString).json").path
        defer { try? FileManager.default.removeItem(atPath: tmpState) }
        let state = AppState(providers: [], statePath: tmpState)
        state.items = [
            UpdateItem(
                providerId: "brew",
                name: "workbuddy-ai",
                currentVersion: "5.12.5.46571376-fa32a818",
                latestVersion: "5.13.4.47406245-82cc282b",
                kind: .cask
            ),
            UpdateItem(
                providerId: "brew",
                name: "kettu",
                currentVersion: "0.1.103",
                latestVersion: "0.1.106",
                kind: .cask
            ),
            UpdateItem(
                providerId: "npm",
                name: "@agentclientprotocol/codex-acp",
                currentVersion: "2.17.0",
                latestVersion: "2.18.0",
                kind: .cli
            ),
            UpdateItem(
                providerId: "npm",
                name: "@tencent-ai/codebuddy-code",
                currentVersion: "2.191.6",
                latestVersion: "2.191.9",
                kind: .cli
            ),
        ]

        let view = MenuBarBubbleView(appState: state)
            .preferredColorScheme(.dark)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: NSSize(width: MenuBarBubbleView.panelWidth, height: 600))
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize

        XCTAssertLessThanOrEqual(
            fitting.width,
            MenuBarBubbleView.panelWidth + 0.5,
            "长版本号 / 长包名不得撑破 360pt 菜单栏弹窗宽度，实际=\(fitting.width)"
        )
        XCTAssertGreaterThan(fitting.height, 260)
        XCTAssertLessThan(fitting.height, 520)
    }
}
