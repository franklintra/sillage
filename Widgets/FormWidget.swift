import AppIntents
import SwiftUI
import WidgetKit

/// The widget cannot read the settings of the app, which would take an App Group.
struct FormIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Form"
    static let description = IntentDescription("Your heart rates, for the training load. Left empty, they are the default values of the app.")

    @Parameter(title: "Maximum heart rate", inclusiveRange: (100, 240)) var maximum: Int?
    @Parameter(title: "Resting heart rate", inclusiveRange: (25, 110)) var resting: Int?
}

struct FormEntry: TimelineEntry {
    var date: Date
    var form: FormSnapshot?

    /// Made-up numbers for the gallery.
    static var sample: FormEntry { FormEntry(date: .now, form: .init(date: .now, fitness: 52, fatigue: 47, form: 5)) }
}

struct FormProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FormEntry { .sample }

    func snapshot(for intent: FormIntent, in context: Context) async -> FormEntry {
        context.isPreview ? .sample : await entry(intent)
    }

    func timeline(for intent: FormIntent, in context: Context) async -> Timeline<FormEntry> {
        Timeline(entries: [await entry(intent)], policy: .after(NextLook.date))
    }

    private func entry(_ intent: FormIntent) async -> FormEntry {
        let maximum = intent.maximum.map(Double.init), resting = intent.resting.map(Double.init)
        return FormEntry(date: .now, form: await LastEntry.refresh("form.\(intent.maximum ?? 0).\(intent.resting ?? 0)") { try await WidgetHealth().form(maximum: maximum, resting: resting) })
    }
}

struct FormWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Form", intent: FormIntent.self, provider: FormProvider()) { entry in
            FormWidgetView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Form")
        .description("Your fitness, your fatigue and the form that is left.")
        .supportedFamilies([.systemSmall])
    }
}

private struct FormWidgetView: View {
    let entry: FormEntry

    var body: some View {
        if let form = entry.form {
            VStack(alignment: .leading, spacing: 2) {
                Label("Form", systemImage: "figure.run").font(.caption.weight(.semibold)).foregroundStyle(Color("AccentColor")).widgetAccentable()
                Spacer(minLength: 0)
                Text(form.form, format: .number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false))).font(.largeTitle.bold()).monospacedDigit()
                row("Fitness", form.fitness)
                row("Fatigue", form.fatigue)
                if !Calendar.current.isDateInToday(form.date) { Text(verbatim: MeasureText.day(form.date)).font(.caption2).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .privacySensitive()
            .accessibilityElement(children: .combine)
        } else {
            NothingYet()
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: Double) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value, format: .number.precision(.fractionLength(0))).monospacedDigit()
        }
        .font(.caption)
    }
}
