import SwiftUI
import AppKit

/// 窗口管理辅助：统一窗口打开与激活入口，防重防多开
@MainActor
public enum WindowManager {

    /// 主窗口可能出现的标题（当前标题 + 历史版本兼容）
    static let mainWindowTitles: Set<String> = ["Macsoft X", "MSI", "UpMac"]

    static func isMainWindow(_ window: NSWindow) -> Bool {
        mainWindowTitles.contains(window.title)
    }

    /// 统一打开或聚焦主窗：已存在主窗口则前置，否则才调用 openWindow(id: "main")
    public static func openOrFocusMainWindow(openWindow: OpenWindowAction) {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = NSApp.windows.first(where: isMainWindow) {
            existing.deminiaturize(nil)
            existing.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
    }

    /// 统一打开或聚焦设置窗口
    public static func openOrFocusSettingsWindow(openWindow: OpenWindowAction) {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = NSApp.windows.first(where: { $0.title == "设置" || $0.title == "Settings" }) {
            existing.deminiaturize(nil)
            existing.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "settings")
        }
    }

    /// 将详情浮窗居中定位到主窗范围，若主窗不在屏幕上则屏幕居中兜底
    public static func centerDetailWindowRelativeToMainWindow(detailWindow: NSWindow) {
        if let mainWindow = NSApp.windows.first(where: { isMainWindow($0) && $0.isVisible && !$0.isMiniaturized }) {
            let mainFrame = mainWindow.frame
            let detailSize = detailWindow.frame.size
            let newX = mainFrame.origin.x + (mainFrame.width - detailSize.width) / 2.0
            let newY = mainFrame.origin.y + (mainFrame.height - detailSize.height) / 2.0
            detailWindow.setFrameOrigin(CGPoint(x: newX, y: newY))
        } else {
            detailWindow.center()
        }
    }

    /// 打开或聚焦独立详情窗（主窗口已改为内联 Inspector，此入口仅作兼容保留）
    public static func openOrFocusDetailWindow(openWindow: OpenWindowAction) {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = NSApp.windows.first(where: { $0.title == "详情" || $0.title == "Details" }) {
            existing.deminiaturize(nil)
            centerDetailWindowRelativeToMainWindow(detailWindow: existing)
            existing.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "detail")
        }
    }
}
