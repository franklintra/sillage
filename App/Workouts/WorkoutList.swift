import Foundation
import HealthKit
import Observation
import SillageKit

struct WorkoutFilter: Equatable, Sendable {
    var search = ""
    var sport: String?
    var source: String?
    var year: Int?
    /// Apart from the search, which the person sees on its own.
    var isOn: Bool { sport != nil || source != nil || year != nil }
}

struct WorkoutMonth: Identifiable, Sendable {
    var id: Date
    var title: String
    var workouts: [WorkoutSummary]
    var duration: TimeInterval
    var distance: Double
}

/// The workouts of Apple Health and what the list shows of them.
@MainActor @Observable
final class WorkoutList {
    struct Choices: Sendable {
        var sports: [String] = [], sources: [String] = [], years: [Int] = []
    }

    /// What the months depend on. `version` changes with every reading of Apple Health.
    struct Request: Equatable { var filter: WorkoutFilter; var version: Int }

    private(set) var months: [WorkoutMonth]?
    private(set) var choices = Choices()
    private(set) var isEmpty = true
    private(set) var problem: WorkoutProblem?
    private(set) var version = 0
    var filter = WorkoutFilter()
    private var all: [WorkoutSummary] = []

    var request: Request { Request(filter: filter, version: version) }

    func load(_ store: HKHealthStore) async {
        let reader = HealthReader(store: store)
        do {
            // A heart rate that an app did not tie to its workout takes a query: the first time, the list does not wait for the old ones.
            if version == 0 { await show(try await reader.summaries(heartFrom: .now.addingTimeInterval(-60 * 86400))) }
            await show(try await reader.summaries())
        } catch is CancellationError {
        } catch { problem = WorkoutProblem(error) }
    }

    private func show(_ found: [WorkoutSummary]) async {
        guard found != all || version == 0 else { return problem = nil }
        choices = await Self.choices(found)
        (all, isEmpty, problem) = (found, found.isEmpty, nil)
        version += 1
    }

    func arrange() async {
        guard version > 0 else { return }
        let result = await Self.months(all, filter)
        if !Task.isCancelled { months = result }
    }

    private nonisolated static func choices(_ all: [WorkoutSummary]) async -> Choices {
        Choices(
            sports: Set(all.map(\.sport)).sorted { SportStyle.name($0).localizedStandardCompare(SportStyle.name($1)) == .orderedAscending },
            sources: Set(all.map(\.source)).sorted { $0.localizedStandardCompare($1) == .orderedAscending },
            years: Set(all.compactMap { month($0, .current).map { Calendar.current.component(.year, from: $0) } }).sorted(by: >))
    }

    /// The month on the clock of the place where the workout was, as its page shows it.
    private nonisolated static func month(_ workout: WorkoutSummary, _ calendar: Calendar) -> Date? {
        var there = calendar
        there.timeZone = workout.timeZone
        return calendar.date(from: there.dateComponents([.era, .year, .month], from: workout.start))
    }

    private nonisolated static func months(_ all: [WorkoutSummary], _ filter: WorkoutFilter) async -> [WorkoutMonth] {
        let calendar = Calendar.current
        let words = filter.search.split(separator: " ")
        var names: [String: String] = [:], months: [WorkoutMonth] = []
        for workout in all {
            if Task.isCancelled { return [] }
            if let sport = filter.sport, workout.sport != sport { continue }
            if let source = filter.source, workout.source != source { continue }
            guard let month = month(workout, calendar) else { continue }
            if let year = filter.year, calendar.component(.year, from: month) != year { continue }
            // Across time zones, the newest first is not always the latest month first.
            let known = months.lastIndex { $0.id == month }
            let title = known.map { months[$0].title } ?? month.formatted(.dateTime.month(.wide).year())
            if !words.isEmpty {
                let name = names[workout.sport] ?? SportStyle.name(workout.sport)
                names[workout.sport] = name
                let text = "\(name) \(workout.source) \(title)"
                guard words.allSatisfy({ text.localizedStandardContains($0) }) else { continue }
            }
            if known == nil { months.append(WorkoutMonth(id: month, title: title, workouts: [], duration: 0, distance: 0)) }
            let index = known ?? months.count - 1
            months[index].workouts.append(workout)
        }
        for index in months.indices {
            let once = months[index].workouts.once
            months[index].duration = once.reduce(0) { $0 + $1.duration }
            months[index].distance = once.reduce(0) { $0 + ($1.distance ?? 0) }
        }
        return months
    }
}
