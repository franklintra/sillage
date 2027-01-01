import SwiftUI

struct HeartSettingsSheet: View {
    @Environment(Exporter.self) private var exporter
    @Environment(\.dismiss) private var dismiss
    @State private var draft: HeartSettings
    @State private var standard: HeartSettings?
    private let saved: (HeartSettings) -> Void

    init(_ settings: HeartSettings, saved: @escaping (HeartSettings) -> Void) {
        _draft = State(initialValue: settings)
        self.saved = saved
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row("Maximum heart rate", $draft.maximum, HeartSettings.maximumRange)
                    row("Resting heart rate", $draft.resting, HeartSettings.restingRange)
                } footer: {
                    Text("The five zones and the training load start from these two values. The maximum comes from your age when Apple Health gives it, else it is 190.")
                }
                if let standard, standard != draft {
                    Button("Use the default values") { draft = standard }
                }
            }
            .navigationTitle("Heart rate zones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let standard { draft.save(over: standard) }
                        saved(draft)
                        dismiss()
                    }
                    .disabled(standard == nil)
                }
            }
            .task { standard = await HeartSettings.standard(exporter.store) }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ title: LocalizedStringKey, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        Stepper(value: value, in: range, step: 1) {
            LabeledContent(title) { Text(verbatim: WorkoutFormat.beats(value.wrappedValue)).monospacedDigit() }
        }
        .accessibilityValue(Text(verbatim: WorkoutFormat.beats(value.wrappedValue)))
    }
}
