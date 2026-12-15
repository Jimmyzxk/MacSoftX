import XCTest
@testable import upmac

final class CleanupFlowTests: XCTestCase {
    @MainActor func testCaskMatchRoutesTokenAndDisablesUnsupported() async throws {
        let parsed = try BrewListParser.parseDetailed(#"{"formulae":[],"casks":[{"token":"docker-desktop","name":["Docker Desktop"],"versions":["4.0"]}]}"#)
        let app = ScannedApp(name: "Docker", bundleId: "com.docker.docker", version: "4.0", path: "/Applications/Docker.app", isAppStoreReceiptPresent: false)
        let items = InventoryService.matchApps([app], brewCasks: parsed.casks, masEntries: [])
        XCTAssertEqual(items.count, 1)
        let matched = try XCTUnwrap(items.first)
        XCTAssertEqual(matched.path, app.path)
        XCTAssertEqual(UninstallService.shared.generatePlan(for: matched).method,
                       .packageManager(executable: "brew", arguments: ["uninstall", "--cask", "docker-desktop"], provider: "Homebrew Cask"))
        for id in ["pipx", "cargo", "mas"] {
            let item = InventoryItem(id: id, name: "X", version: "1", kind: .cli, sourceId: id, sourceDisplayName: id, status: .managed)
            XCTAssertNotNil(UninstallService.shared.resolveUninstallMethod(for: item).unavailableReason)
        }
    }

    @MainActor func testCleanupWaitsForInventoryAndRechecks() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = dir.appendingPathComponent("Library/Caches/com.example.rainbow")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data([1]).write(to: cache.appendingPathComponent("test"))
        let scanner = LeftoverScanner(homeDirectory: dir, systemLibraryDirectory: dir, applicationsDirectories: [])
        let stale = await scanner.scanLeftovers(installedItems: [])
        XCTAssertTrue(stale.contains { $0.isSelected })
        let app = InventoryItem(id: "test", name: "Rainbow", version: "1", kind: .app, sourceId: "standalone", sourceDisplayName: "App", status: .unmanaged, bundleId: "com.example.rainbow")
        let service = InventoryService {
            try? await Task.sleep(nanoseconds: 50_000_000)
            return InventoryReport(totalCount: 1, appCount: 1, cliCount: 0, orphanCount: 1, sourceStats: [:], items: [app])
        }
        let first = Task { await service.refresh() }
        while service.loadState == .notLoaded { await Task.yield() }
        let candidates = await service.leftovers(scanner: scanner)
        XCTAssertEqual(service.loadState, .complete)
        XCTAssertTrue(candidates.isEmpty)
        await first.value
        let verified = await service.recheck(stale, scanner: scanner)
        XCTAssertNil(verified)
        let partial = InventoryService {
            InventoryReport(totalCount: 1, appCount: 1, cliCount: 0, orphanCount: 1, sourceStats: [:], items: [app], errors: ["npm": "failed"])
        }
        let blocked = await partial.leftovers(scanner: scanner)
        XCTAssertTrue(blocked.isEmpty)
        XCTAssertEqual(partial.loadState, .partial)
        XCTAssertTrue(FileManager.default.fileExists(atPath: cache.path))
    }

    func testResultStates() {
        for (moved, failed, expected) in [(1, 0, CleanupOutcome.success), (1, 1, .partial), (0, 2, .failure)] {
            let result = LeftoverCleanupResult(trashedCount: moved, failedCount: failed, totalFreedBytes: Int64(moved * 12), trashedPaths: moved > 0 ? ["a"] : [])
            XCTAssertEqual(result.outcome, expected)
            XCTAssertEqual(result.summary.contains("失败"), failed > 0)
            XCTAssertEqual(result.summary.contains(result.formattedFreedSize), moved > 0)
        }
    }
}
