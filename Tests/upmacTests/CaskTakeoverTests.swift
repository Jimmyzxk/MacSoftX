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
}
