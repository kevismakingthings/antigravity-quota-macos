import AntigravityQuotaCore
import Security
import WidgetKit

/// Mirrors state into the App Group for the widget. Does nothing in builds without that entitlement,
/// because touching the container unsigned makes macOS show a privacy prompt.
@MainActor
final class WidgetPublisher {
    let container: URL?
    private var published: WidgetSnapshot?
    private var lastReload = Date.distantPast
    private var needsReload = false

    init() {
        let groups = SecTaskCreateFromSelf(nil).flatMap {
            SecTaskCopyValueForEntitlement($0, "com.apple.security.application-groups" as CFString, nil) as? [String]
        }
        container = groups?.contains(WidgetShare.appGroup) == true ? WidgetShare.container : nil
    }

    func publish(_ snapshot: WidgetSnapshot) {
        guard let container else { return }
        if snapshot != published {
            try? FileStore.write(snapshot, to: WidgetShare.snapshotURL(in: container))
            published = snapshot
            needsReload = true
        }
        // WidgetKit budgets reloads, so batch rapid job updates.
        if needsReload, Date().timeIntervalSince(lastReload) > 30 {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetShare.kind)
            lastReload = Date()
            needsReload = false
        }
    }

    func takeRefreshRequest() -> Bool {
        guard let container else { return false }
        return (try? FileManager.default.removeItem(at: WidgetShare.refreshRequestURL(in: container))) != nil
    }
}
