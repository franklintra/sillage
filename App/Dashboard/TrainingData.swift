import Foundation
import SillageKit

/// Everything that the training card and screen show, computed away from the main thread.
struct TrainingData: Sendable {
    struct Week: Sendable, Identifiable {
        var start: Date
        var sport: String
        var hours: Double
        var id: String { "\(start.timeIntervalSince1970) \(sport)" }
    }

    struct Year: Sendable, Identifiable {
        struct Point: Sendable, Identifiable {
            /// In one leap year for all, so that the lines lie over each other.
            var date: Date
            var hours: Double
            var id: Date { date }
        }
        var year: Int
        var points: [Point]
        /// Up to the day of the year that is today.
        var toDate: Double
        var total: Double
        var id: Int { year }
    }

    struct Session: Sendable {
        var start: Date
        var sport: String
        var hours: Double
    }

    /// Stands for all the sports after the first four. Also the name of a workout without a sport.
    static let other = "Other"

    var days: [TrainingLoad.Day]
    var sessions: [Session]
    /// The sports with a colour of their own, most time first, over the whole history: a change of period does not repaint them.
    var sports: [String]
    var weeks: [Week]
    var years: [Year]
    var hasHeartRate: Bool

    static func read(_ reader: HealthReader, heart: HeartSettings, now: Date = .now, calendar: Calendar = .current) async throws -> TrainingData? {
        // The charts go back a year, and a load of the year before weighs nothing in them.
        let workouts = try await reader.summaries(heartFrom: calendar.date(byAdding: .year, value: -2, to: now) ?? .distantPast).once
        guard !workouts.isEmpty else { return nil }
        let loads = workouts.map {
            (date: $0.start, load: TrainingLoad.trimp(minutes: $0.duration / 60, heartRate: $0.heartRate, resting: heart.resting, maximum: heart.maximum, isFemale: heart.isFemale))
        }
        let sessions = workouts.map { Session(start: $0.start, sport: $0.sport, hours: $0.duration / 3600) }
        let ranked = totals(sessions).map(\.sport).filter { $0 != other }
        let sports = Array(ranked.prefix(4))
        let weeks = Dictionary(grouping: sessions) { calendar.dateInterval(of: .weekOfYear, for: $0.start)?.start ?? $0.start }.flatMap { start, all in
            Dictionary(grouping: all) { sports.contains($0.sport) ? $0.sport : other }.map { Week(start: start, sport: $0, hours: $1.reduce(0) { $0 + $1.hours }) }
        }.sorted { ($0.start, $0.sport) < ($1.start, $1.sport) }
        return TrainingData(days: TrainingLoad.days(loads.sorted { $0.date < $1.date }, through: now, calendar: calendar), sessions: sessions, sports: sports,
                            weeks: weeks, years: years(sessions, now: now, calendar: calendar), hasHeartRate: loads.contains { $0.load > 0 })
    }

    static func totals(_ sessions: [Session]) -> [(sport: String, hours: Double)] {
        Dictionary(grouping: sessions, by: \.sport).map { (sport: $0, hours: $1.reduce(0) { $0 + $1.hours }) }
            .sorted { ($0.hours, $1.sport) > ($1.hours, $0.sport) }
    }

    func hours(from start: Date) -> Double { sessions.filter { $0.start >= start }.reduce(0) { $0 + $1.hours } }

    /// The newest four years, newest first. Also one without a workout between two others.
    private static func years(_ sessions: [Session], now: Date, calendar: Calendar) -> [Year] {
        func common(_ date: Date) -> Date {
            let parts = calendar.dateComponents([.month, .day], from: date)
            return calendar.date(from: DateComponents(year: 2024, month: parts.month, day: parts.day)) ?? date
        }
        let byYear = Dictionary(grouping: sessions) { calendar.component(.year, from: $0.start) }
        let current = calendar.component(.year, from: now), today = common(now)
        guard let first = byYear.keys.min(), first <= current else { return [] }
        return (max(first, current - 3)...current).reversed().map { year in
            var sum = 0.0, toDate = 0.0
            var points = [Year.Point(date: calendar.date(from: DateComponents(year: 2024, month: 1, day: 1)) ?? now, hours: 0)]
            for (day, hours) in Dictionary(grouping: byYear[year] ?? [], by: { common($0.start) }).mapValues({ $0.reduce(0) { $0 + $1.hours } }).sorted(by: { $0.key < $1.key }) {
                sum += hours
                if day <= today { toDate = sum }
                if points.last?.date == day { points[points.count - 1].hours = sum } else { points.append(.init(date: day, hours: sum)) }
            }
            let end = year == current ? today : calendar.date(from: DateComponents(year: 2024, month: 12, day: 31)) ?? now
            if let last = points.last, last.date < end { points.append(.init(date: end, hours: sum)) }
            return Year(year: year, points: points, toDate: toDate, total: sum)
        }
    }
}
