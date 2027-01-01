import Foundation
import SillageKit

/// The sleep that ended on a day, naps included, by the rule of the exports (`SleepTime`).
struct SleepNight: Sendable, Equatable, Identifiable {
    /// The midnight that starts the day of the waking up.
    var day: Date
    /// Hours by stage: deep, core, rem, asleep (no stage known) and awake.
    var hours: [String: Double]
    var id: Date { day }
    /// Hours asleep, all stages.
    var asleep: Double { hours.filter { $0.key != "awake" }.values.reduce(0, +) }

    static let stages = ["deep", "core", "rem", "asleep", "awake"]

    static func nights(_ stretches: [SleepTime.Stretch], calendar: Calendar) -> [SleepNight] {
        Dictionary(grouping: SleepTime.nights(stretches)) { calendar.startOfDay(for: $0.end) }.map { day, nights in
            SleepNight(day: day, hours: nights.reduce(into: [:]) { $0.merge($1.stages, uniquingKeysWith: +) })
        }.sorted { $0.day < $1.day }
    }
}
