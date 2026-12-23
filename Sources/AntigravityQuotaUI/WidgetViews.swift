import AntigravityQuotaCore
import SwiftUI

/// Widget content without WidgetKit types, so it can be previewed from the app.
public struct WidgetCard<Refresh: View>: View {
    @Environment(\.colorScheme) private var scheme
    var vm: ViewModel
    var isLarge: Bool
    var now: Date
    var refresh: Refresh

    public init(vm: ViewModel, isLarge: Bool, now: Date, @ViewBuilder refresh: () -> Refresh) {
        self.vm = vm; self.isLarge = isLarge; self.now = now; self.refresh = refresh()
    }

    public var body: some View {
        let theme = Theme(scheme)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Spark().fill(theme.color(.primary)).frame(width: 16, height: 16)
                Text("Antigravity").font(.system(size: 13, weight: .bold))
                Pill(text: vm.planName, foreground: theme.badgeText, background: theme.badge)
                Spacer(minLength: 0)
                refresh.foregroundStyle(theme.muted)
            }
            if vm.isByok || vm.isWorkspace {
                Text(vm.isByok ? "Gemini API Key Active" : vm.isPayg ? "Workspace AI Credits" : "Gemini Teams Quota").font(.system(size: 15, weight: .bold))
                Text(vm.isByok ? "Billed via Google AI Studio" : vm.workspaceCycle).foregroundStyle(theme.muted)
            } else if vm.shortWindow == nil && vm.weeklyWindow == nil {
                Text("Open Antigravity Quota to sync").foregroundStyle(theme.muted)
            } else {
                HStack(spacing: 14) {
                    if let w = vm.shortWindow { window("5-hour", w, .primary, theme) }
                    if let w = vm.weeklyWindow { window("Weekly", w, .good, theme) }
                }
            }
            if isLarge {
                if !vm.jobs.isEmpty { ActiveJobsView(jobs: vm.jobs, limit: 2) }
                if vm.jobs.count < 2 && !vm.isByok { ModelGroupsView(groups: Array(vm.modelGroups.prefix(vm.jobs.isEmpty ? 2 : 1))) }
            } else if let job = vm.jobs.first {
                HStack(spacing: 6) {
                    Dot(color: theme.color(job.isWaiting ? .warn : job.tone))
                    Text(vm.jobs.count > 1 ? "\(vm.jobs.count) jobs · \(job.currentStep)" : job.currentStep).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11)).foregroundStyle(theme.text)
    }

    private func window(_ label: String, _ w: ViewModel.Window, _ healthy: Tone, _ theme: Theme) -> some View {
        let tone = w.severity.tone(healthy: healthy)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).foregroundStyle(theme.muted)
                Spacer(minLength: 0)
                Text("\(w.percent)%").font(.system(size: 18, weight: .bold)).foregroundStyle(theme.color(tone))
            }
            Gauge(percent: Double(w.percent), tone: tone, height: 7)
            // The system keeps this countdown moving without waking the widget.
            Group {
                if let date = w.resetTime, date > now { Text("Resets in ") + Text(date, style: .relative) } else { Text(w.resetText) }
            }
            .foregroundStyle(theme.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}
