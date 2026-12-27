import SwiftUI
import AppKit

/// 应用语言设置（跟随系统 / 简体中文 / English）
public enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return L10n.tr("settings.language.system")
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    /// 将语言偏好解析为资源目录名（zh-Hans / en）
    public func resolvedCode(preferredLanguages: [String] = Locale.preferredLanguages, isRunningTests: Bool = NSClassFromString("XCTestCase") != nil) -> String {
        switch self {
        case .zhHans: return "zh-Hans"
        case .en: return "en"
        case .system:
            if isRunningTests {
                return "zh-Hans"
            }
            for lang in preferredLanguages {
                let lower = lang.lowercased()
                if lower.hasPrefix("zh") { return "zh-Hans" }
                if lower.hasPrefix("en") { return "en" }
            }
            return "en"
        }
    }
}

/// 线程安全的本地化查询入口（支持从 Provider / 后台任务与 SwiftUI 主线程安全调用）
public enum L10n {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var currentCodeStorage: String = AppLanguage.system.resolvedCode()
    nonisolated(unsafe) private static var tableCache: [String: [String: String]] = [:]

    public static var currentCode: String {
        get { lock.withLock { currentCodeStorage } }
        set { lock.withLock { currentCodeStorage = newValue } }
    }

    public static var currentLocale: Locale {
        Locale(identifier: currentCode)
    }

    /// 根据语言偏好刷新全局线程安全语言码
    static func syncLanguage(_ language: AppLanguage) {
        currentCode = language.resolvedCode()
    }

    /// 读取指定语言的 Localizable.strings 字典（优先使用独立资源目录，绝不依赖可能崩溃的 Bundle.module）
    public static func stringsTable(for code: String) -> [String: String] {
        if let cached = lock.withLock({ tableCache[code] }) {
            return cached
        }
        guard let url = locateStringsURL(for: code),
              let dict = NSDictionary(contentsOf: url) as? [String: String] else {
            return [:]
        }
        lock.withLock {
            tableCache[code] = dict
        }
        return dict
    }

    public static func locateStringsURL(for code: String) -> URL? {
        for base in candidateResourceRoots() {
            let direct = base
                .appendingPathComponent("\(code).lproj", isDirectory: true)
                .appendingPathComponent("Localizable.strings")
            if FileManager.default.fileExists(atPath: direct.path) {
                return direct
            }
            let nested = base
                .appendingPathComponent("upmac_upmac.bundle", isDirectory: true)
                .appendingPathComponent("\(code).lproj", isDirectory: true)
                .appendingPathComponent("Localizable.strings")
            if FileManager.default.fileExists(atPath: nested.path) {
                return nested
            }
        }
        return nil
    }

    private static func candidateResourceRoots() -> [URL] {
        var roots: [URL] = []
        if let res = Bundle.main.resourceURL {
            roots.append(res)
        }
        roots.append(Bundle.main.bundleURL)
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            roots.append(execDir)
            roots.append(execDir.appendingPathComponent("Resources", isDirectory: true))
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        roots.append(cwd.appendingPathComponent("Sources/upmac/Resources", isDirectory: true))
        // 编译期源码相对路径兜底（供 swift test / 开发运行使用）
        let sourceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Core
            .deletingLastPathComponent() // upmac
            .appendingPathComponent("Resources", isDirectory: true)
        roots.append(sourceRoot)
        return roots
    }

    /// 供单元测试临时切换语言并自动恢复
    @discardableResult
    public static func withLanguage<T>(_ language: AppLanguage, _ body: () throws -> T) rethrows -> T {
        let previous = currentCode
        currentCode = language.resolvedCode(isRunningTests: false)
        defer { currentCode = previous }
        return try body()
    }

    /// 按 key 读取当前语言文案；若缺失则回退至简体中文，最后回退 key 本身
    public static func tr(_ key: String, code: String? = nil) -> String {
        let activeCode = code ?? currentCode
        let table = stringsTable(for: activeCode)
        if let hit = table[key] {
            return hit
        }
        if activeCode != "zh-Hans", let fallback = stringsTable(for: "zh-Hans")[key] {
            return fallback
        }
        return key
    }

    /// 带占位符格式化（使用当前语言 Locale）
    public static func format(_ key: String, _ args: CVarArg...) -> String {
        let activeCode = currentCode
        let template = tr(key, code: activeCode)
        return String(format: template, locale: Locale(identifier: activeCode), arguments: args)
    }

    public static func formatShortTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(currentLocale))
    }

    public static func formatShortDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .numeric, time: .omitted).locale(currentLocale))
    }

    /// 仅在 UI 展示时映射来源名称，不修改 CLI JSON 中的原始 sourceDisplayName 字段
    public static func sourceDisplayName(sourceId: String, fallback: String) -> String {
        switch sourceId.lowercased() {
        case "brew": return tr("source.brew")
        case "brew-cask": return tr("source.brew_cask")
        case "brew-formula": return tr("source.brew_formula")
        case "mas": return tr("source.mas")
        case "apps": return tr("source.apps")
        case "npm": return tr("source.npm")
        case "gem", "rubygems": return tr("source.gem")
        case "uv": return tr("source.uv")
        case "local-cli": return tr("source.local_cli")
        case "manual", "standalone": return tr("source.manual")
        case "system": return tr("source.system")
        default: return fallback
        }
    }

    /// 清理缓存（仅供测试）
    public static func resetCache() {
        lock.withLock {
            tableCache.removeAll()
        }
    }
}

/// 语言管理器：管理全局界面语言偏好，持久化到 state.json settings.language
@MainActor
public final class LanguageManager: ObservableObject {
    public static let shared = LanguageManager()

    @Published public var language: AppLanguage = .system {
        didSet {
            L10n.syncLanguage(language)
            persist()
        }
    }

    @Published private(set) var saveError: String?
    private var loading = false

    public var resolvedCode: String {
        language.resolvedCode()
    }

    public var effectiveLocale: Locale {
        Locale(identifier: resolvedCode)
    }

    private init() {
        load()
        L10n.syncLanguage(language)
    }

    public func load() {
        let json = StateStore.read()
        guard let settings = json["settings"] as? [String: Any],
              let raw = settings["language"] as? String,
              let parsed = AppLanguage(rawValue: raw) else {
            L10n.syncLanguage(language)
            return
        }
        loading = true
        self.language = parsed
        loading = false
        L10n.syncLanguage(parsed)
    }

    private func persist() {
        guard !loading else { return }
        let current = language
        let result = StateStore.update { dict in
            var settingsDict = (dict["settings"] as? [String: Any]) ?? [:]
            settingsDict["language"] = current.rawValue
            dict["settings"] = settingsDict
        }
        switch result {
        case .success: saveError = nil
        case .failure(let error): saveError = L10n.format("settings.language.save_failed", error.localizedDescription)
        }
    }
}
