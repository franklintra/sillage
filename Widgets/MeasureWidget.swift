import AppIntents
import Charts
import SillageKit
import SwiftUI
import WidgetKit

enum WidgetMeasure: String, AppEnum {
    case steps, sleep, restingHeartRate, variability, activeEnergy, weight, vo2Max

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Measure"
    static let caseDisplayRepresentations: [WidgetMeasure: DisplayRepresentation] = [
        .steps: "Steps", .sleep: "Sleep", .restingHeartRate: "Resting heart rate", .variability: "Heart rate variability",
        .activeEnergy: "Active energy", .weight: "Weight", .vo2Max: "VO2 max",
    ]

    var measure: KeyMeasure {
        switch self {
        case .steps: .steps
        case .sleep: .sleep
        case .restingHeartRate: .restingHeartRate
        case .variability: .variability
        case .activeEnergy: .activeEnergy
        case .weight: .weight
        case .vo2Max: .vo2Max
        }
    }
}

struct MeasureIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Measure"
    static let description = IntentDescription("The measure that the widget shows.")

    @Parameter(title: "Measure", default: .steps) var measure: WidgetMeasure
}

struct MeasureEntry: TimelineEntry {
    var date: Date
    var measure: KeyMeasure
    var snapshot: MeasureSnapshot?

    /// Made-up numbers for the gallery.
    static func sample(_ measure: KeyMeasure) -> MeasureEntry {
        let typical: Double = switch measure {
        case .steps: 8200
        case .activeEnergy: 540
        case .sleep: 7.5
        case .restingHeartRate: 52
        case .variability: 62
        case .weight: 70
        default: 48
        }
        let today = Calendar.current.startOfDay(for: .now), swing = [-0.1, 0.04, -0.05, 0.08, -0.02, 0.1, 0]
        let days = swing.enumerated().map { MeasureSnapshot.Day(date: today.addingTimeInterval(Double($0.offset - 6) * 86400), value: typical * (1 + $0.element)) }
        let unit = Metric.quantities.first { $0.name == measure.rawValue }?.unit ?? "hr"
        return MeasureEntry(date: .now, measure: measure, snapshot: .init(measure: measure, unit: unit, isSum: [.steps, .activeEnergy, .sleep].contains(measure), days: days))
    }
}

struct MeasureProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MeasureEntry { .sample(.steps) }

    func snapshot(for intent: MeasureIntent, in context: Context) async -> MeasureEntry {
        context.isPreview ? .sample(intent.measure.measure) : await entry(intent)
    }

    func timeline(for intent: MeasureIntent, in context: Context) async -> Timeline<MeasureEntry> {
        Timeline(entries: [await entry(intent)], policy: .after(NextLook.date))
    }

    private func entry(_ intent: MeasureIntent) async -> MeasureEntry {
        let measure = intent.measure.measure
        let snapshot = await LastEntry.refresh("measure." + measure.rawValue) { try await WidgetHealth().measure(measure) }
        return MeasureEntry(date: .now, measure: measure, snapshot: snapshot)
    }
}

struct MeasureWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Measure", intent: MeasureIntent.self, provider: MeasureProvider()) { entry in
            MeasureWidgetView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Measure")
        .description("The newest value of a measure, and its last days.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct MeasureWidgetView: View {
    let entry: MeasureEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot, let newest = snapshot.newest {
            let name = entry.measure.rawValue
            let number = MeasureText.number(newest.value, name), full = MeasureText.full(newest.value, unit: snapshot.unit, name: name)
            Group {
                switch family {
                case .accessoryInline:
                    Label { Text(verbatim: full) } icon: { Image(systemName: entry.measure.symbol) }
                case .accessoryCircular:
                    ZStack {
                        AccessoryWidgetBackground()
                        VStack(spacing: 0) {
                            Image(systemName: entry.measure.symbol).font(.caption)
                            Text(verbatim: number).font(.headline).minimumScaleFactor(0.5).lineLimit(1)
                        }
                        .padding(4)
                    }
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 0) {
                        title.font(.caption).widgetAccentable()
                        Text(verbatim: full).font(.headline)
                        Text(verbatim: MeasureText.day(newest.date)).font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                case .systemMedium:
                    HStack(spacing: 16) {
                        value(number, snapshot, newest)
                        chart(snapshot).frame(maxWidth: .infinity)
                    }
                default:
                    value(number, snapshot, newest)
                }
            }
            .privacySensitive()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(entry.measure.title))
            .accessibilityValue(Text(verbatim: full + ", " + MeasureText.day(newest.date)))
        } else {
            NothingYet()
        }
    }

    private var title: some View {
        Label { Text(entry.measure.title) } icon: { Image(systemName: entry.measure.symbol) }.lineLimit(1).minimumScaleFactor(0.7)
    }

    private func value(_ number: String, _ snapshot: MeasureSnapshot, _ newest: MeasureSnapshot.Day) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            title.font(.caption.weight(.semibold)).foregroundStyle(entry.measure.color).widgetAccentable()
            Spacer(minLength: 0)
            Text(verbatim: number).font(.title.bold()).minimumScaleFactor(0.5).lineLimit(1)
            let unit = MeasureText.unit(snapshot.unit, entry.measure.rawValue)
            if !unit.isEmpty { Text(verbatim: unit).font(.caption).foregroundStyle(.secondary) }
            Text(verbatim: MeasureText.day(newest.date)).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func chart(_ snapshot: MeasureSnapshot) -> some View {
        Chart(snapshot.days) { day in
            if snapshot.isSum {
                BarMark(x: .value("Date", day.date, unit: .day), y: .value("Value", day.value)).foregroundStyle(entry.measure.color).cornerRadius(2)
            } else {
                LineMark(x: .value("Date", day.date, unit: .day), y: .value("Value", day.value)).foregroundStyle(entry.measure.color)
                if snapshot.days.count < 10 { PointMark(x: .value("Date", day.date, unit: .day), y: .value("Value", day.value)).foregroundStyle(entry.measure.color).symbolSize(16) }
            }
        }
        .chartYScale(domain: .automatic(includesZero: snapshot.isSum))
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
        .chartXAxis {
            if snapshot.span < 10 {
                AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true) }
            } else {
                dateAxis(from: snapshot.days.first?.date, to: snapshot.days.last?.date, count: 2)
            }
        }
        .widgetAccentable()
    }
}
