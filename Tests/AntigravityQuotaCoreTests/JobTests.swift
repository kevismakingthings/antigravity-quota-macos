import Foundation
import Testing
@testable import AntigravityQuotaCore

@Suite struct JobTests {
    @Test func statuslineBridgeWritesQuotaAndRemoteJob() throws {
        try withTempDir { dir in
            let paths = DataPaths(root: dir)
            let out = StatuslineBridge.process(json("""
            {"subscription_tier":"Google AI Pro","email":"bridge@example.com","agent_state":"working","remote":true,
             "project_name":"demo_studio","conversation_id":"remote-conv-123",
             "subagents":[{"name":"research","role":"Codebase Researcher","status":"running"}],
             "quota":{"gemini_5h":{"remaining_fraction":0.48,"reset_in_seconds":3600}}}
            """), paths: paths, settings: CLISettings(), now: ref)
            #expect(out?.source == "statusline")
            #expect(FileStore.read(StateSnapshot.self, from: paths.state)?.buckets.first?.remainingPercent == 48)
            let job = try #require(JobStore(directory: paths.jobs).load(id: "remote-conv-123"))
            #expect(job.environment == "remote")
            #expect(job.environmentLabel == "Remote CLI")
            #expect(job.status == .running)
            #expect(job.activeSubagents == 1)
        }
    }

    func event(_ name: String, conversation: String = "root-1", tool: String? = nil, args: String = "{}") -> JSONValue {
        let call = tool.map { #","toolCall":{"name":"\#($0)","args":\#(args)}"# } ?? ""
        return json("""
        {"conversationId":"\(conversation)","rootConversationId":"root-1","hookEventName":"\(name)",
         "transcriptPath":"/Users/alex/.gemini/antigravity/brain/root-1/.system_generated/logs/transcript.jsonl",
         "cwd":"/Users/alex/projects/demo","lastUserInput":"Add OAuth login flow"\(call)}
        """)
    }

    static let steps = #"[{"title":"Inspect auth","status":"done"},{"title":"Implement callback","status":"in_progress"},{"title":"Run tests","status":"pending"}]"#

    @Test func hookTracksStepsSubagentsAndStop() throws {
        try withTempDir { dir in
            let store = JobStore(directory: dir)
            let r1 = try #require(JobReporter.process(event("PreToolUse", tool: "update_steps", args: #"{"steps":\#(Self.steps)}"#), store: store, now: ref))
            #expect(r1.environment == "app")
            #expect(r1.title == "demo — Add OAuth login flow")
            #expect(r1.currentStep == "Implement callback")
            #expect(r1.stepProgress == StepProgress(completed: 1, total: 3, inProgress: 1))

            let r2 = try #require(JobReporter.process(event("PreToolUse", conversation: "sub-9", tool: "read_file", args: #"{"Path":"/tmp/a.ts"}"#), store: store, now: ref))
            #expect(r2.activeSubagents == 1)
            #expect(r2.currentStep == "Implement callback")

            let r3 = try #require(JobReporter.process(event("PreToolUse", tool: "ask_question"), store: store, now: ref))
            #expect(r3.status == .waiting)

            let r4 = try #require(JobReporter.process(event("Stop"), store: store, now: ref))
            #expect(r4.status == .completed)
            #expect(r4.activeSubagents == 0)
        }
    }

    @Test func hookAcceptsJSONEncodedStepArguments() throws {
        try withTempDir { dir in
            let encoded = String(data: try JSONEncoder().encode(Self.steps), encoding: .utf8)!
            let r = try #require(JobReporter.process(event("PreToolUse", tool: "update_steps", args: #"{"steps":\#(encoded)}"#), store: JobStore(directory: dir), now: ref))
            #expect(r.stepProgress?.total == 3)
        }
    }

    @Test(arguments: [
        ("/Users/u/.gemini/antigravity/brain/x/t.jsonl", "app", "App"),
        ("/Users/u/.gemini/antigravity-cli/brain/x/t.jsonl", "cli", "CLI"),
        ("/Users/u/.gemini/antigravity-ide/brain/x/t.jsonl", "ide", "IDE"),
        ("/home/u/.gemini/jetski/brain/v1/x/t.jsonl", "remote", "Remote"),
    ])
    func detectsEnvironment(path: String, env: String, label: String) {
        let got = JobReporter.environment(for: .object(["transcriptPath": .string(path)]))
        #expect(got.id == env)
        #expect(got.label == label)
    }

    func transcript(_ root: URL, _ env: String, _ id: String, _ lines: [String]) throws {
        try write(lines.joined(separator: "\n") + "\n",
                  to: root.appendingPathComponent("\(env)/brain/\(id)/.system_generated/logs/transcript.jsonl"))
    }

    @Test func scannerDiscoversRecentTranscripts() throws {
        try withTempDir { dir in
            try transcript(dir, "antigravity-ide", "ide-42", [
                #"{"role":"assistant","toolCalls":[{"name":"update_steps","args":{"steps":[{"title":"Parse","status":"done"},{"title":"Build","status":"in_progress"}]}}]}"#,
                #"{"role":"assistant","toolCall":{"name":"run_command","args":{"toolAction":"Running unit tests"}}}"#,
            ])
            let found = TranscriptScanner.scan(geminiRoot: dir, store: JobStore(directory: dir.appendingPathComponent("jobs")), now: Date())
            #expect(found.count == 1)
            #expect(found.first?.environment == "ide")
            #expect(found.first?.currentStep == "Running unit tests")
            #expect(found.first?.stepProgress?.total == 2)
        }
    }

    // Shapes written by the Antigravity macOS app: args values are JSON-encoded strings.
    static let user = #"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-16T09:28:00Z","content":"hi"}"#
    static let working = #"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","tool_calls":[{"name":"update_steps","args":{"steps":"[{\"title\":\"Parse\",\"status\":\"done\"},{\"title\":\"Build\",\"status\":\"in_progress\"}]"}},{"name":"run_command","args":{"CommandLine":"make","toolSummary":"\"Building app\""}}]}"#
    static let final = #"{"step_index":2,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","content":"All done"}"#

    @Test func scannerReadsMacAppTranscripts() throws {
        try withTempDir { dir in
            try transcript(dir, "antigravity", "app-1", [Self.user, Self.working])
            let info = ["app-1": ConversationInfo(title: "Ship it", workspace: "/tmp/w", parentID: nil)]
            let job = try #require(TranscriptScanner.scan(geminiRoot: dir, store: JobStore(directory: dir.appendingPathComponent("jobs")), now: Date(), conversations: info).first)
            #expect(job.title == "Ship it")
            #expect(job.status == .running)
            #expect(job.currentStep == "Building app")
            #expect(job.stepProgress == StepProgress(completed: 1, total: 2, inProgress: 1))
            #expect(job.startedAt == ISO.date("2026-12-16T09:28:00Z"))
        }
    }

    @Test func scannerMarksFinalAnswerAsCompleted() throws {
        try withTempDir { dir in
            let store = JobStore(directory: dir.appendingPathComponent("jobs"))
            try transcript(dir, "antigravity", "app-1", [Self.user, Self.working])
            TranscriptScanner.scan(geminiRoot: dir, store: store, now: Date())
            try transcript(dir, "antigravity", "app-1", [Self.user, Self.working, Self.final])
            TranscriptScanner.scan(geminiRoot: dir, store: store, now: Date())
            #expect(store.load(id: "app-1")?.status == .completed)
        }
    }

    @Test func scannerSkipsFinishedConversationsItNeverTracked() throws {
        try withTempDir { dir in
            let store = JobStore(directory: dir.appendingPathComponent("jobs"))
            try transcript(dir, "antigravity", "app-1", [Self.user, Self.final])
            TranscriptScanner.scan(geminiRoot: dir, store: store, now: Date())
            #expect(store.loadAll().isEmpty)
        }
    }

    @Test func scannerRollsSubagentsIntoParent() throws {
        try withTempDir { dir in
            let store = JobStore(directory: dir.appendingPathComponent("jobs"))
            try transcript(dir, "antigravity", "root", [Self.user, Self.working])
            try transcript(dir, "antigravity", "child", [Self.user, Self.working])
            let info = ["child": ConversationInfo(title: "Sub", workspace: "", parentID: "root")]
            TranscriptScanner.scan(geminiRoot: dir, store: store, now: Date(), conversations: info)
            let jobs = store.loadAll()
            #expect(jobs.map(\.id) == ["root"])
            #expect(jobs.first?.activeSubagents == 1)
        }
    }

    @Test func parsesConversationsList() {
        let rows = ConversationsParser.parse("""
        ID                                    SIZE      MODIFIED             STATUS  TITLE
        ----------------------------------------------------------------------------------
        3c587aa5-f234-4b1e-9d04-3a1f8c2b9e41  81.3 MB   2026-12-17 23:10:05  active  Build GNOME extension
        9a11bb22-1111-2222-3333-444455556666  12.1 MB   2026-12-16 10:00:00  idle    Old chat
        """)
        #expect(rows.count == 2)
        #expect(rows[0] == .init(id: "3c587aa5-f234-4b1e-9d04-3a1f8c2b9e41", isActive: true, title: "Build GNOME extension"))
        #expect(rows[1].isActive == false)
        #expect(ConversationsParser.parse("No saved conversations found.").isEmpty)
    }

    @Test func conversationsListCompletesJobsThatGoIdle() throws {
        try withTempDir { dir in
            let store = JobStore(directory: dir)
            let id = "3c587aa5-f234-4b1e-9d04-3a1f8c2b9e41"
            ConversationsParser.apply([.init(id: id, isActive: true, title: "T")], store: store, now: ref)
            #expect(store.load(id: id)?.status == .running)
            ConversationsParser.apply([.init(id: id, isActive: false, title: "T")], store: store, now: ref)
            #expect(store.load(id: id)?.status == .completed)
        }
    }

    @Test func pruneRemovesFinishedAndOrphanedJobs() throws {
        try withTempDir { dir in
            let store = JobStore(directory: dir)
            try store.save(JobRecord(id: "done", status: .completed, startedAt: ref, updatedAt: ref.addingTimeInterval(-130)))
            try store.save(JobRecord(id: "live", status: .running, startedAt: ref, updatedAt: ref.addingTimeInterval(-130)))
            try store.save(JobRecord(id: "orphan", status: .running, startedAt: ref, updatedAt: ref.addingTimeInterval(-700)))
            store.prune(now: ref)
            #expect(store.loadAll().map(\.id) == ["live"])
        }
    }
}
