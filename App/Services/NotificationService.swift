import AntigravityQuotaCore
import UserNotifications

@MainActor
enum NotificationService {
    /// Asks for permission the first time there is something to say.
    static func post(_ events: [AlertEvent]) {
        // UserNotifications traps when the executable runs outside an app bundle.
        guard !events.isEmpty, Bundle.main.bundleIdentifier != nil else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            for event in events {
                let content = UNMutableNotificationContent()
                content.title = event.title
                content.body = event.body
                if event.kind != .jobDone { content.sound = .default }
                try? await center.add(UNNotificationRequest(identifier: event.id, content: content, trigger: nil))
            }
        }
    }
}
