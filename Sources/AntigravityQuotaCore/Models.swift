import Foundation

public enum SyncStatus: String, Codable, Sendable { case ok, stale, error, byok, noData = "no_data" }
public enum QuotaWindow: String, Codable, Sendable { case fiveHour = "five_hour", weekly, shared, other }
public enum QuotaCategory: String, Codable, Sendable { case gemini, partner, other }

public struct QuotaBucket: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var models: String
    public var category: QuotaCategory
    public var window: QuotaWindow
    public var remainingPercent: Int?
    public var remainingAmount: String?
    public var resetTime: Date?
    public var resetInSeconds: Int?
    public var statusLabel: String?
    public var resetLabel: String?

    public init(id: String, label: String, models: String = "", category: QuotaCategory = .gemini, window: QuotaWindow,
                percent: Int?, amount: String? = nil, resetTime: Date? = nil, resetInSeconds: Int? = nil,
                statusLabel: String? = nil, resetLabel: String? = nil) {
        self.id = id; self.label = label; self.models = models; self.category = category; self.window = window
        self.remainingPercent = percent; self.remainingAmount = amount
        self.resetTime = resetTime; self.resetInSeconds = resetInSeconds
        self.statusLabel = statusLabel; self.resetLabel = resetLabel
    }

    public func liveResetSeconds(now: Date) -> Int? {
        if let resetTime { return max(0, Int(resetTime.timeIntervalSince(now))) }
        return resetInSeconds.map { max(0, $0) }
    }
}

public struct StateSnapshot: Codable, Equatable, Sendable {
    public struct Account: Codable, Equatable, Sendable {
        public var email: String?
        public var byokActive: Bool
        public init(email: String? = nil, byokActive: Bool = false) { self.email = email; self.byokActive = byokActive }
    }
    public struct Plan: Codable, Equatable, Sendable {
        public var name: String
        public var kind: String
        public var isWorkspace: Bool
        public var isPayg: Bool
        public init(name: String, kind: String = "personal_pro") {
            self.name = name; self.kind = kind
            isWorkspace = ["workspace_team", "workspace_payg", "enterprise"].contains(kind)
            isPayg = ["workspace_payg", "gcp_payg"].contains(kind)
        }
    }
    public struct Credits: Codable, Equatable, Sendable {
        public var balance: Double?
        public var overagesEnabled: Bool?
        public init(balance: Double? = nil, overagesEnabled: Bool? = nil) { self.balance = balance; self.overagesEnabled = overagesEnabled }
    }
    public struct Cost: Codable, Equatable, Sendable {
        public var totalUsd: Double?
        public var subagentUsd: Double?
        public var estimated: Bool
    }

    public var schemaVersion = 1
    public var status: SyncStatus
    public var source: String
    public var updatedAt: Date
    public var error: String?
    public var account: Account
    public var plan: Plan
    public var buckets: [QuotaBucket]
    public var credits: Credits
    public var cost: Cost?
    public var agentState: String
    public var workspaceNote: String?
    public var workspaceCycle: String?

    public init(status: SyncStatus, source: String, updatedAt: Date, error: String? = nil, account: Account = .init(),
                plan: Plan, buckets: [QuotaBucket] = [], credits: Credits = .init(), cost: Cost? = nil,
                agentState: String = "idle", workspaceNote: String? = nil, workspaceCycle: String? = nil) {
        self.status = status; self.source = source; self.updatedAt = updatedAt; self.error = error
        self.account = account; self.plan = plan; self.buckets = buckets; self.credits = credits; self.cost = cost
        self.agentState = agentState; self.workspaceNote = workspaceNote; self.workspaceCycle = workspaceCycle
    }
}

public enum JobStatus: String, Codable, Sendable { case running, waiting, completed, error, idle }

public struct StepProgress: Codable, Equatable, Sendable {
    public var completed: Int
    public var total: Int
    public var inProgress: Int
    public init(completed: Int, total: Int, inProgress: Int = 0) { self.completed = completed; self.total = total; self.inProgress = inProgress }

    init?(steps: [JobStep]) {
        guard !steps.isEmpty else { return nil }
        self.init(completed: steps.filter { $0.status == "done" }.count, total: steps.count,
                  inProgress: steps.filter { $0.status == "in_progress" }.count)
    }
}

public struct JobStep: Codable, Equatable, Sendable {
    public var title: String
    public var status: String

    /// Reads the `steps` argument of an `update_steps` tool call.
    static func list(from args: JSONValue?) -> [JobStep]? {
        args?["steps"]?.decodedArgument.array?.compactMap { s in
            s["title"]?.text.map { JobStep(title: $0, status: s["status"]?.text?.lowercased() ?? "pending") }
        }
    }
}

public struct JobRecord: Codable, Equatable, Sendable, Identifiable {
    public var schemaVersion = 1
    public var id: String
    public var environment: String
    public var environmentLabel: String
    public var title: String
    public var workspace: String
    public var model: String
    public var status: JobStatus
    public var phase: String
    public var focus: String
    public var currentStep: String
    public var steps: [JobStep]
    public var stepProgress: StepProgress?
    public var stepIndex: Int?
    public var activeTool: String?
    public var activeSubagentIds: [String]
    public var activeSubagents: Int
    public var backgroundTasks: Int
    public var startedAt: Date
    public var updatedAt: Date
    public var source: String

    public init(id: String, environment: String = "app", environmentLabel: String = "", title: String = "Antigravity Job",
                status: JobStatus, phase: String = "Working", currentStep: String = "Working…", stepProgress: StepProgress? = nil,
                activeSubagents: Int = 0, startedAt: Date, updatedAt: Date, source: String = "hook") {
        self.id = id; self.environment = environment; self.environmentLabel = environmentLabel; self.title = title
        workspace = ""; model = ""; self.status = status; self.phase = phase; focus = ""; self.currentStep = currentStep
        steps = []; self.stepProgress = stepProgress; activeSubagentIds = []; self.activeSubagents = activeSubagents
        backgroundTasks = 0; self.startedAt = startedAt; self.updatedAt = updatedAt; self.source = source
    }

    var isActive: Bool { status == .running || status == .waiting }
}
