import HealthKit
import SillageKit
import SwiftUI

extension SleepNight {
    /// The nights that ended from `start` (a midnight) to `end`.
    static func read(_ store: HKHealthStore, from start: Date, to end: Date, calendar: Calendar = .current) async throws -> [SleepNight] {
        // A day more on both sides: a night is read whole.
        let range = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-86400), end: end.addingTimeInterval(86400))
        do {
            let samples = try await HKSampleQueryDescriptor(
                predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: range)], sortDescriptors: [SortDescriptor(\.startDate)]
            ).result(for: store)
            let stretches = samples.map { SleepTime.Stretch($0.startDate, $0.endDate, stage: SleepStage.name($0.value), source: $0.sourceRevision.source.name) }
            return nights(stretches, calendar: calendar).filter { $0.day >= start && $0.day < end }
        } catch let error as HKError where error.code == .errorAuthorizationNotDetermined { return [] }
    }

    static func title(_ stage: String) -> LocalizedStringResource {
        switch stage {
        case "deep": "Deep"
        case "core": "Core"
        case "rem": "REM"
        case "awake": "Awake"
        default: "Asleep"
        }
    }

    /// Chosen to stay apart for colour-blind eyes, in both appearances.
    static func color(_ stage: String) -> Color {
        switch stage {
        case "deep": .indigo
        case "core": .cyan
        case "rem": .purple
        case "awake": .orange
        default: .gray
        }
    }
}
