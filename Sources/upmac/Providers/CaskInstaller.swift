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
        case .adopt: return "原地接管"
        case .force: return "覆盖安装"
        }
    }

    public var shortLabel: String {
        "\(displayName) (\(flag))"
    }

    public var detail: String {
        switch self {
        case .adopt:
            return "保留现有应用文件并建立 Homebrew 管理记录，无需重新下载；仅当本地版本与 Cask 一致时可用。"
        case .force:
            return "先退出应用，再通过 Homebrew 重新下载安装最新版本，并交由 Homebrew 接管后续升级。"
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
            return UpdateResult(ok: false, newVersion: nil, message: "缺少 cask token")
        }
        guard isValidToken(token) else {
            return UpdateResult(ok: false, newVersion: nil, message: "cask token 格式不合法，已拒绝执行")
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
                    message: "操作超时（已等待 \(Int(caskTimeout / 60)) 分钟）。该应用的安装程序可能需要手动交互，请改为从官网或应用内处理。"
                )
            default:
                return .commandFailure(error.localizedDescription)
            }
        } catch {
            return .commandFailure(error.localizedDescription)
        }

        if result.exitCode == 0 {
            let msg = mode == .adopt
                ? "已原地接管，后续可通过 Homebrew 统一更新"
                : "已通过 Homebrew 更新并接管后续管理"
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
        let concise = cleanErrorSummary(errorText) ?? "brew 返回退出码 \(exitCode)"

        if lower.contains("untrusted tap") {
            return UpdateResult(
                ok: false,
                newVersion: nil,
                message: "来源 tap 未受信任，请先在终端运行 brew trust 后重试。",
                debugDescription: errorText
            )
        }

        if mode == .adopt {
            if lower.contains("already installed") && !lower.contains("already an app at") {
                return UpdateResult(
                    ok: true,
                    newVersion: nil,
                    message: "\(token) 已被 Homebrew 管理，刷新清单即可同步状态",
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
                    message: "\(token) 本地应用与 Homebrew Cask 版本或文件不一致，无法原地接管。请切换为「覆盖安装（--force）」重试。",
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
                message: "\(token) 需要管理员密码，请在终端执行：\(mode.commandDescription(token: token))",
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
                message: "\(token) 接管未完成（可能需要关闭应用或手动确认）：\(concise)",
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
                message: "\(token) 下载失败（网络问题）：\(concise)",
                debugDescription: errorText
            )
        }

        // 如实展示 Homebrew 真实报错，不再统一误报为“网络错误”
        return UpdateResult(
            ok: false,
            newVersion: nil,
            message: "\(token) 接管失败：\(concise)",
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
