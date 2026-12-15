import XCTest
import AppKit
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
}
