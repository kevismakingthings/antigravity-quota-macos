import Foundation
import Testing
@testable import AntigravityQuotaCore

@Suite struct ViewModelTests {
    @Test func formatsCountdowns() {
        #expect(Format.countdown(0) == "Resetting…")
        #expect(Format.countdown(45, seconds: true) == "0m 45s")
        #expect(Format.countdown(42 * 60 + 8, seconds: true) == "42m 08s")
        #expect(Format.countdown(42 * 60 + 8) == "42m")
        #expect(Format.countdown(3 * 3600 + 14 * 60) == "3h 14m")
        #expect(Format.countdown(4 * 86400 + 22 * 3600) == "4d 22h")
        #expect(Format.countdown(nil) == "—")
    }

    @Test func formatsRelativeAge() {
        #expect(Format.age(of: ref.addingTimeInterval(-15), now: ref) == "just now")
        #expect(Format.age(of: ref.addingTimeInterval(-300), now: ref) == "5m ago")
        #expect(Format.age(of: ref.addingTimeInterval(-7200), now: ref) == "2h ago")
    }

    @Test func liveResetUsesTimestampOverStaleSeconds() {
        let b = QuotaBucket(id: "x", label: "X", window: .fiveHour, percent: 50, resetTime: ref.addingTimeInterval(1800), resetInSeconds: 9999)
        #expect(b.liveResetSeconds(now: ref) == 1800)
    }

    @Test func severityThresholds() {
        #expect(Severity(percent: 76, warnAt: 20) == .healthy)
        #expect(Severity(percent: 18, warnAt: 20) == .warn)
        #expect(Severity(percent: 4, warnAt: 20) == .danger)
    }

    func build(_ d: DemoScenario) -> ViewModel { ViewModel.build(state: d.state(now: ref), now: ref) }

    @Test func healthyPro() {
        let vm = build(.pro)
        #expect(vm.planName == "Google AI Pro")
        #expect(!vm.isWorkspace)
        #expect(vm.severity == .healthy)
        #expect(vm.menuBarText == "76% · 3h 14m")
        #expect(vm.shortWindow?.percent == 76)
        #expect(vm.weeklyWindow?.percent == 62)
        #expect(vm.modelGroups.count == 2)
        #expect(vm.alert == nil)
        #expect(vm.credits.toggleable && vm.credits.enabled)
    }

    @Test func lowQuotaAlert() {
        let vm = build(.low)
        #expect(vm.severity == .warn)
        #expect(vm.menuBarDot == .warn)
        #expect(vm.alert?.tone == .warn)
        #expect(vm.alert?.text.contains("9%") == true)
    }

    @Test func workspaceTeamHasNoConsumerTimers() {
        let vm = build(.team)
        #expect(vm.isWorkspace)
        #expect(vm.menuBarText == "Team · Active")
        #expect(vm.menuBarDot == .good)
        #expect(vm.shortWindow == nil && vm.weeklyWindow == nil)
        #expect(!vm.credits.toggleable)
        #expect(vm.credits.title == "Workspace AI Credits")
    }

    @Test func missingState() {
        let vm = ViewModel.build(state: nil, now: ref)
        #expect(vm.status == .noData)
        #expect(vm.alert != nil)
    }

    @Test func jobsAreFilteredSortedAndSummarized() {
        let jobs = JobTile.active(from: [
            JobRecord(id: "done", environment: "cli", status: .completed, startedAt: ref, updatedAt: ref.addingTimeInterval(-10)),
            JobRecord(id: "stale", status: .running, startedAt: ref, updatedAt: ref.addingTimeInterval(-1200)),
            JobRecord(id: "run", title: "demo", status: .running, stepProgress: .init(completed: 2, total: 5, inProgress: 1),
                      activeSubagents: 2, startedAt: ref.addingTimeInterval(-180), updatedAt: ref.addingTimeInterval(-5)),
            JobRecord(id: "wait", environment: "cli", status: .waiting, startedAt: ref.addingTimeInterval(-120), updatedAt: ref.addingTimeInterval(-20)),
        ], now: ref)
        #expect(jobs.map(\.id) == ["wait", "run"])
        #expect(jobs[0].isWaiting)
        #expect(jobs[0].stepBadge == "Needs input")
        #expect(jobs[1].stepBadge == "Step 3/5")
        #expect(jobs[1].stepFraction == 0.5)
        #expect(jobs[1].metaText == "+2 subagents")
        #expect(jobs[1].elapsed == "3m")
    }

    @Test func jobCountsAppearInMenuBar() {
        let state = DemoScenario.pro.state(now: ref)
        let running = ViewModel.build(state: state, jobs: DemoScenario.pro.jobs(now: ref), now: ref)
        #expect(running.jobs.count == 2)
        #expect(running.menuBarText == "76% · 2 running")
        let waiting = ViewModel.build(state: state, jobs: DemoScenario.low.jobs(now: ref), now: ref)
        #expect(waiting.waitingCount == 1)
        #expect(waiting.menuBarText == "76% · 1 waiting")
        #expect(waiting.menuBarDot == .warn)
    }

    func state(_ buckets: [QuotaBucket], balance: Double? = 142, overages: Bool = true) -> StateSnapshot {
        StateSnapshot(status: .ok, source: "agy_usage", updatedAt: ref, plan: .init(name: "Google AI Pro"),
                      buckets: buckets, credits: .init(balance: balance, overagesEnabled: overages))
    }

    @Test func groupsKeepWeeklyOnlyAndCreditBuckets() {
        let vm = ViewModel.build(state: state([
            QuotaBucket(id: "g5", label: "Gemini 4", window: .fiveHour, percent: 82, resetInSeconds: 11640),
            QuotaBucket(id: "gw", label: "Gemini 4", window: .weekly, percent: 39, resetInSeconds: 428400),
            QuotaBucket(id: "cw", label: "Claude & GPT", category: .partner, window: .weekly, percent: 64, resetInSeconds: 428400),
            QuotaBucket(id: "cc", label: "Claude Credits", category: .partner, window: .weekly, percent: nil, amount: "120 credits", resetInSeconds: 428400),
        ]), now: ref)
        #expect(vm.modelGroups.map(\.name) == ["Gemini 4", "Claude & GPT", "Claude Credits"])
        #expect(vm.modelGroups[0].windowTag == "5-hour")
        #expect(vm.modelGroups[0].value == "82%")
        #expect(vm.modelGroups[0].weekly?.value == "39%")
        #expect(vm.modelGroups[1].windowTag == "Weekly")
        #expect(vm.modelGroups[1].value == "64%")
        #expect(vm.modelGroups[2].value == "120 credits")
    }

    @Test func lowWeeklyLimitAlertsEvenWhenFiveHourIsHealthy() {
        let b = [QuotaBucket(id: "g5", label: "Gemini Models", window: .fiveHour, percent: 75, resetInSeconds: 600),
                 QuotaBucket(id: "gw", label: "Gemini Models", window: .weekly, percent: 9, resetInSeconds: 18000)]
        let vm = ViewModel.build(state: state(b, balance: 0, overages: false), now: ref)
        #expect(vm.alert?.tone == .danger)
        #expect(vm.alert?.text.contains("weekly limit is at 9%") == true)
    }

    @Test func emptyCreditBalanceIsNotPresentedAsCoverage() {
        let b = [QuotaBucket(id: "g5", label: "Gemini Models", window: .fiveHour, percent: 9, resetInSeconds: 600)]
        let vm = ViewModel.build(state: state(b, balance: 0, overages: true), now: ref)
        #expect(vm.alert?.tone == .danger)
        #expect(vm.alert?.text.contains("will cover") == false)
    }

    @Test func fullWindowWithoutResetReadsNaturally() {
        let b = QuotaBucket(id: "c5", label: "Claude", window: .fiveHour, percent: 100)
        #expect(ViewModel.build(state: state([b]), now: ref).shortWindow?.resetText == "Full · timer starts on next use")
    }

    @Test func notificationsFireOncePerWindow() {
        var tracker = AlertTracker()
        func s(_ p: Int, reset: TimeInterval) -> StateSnapshot {
            state([QuotaBucket(id: "g5", label: "Gemini", window: .fiveHour, percent: p, resetTime: ref.addingTimeInterval(reset))])
        }
        #expect(tracker.quotaEvents(for: s(50, reset: 600), warnAt: 20).isEmpty)
        #expect(tracker.quotaEvents(for: s(15, reset: 600), warnAt: 20).map(\.kind) == [.low])
        #expect(tracker.quotaEvents(for: s(12, reset: 600), warnAt: 20).isEmpty)
        #expect(tracker.quotaEvents(for: s(100, reset: 18600), warnAt: 20).map(\.kind) == [.reset])
        #expect(tracker.quotaEvents(for: s(10, reset: 18600), warnAt: 20).map(\.kind) == [.low])
    }

    @Test func jobNotificationsCoverWaitingAndFinishedButNotFirstSight() {
        var tracker = AlertTracker()
        func j(_ s: JobStatus) -> [JobRecord] { [JobRecord(id: "a", status: s, startedAt: ref, updatedAt: ref)] }
        #expect(tracker.jobEvents(for: j(.running)).isEmpty)
        #expect(tracker.jobEvents(for: j(.waiting)).map(\.kind) == [.jobWaiting])
        #expect(tracker.jobEvents(for: j(.waiting)).isEmpty)
        #expect(tracker.jobEvents(for: j(.completed)).map(\.kind) == [.jobDone])
        var fresh = AlertTracker()
        #expect(fresh.jobEvents(for: j(.completed)).isEmpty)
    }
}
