import Foundation
import HealthKit
import SillageKit

/// A measure by day, ready for the charts.
struct MeasureHistory: Sendable, Equatable {
    struct Day: Sendable, Equatable {
        var date: Date      // midnight
        var value: Double
        var low: Double?
        var high: Double?
        var stages: [String: Double] = [:]  // sleep only, hours
    }

    /// A day, a week or a month. `value` is the average of its days.
    struct Bucket: Sendable, Equatable, Identifiable {
        var start: Date
        var value: Double
        var low: Double
        var high: Double
        var stages: [String: Double]
        /// Only today, whose total still grows.
        var isPartial: Bool
        var id: Date { start }
    }

    var name: String
    var unit: String
    var isSum: Bool
    var days: [Day]

    /// The days whose value will not change much any more: the total of today is not one.
    func complete(_ calendar: Calendar) -> [Day] {
        isSum ? days.filter { !calendar.isDateInToday($0.date) } : days
    }

    func average(from start: Date, to end: Date, calendar: Calendar) -> Double? {
        Self.mean(complete(calendar).filter { $0.date >= start && $0.date < end }.map(\.value))
    }

    static func mean(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }

    func buckets(_ step: Calendar.Component, from start: Date = .distantPast, calendar: Calendar) -> [Bucket] {
        let groups = Dictionary(grouping: days.filter { $0.date >= start }) { day in
            step == .day ? day.date : calendar.dateInterval(of: step, for: day.date)?.start ?? day.date
        }
        return groups.map { start, all in
            let whole = isSum ? all.filter { !calendar.isDateInToday($0.date) } : all
            let days = whole.isEmpty ? all : whole
            var stages: [String: Double] = [:]
            for stage in Set(days.flatMap(\.stages.keys)) {
                stages[stage] = days.reduce(0) { $0 + ($1.stages[stage] ?? 0) } / Double(days.count)
            }
            return Bucket(start: start, value: Self.mean(days.map(\.value)) ?? 0, low: days.map { $0.low ?? $0.value }.min() ?? 0,
                          high: days.map { $0.high ?? $0.value }.max() ?? 0, stages: stages, isPartial: whole.isEmpty)
        }.sorted { $0.start < $1.start }
    }
}

extension MeasureHistory {
    /// The measures of `names` that have data, by name.
    static func read(_ names: [String], reader: HealthReader, from start: Date, to end: Date, calendar: Calendar = .current) async throws -> [String: MeasureHistory] {
        var result: [String: MeasureHistory] = [:]
        // By the rules of the exports, so that both show the same number. Only what counts by its time has a better unit here.
        let timed = Set(EventKind.all.filter(\.isTimed).map(\.name)), others = names.filter { !timed.contains($0) }
        if !others.isEmpty {
            for series in try await reader.series(others, from: start, to: end, grain: .day, zone: calendar.timeZone) {
                // In a sum, a point with a text is a part of the one without.
                let days = series.points.filter { $0.value.isFinite && !(series.isSum && $0.text != nil) }
                    .map { Day(date: calendar.startOfDay(for: $0.start), value: $0.value, low: $0.low, high: $0.high) }
                if !days.isEmpty { result[series.name] = MeasureHistory(name: series.name, unit: series.unit, isSum: series.isSum, days: days.sorted { $0.date < $1.date }) }
            }
        }
        for name in names where timed.contains(name) {
            try Task.checkCancellation()
            let history = name == EventKind.sleep.name
                ? MeasureHistory(name: name, unit: "hr", isSum: false, days: try await SleepNight.read(reader.store, from: start, to: end, calendar: calendar)
                    .map { Day(date: $0.day, value: $0.asleep, stages: $0.hours) })
                : try await events(name, reader: reader, from: start, to: end, calendar: calendar)
            if let history, !history.days.isEmpty { result[name] = history }
        }
        return result
    }

    /// Events by day: how many, or how many minutes for the mindful sessions.
    private static func events(_ name: String, reader: HealthReader, from start: Date, to end: Date, calendar: Calendar) async throws -> MeasureHistory? {
        guard let kind = EventKind.all.first(where: { $0.name == name }),
              let type = HKObjectType.categoryType(forIdentifier: HKCategoryTypeIdentifier(rawValue: kind.identifier)) else { return nil }
        let range = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let samples = try await reader.ifAllowed([]) {
            try await HKSampleQueryDescriptor(predicates: [.categorySample(type: type, predicate: range)], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: reader.store)
        }
        let timed = name == "mindful_minutes"
        let days = Dictionary(grouping: samples.filter { !kind.isAbsence($0.value) }) { calendar.startOfDay(for: $0.startDate) }
            .map { day, samples in
                Day(date: day, value: timed ? samples.reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) } / 60 : Double(samples.count))
            }
        return MeasureHistory(name: name, unit: timed ? "min" : "count", isSum: true, days: days.sorted { $0.date < $1.date })
    }
}

/// What a person or a device noted, as Apple Health has it: the level of a symptom, the result of an electrocardiogram.
struct MeasureEntry: Sendable {
    var start: Date
    var text: String

    /// Newest first. None for an amount, a reading, or what only counts by its time.
    static func read(_ name: String, reader: HealthReader, from start: Date, to end: Date) async throws -> [MeasureEntry] {
        guard let kind = EventKind.all.first(where: { $0.name == name }), !kind.isTimed else { return [] }
        return try await reader.series([name], from: start, to: end, grain: .raw).flatMap(\.points).reversed().map { point in
            var parts = point.text.map { [EventText.words($0)] } ?? []
            if !kind.isSum, point.value.isFinite { parts.append(MeasureText.full(point.value, unit: kind.unit, name: name)) }
            return MeasureEntry(start: point.start, text: parts.joined(separator: " · "))
        }
    }
}

/// The words of an event ("mild, cycle_start") in the language of the app.
enum EventText {
    static func words(_ text: String) -> String { text.components(separatedBy: ", ").map(word).joined(separator: ", ") }

    static func word(_ word: String) -> String {
        let key = "event." + word, found = MeasureNames.translate(key)
        return found == key ? word.replacingOccurrences(of: "_", with: " ") : found
    }
}

enum DashboardRange: Int, CaseIterable, Identifiable {
    case week = 7, month = 30, quarter = 90, year = 365
    var id: Int { rawValue }
    /// Bars of a year by day would be thinner than a point.
    var step: Calendar.Component { self == .year ? .weekOfYear : .day }
}

/// What a card shows, computed away from the main thread.
struct MeasureCardData: Sendable, Equatable {
    var history: MeasureHistory
    var newest: MeasureHistory.Day
    var average: Double
    /// Change of the average from the same number of days before, 0.05 for 5 %. nil without enough days before.
    var trend: Double?
    var buckets: [MeasureHistory.Bucket]

    init?(_ history: MeasureHistory, days: Int, step: Calendar.Component, now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: 1 - days, to: today), let before = calendar.date(byAdding: .day, value: -days, to: start),
              let newest = history.days.last(where: { $0.date >= start }) else { return nil }
        self.history = history
        self.newest = newest
        average = history.average(from: start, to: .distantFuture, calendar: calendar) ?? newest.value
        buckets = history.buckets(step, from: start, calendar: calendar)
        // A few days at the edge of the history are no period to compare with.
        let old = history.days.filter { $0.date >= before && $0.date < start }.map(\.value), now = history.days.filter { $0.date >= start }.count
        if let mean = MeasureHistory.mean(old), mean > 0, old.count * 2 >= now, now > 1 { trend = average / mean - 1 }
    }
}
