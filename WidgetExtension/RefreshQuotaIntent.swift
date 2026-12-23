import AntigravityQuotaCore
import AppIntents

/// The sandboxed widget can't run `agy`, so it asks the menu bar app to sync.
struct RefreshQuotaIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh Antigravity Quota"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        WidgetShare.requestRefresh()
        return .result()
    }
}
