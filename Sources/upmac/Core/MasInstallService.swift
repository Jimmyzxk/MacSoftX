import Foundation
import AppKit

/// Mac App Store (mas) 命令行工具安装服务
@MainActor
public final class MasInstallService: ObservableObject {
    public static let shared = MasInstallService()

    @Published public var isInstalling: Bool = false
    @Published public var showConfirmDialog: Bool = false
    @Published public var errorMessage: String? = nil
    @Published public var successMessage: String? = nil
    @Published public var executionOutput: String? = nil

    private init() {}

    public func promptInstall() {
        showConfirmDialog = true
    }

    /// 执行 brew install mas
    public func runInstall(appState: AppState) async {
        isInstalling = true
        errorMessage = nil
        successMessage = nil
        executionOutput = nil
        defer { isInstalling = false }

        guard let brewPath = ToolPaths.brew() else {
            errorMessage = L10n.tr("mas.install.no_brew")
            return
        }

        do {
            let result = try await ShellRunner.run(brewPath, arguments: ["install", "mas"], timeout: 300)
            executionOutput = result.stdout.isEmpty ? result.stderr : result.stdout

            if result.exitCode == 0 {
                successMessage = L10n.tr("mas.install.success")
                // 自动刷新应用状态
                await appState.reloadAll()
            } else {
                let errText = result.stderr.isEmpty ? result.stdout : result.stderr
                let summary = BrewProvider.extractTail(errText, maxLines: 5) ?? "Exit code \(result.exitCode)"
                errorMessage = L10n.format("mas.install.failed", result.exitCode, summary)
            }
        } catch {
            errorMessage = L10n.format("mas.install.exception", error.localizedDescription)
        }
    }
}
