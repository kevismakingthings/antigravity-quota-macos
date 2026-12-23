import Foundation
import Testing
@testable import AntigravityQuotaCore

@Suite struct UsageParserTests {
    @Test func normalizesStatuslineMapPayload() throws {
        let s = normalize(json("""
        {"subscription_tier":"Google AI Pro","email":"dev@example.com","state":"working",
         "quota":{"gemini_5h":{"remaining_fraction":0.76,"reset_time":"2026-12-16T12:44:00Z","reset_in_seconds":11640},
                  "gemini_weekly":{"remaining_fraction":0.62,"reset_time":"2026-12-21T08:00:00Z"},
                  "claude_5h":{"remaining_fraction":0.84,"reset_in_seconds":14520}},
         "cost":{"total_usd":1.42,"subagent_usd":0.35,"estimated":true}}
        """), source: "statusline", overages: true)
        #expect(s.status == .ok)
        #expect(s.plan.name == "Google AI Pro")
        #expect(!s.plan.isWorkspace)
        #expect(s.account.email == "dev@example.com")
        #expect(s.credits.overagesEnabled == true)
        #expect(s.buckets.count == 3)
        let g5 = try #require(s.buckets.first { $0.id == "gemini_5h" })
        #expect(g5.remainingPercent == 76)
        #expect(g5.window == .fiveHour)
        #expect(g5.category == .gemini)
        #expect(s.buckets.first { $0.id == "gemini_weekly" }?.window == .weekly)
        let claude = try #require(s.buckets.first { $0.id == "claude_5h" })
        #expect(claude.category == .partner)
        #expect(claude.resetTime == ISO.date("2026-12-16T13:32:00Z"))
        #expect(s.cost?.totalUsd == 1.42)
    }

    @Test func normalizesUsageListPayload() {
        let s = normalize(json("""
        {"plan":{"name":"Google AI Ultra 20x"},
         "buckets":[{"id":"gemini_pro_5h","model_group":"Gemini 4 Frontier","limit_type":"5-hour","remaining_percent":92,"reset_in_seconds":16680},
                    {"id":"partner_weekly","model_group":"Claude & GPT","limit_type":"weekly","remaining_percent":88,"reset_in_seconds":511200}],
         "credits":{"remaining":1240,"overages_enabled":true}}
        """))
        #expect(s.plan.kind == "personal_ultra")
        #expect(s.credits.balance == 1240)
        #expect(s.buckets[0].remainingPercent == 92)
        #expect(s.buckets[0].window == .fiveHour)
        #expect(s.buckets[1].window == .weekly)
        #expect(s.buckets[1].category == .partner)
    }

    @Test func classifiesWorkspaceTeam() {
        let s = normalize(json(#"{"subscription_tier":"Team Premium","email":"alex@example.com","buckets":[]}"#))
        #expect(s.status == .ok)
        #expect(s.plan.isWorkspace)
        #expect(!s.plan.isPayg)
    }

    @Test func detectsByok() {
        let s = normalize(nil, overages: false, byok: true)
        #expect(s.status == .byok)
        #expect(s.account.byokActive)
    }

    @Test func parsesPlainTextTable() {
        let b = AgyUsageParser.parseText("""
        Model Group            Remaining   Resets
        ------------------------------------------
        Gemini 4 (5-hour)      74%         in 2h 45m
        Partner Models (5h)    81%         in 3h 10m
        Weekly Limit           59%         in 4d 12h
        """, now: ref).buckets
        #expect(b.count == 3)
        #expect(b[0].remainingPercent == 74)
        #expect(b[0].window == .fiveHour)
        #expect(b[0].resetInSeconds == 2 * 3600 + 45 * 60)
        #expect(b[2].window == .weekly)
    }

    @Test func unwrapsEnvelopeWithClaudeAndCredits() throws {
        let table = [
            "Plan: Google AI Pro",
            "Model Group             Limit     Remaining    Resets",
            "-----------------------------------------------------------------",
            "Gemini 4 (Neon/Carbon)  5-hour    82%          in 3h 14m",
            "Gemini 4 (Neon/Carbon)  Weekly    39%          in 4d 23h",
            "Claude & GPT            5-hour    95%          in 4h 50m",
            "Claude & GPT            Weekly    64%          in 4d 23h",
            "Claude Credits          Weekly    120 credits  Dec 22, 11:06 PM",
            "AI Credits: 142 remaining",
        ].joined(separator: "\n")
        let s = normalize(.object(["conversation_id": .string(""), "status": .string("SUCCESS"), "response": .string(table)]), overages: true)
        #expect(s.status == .ok)
        #expect(s.plan.name == "Google AI Pro")
        #expect(s.credits.balance == 142)
        #expect(s.buckets.map(\.label) == ["Gemini 4 (Neon/Carbon)", "Gemini 4 (Neon/Carbon)", "Claude & GPT", "Claude & GPT", "Claude Credits"])
        let credit = try #require(s.buckets.last)
        #expect(credit.category == .partner)
        #expect(credit.remainingAmount == "120 credits")
        #expect(credit.resetTime != nil)
    }

    // agy 1.6.1 returns structured groups next to the text response.
    static let agy161 = #"""
    {"conversation_id":"","status":"SUCCESS","response":"Gemini Models\tWeekly Limit Remaining\t42%\t2026-12-18T07:06:45Z\nGemini Models\tFive Hour Limit Remaining\t75%\t2026-12-16T12:01:22Z\nClaude and GPT models\tWeekly Limit Remaining\t46%\t2026-12-19T07:59:30Z\nClaude and GPT models\tFive Hour Limit Remaining\t100%\t\n",
     "command":{"name":"usage","data":{"groups":[
      {"name":"Gemini Models","description":"Models within this group: Gemini Neon, Gemini Carbon","buckets":[
        {"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.4165,"reset_time":"2026-12-18T07:06:45Z"},
        {"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":0.7495,"reset_time":"2026-12-16T12:01:22Z"}]},
      {"name":"Claude and GPT models","description":"Models within this group: Claude Opus 5.5","buckets":[
        {"id":"3p-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":0.4577,"reset_time":"2026-12-19T07:59:30Z"},
        {"id":"3p-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1}]}]}}}
    """#

    @Test func prefersStructuredGroupsFromAgy161() throws {
        let s = normalize(json(Self.agy161))
        #expect(s.buckets.map(\.id) == ["gemini-weekly", "gemini-5h", "3p-weekly", "3p-5h"])
        #expect(s.buckets.map(\.label) == ["Gemini Models", "Gemini Models", "Claude and GPT models", "Claude and GPT models"])
        #expect(s.buckets.map(\.window) == [.weekly, .fiveHour, .weekly, .fiveHour])
        #expect(s.buckets.map(\.category) == [.gemini, .gemini, .partner, .partner])
        #expect(s.buckets[0].remainingPercent == 42)
        #expect(s.buckets[0].models == "Neon · Carbon")
        #expect(s.buckets[3].resetTime == nil)
    }

    @Test func tabSeparatedTextKeepsCleanGroupNames() throws {
        let text = try #require(json(Self.agy161)["response"]?.string)
        let b = AgyUsageParser.parseText(text, now: ref).buckets
        #expect(b.map(\.label) == ["Gemini Models", "Gemini Models", "Claude and GPT models", "Claude and GPT models"])
        #expect(b.map(\.window) == [.weekly, .fiveHour, .weekly, .fiveHour])
    }

    @Test func parsesCreditsCommand() {
        #expect(AgyUsageParser.parseCredits(#"{"status":"SUCCESS","response":"Remaining credits\t7\n","command":{"name":"credits","data":{"remaining_credits":7}}}"#) == 7)
        #expect(AgyUsageParser.parseCredits(#"{"status":"SUCCESS","response":"Remaining credits\t1,250\n"}"#) == 1250)
        #expect(AgyUsageParser.parseCredits(#"{"status":"ERROR","error":"nope 12"}"#) == nil)
    }

    @Test func failedSyncKeepsPreviousBucketsAsStale() {
        let good = normalize(json(Self.agy161))
        let s = normalize(nil, previous: good, error: "Timed out")
        #expect(s.status == .stale)
        #expect(s.buckets == good.buckets)
        #expect(s.error == "Timed out")
        #expect(s.updatedAt == good.updatedAt)
    }

    @Test func snapshotRoundTripsThroughDisk() throws {
        try withTempDir { dir in
            let s = normalize(json(Self.agy161))
            let url = dir.appendingPathComponent("state.json")
            try FileStore.write(s, to: url)
            #expect(FileStore.read(StateSnapshot.self, from: url) == s)
        }
    }
}
