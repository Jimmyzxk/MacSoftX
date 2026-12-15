import SwiftUI
import AppKit
import ServiceManagement

/// 设置视图窗口（约 420×560）
/// 严格遵循 docs/08 §6.5 交互完整性：只包含 100% 真实实现的功能，禁止假开关
public struct SettingsView: View {
    @ObservedObject private var appearanceManager = AppearanceManager.shared
    @StateObject private var launchHelper = LaunchAtLoginHelper()
    @StateObject private var extraDirsHelper = ExtraScanDirsHelper()
    @State private var copiedMasCommand: Bool = false
    @ObservedObject private var masInstaller = MasInstallService.shared
    @EnvironmentObject private var appState: AppState

    public init() {}

    public var body: some View {
        Form {
            if let error = appState.persistenceError ?? appearanceManager.saveError {
                Text(error).foregroundStyle(DesignSystem.Colors.error)
            }
            // MARK: - 1. 外观模式
            Section {
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.s) {
                    Picker("外观模式", selection: $appearanceManager.appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text("外观设置将立即应用于 Macsoft X 的主窗、气泡、详情及设置窗口")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                }
                .padding(.vertical, DesignSystem.Spacing.xs)
            } header: {
                Text("外观")
                    .font(DesignSystem.Typography.sectionHeader)
            }

            // MARK: - 2. 开机自启
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("登录时自动启动 Macsoft X", isOn: Binding(
                        get: { launchHelper.isEnabled },
                        set: { launchHelper.toggle(enable: $0) }
                    ))
                    .toggleStyle(.switch)

                    HStack(spacing: 4) {
                        Image(systemName: launchHelper.statusIcon)
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(launchHelper.statusColor)

                        Text(launchHelper.statusText)
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                    }

                    if let error = launchHelper.errorMessage {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.warning)

                            Text(error)
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.warning)
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(.vertical, DesignSystem.Spacing.xs)
            } header: {
                Text("启动项")
                    .font(DesignSystem.Typography.sectionHeader)
            }

            // MARK: - 3. 额外扫描目录
            Section {
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.s) {
                    Text("除系统目录 (/Applications) 与用户目录 (~/Applications) 外，还会扫描以下目录中的应用：")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)

                    if let error = extraDirsHelper.errorMessage {
                        Text(error).foregroundStyle(DesignSystem.Colors.error)
                    }
                    if extraDirsHelper.extraScanDirs.isEmpty {
                        HStack {
                            Spacer()
                            Text("未配置额外扫描目录")
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.textTertiary)
                            Spacer()
                        }
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                                .fill(DesignSystem.Colors.cardBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                                .strokeBorder(DesignSystem.Colors.hairline, lineWidth: 0.5)
                        )
                    } else {
                        VStack(spacing: DesignSystem.Spacing.xs) {
                            ForEach(extraDirsHelper.extraScanDirs, id: \.self) { dir in
                                HStack(spacing: DesignSystem.Spacing.s) {
                                    Image(systemName: "folder")
                                        .font(DesignSystem.Typography.meta)
                                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                                    Text(dir)
                                        .font(DesignSystem.Typography.version)
                                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button {
                                        extraDirsHelper.removeDir(dir)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(DesignSystem.Typography.meta)
                                            .foregroundStyle(DesignSystem.Colors.error)
                                            .frame(width: 24, height: 24)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("移除此目录")
                                    .accessibilityLabel("移除目录 \(dir)")
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                                        .fill(DesignSystem.Colors.cardBackground)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                                        .strokeBorder(DesignSystem.Colors.hairline, lineWidth: 0.5)
                                )
                            }
                        }
                    }

                    HStack {
                        Text("修改扫描目录后将在下次扫描生效")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                        Spacer()
                        Button {
                            selectFolder()
                        } label: {
                            Label("添加目录…", systemImage: "plus")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, DesignSystem.Spacing.xs)
            } header: {
                Text("扫描范围")
                    .font(DesignSystem.Typography.sectionHeader)
            }

            // MARK: - 4. 包管理与环境增强（mas 提示）
            if ToolPaths.mas() == nil {
                Section {
                    VStack(alignment: .leading, spacing: DesignSystem.Spacing.s) {
                        HStack(spacing: DesignSystem.Spacing.s) {
                            Image(systemName: "app.badge.checkmark")
                                .foregroundStyle(DesignSystem.Colors.accent)
                                .font(.system(size: 16))

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mac App Store (mas) 命令行未安装")
                                    .font(DesignSystem.Typography.bodyMedium)
                                    .foregroundStyle(DesignSystem.Colors.textPrimary)

                                Text("安装 mas 后可自动识别并管理 App Store 应用的更新")
                                    .font(DesignSystem.Typography.meta)
                                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                            }
                        }

                        HStack(spacing: DesignSystem.Spacing.s) {
                            Text("brew install mas")
                                .font(DesignSystem.Typography.version)
                                .foregroundStyle(DesignSystem.Colors.textPrimary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: DesignSystem.RowMetrics.badgeCornerRadius)
                                        .fill(DesignSystem.Colors.cardBackground)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: DesignSystem.RowMetrics.badgeCornerRadius)
                                        .strokeBorder(DesignSystem.Colors.hairline, lineWidth: 0.5)
                                )

                            Spacer()

                            Button(copiedMasCommand ? "已复制" : "复制命令") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("brew install mas", forType: .string)
                                copiedMasCommand = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                    copiedMasCommand = false
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                masInstaller.promptInstall()
                            } label: {
                                if masInstaller.isInstalling {
                                    HStack(spacing: 4) {
                                        ProgressView().controlSize(.mini)
                                        Text("安装中…")
                                    }
                                } else {
                                    Text("安装 mas")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(DesignSystem.Colors.accent)
                            .controlSize(.small)
                            .disabled(masInstaller.isInstalling)
                        }
                    }
                    .padding(.vertical, DesignSystem.Spacing.xs)
                } header: {
                    Text("包管理器增强")
                        .font(DesignSystem.Typography.sectionHeader)
                }
            }

            // MARK: - 5. 通知
            Section {
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.s) {
                    HStack(spacing: 6) {
                        Text("权限状态")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                        HStack(spacing: 4) {
                            Image(systemName: notificationStatusIcon)
                                .font(DesignSystem.Typography.meta)
                            Text(notificationStatusText)
                                .font(DesignSystem.Typography.meta.weight(.medium))
                        }
                        .foregroundStyle(notificationStatusColor)
                        Spacer()
                        if appState.notificationAuthStatus == .denied {
                            Button("前往系统设置") {
                                appState.openNotificationSettings()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    Toggle("发现更新时通知我", isOn: Binding(
                        get: { appState.notificationsEnabled },
                        set: { appState.updateNotificationsEnabled($0) }
                    ))
                    .toggleStyle(.switch)
                    Text("开启后，当扫描发现新的待更新软件时发送系统通知")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                }
                .padding(.vertical, DesignSystem.Spacing.xs)
            } header: {
                Text("通知")
                    .font(DesignSystem.Typography.sectionHeader)
            }

            // MARK: - 6. 自动扫描
            Section {
                VStack(alignment: .leading, spacing: DesignSystem.Spacing.s) {
                    Text("自动扫描频率")
                        .font(DesignSystem.Typography.body)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)

                    Picker("自动扫描间隔", selection: Binding(
                        get: { appState.scanIntervalMinutes },
                        set: { appState.updateScanInterval(minutes: $0) }
                    )) {
                        Text("关闭").tag(0)
                        Text("1 小时").tag(60)
                        Text("6 小时").tag(360)
                        Text("12 小时").tag(720)
                        Text("每天").tag(1440)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Text("修改后立即生效，选择「关闭」则仅在点击立即扫描时检查")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                }
                .padding(.vertical, DesignSystem.Spacing.xs)
            } header: {
                Text("扫描")
                    .font(DesignSystem.Typography.sectionHeader)
            }

            // MARK: - 7. 关于（克制居中布局，去除营销腔）
            Section {
                VStack(alignment: .center, spacing: DesignSystem.Spacing.s) {
                    BrandMarkView(size: 56)
                        .shadow(color: Color.black.opacity(0.16), radius: 3, y: 1.5)

                    HStack(spacing: 0) {
                        Text("Macsoft")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(DesignSystem.Colors.textPrimary)
                            .tracking(-0.4)

                        Text("X")
                            .font(.system(size: 17, weight: .heavy))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.05, green: 0.52, blue: 1.00),
                                        Color(red: 0.00, green: 0.85, blue: 0.72)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .tracking(-0.4)
                    }

                    Text("版本 \(AppVersion.short)")
                        .font(DesignSystem.Typography.version)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)

                    Text("最好用的 Mac 软件管理工具")
                        .font(DesignSystem.Typography.body)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSystem.Spacing.l)
            } header: {
                Text("关于")
                    .font(DesignSystem.Typography.sectionHeader)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 440, idealWidth: 460, maxWidth: 520, minHeight: 520, idealHeight: 560)
        .alert("安装 mas 命令行工具", isPresented: $masInstaller.showConfirmDialog) {
            Button("开始安装") {
                Task {
                    await masInstaller.runInstall(appState: appState)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将通过 Homebrew 执行安装：\nbrew install mas\n\n安装完成后，Mac App Store 来源将自动接入更新扫描。")
        }
        .alert("mas 安装提示", isPresented: Binding(
            get: { masInstaller.errorMessage != nil || masInstaller.successMessage != nil },
            set: { _ in
                masInstaller.errorMessage = nil
                masInstaller.successMessage = nil
            }
        )) {
            Button("好") {}
        } message: {
            if let err = masInstaller.errorMessage {
                Text(err)
            } else if let ok = masInstaller.successMessage {
                Text(ok)
            }
        }
    }

    private var notificationStatusText: String {
        switch appState.notificationAuthStatus {
        case .authorized: return "已授权"
        case .denied: return "已拒绝"
        case .notDetermined: return "未授权"
        case .provisional: return "临时授权"
        case .ephemeral: return "临时"
        @unknown default: return "未知"
        }
    }

    private var notificationStatusColor: Color {
        switch appState.notificationAuthStatus {
        case .authorized: return DesignSystem.Colors.success
        case .denied: return DesignSystem.Colors.error
        default: return DesignSystem.Colors.textSecondary
        }
    }

    private var notificationStatusIcon: String {
        switch appState.notificationAuthStatus {
        case .authorized: return "checkmark.circle.fill"
        case .denied: return "xmark.circle.fill"
        default: return "bell"
        }
    }

    private func selectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "选择"
        panel.message = "选择包含 macOS 应用 (.app) 的自定义目录"

        if panel.runModal() == .OK, let url = panel.url {
            extraDirsHelper.addDir(url.path)
        }
    }
}

/// 开机自启服务辅助器
@MainActor
private final class LaunchAtLoginHelper: ObservableObject {
    @Published var isEnabled: Bool = false
    @Published var statusText: String = ""
    @Published var statusColor: Color = .secondary
    @Published var statusIcon: String = "info.circle"
    @Published var errorMessage: String? = nil

    init() {
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        switch status {
        case .enabled:
            isEnabled = true
            statusText = "已启用（登录时自动在后台启动）"
            statusColor = DesignSystem.Colors.success
            statusIcon = "checkmark.circle.fill"
        case .notRegistered:
            isEnabled = false
            statusText = "未启用"
            statusColor = DesignSystem.Colors.textSecondary
            statusIcon = "minus.circle"
        case .requiresApproval:
            isEnabled = false
            statusText = "需在系统设置 > 通用 > 登录项中批准"
            statusColor = DesignSystem.Colors.warning
            statusIcon = "exclamationmark.triangle.fill"
        case .notFound:
            isEnabled = false
            statusText = "未找到主程序包（打包为 .app 后生效）"
            statusColor = DesignSystem.Colors.textTertiary
            statusIcon = "questionmark.circle"
        @unknown default:
            isEnabled = false
            statusText = "状态未知"
            statusColor = DesignSystem.Colors.textTertiary
            statusIcon = "questionmark.circle"
        }
    }

    func toggle(enable: Bool) {
        errorMessage = nil
        do {
            if enable {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refresh()
        } catch {
            errorMessage = "操作失败：\(error.localizedDescription)"
            refresh()
        }
    }
}

/// 额外扫描目录持久化辅助器（写入 state.json extraScanDirs）
@MainActor
final class ExtraScanDirsHelper: ObservableObject {
    @Published var extraScanDirs: [String] = []
    @Published var hasChangesNotice: Bool = false
    @Published var errorMessage: String? = nil

    private let path: String
    init(path: String = AppScanService.defaultStatePath) {
        self.path = path
        loadDirs()
    }

    func loadDirs() {
        let json = StateStore.read(at: path)
        if let dirs = json["extraScanDirs"] as? [String] {
            extraScanDirs = dirs.map { ($0 as NSString).expandingTildeInPath }
        } else {
            extraScanDirs = []
        }
    }

    func addDir(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !extraScanDirs.contains(trimmed) else { return }
        extraScanDirs.append(trimmed)
        persist()
    }

    func removeDir(_ path: String) {
        extraScanDirs.removeAll { $0 == path }
        persist()
    }

    private func persist() {
        let dirsToSave = extraScanDirs
        let result = StateStore.update(at: path) { root in
            root["extraScanDirs"] = dirsToSave
        }
        switch result {
        case .success:
            hasChangesNotice = true
            errorMessage = nil
        case .failure(let error):
            hasChangesNotice = false
            errorMessage = "保存目录失败：" + error.localizedDescription
            loadDirs()
        }
    }
}
