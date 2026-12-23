import Foundation

/// Handles the JSON `agy` pipes to its `statusLine` command.
public enum StatuslineBridge {
    @discardableResult
    public static func process(_ payload: JSONValue, paths: DataPaths, settings: CLISettings, now: Date) -> StateSnapshot? {
        guard payload.object != nil else { return nil }
        let previous = FileStore.read(StateSnapshot.self, from: paths.state)
        var state = AgyUsageParser.normalize(raw: payload, source: "statusline", settings: settings, previous: previous, now: now)
        if state.buckets.isEmpty, let previous, !previous.buckets.isEmpty {
            state.buckets = previous.buckets
            state.status = previous.status
            state.updatedAt = previous.updatedAt
        }
        try? FileStore.write(state, to: paths.state)
        updateJob(payload, store: JobStore(directory: paths.jobs), now: now)
        return state
    }

    private static func updateJob(_ p: JSONValue, store: JobStore, now: Date) {
        let agent = p.first("agent_state", "state")?.text?.lowercased() ?? "idle"
        let cwd = p.first("cwd", "workspace")?.text ?? ""
        let remote = p.first("remote", "remote_agent", "is_remote")?.bool == true || p["mode"]?.string?.lowercased() == "remote"
        let id = p.first("conversation_id", "conversationId", "session_id")?.text ?? "\(remote ? "remote" : "cli")-\(cwd)"
        let subagents = (p["subagents"]?.array ?? []).filter { $0["status"]?.string == "running" }
        let background = p["background_tasks"]?.number.flatMap { Int(exactly: $0) } ?? p["background_tasks"]?.array?.count ?? 0
        let active = ["working", "tool_use", "reviewing", "authenticating", "initializing"].contains(agent) || !subagents.isEmpty || background > 0
        let previous = store.load(id: id)
        guard active || previous != nil else { return }

        var job = previous ?? JobRecord(id: id, title: p.first("project_name", "project")?.text ?? (cwd.isEmpty ? "Antigravity CLI" : (cwd as NSString).lastPathComponent),
                                        status: .running, startedAt: now, updatedAt: now)
        (job.environment, job.environmentLabel) = remote ? ("remote", "Remote CLI") : ("cli", "CLI")
        job.workspace = cwd
        job.model = p["model"]?.first("name", "id")?.text ?? p["model"]?.text ?? job.model

        if agent == "reviewing" || p.first("tool_confirmation", "awaiting_confirmation").map({ $0 != .bool(false) }) == true {
            (job.status, job.phase) = (.waiting, "Waiting for approval")
        } else if agent == "error" {
            (job.status, job.phase) = (.error, "Error")
        } else if active {
            (job.status, job.phase) = (.running, agent == "tool_use" ? "Running tool" : "Working")
        } else {
            (job.status, job.phase) = (.completed, "Completed")
        }

        // Hooks describe steps better than statusLine does, so keep theirs while the job runs.
        if !(previous?.source == "hook" && job.status == .running) {
            if job.status == .waiting { job.currentStep = "Waiting for approval" }
            else if !subagents.isEmpty { job.currentStep = "Running subagent: " + subagents.prefix(2).compactMap { $0.first("role", "name")?.text }.joined(separator: ", ") }
            else if background > 0 && agent == "idle" { job.currentStep = "\(background) background task\(background == 1 ? "" : "s") running" }
            else { job.currentStep = ["working": "Working on task…", "tool_use": "Executing tool…", "authenticating": "Authenticating…",
                                      "initializing": "Initializing environment…", "error": "Encountered an error", "idle": "Finished"][agent] ?? "Working…" }
        }
        job.activeSubagents = active ? max(subagents.count, job.activeSubagentIds.count) : 0
        job.backgroundTasks = background
        job.updatedAt = now
        // A hook-tracked job stays hook-owned so its richer steps survive the next tick.
        if previous?.source != "hook" { job.source = "statusline" }
        try? store.save(job)
        store.prune(now: now)
    }
}
