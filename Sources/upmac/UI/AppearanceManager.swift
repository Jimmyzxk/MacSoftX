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
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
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

    private init() {
        load()
        apply()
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

    /// 同步 AppKit 的 NSApp 与全部窗口外观（避免与 SwiftUI .preferredColorScheme 不同步）
    public func apply() {
        guard let app = NSApp else { return }
        let target = appearance.nsAppearance
        app.appearance = target
        for window in app.windows {
            window.appearance = target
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
        case .failure(let error): saveError = "外观仅本次生效：" + error.localizedDescription
        }
    }
}
