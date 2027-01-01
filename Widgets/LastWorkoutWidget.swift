import SwiftUI
import WidgetKit

struct WorkoutEntry: TimelineEntry {
    var date: Date
    var workout: WorkoutSnapshot?

    /// Made-up numbers for the gallery.
    static var sample: WorkoutEntry {
        WorkoutEntry(date: .now, workout: .init(activity: 37, sport: "Running", start: .now.addingTimeInterval(-7200), duration: 1800, distance: 5400, energy: 400, heartRate: 140))
    }
}

struct WorkoutProvider: TimelineProvider {
    func placeholder(in context: Context) -> WorkoutEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (WorkoutEntry) -> Void) {
        if context.isPreview { return completion(.sample) }
        Task { completion(await Self.entry()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<WorkoutEntry>) -> Void) {
        Task { completion(Timeline(entries: [await Self.entry()], policy: .after(NextLook.date))) }
    }

    private static func entry() async -> WorkoutEntry {
        WorkoutEntry(date: .now, workout: await LastEntry.refresh("workout") { try await WidgetHealth().lastWorkout() })
    }
}

struct LastWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LastWorkout", provider: WorkoutProvider()) { entry in
            LastWorkoutView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Last workout")
        .description("The sport, time and distance of your last workout.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct LastWorkoutView: View {
    let entry: WorkoutEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let workout = entry.workout {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Label { Text(LocalizedStringKey(workout.sport)) } icon: { Image(systemName: SportSymbol.name(activity: workout.activity)) }
                        .font(.caption.weight(.semibold)).foregroundStyle(Color("AccentColor")).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable()
                    Spacer(minLength: 0)
                    Text(verbatim: MeasureText.time(hours: workout.duration / 3600)).font(.title2.bold()).minimumScaleFactor(0.6).lineLimit(1)
                    if let distance { Text(verbatim: distance).font(.headline).foregroundStyle(.secondary) }
                    Text(verbatim: MeasureText.day(workout.start)).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                if family == .systemMedium {
                    VStack(alignment: .leading, spacing: 8) {
                        if let heart = workout.heartRate { detail("Average heart rate", MeasureText.full(heart, unit: "count/min", name: "heart_rate")) }
                        if let energy = workout.energy { detail("Active energy", MeasureText.full(energy.rounded(), unit: "kcal", name: "active_energy")) }
                        detail("Start time", workout.start.formatted(date: .omitted, time: .shortened))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .privacySensitive()
            .accessibilityElement(children: .combine)
        } else {
            NothingYet()
        }
    }

    /// Short distances, like those of a pool, in metres.
    private var distance: String? {
        guard let metres = entry.workout?.distance, metres > 0 else { return nil }
        return metres < 1000 ? "\(Int(metres))\u{A0}m" : (metres / 1000).formatted(.number.precision(.fractionLength(0...2))) + "\u{A0}km"
    }

    private func detail(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(verbatim: value).font(.subheadline.weight(.semibold))
        }
    }
}
