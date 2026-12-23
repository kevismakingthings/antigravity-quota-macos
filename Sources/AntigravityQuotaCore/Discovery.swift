import Foundation
#if canImport(SQLite3)
import SQLite3
#endif

public struct ConversationInfo: Equatable, Sendable {
    public var title: String
    public var workspace: String
    public var parentID: String?
    public init(title: String, workspace: String, parentID: String?) { self.title = title; self.workspace = workspace; self.parentID = parentID }

    /// Titles and parent links from each environment's `conversation_summaries.db`, opened read-only.
    public static func recent(geminiRoot: URL, since: Date) -> [String: ConversationInfo] {
        var out: [String: ConversationInfo] = [:]
        #if canImport(SQLite3)
        for env in (try? FileManager.default.contentsOfDirectory(at: geminiRoot, includingPropertiesForKeys: nil)) ?? [] {
            let file = env.appendingPathComponent("conversation_summaries.db")
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            var db: OpaquePointer?
            defer { sqlite3_close(db) }
            guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { continue }
            sqlite3_busy_timeout(db, 200)
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            let sql = "SELECT conversation_id, title, workspace_uris, parent_conversation_id FROM conversation_summaries ORDER BY last_modified_time DESC LIMIT 200"
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { continue }
            func column(_ i: Int32) -> String { sqlite3_column_text(statement, i).map { String(cString: $0) } ?? "" }
            while sqlite3_step(statement) == SQLITE_ROW {
                let uri = Rx.match(#"file://[^"\],\s]+"#, column(2))?[0]
                out[column(0)] = ConversationInfo(title: column(1), workspace: uri.flatMap { URL(string: $0)?.path } ?? "",
                                                  parentID: column(3).isEmpty ? nil : column(3))
            }
        }
        #endif
        return out
    }
}

/// Finds running jobs from transcript files, so the app works before hooks are installed.
public enum TranscriptScanner {
    static let activeWindow: TimeInterval = 180

    @discardableResult
    public static func scan(geminiRoot: URL, store: JobStore, now: Date, conversations: [String: ConversationInfo] = [:]) -> [JobRecord] {
        var jobs: [JobRecord] = []
        var children: [String: Int] = [:]
        for env in list(geminiRoot) {
            for (id, file) in transcripts(in: env.appendingPathComponent("brain"), depth: 5) {
                guard let modified = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
                      now.timeIntervalSince(modified) <= activeWindow else { continue }
                let updated = Date(timeIntervalSince1970: modified.timeIntervalSince1970.rounded(.down))
                let info = conversations[id]
                let tail = TranscriptTail(file)
                if let parent = info?.parentID {
                    if tail.status != .completed { children[parent, default: 0] += 1 }
                    continue
                }
                let previous = store.load(id: id)
                if let previous, ["hook", "statusline"].contains(previous.source), previous.updatedAt >= updated { continue }
                if tail.status == .completed && previous == nil { continue }

                let (environment, label) = environment(env.lastPathComponent)
                var job = previous ?? JobRecord(id: id, status: .running, startedAt: updated, updatedAt: updated)
                (job.environment, job.environmentLabel) = (environment, label)
                job.title = info?.title.nonEmpty ?? (previous == nil ? "\(label) session (\(id.prefix(8)))" : job.title)
                job.workspace = info?.workspace.nonEmpty ?? job.workspace
                job.model = tail.model ?? job.model
                job.status = tail.status
                job.phase = tail.status == .completed ? "Completed" : tail.status == .waiting ? "Waiting for input" : "Working"
                job.currentStep = tail.currentStep
                job.steps = tail.steps
                job.stepProgress = StepProgress(steps: tail.steps)
                job.activeSubagents = 0
                job.activeSubagentIds = []
                job.startedAt = tail.startedAt ?? job.startedAt
                job.updatedAt = updated
                job.source = "transcript"
                jobs.append(job)
            }
        }
        for i in jobs.indices {
            if jobs[i].isActive { jobs[i].activeSubagents = children[jobs[i].id] ?? 0 }
            try? store.save(jobs[i])
        }
        return jobs
    }

    private static func environment(_ directory: String) -> (String, String) {
        let d = directory.lowercased()
        if d.contains("cli") { return ("cli", "CLI") }
        if d.contains("ide") { return ("ide", "IDE") }
        if d.containsAny("jetski", "remote") { return ("remote", "Remote") }
        return ("app", "App")
    }

    private static func list(_ url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
    }

    /// Conversation folders sit directly under `brain`, or a few levels down for remote agents.
    private static func transcripts(in directory: URL, depth: Int) -> [(String, URL)] {
        list(directory).flatMap { child -> [(String, URL)] in
            let file = child.appendingPathComponent(".system_generated/logs/transcript.jsonl")
            if FileManager.default.fileExists(atPath: file.path) { return [(child.lastPathComponent, file)] }
            var isDirectory: ObjCBool = false
            guard depth > 0, FileManager.default.fileExists(atPath: child.path, isDirectory: &isDirectory), isDirectory.boolValue else { return [] }
            return transcripts(in: child, depth: depth - 1)
        }
    }
}

/// What the last part of a transcript says about the job.
struct TranscriptTail {
    var steps: [JobStep] = []
    var currentStep = "Working…"
    var status = JobStatus.running
    var startedAt: Date?
    var model: String?

    init(_ file: URL, maxBytes: UInt64 = 262_144) {
        var focus: String?, action: String?, lastTool = "", finished = false
        for record in Self.records(file, maxBytes: maxBytes) {
            let kind = record.first("role", "type")?.string?.lowercased() ?? ""
            var calls = record.first("tool_calls", "toolCalls", "calls")?.array ?? []
            if let call = record["toolCall"] { calls.append(call) }
            if kind == "user_input" { startedAt = ISO.date(record["created_at"]?.string); steps = []; focus = nil; action = nil }
            model = record["model"]?.text ?? model
            finished = ["final", "turn_end", "stop"].contains(kind)
                || (kind == "planner_response" && calls.isEmpty && record["status"]?.string == "DONE" && record["content"]?.text != nil)
            if kind == "planner_response" || !calls.isEmpty { lastTool = "" }
            for call in calls {
                let name = call.first("name", "toolName")?.text?.lowercased() ?? ""
                let args = call["args"]?.decodedArgument
                lastTool = name
                switch name {
                case "update_steps": steps = JobStep.list(from: args) ?? steps; action = nil
                case "update_focus": focus = args?["focus"]?.decodedArgument.text ?? focus; action = nil
                default: action = ToolAction.describe(name, args)
                }
            }
            // The tool's result has arrived, so it is no longer waiting on the user.
            if kind == "generic" { lastTool = "" }
        }
        currentStep = action ?? steps.first { $0.status == "in_progress" }?.title ?? focus ?? currentStep
        if finished { status = .completed; currentStep = "Finished" }
        else if lastTool == "ask_question" { status = .waiting; currentStep = "Waiting for your answer" }
    }

    private static func records(_ file: URL, maxBytes: UInt64) -> [JSONValue] {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return [] }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > maxBytes ? size - maxBytes : 0)
        guard let data = try? handle.readToEnd() else { return [] }
        // A partial first or last line simply fails to parse.
        return data.split(separator: 0x0A).compactMap { JSONValue(parsing: Data($0)) }.filter { $0.object != nil }
    }
}

/// `agy conversations list`
public enum ConversationsParser {
    public struct Row: Equatable, Sendable {
        public var id: String
        public var isActive: Bool
        public var title: String
        public init(id: String, isActive: Bool, title: String) { self.id = id; self.isActive = isActive; self.title = title }
    }

    public static func parse(_ text: String) -> [Row] {
        text.withoutANSI.components(separatedBy: .newlines).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let m = Rx.match(#"^([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}|[a-z0-9_-]{8,64})\s+(.+)$"#, line), let id = m[1], let rest = m[2],
                  let s = Rx.match(#"\b(active|running|idle)\b"#, rest) else { return nil }
            let title = rest[s.range.upperBound...].description.trimmed(" |-\t")
            return Row(id: id, isActive: s[1]!.lowercased() != "idle", title: title.isEmpty || title == "(untitled)" ? "Session (\(id.prefix(8)))" : title)
        }
    }

    public static func apply(_ rows: [Row], store: JobStore, now: Date) {
        for row in rows {
            let previous = store.load(id: row.id)
            if row.isActive {
                if let previous, previous.isActive, previous.source != "conversations_list" { continue }
                var job = previous ?? JobRecord(id: row.id, environment: "cli", environmentLabel: "CLI", status: .running, currentStep: "Active session", startedAt: now, updatedAt: now)
                if !job.isActive { job.startedAt = now; job.currentStep = "Active session" }
                job.title = row.title
                job.status = .running
                job.phase = "Active"
                job.updatedAt = now
                job.source = "conversations_list"
                try? store.save(job)
            } else if var job = previous, job.isActive, job.source == "conversations_list" {
                (job.status, job.phase, job.currentStep, job.updatedAt) = (.completed, "Completed", "Finished", now)
                try? store.save(job)
            }
        }
    }
}

extension String { var nonEmpty: String? { isEmpty ? nil : self } }
