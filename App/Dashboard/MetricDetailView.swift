import Charts
import SillageKit
import SwiftUI

/// One measure over years, by day, week or month.
struct MetricDetailView: View {
    enum Step: String, CaseIterable, Identifiable {
        case day, week, month
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .day: "Day"
            case .week: "Week"
            case .month: "Month"
            }
        }
        var component: Calendar.Component { self == .day ? .day : self == .week ? .weekOfYear : .month }
        /// How far back the chart scrolls: thousands of bars would make it slow.
        var years: Int { self == .day ? 1 : self == .week ? 4 : 15 }
        /// Seconds that the chart shows at once.
        var window: TimeInterval { (self == .day ? 31 : self == .week ? 182 : 730) * 86400 }
    }

    private struct Loaded {
        var step: Step
        var history: MeasureHistory
        var buckets: [MeasureHistory.Bucket]
        var entries: [MeasureEntry]
    }

    let name: String
    @Environment(Exporter.self) private var exporter
    @State private var step = Step.day
    @State private var loaded: Loaded?
    @State private var isReading = true
    @State private var problem: DashboardModel.Problem?
    @State private var position = Date.now
    @State private var touched: Date?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Step", selection: $step) { ForEach(Step.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                if let problem { ProblemLabel(problem: problem) }
                if let loaded, !loaded.buckets.isEmpty {
                    content(loaded)
                } else if isReading {
                    ProgressView("Reading Apple Health").frame(maxWidth: .infinity).padding(.vertical, 80)
                } else if problem == nil {
                    ContentUnavailableView("No data in this period", systemImage: MeasureLook(name).symbol, description: Text("A longer step goes further back."))
                }
            }
            .padding()
            .frame(maxWidth: 800)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(Text(verbatim: MeasureLook(name).title))
        .navigationBarTitleDisplayMode(.inline)
        // Coming back from the values must not read again and lose the place in the chart.
        .task(id: step) { if loaded?.step != step { await read() } }
        .refreshable { await read() }
    }

    @ViewBuilder private func content(_ loaded: Loaded) -> some View {
        let shown = loaded.buckets.filter { $0.start >= position.addingTimeInterval(-86400) && $0.start < position.addingTimeInterval(loaded.step.window) }
        let selected = touched.flatMap { date in loaded.buckets.last { $0.start <= date } }
        VStack(alignment: .leading, spacing: 12) {
            header(loaded, selected ?? shown.last ?? loaded.buckets[loaded.buckets.count - 1])
            if loaded.buckets.count > 1 {
                MeasureChart(history: loaded.history, buckets: loaded.buckets, step: loaded.step.component, selected: selected)
                    .chartScrollableAxes(.horizontal)
                    .chartXVisibleDomain(length: loaded.step.window)
                    .chartScrollPosition(x: $position)
                    .chartXSelection(value: $touched)
                    .frame(height: 300)
                    .accessibilityLabel(Text(verbatim: MeasureLook(name).title))
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        .sensoryFeedback(.selection, trigger: selected?.start)

        statistics(loaded, shown.isEmpty ? loaded.buckets : shown)

        NavigationLink {
            MeasureValuesView(title: MeasureLook(name).title, rows: loaded.buckets.reversed().map { ($0.start, date($0, loaded.step), text($0.value, loaded.history)) })
        } label: { Label("All values", systemImage: "tablecells").frame(maxWidth: .infinity) }
        .buttonStyle(.bordered).controlSize(.large)

        if !loaded.entries.isEmpty { entries(loaded.entries) }
    }

    private func entries(_ all: [MeasureEntry]) -> some View {
        func rows(_ some: some Sequence<MeasureEntry>) -> [(start: Date, date: String, value: String)] {
            some.map { ($0.start, $0.start.formatted(.dateTime.day().month().year().hour().minute()), $0.text) }
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Entries").font(.headline)
            ForEach(Array(rows(all.prefix(5)).enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 2) {
                    if !row.value.isEmpty { Text(verbatim: row.value).font(.subheadline) }
                    Text(verbatim: row.date).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if all.count > 5 {
                NavigationLink("All entries") { MeasureValuesView(title: MeasureLook(name).title, rows: rows(all)) }.font(.subheadline)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }

    private func header(_ loaded: Loaded, _ bucket: MeasureHistory.Bucket) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: text(bucket.value, loaded.history)).font(.title.bold()).monospacedDigit()
            HStack(spacing: 4) {
                Text(verbatim: date(bucket, loaded.step))
                if loaded.step != .day { Text("average per day") }
            }
            .font(.subheadline).foregroundStyle(.secondary)
            if !bucket.stages.isEmpty {
                let parts = SleepNight.stages.compactMap { stage in
                    bucket.stages[stage].map { String(localized: SleepNight.title(stage)) + "\u{A0}" + MeasureText.time(hours: $0) }
                }
                Text(verbatim: parts.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func statistics(_ loaded: Loaded, _ shown: [MeasureHistory.Bucket]) -> some View {
        // The total of today still grows: it would always be the lowest.
        let whole = shown.filter { !$0.isPartial }, all = whole.isEmpty ? shown : whole
        let lowest = all.min { $0.low < $1.low }, highest = all.max { $0.high < $1.high }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12, alignment: .top)], spacing: 12) {
            tile("Average", MeasureHistory.mean(all.map(\.value)), nil, loaded)
            tile("Lowest", lowest?.low, lowest, loaded)
            tile("Highest", highest?.high, highest, loaded)
        }
    }

    private func tile(_ title: LocalizedStringKey, _ value: Double?, _ bucket: MeasureHistory.Bucket?, _ loaded: Loaded) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: value.map { text($0, loaded.history) } ?? "–").font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            if let bucket { Text(verbatim: date(bucket, loaded.step)).font(.caption).foregroundStyle(.secondary) }
            else { Text("Of what the chart shows").font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private func text(_ value: Double, _ history: MeasureHistory) -> String { MeasureText.full(value, unit: history.unit, name: name) }

    private func date(_ bucket: MeasureHistory.Bucket, _ step: Step) -> String {
        switch step {
        case .day: return MeasureText.day(bucket.start)
        case .week:
            let end = Calendar.current.date(byAdding: .day, value: 6, to: bucket.start) ?? bucket.start
            return (bucket.start..<end).formatted(.interval.day().month().year())
        case .month: return bucket.start.formatted(.dateTime.month(.wide).year())
        }
    }

    private func read() async {
        isReading = true
        defer { isReading = false }
        do {
            let new = try await Self.load(name, step, HealthReader(store: exporter.store))
            try Task.checkCancellation()
            touched = nil
            loaded = new
            problem = nil
            let last = new?.buckets.last?.start ?? .now
            let end = Calendar.current.dateInterval(of: step.component, for: last)?.end ?? last
            position = end.addingTimeInterval(-step.window)
        } catch {
            guard !Task.isCancelled else { return }
            problem = DashboardModel.problem(error)
        }
    }

    private nonisolated static func load(_ name: String, _ step: Step, _ reader: HealthReader) async throws -> Loaded? {
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        let start = calendar.date(byAdding: .year, value: -step.years, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? .now
        guard let history = try await MeasureHistory.read([name], reader: reader, from: start, to: end, calendar: calendar)[name] else { return nil }
        return Loaded(step: step, history: history, buckets: history.buckets(step.component, calendar: calendar),
                      entries: try await MeasureEntry.read(name, reader: reader, from: start, to: end))
    }
}

/// The numbers of a chart, newest first.
struct MeasureValuesView: View {
    let title: String
    let rows: [(start: Date, date: String, value: String)]

    var body: some View {
        List(Array(rows.enumerated()), id: \.offset) { _, row in
            LabeledContent { Text(verbatim: row.value).monospacedDigit() } label: { Text(verbatim: row.date) }
        }
        .navigationTitle(Text(verbatim: title))
        .navigationBarTitleDisplayMode(.inline)
    }
}
