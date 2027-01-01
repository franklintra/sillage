import Foundation
import HealthKit
import SillageKit
import SwiftUI

/// The two heart rates that the zones and the training load start from.
struct HeartSettings: Sendable, Equatable {
    var maximum: Double
    var resting: Double
    /// Banister's formula has other numbers for women.
    var isFemale = false

    static let maximumRange = 120.0...230.0, restingRange = 30.0...110.0
    private static let maximumKey = "heart.maximum", restingKey = "heart.resting"

    var zones: HeartZones { HeartZones(maximum: maximum, resting: resting) }

    /// What the person chose, else the defaults. Async so that the question to Apple Health leaves the main thread.
    static func current(_ store: HKHealthStore) async -> HeartSettings {
        var settings = defaults(store)
        if let saved = UserDefaults.standard.object(forKey: maximumKey) as? Double, maximumRange.contains(saved) { settings.maximum = saved }
        if let saved = UserDefaults.standard.object(forKey: restingKey) as? Double, restingRange.contains(saved) { settings.resting = saved }
        return settings
    }

    static func standard(_ store: HKHealthStore) async -> HeartSettings { defaults(store) }

    /// Keeps only what differs from the default, so that the default still follows the age.
    func save(over standard: HeartSettings) {
        for (key, value, usual) in [(Self.maximumKey, maximum, standard.maximum), (Self.restingKey, resting, standard.resting)] {
            if value == usual { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set(value, forKey: key) }
        }
    }

    private static func defaults(_ store: HKHealthStore) -> HeartSettings {
        var settings = HeartSettings(maximum: 190, resting: 60)
        // Both throw without the permission, or while the phone is locked.
        if let birth = try? store.dateOfBirthComponents(), let date = Calendar(identifier: .gregorian).date(from: birth),
           let age = Calendar(identifier: .gregorian).dateComponents([.year], from: date, to: .now).year, (5...110).contains(age) {
            settings.maximum = (208 - 0.7 * Double(age)).rounded()      // Tanaka, 2001
        }
        settings.isFemale = (try? store.biologicalSex())?.biologicalSex == .female
        return settings
    }
}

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
