import SwiftUI
import AppKit

/// 卸载清理计划弹窗（展示本体与散落文件、按目录分组勾选、二次确认移入废纸篓、展示执行结果）
public struct UninstallPlanSheet: View {
    let item: InventoryItem
    let onCompleted: () -> Void

    @ObservedObject private var languageManager = LanguageManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var plan: UninstallPlan? = nil
    @State private var isGenerating: Bool = true
    @State private var isExecuting: Bool = false
    @State private var executionResult: UninstallResult? = nil
    @State private var executionError: String? = nil
    @State private var showConfirmAlert: Bool = false

    public init(item: InventoryItem, onCompleted: @escaping () -> Void) {
        self.item = item
        self.onCompleted = onCompleted
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 顶栏
            HStack {
                Text(executionResult == nil ? L10n.tr("uninstall.sheet.plan_title") : L10n.tr("uninstall.sheet.result_title"))
                    .font(DesignSystem.Typography.headline)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isExecuting)
                .accessibilityLabel(L10n.tr("common.close"))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(DesignSystem.Colors.inspector)
            .overlay(alignment: .bottom) { DSHairline() }

            // 主体区域
            if isGenerating {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.regular)
                    Text(L10n.tr("uninstall.sheet.scanning"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let result = executionResult {
                resultView(result)
            } else if let currentPlan = plan {
                if currentPlan.isAppleProtected || currentPlan.method.unavailableReason != nil {
                    appleProtectedView(currentPlan)
                } else {
                    planContentView(currentPlan)
                }
            } else {
                Text(L10n.tr("uninstall.sheet.failed_plan"))
                    .font(DesignSystem.Typography.meta)
                    .foregroundStyle(DesignSystem.Colors.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 560, height: 520)
        .background(DesignSystem.Colors.canvas)
        .task {
            let generated = await Task.detached(priority: .userInitiated) { [item] in
                UninstallService.shared.generatePlan(for: item)
            }.value
            self.plan = generated
            self.isGenerating = false
        }
        .alert(isManagedItem ? L10n.tr("uninstall.alert.title.managed") : L10n.tr("uninstall.alert.title.trash"), isPresented: $showConfirmAlert) {
            Button(isManagedItem ? L10n.tr("common.uninstall") : L10n.tr("common.move_to_trash"), role: .destructive) {
                performUninstall()
            }
            Button(L10n.tr("common.cancel"), role: .cancel) {}
        } message: {
            if isManagedItem {
                Text(L10n.tr("uninstall.alert.msg.managed"))
            } else if let p = plan {
                Text(L10n.format("uninstall.alert.msg.trash", p.selectedFilesCount, p.formattedTotalSelectedSize))
            } else {
                Text(L10n.tr("uninstall.alert.confirm_q"))
            }
        }
    }

    // MARK: - 计划内容视图
    @ViewBuilder
    private func planContentView(_ plan: UninstallPlan) -> some View {
        VStack(spacing: 0) {
            // 目标软件头部信息卡
            HStack(spacing: 12) {
                AppIconView(
                    name: item.name,
                    softwareKind: item.kind,
                    sourceId: item.sourceId,
                    path: item.path,
                    size: 40
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(DesignSystem.Typography.headline)
                            .foregroundStyle(DesignSystem.Colors.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Text(item.version)
                            .font(DesignSystem.Typography.version)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, DesignSystem.RowMetrics.badgeHorizontalPadding)
                            .padding(.vertical, DesignSystem.RowMetrics.badgeVerticalPadding)
                            .background(DesignSystem.Colors.subtleFill, in: RoundedRectangle(cornerRadius: DesignSystem.RowMetrics.badgeCornerRadius))
                    }

                    HStack(spacing: 4) {
                        Circle()
                            .fill(EcosystemTheme.color(for: item.sourceId))
                            .frame(width: DesignSystem.Spacing.dotSize, height: DesignSystem.Spacing.dotSize)

                        Text(item.localizedSourceDisplayName)
                            .font(DesignSystem.Typography.meta)
                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if let path = item.path {
                            Text("·")
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.textTertiary)
                            Text(path)
                                .font(DesignSystem.Typography.meta)
                                .foregroundStyle(DesignSystem.Colors.textTertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .dsCard(cornerRadius: 12)
            .padding(.horizontal, 20)
            .padding(.top, 14)

            // 卸载方式提示条（去工程黑话「受管」，直接用包管理器名称表达）
            HStack(spacing: DesignSystem.Spacing.s) {
                switch plan.method {
                case .packageManager(_, _, let provider):
                    Image(systemName: "terminal.fill")
                        .foregroundStyle(DesignSystem.Colors.accent)
                        .font(DesignSystem.Typography.meta)
                    Text(L10n.format("uninstall.sheet.will_run", plan.method.displayCommand))
                        .font(DesignSystem.Typography.version)
                        .foregroundStyle(DesignSystem.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    DSBadge(provider, color: DesignSystem.Colors.accent)

                case .unsupported(let reason): Text(reason)
                case .fileTrash:
                    Image(systemName: "trash.fill")
                        .foregroundStyle(DesignSystem.Colors.warning)
                        .font(DesignSystem.Typography.meta)
                    Text(L10n.tr("uninstall.sheet.trash_note"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textSecondary)
                    Spacer()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .dsTintedCard(methodTint(plan.method), cornerRadius: 10)
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 4)

            // 散落文件列表 / 无散落文件提示
            if !plan.hasScatteredFiles {
                DSEmptyStateView(
                    style: .success(systemImage: "checkmark"),
                    title: L10n.tr("uninstall.sheet.no_scattered"),
                    subtitle: plan.appPath
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(ScatteredFileCategory.allCases, id: \.self) { category in
                            let catFiles = plan.files.filter { $0.category == category }
                            if !catFiles.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Text(category.displayName)
                                            .font(DesignSystem.Typography.meta.weight(.semibold))
                                            .foregroundStyle(DesignSystem.Colors.textSecondary)
                                        Text("\(catFiles.filter(\.isSelected).count)/\(catFiles.count)")
                                            .font(DesignSystem.Typography.version)
                                            .monospacedDigit()
                                            .foregroundStyle(DesignSystem.Colors.textTertiary)

                                        Spacer()

                                        let catSize = catFiles.reduce(0) { $0 + $1.sizeInBytes }
                                        Text(ByteCountFormatter.string(fromByteCount: catSize, countStyle: .file))
                                            .font(DesignSystem.Typography.version)
                                            .monospacedDigit()
                                            .foregroundStyle(DesignSystem.Colors.textTertiary)
                                    }
                                    .padding(.horizontal, 4)

                                    VStack(spacing: 0) {
                                        ForEach(Array(catFiles.enumerated()), id: \.element.id) { index, file in
                                            if index > 0 { DSHairline(leadingInset: 36) }
                                            fileRow(file)
                                        }
                                    }
                                    .dsCard(cornerRadius: 10)
                                }
                                .padding(.horizontal, 20)
                            }
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 16)
                }
            }

            // 底部操作确认栏
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.format("cleanup.selected_summary", plan.selectedFilesCount, plan.formattedTotalSelectedSize))
                        .font(DesignSystem.Typography.bodyBold)
                        .monospacedDigit()
                        .foregroundStyle(DesignSystem.Colors.textPrimary)

                    Text(isManagedItem ? L10n.tr("uninstall.sheet.footer.managed") : L10n.tr("uninstall.sheet.footer.trash"))
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                }

                Spacer()

                Button(L10n.tr("common.cancel")) {
                    dismiss()
                }
                .buttonStyle(DSCapsuleButtonStyle(kind: .secondary, compact: false))
                .keyboardShortcut(.cancelAction)

                Button {
                    showConfirmAlert = true
                } label: {
                    if isExecuting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text(isManagedItem ? L10n.tr("uninstall.sheet.confirm_uninstall") : L10n.tr("common.move_to_trash"))
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignSystem.Colors.error)
                .controlSize(.large)
                .disabled(isExecuting || plan.selectedFilesCount == 0 && !isManagedItem)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(DesignSystem.Colors.inspector)
            .overlay(alignment: .top) { DSHairline() }
        }
    }

    private func methodTint(_ method: UninstallMethod) -> Color {
        switch method {
        case .packageManager: return DesignSystem.Colors.accent
        case .fileTrash: return DesignSystem.Colors.warning
        case .unsupported: return DesignSystem.Colors.textSecondary
        }
    }

    private var isManagedItem: Bool {
        if let p = plan, case .packageManager = p.method {
            return true
        }
        return false
    }

    // 单个文件勾选行
    @ViewBuilder
    private func fileRow(_ file: ScatteredFileItem) -> some View {
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { file.isSelected },
                set: { newValue in
                    if var current = plan, let idx = current.files.firstIndex(where: { $0.id == file.id }) {
                        current.files[idx].isSelected = newValue
                        plan = current
                    }
                }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .font(DesignSystem.Typography.bodyMedium)
                    .foregroundStyle(DesignSystem.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(file.path)
                    .font(DesignSystem.Typography.version)
                    .foregroundStyle(DesignSystem.Colors.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            Text(file.formattedSize)
                .font(DesignSystem.Typography.version)
                .monospacedDigit()
                .foregroundStyle(DesignSystem.Colors.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .opacity(file.isSelected ? 1 : 0.62)
    }

    // MARK: - 苹果系统应用保护视图
    @ViewBuilder
    private func appleProtectedView(_ plan: UninstallPlan) -> some View {
        DSEmptyStateView(
            style: .error(systemImage: "lock.shield.fill"),
            title: plan.isAppleProtected ? L10n.tr("uninstall.sheet.protected_title") : L10n.tr("uninstall.sheet.unsupported_title"),
            subtitle: plan.warningMessage ?? L10n.tr("uninstall.sheet.apple_default")
        ) {
            Button(L10n.tr("common.close")) {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .padding(.top, DesignSystem.Spacing.s)
        }
    }

    // MARK: - 执行结果视图
    @ViewBuilder
    private func resultView(_ result: UninstallResult) -> some View {
        DSEmptyStateView(
            style: result.isSuccess ? .success(systemImage: "checkmark") : .warning(systemImage: "exclamationmark.triangle.fill"),
            title: result.isSuccess ? L10n.tr("uninstall.sheet.result_ok") : L10n.tr("uninstall.sheet.result_partial"),
            subtitle: result.message
        ) {
            VStack(spacing: DesignSystem.Spacing.m) {
                if result.totalFreedBytes > 0 {
                    DSBadge(L10n.format("uninstall.sheet.trashed_badge", result.formattedFreedSize), color: DesignSystem.Colors.accent)
                }

                if !result.failedPaths.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.tr("uninstall.sheet.failed_files"))
                            .font(DesignSystem.Typography.meta.weight(.semibold))
                            .foregroundStyle(DesignSystem.Colors.warning)

                        ForEach(Array(result.failedPaths.keys.prefix(3)), id: \.self) { path in
                            Text(path)
                                .font(DesignSystem.Typography.version)
                                .foregroundStyle(DesignSystem.Colors.textTertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: 380, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                            .fill(DesignSystem.Colors.cardBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.tile)
                            .strokeBorder(DesignSystem.Colors.hairline, lineWidth: 0.5)
                    )
                }

                Button(L10n.tr("common.done")) {
                    dismiss()
                    onCompleted()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .padding(.top, DesignSystem.Spacing.xs)
            }
        }
    }

    // 执行卸载
    private func performUninstall() {
        guard !isExecuting else { return }
        guard let p = plan else { return }
        isExecuting = true
        executionError = nil

        Task {
            do {
                let res = try await UninstallService.shared.executePlan(p)
                await MainActor.run {
                    self.executionResult = res
                    self.isExecuting = false
                }
            } catch {
                await MainActor.run {
                    self.executionError = error.localizedDescription
                    self.executionResult = UninstallResult(
                        targetName: p.targetItem.name,
                        isSuccess: false,
                        trashedPaths: [],
                        failedPaths: [:],
                        message: error.localizedDescription,
                        totalFreedBytes: 0
                    )
                    self.isExecuting = false
                }
            }
        }
    }
}
