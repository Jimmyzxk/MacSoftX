import SwiftUI
import AppKit
import ServiceManagement

/// 设置窗口（Quiet Glass 分组卡片）
/// 严格遵循 docs/08 §6.5 交互完整性：只包含 100% 真实实现的功能，禁止假开关；
/// 不可用或受限的状态一律就地说明原因。
public struct SettingsView: View {
    @ObservedObject private var appearanceManager = AppearanceManager.shared
    @StateObject private var launchHelper = LaunchAtLoginHelper()
    @StateObject private var extraDirsHelper = ExtraScanDirsHelper()
    @State private var copiedMasCommand: Bool = false
    @State private var copiedBrewInstallCommand: Bool = false
    @ObservedObject private var masInstaller = MasInstallService.shared
    @ObservedObject private var selfUpdate = SelfUpdateService.shared
    @EnvironmentObject private var appState: AppState

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let error = appState.persistenceError ?? appearanceManager.saveError {
                    persistenceBanner(error)
                }
                appearanceSection
                launchSection
                scanSection
                scanScopeSection
                notificationSection
                if ToolPaths.mas() == nil {
                    masSection
                }
                aboutSection
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 28)
        }
        .background(DesignSystem.Colors.canvas)
        .frame(minWidth: 460, idealWidth: 480, maxWidth: 560, minHeight: 540, idealHeight: 640)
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

    // MARK: - 分区

    private func persistenceBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignSystem.Colors.error)
            Text(message)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .dsTintedCard(DesignSystem.Colors.error, cornerRadius: 12)
    }

    private var appearanceSection: some View {
        SettingsSection(title: "外观", systemImage: "circle.lefthalf.filled") {
            SettingsRow(title: "外观模式", subtitle: "立即应用于主窗、菜单栏面板、详情与设置窗口") {
                Picker("外观模式", selection: $appearanceManager.appearance) {
                    ForEach(AppAppearance.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private var launchSection: some View {
        SettingsSection(title: "启动项", systemImage: "power") {
            SettingsRow(title: "登录时自动启动 Macsoft X", subtitle: nil) {
                Toggle("登录时自动启动 Macsoft X", isOn: Binding(
                    get: { launchHelper.isEnabled },
                    set: { launchHelper.toggle(enable: $0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            }
            VStack(alignment: .leading, spacing: 4) {
                SettingsStatusLine(symbol: launchHelper.statusIcon, text: launchHelper.statusText, tint: launchHelper.statusColor)
                if let error = launchHelper.errorMessage {
                    SettingsStatusLine(symbol: "exclamationmark.triangle.fill", text: error, tint: DesignSystem.Colors.warning)
                }
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.bottom, 12)
        }
    }

    private var scanSection: some View {
        SettingsSection(title: "扫描", systemImage: "clock.arrow.circlepath") {
            VStack(alignment: .leading, spacing: 8) {
                Text("自动扫描频率")
                    .font(DesignSystem.Typography.bodyMedium)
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
                .frame(maxWidth: .infinity)
                Text("修改后立即生效；选择「关闭」则仅在点击立即扫描时检查")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
            }
            .padding(SettingsMetrics.rowPadding)
        }
    }

    private var scanScopeSection: some View {
        SettingsSection(title: "扫描范围", systemImage: "folder") {
            VStack(alignment: .leading, spacing: 10) {
                Text("除 /Applications 与 ~/Applications 外，还会扫描以下目录中的应用（默认不自动扫描外置盘，避免触发系统「可移除宗卷」权限弹窗；如需扫描请在此手动添加）：")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let error = extraDirsHelper.errorMessage {
                    SettingsStatusLine(symbol: "exclamationmark.triangle.fill", text: error, tint: DesignSystem.Colors.error)
                }

                if extraDirsHelper.extraScanDirs.isEmpty {
                    Text("未配置额外扫描目录")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile, style: .continuous)
                                .strokeBorder(DesignSystem.Colors.hairline, style: StrokeStyle(lineWidth: 0.75, dash: [4, 3]))
                        )
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(extraDirsHelper.extraScanDirs.enumerated()), id: \.element) { index, dir in
                            if index > 0 { DSHairline(leadingInset: 32) }
                            HStack(spacing: 8) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(DesignSystem.Colors.accent)
                                    .frame(width: 16)
                                Text(dir)
                                    .font(DesignSystem.Typography.version)
                                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 8)
                                Button {
                                    extraDirsHelper.removeDir(dir)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                                        .frame(width: 22, height: 22)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("从扫描范围中移除此目录（不会删除任何文件）")
                                .accessibilityLabel("移除目录 \(dir)")
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile, style: .continuous)
                            .fill(DesignSystem.Colors.field)
                    )
                }

                HStack {
                    Text("修改后将在下次扫描生效")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                    Spacer()
                    Button {
                        selectFolder()
                    } label: {
                        Label("添加目录…", systemImage: "plus")
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                }
            }
            .padding(SettingsMetrics.rowPadding)
        }
    }

    private var notificationSection: some View {
        SettingsSection(title: "通知", systemImage: "bell.badge") {
            SettingsRow(title: "发现更新时通知我", subtitle: "扫描发现新的待更新软件时发送系统通知") {
                Toggle("发现更新时通知我", isOn: Binding(
                    get: { appState.notificationsEnabled },
                    set: { appState.updateNotificationsEnabled($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            }
            DSHairline(leadingInset: SettingsMetrics.rowPadding)
            HStack(spacing: 8) {
                Text("系统权限")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                SettingsStatusLine(symbol: notificationStatusIcon, text: notificationStatusText, tint: notificationStatusColor)
                Spacer()
                if appState.notificationAuthStatus == .denied {
                    Button("前往系统设置") {
                        appState.openNotificationSettings()
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                }
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.vertical, 10)
        }
    }

    private var masSection: some View {
        SettingsSection(title: "包管理器增强", systemImage: "shippingbox") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "app.badge.checkmark")
                        .font(.system(size: 16))
                        .foregroundStyle(DesignSystem.Colors.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mac App Store (mas) 命令行未安装")
                            .font(DesignSystem.Typography.bodyMedium)
                            .foregroundStyle(DesignSystem.Colors.textPrimary)
                        Text("安装 mas 后可自动识别并管理 App Store 应用的更新")
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                    }
                }

                HStack(spacing: 8) {
                    Text("brew install mas")
                        .font(DesignSystem.Typography.version)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: DesignSystem.RowMetrics.badgeCornerRadius)
                                .fill(DesignSystem.Colors.field)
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
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))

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
                    .buttonStyle(DSCapsuleButtonStyle(kind: .prominent))
                    .disabled(masInstaller.isInstalling)
                }
            }
            .padding(SettingsMetrics.rowPadding)
        }
    }

    private var aboutSection: some View {
        SettingsSection(title: "关于与更新", systemImage: "info.circle") {
            HStack(spacing: 14) {
                BrandAppIconView(size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    BrandWordmark(fontSize: 16)
                    Text("软件更新中心 · 当前版本 \(AppVersion.short)")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                }
                Spacer()
                Button {
                    Task { await selfUpdate.checkForUpdates(silent: false) }
                } label: {
                    if case .checking = selfUpdate.state {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini)
                            Text("检查中…")
                        }
                    } else {
                        Text("检查更新")
                    }
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                .disabled(selfUpdate.isBusy)
            }
            .padding(SettingsMetrics.rowPadding)

            selfUpdateStatusRow

            DSHairline(leadingInset: SettingsMetrics.rowPadding)

            VStack(alignment: .leading, spacing: 6) {
                Text("Homebrew Tap")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                HStack(spacing: 8) {
                    Text("brew install --cask jimmyzxk/tap/macsoftx")
                        .font(DesignSystem.Typography.version)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer(minLength: 8)
                    Button(copiedBrewInstallCommand ? "已复制" : "复制") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("brew install --cask jimmyzxk/tap/macsoftx", forType: .string)
                        copiedBrewInstallCommand = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copiedBrewInstallCommand = false
                        }
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                }
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.vertical, 10)

            DSHairline(leadingInset: SettingsMetrics.rowPadding)

            HStack(spacing: 8) {
                Button {
                    NSWorkspace.shared.open(URL(string: "https://github.com/Jimmyzxk/MacSoftX")!)
                } label: {
                    Label("GitHub 仓库", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))

                Button {
                    NSWorkspace.shared.open(URL(string: "https://github.com/Jimmyzxk/MacSoftX/releases")!)
                } label: {
                    Label("更新日志", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))

                Button {
                    NSWorkspace.shared.open(URL(string: "https://github.com/Jimmyzxk/MacSoftX/issues")!)
                } label: {
                    Label("问题反馈", systemImage: "bubble.left")
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))

                Spacer(minLength: 0)
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.top, 10)

            Text("MIT 协议 · © 2026 Jimmyzxk")
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(DesignSystem.Colors.textTertiary)
                .padding(.horizontal, SettingsMetrics.rowPadding)
                .padding(.top, 6)
                .padding(.bottom, 12)
        }
    }

    @ViewBuilder
    private var selfUpdateStatusRow: some View {
        switch selfUpdate.state {
        case .idle:
            EmptyView()

        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.mini)
                Text("正在从 GitHub Releases 检查新版本…")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.bottom, 12)

        case .upToDate(let checkedAt):
            SettingsStatusLine(
                symbol: "checkmark.circle.fill",
                text: "已是最新版本（检查于 \(checkedAt.formatted(date: .omitted, time: .shortened))）",
                tint: DesignSystem.Colors.success
            )
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.bottom, 12)

        case .available(let release):
            let eligibility = SelfUpdateService.installEligibility()
            let isBrewManaged: Bool = {
                if case .homebrewCask = SelfUpdateService.detectInstallChannel() { return true }
                return false
            }()
            let canInstall: Bool = {
                if case .eligible = eligibility {
                    return isBrewManaged || release.sha256 != nil
                }
                return false
            }()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(Color.accentColor)
                    Text("发现新版本 v\(release.version)")
                        .font(DesignSystem.Typography.bodyBold)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if isBrewManaged {
                        DSBadge(neutral: "Homebrew 托管", dotColor: EcosystemTheme.color(for: "brew-cask"))
                            .fixedSize()
                    }
                }
                if case .unsupported(let reason) = eligibility {
                    SettingsStatusLine(symbol: "info.circle", text: reason, tint: DesignSystem.Colors.warning)
                } else if isBrewManaged {
                    Text("当前由 Homebrew 安装，将退出后执行 brew upgrade --cask \(SelfUpdateService.homebrewTapTarget) 并自动重启，避免版本记录不一致")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if release.sha256 == nil {
                    SettingsStatusLine(symbol: "exclamationmark.triangle.fill", text: "未检测到 SHA256 校验值，请前往 Release 页面手动下载", tint: DesignSystem.Colors.warning)
                } else {
                    Text("下载后自动校验 SHA256 与签名，完成后原子替换并重启应用")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button("查看说明") {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    Button(isBrewManaged ? "通过 Homebrew 更新" : "一键更新并重启") {
                        Task { await selfUpdate.downloadAndInstall(release, appState: appState) }
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .prominent))
                    .disabled(!canInstall || appState.isUpdatingAll)
                }
            }
            .padding(12)
            .dsTintedCard(Color.accentColor, cornerRadius: 10)
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.bottom, 12)

        case .downloading(let release, let progress):
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("正在下载 Macsoft X v\(release.version)…")
                        .font(DesignSystem.Typography.meta.weight(.medium))
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                    Spacer()
                    Text("\(Int(progress * 100))%")
                        .font(DesignSystem.Typography.version)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .monospacedDigit()
                }
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.bottom, 12)

        case .verifying(let release):
            HStack(spacing: 8) {
                ProgressView().controlSize(.mini)
                Text("正在校验 v\(release.version) 安装包 SHA256…")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.bottom, 12)

        case .installing(let release):
            let isBrewManaged: Bool = {
                if case .homebrewCask = SelfUpdateService.detectInstallChannel() { return true }
                return false
            }()
            HStack(alignment: .top, spacing: 8) {
                ProgressView().controlSize(.mini)
                    .padding(.top, 2)
                Text(isBrewManaged
                     ? "正在退出并通过 Homebrew 更新 v\(release.version)，完成后自动重启…"
                     : "正在校验签名并准备重启安装 v\(release.version)…")
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.bottom, 12)

        case .error(let message, let release):
            VStack(alignment: .leading, spacing: 6) {
                SettingsStatusLine(symbol: "exclamationmark.triangle.fill", text: message, tint: DesignSystem.Colors.error)
                HStack(spacing: 8) {
                    if let release {
                        Button("重试更新") {
                            Task { await selfUpdate.downloadAndInstall(release, appState: appState) }
                        }
                        .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                        Button("打开 Release 页面") {
                            NSWorkspace.shared.open(release.htmlURL)
                        }
                        .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    } else {
                        Button("重试检查") {
                            Task { await selfUpdate.checkForUpdates(silent: false) }
                        }
                        .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    }
                }
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.bottom, 12)
        }
    }

    // MARK: - 状态文案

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

// MARK: - 设置页组件

private enum SettingsMetrics {
    static let rowPadding: CGFloat = 14
}

/// 分组标题 + Quiet Glass 卡片
private struct SettingsSection<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(DesignSystem.Typography.sectionHeader)
                .foregroundStyle(DesignSystem.Colors.textSecondary)
                .labelStyle(SettingsHeaderLabelStyle())
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsCard(cornerRadius: 12)
        }
    }
}

private struct SettingsHeaderLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.textTertiary)
            configuration.title
        }
    }
}

/// 标题 / 说明在左，控件在右
private struct SettingsRow<Trailing: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, SettingsMetrics.rowPadding)
        .padding(.vertical, 12)
    }
}

private struct SettingsStatusLine: View {
    let symbol: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbol)
                .font(DesignSystem.Typography.meta)
                .foregroundStyle(tint)
            Text(text)
                .font(DesignSystem.Typography.meta.weight(.medium))
                .foregroundStyle(tint == DesignSystem.Colors.textSecondary || tint == DesignSystem.Colors.textTertiary ? DesignSystem.Colors.textSecondary : tint)
                .fixedSize(horizontal: false, vertical: true)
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
