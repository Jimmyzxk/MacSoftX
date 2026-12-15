import XCTest
@testable import upmac

final class ProviderCommandTests: XCTestCase {
    private func executable(_ script: String) throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try ("#!/bin/sh\n" + script).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url.path
    }

    func testMasSevenNoAccountCommand() async throws {
        let path = try executable("""
        [ "$1" = outdated ] || exit 64
        echo '123 App (1) (2)'
        """)
        let items = try await MasProvider { path }.fetchOutdated()
        XCTAssertEqual(items.first?.requiresLogin, false)
    }

    func testMasCommandAndLoginErrorsAreDistinct() async throws {
        for (script, error) in [("exit 64", ProviderError.unsupportedCommand("mas outdated")),
                                ("echo 'not signed in' >&2; exit 1", .loginRequired),
                                ("echo offline >&2; exit 1", .commandFailed("\noffline\n"))] {
            let path = try executable(script)
            do { _ = try await MasProvider { path }.fetchOutdated(); XCTFail() }
            catch let actual as ProviderError { XCTAssertEqual(actual, error) }
        }
        let path = try executable("echo '123 App (1) (2)'; echo 'not logged in' >&2; exit 1")
        let items = try await MasProvider { path }.fetchOutdated()
        XCTAssertEqual(items.first?.requiresLogin, true)
    }

    func testNpmErrorObjectDoesNotBecomePackage() async throws {
        let path = try executable(#"echo '{"error":{"code":"EAI_AGAIN","summary":"offline"}}'; exit 1"#)
        let report = await ScanMode.execute(providers: [NpmProvider { path }])
        XCTAssertEqual(report.totalCount, 0)
        XCTAssertNotNil(report.providers.first?.error)
        XCTAssertThrowsError(try NpmOutdatedParser.parse(#"{"pkg":{}}"#))
        XCTAssertEqual(try NpmOutdatedParser.parse(#"{"error":{"current":"1","latest":"2"}}"#).count, 1)
    }

    func testUvFallbackNeedsExplicitUnsupportedArgument() async throws {
        let supported = try executable("""
        if [ "$3" = --outdated ]; then echo 'unexpected argument --outdated' >&2; exit 2; fi
        echo 'existing v1.0'
        echo 'newer v1.0 (latest: v2.0)'
        """)
        let items = try await UvProvider { supported }.fetchOutdated()
        XCTAssertEqual(items.map(\.name), ["newer"])
        let failed = try executable("""
        if [ "$3" = --outdated ]; then echo offline >&2; exit 1; fi
        echo 'bad v1 (latest: v2)'
        """)
        do { _ = try await UvProvider { failed }.fetchOutdated(); XCTFail() }
        catch let error as ProviderError { XCTAssertTrue(error.debugDescription.contains("offline")) }
    }
}
