import XCTest
@testable import upmac

final class CaskTakeoverTests: XCTestCase {

    func testInstallModeArgumentsAndLabels() {
        XCTAssertEqual(CaskInstallMode.adopt.arguments(token: "google-chrome"), ["install", "--cask", "--adopt", "google-chrome"])
        XCTAssertEqual(CaskInstallMode.force.arguments(token: "google-chrome"), ["install", "--cask", "--force", "google-chrome"])
        XCTAssertEqual(CaskInstallMode.adopt.commandDescription(token: "notion"), "brew install --cask --adopt notion")
        XCTAssertEqual(CaskInstallMode.force.commandDescription(token: "notion"), "brew install --cask --force notion")
    }

    func testTokenValidationRejectsFlagsAndInjection() {
        XCTAssertTrue(CaskInstaller.isValidToken("google-chrome"))
        XCTAssertTrue(CaskInstaller.isValidToken("visual-studio-code"))
        XCTAssertTrue(CaskInstaller.isValidToken("iterm2"))
        XCTAssertTrue(CaskInstaller.isValidToken("foo.bar_baz"))

        XCTAssertFalse(CaskInstaller.isValidToken(""))
        XCTAssertFalse(CaskInstaller.isValidToken("--force"))
        XCTAssertFalse(CaskInstaller.isValidToken("-v"))
        XCTAssertFalse(CaskInstaller.isValidToken("foo;rm"))
        XCTAssertFalse(CaskInstaller.isValidToken("foo bar"))
        XCTAssertFalse(CaskInstaller.isValidToken("Google-Chrome"))
        XCTAssertFalse(CaskInstaller.isValidToken("../escape"))
    }

    func testRecommendedModeSelection() {
        XCTAssertEqual(CaskInstaller.recommendedMode(localVersion: "1.2.0", caskVersion: "1.2.0"), .adopt)
        XCTAssertEqual(CaskInstaller.recommendedMode(localVersion: "1.2.0", caskVersion: "1.3.0"), .force)
        XCTAssertEqual(CaskInstaller.recommendedMode(localVersion: "2.0.0", caskVersion: "1.9.0"), .adopt)
        XCTAssertEqual(CaskInstaller.recommendedMode(localVersion: "?", caskVersion: "1.2.0"), .force)
        XCTAssertEqual(CaskInstaller.recommendedMode(localVersion: "—", caskVersion: "1.2.0"), .force)
        XCTAssertEqual(CaskInstaller.recommendedMode(localVersion: "", caskVersion: "1.2.0"), .force)
    }

    func testInstallPassesAdoptAndForceFlags() async throws {
        final class Recorder: @unchecked Sendable {
            var capturedArgs: [String] = []
        }
        let adoptRecorder = Recorder()
        let adoptResult = try await CaskInstaller.install(
            token: "notion",
            appPath: "/Applications/Notion.app",
            mode: .adopt,
            brewPath: "/opt/homebrew/bin/brew"
        ) { _, args, _ in
            adoptRecorder.capturedArgs = args
            return ShellRunner.ShellResult(exitCode: 0, stdout: "", stderr: "")
        }
        XCTAssertEqual(adoptRecorder.capturedArgs, ["install", "--cask", "--adopt", "notion"])
        XCTAssertTrue(adoptResult.ok)
        XCTAssertTrue(adoptResult.message?.contains("原地接管") == true)

        let forceRecorder = Recorder()
        let forceResult = try await CaskInstaller.install(
            token: "notion",
            appPath: "/Applications/Notion.app",
            mode: .force,
            brewPath: "/opt/homebrew/bin/brew"
        ) { _, args, _ in
            forceRecorder.capturedArgs = args
            return ShellRunner.ShellResult(exitCode: 0, stdout: "", stderr: "")
        }
        XCTAssertEqual(forceRecorder.capturedArgs, ["install", "--cask", "--force", "notion"])
        XCTAssertTrue(forceResult.ok)
        XCTAssertTrue(forceResult.message?.contains("接管") == true)
    }

    func testInstallRejectsInvalidTokenBeforeRunning() async throws {
        final class Flag: @unchecked Sendable { var called = false }
        let flag = Flag()
        let res = try await CaskInstaller.install(
            token: "--evil",
            appPath: nil,
            mode: .adopt,
            brewPath: "/opt/homebrew/bin/brew"
        ) { _, _, _ in
            flag.called = true
            return ShellRunner.ShellResult(exitCode: 0, stdout: "", stderr: "")
        }
        XCTAssertFalse(flag.called)
        XCTAssertFalse(res.ok)
    }

    func testAdoptFailureMappingSuggestsForce() {
        let mismatch = CaskInstaller.mapFailure(
            token: "notion",
            mode: .adopt,
            exitCode: 1,
            errorText: "Error: It seems the existing app at /Applications/Notion.app differs from the cask."
        )
        XCTAssertFalse(mismatch.ok)
        XCTAssertTrue(mismatch.message?.contains("--force") == true)

        let alreadyApp = CaskInstaller.mapFailure(
            token: "notion",
            mode: .adopt,
            exitCode: 1,
            errorText: "Error: It seems there is already an App at '/Applications/Notion.app'."
        )
        XCTAssertFalse(alreadyApp.ok)
        XCTAssertTrue(alreadyApp.message?.contains("--force") == true)

        let alreadyManaged = CaskInstaller.mapFailure(
            token: "notion",
            mode: .adopt,
            exitCode: 1,
            errorText: "Warning: Cask 'notion' is already installed."
        )
        XCTAssertTrue(alreadyManaged.ok)
        XCTAssertTrue(alreadyManaged.message?.contains("已被 Homebrew 管理") == true)
    }

    func testExpandedCandidateTokensAndBundleSafety() {
        let openCodeTokens = CaskToken.expandedCandidateTokens(for: "OpenCode")
        XCTAssertEqual(openCodeTokens, ["opencode", "opencode-desktop", "opencode-app"])

        let tailscaleTokens = CaskToken.expandedCandidateTokens(for: "Tailscale")
        XCTAssertEqual(tailscaleTokens, ["tailscale", "tailscale-desktop", "tailscale-app"])

        // 1. 强一致性校验：Telegram Desktop (com.tdesktop.Telegram) 绝不能误配 telegram (ru.keepcoder.Telegram)
        let telegramMacOSJSON = """
        {
          "token": "telegram",
          "version": "13.5.0,283726",
          "artifacts": [
            {"uninstall": [{"quit": "ru.keepcoder.Telegram"}]},
            {"app": ["Telegram.app"]}
          ]
        }
        """
        XCTAssertNil(
            CaskJSONParser.parse(
                data: Data(telegramMacOSJSON.utf8),
                localAppName: "Telegram",
                token: "telegram",
                localBundleId: "com.tdesktop.Telegram"
            )
        )
        XCTAssertNotNil(
            CaskJSONParser.parse(
                data: Data(telegramMacOSJSON.utf8),
                localAppName: "Telegram",
                token: "telegram",
                localBundleId: "ru.keepcoder.Telegram"
            )
        )

        // 2. app 数组内含 {"target": ...} 字典元素时正常匹配不崩溃
        let telegramDesktopJSON = """
        {
          "token": "telegram-desktop",
          "version": "7.5.3",
          "artifacts": [
            {"app": ["Telegram.app", {"target": "Telegram Desktop.app"}]}
          ]
        }
        """
        let tdMatch = CaskJSONParser.parse(
            data: Data(telegramDesktopJSON.utf8),
            localAppName: "Telegram",
            token: "telegram-desktop",
            localBundleId: "com.tdesktop.Telegram"
        )
        XCTAssertEqual(tdMatch?.token, "telegram-desktop")
        XCTAssertEqual(tdMatch?.isPkgInstaller, false)

        // 3. .pkg 安装包 Cask 仅在 uninstall.quit 与 localBundleId 精确一致时命中
        let tailscalePkgJSON = """
        {
          "token": "tailscale-app",
          "version": "1.106.7",
          "artifacts": [
            {"uninstall": [{"quit": "io.tailscale.ipn.macsys"}]},
            {"pkg": ["Tailscale-1.106.7-macos.pkg"]}
          ]
        }
        """
        let pkgHit = CaskJSONParser.parse(
            data: Data(tailscalePkgJSON.utf8),
            localAppName: "Tailscale",
            token: "tailscale-app",
            localBundleId: "io.tailscale.ipn.macsys"
        )
        XCTAssertEqual(pkgHit?.token, "tailscale-app")
        XCTAssertEqual(pkgHit?.isPkgInstaller, true)
        XCTAssertNil(
            CaskJSONParser.parse(
                data: Data(tailscalePkgJSON.utf8),
                localAppName: "Tailscale",
                token: "tailscale-app",
                localBundleId: "com.other.app"
            )
        )
    }

    func testMapFailureReportsRealErrorsInsteadOfNetworkFallback() {
        let generic = CaskInstaller.mapFailure(
            token: "trae-cn",
            mode: .force,
            exitCode: 1,
            errorText: "\u{001B}[31mError:\u{001B}[0m trae-cn: It seems the app bundle is malformed."
        )
        XCTAssertFalse(generic.ok)
        XCTAssertTrue(generic.message?.contains("app bundle is malformed") == true)
        XCTAssertFalse(generic.message?.contains("网络") == true)

        let untrusted = CaskInstaller.mapFailure(
            token: "macsoftx",
            mode: .force,
            exitCode: 1,
            errorText: "Error: Refusing to load cask from untrusted tap jimmyzxk/tap."
        )
        XCTAssertTrue(untrusted.message?.contains("brew trust") == true)

        let sudoErr = CaskInstaller.mapFailure(
            token: "tailscale-app",
            mode: .force,
            exitCode: 1,
            errorText: "sudo: a password is required"
        )
        XCTAssertTrue(sudoErr.message?.contains("管理员密码") == true)

        let netErr = CaskInstaller.mapFailure(
            token: "obsidian",
            mode: .force,
            exitCode: 1,
            errorText: "curl: (28) Operation timed out"
        )
        XCTAssertTrue(netErr.message?.contains("网络问题") == true)
    }
}
