import AntigravityQuotaCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var coordinator: SyncCoordinator

    var body: some View {
        TabView {
            DisplayTab(preferences: preferences).tabItem { Label("Display", systemImage: "macwindow") }
            AlertsTab(preferences: preferences).tabItem { Label("Jobs & Alerts", systemImage: "bell") }
            SetupTab(coordinator: coordinator).tabItem { Label("Setup", systemImage: "link") }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 420)
    }
}

private struct DisplayTab: View {
    @ObservedObject var preferences: Preferences
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Menu bar") {
                Toggle("Show quota text next to the icon", isOn: $preferences.showMenuBarText)
                Toggle("Show active job count", isOn: $preferences.showJobsInMenuBar)
                Toggle("Launch at login", isOn: $launchAtLogin).onChange(of: launchAtLogin) { _, on in
                    guard on != (SMAppService.mainApp.status == .enabled) else { return }
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginError = nil
                    } catch {
                        loginError = error.localizedDescription
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
            Section("Card") {
                Picker("Appearance", selection: $preferences.themeMode) { ForEach(ThemeMode.allCases) { Text($0.label).tag($0) } }
                Toggle("Show model groups", isOn: $preferences.expandModels)
                Toggle("Show floating pill on top of other windows", isOn: $preferences.showFloatingPill)
            }
        }
    }
}

private struct AlertsTab: View {
    @ObservedObject var preferences: Preferences
    var body: some View {
        Form {
            Section("Active jobs") {
                Toggle("Show running jobs", isOn: $preferences.showJobs)
                Toggle("Notify when a job finishes or needs input", isOn: $preferences.jobNotifications)
            }
            Section("Quota") {
                Toggle("Notify when quota is low or resets", isOn: $preferences.quotaNotifications)
                Stepper("Warn at \(preferences.warnThreshold)% or less", value: $preferences.warnThreshold, in: 5...50, step: 5)
            }
            Section("Demo mode") {
                Toggle("Show sample data instead of your quota", isOn: $preferences.demoMode)
                Picker("Plan", selection: $preferences.demoScenario) { ForEach(DemoScenario.allCases) { Text($0.label).tag($0) } }
                    .disabled(!preferences.demoMode)
            }
        }
    }
}

private struct SetupTab: View {
    @ObservedObject var coordinator: SyncCoordinator
    @State private var hooks = HookConfig.isInstalled()
    @State private var statusline = StatuslineConfig.isInstalled()
    @State private var agy: String?

    var body: some View {
        Form {
            Section("Antigravity CLI") {
                LabeledContent("agy", value: agy ?? "Not found")
            }
            Section {
                Toggle("Live job updates from Antigravity hooks", isOn: $hooks).onChange(of: hooks) { _, on in
                    guard on != HookConfig.isInstalled() else { return }
                    coordinator.attempt { try HookInstaller.setHooks(on) }
                    hooks = HookConfig.isInstalled()
                }
                Toggle("Live quota from the agy status line", isOn: $statusline).onChange(of: statusline) { _, on in
                    guard on != StatuslineConfig.isInstalled() else { return }
                    coordinator.attempt { try HookInstaller.setStatusline(on) }
                    statusline = StatuslineConfig.isInstalled()
                }
                if let error = coordinator.configError { Text(error).foregroundStyle(.red) }
            } header: {
                Text("Live updates")
            } footer: {
                Text("Optional. Without these, quota refreshes every 5 minutes and jobs are read from Antigravity's local transcripts. Turning them on edits ~/.gemini/config/hooks.json and ~/.gemini/antigravity-cli/settings.json; your other settings are kept and a backup is saved.")
            }
        }
        .task { agy = await AgyClient.locate()?.path }
    }
}
