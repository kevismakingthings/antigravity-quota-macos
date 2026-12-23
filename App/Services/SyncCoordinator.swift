import AntigravityQuotaCore
import AppKit
import Combine

@MainActor
final class SyncCoordinator: ObservableObject {
    @Published private(set) var vm = ViewModel.build(state: nil, now: Date())
    @Published private(set) var isSyncing = false
    @Published var configError: String?

    let preferences: Preferences
    private let paths = DataPaths.standard()
    private let widget = WidgetPublisher()
    private var state: StateSnapshot?
    private var jobs: [JobRecord] = []
    private var alerts = AlertTracker()
    private var demoStart = Date()
    private var isScanning = false
    private var timers: [Timer] = []
    private var watchers: [any DispatchSourceFileSystemObject] = []
    private var subscriptions: Set<AnyCancellable> = []

    private var store: JobStore { JobStore(directory: paths.jobs) }

    init(preferences: Preferences) { self.preferences = preferences }

    func start() {
        try? FileManager.default.createDirectory(at: paths.jobs, withIntermediateDirectories: true)
        HookInstaller.refreshHelper()
        watch(paths.jobs.deletingLastPathComponent()) { $0.reload() }
        watch(paths.jobs) { $0.reload() }
        // Only look for refresh requests here: reacting to our own widget.json writes would loop.
        if let container = widget.container { watch(container) { $0.syncIfWidgetAsked() } }

        every(300) { $0.sync() }
        every(10) { $0.scanJobs() }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .delay(for: .seconds(3), scheduler: RunLoop.main) // let the network come back
            .sink { [weak self] _ in self?.sync() }.store(in: &subscriptions)
        preferences.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.rebuild() }.store(in: &subscriptions)

        reload()
        scanJobs()
        sync()
    }

    func sync() {
        guard !isSyncing else { return }
        isSyncing = true
        let previous = FileStore.read(StateSnapshot.self, from: paths.state)
        let paths = paths, store = store
        Task {
            defer { isSyncing = false; reload() }
            guard let agy = await AgyClient.locate() else {
                let missing = AgyUsageParser.normalize(raw: nil, source: "agy_usage", settings: .read(), previous: previous,
                                                       error: "Antigravity CLI (agy) not found. Install it, or turn on Demo Mode in Settings.", now: Date())
                try? FileStore.write(missing, to: paths.state)
                return
            }
            let state = await AgyClient.fetchState(agy, previous: previous)
            try? FileStore.write(state, to: paths.state)
            if let list = try? await AgyClient.run(agy, ["conversations", "list"], timeout: 10), list.exitCode == 0 {
                ConversationsParser.apply(ConversationsParser.parse(list.output), store: store, now: Date())
            }
        }
    }

    func setOverages(_ on: Bool) {
        guard !preferences.demoMode else { return }
        attempt {
            try CLISettings.setOverages(on)
            if var current = state {
                current.credits.overagesEnabled = on
                try FileStore.write(current, to: paths.state)
            }
        }
        reload()
    }

    /// Runs a config change and surfaces any failure in Settings and the popover.
    func attempt(_ change: () throws -> Void) {
        do { try change(); configError = nil } catch { configError = error.localizedDescription }
        rebuild()
    }

    // MARK: Updates

    private func scanJobs() {
        guard !isScanning else { return }
        isScanning = true
        let store = store
        Task {
            await Task.detached(priority: .utility) {
                let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini"), now = Date()
                TranscriptScanner.scan(geminiRoot: root, store: store, now: now,
                                       conversations: ConversationInfo.recent(geminiRoot: root))
                store.prune(now: now)
            }.value
            isScanning = false
            reload()
        }
    }

    private func reload() {
        state = FileStore.read(StateSnapshot.self, from: paths.state) ?? state
        jobs = store.loadAll()
        let jobEvents = alerts.jobEvents(for: jobs)
        let quotaEvents = state.map { alerts.quotaEvents(for: $0, warnAt: preferences.warnThreshold) } ?? []
        if !preferences.demoMode {
            if preferences.jobNotifications { NotificationService.post(jobEvents) }
            if preferences.quotaNotifications { NotificationService.post(quotaEvents) }
        }
        rebuild()
    }

    private func syncIfWidgetAsked() { if widget.takeRefreshRequest() { sync() } }

    private func rebuild() {
        let now = Date(), demo = preferences.demoMode
        if demo && now.timeIntervalSince(demoStart) > 1800 { demoStart = now }
        let state = demo ? preferences.demoScenario.state(now: demoStart) : state
        let jobs = demo ? preferences.demoScenario.jobs(now: now) : jobs
        var next = ViewModel.build(state: state, jobs: jobs, now: now, warnAt: preferences.warnThreshold,
                                   showJobsInMenuBar: preferences.showJobs && preferences.showJobsInMenuBar)
        if let configError { next.alert = .init(tone: .danger, text: configError) }
        if next != vm { vm = next }
        widget.publish(WidgetSnapshot(state: state, jobs: preferences.showJobs ? jobs : [], warnAt: preferences.warnThreshold))
    }

    // MARK: Triggers

    private func every(_ seconds: TimeInterval, _ action: @escaping @MainActor (SyncCoordinator) -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        timer.tolerance = seconds / 10
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    /// Atomic writes rename files into place, which shows up as a write on the directory.
    private func watch(_ directory: URL, _ action: @escaping @MainActor (SyncCoordinator) -> Void) {
        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { if let self { action(self) } } }
        source.setCancelHandler { close(fd) }
        source.resume()
        watchers.append(source)
    }
}
