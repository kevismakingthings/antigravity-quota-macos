import AntigravityQuotaCore
import AntigravityQuotaUI
import SwiftUI
import WidgetKit

struct QuotaEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot
}

struct QuotaProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuotaEntry { sample }

    func getSnapshot(in context: Context, completion: @escaping (QuotaEntry) -> Void) {
        completion(context.isPreview ? sample : entry(at: Date(), load()))
    }

    /// The app reloads this timeline when data changes. Extra entries only cover moments the
    /// display changes on its own: a quota reset, or a job going silent.
    func getTimeline(in context: Context, completion: @escaping (Timeline<QuotaEntry>) -> Void) {
        let now = Date(), snapshot = load()
        let resets = (snapshot.state?.buckets ?? []).compactMap(\.resetTime)
        let expiries = snapshot.jobs.map { $0.updatedAt.addingTimeInterval(601) }
        let dates = Set(resets + expiries).filter { $0 > now }.sorted().prefix(8)
        completion(Timeline(entries: ([now] + dates).map { entry(at: $0, snapshot) }, policy: .never))
    }

    private func load() -> WidgetSnapshot {
        WidgetShare.container.flatMap { FileStore.read(WidgetSnapshot.self, from: WidgetShare.snapshotURL(in: $0)) }
            ?? WidgetSnapshot(state: nil, jobs: [], warnAt: 20)
    }

    private func entry(at date: Date, _ snapshot: WidgetSnapshot) -> QuotaEntry { QuotaEntry(date: date, snapshot: snapshot) }
    private var sample: QuotaEntry {
        let now = Date()
        return entry(at: now, WidgetSnapshot(state: DemoScenario.pro.state(now: now), jobs: DemoScenario.pro.jobs(now: now), warnAt: 20))
    }
}

struct QuotaWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    var entry: QuotaEntry

    var body: some View {
        let vm = ViewModel.build(state: entry.snapshot.state, jobs: entry.snapshot.jobs, now: entry.date, warnAt: entry.snapshot.warnAt)
        WidgetCard(vm: vm, isLarge: family == .systemLarge, now: entry.date) {
            Button(intent: RefreshQuotaIntent()) { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain).accessibilityLabel("Refresh quota")
        }
        .containerBackground(Theme(scheme).surface, for: .widget)
    }
}

@main
struct AntigravityQuotaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShare.kind, provider: QuotaProvider()) { QuotaWidgetView(entry: $0) }
            .configurationDisplayName("Antigravity Quota")
            .description("Remaining quota, reset times and active jobs.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}
