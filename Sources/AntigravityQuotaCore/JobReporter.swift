import Foundation

/// Turns Antigravity lifecycle hook events into job records.
public enum JobReporter {
    public static func environment(for event: JSONValue) -> (id: String, label: String) {
        let hints = ["transcriptPath", "artifactDirectoryPath", "environment", "surface", "source"]
            .compactMap { event[$0]?.string }.joined(separator: " ").lowercased()
        if hints.containsAny("antigravity-cli", "/cli/") { return hints.contains("remote") ? ("remote", "Remote CLI") : ("cli", "CLI") }
        if hints.contains("antigravity-ide") { return ("ide", "IDE") }
        if hints.containsAny("jetski", "remote_agent", "remote-agent") { return ("remote", "Remote") }
        if hints.containsAny("jetbrains", "vscode", "android-studio", "zed", "acp") { return ("acp", "IDE Ext") }
        if hints.contains("/.gemini/antigravity/") { return ("app", "App") }
        return hints.contains("remote") ? ("remote", "Remote") : ("app", "Antigravity")
    }

    @discardableResult
    public static func process(_ event: JSONValue, store: JobStore, now: Date) -> JobRecord? {
        let conversation = event["conversationId"]?.text ?? ""
        guard let root = event["rootConversationId"]?.text ?? event["conversationId"]?.text else { return nil }
        let isSubagent = !conversation.isEmpty && conversation != root
        let previous = store.load(id: root)
        var job = previous ?? JobRecord(id: root, status: .running, currentStep: "", startedAt: now, updatedAt: now)

        if previous == nil || event["transcriptPath"] != nil { (job.environment, job.environmentLabel) = environment(for: event) }
        job.workspace = event["cwd"]?.text ?? event["workspacePaths"]?.array?.first?.text ?? job.workspace
        if !isSubagent { job.title = title(event, workspace: job.workspace) ?? job.title }
        job.model = event["modelName"]?.text ?? job.model
        job.stepIndex = event["stepIndex"]?.number.flatMap { Int(exactly: $0) } ?? job.stepIndex

        let name = event["hookEventName"]?.string ?? ""
        let tool = event["toolCall"]?["name"]?.text ?? ""
        let args = event["toolCall"]?["args"]?.decodedArgument

        if isSubagent {
            var ids = Set(job.activeSubagentIds)
            if name == "Stop" { ids.remove(conversation) } else { ids.insert(conversation) }
            job.activeSubagentIds = ids.sorted()
        }

        switch name {
        case "SessionStart", "PreInvocation":
            if !isSubagent {
                if !job.isActive { job.startedAt = now; job.steps = []; job.focus = ""; job.currentStep = "" }
                job.status = .running
            }
            job.phase = name == "SessionStart" ? "Starting" : "Thinking"
            if job.currentStep.isEmpty { job.currentStep = name == "SessionStart" ? "Initializing session" : "Planning next step…" }
        case "PreToolUse" where isSubagent:
            if job.currentStep.isEmpty { job.currentStep = ToolAction.describe(tool, args) }
        case "PreToolUse":
            job.status = .running
            job.activeTool = tool.isEmpty ? job.activeTool : tool
            job.phase = "Working"
            switch tool.lowercased() {
            case "update_steps":
                job.steps = JobStep.list(from: args) ?? job.steps
                job.currentStep = job.activeStep ?? job.currentStep
            case "update_focus":
                job.focus = args?["focus"]?.decodedArgument.text ?? job.focus
                job.currentStep = job.focus.isEmpty ? job.currentStep : job.focus
            case "ask_question":
                job.status = .waiting
                job.phase = "Waiting for input"
                job.currentStep = "Waiting for your answer"
            default:
                job.phase = "Running tool"
                job.currentStep = ToolAction.describe(tool, args)
            }
        case "PostToolUse" where !isSubagent:
            job.status = .running
            job.phase = event["error"]?.text == nil ? "Processing result" : "Recovering from error"
            job.activeTool = nil
            job.currentStep = job.activeStep ?? (job.focus.isEmpty ? job.currentStep : job.focus)
        case "PostInvocation" where !isSubagent:
            if job.status != .waiting { job.phase = "Responding" }
        case "Stop" where !isSubagent:
            job.status = .completed
            job.phase = "Completed"
            job.activeTool = nil
            job.activeSubagentIds = []
            job.steps = job.steps.map { JobStep(title: $0.title, status: $0.status == "in_progress" ? "done" : $0.status) }
            job.currentStep = "Finished"
        default: break
        }

        if job.currentStep.isEmpty { job.currentStep = "Working…" }
        job.stepProgress = StepProgress(steps: job.steps)
        job.activeSubagents = job.activeSubagentIds.count
        job.updatedAt = now
        job.source = "hook"
        try? store.save(job)
        store.prune(now: now)
        return job
    }

    private static func title(_ event: JSONValue, workspace: String) -> String? {
        let name = workspace.isEmpty ? "" : (workspace as NSString).lastPathComponent
        let input = event["lastUserInput"]?.text.map { Rx.replace(#"\s+"#, in: $0, with: " ") } ?? ""
        if input.isEmpty { return name.isEmpty ? nil : name }
        let limit = name.isEmpty ? 64 : 52
        let snippet = input.count > limit ? "\(input.prefix(limit))…" : input
        return name.isEmpty ? snippet : "\(name) — \(snippet)"
    }
}

extension JobRecord {
    var activeStep: String? { steps.first { $0.status == "in_progress" }?.title }
}

enum ToolAction {
    static func describe(_ tool: String, _ args: JSONValue?) -> String {
        func arg(_ keys: String...) -> String? { keys.lazy.compactMap { args?[$0]?.decodedArgument.text }.first }
        func file(_ verb: String) -> String {
            arg("Path", "AbsolutePath", "TargetFile").map { "\(verb) \(($0 as NSString).lastPathComponent)" } ?? "\(verb) file"
        }
        if let summary = arg("toolAction", "toolSummary") { return summary }
        let low = tool.lowercased()
        switch low {
        case "": return "Working…"
        case "run_command":
            guard let cmd = arg("CommandLine", "command").map({ Rx.replace(#"\s+"#, in: $0, with: " ") }) else { return "Running shell command" }
            return "Running `\(cmd.prefix(48))\(cmd.count > 48 ? "…" : "")`"
        case "read_file", "view_file": return file("Reading")
        case "write_file", "write_to_file": return file("Writing")
        case "edit_file", "replace_file_content", "multi_replace_file_content": return file("Editing")
        case "google_search", "search_web": return "Searching the web"
        case "invoke_subagent", "swarm": return "Coordinating subagents"
        case "ask_question": return "Waiting for your answer"
        case let t where t.contains("browser"): return "Interacting with browser"
        default: return "Running \(low.replacingOccurrences(of: "_", with: " "))"
        }
    }
}
