import Foundation
import AppKit

/// Sparkle 应用更新 Provider
/// 负责扫描本地及外置盘中的 Sparkle 应用并拉取 appcast 检测新版本
public final class AppUpdateProvider: UpdateProvider, @unchecked Sendable {
    public let id: String = "apps"
    public let displayName: String = "应用"

    private let fileManager: FileManager

    private let fixtures: [ScannedApp]?
    private func scan() -> [ScannedApp] {
        fixtures ?? AppScanService.scanInstalledApplications(fileManager: fileManager)
    }
    private let checker: CaskVersionChecker
    private let managed: @Sendable () async -> (tokens: Set<String>, paths: Set<String>)

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        fixtures = nil
        checker = .shared
        managed = { await Self.loadBrewManagedCasks() }
    }

    init(apps: [ScannedApp], checker: CaskVersionChecker = .shared) {
        fileManager = .default
        fixtures = apps
        self.checker = checker
        managed = { ([], []) }
    }

    public func isAvailable() async -> Bool { true }

    struct Report {
        var items: [UpdateItem] = []
        var errors: [String] = []
        var error: String? { errors.isEmpty ? nil : errors.joined(separator: "，") }
    }

    private enum Check { case checked(UpdateItem?), fetchFailed, parseFailed }

    private func check(_ apps: [ScannedApp], source: String,
                       lookup: @escaping @Sendable (ScannedApp) async throws -> UpdateItem?) async -> Report {
        await withTaskGroup(of: Check.self) { group in
            for app in apps {
                group.addTask {
                    do {
                        try Task.checkCancellation()
                        return .checked(try await lookup(app))
                    } catch ProviderError.parsingFailed { return .parseFailed }
                    catch { return .fetchFailed }
                }
            }
            var report = Report()
            var fetch = 0, parse = 0
            for await result in group {
                switch result {
                case .checked(let item): if let item { report.items.append(item) }
                case .fetchFailed: fetch += 1
                case .parseFailed: parse += 1
                }
            }
            if fetch > 0 { report.errors.append(L10n.format("apps.fetch_failed", source, fetch)) }
            if parse > 0 { report.errors.append(L10n.format("apps.parse_failed", source, parse)) }
            report.items.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return report
        }
    }

    func report(includeCask: Bool) async -> Report {
        let apps = scan().filter { !$0.isAppStoreReceiptPresent && $0.feedURL?.isEmpty == false }
        var result = await check(apps, source: "Appcast") { app in
            guard let url = app.feedURL, let best = try await AppcastFetcher.fetchLatestItem(from: url) else {
                throw ProviderError.parsingFailed(app.name)
            }
            guard SparkleVersionComparator.compare(best.displayVersion, app.version) == .orderedDescending else { return nil }
            return UpdateItem(providerId: "apps", name: app.name, currentVersion: app.version,
                              latestVersion: best.displayVersion, kind: .app, externalId: app.path, bundleId: app.bundleId)
        }
        if includeCask {
            let cask = await caskReport()
            result.items += cask.items
            result.errors += cask.errors
        }
        return result
    }

    func caskReport() async -> Report {
        let candidates = scan().filter { !$0.isAppStoreReceiptPresent && ($0.feedURL?.isEmpty ?? true) && CaskVersionChecker.isAllowedPath($0.path) }
        guard !candidates.isEmpty, !Task.isCancelled else { return Report() }
        let brew = await managed()
        let apps = candidates.filter { app in
            !brew.paths.contains(app.path) && brew.tokens.isDisjoint(with: CaskToken.candidateTokens(for: app.name))
        }
        return await check(apps, source: "Cask") { [checker] app in
            guard let match = try await checker.fetch(for: app),
                  SparkleVersionComparator.compare(match.latestVersion, app.version) == .orderedDescending,
                  !VersionSpanChecker.isSuspicious(current: app.version, latest: match.latestVersion) else { return nil }
            return UpdateItem(providerId: "apps", name: app.name, currentVersion: app.version, latestVersion: match.latestVersion,
                              kind: .app, externalId: app.path, infoURL: match.homepage, caskToken: match.token, bundleId: app.bundleId)
        }
    }

    public func fetchOutdated() async throws -> [UpdateItem] {
        let result = await report(includeCask: true)
        if let message = result.error { throw ProviderError.commandFailed(message) }
        return result.items
    }

    // MARK: - Brew 受管 Cask 单次探测（超时 30s，失败返回空）
    private static func loadBrewManagedCasks() async -> (tokens: Set<String>, paths: Set<String>) {
        guard let brewPath = BrewPaths.brewPath() else { return (Set(), Set()) }
        // Homebrew 6 已移除 brew list --cask --json=v2，优先使用 brew list --json --versions
        let attempts: [[String]] = [
            ["list", "--json", "--versions"],
            ["list", "--cask", "--json=v2"]
        ]
        for args in attempts {
            if let result = try? await ShellRunner.run(brewPath, arguments: args, timeout: 30),
               result.exitCode == 0 {
                let parsed = BrewCaskManagedParser.parse(result.stdout)
                // 若 tokens 非空则视为有效；空则继续下一尝试
                if !parsed.tokens.isEmpty || !parsed.paths.isEmpty {
                    return parsed
                }
                // 空但解析成功也返回（避免无意义重试）
                if result.stdout.contains("\"casks\"") {
                    return parsed
                }
            }
        }
        return (Set(), Set())
    }

    public func update(_ item: UpdateItem) async throws -> UpdateResult {
        // 1. 手动安装直接更新：走 brew install --cask --force
        if let token = item.caskToken, !token.isEmpty {
            guard let brewPath = BrewPaths.brewPath() else {
                throw ProviderError.managerMissing("brew")
            }
            return try await CaskInstaller.update(item: item, brewPath: brewPath)
        }
        // 2. 无 token 仅有下载页：打开下载页（handoff，非自动更新）
        // infoURL 来自远端 cask JSON，属不可信输入，仅允许 HTTPS
        if let info = item.infoURL, let url = URL(string: info), url.scheme?.lowercased() == "https" {
            let opened = await MainActor.run { NSWorkspace.shared.open(url) }
            if opened {
                return UpdateResult(ok: true, newVersion: item.latestVersion, message: L10n.tr("apps.download_opened"), autoUpdated: false)
            } else {
                return UpdateResult(ok: false, newVersion: nil, message: L10n.tr("apps.download_failed"))
            }
        }
        guard let path = item.externalId, fileManager.fileExists(atPath: path) else {
            return UpdateResult(ok: false, newVersion: nil, message: L10n.tr("apps.path_missing"))
        }
        let appURL = URL(fileURLWithPath: path)
        let opened = await MainActor.run {
            NSWorkspace.shared.open(appURL)
        }
        if opened {
            return UpdateResult(
                ok: true,
                newVersion: item.latestVersion,
                message: L10n.tr("apps.opened_for_update"),
                autoUpdated: false
            )
        } else {
            return UpdateResult(
                ok: false,
                newVersion: nil,
                message: L10n.tr("apps.launch_failed")
            )
        }
    }
}
