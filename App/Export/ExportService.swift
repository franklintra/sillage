import Foundation
import SillageKit

/// What an export holds. Saved as a preset, and used by the Shortcuts actions.
struct ExportRequest: Codable, Hashable, Sendable {
    var format = ExportFormat.pdf
    var from: Date
    var to: Date
    var grain = Grain.day
    /// Names of measures. Empty: none.
    var measures: [String] = []
    var includesWorkouts = true
    /// Only these workouts. nil: all those of the period.
    var workouts: [UUID]?
}

enum ExportService {
    /// Reads Apple Health and writes the files in a temporary folder of their own. `progress` goes from 0 to 1.
    static func run(_ request: ExportRequest, reader: HealthReader, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> [URL] { [] }
}
