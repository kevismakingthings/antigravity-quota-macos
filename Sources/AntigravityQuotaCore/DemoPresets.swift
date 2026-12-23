import Foundation

public enum DemoScenario: String, CaseIterable, Sendable, Identifiable {
    case pro, low, ultra, team
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .pro: "Google AI Pro (healthy)"
        case .low: "Google AI Pro (low quota)"
        case .ultra: "Google AI Ultra 20×"
        case .team: "Google Workspace Team Premium"
        }
    }

    public func state(now: Date) -> StateSnapshot {
        func b(_ id: String, _ label: String, _ models: String, _ category: QuotaCategory, _ window: QuotaWindow, _ percent: Int, _ reset: Int) -> QuotaBucket {
            QuotaBucket(id: id, label: label, models: models, category: category, window: window, percent: percent,
                        resetTime: now.addingTimeInterval(Double(reset)), resetInSeconds: reset)
        }
        func personal(_ plan: String, _ kind: String, _ balance: Double, _ buckets: [QuotaBucket]) -> StateSnapshot {
            StateSnapshot(status: .ok, source: "demo", updatedAt: now, account: .init(email: "alex@example.com"), plan: .init(name: plan, kind: kind),
                          buckets: buckets, credits: .init(balance: balance, overagesEnabled: true))
        }
        let week = 4 * 86400 + 22 * 3600
        switch self {
        case .pro:
            return personal("Google AI Pro", "personal_pro", 142, [
                b("gemini_5h", "Gemini 4 Family", "Neon · Carbon · Hydrogen", .gemini, .fiveHour, 76, 3 * 3600 + 14 * 60),
                b("partner_5h", "Partner Models", "Claude · GPT (paid tier)", .partner, .fiveHour, 84, 4 * 3600 + 2 * 60),
                b("gemini_weekly", "Weekly Rate Limit", "Shared across model groups", .gemini, .weekly, 62, week)])
        case .low:
            return personal("Google AI Pro", "personal_pro", 86, [
                b("gemini_5h", "Gemini 4 Family", "Neon · Carbon · Hydrogen", .gemini, .fiveHour, 9, 42 * 60 + 18),
                b("partner_5h", "Partner Models", "Claude · GPT (paid tier)", .partner, .fiveHour, 18, 42 * 60 + 18),
                b("gemini_weekly", "Weekly Rate Limit", "Shared across model groups", .gemini, .weekly, 24, week)])
        case .ultra:
            return personal("Google AI Ultra 20×", "personal_ultra", 1240, [
                b("gemini_5h", "Gemini 4 Frontier", "Neon (xhigh) · Carbon · Orchestrator", .gemini, .fiveHour, 92, 4 * 3600 + 38 * 60),
                b("partner_5h", "Partner Models", "Claude · GPT (full Ultra access)", .partner, .fiveHour, 95, 4 * 3600 + 38 * 60),
                b("gemini_weekly", "Weekly Rate Limit", "20× Ultra headroom", .gemini, .weekly, 88, week + 86400)])
        case .team:
            return StateSnapshot(
                status: .ok, source: "demo", updatedAt: now, account: .init(email: "alex@example.com"), plan: .init(name: "Team Premium", kind: "workspace_team"),
                buckets: [
                    QuotaBucket(id: "team_gemini", label: "Included Gemini Seat Quota", models: "Gemini 4 Neon · Carbon · Hydrogen", window: .shared,
                                percent: 82, statusLabel: "Healthy · Active", resetLabel: "Shared tier"),
                    QuotaBucket(id: "team_partner", label: "Third-Party Models (Org PAYG)", models: "Enabled by Workspace admin · API billed",
                                category: .partner, window: .shared, percent: 100, statusLabel: "PAYG Ready", resetLabel: "No 5h cap"),
                ],
                credits: .init(overagesEnabled: true),
                workspaceNote: "Gemini Teams Quota · 5× Team Standard per-seat entitlement shared across Gemini for business & Antigravity.",
                workspaceCycle: "No consumer 5h / weekly caps · Org cycle")
        }
    }

    public func jobs(now: Date) -> [JobRecord] {
        func j(_ env: String, _ label: String, _ title: String, _ step: String, _ done: Int, _ total: Int, subagents: Int = 0, age: Double, waiting: Bool = false) -> JobRecord {
            JobRecord(id: "demo-\(rawValue)-\(env)", environment: env, environmentLabel: label, title: title, status: waiting ? .waiting : .running,
                      currentStep: step, stepProgress: .init(completed: done, total: total, inProgress: 1), activeSubagents: subagents,
                      startedAt: now.addingTimeInterval(-age), updatedAt: now.addingTimeInterval(env == "cli" ? -6 : -2), source: "demo")
        }
        switch self {
        case .pro: return [
            j("app", "App", "antigravity-quota-macos", "Adding cross-environment live jobs panel", 3, 6, age: 198),
            j("cli", "CLI", "web-studio", "Running unit tests (npm test)", 2, 4, subagents: 1, age: 105)]
        case .low: return [j("cli", "CLI", "antigravity-quota-macos", "Waiting for permission to run git push", 4, 5, age: 252, waiting: true)]
        case .ultra: return [
            j("remote", "Remote", "web-studio — Migrate API routes", "Running integration test suite", 4, 6, subagents: 2, age: 440),
            j("ide", "IDE", "portfolio — Refresh landing UI", "Updating responsive grid layout", 2, 4, age: 125)]
        case .team: return [j("app", "App", "payments-service — Audit webhook retries", "Verifying idempotency keys across handlers", 3, 5, subagents: 1, age: 340)]
        }
    }
}
