import XCTest
@testable import upmac
import Foundation

final class StateStoreRecoveryTests: XCTestCase {

    /// 测试当 state.json 损坏时，原损坏文件被重命名为 .corrupt-*，且通过 .bak 回退恢复历史数据，新 key 也成功写入
    func testCorruptedStateIsBackedUpNotSilentlyLost() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("statestore_recovery_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let statePath = tempDir.appendingPathComponent("state.json").path

        // 1. update(at:) 写入含多个 key 的 state.json
        StateStore.update(at: statePath) { dict in
            dict["key1"] = "value1"
            dict["key2"] = "value2"
            dict["settings"] = ["autoCheck": true]
        }

        // 2. 把文件内容改成非法 JSON
        let corruptedRaw = "{ invalid json content, broken syntax ... "
        try corruptedRaw.write(toFile: statePath, atomically: true, encoding: .utf8)

        // 3. update(at:) 写新 key
        StateStore.update(at: statePath) { dict in
            dict["newKey"] = "newValue"
        }

        // 4. 断言 (a): 目录内存在至少一个 state.json.corrupt-* 文件
        let files = (try? FileManager.default.contentsOfDirectory(atPath: tempDir.path)) ?? []
        let corruptFiles = files.filter { $0.hasPrefix("state.json.corrupt-") }
        XCTAssertFalse(corruptFiles.isEmpty, "目录内应存在至少一个 state.json.corrupt-* 文件，当前文件列表: \(files)")

        // 断言 (b): 原 key 中至少一个仍存在于更新后结果（.bak 回退恢复）
        let finalState = StateStore.read(at: statePath)
        XCTAssertEqual(finalState["key1"] as? String, "value1", "原 key1 应当通过 .bak 回退恢复")
        XCTAssertEqual(finalState["key2"] as? String, "value2", "原 key2 应当通过 .bak 回退恢复")

        // 断言 (c): 新 key 存在
        XCTAssertEqual(finalState["newKey"] as? String, "newValue", "新写入的 key 必须存在")
    }

    /// 测试主文件解析失败时，read(at:) 能够自动回退读取 .bak 内容而非返回空字典
    func testBackupFallbackOnReadFailure() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("statestore_fallback_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let statePath = tempDir.appendingPathComponent("state.json").path

        // 写 state.json 并触发一次 update 生成 .bak
        StateStore.update(at: statePath) { dict in
            dict["savedKey"] = "savedValue"
            dict["checkInterval"] = 3600
        }

        let bakPath = statePath + ".bak"
        XCTAssertTrue(FileManager.default.fileExists(atPath: bakPath), "应当生成 state.json.bak 备份文件")

        // 主文件改成非法 JSON
        let badContent = "NOT_A_VALID_JSON_AT_ALL"
        try badContent.write(toFile: statePath, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(try StateStore.update(at: statePath) { $0["bad"] = Date() }.get())
        let failure = try XCTUnwrap(StateStore.lastWriteError)

        // 断言 read(at:) 返回 .bak 内容而非空字典
        let readResult = StateStore.read(at: statePath)
        XCTAssertFalse(readResult.isEmpty, "主文件解析失败时 read(at:) 应回退到 .bak，不应返回空字典")
        XCTAssertEqual(readResult["savedKey"] as? String, "savedValue")
        XCTAssertEqual(readResult["checkInterval"] as? Int, 3600)
        XCTAssertEqual(StateStore.lastWriteError, failure)
    }

    /// 测试写入后文件权限严格收紧为 0o600
    func testFilePermissionsAreRestrictive() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("statestore_perms_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let statePath = tempDir.appendingPathComponent("state.json").path

        StateStore.update(at: statePath) { dict in
            dict["secretData"] = "protected"
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: statePath)
        let perms = attrs[.posixPermissions] as? NSNumber
        XCTAssertNotNil(perms, "无法获取 state.json 文件权限")
        XCTAssertEqual(perms?.intValue, 0o600, "state.json 权限应为 0o600 (实际: \(String(format: "%o", perms?.intValue ?? 0)))")
    }

    func testConsecutiveCorruptArchivesAndBackupFailure() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("state").path
        try StateStore.update(at: path) { $0["kept"] = true }.get()
        for broken in ["broken-1", "broken-2"] {
            try broken.write(toFile: path, atomically: true, encoding: .utf8)
            try StateStore.update(at: path) { $0[broken] = true }.get()
        }
        let archives = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("state.corrupt-") }
        XCTAssertEqual(try archives.map { try String(contentsOf: $0, encoding: .utf8) }.sorted(), ["broken-1", "broken-2"])
        XCTAssertEqual(StateStore.read(at: path).count, 3)
        try FileManager.default.moveItem(atPath: path + ".bak", toPath: path + ".saved")
        try FileManager.default.createDirectory(atPath: path + ".bak", withIntermediateDirectories: false)
        XCTAssertThrowsError(try StateStore.update(at: path) { $0["key"] = true }.get())
    }

    @MainActor func testSaveNoticeRequiresSuccessfulWrite() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data().write(to: dir)
        let helper = ExtraScanDirsHelper(path: dir.appendingPathComponent("state").path)
        helper.addDir("/Applications")
        XCTAssertFalse(helper.hasChangesNotice)
        XCTAssertNotNil(helper.errorMessage)
        XCTAssertTrue(helper.extraScanDirs.isEmpty)
    }

    func testInterleavedProcesses() throws {
        let env = ProcessInfo.processInfo.environment
        if let path = env["UPMAC_TEST_STATE"], let prefix = env["UPMAC_TEST_WRITER"] {
            for i in 0..<20 {
                try StateStore.update(at: path) { root in
                    Thread.sleep(forTimeInterval: 0.005)
                    root[prefix + String(i)] = i
                }.get()
            }
            return
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("state").path
        let processes = try ["cli", "gui"].map { prefix in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            process.arguments = ["xctest", "-XCTest", "upmacTests.StateStoreRecoveryTests/testInterleavedProcesses", Bundle(for: Self.self).bundlePath]
            process.environment = env.merging(["UPMAC_TEST_STATE": path, "UPMAC_TEST_WRITER": prefix]) { _, new in new }
            try process.run()
            return process
        }
        for process in processes {
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
        for file in [path, path + ".bak"] {
            let values = try JSONDecoder().decode([String: Int].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
            for i in 0..<20 {
                XCTAssertEqual(values["cli\(i)"], i)
                XCTAssertEqual(values["gui\(i)"], i)
            }
        }
    }
}
