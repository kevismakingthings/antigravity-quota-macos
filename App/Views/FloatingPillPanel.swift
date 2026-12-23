import AntigravityQuotaCore
import AntigravityQuotaUI
import SwiftUI

/// Optional always-on-top capsule. Drag it anywhere; its position is remembered.
@MainActor
final class FloatingPillPanel {
    private var panel: NSPanel?

    func setVisible(_ visible: Bool, coordinator: SyncCoordinator) {
        guard visible else { panel?.orderOut(nil); return }
        if panel == nil {
            let p = NSPanel(contentRect: .init(x: 0, y: 0, width: 160, height: 34), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.hidesOnDeactivate = false
            p.isMovableByWindowBackground = true
            let host = NSHostingController(rootView: PillView(coordinator: coordinator, preferences: coordinator.preferences))
            host.sizingOptions = .preferredContentSize
            p.contentViewController = host
            if !p.setFrameUsingName("FloatingPill"), let screen = NSScreen.main?.visibleFrame {
                p.setFrameTopLeftPoint(.init(x: screen.maxX - 220, y: screen.maxY - 16))
            }
            p.setFrameAutosaveName("FloatingPill")
            panel = p
        }
        panel?.orderFrontRegardless()
    }
}

private struct PillView: View {
    @ObservedObject var coordinator: SyncCoordinator
    @ObservedObject var preferences: Preferences
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let theme = Theme(preferences.themeMode.colorScheme ?? systemScheme)
        HStack(spacing: 7) {
            Spark().fill(theme.color(coordinator.vm.menuBarDot)).frame(width: 14, height: 14)
            Text(coordinator.vm.menuBarText).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(theme.text)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(theme.surface.opacity(0.94), in: Capsule())
        .overlay(Capsule().strokeBorder(theme.hairline))
        .fixedSize()
        .contextMenu {
            Button("Refresh") { coordinator.sync() }
            Button("Hide Floating Pill") { preferences.showFloatingPill = false }
        }
    }
}
