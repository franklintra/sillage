import Foundation
import HealthKit
import SillageKit

/// A workout in a list: what HealthKit gives without reading every sample.
struct WorkoutSummary: Identifiable, Sendable, Hashable {
    var id: UUID
    var activity: Int
    var sport: String           // `Sport.label`, in English
    var start: Date
    var end: Date
    var duration: TimeInterval
    var distance: Double?       // m
    var energy: Double?         // kcal
    var heartRate: Double?      // average
    var maximumHeartRate: Double?
    var source: String
    var isIndoor: Bool
}

extension HealthReader {
    /// Newest first.
    func summaries(from start: Date? = nil, to end: Date? = nil) async throws -> [WorkoutSummary] { [] }

    /// A whole workout, with every sample and its route. nil when Apple Health no longer has it.
    func workout(id: UUID) async throws -> Workout? { nil }

    /// Measures by name (`Metric.name` or `EventKind.name`), in the order of `names`, those without data left out.
    func series(_ names: [String], from start: Date, to end: Date, grain: Grain, zone: TimeZone = .current) async throws -> [MetricSeries] { [] }
}
