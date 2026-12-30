import Foundation
import AppKit
import CryptoKit

/// GitHub Release 信息（仅包含已通过域名白名单校验的 HTTPS 地址）
public struct ReleaseInfo: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let htmlURL: URL
    public let dmgURL: URL
    public let dmgName: String
    public let expectedSize: Int64
    public let sha256: String?
    public let notes: String

    public init(
        version: String,
        tagName: String,
        htmlURL: URL,
        dmgURL: URL,
        dmgName: String,
        expectedSize: Int64,
        sha256: String?,
        notes: String
    ) {
        self.version = version
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.dmgURL = dmgURL
        self.dmgName = dmgName
        self.expectedSize = expectedSize
        self.sha256 = sha256
        self.notes = notes
    }
}

/// 纯函数解析与安全校验（供单测直接覆盖）
public enum SelfUpdateParser {
    private static let hex64Pattern = "^[0-9a-fA-F]{64}$"
    private static let bodySHA256Pattern = "SHA256[：:]\\s*`?([0-9a-fA-F]{64})`?"
    public static let expectedBundleIdentifier = "io.github.jimmyzxk.macsoftx"

    /// 去除前导 v / V 及首尾空白
    public static func normalizeVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s = String(s.dropFirst())
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func isNewer(remote: String, current: String) -> Bool {
        let r = normalizeVersion(remote)
        let c = normalizeVersion(current)
        guard !r.isEmpty, !c.isEmpty, c != "0.0.0" else { return false }
        return SparkleVersionComparator.compare(r, c) == .orderedDescending
    }

    /// 仅允许 HTTPS 且来自 GitHub 发布域名的安装包地址
    public static func isAllowedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host.hasSuffix(".githubusercontent.com")
    }

    /// 仅允许 HTTPS 且指向 github.com 的 Release 页面
    public static func isAllowedHTMLURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else { return false }
        return host == "github.com"
    }

    /// 优先提取 GitHub Release asset 的 digest（sha256:...），否则回退解析正文 SHA256
    public static func extractSHA256(digest: String?, body: String?) -> String? {
        if let digest {
            var trimmed = digest.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased().hasPrefix("sha256:") {
                trimmed = String(trimmed.dropFirst("sha256:".count))
            }
            if trimmed.range(of: hex64Pattern, options: .regularExpression) != nil {
                return trimmed.lowercased()
            }
        }
        if let body,
           let regex = try? NSRegularExpression(pattern: bodySHA256Pattern, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
           let range = Range(match.range(at: 1), in: body) {
            return String(body[range]).lowercased()
        }
        return nil
    }

    private struct GitHubReleasePayload: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [GitHubAsset]
    }

    private struct GitHubAsset: Decodable {
        let name: String
        let size: Int64
        let digest: String?
        let browser_download_url: String
    }

    public static func parseLatestRelease(data: Data) throws -> ReleaseInfo {
        let payload: GitHubReleasePayload
        do {
            payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        } catch {
            throw ProviderError.parsingFailed(L10n.format("self_update.parse_failed", error.localizedDescription))
        }

        guard payload.draft != true, payload.prerelease != true else {
            throw ProviderError.parsingFailed(L10n.tr("self_update.draft"))
        }

        let version = normalizeVersion(payload.tag_name)
        guard !version.isEmpty else {
            throw ProviderError.parsingFailed(L10n.tr("self_update.no_version"))
        }

        guard let htmlURL = URL(string: payload.html_url), isAllowedHTMLURL(htmlURL) else {
            throw ProviderError.parsingFailed(L10n.tr("self_update.untrusted_page"))
        }

        guard let asset = payload.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") && $0.name.contains("MacsoftX") })
            ?? payload.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") }) else {
            throw ProviderError.parsingFailed(L10n.tr("self_update.no_dmg"))
        }

        guard let dmgURL = URL(string: asset.browser_download_url), isAllowedDownloadURL(dmgURL) else {
            throw ProviderError.parsingFailed(L10n.tr("self_update.untrusted_dmg"))
        }

        let sha = extractSHA256(digest: asset.digest, body: payload.body)
        return ReleaseInfo(
            version: version,
            tagName: payload.tag_name,
            htmlURL: htmlURL,
            dmgURL: dmgURL,
            dmgName: asset.name,
            expectedSize: asset.size,
            sha256: sha,
            notes: payload.body ?? ""
        )
    }

    /// 流式计算文件 SHA256（小写十六进制），避免大文件整包载入内存
    public static func computeSHA256(fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Macsoft X 自身远程一键更新服务（GitHub Releases + 强制 SHA256 校验 + 同卷原子替换重启）
@MainActor
public final class SelfUpdateService: ObservableObject {
    public static let shared = SelfUpdateService()
    public static let latestReleaseAPI = URL(string: "https://api.github.com/repos/Jimmyzxk/MacSoftX/releases/latest")!
    public static let releasesPageURL = URL(string: "https://github.com/Jimmyzxk/MacSoftX/releases")!

    public enum UpdateState: Equatable {
        case idle
        case checking
        case upToDate(checkedAt: Date)
        case available(ReleaseInfo)
        case downloading(ReleaseInfo, progress: Double)
        case verifying(ReleaseInfo)
        case installing(ReleaseInfo)
        case error(message: String, release: ReleaseInfo?)
    }

    public enum InstallEligibility: Equatable {
        case eligible(targetURL: URL)
        case unsupported(reason: String)
    }

    public enum InstallChannel: Equatable, Sendable {
        case homebrewCask(caskroomPath: String, tapTarget: String)
        case directDMG
    }

    @Published public private(set) var state: UpdateState = .idle
    @Published public private(set) var availableRelease: ReleaseInfo?

    private let session: URLSession
    private let currentVersionProvider: () -> String
    private var didAutoCheck = false
    private let maxDownloadBytes: Int64 = 200 * 1024 * 1024

    public static let bundleIdentifier = "io.github.jimmyzxk.macsoftx"
    public static let caskToken = "macsoftx"
    public static let homebrewTapName = "jimmyzxk/tap"
    public static let homebrewTapTarget = "jimmyzxk/tap/macsoftx"

    /// 判断待更新条目是否为 Macsoft X 自身，避免经由 ShellRunner 直接执行 brew upgrade --cask 导致自杀中断
    public static func isSelfUpdateItem(_ item: UpdateItem, currentBundleURL: URL = Bundle.main.bundleURL) -> Bool {
        if item.providerId.lowercased() == "brew" && item.kind == .cask {
            let name = item.name.lowercased()
            let token = item.caskToken?.lowercased()
            return name == caskToken || name == homebrewTapTarget.lowercased() || token == caskToken
        }
        if item.providerId.lowercased() == "apps" {
            if item.bundleId == bundleIdentifier { return true }
            if item.caskToken?.lowercased() == caskToken { return true }
            if let ext = item.externalId, !ext.isEmpty,
               URL(fileURLWithPath: ext).standardizedFileURL.path == currentBundleURL.standardizedFileURL.path {
                return true
            }
        }
        return false
    }

    /// 常量脚本正文（Homebrew 托管版）：仅刷新自身 tap 并带 HOMEBREW_NO_AUTO_UPDATE 升级，避免全量 brew update 长时间卡住
    private static let brewUpgradeScript = """
    pid="$1"
    brew="$2"
    target="$3"
    app="$4"
    log="$5"
    tap="$6"
    mkdir -p "$(dirname "$log")" 2>/dev/null || true
    i=0
    while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 75 ]; do
        sleep 0.2
        i=$((i + 1))
    done
    if kill -0 "$pid" 2>/dev/null; then
        echo "[$(date)] Timed out waiting for pid=$pid to exit" >> "$log" 2>&1 || true
        exit 1
    fi
    echo "[$(date)] Updating tap $tap and upgrading $target via $brew" >> "$log" 2>&1 || true
    tap_repo="$("$brew" --repository "$tap" 2>/dev/null || true)"
    if [ -n "$tap_repo" ] && [ -d "$tap_repo/.git" ]; then
        /usr/bin/git -C "$tap_repo" pull --ff-only >> "$log" 2>&1 || true
    else
        "$brew" update --quiet >> "$log" 2>&1 || true
    fi
    HOMEBREW_NO_AUTO_UPDATE=1 "$brew" upgrade --cask "$target" >> "$log" 2>&1
    rc=$?
    echo "[$(date)] brew upgrade exit=$rc" >> "$log" 2>&1 || true
    if [ "$rc" -eq 0 ]; then
        /usr/bin/xattr -dr com.apple.quarantine "$app" 2>/dev/null || true
    fi
    /usr/bin/open "$app" >> "$log" 2>&1 || true
    """

    /// 常量脚本正文（独立 DMG 版）：所有动态参数严格经位置参数 $1..$4 传入，绝不做字符串插值
    private static let swapScript = """
    pid="$1"
    target="$2"
    staged="$3"
    backup="$4"
    i=0
    while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 75 ]; do
        sleep 0.2
        i=$((i + 1))
    done
    # 若旧进程仍未退出，清理暂存包并放弃热替换，避免旧进程卡死在内存中
    if kill -0 "$pid" 2>/dev/null; then
        rm -rf "$staged" 2>/dev/null || true
        exit 1
    fi
    rm -rf "$backup" 2>/dev/null || true
    if mv "$target" "$backup"; then
        if mv "$staged" "$target"; then
            rm -rf "$backup" 2>/dev/null || true
        else
            mv "$backup" "$target" 2>/dev/null || true
            exit 1
        fi
    else
        exit 1
    fi
    /usr/bin/open "$target"
    """

    public init(
        session: URLSession = URLSession(configuration: .ephemeral),
        currentVersionProvider: @escaping () -> String = { AppVersion.short }
    ) {
        self.session = session
        self.currentVersionProvider = currentVersionProvider
    }

    public var isBusy: Bool {
        switch state {
        case .checking, .downloading, .verifying, .installing:
            return true
        default:
            return false
        }
    }

    /// 探测本机 Macsoft X 是否由 Homebrew Cask 托管，防止应用内自更新与 Caskroom 记录分裂
    public static func detectInstallChannel(
        bundleURL: URL = Bundle.main.bundleURL,
        brewPath: String? = BrewPaths.brewPath(),
        caskroomCandidates: [String] = [
            "/opt/homebrew/Caskroom/macsoftx",
            "/usr/local/Caskroom/macsoftx"
        ],
        fileManager: FileManager = .default
    ) -> InstallChannel {
        guard bundleURL.standardizedFileURL.path == "/Applications/Macsoft X.app",
              brewPath != nil else {
            return .directDMG
        }
        for dir in caskroomCandidates {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let entries = (try? fileManager.contentsOfDirectory(atPath: dir)) ?? []
            // 排除仅剩 .metadata 的残缺目录
            if entries.contains(where: { !$0.hasPrefix(".") }) {
                return .homebrewCask(caskroomPath: dir, tapTarget: homebrewTapTarget)
            }
        }
        return .directDMG
    }

    /// 检查当前运行实例是否支持原地替换自更新
    public static func installEligibility(
        bundleURL: URL = Bundle.main.bundleURL,
        fileManager: FileManager = .default
    ) -> InstallEligibility {
        let standard = bundleURL.standardizedFileURL
        guard standard.pathExtension.lowercased() == "app" else {
            return .unsupported(reason: L10n.tr("self_update.debug_binary"))
        }
        let parent = standard.deletingLastPathComponent().path
        guard fileManager.isWritableFile(atPath: parent) else {
            return .unsupported(reason: L10n.tr("self_update.no_write_perm"))
        }
        return .eligible(targetURL: standard)
    }

    /// 启动后静默检测一次（延迟执行，不阻塞首屏扫描）
    public func scheduleInitialCheckIfNeeded() {
        guard !didAutoCheck, NSClassFromString("XCTestCase") == nil else { return }
        didAutoCheck = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard let self else { return }
            await self.checkForUpdates(silent: true)
        }
    }

    /// 检查 GitHub Releases 最新版本
    public func checkForUpdates(silent: Bool = false) async {
        guard !isBusy else { return }
        if !silent {
            state = .checking
        }

        var request = URLRequest(url: Self.latestReleaseAPI)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("MacsoftX/\(currentVersionProvider())", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                if !silent {
                    state = .error(message: L10n.format("self_update.check_http", code), release: availableRelease)
                }
                return
            }

            let release = try SelfUpdateParser.parseLatestRelease(data: data)
            let current = currentVersionProvider()
            if SelfUpdateParser.isNewer(remote: release.version, current: current) {
                availableRelease = release
                state = .available(release)
            } else {
                availableRelease = nil
                if !silent {
                    state = .upToDate(checkedAt: Date())
                }
            }
        } catch let error as ProviderError {
            if !silent {
                state = .error(message: error.localizedDescription, release: availableRelease)
            }
        } catch {
            if !silent {
                state = .error(message: L10n.tr("self_update.check_network"), release: availableRelease)
            }
        }
    }

    /// 一键更新并重启：Homebrew 托管态统一走 brew upgrade --cask，独立 DMG 态走 GitHub Releases 校验替换
    public func downloadAndInstall(_ release: ReleaseInfo, appState: AppState, ignoringItemId: String? = nil) async {
        guard !isBusy else { return }

        if Self.hasOtherActiveUpdate(in: appState, ignoringItemId: ignoringItemId) {
            state = .error(message: L10n.tr("self_update.other_updating"), release: release)
            return
        }

        let eligibility = Self.installEligibility()
        guard case .eligible(let targetURL) = eligibility else {
            if case .unsupported(let reason) = eligibility {
                state = .error(message: reason, release: release)
            }
            return
        }

        // 若本机由 Homebrew Cask 管理，统一交由 brew upgrade --cask 升级，避免 Caskroom 版本分裂重复提醒
        if case .homebrewCask(_, let tapTarget) = Self.detectInstallChannel(bundleURL: targetURL),
           let brewPath = BrewPaths.brewPath() {
            state = .installing(release)
            do {
                try launchDetachedBrewUpgrade(brewPath: brewPath, targetURL: targetURL, tapTarget: tapTarget)
            } catch {
                state = .error(message: L10n.format("self_update.brew_launch_failed", error.localizedDescription), release: release)
                return
            }
            await terminateForSelfUpdate(appState: appState)
            return
        }

        guard let expectedSHA = release.sha256, !expectedSHA.isEmpty else {
            state = .error(message: L10n.tr("self_update.no_sha"), release: release)
            return
        }

        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("macsoftx-update-\(UUID().uuidString)", isDirectory: true)
        let dmgURL = workDir.appendingPathComponent(release.dmgName.isEmpty ? "MacsoftX-\(release.version).dmg" : release.dmgName)
        let mountDir = workDir.appendingPathComponent("mount", isDirectory: true)
        let parentDir = targetURL.deletingLastPathComponent()
        let appName = targetURL.lastPathComponent
        let stagedURL = parentDir.appendingPathComponent(".\(appName).new-\(UUID().uuidString)", isDirectory: true)
        let backupURL = parentDir.appendingPathComponent(".\(appName).bak-\(UUID().uuidString)", isDirectory: true)

        var mounted = false
        var stagedReady = false

        func cleanup() async {
            if mounted {
                let res = try? await ShellRunner.run("/usr/bin/hdiutil", arguments: ["detach", mountDir.path], timeout: 20)
                if res?.exitCode != 0 {
                    _ = try? await ShellRunner.run("/usr/bin/hdiutil", arguments: ["detach", mountDir.path, "-force"], timeout: 20)
                }
                mounted = false
            }
            if !stagedReady {
                try? fm.removeItem(at: stagedURL)
            }
            try? fm.removeItem(at: workDir)
        }

        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)

            // 1. 原生流式下载安装包并回报进度
            state = .downloading(release, progress: 0)
            try await downloadFile(from: release.dmgURL, to: dmgURL, expectedSize: release.expectedSize, release: release)

            // 2. 严格校验 SHA256
            state = .verifying(release)
            let actualSHA = try SelfUpdateParser.computeSHA256(fileURL: dmgURL)
            guard actualSHA == expectedSHA.lowercased() else {
                await cleanup()
                state = .error(message: L10n.tr("self_update.sha_mismatch"), release: release)
                return
            }

            // 3. 只读挂载 DMG
            state = .installing(release)
            let attach = try await ShellRunner.run(
                "/usr/bin/hdiutil",
                arguments: ["attach", dmgURL.path, "-nobrowse", "-readonly", "-mountpoint", mountDir.path],
                timeout: 60
            )
            guard attach.exitCode == 0 else {
                await cleanup()
                state = .error(message: L10n.tr("self_update.mount_failed"), release: release)
                return
            }
            mounted = true

            // 4. 校验应用包标识、版本号与签名
            let mountedAppURL = mountDir.appendingPathComponent("Macsoft X.app", isDirectory: true)
            guard fm.fileExists(atPath: mountedAppURL.path),
                  let bundle = Bundle(url: mountedAppURL),
                  let info = bundle.infoDictionary,
                  let bundleId = info["CFBundleIdentifier"] as? String,
                  bundleId == SelfUpdateParser.expectedBundleIdentifier else {
                await cleanup()
                state = .error(message: L10n.tr("self_update.bundle_mismatch"), release: release)
                return
            }
            let mountedVersion = SelfUpdateParser.normalizeVersion((info["CFBundleShortVersionString"] as? String) ?? "")
            guard mountedVersion == release.version else {
                await cleanup()
                state = .error(message: L10n.format("self_update.version_mismatch", mountedVersion, release.version), release: release)
                return
            }

            let signVerify = try await ShellRunner.run(
                "/usr/bin/codesign",
                arguments: ["--verify", "--deep", "--strict", mountedAppURL.path],
                timeout: 30
            )
            guard signVerify.exitCode == 0 else {
                await cleanup()
                state = .error(message: L10n.tr("self_update.codesign_failed"), release: release)
                return
            }

            // 5. 复制到目标目录同卷暂存路径并移除隔离属性
            let ditto = try await ShellRunner.run(
                "/usr/bin/ditto",
                arguments: [mountedAppURL.path, stagedURL.path],
                timeout: 60
            )
            guard ditto.exitCode == 0 else {
                await cleanup()
                state = .error(message: L10n.tr("self_update.copy_failed"), release: release)
                return
            }
            _ = try? await ShellRunner.run("/usr/bin/xattr", arguments: ["-dr", "com.apple.quarantine", stagedURL.path], timeout: 15)
            stagedReady = true

            // 6. 先卸载 DMG 再清理临时目录，然后拉起脱离 ShellRunner 注册表的替换重启进程
            await cleanup()
            let helper = Process()
            helper.executableURL = URL(fileURLWithPath: "/bin/sh")
            helper.arguments = [
                "-c",
                Self.swapScript,
                "--",
                String(ProcessInfo.processInfo.processIdentifier),
                targetURL.path,
                stagedURL.path,
                backupURL.path
            ]
            helper.standardOutput = FileHandle.nullDevice
            helper.standardError = FileHandle.nullDevice
            try helper.run()

            // 7. helper 启动成功后再结束其他子进程并触发退出（helper 未登记在 ShellRunner 中，不会被误杀）
            await terminateForSelfUpdate(appState: appState)
        } catch {
            stagedReady = false
            await cleanup()
            state = .error(message: L10n.format("self_update.failed", error.localizedDescription), release: release)
        }
    }

    private static func hasOtherActiveUpdate(in appState: AppState, ignoringItemId: String?) -> Bool {
        if appState.isUpdatingAll { return true }
        return appState.updateStatuses.contains { $0.key != ignoringItemId && $0.value == .updating }
    }

    private func launchDetachedBrewUpgrade(brewPath: String, targetURL: URL, tapTarget: String) throws {
        let logPath = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Logs/MacsoftX-update.log")
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = [
            "-c",
            Self.brewUpgradeScript,
            "--",
            String(ProcessInfo.processInfo.processIdentifier),
            brewPath,
            tapTarget,
            targetURL.path,
            logPath,
            Self.homebrewTapName
        ]
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        try helper.run()
    }

    /// 从待更新列表 / 菜单栏气泡 / 检查器触发自身更新：与「设置 → 关于与更新」共用独立后台升级脚本
    public func updateSelfFromList(_ item: UpdateItem, appState: AppState) async -> UpdateResult {
        guard !isBusy else {
            return UpdateResult(ok: false, message: L10n.tr("app.update.busy"))
        }
        if Self.hasOtherActiveUpdate(in: appState, ignoringItemId: item.id) {
            return UpdateResult(ok: false, message: L10n.tr("self_update.other_updating"))
        }
        let eligibility = Self.installEligibility()
        guard case .eligible(let targetURL) = eligibility else {
            if case .unsupported(let reason) = eligibility {
                return UpdateResult(ok: false, message: reason)
            }
            return UpdateResult(ok: false, message: L10n.tr("self_update.debug_binary"))
        }

        if case .homebrewCask(_, let tapTarget) = Self.detectInstallChannel(bundleURL: targetURL),
           let brewPath = BrewPaths.brewPath() {
            do {
                try launchDetachedBrewUpgrade(brewPath: brewPath, targetURL: targetURL, tapTarget: tapTarget)
            } catch {
                return UpdateResult(ok: false, message: L10n.format("self_update.brew_launch_failed", error.localizedDescription))
            }
            await terminateForSelfUpdate(appState: appState)
            return UpdateResult(ok: true, message: L10n.tr("self_update.relaunching"), autoUpdated: false)
        }

        // 独立 DMG 安装：复用 GitHub Releases SHA-256 校验与原子替换流程
        if availableRelease == nil {
            await checkForUpdates(silent: false)
        }
        guard let release = availableRelease else {
            if case .error(let msg, _) = state {
                return UpdateResult(ok: false, message: msg)
            }
            return UpdateResult(ok: false, message: L10n.tr("self_update.dmgs_manual"))
        }
        await downloadAndInstall(release, appState: appState, ignoringItemId: item.id)
        if case .error(let msg, _) = state {
            return UpdateResult(ok: false, message: msg)
        }
        return UpdateResult(ok: true, message: L10n.tr("self_update.relaunching"), autoUpdated: false)
    }

    private func terminateForSelfUpdate(appState: AppState) async {
        appState.stopScheduling()
        await ShellRunner.terminateAllActive()
        QuitDelegate.skipTerminationCleanup = true
        DispatchQueue.main.async {
            NSApplication.shared.terminate(nil)
        }
        // 兜底：若 AppKit 因弹窗/菜单栏跟踪模式吞掉或拖延 terminate:，2 秒后直接退出以放行外部更新脚本
        DispatchQueue.global().asyncAfter(deadline: .now() + 2.0) {
            _exit(0)
        }
    }

    private func downloadFile(from url: URL, to destination: URL, expectedSize: Int64, release: ReleaseInfo) async throws {
        guard SelfUpdateParser.isAllowedDownloadURL(url) else {
            throw ProviderError.commandFailed(L10n.tr("self_update.untrusted_dmg"))
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 180
        request.setValue("MacsoftX/\(currentVersionProvider())", forHTTPHeaderField: "User-Agent")

        let coordinator = DownloadCoordinator(
            destination: destination,
            expectedSize: expectedSize,
            maxBytes: maxDownloadBytes,
            onProgress: { [weak self] fraction in
                Task { @MainActor in
                    guard let self, case .downloading = self.state else { return }
                    self.state = .downloading(release, progress: fraction)
                }
            }
        )
        let downloadSession = URLSession(configuration: .ephemeral, delegate: coordinator, delegateQueue: nil)
        defer { downloadSession.finishTasksAndInvalidate() }
        try await coordinator.run(request: request, using: downloadSession)
        state = .downloading(release, progress: 1.0)
    }

    /// 供测试或重置状态
    public func resetForTesting() {
        state = .idle
        availableRelease = nil
    }
}

private final class DownloadCoordinator: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let expectedSize: Int64
    private let maxBytes: Int64
    private let onProgress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var lastReportedProgress: Double = -1
    private var moveError: Error?

    init(
        destination: URL,
        expectedSize: Int64,
        maxBytes: Int64,
        onProgress: @escaping @Sendable (Double) -> Void
    ) {
        self.destination = destination
        self.expectedSize = expectedSize
        self.maxBytes = maxBytes
        self.onProgress = onProgress
    }

    func run(request: URLRequest, using session: URLSession) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            lock.lock()
            self.continuation = cont
            lock.unlock()
            let task = session.downloadTask(with: request)
            task.resume()
        }
    }

    private func resumeOnce(with result: Result<Void, Error>) {
        lock.lock()
        guard let cont = continuation else {
            lock.unlock()
            return
        }
        continuation = nil
        lock.unlock()
        cont.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        if totalBytesWritten > maxBytes {
            downloadTask.cancel()
            resumeOnce(with: .failure(ProviderError.commandFailed(L10n.tr("self_update.size_limit"))))
            return
        }
        let total = max(expectedSize, totalBytesExpectedToWrite)
        guard total > 0 else { return }
        let fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(total)))
        lock.lock()
        let shouldReport = fraction - lastReportedProgress >= 0.02 || fraction >= 1.0
        if shouldReport { lastReportedProgress = fraction }
        lock.unlock()
        if shouldReport { onProgress(fraction) }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            moveError = ProviderError.commandFailed(L10n.format("self_update.download_http", http.statusCode))
            return
        }
        if let finalURL = downloadTask.response?.url, !SelfUpdateParser.isAllowedDownloadURL(finalURL) {
            moveError = ProviderError.commandFailed(L10n.tr("self_update.untrusted_redirect"))
            return
        }
        let fm = FileManager.default
        do {
            let attrs = try fm.attributesOfItem(atPath: location.path)
            if let fileSize = attrs[.size] as? Int64, fileSize > maxBytes {
                moveError = ProviderError.commandFailed(L10n.tr("self_update.size_limit"))
                return
            }
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: location, to: destination)
        } catch {
            moveError = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let moveError {
            resumeOnce(with: .failure(moveError))
        } else if let error {
            resumeOnce(with: .failure(error))
        } else {
            resumeOnce(with: .success(()))
        }
    }
}
