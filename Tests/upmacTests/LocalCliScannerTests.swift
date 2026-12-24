import XCTest
@testable import upmac

final class LocalCliScannerTests: XCTestCase {

    func testExtractVersionFromRealCliOutputs() {
        XCTAssertEqual(LocalCliScanner.extractVersion(from: "2.1.358 (Claude Code)"), "2.1.358")
        XCTAssertEqual(LocalCliScanner.extractVersion(from: "opencode v2.6.7"), "2.6.7")
        XCTAssertEqual(LocalCliScanner.extractVersion(from: "1.6.3"), "1.6.3")
        XCTAssertEqual(LocalCliScanner.extractVersion(from: "agx 1.2.0"), "1.2.0")
        XCTAssertEqual(LocalCliScanner.extractVersion(from: "Muse Code 1.4.28 (1.4.28-R10562.1)"), "1.4.28")
        XCTAssertEqual(LocalCliScanner.extractVersion(from: "t3 v0.1.18-nightly.20261223.6701"), "0.1.18-nightly.20261223.6701")
        XCTAssertEqual(LocalCliScanner.extractVersion(from: "omp/19.8.14"), "19.8.14")
        XCTAssertEqual(LocalCliScanner.extractVersion(from: "Hermes Agent v1.1.0 (2026.9.24) · stable · local 064c0c9df2d1"), "1.1.0")
        XCTAssertNil(LocalCliScanner.extractVersion(from: ""))
        XCTAssertNil(LocalCliScanner.extractVersion(from: "unknown error"))
    }

    func testExtractVersionFromSymlinkPath() {
        XCTAssertEqual(LocalCliScanner.extractVersionFromPath("/Users/test/.local/share/claude/versions/2.1.358"), "2.1.358")
        XCTAssertNil(LocalCliScanner.extractVersionFromPath("/Users/test/.opencode/bin/opencode"))
    }

    func testScanDiscoversStandaloneAndSkipsManagedAndExternalVolumeExecution() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("upmac-localcli-\(UUID().uuidString)", isDirectory: true)
        let binDir = root.appendingPathComponent("bin", isDirectory: true)
        try fm.createDirectory(at: binDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        // 1. claude: 符号链接路径自带版本号（无需执行子进程）
        let claudeLink = binDir.appendingPathComponent("claude")
        try fm.createSymbolicLink(atPath: claudeLink.path, withDestinationPath: "/Users/mock/.local/share/claude/versions/2.1.358")

        // 2. muse: 同目录 .muse-version 纯文本文件（无需执行子进程，防静默自更新）
        let museFile = binDir.appendingPathComponent("muse")
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: museFile)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: museFile.path)
        try Data("1.5.5-R11585.1\n".utf8).write(to: binDir.appendingPathComponent(".muse-version"))

        // 3. agy: 默认 allowVersionProbe=false（严禁执行 --version 触发静默自更新）
        let agyFile = binDir.appendingPathComponent("agy")
        try Data("#!/bin/sh\necho 1.6.3\n".utf8).write(to: agyFile)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: agyFile.path)

        // 4. omp: 指向 /Volumes/* 的符号链接（应识别存在但不调用 runner）
        let ompLink = binDir.appendingPathComponent("omp")
        try fm.createSymbolicLink(atPath: ompLink.path, withDestinationPath: "/Volumes/FakeSSD/mac-apps/omp/bin/omp")

        // 5. codex: 已被 npm:@openai/codex 纳管，应自动去重跳过
        let codexLink = binDir.appendingPathComponent("codex")
        try fm.createSymbolicLink(atPath: codexLink.path, withDestinationPath: "/Users/mock/.nvm/versions/node/v26.15.0/bin/codex")

        // 6. random-script: 不在白名单中，应忽略
        let noiseFile = binDir.appendingPathComponent("random-helper")
        try Data("#!/bin/sh\necho hi\n".utf8).write(to: noiseFile)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: noiseFile.path)

        let existing = [
            InventoryItem(
                id: "npm:@openai/codex",
                name: "@openai/codex",
                version: "0.180.0",
                kind: .cli,
                sourceId: "npm",
                sourceDisplayName: "npm",
                status: .managed
            )
        ]

        final class CallRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var _paths: [String] = []
            func append(_ path: String) {
                lock.lock(); defer { lock.unlock() }
                _paths.append(path)
            }
            var paths: [String] {
                lock.lock(); defer { lock.unlock() }
                return _paths
            }
        }
        let recorder = CallRecorder()

        let found = await LocalCliScanner.scan(
            existingItems: existing,
            directories: [binDir.path],
            probeVersion: true,
            fileManager: fm,
            runner: { exe, args, _ in
                recorder.append(exe)
                XCTAssertEqual(args, ["--version"])
                return ShellRunner.ShellResult(exitCode: 0, stdout: "1.6.3\n", stderr: "")
            }
        )

        XCTAssertEqual(found.map(\.name), ["agy", "claude", "muse", "omp"])
        XCTAssertEqual(found.first { $0.name == "agy" }?.version, "?")
        XCTAssertEqual(found.first { $0.name == "claude" }?.version, "2.1.358")
        XCTAssertEqual(found.first { $0.name == "muse" }?.version, "1.5.5-R11585.1")
        XCTAssertEqual(found.first { $0.name == "omp" }?.version, "?")
        XCTAssertTrue(found.allSatisfy { $0.sourceId == "local-cli" && $0.status == .unmanaged })
        // 默认严格只读：不执行任何子进程
        XCTAssertTrue(recorder.paths.isEmpty)

        // 显式 allowVersionProbe=true 且非外置卷时，才会执行 runner
        let probed = await LocalCliScanner.scan(
            existingItems: [],
            directories: [binDir.path],
            specs: [LocalCliSpec(command: "agy", displayName: "Antigravity CLI", allowVersionProbe: true)],
            probeVersion: true,
            fileManager: fm,
            runner: { exe, args, _ in
                recorder.append(exe)
                XCTAssertEqual(args, ["--version"])
                return ShellRunner.ShellResult(exitCode: 0, stdout: "1.6.3\n", stderr: "")
            }
        )
        XCTAssertEqual(probed.first?.version, "1.6.3")
        XCTAssertEqual(recorder.paths, [agyFile.path])
    }

    func testUninstallServiceRefusesLocalCli() {
        let item = InventoryItem(
            id: "local-cli:claude",
            name: "claude",
            version: "2.1.358",
            kind: .cli,
            sourceId: "local-cli",
            sourceDisplayName: "本地 CLI",
            status: .unmanaged,
            path: "/Users/test/.local/bin/claude"
        )
        let method = UninstallService.shared.resolveUninstallMethod(for: item)
        XCTAssertNotNil(method.unavailableReason)
    }
}
