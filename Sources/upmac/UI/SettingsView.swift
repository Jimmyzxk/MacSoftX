import SwiftUI
import AppKit
import ServiceManagement

/// 设置窗口（Quiet Glass 分组卡片）
/// 严格遵循 docs/08 §6.5 交互完整性：只包含 100% 真实实现的功能，禁止假开关；
/// 不可用或受限的状态一律就地说明原因。
public struct SettingsView: View {
    @ObservedObject private var appearanceManager = AppearanceManager.shared
    @ObservedObject private var languageManager = LanguageManager.shared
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
                if let error = appState.persistenceError ?? appearanceManager.saveError ?? languageManager.saveError {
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
        .alert(L10n.tr("settings.mas.alert.title"), isPresented: $masInstaller.showConfirmDialog) {
            Button(L10n.tr("settings.mas.alert.start")) {
                Task {
                    await masInstaller.runInstall(appState: appState)
                }
            }
            Button(L10n.tr("common.cancel"), role: .cancel) {}
        } message: {
            Text(L10n.tr("settings.mas.alert.message"))
        }
        .alert(L10n.tr("settings.mas.alert.status_title"), isPresented: Binding(
            get: { masInstaller.errorMessage != nil || masInstaller.successMessage != nil },
            set: { _ in
                masInstaller.errorMessage = nil
                masInstaller.successMessage = nil
            }
        )) {
            Button(L10n.tr("common.ok")) {}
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
        SettingsSection(title: L10n.tr("settings.section.appearance"), systemImage: "circle.lefthalf.filled") {
            SettingsRow(title: L10n.tr("settings.appearance.title"), subtitle: L10n.tr("settings.appearance.subtitle")) {
                Picker(L10n.tr("settings.appearance.title"), selection: $appearanceManager.appearance) {
                    ForEach(AppAppearance.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            DSHairline(leadingInset: SettingsMetrics.rowPadding)
            SettingsRow(title: L10n.tr("settings.language.title"), subtitle: L10n.tr("settings.language.subtitle")) {
                Picker(L10n.tr("settings.language.title"), selection: $languageManager.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private var launchSection: some View {
        SettingsSection(title: L10n.tr("settings.section.launch"), systemImage: "power") {
            SettingsRow(title: L10n.tr("settings.launch.title"), subtitle: nil) {
                Toggle(L10n.tr("settings.launch.title"), isOn: Binding(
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
        SettingsSection(title: L10n.tr("settings.section.scan"), systemImage: "clock.arrow.circlepath") {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.tr("settings.scan.frequency"))
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                Picker(L10n.tr("settings.scan.frequency"), selection: Binding(
                    get: { appState.scanIntervalMinutes },
                    set: { appState.updateScanInterval(minutes: $0) }
                )) {
                    Text(L10n.tr("settings.scan.interval.off")).tag(0)
                    Text(L10n.tr("settings.scan.interval.1h")).tag(60)
                    Text(L10n.tr("settings.scan.interval.6h")).tag(360)
                    Text(L10n.tr("settings.scan.interval.12h")).tag(720)
                    Text(L10n.tr("settings.scan.interval.daily")).tag(1440)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                Text(L10n.tr("settings.scan.hint"))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
            }
            .padding(SettingsMetrics.rowPadding)
        }
    }

    private var scanScopeSection: some View {
        SettingsSection(title: L10n.tr("settings.section.scope"), systemImage: "folder") {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.tr("settings.scope.description"))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let error = extraDirsHelper.errorMessage {
                    SettingsStatusLine(symbol: "exclamationmark.triangle.fill", text: error, tint: DesignSystem.Colors.error)
                }

                if extraDirsHelper.extraScanDirs.isEmpty {
                    Text(L10n.tr("settings.scope.empty"))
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
                                .help(L10n.tr("settings.scope.remove.help"))
                                .accessibilityLabel(L10n.format("settings.scope.remove.a11y", dir))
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
                    Text(L10n.tr("settings.scope.hint"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                    Spacer()
                    Button {
                        selectFolder()
                    } label: {
                        Label(L10n.tr("settings.scope.add"), systemImage: "plus")
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                }
            }
            .padding(SettingsMetrics.rowPadding)
        }
    }

    private var notificationSection: some View {
        SettingsSection(title: L10n.tr("settings.section.notifications"), systemImage: "bell.badge") {
            SettingsRow(title: L10n.tr("settings.notifications.title"), subtitle: L10n.tr("settings.notifications.subtitle")) {
                Toggle(L10n.tr("settings.notifications.title"), isOn: Binding(
                    get: { appState.notificationsEnabled },
                    set: { appState.updateNotificationsEnabled($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            }
            DSHairline(leadingInset: SettingsMetrics.rowPadding)
            HStack(spacing: 8) {
                Text(L10n.tr("settings.notifications.permission"))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                SettingsStatusLine(symbol: notificationStatusIcon, text: notificationStatusText, tint: notificationStatusColor)
                Spacer()
                if appState.notificationAuthStatus == .denied {
                    Button(L10n.tr("settings.notifications.open_system")) {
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
        SettingsSection(title: L10n.tr("settings.section.mas"), systemImage: "shippingbox") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "app.badge.checkmark")
                        .font(.system(size: 16))
                        .foregroundStyle(DesignSystem.Colors.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("settings.mas.missing_title"))
                            .font(DesignSystem.Typography.bodyMedium)
                            .foregroundStyle(DesignSystem.Colors.textPrimary)
                        Text(L10n.tr("settings.mas.missing_sub"))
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
                    Button(copiedMasCommand ? L10n.tr("common.copied") : L10n.tr("common.copy_command")) {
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
                                Text(L10n.tr("common.installing"))
                            }
                        } else {
                            Text(L10n.tr("scan.mas.install_button"))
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
        SettingsSection(title: L10n.tr("settings.section.about"), systemImage: "info.circle") {
            HStack(spacing: 14) {
                BrandAppIconView(size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    BrandWordmark(fontSize: 16)
                    Text(L10n.format("settings.about.subtitle", AppVersion.short))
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
                            Text(L10n.tr("settings.about.checking"))
                        }
                    } else {
                        Text(L10n.tr("common.check_updates"))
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
                    Button(copiedBrewInstallCommand ? L10n.tr("common.copied") : L10n.tr("common.copy")) {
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
                    Label(L10n.tr("settings.about.github"), systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))

                Button {
                    NSWorkspace.shared.open(URL(string: "https://github.com/Jimmyzxk/MacSoftX/releases")!)
                } label: {
                    Label(L10n.tr("settings.about.changelog"), systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))

                Button {
                    NSWorkspace.shared.open(URL(string: "https://github.com/Jimmyzxk/MacSoftX/issues")!)
                } label: {
                    Label(L10n.tr("settings.about.issues"), systemImage: "bubble.left")
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))

                Spacer(minLength: 0)
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.top, 10)

            Text(L10n.tr("settings.about.license"))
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
                Text(L10n.tr("settings.update.checking_remote"))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
            }
            .padding(.horizontal, SettingsMetrics.rowPadding)
            .padding(.bottom, 12)

        case .upToDate(let checkedAt):
            SettingsStatusLine(
                symbol: "checkmark.circle.fill",
                text: L10n.format("settings.update.up_to_date", L10n.formatShortTime(checkedAt)),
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
                    Text(L10n.format("settings.update.found", release.version))
                        .font(DesignSystem.Typography.bodyBold)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if isBrewManaged {
                        DSBadge(neutral: L10n.tr("settings.update.brew_managed"), dotColor: EcosystemTheme.color(for: "brew-cask"))
                            .fixedSize()
                    }
                }
                if case .unsupported(let reason) = eligibility {
                    SettingsStatusLine(symbol: "info.circle", text: reason, tint: DesignSystem.Colors.warning)
                } else if isBrewManaged {
                    Text(L10n.format("settings.update.brew_note", SelfUpdateService.homebrewTapTarget))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if release.sha256 == nil {
                    SettingsStatusLine(symbol: "exclamationmark.triangle.fill", text: L10n.tr("settings.update.no_sha"), tint: DesignSystem.Colors.warning)
                } else {
                    Text(L10n.tr("settings.update.dmg_note"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button(L10n.tr("settings.update.notes")) {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    Button(isBrewManaged ? L10n.tr("settings.update.action.brew") : L10n.tr("settings.update.action.dmg")) {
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
                    Text(L10n.format("settings.update.downloading", release.version))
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
                Text(L10n.format("settings.update.verifying", release.version))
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
                     ? L10n.format("settings.update.installing.brew", release.version)
                     : L10n.format("settings.update.installing.dmg", release.version))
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
                        Button(L10n.tr("settings.update.retry")) {
                            Task { await selfUpdate.downloadAndInstall(release, appState: appState) }
                        }
                        .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                        Button(L10n.tr("settings.update.open_release")) {
                            NSWorkspace.shared.open(release.htmlURL)
                        }
                        .buttonStyle(DSCapsuleButtonStyle(kind: .secondary))
                    } else {
                        Button(L10n.tr("settings.update.retry_check")) {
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
        case .authorized: return L10n.tr("settings.notifications.auth.authorized")
        case .denied: return L10n.tr("settings.notifications.auth.denied")
        case .notDetermined: return L10n.tr("settings.notifications.auth.not_determined")
        case .provisional: return L10n.tr("settings.notifications.auth.provisional")
        case .ephemeral: return L10n.tr("settings.notifications.auth.ephemeral")
        @unknown default: return L10n.tr("settings.notifications.auth.unknown")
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
        panel.prompt = L10n.tr("settings.scope.panel.prompt")
        panel.message = L10n.tr("settings.scope.panel.message")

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
            statusText = L10n.tr("settings.launch.enabled")
            statusColor = DesignSystem.Colors.success
            statusIcon = "checkmark.circle.fill"
        case .notRegistered:
            isEnabled = false
            statusText = L10n.tr("settings.launch.disabled")
            statusColor = DesignSystem.Colors.textSecondary
            statusIcon = "minus.circle"
        case .requiresApproval:
            isEnabled = false
            statusText = L10n.tr("settings.launch.approval")
            statusColor = DesignSystem.Colors.warning
            statusIcon = "exclamationmark.triangle.fill"
        case .notFound:
            isEnabled = false
            statusText = L10n.tr("settings.launch.no_bundle")
            statusColor = DesignSystem.Colors.textTertiary
            statusIcon = "questionmark.circle"
        @unknown default:
            isEnabled = false
            statusText = L10n.tr("settings.launch.unknown")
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
            errorMessage = L10n.format("settings.launch.failed", error.localizedDescription)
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
            errorMessage = L10n.format("settings.scope.save_failed", error.localizedDescription)
            loadDirs()
        }
    }
}
