import XCTest
import AppKit
import CryptoKit
@testable import upmac

final class SelfUpdateTests: XCTestCase {

    func testVersionNormalizationAndComparison() {
        XCTAssertEqual(SelfUpdateParser.normalizeVersion("v1.0.5"), "1.0.5")
        XCTAssertEqual(SelfUpdateParser.normalizeVersion(" V1.2.3 "), "1.2.3")
        XCTAssertEqual(SelfUpdateParser.normalizeVersion("1.0.4"), "1.0.4")

        XCTAssertTrue(SelfUpdateParser.isNewer(remote: "v1.0.5", current: "1.0.4"))
        XCTAssertFalse(SelfUpdateParser.isNewer(remote: "v1.0.4", current: "1.0.4"))
        XCTAssertFalse(SelfUpdateParser.isNewer(remote: "v1.0.3", current: "1.0.4"))
        XCTAssertFalse(SelfUpdateParser.isNewer(remote: "v1.0.5", current: "0.0.0"))
    }

    func testURLAllowlist() {
        XCTAssertTrue(SelfUpdateParser.isAllowedDownloadURL(URL(string: "https://github.com/Jimmyzxk/MacSoftX/releases/download/v1.0.5/MacsoftX-1.0.5.dmg")!))
        XCTAssertTrue(SelfUpdateParser.isAllowedDownloadURL(URL(string: "https://objects.githubusercontent.com/some/path")!))
        XCTAssertFalse(SelfUpdateParser.isAllowedDownloadURL(URL(string: "http://github.com/Jimmyzxk/MacSoftX/releases/download/v1.0.5/MacsoftX-1.0.5.dmg")!))
        XCTAssertFalse(SelfUpdateParser.isAllowedDownloadURL(URL(string: "https://github.com.evil.com/file.dmg")!))
        XCTAssertFalse(SelfUpdateParser.isAllowedDownloadURL(URL(string: "https://evil.example/file.dmg")!))

        XCTAssertTrue(SelfUpdateParser.isAllowedHTMLURL(URL(string: "https://github.com/Jimmyzxk/MacSoftX/releases/tag/v1.0.5")!))
        XCTAssertFalse(SelfUpdateParser.isAllowedHTMLURL(URL(string: "https://objects.githubusercontent.com/x")!))
    }

    func testExtractSHA256FromDigestAndBody() {
        let hex = "d6b3be015843abeab1c97e2928274aa60bbfe4894e4791f17a7573c44034a6e7"
        XCTAssertEqual(SelfUpdateParser.extractSHA256(digest: "sha256:\(hex.uppercased())", body: nil), hex)
        XCTAssertEqual(SelfUpdateParser.extractSHA256(digest: nil, body: "SHA256：`\(hex)`"), hex)
        XCTAssertEqual(SelfUpdateParser.extractSHA256(digest: nil, body: "SHA256: \(hex)"), hex)
        XCTAssertNil(SelfUpdateParser.extractSHA256(digest: "sha256:short", body: "no hash here"))
    }

    func testParseLatestReleasePayload() throws {
        let hex = "d6b3be015843abeab1c97e2928274aa60bbfe4894e4791f17a7573c44034a6e7"
        let json = """
        {
          "tag_name": "v1.0.5",
          "html_url": "https://github.com/Jimmyzxk/MacSoftX/releases/tag/v1.0.5",
          "body": "## 校验\\nSHA256：`\(hex)`",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "MacsoftX-1.0.5.dmg",
              "size": 3052964,
              "digest": "sha256:\(hex)",
              "browser_download_url": "https://github.com/Jimmyzxk/MacSoftX/releases/download/v1.0.5/MacsoftX-1.0.5.dmg"
            }
          ]
        }
        """
        let info = try SelfUpdateParser.parseLatestRelease(data: Data(json.utf8))
        XCTAssertEqual(info.version, "1.0.5")
        XCTAssertEqual(info.tagName, "v1.0.5")
        XCTAssertEqual(info.dmgName, "MacsoftX-1.0.5.dmg")
        XCTAssertEqual(info.expectedSize, 3052964)
        XCTAssertEqual(info.sha256, hex)

        let draftJSON = """
        {"tag_name":"v1.0.6","html_url":"https://github.com/Jimmyzxk/MacSoftX/releases/tag/v1.0.6","draft":true,"prerelease":false,"assets":[]}
        """
        XCTAssertThrowsError(try SelfUpdateParser.parseLatestRelease(data: Data(draftJSON.utf8)))

        let untrustedAssetJSON = """
        {
          "tag_name": "v1.0.6",
          "html_url": "https://github.com/Jimmyzxk/MacSoftX/releases/tag/v1.0.6",
          "draft": false,
          "prerelease": false,
          "assets": [
            {"name": "MacsoftX-1.0.6.dmg", "size": 100, "browser_download_url": "https://evil.example/MacsoftX-1.0.6.dmg"}
          ]
        }
        """
        XCTAssertThrowsError(try SelfUpdateParser.parseLatestRelease(data: Data(untrustedAssetJSON.utf8)))
    }

    func testComputeSHA256MatchesCryptoKit() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("upmac-sha-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let payload = Data("Macsoft X self-update integrity check".utf8)
        try payload.write(to: tmp)
        let expected = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(try SelfUpdateParser.computeSHA256(fileURL: tmp), expected)
    }

    @MainActor
    func testInstallEligibility() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("upmac-elig-\(UUID().uuidString)", isDirectory: true)
        let appURL = dir.appendingPathComponent("Macsoft X.app", isDirectory: true)
        let binURL = dir.appendingPathComponent("upmac")
        try fm.createDirectory(at: appURL, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        XCTAssertEqual(SelfUpdateService.installEligibility(bundleURL: appURL, fileManager: fm), .eligible(targetURL: appURL.standardizedFileURL))
        if case .unsupported = SelfUpdateService.installEligibility(bundleURL: binURL, fileManager: fm) {
            // expected
        } else {
            XCTFail("非 .app 二进制应返回 .unsupported")
        }
    }

    @MainActor
    func testQuitDelegateImmediateTerminationForSelfUpdate() {
        let delegate = QuitDelegate()
        let prev = QuitDelegate.skipTerminationCleanup
        defer { QuitDelegate.skipTerminationCleanup = prev }

        QuitDelegate.skipTerminationCleanup = true
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateNow)
    }

    @MainActor
    func testDetectInstallChannel() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("upmac-channel-\(UUID().uuidString)", isDirectory: true)
        let managedDir = root.appendingPathComponent("managed/macsoftx", isDirectory: true)
        let versionDir = managedDir.appendingPathComponent("1.0.8", isDirectory: true)
        let orphanDir = root.appendingPathComponent("orphan/macsoftx", isDirectory: true)
        let metadataDir = orphanDir.appendingPathComponent(".metadata", isDirectory: true)
        try fm.createDirectory(at: versionDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: metadataDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let systemApp = URL(fileURLWithPath: "/Applications/Macsoft X.app")

        XCTAssertEqual(
            SelfUpdateService.detectInstallChannel(
                bundleURL: systemApp,
                brewPath: "/opt/homebrew/bin/brew",
                caskroomCandidates: [managedDir.path],
                fileManager: fm
            ),
            .homebrewCask(caskroomPath: managedDir.path, tapTarget: SelfUpdateService.homebrewTapTarget)
        )

        XCTAssertEqual(
            SelfUpdateService.detectInstallChannel(
                bundleURL: systemApp,
                brewPath: "/opt/homebrew/bin/brew",
                caskroomCandidates: [orphanDir.path],
                fileManager: fm
            ),
            .directDMG
        )

        XCTAssertEqual(
            SelfUpdateService.detectInstallChannel(
                bundleURL: URL(fileURLWithPath: "/Users/test/Downloads/Macsoft X.app"),
                brewPath: "/opt/homebrew/bin/brew",
                caskroomCandidates: [managedDir.path],
                fileManager: fm
            ),
            .directDMG
        )

        XCTAssertEqual(
            SelfUpdateService.detectInstallChannel(
                bundleURL: systemApp,
                brewPath: nil,
                caskroomCandidates: [managedDir.path],
                fileManager: fm
            ),
            .directDMG
        )
    }

    @MainActor
    func testIsSelfUpdateItemDetection() {
        let appURL = URL(fileURLWithPath: "/Applications/Macsoft X.app")

        XCTAssertTrue(SelfUpdateService.isSelfUpdateItem(
            UpdateItem(providerId: "brew", name: "macsoftx", currentVersion: "1.1.0", latestVersion: "1.1.1", kind: .cask),
            currentBundleURL: appURL
        ))
        XCTAssertTrue(SelfUpdateService.isSelfUpdateItem(
            UpdateItem(providerId: "brew", name: "jimmyzxk/tap/macsoftx", currentVersion: "1.1.0", latestVersion: "1.1.1", kind: .cask),
            currentBundleURL: appURL
        ))
        XCTAssertFalse(SelfUpdateService.isSelfUpdateItem(
            UpdateItem(providerId: "brew", name: "macsoftx", currentVersion: "1.1.0", latestVersion: "1.1.1", kind: .formula),
            currentBundleURL: appURL
        ))
        XCTAssertFalse(SelfUpdateService.isSelfUpdateItem(
            UpdateItem(providerId: "brew", name: "google-chrome", currentVersion: "1.0", latestVersion: "1.1", kind: .cask),
            currentBundleURL: appURL
        ))
        XCTAssertTrue(SelfUpdateService.isSelfUpdateItem(
            UpdateItem(providerId: "apps", name: "Macsoft X", currentVersion: "1.1.0", latestVersion: "1.1.1", kind: .app, externalId: "/tmp/other.app", bundleId: SelfUpdateService.bundleIdentifier),
            currentBundleURL: appURL
        ))
        XCTAssertTrue(SelfUpdateService.isSelfUpdateItem(
            UpdateItem(providerId: "apps", name: "Macsoft X", currentVersion: "1.1.0", latestVersion: "1.1.1", kind: .app, externalId: "/Applications/Macsoft X.app"),
            currentBundleURL: appURL
        ))
        XCTAssertFalse(SelfUpdateService.isSelfUpdateItem(
            UpdateItem(providerId: "apps", name: "Obsidian", currentVersion: "1.14.8", latestVersion: "1.15.1", kind: .app, externalId: "/Applications/Obsidian.app", caskToken: "obsidian", bundleId: "md.obsidian"),
            currentBundleURL: appURL
        ))
    }

    @MainActor
    func testSelfUpdateItemRoutesToSelfUpdateHandlerNotBrewProvider() async {
        let selfItem = UpdateItem(providerId: "brew", name: "macsoftx", currentVersion: "1.1.0", latestVersion: "1.1.2", kind: .cask)
        let mockBrew = RecordingBrewProvider(items: [selfItem])
        var selfUpdateCalls: [String] = []
        let tempState = FileManager.default.temporaryDirectory
            .appendingPathComponent("macsoftx-selfupdate-test-\(UUID().uuidString).json").path
        defer { try? FileManager.default.removeItem(atPath: tempState) }

        let state = AppState(
            providers: [mockBrew],
            statePath: tempState,
            selfUpdateHandler: { item in
                selfUpdateCalls.append(item.name)
                return UpdateResult(ok: true, message: "正在退出并更新…", autoUpdated: false)
            }
        )
        state.items = [selfItem]

        let result = await state.update(selfItem)
        XCTAssertTrue(result.ok)
        XCTAssertEqual(result.autoUpdated, false)
        XCTAssertEqual(selfUpdateCalls, ["macsoftx"])
        let recorded = await mockBrew.updatedItems()
        XCTAssertTrue(recorded.isEmpty, "Self-update must never run through BrewProvider/ShellRunner")
        XCTAssertEqual(state.updateStatuses[selfItem.id], .handoff(message: "正在退出并更新…"))
    }

    @MainActor
    func testUpdateAllAndCanDirectUpdateExcludeSelfUpdateItem() async {
        let selfItem = UpdateItem(providerId: "brew", name: "macsoftx", currentVersion: "1.1.0", latestVersion: "1.1.2", kind: .cask)
        let otherItem = UpdateItem(providerId: "brew", name: "ripgrep", currentVersion: "14.1.0", latestVersion: "14.1.1", kind: .formula)
        let mockBrew = RecordingBrewProvider(items: [selfItem, otherItem])
        var selfUpdateCalls: [String] = []
        let tempState = FileManager.default.temporaryDirectory
            .appendingPathComponent("macsoftx-selfupdate-batch-\(UUID().uuidString).json").path
        defer { try? FileManager.default.removeItem(atPath: tempState) }

        XCTAssertFalse(ScanListView.canDirectUpdate(selfItem))
        XCTAssertTrue(ScanListView.canDirectUpdate(otherItem))

        let state = AppState(
            providers: [mockBrew],
            statePath: tempState,
            selfUpdateHandler: { item in
                selfUpdateCalls.append(item.name)
                return UpdateResult(ok: true, message: "正在退出并更新…", autoUpdated: false)
            }
        )
        state.items = [selfItem, otherItem]

        _ = await state.updateAll()
        let recorded = await mockBrew.updatedItems()
        XCTAssertEqual(recorded.map(\.name), ["ripgrep"])
        XCTAssertTrue(selfUpdateCalls.isEmpty, "Batch update must skip Macsoft X self-update")
    }
}

private actor RecordingBrewProvider: UpdateProvider {
    nonisolated let id: String = "brew"
    nonisolated let displayName: String = "Homebrew"
    private let items: [UpdateItem]
    private var updated: [UpdateItem] = []

    init(items: [UpdateItem]) {
        self.items = items
    }

    func isAvailable() async -> Bool { true }
    func fetchOutdated() async throws -> [UpdateItem] { items }
    func update(_ item: UpdateItem) async throws -> UpdateResult {
        updated.append(item)
        return UpdateResult(ok: true, newVersion: item.latestVersion, message: "Updated \(item.name)")
    }
    func updatedItems() -> [UpdateItem] { updated }
}
