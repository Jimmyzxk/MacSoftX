import Foundation

// MARK: - Cask 匹配结果
public struct CaskMatch: Sendable, Equatable {
    public let latestVersion: String
    public let homepage: String?
    public let token: String
    /// 是否为 .pkg 安装包 Cask（Homebrew 不支持对 .pkg 原地 --adopt，且通常需要管理员密码）
    public let isPkgInstaller: Bool
    /// 若经 uninstall.quit 校验命中本地 Bundle ID，记录于此
    public let matchedBundleId: String?

    public init(
        latestVersion: String,
        homepage: String?,
        token: String,
        isPkgInstaller: Bool = false,
        matchedBundleId: String? = nil
    ) {
        self.latestVersion = latestVersion
        self.homepage = homepage
        self.token = token
        self.isPkgInstaller = isPkgInstaller
        self.matchedBundleId = matchedBundleId
    }
}

// MARK: - Token 归一化与候选
public enum CaskToken {
    /// 单个 token 归一化：小写、空格/下划线转连字符、去 .app 后缀、压缩连字符、保留 alphanum-
    public static func normalize(_ appName: String) -> String {
        var name = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        // 去 .app 后缀（大小写不敏感）
        if name.lowercased().hasSuffix(".app") {
            name = String(name.dropLast(4))
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // 空格、下划线、点、加号等转连字符
        var tmp = ""
        for ch in name {
            if ch == " " || ch == "_" || ch == "." || ch == "+" {
                tmp.append("-")
            } else if ch.isLetter || ch.isNumber || ch == "-" {
                tmp.append(ch)
            } else {
                // 其他字符（如括号）丢弃，转连字符防粘连
                tmp.append("-")
            }
        }
        // 压缩连续连字符
        while tmp.contains("--") {
            tmp = tmp.replacingOccurrences(of: "--", with: "-")
        }
        tmp = tmp.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return tmp
    }

    /// 候选 token 列表：首选归一化 token；失败后再试去掉常见后缀词的变体
    public static func candidateTokens(for appName: String) -> [String] {
        let base = normalize(appName)
        guard !base.isEmpty else { return [] }
        var candidates: [String] = [base]
        // 常见后缀词（与 AppScanner 去重逻辑呼应）
        let suffixWords: Set<String> = ["app", "desktop", "browser", "client", "pro", "plus"]
        let parts = base.split(separator: "-").map(String.init)
        let filtered = parts.filter { !suffixWords.contains($0) }
        if filtered.count != parts.count && !filtered.isEmpty {
            let stripped = filtered.joined(separator: "-")
            if stripped != base && !stripped.isEmpty && !candidates.contains(stripped) {
                candidates.append(stripped)
            }
        }
        return candidates
    }

    /// 交互式接管查询候选 token：在基础候选外追加常见 `-desktop` / `-app` 变体
    /// （如 OpenCode -> opencode-desktop，Tailscale -> tailscale-app）
    public static func expandedCandidateTokens(for appName: String) -> [String] {
        var candidates = candidateTokens(for: appName)
        guard let base = candidates.first else { return [] }
        for suffix in ["desktop", "app"] {
            let expanded = "\(base)-\(suffix)"
            if !base.hasSuffix("-\(suffix)") && !candidates.contains(expanded) {
                candidates.append(expanded)
            }
        }
        return candidates
    }

    /// 本地应用名归一化用于 artifacts 校验（大小写不敏感、去 .app）
    public static func normalizeAppName(_ name: String) -> String {
        var n = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if n.hasSuffix(".app") { n = String(n.dropLast(4)) }
        return n.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Cask JSON 解析（纯函数，便于单测）
public enum CaskJSONParser {
    /// 提取 artifacts 中的 uninstall.quit Bundle ID 集合（小写去重），用于防误配与 .pkg 精确匹配
    public static func extractQuitBundleIds(from artifacts: [[String: Any]]) -> Set<String> {
        var ids = Set<String>()
        for artifact in artifacts {
            guard let uninstallList = artifact["uninstall"] as? [[String: Any]] else { continue }
            for entry in uninstallList {
                if let quit = entry["quit"] as? String {
                    let trimmed = quit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !trimmed.isEmpty { ids.insert(trimmed) }
                } else if let quits = entry["quit"] as? [String] {
                    for quit in quits {
                        let trimmed = quit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        if !trimmed.isEmpty { ids.insert(trimmed) }
                    }
                }
            }
        }
        return ids
    }

    /// 判断 artifacts 是否声明了 .pkg 安装包
    public static func hasPkgArtifact(in artifacts: [[String: Any]]) -> Bool {
        for artifact in artifacts {
            if let pkgs = artifact["pkg"] as? [Any], !pkgs.isEmpty {
                return true
            }
            if let pkgStr = artifact["pkg"] as? String, !pkgStr.isEmpty {
                return true
            }
        }
        return false
    }

    /// 解析 cask JSON，校验 artifacts（及可选 localBundleId 防误配）后返回 CaskMatch
    /// - Parameters:
    ///   - data: cask/<token>.json 原始 data
    ///   - localAppName: 本地应用名（如 "Google Chrome"）
    ///   - token: 命中的 cask token（调用方传入，用于回填 CaskMatch.token）
    ///   - localBundleId: 本地应用 CFBundleIdentifier（用于避免 Telegram Desktop 误配 Telegram for macOS，并支持匹配 .pkg Cask）
    /// - Returns: 命中则 CaskMatch，否则 nil
    public static func parse(
        data: Data,
        localAppName: String,
        token: String? = nil,
        localBundleId: String? = nil
    ) -> CaskMatch? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        guard let versionRaw = json["version"] as? String, !versionRaw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let version = versionRaw.split(separator: ",").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? versionRaw
        if version.isEmpty { return nil }
        let homepage = json["homepage"] as? String
        // 优先使用 JSON 内的 token，否则使用调用方传入的 token
        let resolvedToken = (json["token"] as? String) ?? token ?? ""

        // artifacts 校验：无字段则保守不命中，防误报
        guard let artifacts = json["artifacts"] as? [[String: Any]], !artifacts.isEmpty else { return nil }

        let normLocalBundle = localBundleId?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let hasLocalBundle = normLocalBundle.map { !$0.isEmpty } ?? false
        let quitBundleIds = extractQuitBundleIds(from: artifacts)

        // Bundle ID 强一致校验：若双方都有标识但不一致，绝对拒绝（防止覆盖错误应用）
        if hasLocalBundle, let bid = normLocalBundle, !quitBundleIds.isEmpty, !quitBundleIds.contains(bid) {
            return nil
        }

        // 1. 优先匹配 .app artifact 名称
        let localNorm = CaskToken.normalizeAppName(localAppName)
        var matchedApp = false
        for artifact in artifacts {
            if let apps = artifact["app"] as? [Any] {
                for entry in apps {
                    if let name = entry as? String, CaskToken.normalizeAppName(name) == localNorm {
                        matchedApp = true
                        break
                    }
                }
            }
            // 有的 cask 将 app 写作字符串而非数组（容错）
            if let appStr = artifact["app"] as? String {
                if CaskToken.normalizeAppName(appStr) == localNorm {
                    matchedApp = true
                }
            }
            if matchedApp { break }
        }
        if matchedApp {
            return CaskMatch(
                latestVersion: version,
                homepage: homepage,
                token: resolvedToken,
                isPkgInstaller: false,
                matchedBundleId: (hasLocalBundle && quitBundleIds.contains(normLocalBundle!)) ? localBundleId : nil
            )
        }

        // 2. .pkg 安装包 Cask：无 app 字段时，仅在 localBundleId 与 uninstall.quit 精确匹配时才命中
        if hasLocalBundle,
           let bid = normLocalBundle,
           hasPkgArtifact(in: artifacts),
           quitBundleIds.contains(bid) {
            return CaskMatch(
                latestVersion: version,
                homepage: homepage,
                token: resolvedToken,
                isPkgInstaller: true,
                matchedBundleId: localBundleId
            )
        }

        return nil
    }


}

// MARK: - Brew 受管 Cask 解析（纯函数）
public enum BrewCaskManagedParser {
    /// 解析 brew list --cask --json=v2 或 brew list --json --versions 输出
    /// 返回 (token集合, artifact app路径集合)，坏 JSON 保守返回空
    public static func parse(_ jsonString: String) -> (tokens: Set<String>, paths: Set<String>) {
        let trimmed = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let casks = json["casks"] as? [[String: Any]] else {
            return (Set<String>(), Set<String>())
        }
        var tokens = Set<String>()
        var paths = Set<String>()
        for c in casks {
            if let token = c["token"] as? String, !token.isEmpty {
                tokens.insert(token)
            } else if let name = c["name"] as? String, !name.isEmpty {
                tokens.insert(name)
            }
            // artifacts 可能在不同 brew 版本中以不同字段出现，尽力提取
            if let artifacts = c["artifacts"] as? [[String: Any]] {
                for art in artifacts {
                    if let apps = art["app"] as? [String] {
                        for a in apps { paths.insert("/Applications/" + a); paths.insert((NSHomeDirectory() as NSString).appendingPathComponent("Applications/" + a)) }
                    }
                    if let appStr = art["app"] as? String {
                        paths.insert("/Applications/" + appStr)
                    }
                }
            }
            // 兼容旧版：installed 字段包含路径？
            if let installed = c["installed"] as? [[String: Any]] {
                for inst in installed {
                    if let p = inst["path"] as? String { paths.insert(p) }
                }
            }
        }
        return (tokens, paths)
    }
}

// MARK: - 版本跨度校验（防 Telegram 等数据源怪癖误报，主版本差 ≥5 视为可疑）
public enum VersionSpanChecker {
    /// 判断是否疑似数据源差异（主版本差 ≥5 则跳过更新）
    public static func isSuspicious(current: String, latest: String) -> Bool {
        guard let c = extractMajor(current), let l = extractMajor(latest) else { return false }
        return abs(l - c) >= 5
    }

    private static func extractMajor(_ version: String) -> Int? {
        var s = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s = String(s.dropFirst()) }
        // 取第一个点前的组件
        let first = s.split(separator: ".").first.map(String.init) ?? s
        // 提取前导数字
        let digits = first.prefix(while: { $0.isNumber })
        return Int(digits)
    }
}

// MARK: - 缓存 Entry（含 token / pkg 标识 / schemaVersion）
private struct CaskCacheEntry: Codable, Sendable {
    let latestVersion: String
    let homepage: String?
    let token: String
    let checkedAt: TimeInterval
    let isPkgInstaller: Bool
    let matchedBundleId: String?
}

private let currentCaskCacheSchemaVersion = 2

// MARK: - 并发限流信号量（上限 6，渐进式后台）
private actor AsyncSemaphore {
    private var count: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []
    init(_ count: Int) { self.count = count }
    func wait() async {
        if count > 0 { count -= 1; return }
        await withCheckedContinuation { c in waiters.append(c) }
    }
    func signal() {
        if !waiters.isEmpty {
            let w = waiters.removeFirst()
            w.resume()
        } else {
            count += 1
        }
    }
}

// MARK: - CaskVersionChecker（内存+独立文件 12h 缓存、未命中 1h 内存负缓存、5s 超时、并发上限6）
public actor CaskVersionChecker {
    public static let shared = CaskVersionChecker()
    private let semaphore = AsyncSemaphore(6)
    private var memoryCache: [String: CaskCacheEntry] = [:]
    private var negativeCache: [String: TimeInterval] = [:]
    private var fileCacheLoaded = false
    private let cacheValidity: TimeInterval = 12 * 3600
    private let negativeCacheValidity: TimeInterval = 3600

    private let session: URLSession
    private let cachePath: String
    init(session: URLSession = URLSession(configuration: .ephemeral), statePath: String = AppScanService.defaultStatePath) {
        self.session = session
        cachePath = URL(fileURLWithPath: statePath).deletingLastPathComponent()
            .appendingPathComponent("cask-cache.json").path
    }

    // MARK: - 公开：为某应用获取 CaskMatch（命中才返回）
    public func fetch(for app: ScannedApp) async throws -> CaskMatch? {
        try await lookup(appName: app.name, path: app.path, bundleId: app.bundleId, includeFileStem: false, expandSuffixes: false)
    }

    /// 生成面向用户的查询错误说明（不笼统提示“网络错误”）
    public static func describeError(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut: return L10n.tr("cask_check.timeout")
            case .notConnectedToInternet: return L10n.tr("cask_check.offline")
            case .cannotFindHost, .dnsLookupFailed: return L10n.tr("cask_check.dns")
            case .cannotConnectToHost, .networkConnectionLost: return L10n.tr("cask_check.disconnected")
            case .secureConnectionFailed: return L10n.tr("cask_check.tls")
            case .badServerResponse: return L10n.tr("cask_check.bad_response")
            default: return L10n.format("cask_check.request_failed", urlError.localizedDescription)
            }
        }
        if let providerError = error as? ProviderError {
            return providerError.localizedDescription
        }
        return error.localizedDescription
    }

    /// 按应用名称、路径与 Bundle ID 查找匹配的 Homebrew Cask
    public func lookup(
        appName: String,
        path: String,
        bundleId: String? = nil,
        includeFileStem: Bool = true,
        expandSuffixes: Bool = true
    ) async throws -> CaskMatch? {
        let key = path
        // 安全护栏 a：仅处理 /Applications 与 ~/Applications
        guard Self.isAllowedPath(path) else { return nil }
        let now = Date().timeIntervalSince1970

        // 1. 内存缓存 12h 内直接返回（若缓存记录的 bundleId 与当前不同则跳过）
        if let entry = memoryCache[key],
           !entry.token.isEmpty,
           now - entry.checkedAt < cacheValidity,
           Self.bundleCompatible(cached: entry.matchedBundleId, local: bundleId) {
            return CaskMatch(
                latestVersion: entry.latestVersion,
                homepage: entry.homepage,
                token: entry.token,
                isPkgInstaller: entry.isPkgInstaller,
                matchedBundleId: entry.matchedBundleId
            )
        }
        if let missedAt = negativeCache[key], now - missedAt < negativeCacheValidity {
            return nil
        }

        // 2. 文件缓存懒加载
        if !fileCacheLoaded {
            loadFileCacheIntoMemory()
            fileCacheLoaded = true
            if let entry = memoryCache[key],
               !entry.token.isEmpty,
               now - entry.checkedAt < cacheValidity,
               Self.bundleCompatible(cached: entry.matchedBundleId, local: bundleId) {
                return CaskMatch(
                    latestVersion: entry.latestVersion,
                    homepage: entry.homepage,
                    token: entry.token,
                    isPkgInstaller: entry.isPkgInstaller,
                    matchedBundleId: entry.matchedBundleId
                )
            }
        }

        // 3. 构建去重的名称与候选 token（交互式接管时兼容中文显示名与 -desktop/-app 后缀）
        let fileStem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        var names: [String] = []
        let sources = includeFileStem ? [appName, fileStem] : [appName]
        for candidate in sources {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !names.contains(trimmed) {
                names.append(trimmed)
            }
        }
        var tokens: [String] = []
        for n in names {
            let list = expandSuffixes ? CaskToken.expandedCandidateTokens(for: n) : CaskToken.candidateTokens(for: n)
            for t in list where !tokens.contains(t) {
                tokens.append(t)
            }
        }
        guard !tokens.isEmpty else { return nil }

        // 4. 网络请求（限流 6）
        await semaphore.wait()
        // 双重检查：等待期间可能已被其他任务写入
        let afterWait = Date().timeIntervalSince1970
        if let entry = memoryCache[key],
           !entry.token.isEmpty,
           afterWait - entry.checkedAt < cacheValidity,
           Self.bundleCompatible(cached: entry.matchedBundleId, local: bundleId) {
            await semaphore.signal()
            return CaskMatch(
                latestVersion: entry.latestVersion,
                homepage: entry.homepage,
                token: entry.token,
                isPkgInstaller: entry.isPkgInstaller,
                matchedBundleId: entry.matchedBundleId
            )
        }
        if let missedAt = negativeCache[key], afterWait - missedAt < negativeCacheValidity {
            await semaphore.signal()
            return nil
        }

        var found: CaskMatch? = nil
        var failure: Error?
        for token in tokens {
            do {
                try Task.checkCancellation()
                if let match = try await fetchToken(token, localAppNames: names, localBundleId: bundleId) {
                    found = match
                    break
                }
            } catch {
                failure = error
                if Task.isCancelled { break }
            }
        }
        await semaphore.signal()
        if found == nil, let failure { throw failure }
        let recordedAt = Date().timeIntervalSince1970
        if let match = found {
            negativeCache.removeValue(forKey: key)
            let entry = CaskCacheEntry(
                latestVersion: match.latestVersion,
                homepage: match.homepage,
                token: match.token,
                checkedAt: recordedAt,
                isPkgInstaller: match.isPkgInstaller,
                matchedBundleId: match.matchedBundleId
            )
            memoryCache[key] = entry
            persistEntry(key: key, entry: entry)
            return match
        }
        negativeCache[key] = recordedAt
        return nil
    }

    private static func bundleCompatible(cached: String?, local: String?) -> Bool {
        guard let c = cached?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !c.isEmpty,
              let l = local?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !l.isEmpty else {
            return true
        }
        return c == l
    }

    // MARK: - Token 网络请求（8s 超时 + 瞬时网络错误重试 1 次）
    private func fetchToken(_ token: String, localAppNames: [String], localBundleId: String?) async throws -> CaskMatch? {
        guard !token.isEmpty else { return nil }
        guard let url = URL(string: "https://formulae.brew.sh/api/cask/\(token).json") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("MacsoftX/\(AppVersion.short)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let urlError as URLError where Self.isTransientNetworkError(urlError) {
            try Task.checkCancellation()
            try? await Task.sleep(nanoseconds: 250_000_000)
            (data, response) = try await session.data(for: request)
        }

        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 { return nil }
        guard (200...299).contains(http.statusCode) else {
            throw ProviderError.commandFailed(L10n.format("cask_check.http", http.statusCode))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = json["version"] as? String, !version.trimmingCharacters(in: .whitespaces).isEmpty,
              json["artifacts"] is [[String: Any]] else { throw ProviderError.parsingFailed(token) }
        for name in localAppNames {
            if let match = CaskJSONParser.parse(data: data, localAppName: name, token: token, localBundleId: localBundleId) {
                return match
            }
        }
        return nil
    }

    private static func isTransientNetworkError(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed, .secureConnectionFailed:
            return true
        default:
            return false
        }
    }

    // MARK: - 安全护栏：路径校验（仅 /Applications 与 ~/Applications）
    public static func isAllowedPath(_ path: String) -> Bool {
        let standard = (path as NSString).standardizingPath
        if standard.hasPrefix("/Applications/") || standard == "/Applications" { return true }
        let homeApps = (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
        let homeStandard = (homeApps as NSString).standardizingPath
        if standard.hasPrefix(homeStandard + "/") || standard == homeStandard { return true }
        return false
    }

    private func loadFileCacheIntoMemory() {
        let json = StateStore.read(at: cachePath)
        guard let dict = json["caskCache"] as? [String: [String: Any]] else { return }
        for (k, v) in dict {
            // 跳过旧版无 Bundle ID 校验的缓存项（如早期误配的 telegram）
            guard (v["schemaVersion"] as? Int) == currentCaskCacheSchemaVersion else { continue }
            guard let ver = v["latestVersion"] as? String,
                  let checked = v["checkedAt"] as? TimeInterval else { continue }
            let homepage = v["homepage"] as? String
            let token = v["token"] as? String ?? ""
            let isPkg = v["isPkgInstaller"] as? Bool ?? false
            let matchedBundleId = v["matchedBundleId"] as? String
            if token.isEmpty { continue }
            if Date().timeIntervalSince1970 - checked < cacheValidity {
                memoryCache[k] = CaskCacheEntry(
                    latestVersion: ver,
                    homepage: homepage,
                    token: token,
                    checkedAt: checked,
                    isPkgInstaller: isPkg,
                    matchedBundleId: matchedBundleId
                )
            }
        }
    }

    private func persistEntry(key: String, entry: CaskCacheEntry) {
        StateStore.update(at: cachePath) { root in
            var cache = root["caskCache"] as? [String: [String: Any]] ?? [:]
            var dict: [String: Any] = [
                "latestVersion": entry.latestVersion,
                "checkedAt": entry.checkedAt,
                "token": entry.token,
                "schemaVersion": currentCaskCacheSchemaVersion,
                "isPkgInstaller": entry.isPkgInstaller
            ]
            if let hp = entry.homepage { dict["homepage"] = hp }
            if let bid = entry.matchedBundleId { dict["matchedBundleId"] = bid }
            cache = cache.filter { entry.checkedAt - ($0.value["checkedAt"] as? Double ?? 0) < cacheValidity }
            cache[key] = dict
            root["caskCache"] = cache
        }
    }

    // 测试辅助：清空内存缓存
    public func clearMemoryCache() {
        memoryCache.removeAll()
        negativeCache.removeAll()
        fileCacheLoaded = false
    }
}
