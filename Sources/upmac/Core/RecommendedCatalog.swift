import Foundation
import SwiftUI

public enum RecommendedCategory: String, CaseIterable, Identifiable, Sendable {
    case aiApps = "AI 桌面应用"
    case aiCLI = "AI 编程 & CLI"
    case devTools = "开发 & 终端"
    case utilities = "装机效率 & 影音"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .aiApps: return L10n.tr("recommended.cat.ai_apps")
        case .aiCLI: return L10n.tr("recommended.cat.ai_cli")
        case .devTools: return L10n.tr("recommended.cat.dev_tools")
        case .utilities: return L10n.tr("recommended.cat.utilities")
        }
    }

    public var systemImage: String {
        switch self {
        case .aiApps: return "sparkles"
        case .aiCLI: return "terminal.fill"
        case .devTools: return "chevron.left.forwardslash.chevron.right"
        case .utilities: return "square.grid.2x2.fill"
        }
    }

    public var tint: Color {
        switch self {
        case .aiApps: return Color(red: 0.62, green: 0.36, blue: 0.94)
        case .aiCLI: return Color(red: 0.24, green: 0.56, blue: 0.96)
        case .devTools: return Color(red: 0.95, green: 0.52, blue: 0.16)
        case .utilities: return Color(red: 0.18, green: 0.68, blue: 0.45)
        }
    }
}

public enum RecommendedInstallKind: String, Sendable {
    case cask
    case formula

    public var displayName: String {
        switch self {
        case .cask: return "Cask"
        case .formula: return "Formula"
        }
    }

    public var sourceColorId: String {
        switch self {
        case .cask: return "brew-cask"
        case .formula: return "brew"
        }
    }
}

public struct RecommendedItem: Identifiable, Sendable, Equatable {
    public let token: String
    public let name: String
    public let kind: RecommendedInstallKind
    public let category: RecommendedCategory
    public let summary: String
    public let homepage: String
    public let appNames: [String]
    public let bundleIds: [String]
    public let cliNames: [String]
    public let npmPackages: [String]
    public let isCliOnlyCask: Bool
    public let symbol: String

    public var id: String { "\(kind.rawValue):\(token)" }

    public var localizedSummary: String {
        let key = "rec.\(token)"
        let localized = L10n.tr(key)
        return localized == key ? summary : localized
    }

    public var installArguments: [String] {
        switch kind {
        case .cask: return ["install", "--cask", token]
        case .formula: return ["install", token]
        }
    }

    public var installCommand: String {
        switch kind {
        case .cask: return "brew install --cask \(token)"
        case .formula: return "brew install \(token)"
        }
    }

    public init(
        token: String,
        name: String,
        kind: RecommendedInstallKind,
        category: RecommendedCategory,
        summary: String,
        homepage: String,
        appNames: [String] = [],
        bundleIds: [String] = [],
        cliNames: [String] = [],
        npmPackages: [String] = [],
        isCliOnlyCask: Bool = false,
        symbol: String = "shippingbox.fill"
    ) {
        self.token = token
        self.name = name
        self.kind = kind
        self.category = category
        self.summary = summary
        self.homepage = homepage
        self.appNames = appNames
        self.bundleIds = bundleIds
        self.cliNames = cliNames
        self.npmPackages = npmPackages
        self.isCliOnlyCask = isCliOnlyCask
        self.symbol = symbol
    }
}

public enum RecommendedMatchStatus: Equatable, Sendable {
    case managed(InventoryItem)
    case manual(InventoryItem)
    case notInstalled
}

/// 精选常用软件目录（全部 token 均经 formulae.brew.sh 实测校验，优先 AI 工具）
public enum RecommendedCatalog {
    public static let all: [RecommendedItem] = [
        // MARK: - AI 桌面应用
        RecommendedItem(
            token: "claude", name: "Claude", kind: .cask, category: .aiApps,
            summary: "Anthropic 官方桌面端，支持长文档分析与 MCP 工具扩展",
            homepage: "https://claude.ai/download",
            appNames: ["Claude.app", "Claude"],
            bundleIds: ["com.anthropic.claudefordesktop"],
            symbol: "brain.head.profile"
        ),
        RecommendedItem(
            token: "chatgpt", name: "ChatGPT", kind: .cask, category: .aiApps,
            summary: "OpenAI 官方 macOS 客户端，快捷键随时唤起对话与语音",
            homepage: "https://openai.com/chatgpt/desktop/",
            appNames: ["ChatGPT.app", "ChatGPT"],
            bundleIds: ["com.openai.codex"],
            symbol: "bubble.left.and.bubble.right.fill"
        ),
        RecommendedItem(
            token: "antigravity", name: "Google Antigravity", kind: .cask, category: .aiApps,
            summary: "Google AI Agent 编程环境，支持多任务协作与代码审查",
            homepage: "https://antigravity.google",
            appNames: ["Antigravity.app", "Antigravity"],
            bundleIds: ["com.google.antigravity"],
            symbol: "sparkles"
        ),
        RecommendedItem(
            token: "opencode-desktop", name: "OpenCode", kind: .cask, category: .aiApps,
            summary: "开源 AI 编程助手桌面版，支持多模型与本地/远程工作区",
            homepage: "https://opencode.ai",
            appNames: ["OpenCode.app", "OpenCode"],
            bundleIds: ["ai.opencode.desktop"],
            symbol: "curlybraces"
        ),
        RecommendedItem(
            token: "cc-switch", name: "CC Switch", kind: .cask, category: .aiApps,
            summary: "Claude Code / Codex 等多平台 AI 供应商配置快速切换工具",
            homepage: "https://github.com/farion1231/cc-switch",
            appNames: ["CC Switch.app", "CC Switch"],
            bundleIds: ["com.ccswitch.desktop"],
            symbol: "arrow.left.arrow.right.circle.fill"
        ),
        RecommendedItem(
            token: "lm-studio", name: "LM Studio", kind: .cask, category: .aiApps,
            summary: "本地大模型图形界面，一键下载运行开源模型并提供 API",
            homepage: "https://lmstudio.ai",
            appNames: ["LM Studio.app", "LM Studio"],
            bundleIds: ["ai.elementlabs.lmstudio"],
            symbol: "desktopcomputer"
        ),
        RecommendedItem(
            token: "ollama-app", name: "Ollama", kind: .cask, category: .aiApps,
            summary: "极简本地大模型桌面端，开箱即用运行 Llama / Qwen / DeepSeek",
            homepage: "https://ollama.com",
            appNames: ["Ollama.app", "Ollama"],
            bundleIds: ["com.electron.ollama"],
            symbol: "cpu.fill"
        ),
        RecommendedItem(
            token: "cherry-studio", name: "Cherry Studio", kind: .cask, category: .aiApps,
            summary: "多服务商聚合 AI 对话客户端，支持知识库与快捷助手",
            homepage: "https://cherry-ai.com",
            appNames: ["Cherry Studio.app", "Cherry Studio"],
            symbol: "wand.and.stars"
        ),
        RecommendedItem(
            token: "jan", name: "Jan", kind: .cask, category: .aiApps,
            summary: "离线优先的开源 AI 桌面助手，数据全部留在本地",
            homepage: "https://jan.ai",
            appNames: ["Jan.app", "Jan"],
            bundleIds: ["jan.ai.app"],
            symbol: "lock.shield.fill"
        ),
        RecommendedItem(
            token: "perplexity", name: "Perplexity", kind: .cask, category: .aiApps,
            summary: "AI 搜索与问答客户端，带引用来源的即时检索体验",
            homepage: "https://www.perplexity.ai",
            appNames: ["Perplexity.app", "Perplexity"],
            bundleIds: ["ai.perplexity.macv3"],
            symbol: "magnifyingglass.circle.fill"
        ),

        // MARK: - AI 编程 & CLI
        RecommendedItem(
            token: "claude-code", name: "Claude Code", kind: .cask, category: .aiCLI,
            summary: "Anthropic 终端 AI 编程 Agent，直接读写工程并运行命令",
            homepage: "https://docs.anthropic.com/en/docs/claude-code",
            cliNames: ["claude", "claude-code"],
            npmPackages: ["@anthropic-ai/claude-code", "claude-code"],
            isCliOnlyCask: true,
            symbol: "terminal.fill"
        ),
        RecommendedItem(
            token: "codex", name: "Codex CLI", kind: .cask, category: .aiCLI,
            summary: "OpenAI 开源终端编程智能体，支持沙盒执行与补丁审查",
            homepage: "https://github.com/openai/codex",
            cliNames: ["codex"],
            npmPackages: ["@openai/codex"],
            isCliOnlyCask: true,
            symbol: "command.square.fill"
        ),
        RecommendedItem(
            token: "gemini-cli", name: "Gemini CLI", kind: .formula, category: .aiCLI,
            summary: "Google 官方开源命令行 AI 工具，适合代码问答与自动化",
            homepage: "https://github.com/google-gemini/gemini-cli",
            cliNames: ["gemini", "gemini-cli"],
            npmPackages: ["@google/gemini-cli"],
            symbol: "sparkles.rectangle.stack.fill"
        ),
        RecommendedItem(
            token: "opencode", name: "OpenCode CLI", kind: .formula, category: .aiCLI,
            summary: "专为终端打造的开源 AI 编程 Agent，可接入主流模型 API",
            homepage: "https://opencode.ai",
            cliNames: ["opencode"],
            npmPackages: ["opencode-ai"],
            symbol: "chevron.forward.square.fill"
        ),
        RecommendedItem(
            token: "ollama", name: "Ollama CLI", kind: .formula, category: .aiCLI,
            summary: "命令行拉取、管理并提供本地 LLM 推理服务",
            homepage: "https://ollama.com",
            cliNames: ["ollama"],
            symbol: "server.rack"
        ),
        RecommendedItem(
            token: "aichat", name: "AIChat", kind: .formula, category: .aiCLI,
            summary: "轻量全能的终端 AI 对话、Shell 辅助与 RAG 工具",
            homepage: "https://github.com/sigoden/aichat",
            cliNames: ["aichat"],
            symbol: "text.bubble.fill"
        ),
        RecommendedItem(
            token: "llm", name: "LLM CLI", kind: .formula, category: .aiCLI,
            summary: "Simon Willison 开发的模型调用与管道工具，插件生态丰富",
            homepage: "https://llm.datasette.io",
            cliNames: ["llm"],
            symbol: "arrow.triangle.branch"
        ),

        // MARK: - 开发 & 终端
        RecommendedItem(
            token: "visual-studio-code", name: "Visual Studio Code", kind: .cask, category: .devTools,
            summary: "主流轻量可扩展代码编辑器，AI 插件与远程开发齐全",
            homepage: "https://code.visualstudio.com",
            appNames: ["Visual Studio Code.app", "Code"],
            bundleIds: ["com.microsoft.VSCode"],
            symbol: "chevron.left.forwardslash.chevron.right"
        ),
        RecommendedItem(
            token: "zed", name: "Zed", kind: .cask, category: .devTools,
            summary: "Rust 编写的高性能编辑器，内置 AI 补全与多人协作",
            homepage: "https://zed.dev",
            appNames: ["Zed.app", "Zed"],
            bundleIds: ["dev.zed.Zed"],
            symbol: "bolt.fill"
        ),
        RecommendedItem(
            token: "ghostty", name: "Ghostty", kind: .cask, category: .devTools,
            summary: "原生 GPU 加速终端模拟器，启动快、配置简洁",
            homepage: "https://ghostty.org",
            appNames: ["Ghostty.app", "Ghostty"],
            bundleIds: ["com.mitchellh.ghostty"],
            symbol: "apple.terminal.fill"
        ),
        RecommendedItem(
            token: "iterm2", name: "iTerm2", kind: .cask, category: .devTools,
            summary: "功能全面的经典 macOS 终端，支持分屏、热键与脚本",
            homepage: "https://iterm2.com",
            appNames: ["iTerm.app", "iTerm2"],
            bundleIds: ["com.googlecode.iterm2"],
            symbol: "rectangle.split.2x1.fill"
        ),
        RecommendedItem(
            token: "warp", name: "Warp", kind: .cask, category: .devTools,
            summary: "现代块式终端，内置 AI 命令生成与团队工作流",
            homepage: "https://www.warp.dev",
            appNames: ["Warp.app", "Warp"],
            symbol: "sparkles.tv.fill"
        ),
        RecommendedItem(
            token: "orbstack", name: "OrbStack", kind: .cask, category: .devTools,
            summary: "轻量高速的 Docker 与 Linux 虚拟机替代方案",
            homepage: "https://orbstack.dev",
            appNames: ["OrbStack.app", "OrbStack"],
            bundleIds: ["dev.kdrag0n.MacVirt"],
            symbol: "shippingbox.circle.fill"
        ),
        RecommendedItem(
            token: "uv", name: "uv", kind: .formula, category: .devTools,
            summary: "极速 Python 包与工具管理器（AI/脚本环境必备）",
            homepage: "https://docs.astral.sh/uv/",
            symbol: "bolt.horizontal.fill"
        ),
        RecommendedItem(
            token: "gh", name: "GitHub CLI", kind: .formula, category: .devTools,
            summary: "在终端管理 PR、Issue、Release 与 GitHub Actions",
            homepage: "https://cli.github.com",
            symbol: "externaldrive.connected.to.line.below.fill"
        ),

        // MARK: - 装机效率 & 影音
        RecommendedItem(
            token: "raycast", name: "Raycast", kind: .cask, category: .utilities,
            summary: "高效率启动器，集成剪贴板、窗口管理与丰富插件市场",
            homepage: "https://www.raycast.com",
            appNames: ["Raycast.app", "Raycast"],
            bundleIds: ["com.raycast.macos"],
            symbol: "command"
        ),
        RecommendedItem(
            token: "obsidian", name: "Obsidian", kind: .cask, category: .utilities,
            summary: "本地优先的 Markdown 双链知识库与长期笔记工具",
            homepage: "https://obsidian.md",
            appNames: ["Obsidian.app", "Obsidian"],
            bundleIds: ["md.obsidian"],
            symbol: "book.closed.fill"
        ),
        RecommendedItem(
            token: "google-chrome", name: "Google Chrome", kind: .cask, category: .utilities,
            summary: "主流跨平台浏览器，开发调试与扩展生态完善",
            homepage: "https://www.google.com/chrome/",
            appNames: ["Google Chrome.app", "Google Chrome"],
            bundleIds: ["com.google.Chrome"],
            symbol: "globe"
        ),
        RecommendedItem(
            token: "rectangle", name: "Rectangle", kind: .cask, category: .utilities,
            summary: "开源免费窗口分屏快捷键工具，轻量稳定",
            homepage: "https://rectangleapp.com",
            appNames: ["Rectangle.app", "Rectangle"],
            bundleIds: ["com.knollsoft.Rectangle"],
            symbol: "rectangle.split.2x2.fill"
        ),
        RecommendedItem(
            token: "stats", name: "Stats", kind: .cask, category: .utilities,
            summary: "开源菜单栏系统监控（CPU、内存、温度、网速）",
            homepage: "https://github.com/exelban/stats",
            appNames: ["Stats.app", "Stats"],
            bundleIds: ["eu.exelban.Stats"],
            symbol: "gauge.with.dots.needle.67percent"
        ),
        RecommendedItem(
            token: "maccy", name: "Maccy", kind: .cask, category: .utilities,
            summary: "极简开源剪贴板历史工具，纯键盘快速检索",
            homepage: "https://maccy.app",
            appNames: ["Maccy.app", "Maccy"],
            bundleIds: ["org.p0deje.Maccy"],
            symbol: "clipboard.fill"
        ),
        RecommendedItem(
            token: "shottr", name: "Shottr", kind: .cask, category: .utilities,
            summary: "轻量极速截图、滚动长图与标注工具",
            homepage: "https://shottr.cc",
            appNames: ["Shottr.app", "Shottr"],
            bundleIds: ["cc.ffitch.shottr"],
            symbol: "camera.viewfinder"
        ),
        RecommendedItem(
            token: "iina", name: "IINA", kind: .cask, category: .utilities,
            summary: "原生 macOS 现代开源视频播放器，基于 mpv 内核",
            homepage: "https://iina.io",
            appNames: ["IINA.app", "IINA"],
            bundleIds: ["com.colliderli.iina"],
            symbol: "play.rectangle.fill"
        ),
    ]

    /// 过滤搜索词与分类
    public static func filter(
        _ items: [RecommendedItem] = all,
        searchText: String,
        category: RecommendedCategory?
    ) -> [RecommendedItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if let category, item.category != category { return false }
            guard !q.isEmpty else { return true }
            return item.name.lowercased().contains(q)
                || item.token.lowercased().contains(q)
                || item.summary.lowercased().contains(q)
                || item.localizedSummary.lowercased().contains(q)
                || item.category.rawValue.lowercased().contains(q)
                || item.category.displayName.lowercased().contains(q)
        }
    }

    /// 对照当前库存判断推荐项的本机状态
    public static func matchStatus(for item: RecommendedItem, in inventory: [InventoryItem]) -> RecommendedMatchStatus {
        let tokenLower = item.token.lowercased()

        // 1. 精确匹配 Homebrew 托管记录
        if item.kind == .cask {
            if let exact = inventory.first(where: { $0.id.lowercased() == "brew-cask:\(tokenLower)" }) {
                return .managed(exact)
            }
        } else {
            if let exact = inventory.first(where: {
                ($0.sourceId == "brew-formula" || $0.sourceId == "brew")
                    && $0.name.lowercased() == tokenLower
            }) {
                return .managed(exact)
            }
        }

        // 2. CLI 工具 / 纯命令行 Cask：支持 npm 包名与命令别名跨源匹配（以及独立安装的 local-cli）
        if item.kind == .formula || item.isCliOnlyCask {
            let lowerNpm = Set(item.npmPackages.map { $0.lowercased() })
            if !lowerNpm.isEmpty,
               let npmHit = inventory.first(where: {
                   $0.kind == .cli && $0.sourceId.lowercased() == "npm" && lowerNpm.contains($0.name.lowercased())
               }) {
                return npmHit.status == .managed ? .managed(npmHit) : .manual(npmHit)
            }

            let candidateNames = Set(([tokenLower] + item.cliNames.map { $0.lowercased() }))
            if let managedHit = inventory.first(where: {
                $0.kind == .cli && $0.status == .managed && candidateNames.contains($0.name.lowercased())
            }) {
                return .managed(managedHit)
            }
            if let localHit = inventory.first(where: {
                $0.kind == .cli && candidateNames.contains($0.name.lowercased())
            }) {
                return localHit.status == .managed ? .managed(localHit) : .manual(localHit)
            }
            return .notInstalled
        }

        // 3. 桌面应用优先按 Bundle ID 精确匹配
        let lowerBundleIds = Set(item.bundleIds.map { $0.lowercased() })
        if !lowerBundleIds.isEmpty,
           let byBundle = inventory.first(where: {
               guard let bid = $0.bundleId?.lowercased() else { return false }
               return lowerBundleIds.contains(bid)
           }) {
            return byBundle.status == .managed ? .managed(byBundle) : .manual(byBundle)
        }

        // 4. 按应用显示名 / .app 文件名匹配
        let normTargets = Set(item.appNames.map { CaskToken.normalizeAppName($0) })
        if !normTargets.isEmpty,
           let byName = inventory.first(where: { inv in
               guard inv.kind == .app else { return false }
               if normTargets.contains(CaskToken.normalizeAppName(inv.name)) { return true }
               if let path = inv.path {
                   let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
                   if normTargets.contains(CaskToken.normalizeAppName(stem)) { return true }
               }
               return false
           }) {
            return byName.status == .managed ? .managed(byName) : .manual(byName)
        }

        return .notInstalled
    }
}

/// 精选软件一键安装执行器（严格 token 校验 + 参数化调用 brew install）
@MainActor
public final class RecommendedInstallService: ObservableObject {
    public static let shared = RecommendedInstallService()

    public enum InstallStatus: Equatable, Sendable {
        case idle
        case installing
        case installed(message: String)
        case failed(message: String)
    }

    @Published public private(set) var statuses: [String: InstallStatus] = [:]
    @Published public private(set) var activeItemId: String?

    private init() {}

    public func status(for item: RecommendedItem) -> InstallStatus {
        statuses[item.id] ?? .idle
    }

    public func install(
        _ item: RecommendedItem,
        inventoryService: InventoryService,
        brewPath: String? = BrewPaths.brewPath(),
        runner: CaskInstaller.CommandRunner? = nil
    ) async {
        guard activeItemId == nil else { return }
        guard CaskInstaller.isValidToken(item.token) else {
            statuses[item.id] = .failed(message: L10n.tr("recommended.install.invalid_token"))
            return
        }
        guard let brewPath else {
            statuses[item.id] = .failed(message: L10n.tr("recommended.install.no_brew"))
            return
        }

        activeItemId = item.id
        statuses[item.id] = .installing
        defer { activeItemId = nil }

        let exec: CaskInstaller.CommandRunner = runner ?? { exe, args, timeout in
            try await ShellRunner.run(exe, arguments: args, timeout: timeout)
        }

        do {
            let result = try await exec(brewPath, item.installArguments, 600)
            if result.exitCode == 0 {
                statuses[item.id] = .installed(message: L10n.tr("recommended.install.success"))
                await inventoryService.refresh()
            } else {
                let errText = result.stderr.isEmpty ? result.stdout : result.stderr
                let mapped = CaskInstaller.mapFailure(
                    token: item.token,
                    mode: .force,
                    exitCode: result.exitCode,
                    errorText: errText
                )
                if mapped.ok {
                    statuses[item.id] = .installed(message: mapped.message ?? L10n.tr("common.installed"))
                    await inventoryService.refresh()
                } else {
                    statuses[item.id] = .failed(message: mapped.message ?? L10n.tr("recommended.install.failed_generic"))
                }
            }
        } catch let error as ProviderError where error == .timedOut {
            statuses[item.id] = .failed(message: L10n.tr("recommended.install.timeout"))
        } catch {
            statuses[item.id] = .failed(message: L10n.format("recommended.install.error", error.localizedDescription))
        }
    }
}
