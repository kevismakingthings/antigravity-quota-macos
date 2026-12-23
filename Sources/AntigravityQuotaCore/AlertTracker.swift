import Foundation

public struct AlertEvent: Equatable, Sendable {
    public enum Kind: Sendable { case low, reset, jobWaiting, jobDone }
    public var kind: Kind
    public var id: String
    public var title: String
    public var body: String
}

/// Decides which notifications are new, so each one fires once.
public struct AlertTracker: Sendable {
    private var low: Set<String> = []
    private var jobs: [String: JobStatus] = [:]
    public init() {}

    public mutating func quotaEvents(for state: StateSnapshot, warnAt: Int) -> [AlertEvent] {
        guard state.status == .ok, !state.plan.isWorkspace, !state.account.byokActive else { return [] }
        var events: [AlertEvent] = []
        for b in state.buckets {
            guard let percent = b.remainingPercent else { continue }
            let name = b.label + (b.window == .weekly ? " (weekly)" : b.window == .fiveHour ? " (5-hour)" : "")
            if percent <= warnAt {
                if low.insert(b.id).inserted {
                    let reset = b.liveResetSeconds(now: state.updatedAt).map { " Resets in \(Format.countdown($0))." } ?? ""
                    events.append(.init(kind: .low, id: "low-\(b.id)", title: "Antigravity quota is low", body: "\(name) has \(percent)% left.\(reset)"))
                }
            } else if low.remove(b.id) != nil, percent >= 95 {
                events.append(.init(kind: .reset, id: "reset-\(b.id)", title: "Antigravity quota reset", body: "\(name) is back to \(percent)%."))
            }
        }
        return events
    }

    public mutating func jobEvents(for records: [JobRecord]) -> [AlertEvent] {
        var events: [AlertEvent] = []
        for job in records {
            let old = jobs[job.id]
            if job.status == .waiting, old != .waiting {
                events.append(.init(kind: .jobWaiting, id: "job-\(job.id)", title: "\(job.title) needs you", body: job.currentStep))
            } else if job.status == .completed, old == .running || old == .waiting {
                events.append(.init(kind: .jobDone, id: "job-\(job.id)", title: "\(job.title) finished", body: "\(job.environmentLabel.nonEmpty ?? "Antigravity") job completed."))
            }
        }
        jobs = Dictionary(records.map { ($0.id, $0.status) }, uniquingKeysWith: { $1 })
        return events
    }
}
