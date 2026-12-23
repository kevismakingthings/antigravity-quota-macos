import AntigravityQuotaCore
import SwiftUI

public struct CardActions {
    public var refresh: () -> Void
    public var toggleDetails: () -> Void
    public var setOverages: (Bool) -> Void
    public var openSettings: () -> Void
    public var quit: (() -> Void)?
    public init(refresh: @escaping () -> Void = {}, toggleDetails: @escaping () -> Void = {},
                setOverages: @escaping (Bool) -> Void = { _ in }, openSettings: @escaping () -> Void = {}, quit: (() -> Void)? = nil) {
        self.refresh = refresh; self.toggleDetails = toggleDetails; self.setOverages = setOverages; self.openSettings = openSettings; self.quit = quit
    }
}

public struct QuotaCardView: View {
    @Environment(\.colorScheme) private var scheme
    var vm: ViewModel
    var showDetails: Bool
    var showJobs: Bool
    var isSyncing: Bool
    var actions: CardActions

    public init(vm: ViewModel, showDetails: Bool, showJobs: Bool = true, isSyncing: Bool = false, actions: CardActions = .init()) {
        self.vm = vm; self.showDetails = showDetails; self.showJobs = showJobs; self.isSyncing = isSyncing; self.actions = actions
    }

    private var theme: Theme { Theme(scheme) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let alert = vm.alert { banner(alert) }
            HeroView(vm: vm)
            if showJobs && !vm.jobs.isEmpty { ActiveJobsView(jobs: vm.jobs) }
            if showDetails && !vm.modelGroups.isEmpty { ModelGroupsView(groups: vm.modelGroups) }
            if vm.credits.visible { credits }
            footer
        }
        .font(.system(size: 12))
        .foregroundStyle(theme.text)
        .padding(18)
        .frame(width: 360)
        .background(theme.surface)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Spark().fill(theme.color(.primary)).frame(width: 18, height: 18).frame(width: 36, height: 36)
                .background(theme.badge, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text("Antigravity").font(.system(size: 14, weight: .bold)).fixedSize()
                    Pill(text: vm.planName, foreground: theme.badgeText, background: theme.badge)
                }
                if !vm.email.isEmpty { Text(vm.email).foregroundStyle(theme.muted).lineLimit(1) }
            }
            Spacer(minLength: 0)
            iconButton("arrow.clockwise", "Refresh quota", active: isSyncing, action: actions.refresh).disabled(isSyncing)
            if !vm.modelGroups.isEmpty {
                iconButton(showDetails ? "chevron.down" : "chevron.right", showDetails ? "Hide model groups" : "Show model groups", action: actions.toggleDetails)
            }
        }
    }

    private func iconButton(_ symbol: String, _ label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? theme.color(.primary) : theme.muted)
                .frame(width: 30, height: 30).background(active ? theme.badge : theme.iconButton, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }

    private func banner(_ alert: ViewModel.Alert) -> some View {
        let tone: Tone = alert.tone == .danger ? .danger : alert.tone == .warn ? .warn : .primary
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: tone == .primary ? "info.circle.fill" : "exclamationmark.triangle.fill")
            Text(alert.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(theme.color(tone))
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(theme.fill(tone), in: RoundedRectangle(cornerRadius: 16))
    }

    private var credits: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(vm.credits.title).font(.system(size: 13, weight: .semibold))
                    if vm.credits.toggleable, let b = vm.credits.balanceLabel { Pill(text: b, foreground: theme.text, background: theme.creditPill) }
                }
                Text(vm.credits.subtitle).foregroundStyle(theme.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            if vm.credits.toggleable {
                let on = vm.credits.enabled
                Button { actions.setOverages(!on) } label: {
                    Capsule().fill(on ? theme.color(.primary) : theme.switchOff).frame(width: 42, height: 24)
                        .overlay(alignment: on ? .trailing : .leading) {
                            Circle().fill(theme.isDark ? (on ? Color(hex: 0x062E6F) : theme.muted) : .white).frame(width: 18, height: 18).padding(3)
                        }
                }
                .buttonStyle(.plain).accessibilityLabel("AI Credit overages").accessibilityValue(on ? "On" : "Off")
            } else if let b = vm.credits.balanceLabel {
                Pill(text: b, foreground: theme.color(.good), background: theme.fill(.good))
            }
        }
        .modifier(Tile(theme: theme))
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Dot(color: theme.color(vm.status == .error ? .danger : vm.status == .stale ? .warn : vm.severity.tone(healthy: .good)))
            Text(isSyncing ? "Running agy usage…" : vm.syncFooter).foregroundStyle(theme.muted).lineLimit(1)
            Spacer(minLength: 0)
            Button("Settings", action: actions.openSettings).buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(theme.color(.primary))
            if let quit = actions.quit { Button("Quit", action: quit).buttonStyle(.plain).foregroundStyle(theme.muted) }
        }
        .padding(.horizontal, 2)
    }
}

struct HeroView: View {
    @Environment(\.colorScheme) private var scheme
    var vm: ViewModel

    var body: some View {
        let theme = Theme(scheme)
        VStack(alignment: .leading, spacing: 9) {
            if vm.isByok {
                title("Gemini API Key Active", chip: "BYOK", theme)
                note("Billed via Google AI Studio. Local requests use your Gemini API key and don't draw from your Antigravity plan quota.", theme)
            } else if vm.isWorkspace {
                Text("Workspace Entitlement").foregroundStyle(theme.muted)
                title(vm.isPayg ? "Workspace AI Credits" : "Gemini Teams Quota", chip: vm.isPayg ? "PAYG" : "Active Seat", theme)
                note(vm.workspaceNote, theme)
                theme.hairline.frame(height: 1)
                note(vm.workspaceCycle, theme)
            } else if let main = vm.shortWindow ?? vm.weeklyWindow {
                let tone = main.severity.tone(healthy: .primary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(vm.shortWindow == nil ? "Weekly limit" : "5-hour window").foregroundStyle(theme.muted)
                    Spacer()
                    Text("\(main.percent)%").font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(theme.color(tone))
                    Text("left").foregroundStyle(theme.muted)
                }
                Gauge(percent: Double(main.percent), tone: tone, height: 10)
                Row(left: Text(main.resetText).fontWeight(.semibold), right: Text(main.resetDateText).foregroundStyle(theme.muted))
                if vm.shortWindow != nil, let week = vm.weeklyWindow {
                    theme.hairline.frame(height: 1).padding(.vertical, 3)
                    Row(left: Text("Weekly rate limit").foregroundStyle(theme.muted), right: Text("\(week.percent)% left").fontWeight(.semibold))
                    Gauge(percent: Double(week.percent), tone: week.severity.tone(healthy: .good), height: 6)
                    Row(left: Text(week.resetText).foregroundStyle(theme.muted), right: Text(week.resetDateText).foregroundStyle(theme.muted))
                }
            } else {
                Text("Waiting for quota data…").font(.system(size: 15, weight: .bold))
                note("Click Refresh, or turn on Demo Mode in Settings to preview.", theme)
            }
        }
        .padding(.vertical, 4)
        .modifier(Tile(theme: theme, radius: 20))
    }

    private func title(_ text: String, chip: String, _ theme: Theme) -> some View {
        HStack {
            Text(text).font(.system(size: 15, weight: .bold))
            Spacer()
            Pill(text: chip, foreground: theme.color(.good), background: theme.fill(.good))
        }
    }

    private func note(_ text: String, _ theme: Theme) -> some View {
        Text(text).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
    }
}

struct SectionHeading: View {
    @Environment(\.colorScheme) private var scheme
    var left: String
    var right: String
    var body: some View { Row(left: Text(left), right: Text(right)).foregroundStyle(Theme(scheme).muted).padding(.horizontal, 4) }
}

struct ActiveJobsView: View {
    @Environment(\.colorScheme) private var scheme
    var jobs: [JobTile]
    var limit = 4

    var body: some View {
        let theme = Theme(scheme)
        let waiting = jobs.filter(\.isWaiting).count
        let running = jobs.count - waiting
        VStack(alignment: .leading, spacing: 7) {
            SectionHeading(left: "Active Jobs", right: [waiting > 0 ? "\(waiting) waiting" : nil, running > 0 ? "\(running) running" : nil].compactMap { $0 }.joined(separator: " · "))
            ForEach(jobs.prefix(limit)) { job in
                let tone: Tone = job.isWaiting ? .warn : job.tone
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(job.environmentLabel).font(.system(size: 10, weight: .bold)).foregroundStyle(theme.color(job.tone))
                            .padding(.horizontal, 7).padding(.vertical, 2).background(theme.fill(job.tone), in: Capsule()).fixedSize()
                        Text(job.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(job.stepBadge).foregroundStyle(job.isWaiting ? theme.color(.warn) : theme.muted).fixedSize()
                    }
                    HStack(spacing: 7) {
                        Dot(color: theme.color(tone))
                        Text(job.currentStep).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(job.elapsed).foregroundStyle(theme.muted).fixedSize()
                    }
                    if let f = job.stepFraction { Gauge(percent: f * 100, tone: tone, height: 5) }
                    if !job.metaText.isEmpty { Text(job.metaText).foregroundStyle(theme.muted) }
                }
                .modifier(Tile(theme: theme, border: theme.color(job.isWaiting ? .warn : .primary).opacity(job.isWaiting ? 0.5 : 0.16)))
            }
            if jobs.count > limit { Text("+\(jobs.count - limit) more").foregroundStyle(theme.muted).padding(.horizontal, 4) }
        }
    }
}

struct ModelGroupsView: View {
    @Environment(\.colorScheme) private var scheme
    var groups: [ViewModel.Group]

    var body: some View {
        let theme = Theme(scheme)
        VStack(alignment: .leading, spacing: 7) {
            SectionHeading(left: "Model Quota Groups", right: "Remaining")
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(g.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            if !g.models.isEmpty { Text(g.models).foregroundStyle(theme.muted).lineLimit(1).help(g.models) }
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(g.windowTag.isEmpty ? g.value : "\(g.windowTag) · \(g.value)").fontWeight(.semibold).foregroundStyle(theme.color(g.tone))
                            if g.reset != "—" { Text(g.reset).foregroundStyle(theme.muted) }
                        }
                        .fixedSize()
                    }
                    if let p = g.percent { Gauge(percent: Double(p), tone: g.tone, height: 6) }
                    if let w = g.weekly {
                        let tone = w.severity.tone(healthy: .good)
                        Row(left: Text("Weekly limit").foregroundStyle(theme.muted),
                            right: Text(w.reset == "—" ? w.value : "\(w.value) · \(w.reset)").fontWeight(.semibold).foregroundStyle(theme.color(tone)))
                        if let p = w.percent { Gauge(percent: Double(p), tone: tone, height: 4) }
                    }
                }
                .modifier(Tile(theme: theme))
            }
        }
    }
}
