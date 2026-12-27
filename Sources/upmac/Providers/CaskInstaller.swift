import Foundation
import AppKit

/// Homebrew Cask 接管安装模式
public enum CaskInstallMode: String, CaseIterable, Identifiable, Sendable {
    /// 原地接管：保留现有 .app，仅写入 Homebrew Caskroom 管理记录（要求本地内容与 Cask 一致）
    case adopt
    /// 覆盖安装：先退出应用，再重新下载安装 Cask 版本并接管后续升级
    case force

    public var id: String { rawValue }

    public var flag: String {
        switch self {
        case .adopt: return "--adopt"
        case .force: return "--force"
        }
    }

    public var displayName: String {
        switch self {
        case .adopt: return L10n.tr("cask.mode.adopt")
        case .force: return L10n.tr("cask.mode.force")
        }
    }

    public var shortLabel: String {
        "\(displayName) (\(flag))"
    }

    public var detail: String {
        switch self {
        case .adopt:
            return L10n.tr("cask.mode.adopt.desc")
        case .force:
            return L10n.tr("cask.mode.force.desc")
        }
    }

    public func arguments(token: String) -> [String] {
        ["install", "--cask", flag, token]
    }

    public func commandDescription(token: String) -> String {
        "brew install --cask \(flag) \(token)"
    }
}

/// 手动安装应用的 Homebrew Cask 接管与直接更新执行器
public enum CaskInstaller {
    public typealias CommandRunner = @Sendable (String, [String], TimeInterval) async throws -> ShellRunner.ShellResult

    private static let tokenPattern = "^[a-z0-9][a-z0-9._-]*$"
    private static let caskTimeout: TimeInterval = 360

    /// token 会被当作 brew 参数执行，必须限定为 Homebrew cask 的合法命名形态，
    /// 杜绝以 "-" 开头被解析为 flag（--force 会覆盖安装，放大后果）
    public static func isValidToken(_ token: String) -> Bool {
        !token.isEmpty && token.range(of: tokenPattern, options: .regularExpression) != nil
    }

    /// 根据本地版本与 Cask 版本推荐默认接管模式：
    /// Cask 更新时默认覆盖升级；版本一致或本地不旧时优先原地接管
    public static func recommendedMode(localVersion: String, caskVersion: String) -> CaskInstallMode {
        let local = localVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let remote = caskVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !local.isEmpty, local != "?", local != "—", !remote.isEmpty else {
            return .force
        }
        return SparkleVersionComparator.compare(remote, local) == .orderedDescending ? .force : .adopt
    }

    /// 执行更新（保持既有签名为 UI 与 CLI 默认 --force 路径）
    public static func update(item: UpdateItem, brewPath: String) async throws -> UpdateResult {
        try await install(
            token: item.caskToken ?? "",
            appPath: item.externalId,
            mode: .force,
            brewPath: brewPath
        )
    }

    /// 执行指定模式的 Homebrew Cask 接管安装（支持 --adopt 原地接管与 --force 覆盖安装）
    public static func install(
        token: String,
        appPath: String?,
        mode: CaskInstallMode,
        brewPath: String,
        runner: CommandRunner? = nil
    ) async throws -> UpdateResult {
        guard !token.isEmpty else {
            return UpdateResult(ok: false, newVersion: nil, message: L10n.tr("cask.error.missing_token"))
        }
        guard isValidToken(token) else {
            return UpdateResult(ok: false, newVersion: nil, message: L10n.tr("cask.error.invalid_token"))
        }

        let exec: CommandRunner = runner ?? { exe, args, timeout in
            try await ShellRunner.run(exe, arguments: args, timeout: timeout)
        }

        // 仅在覆盖安装（--force）时优雅退出正在运行的应用；原地接管（--adopt）不打断用户工作
        if mode == .force, let path = appPath, runner == nil {
            await terminateRunningAppIfNeeded(at: path)
        }

        let result: ShellRunner.ShellResult
        do {
            result = try await exec(brewPath, mode.arguments(token: token), caskTimeout)
        } catch let error as ProviderError {
            switch error {
            case .managerMissing:
                throw error
            case .timedOut:
                return UpdateResult(
                    ok: false,
                    newVersion: nil,
                    message: L10n.format("cask.error.timeout", Int(caskTimeout / 60))
                )
            default:
                return .commandFailure(error.localizedDescription)
            }
        } catch {
            return .commandFailure(error.localizedDescription)
        }

        if result.exitCode == 0 {
            let msg = mode == .adopt
                ? L10n.tr("cask.ok.adopt")
                : L10n.tr("cask.ok.force")
            return UpdateResult(ok: true, newVersion: nil, message: msg)
        }

        let errorText = result.stderr.isEmpty ? result.stdout : result.stderr
        return mapFailure(token: token, mode: mode, exitCode: result.exitCode, errorText: errorText)
    }

    /// 剔除 ANSI 转义码并提取最有价值的几行错误摘要
    static func cleanErrorSummary(_ text: String, maxLines: Int = 4) -> String? {
        let stripped = text.replacingOccurrences(
            of: "\\u{001B}\\[[0-9;]*[A-Za-z]",
            with: "",
            options: .regularExpression
        )
        let lines = stripped
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("==>") }
        guard !lines.isEmpty else { return nil }
        let errorLines = lines.filter { $0.localizedCaseInsensitiveContains("error:") }
        if !errorLines.isEmpty {
            return errorLines.suffix(maxLines).joined(separator: "\n")
        }
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    static func mapFailure(token: String, mode: CaskInstallMode, exitCode: Int32, errorText: String) -> UpdateResult {
        let lower = errorText.lowercased()
        let concise = cleanErrorSummary(errorText) ?? L10n.format("cask.error.exit_code", exitCode)

        if lower.contains("untrusted tap") {
            return UpdateResult(
                ok: false,
                newVersion: nil,
                message: L10n.tr("cask.error.untrusted_tap"),
                debugDescription: errorText
            )
        }

        if mode == .adopt {
            if lower.contains("already installed") && !lower.contains("already an app at") {
                return UpdateResult(
                    ok: true,
                    newVersion: nil,
                    message: L10n.format("cask.error.already_managed", token),
                    debugDescription: errorText
                )
            }
            let adoptMismatch = lower.contains("differs")
                || lower.contains("different")
                || lower.contains("not identical")
                || lower.contains("cannot adopt")
                || lower.contains("could not adopt")
                || lower.contains("already an app at")
                || lower.contains("source and target")
                || lower.contains("checksum")
                || lower.contains("sha256")
                || lower.contains("not a valid")
                || lower.contains("existing")
            if adoptMismatch {
                return UpdateResult(
                    ok: false,
                    newVersion: nil,
                    message: L10n.format("cask.error.mismatch", token),
                    debugDescription: errorText
                )
            }
        }

        let needsSudo = lower.contains("a password is required")
            || lower.contains("terminal is required to read the password")
            || lower.contains("no tty present")
            || lower.contains("sudo:")
        if needsSudo {
            return UpdateResult(
                ok: false,
                newVersion: nil,
                message: L10n.format("cask.error.sudo", token, mode.commandDescription(token: token)),
                debugDescription: errorText
            )
        }

        let needsManual = lower.contains("cancel") || lower.contains("gui")
            || lower.contains("already open") || lower.contains("permission")
            || lower.contains("login") || lower.contains("password")
            || lower.contains("cask installation failed")
        if needsManual {
            return UpdateResult(
                ok: false,
                newVersion: nil,
                message: L10n.format("cask.error.incomplete", token, concise),
                debugDescription: errorText
            )
        }

        let isNetworkError = lower.contains("could not resolve host")
            || lower.contains("failed to connect")
            || lower.contains("curl:")
            || lower.contains("timed out")
            || lower.contains("empty reply from server")
            || lower.contains("connection reset")
            || lower.contains("ssl certificate")
            || lower.contains("tls")
            || lower.contains("download failed")
        if isNetworkError {
            return UpdateResult(
                ok: false,
                newVersion: nil,
                message: L10n.format("cask.error.network", token, concise),
                debugDescription: errorText
            )
        }

        // 如实展示 Homebrew 真实报错，不再统一误报为“网络错误”
        return UpdateResult(
            ok: false,
            newVersion: nil,
            message: L10n.format("cask.error.failed", token, concise),
            debugDescription: errorText
        )
    }

    private static func terminateRunningAppIfNeeded(at path: String) async {
        guard let bundle = Bundle(url: URL(fileURLWithPath: path)),
              let bundleId = bundle.bundleIdentifier else {
            return
        }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
        for app in running where !app.isTerminated {
            app.terminate()
        }
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            let still = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
                .contains(where: { !$0.isTerminated })
            if !still { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }
}
