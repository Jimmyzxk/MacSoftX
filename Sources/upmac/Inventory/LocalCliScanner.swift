import Foundation

/// 已知独立安装 AI / 开发 CLI 的规格定义
public struct LocalCliSpec: Sendable, Equatable {
    public let command: String
    public let displayName: String
    /// 若包管理器库存已包含任一别名（格式 `<sourceId>:<name>` 或完整 id），则不重复记为本地独立 CLI
    public let managedPackageAliases: [String]
    /// 与可执行文件同目录的纯文本版本文件（如 `.muse-version`），只读零副作用
    public let versionMetadataFile: String?
    /// 是否允许执行 `--version`（默认 false：部分 AI CLI 如 agy / muse 会在 --version 时触发静默自更新，扫描必须严格只读）
    public let allowVersionProbe: Bool
    public let versionArgs: [String]

    public init(
        command: String,
        displayName: String,
        managedPackageAliases: [String] = [],
        versionMetadataFile: String? = nil,
        allowVersionProbe: Bool = false,
        versionArgs: [String] = ["--version"]
    ) {
        self.command = command
        self.displayName = displayName
        self.managedPackageAliases = managedPackageAliases
        self.versionMetadataFile = versionMetadataFile
        self.allowVersionProbe = allowVersionProbe
        self.versionArgs = versionArgs
    }
}

/// 扫描常见用户 bin 目录中由官方安装器 / 独立脚本安装的 AI CLI（只读探测、严格去重、绝不扫任意脚本噪音）
public enum LocalCliScanner {
    public static let sourceId = "local-cli"
    public static let sourceDisplayName = "本地 CLI"

    /// 常见用户级 CLI 目录（不含 /usr/bin，避免误拾系统工具；不含 /Volumes/*，避免触发外置卷扫描）
    public static func defaultDirectories(homeDirectory: String = NSHomeDirectory()) -> [String] {
        let relative = [
            ".local/bin",
            ".opencode/bin",
            ".t3/bin",
            ".amp/bin",
            ".kimi/bin",
            ".qwen/bin",
            ".cursor/bin",
            ".lmstudio/bin"
        ]
        var dirs = relative.map { (homeDirectory as NSString).appendingPathComponent($0) }
        dirs.append(contentsOf: ["/opt/homebrew/bin", "/usr/local/bin"])
        return dirs
    }

    /// 精选主流 AI 编程 / Agent CLI 白名单
    public static let knownSpecs: [LocalCliSpec] = [
        LocalCliSpec(
            command: "claude",
            displayName: "Claude Code",
            managedPackageAliases: ["brew-cask:claude-code", "npm:@anthropic-ai/claude-code", "npm:claude-code"]
        ),
        LocalCliSpec(
            command: "codex",
            displayName: "Codex CLI",
            managedPackageAliases: ["brew-cask:codex", "npm:@openai/codex"]
        ),
        LocalCliSpec(
            command: "gemini",
            displayName: "Gemini CLI",
            managedPackageAliases: ["brew:gemini-cli", "npm:@google/gemini-cli"]
        ),
        LocalCliSpec(
            command: "opencode",
            displayName: "OpenCode CLI",
            managedPackageAliases: ["brew:opencode", "npm:opencode-ai"]
        ),
        LocalCliSpec(
            command: "ollama",
            displayName: "Ollama CLI",
            managedPackageAliases: ["brew:ollama"]
        ),
        LocalCliSpec(
            command: "aichat",
            displayName: "AIChat",
            managedPackageAliases: ["brew:aichat"]
        ),
        LocalCliSpec(
            command: "llm",
            displayName: "LLM CLI",
            managedPackageAliases: ["brew:llm", "pipx:llm", "uv:llm"]
        ),
        LocalCliSpec(
            command: "aider",
            displayName: "Aider",
            managedPackageAliases: ["brew:aider", "pipx:aider-chat", "uv:aider-chat"]
        ),
        LocalCliSpec(
            command: "goose",
            displayName: "Goose",
            managedPackageAliases: ["brew:block-goose-cli", "brew-cask:goose"]
        ),
        LocalCliSpec(
            command: "crush",
            displayName: "Crush",
            managedPackageAliases: ["brew:crush"]
        ),
        LocalCliSpec(
            command: "qwen",
            displayName: "Qwen Code",
            managedPackageAliases: ["brew:qwen-code", "npm:@qwen-code/qwen-code"]
        ),
        LocalCliSpec(
            command: "grok",
            displayName: "Grok CLI",
            managedPackageAliases: ["npm:@xai-official/grok"]
        ),
        LocalCliSpec(
            command: "codebuddy",
            displayName: "CodeBuddy CLI",
            managedPackageAliases: ["npm:@tencent-ai/codebuddy-code"]
        ),
        LocalCliSpec(
            command: "amp",
            displayName: "Amp",
            managedPackageAliases: ["npm:@sourcegraph/amp"]
        ),
        LocalCliSpec(command: "cursor-agent", displayName: "Cursor Agent"),
        LocalCliSpec(
            command: "kimi",
            displayName: "Kimi CLI",
            managedPackageAliases: ["uv:kimi-cli"]
        ),
        LocalCliSpec(command: "kiro-cli", displayName: "Kiro CLI"),
        LocalCliSpec(command: "droid", displayName: "Droid CLI"),
        LocalCliSpec(
            command: "pi",
            displayName: "Pi CLI",
            managedPackageAliases: ["npm:@mariozechner/pi-coding-agent"]
        ),
        LocalCliSpec(command: "agy", displayName: "Antigravity CLI"),
        LocalCliSpec(command: "agx", displayName: "AGX CLI"),
        LocalCliSpec(command: "muse", displayName: "Muse Code", versionMetadataFile: ".muse-version"),
        LocalCliSpec(command: "t3", displayName: "T3 CLI"),
        LocalCliSpec(command: "omp", displayName: "Oh My Pi"),
        LocalCliSpec(command: "hermes", displayName: "Hermes Agent"),
        LocalCliSpec(
            command: "browser-use",
            displayName: "Browser Use",
            managedPackageAliases: ["uv:browser-use", "pipx:browser-use"]
        ),
        LocalCliSpec(
            command: "trae-cli",
            displayName: "Trae Agent",
            managedPackageAliases: ["uv:trae-agent"]
        ),
    ]

    /// 指向包管理器托管目录的符号链接应跳过（由对应包管理器统一追踪，避免重复）
    private static let managedTargetMarkers = [
        "/Cellar/",
        "/Caskroom/",
        "/node_modules/",
        "/.nvm/versions/",
        "/.local/share/uv/tools/",
        "/.local/pipx/venvs/",
        "/.cargo/bin/",
    ]

    public typealias VersionRunner = @Sendable (String, [String], TimeInterval) async throws -> ShellRunner.ShellResult

    /// 从 `--version` 输出中提取首个语义化版本号
    public static func extractVersion(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pattern = #"(?<![0-9.])v?(\d+\.\d+(?:\.\d+)?(?:-[0-9A-Za-z.\-]+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let range = Range(match.range(at: 1), in: trimmed) else {
            return nil
        }
        return String(trimmed[range])
    }

    /// 从符号链接路径本身提取版本号（如 ~/.local/share/claude/versions/2.1.358），避免启动子进程
    public static func extractVersionFromPath(_ path: String) -> String? {
        let last = (path as NSString).lastPathComponent
        guard last.range(of: #"^\d+\.\d+(?:\.\d+)?(?:-[0-9A-Za-z.\-]+)?$"#, options: .regularExpression) != nil else {
            return nil
        }
        return last
    }

    /// 判断路径或任一祖先符号链接是否指向外置卷（/Volumes/*），仅读取 symlink 元数据而不打开目标卷
    public static func resolvesIntoExternalVolume(_ path: String, fileManager: FileManager = .default) -> Bool {
        var current = (path as NSString).expandingTildeInPath
        var hops = 0
        while hops < 8 {
            hops += 1
            if current.hasPrefix("/Volumes/") {
                return true
            }
            // 逐级检查祖先目录是否为指向 /Volumes/* 的符号链接
            var probe = current
            var redirected = false
            while probe != "/" && !probe.isEmpty {
                if let dest = try? fileManager.destinationOfSymbolicLink(atPath: probe) {
                    let next: String
                    if dest.hasPrefix("/") {
                        next = dest
                    } else {
                        next = ((probe as NSString).deletingLastPathComponent as NSString).appendingPathComponent(dest)
                    }
                    let suffix = String(current.dropFirst(probe.count))
                    current = (next + suffix)
                    redirected = true
                    break
                }
                let parent = (probe as NSString).deletingLastPathComponent
                if parent == probe { break }
                probe = parent
            }
            if !redirected { break }
        }
        return current.hasPrefix("/Volumes/")
    }

    /// 扫描本地独立安装的已知 AI CLI，自动去重已被包管理器纳管的项
    public static func scan(
        existingItems: [InventoryItem],
        directories: [String]? = nil,
        specs: [LocalCliSpec] = knownSpecs,
        probeVersion: Bool = true,
        fileManager: FileManager = .default,
        runner: VersionRunner? = nil
    ) async -> [InventoryItem] {
        let searchDirs = directories ?? defaultDirectories()
        let exec: VersionRunner = runner ?? { exe, args, timeout in
            try await ShellRunner.run(exe, arguments: args, timeout: timeout)
        }

        var existingIds = Set<String>()
        var existingQualifiedNames = Set<String>()
        var managedCliNames = Set<String>()
        for item in existingItems {
            existingIds.insert(item.id.lowercased())
            existingQualifiedNames.insert("\(item.sourceId.lowercased()):\(item.name.lowercased())")
            if item.kind == .cli && item.status == .managed {
                managedCliNames.insert(item.name.lowercased())
            }
        }

        var results: [InventoryItem] = []
        var seenCommands = Set<String>()

        for spec in specs {
            let cmdLower = spec.command.lowercased()
            guard !seenCommands.contains(cmdLower) else { continue }

            // 1. 已被包管理器记录（精确别名或同名受管 CLI），跳过避免重复
            if managedCliNames.contains(cmdLower) { continue }
            if spec.managedPackageAliases.contains(where: { alias in
                let lower = alias.lowercased()
                return existingIds.contains(lower) || existingQualifiedNames.contains(lower)
            }) {
                continue
            }

            // 2. 依次在常见用户 bin 目录中查找（使用 lstat，避免对指向外置卷的 symlink 触发 access()）
            var matchedPath: String?
            var immediateLinkTarget: String?
            for dir in searchDirs {
                let candidate = (dir as NSString).appendingPathComponent(spec.command)
                var st = stat()
                guard lstat(candidate, &st) == 0 else { continue }
                let mode = st.st_mode & S_IFMT
                if mode == S_IFLNK {
                    matchedPath = candidate
                    immediateLinkTarget = try? fileManager.destinationOfSymbolicLink(atPath: candidate)
                    break
                } else if mode == S_IFREG && fileManager.isExecutableFile(atPath: candidate) {
                    matchedPath = candidate
                    break
                }
            }

            guard let foundPath = matchedPath else { continue }

            // 3. 若符号链接本身直接指向包管理器托管目录（如 Homebrew Cellar / npm / uv），跳过避免重复
            if let target = immediateLinkTarget,
               managedTargetMarkers.contains(where: { target.contains($0) }) {
                continue
            }

            // 4. 提取版本号（严格只读）：优先 symlink 文件名 → 同目录纯文本版本文件 → 仅对明确标记安全的工具运行 --version
            var version = "?"
            let foundDir = (foundPath as NSString).deletingLastPathComponent
            if let target = immediateLinkTarget, let fromPath = extractVersionFromPath(target) {
                version = fromPath
            } else if let metaFile = spec.versionMetadataFile {
                let metaPath = (foundDir as NSString).appendingPathComponent(metaFile)
                if let raw = try? String(contentsOfFile: metaPath, encoding: .utf8),
                   let parsed = extractVersion(from: raw) {
                    version = parsed
                }
            } else if probeVersion, spec.allowVersionProbe, !resolvesIntoExternalVolume(foundPath, fileManager: fileManager) {
                if let res = try? await exec(foundPath, spec.versionArgs, 2),
                   res.exitCode == 0 {
                    let combined = res.stdout.isEmpty ? res.stderr : res.stdout
                    if let parsed = extractVersion(from: combined) {
                        version = parsed
                    }
                }
            }

            seenCommands.insert(cmdLower)
            results.append(InventoryItem(
                id: "\(sourceId):\(spec.command)",
                name: spec.command,
                version: version,
                kind: .cli,
                sourceId: sourceId,
                sourceDisplayName: sourceDisplayName,
                status: .unmanaged,
                bundleId: nil,
                path: foundPath
            ))
        }

        return results.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
