import SillageKit
import SwiftUI

struct WorkoutDetailView: View {
    let id: UUID
    @Environment(Exporter.self) private var exporter
    @Environment(\.scenePhase) private var scene
    @State private var detail: WorkoutDetail?
    @State private var problem: WorkoutProblem?
    @State private var isGone = false
    @State private var editsHeart = false
    @State private var runner = ExportRunner()

    init(id: UUID) { self.id = id }

    var body: some View {
        Group {
            if let detail {
                page(detail)
            } else if isGone {
                ContentUnavailableView {
                    Label("Workout not found", systemImage: "figure.run")
                } description: { Text("Apple Health no longer has this workout.") }
            } else if let problem {
                WorkoutProblemView(problem: problem, retry: load)
            } else {
                ProgressView("Reading the workout")
            }
        }
        .navigationTitle(detail.map { Text(verbatim: SportStyle.name($0.workout.sport.label)) } ?? Text("Workout"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if let detail { ToolbarItem(placement: .primaryAction) { WorkoutExportMenu(id: id, hasRoute: !detail.workout.route.isEmpty, runner: runner) } } }
        .shares(runner)
        .task(id: id) { await load() }
        .onChange(of: scene) { _, now in if now == .active, problem != nil { Task { await load() } } }
    }

    private func load() async {
        problem = nil
        do {
            let found = try await WorkoutDetail.load(id, HealthReader(store: exporter.store))
            (detail, isGone) = (found, found == nil)
        } catch is CancellationError {
        } catch { problem = WorkoutProblem(error) }
    }

    private func page(_ detail: WorkoutDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                WorkoutHeader(workout: detail.workout)
                WorkoutFacts(facts: detail.facts)
                if let route = detail.route { WorkoutMapCard(route: route, rate: detail.rate) }
                if let heart = detail.heart { WorkoutHeartCard(heart: heart) { editsHeart = true } }
                WorkoutCharts(detail: detail)
                if !detail.splits.isEmpty {
                    WorkoutTable(title: "Splits", rows: detail.splits, rate: detail.rate, step: detail.splitLength)
                }
                if !detail.laps.isEmpty {
                    WorkoutTable(title: "Laps", rows: detail.laps, rate: detail.rate, step: nil)
                }
            }
            .padding()
            .frame(maxWidth: 800)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .sheet(isPresented: $editsHeart) {
            if let heart = detail.heart {
                HeartSettingsSheet(heart.settings) { settings in
                    Task { self.detail?.heart = await detail.heart(settings) }
                }
            }
        }
    }
}

struct WorkoutCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }
}

private struct WorkoutHeader: View {
    let workout: Workout

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: SportStyle.symbol(workout.activity, indoor: workout.isIndoor == true))
                .font(.largeTitle).foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: day).font(.headline)
                Text(verbatim: "\(time(workout.start)) – \(time(workout.end)) · \(workout.sourceName)").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The clock of the place where the workout was, not of where the phone is now.
    private var style: Date.FormatStyle { Date.FormatStyle(timeZone: workout.timeZone) }
    private var day: String {
        let text = workout.start.formatted(style.weekday(.wide).day().month(.wide).year())
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    private func time(_ date: Date) -> String { date.formatted(style.hour().minute()) }
}

private struct WorkoutFacts: View {
    let facts: [WorkoutDetail.Fact]
    @ScaledMetric(relativeTo: .title2) private var width = 130

    var body: some View {
        WorkoutCard {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: min(width, 260)), alignment: .topLeading)], alignment: .leading, spacing: 16) {
                ForEach(facts) { fact in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fact.title).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: fact.value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct WorkoutHeartCard: View {
    let heart: WorkoutDetail.Heart
    let edit: () -> Void
    private static let colors: [Color] = [.gray, .blue, .green, .orange, .red]

    var body: some View {
        let total = heart.times.reduce(0, +)
        WorkoutCard {
            HStack {
                Text("Heart rate zones").font(.headline)
                Spacer()
                Button("Adjust the zones", systemImage: "slider.horizontal.3", action: edit).labelStyle(.iconOnly)
            }
            if total > 0 {
                ForEach(Array(heart.times.enumerated().prefix(5)), id: \.offset) { index, time in
                    zone(index, time, time / total)
                }
            }
            if heart.load > 0 {
                Divider()
                LabeledContent {
                    Text(verbatim: WorkoutFormat.whole(heart.load)).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(.primary)
                } label: {
                    Text("Training load (TRIMP)")
                    Text("The duration, weighted by the average heart rate")
                }
            }
        }
    }

    private func zone(_ index: Int, _ time: TimeInterval, _ part: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack { name(index); Spacer(); amount(time, part) }
                VStack(alignment: .leading) { name(index); amount(time, part) }
            }
            .font(.subheadline)
            Capsule().fill(.quaternary).frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { space in Capsule().fill(Self.colors[index]).frame(width: space.size.width * part) }
                }
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func name(_ index: Int) -> some View {
        HStack(spacing: 6) {
            Text("Zone \(index + 1)")
            if let range = range(index) { Text(verbatim: range).foregroundStyle(.secondary) }
        }
    }

    private func amount(_ time: TimeInterval, _ part: Double) -> some View {
        Text(verbatim: "\(WorkoutFormat.clock(time)) · \(part.formatted(.percent.precision(.fractionLength(0))))").monospacedDigit()
    }

    private func range(_ index: Int) -> String? {
        let limits = heart.settings.zones.limits.map(WorkoutFormat.whole)
        guard limits.count == 4 else { return nil }
        return switch index {
        case 0: "< \(limits[0])"
        case 4: "≥ \(limits[3])"
        default: "\(limits[index - 1]) – \(limits[index])"
        }
    }
}

/// Splits or laps. A column without any value stays away.
private struct WorkoutTable: View {
    let title: LocalizedStringKey
    let rows: [Split]
    let rate: WorkoutFormat.Rate
    /// The length of a split in metres; nil for laps, which have no fixed one.
    let step: Double?

    var body: some View {
        WorkoutCard {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                if let step { Text(verbatim: WorkoutFormat.measure(step < 1000 ? step : step / 1000, step < 1000 ? UnitLength.meters : .kilometers)).font(.subheadline).foregroundStyle(.secondary) }
            }
            ViewThatFits(in: .horizontal) {
                table
                ScrollView(.horizontal) { table }
            }
        }
    }

    private var table: some View {
        let hasDistance = step == nil && rows.contains { $0.distance > 0 }
        let hasRate = rows.contains { $0.distance > 0 }
        let hasHeart = rows.contains { $0.heartRate != nil }
        let hasPower = rows.contains { $0.power != nil }
        let hasClimb = rows.contains { ($0.climb ?? 0) >= 1 }
        return Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
            GridRow {
                Text(verbatim: "#").gridColumnAlignment(.leading)
                if hasDistance { heading("Distance", "ruler") }
                heading("Duration", "stopwatch")
                if hasRate { Text(verbatim: rate.unit).accessibilityLabel(rate.isPace ? Text("Pace") : Text("Speed")) }
                if hasHeart { heading("Heart rate", "heart.fill") }
                if hasPower { heading("Power", "bolt.fill") }
                if hasClimb { heading("Climb", "arrow.up.right") }
            }
            .foregroundStyle(.secondary)
            ForEach(rows) { row in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    number(row)
                    if hasDistance { cell("Distance", row.distance > 0 ? distance(row.distance) : nil) }
                    cell("Duration", WorkoutFormat.clock(row.duration))
                    if hasRate { cell(rate.isPace ? "Pace" : "Speed", rate.number(distance: row.distance, duration: row.duration)) }
                    if hasHeart { cell("Heart rate", row.heartRate.map(WorkoutFormat.whole)) }
                    if hasPower { cell("Power", row.power.map { WorkoutFormat.measure($0, UnitPower.watts) }) }
                    if hasClimb { cell("Climb", row.climb.map { WorkoutFormat.measure($0, UnitLength.meters) }) }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.subheadline).monospacedDigit()
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func distance(_ metres: Double) -> String { WorkoutFormat.distance(metres, swims: rate == .perHundredMetres) }

    /// The last split is often shorter than the others, so it says how long it is.
    @ViewBuilder private func number(_ row: Split) -> some View {
        if let step, row.distance < step * 0.99 {
            Text(verbatim: distance(row.distance)).foregroundStyle(.secondary)
        } else {
            Text(verbatim: "\(row.id)").foregroundStyle(.secondary)
        }
    }

    /// VoiceOver reads a line as a whole, so each number brings the name of its column.
    private func cell(_ name: LocalizedStringResource, _ text: String?) -> some View {
        Text(verbatim: text ?? "–").frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel(Text(verbatim: "\(String(localized: name)) \(text ?? "–")"))
    }

    private func heading(_ name: LocalizedStringKey, _ symbol: String) -> some View {
        Image(systemName: symbol).accessibilityLabel(Text(name))
    }
}
