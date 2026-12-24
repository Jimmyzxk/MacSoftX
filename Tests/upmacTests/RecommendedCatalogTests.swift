import XCTest
@testable import upmac

final class RecommendedCatalogTests: XCTestCase {

    func testCatalogTokensAreValidUniqueAndHTTPS() {
        XCTAssertFalse(RecommendedCatalog.all.isEmpty)
        var seenIds = Set<String>()
        for item in RecommendedCatalog.all {
            XCTAssertTrue(CaskInstaller.isValidToken(item.token), "非法 token: \(item.token)")
            XCTAssertTrue(seenIds.insert(item.id).inserted, "重复推荐项 id: \(item.id)")
            guard let url = URL(string: item.homepage) else {
                XCTFail("无效官网 URL: \(item.homepage)")
                continue
            }
            XCTAssertEqual(url.scheme?.lowercased(), "https", "官网必须为 HTTPS: \(item.homepage)")
        }

        // 确保 AI 分类排在最前且包含推荐内容
        XCTAssertEqual(RecommendedCategory.allCases.first, .aiApps)
        XCTAssertGreaterThan(RecommendedCatalog.filter(searchText: "", category: .aiApps).count, 0)
        XCTAssertGreaterThan(RecommendedCatalog.filter(searchText: "", category: .aiCLI).count, 0)
    }

    func testFilterByCategoryAndKeyword() {
        let aiOnly = RecommendedCatalog.filter(searchText: "", category: .aiApps)
        XCTAssertTrue(aiOnly.allSatisfy { $0.category == .aiApps })

        let byToken = RecommendedCatalog.filter(searchText: "claude-code", category: nil)
        XCTAssertEqual(byToken.map(\.token), ["claude-code"])

        let bySummary = RecommendedCatalog.filter(searchText: "剪贴板", category: .utilities)
        XCTAssertTrue(bySummary.contains(where: { $0.token == "maccy" }))

        let mismatchedCategory = RecommendedCatalog.filter(searchText: "claude-code", category: .utilities)
        XCTAssertTrue(mismatchedCategory.isEmpty)
    }

    func testMatchStatusCoversManagedManualCLIAndNotInstalled() {
        let claude = RecommendedCatalog.all.first { $0.token == "claude" }!
        let ollamaFormula = RecommendedCatalog.all.first { $0.id == "formula:ollama" }!
        let claudeCode = RecommendedCatalog.all.first { $0.token == "claude-code" }!
        let raycast = RecommendedCatalog.all.first { $0.token == "raycast" }!
        let iina = RecommendedCatalog.all.first { $0.token == "iina" }!
        let ghostty = RecommendedCatalog.all.first { $0.token == "ghostty" }!

        let managedCask = InventoryItem(
            id: "brew-cask:claude",
            name: "Claude",
            version: "1.0.0",
            kind: .app,
            sourceId: "brew-cask",
            sourceDisplayName: "Homebrew Cask",
            status: .managed,
            bundleId: "com.anthropic.claudefordesktop",
            path: "/Applications/Claude.app"
        )
        let managedFormula = InventoryItem(
            id: "brew:ollama",
            name: "ollama",
            version: "0.6.0",
            kind: .cli,
            sourceId: "brew-formula",
            sourceDisplayName: "Homebrew",
            status: .managed
        )
        let manualByBundle = InventoryItem(
            id: "app:/Applications/Raycast.app",
            name: "MyLauncher",
            version: "1.90.0",
            kind: .app,
            sourceId: "manual",
            sourceDisplayName: "手动安装",
            status: .unmanaged,
            bundleId: "com.raycast.macos",
            path: "/Applications/Raycast.app"
        )
        let manualByStem = InventoryItem(
            id: "app:/Applications/IINA.app",
            name: "IINA Media",
            version: "1.3.5",
            kind: .app,
            sourceId: "manual",
            sourceDisplayName: "手动安装",
            status: .unmanaged,
            bundleId: nil,
            path: "/Applications/IINA.app"
        )
        let managedCliCask = InventoryItem(
            id: "brew-cask:claude-code",
            name: "claude-code",
            version: "2.1.0",
            kind: .cli,
            sourceId: "brew-cask",
            sourceDisplayName: "Homebrew Cask",
            status: .managed
        )

        let inventory = [managedCask, managedFormula, manualByBundle, manualByStem, managedCliCask]

        XCTAssertEqual(RecommendedCatalog.matchStatus(for: claude, in: inventory), .managed(managedCask))
        XCTAssertEqual(RecommendedCatalog.matchStatus(for: ollamaFormula, in: inventory), .managed(managedFormula))
        XCTAssertEqual(RecommendedCatalog.matchStatus(for: raycast, in: inventory), .manual(manualByBundle))
        XCTAssertEqual(RecommendedCatalog.matchStatus(for: iina, in: inventory), .manual(manualByStem))
        XCTAssertEqual(RecommendedCatalog.matchStatus(for: claudeCode, in: inventory), .managed(managedCliCask))
        XCTAssertEqual(RecommendedCatalog.matchStatus(for: ghostty, in: inventory), .notInstalled)
    }

    func testMatchStatusRecognizesNpmAndLocalCliAliases() {
        let codex = RecommendedCatalog.all.first { $0.token == "codex" }!
        let gemini = RecommendedCatalog.all.first { $0.token == "gemini-cli" }!
        let claudeCode = RecommendedCatalog.all.first { $0.token == "claude-code" }!
        let opencode = RecommendedCatalog.all.first { $0.token == "opencode" }!

        let npmCodex = InventoryItem(
            id: "npm:@openai/codex",
            name: "@openai/codex",
            version: "0.180.0",
            kind: .cli,
            sourceId: "npm",
            sourceDisplayName: "npm",
            status: .managed
        )
        let npmGemini = InventoryItem(
            id: "npm:@google/gemini-cli",
            name: "@google/gemini-cli",
            version: "0.74.1",
            kind: .cli,
            sourceId: "npm",
            sourceDisplayName: "npm",
            status: .managed
        )
        let localClaude = InventoryItem(
            id: "local-cli:claude",
            name: "claude",
            version: "2.1.358",
            kind: .cli,
            sourceId: "local-cli",
            sourceDisplayName: "本地 CLI",
            status: .unmanaged,
            path: "/Users/test/.local/bin/claude"
        )
        let localOpenCode = InventoryItem(
            id: "local-cli:opencode",
            name: "opencode",
            version: "2.6.7",
            kind: .cli,
            sourceId: "local-cli",
            sourceDisplayName: "本地 CLI",
            status: .unmanaged,
            path: "/Users/test/.local/bin/opencode"
        )

        let inventory = [npmCodex, npmGemini, localClaude, localOpenCode]
        XCTAssertEqual(RecommendedCatalog.matchStatus(for: codex, in: inventory), .managed(npmCodex))
        XCTAssertEqual(RecommendedCatalog.matchStatus(for: gemini, in: inventory), .managed(npmGemini))
        XCTAssertEqual(RecommendedCatalog.matchStatus(for: claudeCode, in: inventory), .manual(localClaude))
        XCTAssertEqual(RecommendedCatalog.matchStatus(for: opencode, in: inventory), .manual(localOpenCode))
    }

    @MainActor
    func testInstallerRejectsInvalidTokenAndPassesExactArguments() async {
        final class Recorder: @unchecked Sendable {
            private let lock = NSLock()
            private var _calls: [(String, [String])] = []
            func record(_ exe: String, _ args: [String]) {
                lock.lock()
                defer { lock.unlock() }
                _calls.append((exe, args))
            }
            var calls: [(String, [String])] {
                lock.lock()
                defer { lock.unlock() }
                return _calls
            }
        }

        let service = RecommendedInstallService.shared
        let inventory = InventoryService()

        let invalidItem = RecommendedItem(
            token: "bad;rm -rf /",
            name: "Invalid",
            kind: .cask,
            category: .aiApps,
            summary: "invalid",
            homepage: "https://example.com"
        )
        let invalidRecorder = Recorder()
        await service.install(
            invalidItem,
            inventoryService: inventory,
            brewPath: "/opt/homebrew/bin/brew",
            runner: { exe, args, _ in
                invalidRecorder.record(exe, args)
                return ShellRunner.ShellResult(exitCode: 0, stdout: "", stderr: "")
            }
        )
        XCTAssertTrue(invalidRecorder.calls.isEmpty)
        if case .failed = service.status(for: invalidItem) {
            // expected
        } else {
            XCTFail("非法 token 必须拒绝执行")
        }

        let caskItem = RecommendedItem(
            token: "test-cask-\(UUID().uuidString.prefix(6).lowercased())",
            name: "Test Cask",
            kind: .cask,
            category: .aiApps,
            summary: "test",
            homepage: "https://example.com"
        )
        let caskRecorder = Recorder()
        await service.install(
            caskItem,
            inventoryService: inventory,
            brewPath: "/opt/homebrew/bin/brew",
            runner: { exe, args, _ in
                caskRecorder.record(exe, args)
                return ShellRunner.ShellResult(exitCode: 0, stdout: "", stderr: "")
            }
        )
        XCTAssertEqual(caskRecorder.calls.first?.0, "/opt/homebrew/bin/brew")
        XCTAssertEqual(caskRecorder.calls.first?.1, ["install", "--cask", caskItem.token])
        if case .installed = service.status(for: caskItem) {
            // expected
        } else {
            XCTFail("cask 安装成功应更新状态为 .installed")
        }

        let formulaItem = RecommendedItem(
            token: "test-cli-\(UUID().uuidString.prefix(6).lowercased())",
            name: "Test CLI",
            kind: .formula,
            category: .aiCLI,
            summary: "test",
            homepage: "https://example.com"
        )
        let formulaRecorder = Recorder()
        await service.install(
            formulaItem,
            inventoryService: inventory,
            brewPath: "/opt/homebrew/bin/brew",
            runner: { exe, args, _ in
                formulaRecorder.record(exe, args)
                return ShellRunner.ShellResult(exitCode: 0, stdout: "", stderr: "")
            }
        )
        XCTAssertEqual(formulaRecorder.calls.first?.0, "/opt/homebrew/bin/brew")
        XCTAssertEqual(formulaRecorder.calls.first?.1, ["install", formulaItem.token])
        if case .installed = service.status(for: formulaItem) {
            // expected
        } else {
            XCTFail("formula 安装成功应更新状态为 .installed")
        }
    }
}
