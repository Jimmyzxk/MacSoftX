import SwiftUI
import AppKit

/// 外观模式定义（跟随系统 / 浅色 / 深色）
public enum AppAppearance: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return L10n.tr("appearance.system")
        case .light: return L10n.tr("appearance.light")
        case .dark: return L10n.tr("appearance.dark")
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    public var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// 外观管理器：管理全局外观偏好，并持久化到 state.json settings.appearance
@MainActor
public final class AppearanceManager: ObservableObject {
    public static let shared = AppearanceManager()

    @Published public var appearance: AppAppearance = .system {
        didSet {
            persist()
            apply()
        }
    }

    @Published private(set) var saveError: String?
    private var loading = false
    private var windowObserver: NSObjectProtocol?

    private init() {
        load()
        apply()
        // MenuBarExtra(.window) 等弹窗是首次打开才懒创建的，在成为 key 窗口时立刻同步外观，
        // 避免首帧出现系统浅色外框 + 深色内卡的割裂闪烁（仍严格跳过顶部状态栏窗口）
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let window = notification.object as? NSWindow else { return }
            MainActor.assumeIsolated {
                self?.syncAppearance(for: window)
            }
        }
    }

    public func syncAppearance(for window: NSWindow) {
        if Self.isStatusBarWindow(window) {
            if window.appearance != nil {
                window.appearance = nil
            }
            return
        }
        let target = appearance.nsAppearance
        if window.appearance != target {
            window.appearance = target
            window.contentView?.appearance = target
            window.invalidateShadow()
        }
    }

    public func load() {
        let json = StateStore.read()
        guard let settings = json["settings"] as? [String: Any],
              let appearanceRaw = settings["appearance"] as? String,
              let appAppearance = AppAppearance(rawValue: appearanceRaw) else {
            return
        }
        loading = true
        self.appearance = appAppearance
        loading = false
        apply()
    }

    /// 判断窗口是否为 macOS 顶部菜单栏 StatusItem 容器窗口
    ///
    /// 顶部菜单栏底色随桌面壁纸自动适配（浅壁纸为亮底黑字，深壁纸为暗底白字），
    /// 若覆盖 NSApp 或 NSStatusBarWindow 的 appearance 会导致图标与系统菜单栏反色。
    public static func isStatusBarWindow(_ window: NSWindow) -> Bool {
        if window.level == .statusBar { return true }
        let className = NSStringFromClass(type(of: window))
        return className.contains("StatusBarWindow")
    }

    /// 同步各内容窗口的 AppKit 外观，严格保持 NSApp 与顶部状态栏窗口随系统菜单栏自动适配
    public func apply() {
        guard let app = NSApp else { return }
        let target = appearance.nsAppearance
        // 严禁覆盖 NSApp.appearance：否则顶部状态栏会忽略壁纸明暗，造成深浅图标完全反色
        app.appearance = nil
        for window in app.windows {
            if Self.isStatusBarWindow(window) {
                window.appearance = nil
            } else {
                window.appearance = target
            }
        }
    }

    private func persist() {
        guard !loading else { return }
        let current = appearance
        let result = StateStore.update { dict in
            var settingsDict = (dict["settings"] as? [String: Any]) ?? [:]
            settingsDict["appearance"] = current.rawValue
            dict["settings"] = settingsDict
        }
        switch result {
        case .success: saveError = nil
        case .failure(let error): saveError = L10n.format("appearance.save_failed", error.localizedDescription)
        }
    }
}

public extension View {
    /// 仅对非顶部状态栏的内容窗口同步 AppKit 外观，防止污染 NSStatusBarWindow
    func syncWindowAppearance(_ appearance: AppAppearance) -> some View {
        background(
            WindowAccessor { window in
                guard !AppearanceManager.isStatusBarWindow(window) else { return }
                if window.appearance != appearance.nsAppearance {
                    window.appearance = appearance.nsAppearance
                }
            }
        )
    }
}
