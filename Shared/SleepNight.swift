import Foundation

/// A piece of sleep as one device wrote it. `stage` is a name of `SleepStage`.
struct SleepPiece: Sendable {
    var start: Date
    var end: Date
    var stage: String
    var source: String
}

/// The sleep that ended on a day, as the device that saw the most of it counted.
struct SleepNight: Codable, Sendable, Equatable, Identifiable {
    /// The midnight that starts the day of the waking up.
    var day: Date
    /// Hours by stage: deep, core, rem, asleep (no stage known) and awake.
    var hours: [String: Double]
    var id: Date { day }
    /// Hours asleep, all stages.
    var asleep: Double { hours.filter { $0.key != "awake" }.values.reduce(0, +) }

    static let stages = ["deep", "core", "rem", "asleep", "awake"]

    /// A day of sleep goes from 18:00 to 18:00. Two devices do not agree on a night, and their sum would
    /// count it twice: one of them is chosen, first for its stages, then for the time asleep.
    static func nights(_ pieces: [SleepPiece], calendar: Calendar) -> [SleepNight] {
        let byDay = Dictionary(grouping: pieces.filter { $0.end > $0.start }) { piece in
            calendar.startOfDay(for: calendar.date(byAdding: .hour, value: 6, to: piece.end) ?? piece.end)
        }
        return byDay.compactMap { day, pieces in
            let nights = Dictionary(grouping: pieces, by: \.source).sorted { $0.key < $1.key }.map { SleepNight(day: day, hours: hours($0.value)) }
            let best = nights.filter { $0.asleep > 0 }.max { ($0.hasStages ? 1 : 0, $0.asleep) < ($1.hasStages ? 1 : 0, $1.asleep) }
            return best
        }.sorted { $0.day < $1.day }
    }

    private var hasStages: Bool { ["deep", "core", "rem"].contains { hours[$0] != nil } }

    private static func hours(_ pieces: [SleepPiece]) -> [String: Double] {
        var result: [String: Double] = [:]
        for stage in ["deep", "core", "rem", "awake"] { result[stage] = covered(pieces.filter { $0.stage == stage }) }
        let staged = ["deep", "core", "rem"].compactMap { result[$0] }.reduce(0, +)
        result["asleep"] = covered(pieces.filter { !["awake", "in_bed"].contains($0.stage) }) - staged
        return result.filter { $0.value > 0.001 }
    }

    /// Hours that the pieces cover, those that overlap counted once.
    private static func covered(_ pieces: [SleepPiece]) -> Double {
        var total = 0.0, reached = Date.distantPast
        for piece in pieces.sorted(by: { $0.start < $1.start }) where piece.end > reached {
            total += piece.end.timeIntervalSince(max(piece.start, reached))
            reached = piece.end
        }
        return total / 3600
    }
}
