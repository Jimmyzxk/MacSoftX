import SwiftUI
import AppKit

/// 卸载清理计划弹窗（展示本体与散落文件、按目录分组勾选、二次确认移入废纸篓、展示执行结果）
public struct UninstallPlanSheet: View {
    let item: InventoryItem
    let onCompleted: () -> Void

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
                Text(executionResult == nil ? "清理计划" : "卸载结果")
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
                .accessibilityLabel("关闭")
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
                    Text("正在扫描散落残留文件…")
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
                Text("无法生成清理计划")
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
        .alert(isManagedItem ? "确认卸载？" : "确认移入废纸篓？", isPresented: $showConfirmAlert) {
            Button(isManagedItem ? "卸载" : "移入废纸篓", role: .destructive) {
                performUninstall()
            }
            Button("取消", role: .cancel) {}
        } message: {
            if isManagedItem {
                Text("软件将由包管理器卸载，能否恢复取决于包管理器。只有勾选的散落文件会移入废纸篓。")
            } else if let p = plan {
                Text("将把已选的 \(p.selectedFilesCount) 项文件（共 \(p.formattedTotalSelectedSize)）移入废纸篓。\n您可以随时在 macOS 废纸篓中还原。")
            } else {
                Text("确认继续？")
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

                        Text(item.sourceDisplayName)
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
                    Text("将执行 \(plan.method.displayCommand)")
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
                    Text("文件清理：选定文件将安全移入废纸篓（非硬删除，可随时放回）")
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
                    title: "未发现散落文件，仅移除应用本体",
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
                                        Text(category.rawValue)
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
                    Text("已选 \(plan.selectedFilesCount) 项 · 共 \(plan.formattedTotalSelectedSize)")
                        .font(DesignSystem.Typography.bodyBold)
                        .monospacedDigit()
                        .foregroundStyle(DesignSystem.Colors.textPrimary)

                    Text(isManagedItem ? "软件由包管理器卸载，散落文件移入废纸篓" : "所选文件将移入废纸篓")
                        .font(DesignSystem.Typography.meta)
                        .foregroundStyle(DesignSystem.Colors.textTertiary)
                }

                Spacer()

                Button("取消") {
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
                        Text(isManagedItem ? "确认卸载" : "移入废纸篓")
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
            title: plan.isAppleProtected ? "受系统保护的核心应用" : "暂不支持自动卸载",
            subtitle: plan.warningMessage ?? "Apple 系统应用禁止卸载"
        ) {
            Button("关闭") {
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
            title: result.isSuccess ? "卸载完成" : "卸载未完全成功",
            subtitle: result.message
        ) {
            VStack(spacing: DesignSystem.Spacing.m) {
                if result.totalFreedBytes > 0 {
                    DSBadge("已移入废纸篓，共 \(result.formattedFreedSize)", color: DesignSystem.Colors.accent)
                }

                if !result.failedPaths.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("未能移入废纸篓的文件：")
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

                Button("完成") {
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
