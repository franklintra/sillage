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
        do {
            let found = try await HealthReader(store: store).summaries()
            choices = await Self.choices(found)
            (all, isEmpty, problem) = (found, found.isEmpty, nil)
            version += 1
        } catch is CancellationError {
        } catch { problem = WorkoutProblem(error) }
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
            years: Set(all.map { Calendar.current.component(.year, from: $0.start) }).sorted(by: >))
    }

    private nonisolated static func months(_ all: [WorkoutSummary], _ filter: WorkoutFilter) async -> [WorkoutMonth] {
        let calendar = Calendar.current
        let words = filter.search.split(separator: " ")
        var names: [String: String] = [:], months: [WorkoutMonth] = []
        for workout in all {
            if Task.isCancelled { return [] }
            if let sport = filter.sport, workout.sport != sport { continue }
            if let source = filter.source, workout.source != source { continue }
            guard let month = calendar.dateInterval(of: .month, for: workout.start)?.start else { continue }
            if let year = filter.year, calendar.component(.year, from: month) != year { continue }
            let title = months.last?.id == month ? months[months.count - 1].title : month.formatted(.dateTime.month(.wide).year())
            if !words.isEmpty {
                let name = names[workout.sport] ?? SportStyle.name(workout.sport)
                names[workout.sport] = name
                let text = "\(name) \(workout.source) \(title)"
                guard words.allSatisfy({ text.localizedStandardContains($0) }) else { continue }
            }
            if months.last?.id != month { months.append(WorkoutMonth(id: month, title: title, workouts: [], duration: 0, distance: 0)) }
            months[months.count - 1].workouts.append(workout)
            months[months.count - 1].duration += workout.duration
            months[months.count - 1].distance += workout.distance ?? 0
        }
        return months
    }
}
