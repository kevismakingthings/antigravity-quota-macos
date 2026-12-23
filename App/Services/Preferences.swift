import AntigravityQuotaCore
import SwiftUI

enum ThemeMode: String, CaseIterable, Identifiable {
    case auto, dark, light
    var id: String { rawValue }
    var label: String { ["auto": "Match system", "dark": "Dark", "light": "Light"][rawValue]! }
    var colorScheme: ColorScheme? { self == .auto ? nil : self == .dark ? .dark : .light }
}

@MainActor
final class Preferences: ObservableObject {
    @AppStorage("showJobs") var showJobs = true
    @AppStorage("showJobsInMenuBar") var showJobsInMenuBar = true
    @AppStorage("showMenuBarText") var showMenuBarText = true
    @AppStorage("showFloatingPill") var showFloatingPill = false
    @AppStorage("expandModels") var expandModels = true
    @AppStorage("themeMode") var themeMode = ThemeMode.auto
    @AppStorage("quotaNotifications") var quotaNotifications = true
    @AppStorage("jobNotifications") var jobNotifications = true
    @AppStorage("warnThreshold") var warnThreshold = 20
    @AppStorage("demoMode") var demoMode = false
    @AppStorage("demoScenario") var demoScenario = DemoScenario.pro
}
