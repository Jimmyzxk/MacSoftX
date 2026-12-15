import XCTest
@testable import upmac

private actor FlowProvider: UpdateProvider {
    let id: String
    let displayName = "Fixture"
    var listed: [UpdateItem]
    var calls: [String] = []
    let delay: Bool
    let fails: Bool
    init(_ items: [UpdateItem], id: String = "brew", delay: Bool = false, fails: Bool = false) {
        self.id = id
        self.listed = items
        self.delay = delay
        self.fails = fails
    }
    func set(_ items: [UpdateItem]) { listed = items }
    func isAvailable() async -> Bool { true }
    func fetchOutdated() async throws -> [UpdateItem] {
        if delay { try await Task.sleep(for: .milliseconds(130)) }
        if fails { throw ProviderError.timedOut }
        return listed
    }
    func update(_ item: UpdateItem) async throws -> UpdateResult {
        calls.append(item.name + (item.latestVersion ?? ""))
        try await Task.sleep(for: .milliseconds(60))
        return UpdateResult(ok: true, newVersion: item.latestVersion)
    }
}

private final class CaskResponse: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        Thread.sleep(forTimeInterval: 0.1)
        let status = url.path.contains("missing") ? 404 : (url.path.contains("broken") || url.path.contains("valid") ? 200 : 503)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let body = url.path.contains("valid") ? #"{"version":"2","artifacts":[{"app":["Valid.app"]}]}"# : "not json"
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor final class UpdateFlowTests: XCTestCase {
    private func package(_ name: String, _ version: Int = 2) -> UpdateItem {
        UpdateItem(providerId: "brew", name: name, currentVersion: String(version - 1), latestVersion: String(version), kind: .formula)
    }

    func testNextVersionCanUpgradeAgain() async {
        let item = package("A")
        let provider = FlowProvider([item])
        let state = AppState(providers: [provider])
        await state.reloadAll()
        await state.updateAll()
        XCTAssertEqual(state.remainingCount, 0)
        await provider.set([package("A", 3)])
        await state.reloadAll()
        XCTAssertEqual(state.remainingCount, 1)
        XCTAssertNil(state.updateStatuses[item.id])
        await state.updateAll()
        let calls = await provider.calls
        XCTAssertEqual(calls, ["A2", "A3"])
        XCTAssertTrue(state.updateStartedAt.isEmpty)
    }

    func testBatchReservesAndRechecksVersion() async {
        let a = package("A"), b = package("B")
        let provider = FlowProvider([a, b])
        let state = AppState(providers: [provider])
        await state.reloadAll()
        let batch = Task { await state.updateAll() }
        while !state.isUpdatingAll { await Task.yield() }
        let duplicate = await state.update(b)
        XCTAssertFalse(duplicate.ok)
        _ = await batch.value
        let calls = await provider.calls
        XCTAssertEqual(calls, ["A2", "B2"])
        state.items = [package("A", 3), package("B", 3)]
        let next = Task { await state.updateAll() }
        while !state.isUpdatingAll { await Task.yield() }
        state.items = [package("A", 4), package("B", 4)]
        XCTAssertEqual(state.updateStatuses[a.id], .updating)
        _ = await next.value
        let final = await provider.calls
        XCTAssertEqual(final, ["A2", "B2", "A3"])
        XCTAssertEqual(state.pendingItems.count, 2)
    }

    func testSkipDuringProgressiveScan() async {
        let item = package("fast")
        let state = AppState(providers: [FlowProvider([item]), FlowProvider([], id: "slow", delay: true)])
        let scan = Task { await state.reloadAll() }
        while state.items.isEmpty { await Task.yield() }
        XCTAssertTrue(state.isLoading)
        state.skipOnce(item: item)
        await scan.value
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertTrue(state.notificationIDs.isEmpty)
        await state.reloadAll()
        XCTAssertEqual(state.items, [item])
    }

    func testIdentityAndPersistedInventoryIgnore() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("state").path
        let apps = ["one", "two"].map { UpdateItem(providerId: "apps", name: "Repeated", currentVersion: "1", latestVersion: "2", kind: .app, externalId: "/\($0).app", bundleId: "com.\($0)") }
        let provider = FlowProvider(apps, id: "apps")
        let state = AppState(providers: [provider], statePath: path)
        let inventory = InventoryItem(id: "app:/one.app", name: "Renamed", version: "1", kind: .app, sourceId: "standalone", sourceDisplayName: "App", status: .unmanaged, bundleId: "com.one", path: "/one.app")
        state.ignore(inventoryItem: inventory, scope: .forever)
        let restored = AppState(providers: [provider], statePath: path)
        await restored.reloadAll()
        XCTAssertEqual(restored.items, [apps[1]])
        XCTAssertEqual(restored.notificationIDs, [apps[1].id])
        XCTAssertTrue(restored.ignoreRules.first?.matches(inventoryItem: inventory) == true)
        try StateStore.update(at: path) {
            $0["ignoreRules"] = [["providerId": "standalone", "name": "Repeated", "scope": "forever", "createdAt": "2025-01-01T00:00:00Z"]]
        }.get()
        let legacy = AppState(providers: [provider], statePath: path)
        await legacy.reloadAll()
        XCTAssertTrue(legacy.notificationIDs.isEmpty)
        XCTAssertEqual(legacy.ignoreRules.first?.providerId, "apps")
        let mas = MasOutdatedParser.parse("123 Repeated (1) (2)\n456 Repeated (1) (2)")
        let brew = try BrewOutdatedParser.parse(#"{"formulae":[{"name":"Repeated"}],"casks":[{"name":"Repeated"}]}"#)
        XCTAssertEqual(Set((mas + brew + apps).map(\.id)).count, 6)
        XCTAssertFalse(IgnoreRule(item: brew[0], scope: .forever, until: nil).matches(item: brew[1]))
    }

    func testDismissDoesNotMakeFailureComplete() async {
        let state = AppState(providers: [FlowProvider([], fails: true)])
        XCTAssertEqual(state.scanState, .notScanned)
        XCTAssertFalse(state.canShowLatest)
        await state.reloadAll()
        XCTAssertEqual(state.scanState, .failed)
        state.errorBannerDismissed = true
        XCTAssertFalse(state.lastErrors.isEmpty)
        XCTAssertFalse(state.canShowLatest)
        await state.reloadAll()
        XCTAssertFalse(state.errorBannerDismissed)
    }

    func testCachePersistsSeparatelyAndPrunesExpiredEntries() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("state.json").path
        let cache = dir.appendingPathComponent("cask-cache.json").path
        try StateStore.update(at: path) { $0["setting"] = "original" }.get()
        try StateStore.update(at: cache) { $0["caskCache"] = ["expired": ["checkedAt": 1]] }.get()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CaskResponse.self]
        let checker = CaskVersionChecker(session: URLSession(configuration: config), statePath: path)
        let app = ScannedApp(name: "Valid", bundleId: nil, version: "1", path: "/Applications/Valid.app", isAppStoreReceiptPresent: false)
        let match = try await checker.fetch(for: app)
        XCTAssertEqual(match?.latestVersion, "2")
        let entries = try XCTUnwrap(StateStore.read(at: cache)["caskCache"] as? [String: Any])
        XCTAssertEqual(Array(entries.keys), [app.path])
        for file in [path, path + ".bak"] {
            let data = try Data(contentsOf: URL(fileURLWithPath: file))
            XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: data), ["setting": "original"])
        }
    }

    func testSlowCaskAndFailedChecks() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CaskResponse.self]
        let checker = CaskVersionChecker(session: URLSession(configuration: config))
        func app(_ name: String) -> ScannedApp {
            ScannedApp(name: name, bundleId: nil, version: "1", path: "/Applications/\(UUID().uuidString).app", isAppStoreReceiptPresent: false)
        }
        let state = AppState(providers: [AppUpdateProvider(apps: [app("missing")], checker: checker)])
        let scan = Task { await state.reloadAll() }
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(state.isLoading)
        XCTAssertFalse(state.canShowLatest)
        await scan.value
        XCTAssertTrue(state.canShowLatest)
        let failed = AppState(providers: [AppUpdateProvider(apps: [app("broken"), app("offline")], checker: checker)])
        await failed.reloadAll()
        XCTAssertTrue(failed.lastErrors["cask"]?.contains("抓取失败") == true)
        XCTAssertTrue(failed.lastErrors["cask"]?.contains("解析失败") == true)
        XCTAssertFalse(failed.canShowLatest)
    }

    func testAppcastRetainsSuccessAlongsideFailures() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let apps = ["valid", "broken", "missing"].map { name in
            ScannedApp(name: name, bundleId: nil, version: "1", path: "/\(name).app", isAppStoreReceiptPresent: false, feedURL: dir.appendingPathComponent(name).absoluteString)
        }
        try Data("<rss><channel><item><version>2</version></item></channel></rss>".utf8).write(to: dir.appendingPathComponent("valid"))
        try Data("<bad".utf8).write(to: dir.appendingPathComponent("broken"))
        let state = AppState(providers: [AppUpdateProvider(apps: apps)])
        await state.reloadAll()
        XCTAssertEqual(state.items.map(\.name), ["valid"])
        XCTAssertEqual(state.scanState, .partial)
        XCTAssertTrue(state.lastErrors["apps"]?.contains("抓取失败") == true)
        XCTAssertTrue(state.lastErrors["apps"]?.contains("解析失败") == true)
    }

    func testProgressAndDiagnostic() async throws {
        for id in ["npm", "uv", "gem", "mas"] {
            let item = UpdateItem(providerId: id, name: "X", currentVersion: "1", kind: .cli)
            XCTAssertFalse(item.progressMessage.contains("Homebrew"))
            XCTAssertTrue(item.progressMessage.contains(EcosystemTheme.displayName(for: id)))
        }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        try Data("#!/bin/sh\necho 'technical failure' >&2\nexit 1".utf8).write(to: path)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path.path)
        let state = AppState(providers: [BrewProvider { path.path }])
        let item = package("X")
        let result = await state.update(item)
        XCTAssertFalse(result.ok)
        XCTAssertFalse(result.message?.contains("technical") == true)
        XCTAssertEqual(result.debugDescription, "technical failure")
        XCTAssertEqual(state.updateStatuses[item.id], .failure(message: result.message ?? ""))
    }
}
