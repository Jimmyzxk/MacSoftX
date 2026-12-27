import Foundation

public enum NpmOutdatedParser {
    public struct NpmPackageOutdatedInfo: Decodable, Sendable {
        public let current: String?
        public let wanted: String?
        public let latest: String?
        public let location: String?

        public init(current: String? = nil, wanted: String? = nil, latest: String? = nil, location: String? = nil) {
            self.current = current
            self.wanted = wanted
            self.latest = latest
            self.location = location
        }
    }

    public struct ParseOutcome: Sendable {
        public let items: [UpdateItem]
        public let hadPackageEntries: Bool
    }

    /// 提取命令输出中的 JSON 主体（容忍前后混入的 `npm warn` / `npm notice` 文本）
    static func extractJSONPayload(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
           (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
            return trimmed
        }
        if let start = trimmed.firstIndex(of: "{"),
           let end = trimmed.lastIndex(of: "}"),
           start <= end {
            return String(trimmed[start...end])
        }
        if let start = trimmed.firstIndex(of: "["),
           let end = trimmed.lastIndex(of: "]"),
           start <= end {
            return String(trimmed[start...end])
        }
        return trimmed
    }

    private static func dictsFromEntry(_ rawValue: Any) -> [[String: Any]]? {
        if let dict = rawValue as? [String: Any] {
            return [dict]
        }
        if let arr = rawValue as? [[String: Any]] {
            return arr
        }
        return nil
    }

    /// 解析 npm outdated -g --json 输出（同时返回是否包含有效包条目，供跳过镜像降级误报后判断）
    static func parseDetailed(_ jsonString: String) throws -> ParseOutcome {
        let payload = extractJSONPayload(jsonString)
        guard !payload.isEmpty else {
            return ParseOutcome(items: [], hadPackageEntries: false)
        }

        guard let data = payload.data(using: .utf8) else {
            throw ProviderError.parsingFailed("Invalid UTF-8 data in npm outdated JSON")
        }

        // npm 当没有过期包时输出空对象 "{}" 或空数组 "[]"
        if payload == "{}" || payload == "[]" {
            return ParseOutcome(items: [], hadPackageEntries: false)
        }

        let rawRoot: Any
        do {
            rawRoot = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw ProviderError.parsingFailed(error.localizedDescription)
        }

        guard let packages = rawRoot as? [String: Any] else {
            throw ProviderError.parsingFailed("Unexpected JSON root in npm outdated output")
        }

        var items: [UpdateItem] = []
        var hadPackageEntries = false

        for (name, rawEntry) in packages {
            guard let dicts = dictsFromEntry(rawEntry) else {
                if name == "error" { throw ProviderError.commandFailed(String(payload.prefix(200))) }
                throw ProviderError.parsingFailed("npm: unexpected entry format for " + name)
            }

            let package = dicts.first(where: { ($0["dependent"] as? String) == "global" }) ?? dicts.first ?? [:]
            let currentRaw = (package["current"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let wanted = (package["wanted"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let latest = (package["latest"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

            let candidate = (latest?.isEmpty == false ? latest : nil) ?? (wanted?.isEmpty == false ? wanted : nil)
            if let candidate, candidate == "linked" || candidate == "git" || candidate.hasPrefix("git+") {
                hadPackageEntries = true
                continue
            }

            guard let target = candidate, target.first?.isNumber == true else {
                if name == "error" { throw ProviderError.commandFailed(String(payload.prefix(200))) }
                throw ProviderError.parsingFailed("npm: missing target version for " + name)
            }

            hadPackageEntries = true
            let current = (currentRaw?.isEmpty == false ? currentRaw : nil) ?? "?"
            if target == current { continue }
            // 镜像站同步滞后时（如本地 0.122.0 > 镜像 0.120.0）绝不误报降级更新
            if current != "?" && !SparkleVersionComparator.isVersion(target, newerThan: current) {
                continue
            }

            items.append(UpdateItem(
                providerId: "npm",
                name: name,
                currentVersion: current,
                latestVersion: target,
                kind: .cli,
                needsSudo: false,
                requiresLogin: false
            ))
        }

        let sorted = items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return ParseOutcome(items: sorted, hadPackageEntries: hadPackageEntries)
    }

    /// 解析 npm outdated -g --json 输出
    /// - Parameter jsonString: 命令 stdout JSON 字符串
    /// - Returns: UpdateItem 数组
    public static func parse(_ jsonString: String) throws -> [UpdateItem] {
        try parseDetailed(jsonString).items
    }
}

public final class NpmProvider: UpdateProvider, @unchecked Sendable {
    public let id: String = "npm"
    public let displayName: String = "npm"

    private let executableFinder: (@Sendable () async -> String?)?

    public init(executableFinder: (@Sendable () async -> String?)? = nil) {
        self.executableFinder = executableFinder
    }

    /// 定位 npm 二进制路径：
    /// 1. 优先通过 zsh login shell 查询 command -v npm (命中用户自定义 PATH 如 ~/.local/bin/npm、nvm)
    /// 2. 依次探测 /opt/homebrew/bin/npm、/usr/local/bin/npm、~/.local/bin/npm 等已知候选路径
    public static func resolveNpmPath() async -> String? {
        do {
            let res = try await ShellRunner.run("/bin/zsh", arguments: ["-lc", "command -v npm"], timeout: 5)
            if res.exitCode == 0 {
                let path = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if !path.isEmpty && FileManager.default.isExecutableFile(atPath: path) {
                    return path
                }
            }
        } catch {
            // 继续探查静态候选路径
        }

        let candidates = [
            ("~/.local/bin/npm" as NSString).expandingTildeInPath,
            "/opt/homebrew/bin/npm",
            "/usr/local/bin/npm",
            ("~/.nvm/current/bin/npm" as NSString).expandingTildeInPath,
            "/usr/bin/npm"
        ]

        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }

        return nil
    }

    private func getExecutablePath() async -> String? {
        if let finder = executableFinder {
            return await finder()
        }
        return await Self.resolveNpmPath()
    }

    public func isAvailable() async -> Bool {
        return await getExecutablePath() != nil
    }

    public func fetchOutdated() async throws -> [UpdateItem] {
        guard let npmPath = await getExecutablePath() else {
            throw ProviderError.managerMissing("npm")
        }

        // 镜像加速：仅本次只读扫描临时指定镜像；若镜像失败则自动回退到用户默认 registry
        if let mirror = await NpmMirror.current() {
            do {
                return try await runOutdated(npmPath: npmPath, registry: mirror)
            } catch {
                if error is CancellationError { throw error }
                return try await runOutdated(npmPath: npmPath, registry: nil)
            }
        }
        return try await runOutdated(npmPath: npmPath, registry: nil)
    }

    private func runOutdated(npmPath: String, registry: String?) async throws -> [UpdateItem] {
        var args = ["outdated", "-g", "--json"]
        if let registry {
            args += ["--registry", registry]
        }

        let result = try await ShellRunner.run(npmPath, arguments: args, timeout: 90)

        // npm outdated 规范：有过期包或镜像条目时退出码为 1，无过期包时为 0
        if result.exitCode == 0 || result.exitCode == 1 {
            let parsed = try NpmOutdatedParser.parseDetailed(result.stdout)
            if result.exitCode == 0 || !parsed.items.isEmpty || parsed.hadPackageEntries {
                return parsed.items
            }
        }

        let err = result.stderr.isEmpty ? result.stdout : result.stderr
        throw ProviderError.commandFailed(L10n.format("npm.outdated_failed", result.exitCode, String(err.prefix(200))))
    }

    public func update(_ item: UpdateItem) async throws -> UpdateResult {
        guard let npmPath = await getExecutablePath() else {
            throw ProviderError.managerMissing("npm")
        }

        // 更新命令：npm install -g <name>@latest，超时 300s
        let shellResult: ShellRunner.ShellResult
        do {
            shellResult = try await ShellRunner.run(
                npmPath,
                arguments: ["install", "-g", "\(item.name)@latest"],
                timeout: 300
            )
        } catch let error as ProviderError {
            switch error {
            case .managerMissing, .timedOut:
                throw error
            default:
                return .commandFailure(error.localizedDescription)
            }
        } catch {
            return .commandFailure(error.localizedDescription)
        }

        let tailStderr = BrewProvider.extractTail(shellResult.stderr, maxLines: 5)
        if shellResult.exitCode == 0 {
            return UpdateResult(ok: true, newVersion: item.latestVersion, message: tailStderr)
        } else {
            let errorText = shellResult.stderr.isEmpty ? shellResult.stdout : shellResult.stderr
            let message = BrewProvider.extractTail(errorText, maxLines: 5) ?? "Exit code \(shellResult.exitCode)"
            return .commandFailure(message)
        }
    }
}
