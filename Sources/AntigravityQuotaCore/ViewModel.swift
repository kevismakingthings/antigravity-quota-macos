import Foundation

public enum Severity: Int, Comparable, Sendable {
    case healthy, warn, danger
    public init(percent: Int?, warnAt: Int) {
        guard let percent else { self = .healthy; return }
        self = percent <= 5 ? .danger : percent <= warnAt ? .warn : .healthy
    }
    public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
}

public enum Tone: Sendable { case primary, partner, good, teal, warn, danger }

public struct JobTile: Equatable, Sendable, Identifiable {
    static let staleAfter: TimeInterval = 600

    public var id: String
    public var environment: String
    public var environmentLabel: String
    public var title: String
    public var currentStep: String
    public var isWaiting: Bool
    public var stepBadge: String
    public var stepFraction: Double?
    public var elapsed: String
    public var metaText: String
    public var updatedAt: Date

    public static func active(from records: [JobRecord], now: Date) -> [JobTile] {
        let labels = ["app": "App", "cli": "CLI", "ide": "IDE", "remote": "Remote", "acp": "IDE Ext"]
        return records.filter { $0.isActive && now.timeIntervalSince($0.updatedAt) <= staleAfter }.map { job in
            let waiting = job.status == .waiting
            var badge = waiting ? "Needs input" : "", fraction: Double?
            if let p = job.stepProgress, p.total > 0 {
                let done = min(p.total, max(0, p.completed))
                badge = "Step \(p.inProgress > 0 ? min(p.total, done + 1) : done)/\(p.total)"
                fraction = min(1, (Double(done) + (p.inProgress > 0 ? 0.5 : 0)) / Double(p.total))
            } else if !waiting, let index = job.stepIndex, index >= 0 {
                badge = "Step \(index + 1)"
            }
            var extras: [String] = []
            if job.activeSubagents > 0 { extras.append("+\(job.activeSubagents) subagent\(job.activeSubagents == 1 ? "" : "s")") }
            if job.backgroundTasks > 0 { extras.append("\(job.backgroundTasks) bg task\(job.backgroundTasks == 1 ? "" : "s")") }
            let env = labels[job.environment] == nil ? "app" : job.environment
            return JobTile(id: job.id, environment: env, environmentLabel: job.environmentLabel.nonEmpty ?? labels[env]!, title: job.title,
                           currentStep: job.currentStep, isWaiting: waiting, stepBadge: badge, stepFraction: fraction,
                           elapsed: Format.elapsed(since: job.startedAt, now: now), metaText: extras.joined(separator: " · "), updatedAt: job.updatedAt)
        }.sorted { $0.isWaiting != $1.isWaiting ? $0.isWaiting : $0.updatedAt > $1.updatedAt }
    }
}

public struct ViewModel: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        public var label: String
        public var percent: Int
        public var severity: Severity
        public var resetTime: Date?
        public var countdown: String
        public var resetText: String
        public var resetDateText: String
    }
    public struct Group: Equatable, Sendable, Identifiable {
        public struct Weekly: Equatable, Sendable {
            public var percent: Int?
            public var value: String
            public var reset: String
            public var severity: Severity
        }
        public var id: String
        public var name: String
        public var models: String
        public var windowTag: String
        public var percent: Int?
        public var value: String
        public var reset: String
        public var tone: Tone
        public var weekly: Weekly?
    }
    public struct Credits: Equatable, Sendable {
        public var visible: Bool
        public var toggleable: Bool
        public var enabled: Bool
        public var balanceLabel: String?
        public var title: String
        public var subtitle: String
    }
    public struct Alert: Equatable, Sendable {
        public enum AlertTone: Sendable { case info, warn, danger }
        public var tone: AlertTone
        public var text: String
        public init(tone: AlertTone, text: String) { self.tone = tone; self.text = text }
    }

    public var status: SyncStatus
    public var planName: String
    public var email: String
    public var isWorkspace = false
    public var isPayg = false
    public var isByok = false
    public var severity = Severity.healthy
    public var menuBarText: String
    public var menuBarDot = Tone.primary
    public var shortWindow: Window?
    public var weeklyWindow: Window?
    public var jobs: [JobTile]
    public var modelGroups: [Group] = []
    public var credits: Credits
    public var alert: Alert?
    public var workspaceNote = ""
    public var workspaceCycle = ""
    public var syncFooter: String

    public var waitingCount: Int { jobs.filter(\.isWaiting).count }

    public static func build(state: StateSnapshot?, jobs records: [JobRecord] = [], now: Date, warnAt: Int = 20,
                             showSeconds: Bool = false, showJobsInMenuBar: Bool = true) -> ViewModel {
        let jobs = JobTile.active(from: records, now: now)
        let waiting = jobs.filter(\.isWaiting).count
        let jobTag = !showJobsInMenuBar || jobs.isEmpty ? nil : waiting > 0 ? "\(waiting) waiting" : "\(jobs.count) running"

        guard let state else {
            return ViewModel(status: .noData, planName: "Antigravity", email: "", menuBarText: jobTag ?? "Quota",
                             menuBarDot: waiting > 0 ? .warn : jobs.isEmpty ? .primary : .good, jobs: jobs,
                             credits: .init(visible: false, toggleable: false, enabled: false, title: "", subtitle: ""),
                             alert: .init(tone: .info, text: "No quota snapshot yet. Click Refresh to sync."), syncFooter: "Not synced yet")
        }

        let isWorkspace = state.plan.isWorkspace
        let isByok = state.account.byokActive || state.status == .byok

        func window(_ b: QuotaBucket) -> Window? {
            guard let percent = b.remainingPercent else { return nil }
            let seconds = b.liveResetSeconds(now: now)
            let countdown = Format.countdown(seconds, seconds: showSeconds)
            let text = switch seconds {
            case nil: percent >= 100 ? "Full · timer starts on next use" : "Reset time unavailable"
            case 0: "Resetting…"
            default: "Resets in \(countdown)"
            }
            return Window(label: b.label, percent: percent, severity: Severity(percent: percent, warnAt: warnAt), resetTime: b.resetTime,
                          countdown: countdown, resetText: text, resetDateText: Format.resetDate(b.resetTime, now: now))
        }
        func primary(_ w: QuotaWindow) -> Window? {
            let list = state.buckets.filter { $0.window == w && $0.remainingPercent != nil }
            return (list.first { $0.category == .gemini } ?? list.min { $0.remainingPercent! < $1.remainingPercent! }).flatMap(window)
        }
        // Workspace and API-key plans have no consumer reset timers.
        let short = isWorkspace || isByok ? nil : primary(.fiveHour)
        let weekly = isWorkspace || isByok ? nil : primary(.weekly)
        let severity: Severity = isWorkspace || isByok ? .healthy : Severity(percent: state.buckets.compactMap(\.remainingPercent).min(), warnAt: warnAt)

        var text = "Antigravity", dot = Tone.primary
        if isByok { (text, dot) = ("API Key", .good) }
        else if isWorkspace { (text, dot) = (state.plan.isPayg ? "PAYG" : "Team · Active", .good) }
        else if let w = short ?? weekly {
            text = w.countdown == "—" ? "\(w.percent)%" : "\(w.percent)% · \(Format.countdown(w.resetTime.map { max(0, Int($0.timeIntervalSince(now))) }))"
            dot = severity == .danger ? .danger : severity == .warn ? .warn : .primary
        } else if state.status == .error { (text, dot) = ("Sync error", .danger) }
        if let jobTag {
            text = (short ?? weekly).map { "\($0.percent)% · \(jobTag)" } ?? "\(text) · \(jobTag)"
            if waiting > 0 && dot != .danger { dot = .warn }
        }

        return ViewModel(
            status: state.status, planName: state.plan.name, email: state.account.email ?? "", isWorkspace: isWorkspace, isPayg: state.plan.isPayg,
            isByok: isByok, severity: severity, menuBarText: text, menuBarDot: dot, shortWindow: short, weeklyWindow: weekly, jobs: jobs,
            modelGroups: isByok ? [] : groups(state.buckets, now: now, warnAt: warnAt, timers: !isWorkspace),
            credits: credits(state, isWorkspace: isWorkspace, isByok: isByok),
            alert: alert(state, short: short, weekly: weekly, warnAt: warnAt),
            workspaceNote: state.workspaceNote ?? (state.plan.isPayg
                ? "Workspace Pay-As-You-Go · Usage billed per token via organization AI credits."
                : "Gemini Teams Quota · Per-seat baseline shared across Gemini for business & Antigravity."),
            workspaceCycle: state.workspaceCycle ?? "No consumer 5h / weekly caps",
            syncFooter: state.source == "demo" ? "Demo preview · turn off in Settings"
                : "Synced via \(["statusline": "agy statusLine", "agy_usage": "agy usage"][state.source] ?? state.source) · \(Format.age(of: state.updatedAt, now: now))")
    }

    private static func alert(_ s: StateSnapshot, short: Window?, weekly: Window?, warnAt: Int) -> Alert? {
        if s.status == .error, let e = s.error { return .init(tone: .danger, text: e) }
        if s.status == .stale, let e = s.error { return .init(tone: .warn, text: "Showing cached quota · \(e)") }
        guard let (w, name) = [(short, ""), (weekly, " weekly limit")].lazy.compactMap({ w, n in w.map { ($0, n) } }).first(where: { $0.0.percent <= warnAt }) else { return nil }
        let until = w.resetDateText.nonEmpty ?? w.countdown
        let start = "\(w.label)\(name) is at \(w.percent)%."
        guard s.credits.overagesEnabled == true else { return .init(tone: .danger, text: "\(start) AI Credit overages are off — resets \(until).") }
        if s.credits.balance == 0 { return .init(tone: .danger, text: "\(start) You have no AI credits left — resets \(until).") }
        return .init(tone: .warn, text: "\(start) AI Credit overages will cover requests until \(until).")
    }

    private static func credits(_ s: StateSnapshot, isWorkspace: Bool, isByok: Bool) -> Credits {
        if isWorkspace {
            return .init(visible: true, toggleable: false, enabled: true, balanceLabel: s.plan.isPayg ? "PAYG Active" : "Admin Managed",
                         title: "Workspace AI Credits", subtitle: "Managed in Gemini Admin Console")
        }
        let on = s.credits.overagesEnabled == true
        let balance = s.credits.balance.map(Format.number)
        return .init(visible: !isByok, toggleable: true, enabled: on, balanceLabel: balance.map { "\($0) cr" }, title: "AI Credit Overages",
                     subtitle: !on ? "Off · waits for baseline quota reset"
                         : balance.map { $0 == "0" ? "On, but no credits available" : "\($0) Google One credits ready" } ?? "Used automatically when quota hits 0%")
    }

    private static func groups(_ buckets: [QuotaBucket], now: Date, warnAt: Int, timers: Bool) -> [Group] {
        func isGeneric(_ b: QuotaBucket) -> Bool { b.window == .weekly && Rx.match(#"^(weekly(\s+rate)?\s+limit|weekly\s+quota|weekly)$"#, b.label) != nil }
        let dropGeneric = buckets.contains { !isGeneric($0) } && buckets.contains { $0.window == .fiveHour }
        var order: [String] = [], grouped: [String: [QuotaBucket]] = [:]
        for b in buckets where !(dropGeneric && isGeneric(b)) {
            let key = b.label.lowercased()
            if grouped[key] == nil { order.append(key) }
            grouped[key, default: []].append(b)
        }
        func value(_ b: QuotaBucket) -> String {
            if let s = b.statusLabel { return s }
            switch (b.remainingPercent, b.remainingAmount) {
            case (let p?, let a?): return "\(p)% (\(a))"
            case (let p?, nil): return "\(p)%"
            case (nil, let a?): return a
            default: return "Active"
            }
        }
        func severity(_ b: QuotaBucket) -> Severity { Severity(percent: b.remainingPercent, warnAt: warnAt) }

        return order.map { key in
            let entries = grouped[key]!
            let five = entries.first { $0.window == .fiveHour }, week = entries.first { $0.window == .weekly }
            let main = five ?? week ?? entries[0]
            let worst = max(severity(main), five == nil ? .healthy : week.map(severity) ?? .healthy)
            let fallback = main.category == .partner ? "Partner models" : ""
            return Group(id: main.id, name: main.label, models: main.models.nonEmpty ?? fallback,
                         windowTag: main.window == .fiveHour ? "5-hour" : main.window == .weekly ? "Weekly" : "",
                         percent: main.remainingPercent, value: value(main),
                         reset: timers && main.window != .shared ? Format.countdown(main.liveResetSeconds(now: now)) : main.resetLabel ?? "Shared tier",
                         tone: worst == .danger ? .danger : worst == .warn ? .warn : main.category == .partner ? .partner : .primary,
                         weekly: five == nil ? nil : week.map {
                             .init(percent: $0.remainingPercent, value: value($0), reset: Format.countdown($0.liveResetSeconds(now: now)), severity: severity($0))
                         })
        }
    }
}
