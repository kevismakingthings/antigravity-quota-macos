import AntigravityQuotaCore
import AntigravityQuotaUI
import Combine
import SwiftUI

@main
struct AntigravityQuotaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            PopoverView(coordinator: delegate.coordinator, preferences: delegate.preferences)
        } label: {
            MenuBarLabel(coordinator: delegate.coordinator, preferences: delegate.preferences)
        }
        .menuBarExtraStyle(.window)

        Settings { SettingsView(preferences: delegate.preferences, coordinator: delegate.coordinator) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let preferences = Preferences()
    lazy var coordinator = SyncCoordinator(preferences: preferences)
    private let pill = FloatingPillPanel()
    private var subscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--render-previews"), CommandLine.arguments.count > i + 1 {
            PreviewRenderer.render(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            exit(0)
        }
        NSApp.setActivationPolicy(.accessory)
        coordinator.start()
        pill.setVisible(preferences.showFloatingPill, coordinator: coordinator)
        subscription = preferences.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in
            guard let self else { return }
            pill.setVisible(preferences.showFloatingPill, coordinator: coordinator)
        }
    }
}

private struct PopoverView: View {
    @ObservedObject var coordinator: SyncCoordinator
    @ObservedObject var preferences: Preferences
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.openSettings) private var openSettings
    @State private var cardHeight: CGFloat = 480

    var body: some View {
        ScrollView {
            QuotaCardView(vm: coordinator.vm, showDetails: preferences.expandModels, showJobs: preferences.showJobs, isSyncing: coordinator.isSyncing,
                          actions: .init(refresh: coordinator.sync, toggleDetails: { preferences.expandModels.toggle() },
                                         setOverages: coordinator.setOverages, openSettings: { NSApp.activate(); openSettings() },
                                         quit: { NSApp.terminate(nil) }))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // Scroll rather than run off the bottom of a small screen.
        .frame(width: 360, height: min(cardHeight, (NSScreen.main?.visibleFrame.height ?? 800) - 20))
        .environment(\.colorScheme, preferences.themeMode.colorScheme ?? systemScheme)
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var coordinator: SyncCoordinator
    @ObservedObject var preferences: Preferences

    var body: some View {
        let vm = coordinator.vm
        Image(nsImage: Self.icon(vm.menuBarDot))
        if preferences.showMenuBarText { Text(vm.menuBarText) }
    }

    /// Tints with the menu bar normally; turns amber or red when quota or a job needs attention.
    private static func icon(_ tone: Tone) -> NSImage {
        let alert: NSColor? = tone == .danger ? .systemRed : tone == .warn ? .systemOrange : nil
        let image = NSImage(size: .init(width: 16, height: 16), flipped: true) { rect in
            (alert ?? .black).setFill()
            NSBezierPath(cgPath: Spark().path(in: rect).cgPath).fill()
            return true
        }
        image.isTemplate = alert == nil
        image.accessibilityDescription = "Antigravity quota"
        return image
    }
}
