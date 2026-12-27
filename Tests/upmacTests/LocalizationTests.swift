import XCTest
@testable import upmac

final class LocalizationTests: XCTestCase {
    private static let cjkRegex = try! NSRegularExpression(pattern: "[\\u4e00-\\u9fff]")
    private static let formatSpecRegex = try! NSRegularExpression(pattern: "%(?:lld|ld|d|@|f|\\.\\d+f)")

    private func containsCJK(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return Self.cjkRegex.firstMatch(in: text, range: range) != nil
    }

    private func formatSpecifiers(in text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        return Self.formatSpecRegex.matches(in: text, range: range)
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
            .sorted()
    }

    func testStringsTablesExistParseAndHaveExactKeyAndFormatParity() {
        L10n.resetCache()
        let zhURL = L10n.locateStringsURL(for: "zh-Hans")
        let enURL = L10n.locateStringsURL(for: "en")
        XCTAssertNotNil(zhURL, "zh-Hans Localizable.strings should be discoverable")
        XCTAssertNotNil(enURL, "en Localizable.strings should be discoverable")

        let zh = L10n.stringsTable(for: "zh-Hans")
        let en = L10n.stringsTable(for: "en")
        XCTAssertGreaterThanOrEqual(zh.count, 600)
        XCTAssertEqual(Set(zh.keys), Set(en.keys), "zh-Hans and en key sets must match exactly")

        for key in zh.keys.sorted() {
            let zhVal = zh[key] ?? ""
            let enVal = en[key] ?? ""
            XCTAssertFalse(zhVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty zh-Hans value for \(key)")
            XCTAssertFalse(enVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty en value for \(key)")
            XCTAssertEqual(
                formatSpecifiers(in: zhVal),
                formatSpecifiers(in: enVal),
                "Format specifier mismatch for key \(key)"
            )
            // 除自指语言名外，英文文案不应残留中文字符
            if key != "settings.language.system" {
                XCTAssertFalse(containsCJK(enVal), "Unexpected CJK characters in en translation for \(key): \(enVal)")
            }
        }
    }

    func testAppLanguageSystemResolution() {
        XCTAssertEqual(AppLanguage.system.resolvedCode(preferredLanguages: ["zh-Hans-CN"], isRunningTests: false), "zh-Hans")
        XCTAssertEqual(AppLanguage.system.resolvedCode(preferredLanguages: ["zh-Hant-TW"], isRunningTests: false), "zh-Hans")
        XCTAssertEqual(AppLanguage.system.resolvedCode(preferredLanguages: ["en-US"], isRunningTests: false), "en")
        XCTAssertEqual(AppLanguage.system.resolvedCode(preferredLanguages: ["ja-JP"], isRunningTests: false), "en")
        XCTAssertEqual(AppLanguage.system.resolvedCode(preferredLanguages: ["en-US"], isRunningTests: true), "zh-Hans")
        XCTAssertEqual(AppLanguage.zhHans.resolvedCode(preferredLanguages: ["en-US"], isRunningTests: false), "zh-Hans")
        XCTAssertEqual(AppLanguage.en.resolvedCode(preferredLanguages: ["zh-Hans-CN"], isRunningTests: true), "en")
    }

    func testEnglishLocalizationAcrossCoreModelsAndErrors() {
        let priorCode = L10n.currentCode
        L10n.withLanguage(.en) {
            XCTAssertFalse(containsCJK(ProviderError.managerMissing("brew").localizedDescription))
            XCTAssertTrue(ProviderError.managerMissing("brew").localizedDescription.contains("not found"))
            XCTAssertFalse(containsCJK(ProviderError.sudoRequired.localizedDescription))
            XCTAssertFalse(containsCJK(ProviderError.timedOut.localizedDescription))

            XCTAssertEqual(CaskInstallMode.adopt.shortLabel, "Adopt (--adopt)")
            XCTAssertEqual(CaskInstallMode.force.shortLabel, "Force (--force)")
            XCTAssertFalse(containsCJK(L10n.formatShortTime(Date())))
            XCTAssertFalse(containsCJK(L10n.formatShortDate(Date())))
            XCTAssertFalse(containsCJK(CaskInstallMode.adopt.detail))
            XCTAssertFalse(containsCJK(CaskInstallMode.force.detail))

            for category in RecommendedCategory.allCases {
                XCTAssertFalse(containsCJK(category.displayName), "Category not localized: \(category.rawValue)")
            }
            for item in RecommendedCatalog.all {
                XCTAssertFalse(containsCJK(item.localizedSummary), "Summary not localized: \(item.id)")
            }
            XCTAssertEqual(RecommendedCatalog.filter(RecommendedCatalog.all, searchText: "terminal", category: nil).isEmpty, false)

            XCTAssertFalse(containsCJK(SoftwareKind.app.displayName))
            XCTAssertFalse(containsCJK(SoftwareKind.cli.displayName))
            XCTAssertFalse(containsCJK(ManagementStatus.managed.displayName))
            XCTAssertFalse(containsCJK(ManagementStatus.unmanaged.displayName))
            XCTAssertEqual(L10n.sourceDisplayName(sourceId: "local-cli", fallback: "本地 CLI"), "Local CLI")
            XCTAssertEqual(L10n.sourceDisplayName(sourceId: "mas", fallback: "App Store"), "App Store")

            for cat in ScatteredFileCategory.allCases {
                XCTAssertFalse(containsCJK(cat.displayName), "ScatteredFileCategory not localized: \(cat.rawValue)")
            }
            for conf in LeftoverConfidence.allCases {
                XCTAssertFalse(containsCJK(conf.displayName), "LeftoverConfidence not localized: \(conf.rawValue)")
            }
            for filter in CategoryFilter.allCases {
                XCTAssertFalse(containsCJK(filter.displayName), "CategoryFilter not localized: \(filter.rawValue)")
            }
            for order in SortOrder.allCases {
                XCTAssertFalse(containsCJK(order.displayName), "SortOrder not localized: \(order.rawValue)")
            }

            let cleanupSummary = LeftoverCleanupResult(trashedCount: 2, failedCount: 0, totalFreedBytes: 2048, trashedPaths: ["/a", "/b"]).summary
            XCTAssertTrue(cleanupSummary.contains("Moved 2"))
            XCTAssertFalse(containsCJK(cleanupSummary))

            XCTAssertEqual(L10n.tr("nonexistent.key.xyz", code: "en"), "nonexistent.key.xyz")
        }
        XCTAssertEqual(L10n.currentCode, priorCode)
    }

    func testLanguageRawValuesAreStable() {
        XCTAssertEqual(AppLanguage(rawValue: "system"), .system)
        XCTAssertEqual(AppLanguage(rawValue: "zh-Hans"), .zhHans)
        XCTAssertEqual(AppLanguage(rawValue: "en"), .en)
    }

    func testAllLocalizableKeysReferencedInSwiftExistInStringsTable() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourcesDir = projectRoot.appendingPathComponent("Sources/upmac", isDirectory: true)
        let table = L10n.stringsTable(for: "zh-Hans")
        let keyRegex = try NSRegularExpression(pattern: "L10n\\.(?:tr|format)\\(\"([^\"]+)\"")

        let enumerator = FileManager.default.enumerator(at: sourcesDir, includingPropertiesForKeys: nil)
        var missing: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            let range = NSRange(text.startIndex..., in: text)
            for match in keyRegex.matches(in: text, range: range) {
                guard let keyRange = Range(match.range(at: 1), in: text) else { continue }
                let key = String(text[keyRange])
                if table[key] == nil {
                    missing.append("\(url.lastPathComponent): \(key)")
                }
            }
        }
        XCTAssertTrue(missing.isEmpty, "Missing Localizable.strings keys: \(missing.sorted().joined(separator: ", "))")
    }
}
