import SwiftUI
import AppKit
import UserNotifications

@MainActor
public final class AppState: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    public enum ItemUpdateStatus: Equatable, Sendable {
        case idle
        case updating
        case success(newVersion: String?)
        case failure(message: String)
        case handoff(message: String)
    }

    public enum DetailPayload: Equatable, Sendable {
        case scan(item: UpdateItem)
        case inventory(item: InventoryItem)
    }

    public enum ScanState: Equatable { case notScanned, scanning, partial, complete, failed }
    @Published public private(set) var scanState: ScanState = .notScanned
    @Published var errorBannerDismissed = false
    @Published var persistenceError: String?
    @Published public var items: [UpdateItem] = [] {
        didSet { for item in items { resetStaleStatus(item) } }
    }
    @Published public var lastErrors: [String: String] = [:]
    public var isLoading: Bool { scanState == .scanning }
    var canShowLatest: Bool { scanState == .complete && lastErrors.isEmpty && remainingCount == 0 }
    private var targets: [String: String] = [:]
    private var reserved = Set<String>()
    private(set) var isQuitting = false
    @Published public var scanningProviders: Set<String> = []
    @Published public var updateStatuses: [String: ItemUpdateStatus] = [:]
    @Published public var updateStartedAt: [String: Date] = [:]
    @Published public var isUpdatingAll: Bool = false
    @Published public var updateAllProgress: (current: Int, total: Int, currentItemName: String)? = nil
    @Published public var lastScanDate: Date? = nil
    @Published public var pendingDetail: DetailPayload? = nil
    @Published public var ignoreRules: [IgnoreRule] = []
    @Published public var notificationsEnabled: Bool = true
    @Published public var scanIntervalMinutes: Int = 360
    @Published public var notificationAuthStatus: UNAuthorizationStatus = .notDetermined
    @Published public var pendingQuitConfirmation: Bool = false
    private var skippedOnce: Set<String> = []
    private var scanTimer: Timer?
    private var scanTask: Task<Void, Never>?
    private let lastNotifiedKey = "upmac.lastNotifiedIds"
    private var lastNotifiedAt: Date?
    public let providers: [any UpdateProvider]
    private let selfUpdateHandler: ((UpdateItem) async -> UpdateResult)?

    private var isRunningTests: Bool { NSClassFromString("XCTestCase") != nil }

    public init(providers: [any UpdateProvider] = [
        BrewProvider(),
        MasProvider(),
        AppUpdateProvider(),
        NpmProvider(),
        GemProvider(),
        UvProvider()
    ], statePath: String = AppScanService.defaultStatePath, selfUpdateHandler: ((UpdateItem) async -> UpdateResult)? = nil) {
        self.statePath = statePath
        self.providers = providers
        self.selfUpdateHandler = selfUpdateHandler
        super.init()
        loadIgnoreRules()
        loadSettings()
        if !isRunningTests {
            UNUserNotificationCenter.current().delegate = self
            refreshNotificationAuthStatus()
            scheduleScanTimer()
            QuitDelegate.state = self
            Task { await reloadAll() }
        }
    }

    // MARK: - Persistence: ignoreRules & settings

    private let statePath: String

    private func loadIgnoreRules() {
        let json = StateStore.read(at: statePath)
        guard let arr = json["ignoreRules"] as? [[String: Any]] else {
            ignoreRules = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let d = try? JSONSerialization.data(withJSONObject: arr),
           let decoded = try? decoder.decode([IgnoreRule].self, from: d) {
            ignoreRules = IgnoreRuleFilter.cleaned(rules: decoded.map(\.migrated))
        } else {
            ignoreRules = []
        }
    }

    @discardableResult
    private func save(_ mutate: (inout [String: Any]) throws -> Void) -> Bool {
        switch StateStore.update(at: statePath, mutate) {
        case .success: persistenceError = nil; return true
        case .failure(let error): persistenceError = L10n.format("app.state.save_failed", error.localizedDescription); return false
        }
    }

    @discardableResult
    private func persistIgnoreRules() -> Bool {
        let rules = ignoreRules
        let saved = save { dict in
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            dict["ignoreRules"] = try JSONSerialization.jsonObject(with: encoder.encode(rules))
        }
        if !saved { loadIgnoreRules() }
        return saved
    }

    private func loadSettings() {
        let json = StateStore.read(at: statePath)
        guard let settings = json["settings"] as? [String: Any] else { return }
        if let v = settings["notificationsEnabled"] as? Bool { notificationsEnabled = v }
        if let v = settings["scanIntervalMinutes"] as? Int { scanIntervalMinutes = v }
        else if let v = settings["scanIntervalMinutes"] as? Double { scanIntervalMinutes = Int(v) }
    }

    private func persistSettings() -> Bool {
        let notifEnabled = notificationsEnabled
        let interval = scanIntervalMinutes
        return save { dict in
            var settings = (dict["settings"] as? [String: Any]) ?? [:]
            settings["notificationsEnabled"] = notifEnabled
            settings["scanIntervalMinutes"] = interval
            dict["settings"] = settings
        }
    }

    // MARK: - Ignore API

    public func ignore(item: UpdateItem, scope: IgnoreScope, durationDays: Int = 7) {
        let until = scope == .until ? Calendar.current.date(byAdding: .day, value: durationDays, to: Date()) : nil
        let rule = IgnoreRule(item: item, scope: scope, until: until)
        ignoreRules.removeAll { $0.matches(item: item) }
        ignoreRules.append(rule)
        guard persistIgnoreRules() else { return }
        // 立即过滤当前 items
        items.removeAll { rule.matches(item: $0) }
    }

    public func ignore(inventoryItem: InventoryItem, scope: IgnoreScope, durationDays: Int = 7) {
        ignore(item: inventoryItem.ruleItem, scope: scope, durationDays: durationDays)
    }

    public func restore(rule: IgnoreRule) {
        ignoreRules.removeAll { $0.id == rule.id }
        persistIgnoreRules()
    }

    public func restoreAll() {
        ignoreRules.removeAll()
        persistIgnoreRules()
    }

    public func skipOnce(item: UpdateItem) {
        skippedOnce.insert(item.id)
        items.removeAll { $0.id == item.id }
    }

    // MARK: - Filtering helpers

    private func filterAndClean() {
        let cleaned = IgnoreRuleFilter.cleaned(rules: ignoreRules)
        if cleaned.count != ignoreRules.count {
            ignoreRules = cleaned
            persistIgnoreRules()
        }
    }

    // MARK: - Reload

    public func reloadAll() async {
        guard !isQuitting else { return }
        if let scanTask { await scanTask.value; return }
        skippedOnce.removeAll()
        scanState = .scanning
        errorBannerDismissed = false
        lastErrors = [:]
        scanningProviders = Set(providers.map(\.id))
        let task = Task { @MainActor in
            defer {
                lastScanDate = Date()
                scanTask = nil
                scanningProviders.removeAll()
            }
            filterAndClean()
            var allItems: [UpdateItem] = []
            var succeeded = false
            await withTaskGroup(of: ScanReport.ProviderReport.self) { group in
                for provider in providers {
                    group.addTask { await ScanMode.query(provider, includeCask: false) }
                }
                for await result in group {
                    guard !isQuitting else { group.cancelAll(); return }
                    scanningProviders.remove(result.providerId)
                    if let error = result.error { lastErrors[result.providerId] = error }
                    if result.isAvailable && (result.error == nil || !result.items.isEmpty) { succeeded = true }
                    allItems += result.items
                    publish(allItems)
                }
            }
            guard !isQuitting else { return }
            if let apps = providers.first(where: { $0 is AppUpdateProvider }) as? AppUpdateProvider {
                scanningProviders.insert(apps.id)
                let report = await apps.caskReport()
                if let error = report.error { lastErrors["cask"] = error }
                allItems += report.items
            }
            guard !isQuitting else { return }
            publish(allItems)
            if !succeeded && lastErrors.isEmpty { lastErrors["scan"] = L10n.tr("app.scan.no_sources") }
            scanState = lastErrors.isEmpty ? .complete : (succeeded || !allItems.isEmpty ? .partial : .failed)
            maybeNotify()
        }
        scanTask = task
        await task.value
    }

    private func publish(_ candidates: [UpdateItem]) {
        var seen = Set<String>()
        items = IgnoreRuleFilter.filterIgnored(items: candidates, rules: ignoreRules, skippedOnce: skippedOnce)
            .filter { seen.insert($0.id).inserted }
            .sorted { ($0.providerId, $0.name, $0.id) < ($1.providerId, $1.name, $1.id) }
    }

    private func resetStaleStatus(_ item: UpdateItem) {
        guard let version = targets[item.id], version != item.targetVersion,
              updateStatuses[item.id] != .updating else { return }
        updateStatuses[item.id] = nil
        targets[item.id] = nil
    }

    @discardableResult
    public func update(_ item: UpdateItem) async -> UpdateResult {
        guard !reserved.contains(item.id), !isUpdatingAll, !updateStatuses.values.contains(.updating) else {
            return UpdateResult(ok: false, message: L10n.tr("app.update.busy"))
        }
        return await execute(item)
    }

    private func execute(_ item: UpdateItem) async -> UpdateResult {
        guard !isQuitting else { return UpdateResult(ok: false, message: L10n.tr("app.update.quitting")) }
        if let current = items.first(where: { $0.id == item.id }), current != item {
            return UpdateResult(ok: false, message: L10n.tr("app.update.changed"))
        }
        resetStaleStatus(item)
        switch updateStatuses[item.id] {
        case .success, .handoff, .updating: return UpdateResult(ok: false, message: L10n.tr("app.update.handled"))
        default: break
        }
        targets[item.id] = item.targetVersion
        defer {
            updateStartedAt[item.id] = nil
            if let current = items.first(where: { $0.id == item.id }) { resetStaleStatus(current) }
        }
        // Macsoft X 自身升级不能通过 ShellRunner 执行 brew upgrade --cask：Homebrew uninstall quit 会触发 QuitDelegate 杀掉子进程
        if SelfUpdateService.isSelfUpdateItem(item) {
            updateStatuses[item.id] = .updating
            updateStartedAt[item.id] = Date()
            let result: UpdateResult
            if let selfUpdateHandler {
                result = await selfUpdateHandler(item)
            } else {
                result = await SelfUpdateService.shared.updateSelfFromList(item, appState: self)
            }
            if result.ok {
                if result.autoUpdated == false {
                    updateStatuses[item.id] = .handoff(message: result.message ?? L10n.tr("self_update.relaunching"))
                } else {
                    updateStatuses[item.id] = .success(newVersion: result.newVersion ?? item.latestVersion)
                }
            } else {
                updateStatuses[item.id] = .failure(message: result.message ?? L10n.tr("app.update.failed"))
            }
            return result
        }
        guard let provider = providers.first(where: { $0.id == item.providerId }) else {
            let msg = L10n.tr("app.update.provider_missing")
            updateStatuses[item.id] = .failure(message: msg)
            return UpdateResult(ok: false, newVersion: nil, message: msg)
        }
        updateStatuses[item.id] = .updating
        updateStartedAt[item.id] = Date()
        do {
            let result = try await provider.update(item)
            if result.ok {
                if result.autoUpdated == false {
                    updateStatuses[item.id] = .handoff(message: result.message ?? L10n.tr("app.update.opened_app"))
                } else {
                    updateStatuses[item.id] = .success(newVersion: result.newVersion ?? item.latestVersion)
                }
            } else {
                updateStatuses[item.id] = .failure(message: result.message ?? L10n.tr("app.update.failed"))
            }
            return result
        } catch {
            let providerError = error as? ProviderError
            let msg = providerError?.localizedDescription ?? L10n.tr("app.update.failed_network")
            updateStatuses[item.id] = .failure(message: msg)
            return UpdateResult(ok: false, message: msg, debugDescription: providerError?.debugDescription ?? error.localizedDescription)
        }
    }

    @discardableResult
    public func updateAll() async -> [String: UpdateResult] {
        guard !isQuitting, !isUpdatingAll, !updateStatuses.values.contains(.updating) else { return [:] }
        isUpdatingAll = true
        defer {
            reserved.removeAll()
            isUpdatingAll = false
            updateAllProgress = nil
        }

        var results: [String: UpdateResult] = [:]
        let updatableItems = pendingItems.filter { item in
            guard !item.needsSudo, !item.requiresLogin, !item.isSystemComponent else { return false }
            guard !SelfUpdateService.isSelfUpdateItem(item) else { return false }
            if case .success = updateStatuses[item.id] { return false }
            if case .handoff = updateStatuses[item.id] { return false }
            // Bug A fix: skip handoff/manual items (apps without caskToken)
            if item.providerId == "apps" && (item.caskToken == nil || item.caskToken?.isEmpty == true) {
                return false
            }
            return true
        }
        reserved = Set(updatableItems.map(\.id))
        let total = updatableItems.count
        updateAllProgress = total > 0 ? (current: 0, total: total, currentItemName: "") : nil
        for (idx, item) in updatableItems.enumerated() {
            updateAllProgress = (current: idx + 1, total: total, currentItemName: item.name)
            guard !isQuitting, !Task.isCancelled else { break }
            guard reserved.remove(item.id) != nil, pendingItems.contains(item) else { continue }
            let res = await execute(item)
            results[item.id] = res
        }
        return results
    }

    public var pendingItems: [UpdateItem] {
        let filtered = IgnoreRuleFilter.filterIgnored(items: items, rules: ignoreRules, skippedOnce: skippedOnce)
        return filtered.filter { item in
            guard !item.isSystemComponent else { return false }
            if case .success = updateStatuses[item.id] {
                return false
            }
            if case .handoff = updateStatuses[item.id] {
                return false
            }
            return true
        }
    }

    public var remainingCount: Int {
        pendingItems.count
    }

    public var manualFallbackCount: Int {
        items.filter { item in
            guard !item.needsSudo, !item.requiresLogin, !item.isSystemComponent else { return false }
            if case .success = updateStatuses[item.id] { return false }
            if case .handoff = updateStatuses[item.id] { return false }
            return item.providerId == "apps" && (item.caskToken == nil || item.caskToken?.isEmpty == true)
        }.count
    }

    public var ecosystemBreakdown: [(providerId: String, count: Int)] {
        let grouped = Dictionary(grouping: pendingItems, by: { $0.providerId })
        return grouped.map { (providerId: $0.key, count: $0.value.count) }
            .sorted { $0.providerId < $1.providerId }
    }

    // MARK: - 通知

    public func refreshNotificationAuthStatus() {
        guard !isRunningTests else { return }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            Task { @MainActor in
                self.notificationAuthStatus = settings.authorizationStatus
            }
        }
    }

    public func requestNotificationPermission() {
        guard !isRunningTests else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
            Task { @MainActor in
                self.refreshNotificationAuthStatus()
            }
        }
    }

    public func openNotificationSettings() {
        guard !isRunningTests else { return }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
            NSWorkspace.shared.open(url)
        }
    }

    private func shortVersion(_ v: String) -> String {
        if let idx = v.firstIndex(of: ",") { return String(v[..<idx]) }
        return v
    }

    var notificationIDs: Set<String> { Set(pendingItems.map(\.id)) }

    private func maybeNotify() {
        guard !isRunningTests else { return }
        guard notificationsEnabled else { return }
        let currentPending = pendingItems
        guard !currentPending.isEmpty else { return }
        let currentIds = notificationIDs
        let previous: Set<String>? = {
            guard let data = UserDefaults.standard.data(forKey: lastNotifiedKey),
                  let arr = try? JSONDecoder().decode(Set<String>.self, from: data) else { return nil }
            return arr
        }()
        guard NotificationSnapshot.shouldNotify(previous: previous, current: currentIds) else { return }
        if let last = lastNotifiedAt, Date().timeIntervalSince(last) < 300 { return }
        var lines = currentPending.prefix(3).map { "\($0.name) \(shortVersion($0.currentVersion)) → \(shortVersion($0.latestVersion ?? "?"))" }
        if currentPending.count > 3 {
            lines.append(L10n.format("notif.more_suffix", currentPending.count))
        }
        let names = lines.joined(separator: "\n")
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            guard let self else { return }
            if settings.authorizationStatus == .notDetermined {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    Task { @MainActor in
                        self.refreshNotificationAuthStatus()
                        guard granted else { return }
                        self.sendNotification(ids: currentIds, names: names)
                    }
                }
            } else if settings.authorizationStatus == .authorized {
                Task { @MainActor in
                    self.sendNotification(ids: currentIds, names: names)
                }
            } else {
                Task { @MainActor in self.refreshNotificationAuthStatus() }
            }
        }
    }

    private func sendNotification(ids: Set<String>, names: String) {
        let content = UNMutableNotificationContent()
        content.title = L10n.format("notif.title", ids.count)
        content.body = names
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        // 仅在 add 成功后才记录已通知快照；失败则保持未记录，下轮扫描可重试
        UNUserNotificationCenter.current().add(req) { [weak self] error in
            guard error == nil else {
                Task { @MainActor in self?.lastNotifiedAt = nil }
                return
            }
            Task { @MainActor in
                guard let self else { return }
                if let data = try? JSONEncoder().encode(ids) {
                    UserDefaults.standard.set(data, forKey: self.lastNotifiedKey)
                }
                self.lastNotifiedAt = Date()
            }
        }
    }

    public nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            if let window = NSApp.windows.first(where: { $0.title == "Macsoft X" }) {
                window.makeKeyAndOrderFront(nil)
            }
        }
        completionHandler()
    }

    public nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func stopScheduling() {
        isQuitting = true
        scanTimer?.invalidate()
        scanTask?.cancel()
    }

    // MARK: - 定时扫描

    public func updateScanInterval(minutes: Int) {
        let previous = scanIntervalMinutes
        scanIntervalMinutes = minutes
        guard persistSettings() else { scanIntervalMinutes = previous; return }
        scheduleScanTimer()
    }

    public func updateNotificationsEnabled(_ enabled: Bool) {
        let previous = notificationsEnabled
        notificationsEnabled = enabled
        guard persistSettings() else { notificationsEnabled = previous; return }
        if enabled {
            requestNotificationPermission()
        }
    }

    private func scheduleScanTimer() {
        guard !isRunningTests else { return }
        scanTimer?.invalidate()
        scanTimer = nil
        guard scanIntervalMinutes > 0 else { return }
        let interval = TimeInterval(scanIntervalMinutes * 60)
        scanTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.reloadAll()
            }
        }
        // Fire tolerance
        scanTimer?.tolerance = 60
    }
}

// MARK: - 统一退出入口
@MainActor
public func requestQuit(appState: AppState) {
    if appState.isUpdatingAll || appState.updateStatuses.values.contains(where: { if case .updating = $0 { return true }; return false }) {
        appState.pendingQuitConfirmation = true
    } else {
        NSApplication.shared.terminate(nil)
    }
}

@main
struct UpMacMain {
    static func main() {
        if let idx = CommandLine.arguments.firstIndex(of: "--update-cask") {
            guard idx + 1 < CommandLine.arguments.count else {
                let out: [String: Any] = ["ok": false, "message": "missing token"]
                if let data = try? JSONSerialization.data(withJSONObject: out), let str = String(data: data, encoding: .utf8) { print(str) }
                exit(1)
            }
            let token = CommandLine.arguments[idx + 1]
            let useAdopt = CommandLine.arguments.contains("--adopt")
            let mode: CaskInstallMode = useAdopt ? .adopt : .force
            let semaphore = DispatchSemaphore(value: 0)
            final class ExitBox: @unchecked Sendable { var code: Int32 = 0 }
            let box = ExitBox()
            DispatchQueue.global().async {
                Task {
                    guard let brewPath = BrewPaths.brewPath() else {
                        let out: [String: Any] = ["ok": false, "message": ProviderError.managerMissing("brew").localizedDescription]
                        if let data = try? JSONSerialization.data(withJSONObject: out), let str = String(data: data, encoding: .utf8) { print(str) }
                        box.code = 1
                        semaphore.signal()
                        return
                    }
                    let scanned = AppScanService.scanInstalledApplications()
                    let matchedPath: String? = {
                        let candidates = CaskToken.candidateTokens(for: token)
                        for app in scanned {
                            let appTokens = CaskToken.candidateTokens(for: app.name)
                            if !Set(candidates).isDisjoint(with: Set(appTokens)) { return app.path }
                            if CaskToken.normalizeAppName(app.name) == CaskToken.normalizeAppName(token) { return app.path }
                        }
                        return nil
                    }()
                    do {
                        let result = try await CaskInstaller.install(token: token, appPath: matchedPath, mode: mode, brewPath: brewPath)
                        let out: [String: Any] = ["ok": result.ok, "message": result.message ?? ""]
                        if let data = try? JSONSerialization.data(withJSONObject: out), let str = String(data: data, encoding: .utf8) { print(str) }
                        box.code = result.ok ? 0 : 1
                        semaphore.signal()
                    } catch let error as ProviderError {
                        let out: [String: Any] = ["ok": false, "message": error.localizedDescription]
                        if let data = try? JSONSerialization.data(withJSONObject: out), let str = String(data: data, encoding: .utf8) { print(str) }
                        box.code = 1
                        semaphore.signal()
                    } catch {
                        let out: [String: Any] = ["ok": false, "message": error.localizedDescription]
                        if let data = try? JSONSerialization.data(withJSONObject: out), let str = String(data: data, encoding: .utf8) { print(str) }
                        box.code = 1
                        semaphore.signal()
                    }
                }
            }
            semaphore.wait()
            exit(box.code)
        } else if CommandLine.arguments.contains("--scan-fast") {
            let semaphore = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                Task {
                    await ScanMode.run(includeCask: false)
                    semaphore.signal()
                }
            }
            semaphore.wait()
            exit(0)
        } else if CommandLine.arguments.contains("--scan") {
            let semaphore = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                Task {
                    await ScanMode.run(includeCask: true)
                    semaphore.signal()
                }
            }
            semaphore.wait()
            exit(0)
        } else if CommandLine.arguments.contains("--inventory") {
            let semaphore = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                Task {
                    await InventoryMode.run()
                    semaphore.signal()
                }
            }
            semaphore.wait()
            exit(0)
        } else {
            MainActor.assumeIsolated {
                upmacApp.main()
            }
        }
    }
}

@MainActor
final class QuitDelegate: NSObject, NSApplicationDelegate {
    static weak var state: AppState?
    /// 自更新已完成子进程清理并拉起替换脚本时置位，允许立即返回 .terminateNow 避免嵌套 RunLoop 死锁
    static var skipTerminationCleanup = false
    private var cleaningUp = false
    private var hasReplied = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppearanceManager.shared.apply()
    }

    private func replyToTerminateIfNeeded(_ sender: NSApplication) {
        guard !hasReplied else { return }
        hasReplied = true
        sender.reply(toApplicationShouldTerminate: true)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Self.skipTerminationCleanup {
            return .terminateNow
        }
        if cleaningUp {
            // 用户再次触发退出时立即放行，避免二次挂起
            hasReplied = true
            return .terminateNow
        }
        cleaningUp = true
        hasReplied = false
        Self.state?.stopScheduling()
        Task.detached { [weak self] in
            await ShellRunner.terminateAllActive()
            DispatchQueue.main.async {
                self?.replyToTerminateIfNeeded(sender)
            }
        }
        // 2 秒兜底回复，确保任何子进程异常都不会把退出卡死 24 秒
        DispatchQueue.global().asyncAfter(deadline: .now() + 2.0) { [weak self] in
            DispatchQueue.main.async {
                self?.replyToTerminateIfNeeded(sender)
            }
        }
        return .terminateLater
    }
}

struct upmacApp: App {
    @NSApplicationDelegateAdaptor(QuitDelegate.self) private var delegate
    @StateObject private var appState = AppState()
    @ObservedObject private var appearanceManager = AppearanceManager.shared
    @ObservedObject private var languageManager = LanguageManager.shared
    @Environment(\.openWindow) private var openWindow

    private static let menuBarIcon: NSImage = BrandIconGeometry.makeMenuBarTemplateImage(pointSize: 18)

    var body: some Scene {
        MenuBarExtra {
            MenuBarBubbleView(appState: appState)
                .preferredColorScheme(appearanceManager.appearance.colorScheme)
                .environment(\.locale, languageManager.effectiveLocale)
        } label: {
            HStack(spacing: 5) {
                Image(nsImage: Self.menuBarIcon)
                if appState.remainingCount > 0 {
                    Text("\(appState.remainingCount)")
                        .font(.system(.body, design: .rounded))
                }
            }
        }
        .menuBarExtraStyle(.window)

        WindowGroup("Macsoft X", id: "main") {
            CockpitView(appState: appState)
                .preferredColorScheme(appearanceManager.appearance.colorScheme)
                .environment(\.locale, languageManager.effectiveLocale)
                .syncWindowAppearance(appearanceManager.appearance)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 740)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(L10n.tr("app.menu.settings")) {
                    WindowManager.openOrFocusSettingsWindow(openWindow: openWindow)
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button(L10n.tr("app.menu.open_main")) {
                    WindowManager.openOrFocusMainWindow(openWindow: openWindow)
                }
                .keyboardShortcut("o", modifiers: .command)
            }

            CommandGroup(replacing: .appTermination) {
                Button(L10n.tr("app.menu.quit")) {
                    requestQuit(appState: appState)
                }
                .keyboardShortcut("q", modifiers: .command)
            }
        }

        Window(L10n.tr("window.detail"), id: "detail") {
            DetailFloatingView(appState: appState)
                .preferredColorScheme(appearanceManager.appearance.colorScheme)
                .environment(\.locale, languageManager.effectiveLocale)
                .syncWindowAppearance(appearanceManager.appearance)
        }
        .windowResizability(.contentSize)

        Window(L10n.tr("window.settings"), id: "settings") {
            SettingsView()
                .preferredColorScheme(appearanceManager.appearance.colorScheme)
                .environment(\.locale, languageManager.effectiveLocale)
                .syncWindowAppearance(appearanceManager.appearance)
                .environmentObject(appState)
        }
        .windowResizability(.contentSize)
    }
}
