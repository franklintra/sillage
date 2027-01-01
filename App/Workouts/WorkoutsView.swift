import SillageKit
import SwiftUI

/// Every workout, newest first.
struct WorkoutsView: View {
    @Environment(Exporter.self) private var exporter
    @Environment(\.scenePhase) private var scene
    @State private var list = WorkoutList()

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Workouts")
                .navigationDestination(for: UUID.self) { WorkoutDetailView(id: $0) }
                .toolbar { if !list.isEmpty { ToolbarItem(placement: .primaryAction) { filters } } }
        }
        .task { await list.load(exporter.store) }
        .task(id: list.request) { await list.arrange() }
        .onChange(of: scene) { _, now in if now == .active { Task { await list.load(exporter.store) } } }
    }

    @ViewBuilder private var content: some View {
        if let months = list.months, !list.isEmpty {
            List {
                ForEach(months) { month in
                    Section {
                        ForEach(month.workouts) { workout in
                            NavigationLink(value: workout.id) { WorkoutRow(workout: workout) }
                        }
                    } header: { WorkoutMonthHeader(month: month) }
                }
            }
            .listStyle(.insetGrouped)
            .overlay { if months.isEmpty { nothingFound } }
            .searchable(text: $list.filter.search, prompt: Text("Sport, app or month"))
            .refreshable { await refresh() }
        } else if let problem = list.problem {
            WorkoutProblemView(problem: problem) { await list.load(exporter.store) }
        } else if list.months != nil {
            ScrollView {
                ContentUnavailableView {
                    Label("No workouts", systemImage: "figure.run")
                } description: {
                    Text("Apple Health has no workouts, or Sillage may not read them. Check the permission in the Settings app, under Privacy, Health.")
                }
                .containerRelativeFrame(.vertical)
            }
            .refreshable { await refresh() }
        } else {
            ProgressView("Reading the workouts")
        }
    }

    /// In a task of its own: a change of the list cancels the one of the gesture.
    private func refresh() async { await Task { await list.load(exporter.store) }.value }

    @ViewBuilder private var nothingFound: some View {
        if list.filter.isOn {
            ContentUnavailableView {
                Label("No workouts match", systemImage: "line.3.horizontal.decrease")
            } actions: { Button("Show all workouts") { list.filter = WorkoutFilter() } }
        } else {
            ContentUnavailableView.search(text: list.filter.search)
        }
    }

    private var filters: some View {
        Menu {
            Picker("Sport", selection: $list.filter.sport) {
                Text("All sports").tag(String?.none)
                ForEach(list.choices.sports, id: \.self) { Text(verbatim: SportStyle.name($0)).tag(String?.some($0)) }
            }
            .pickerStyle(.menu)
            Picker("Source", selection: $list.filter.source) {
                Text("All sources").tag(String?.none)
                ForEach(list.choices.sources, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
            }
            .pickerStyle(.menu)
            Picker("Year", selection: $list.filter.year) {
                Text("All years").tag(Int?.none)
                ForEach(list.choices.years, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
            }
            .pickerStyle(.menu)
            if list.filter.isOn {
                Button("Remove the filters", systemImage: "xmark") {
                    (list.filter.sport, list.filter.source, list.filter.year) = (nil, nil, nil)
                }
            }
        } label: {
            Label("Filter", systemImage: list.filter.isOn ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
        }
        .accessibilityValue(list.filter.isOn ? Text("On") : Text("Off"))
    }
}

private struct WorkoutMonthHeader: View {
    let month: WorkoutMonth

    var body: some View {
        let count = month.workouts.count
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: month.title.prefix(1).uppercased() + month.title.dropFirst()).font(.headline).foregroundStyle(Color.primary)
            HStack(spacing: 12) {
                Text(count == 1 ? "1 workout" : "\(count) workouts")
                Text(verbatim: WorkoutFormat.hours(month.duration))
                    .accessibilityLabel(Text(verbatim: WorkoutFormat.hours(month.duration, spoken: true)))
                if month.distance > 0 { Text(verbatim: WorkoutFormat.measure(month.distance / 1000, UnitLength.kilometers)) }
            }
            .font(.subheadline).foregroundStyle(Color.secondary)
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct WorkoutRow: View {
    let workout: WorkoutSummary
    @Environment(\.dynamicTypeSize) private var size
    @ScaledMetric(relativeTo: .title3) private var side = 40

    var body: some View {
        HStack(spacing: 12) {
            if !size.isAccessibilitySize {
                Image(systemName: SportStyle.symbol(workout.activity, indoor: workout.isIndoor))
                    .font(.title3).foregroundStyle(.tint)
                    .frame(width: side, height: side)
                    .background(.tint.opacity(0.12), in: .circle)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: SportStyle.name(workout.sport)).font(.headline)
                numbers.font(.subheadline).monospacedDigit()
                Text(verbatim: "\(workout.start.formatted(Date.FormatStyle(timeZone: workout.timeZone).weekday().day().hour().minute())) · \(workout.source)")
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(size.isAccessibilitySize ? nil : 1)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var numbers: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if let distance = workout.distance, distance > 0 {
                Text(verbatim: WorkoutFormat.distance(distance, swims: SportStyle.activity(workout.activity) == .swimming))
            }
            Text(verbatim: WorkoutFormat.clock(workout.duration))
                .accessibilityLabel(Text(verbatim: WorkoutFormat.hours(workout.duration, spoken: true)))
            if let heart = workout.heartRate {
                HStack(spacing: 3) {
                    Image(systemName: "heart.fill").imageScale(.small).foregroundStyle(.red).accessibilityHidden(true)
                    Text(verbatim: WorkoutFormat.beats(heart))
                }
            }
        }
    }
}
