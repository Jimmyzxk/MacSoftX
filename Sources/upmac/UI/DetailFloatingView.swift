import SwiftUI
import AppKit

/// 独立「详情」窗口（兼容保留）：主窗口已改为右侧内联 Inspector，
/// 此窗口复用同一份 SoftwareInspectorView 内容，保证两处呈现与状态诚实性一致。
public struct DetailFloatingView: View {
    @ObservedObject public var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        Group {
            if let payload = appState.pendingDetail {
                SoftwareInspectorView(appState: appState, payload: payload, onClose: nil)
            } else {
                DSEmptyStateView(
                    style: .neutral(systemImage: "sidebar.right"),
                    title: "未选择软件",
                    subtitle: "在主窗口列表中点击任意软件，即可在右侧查看版本、命令与路径"
                ) {
                    EmptyView()
                }
                .background(DesignSystem.Colors.canvas)
            }
        }
        .frame(minWidth: 340, idealWidth: 360, maxWidth: 440, minHeight: 480, idealHeight: 560)
        .clipped()
        .onAppear(perform: recenter)
        .onChange(of: appState.pendingDetail) { _, _ in recenter() }
    }

    private func recenter() {
        DispatchQueue.main.async {
            if let window = NSApp.windows.first(where: { $0.title == "详情" }) {
                WindowManager.centerDetailWindowRelativeToMainWindow(detailWindow: window)
            }
        }
    }
}
