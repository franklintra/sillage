import Foundation
import HealthKit
import Observation
import SillageKit

@MainActor @Observable
final class DashboardModel {
    enum Problem: Equatable { case locked, other(String) }

    /// What the numbers on the screen were read for. The same again reads nothing.
    struct Key: Equatable {
        var range: DashboardRange
        var lastRun: Date?
        /// What the person chose for the heart rate, 0 for nothing.
        var maximum: Double
        var resting: Double
        /// How often the app came back to the screen. The numbers must not wait for the sync, which can stop or take hours.
        var visit = 0
        var day = Calendar.current.startOfDay(for: .now)
    }

    private(set) var cards: [String: MeasureCardData] = [:]
    private(set) var training: TrainingData?
    /// The range that `cards` shows: it stays on the screen while the next one is read.
    private(set) var shown = DashboardRange.month
    private(set) var problem: Problem?
    private(set) var loaded: Key?
    /// The cards are there. The training can follow later: it reads every workout.
    private(set) var hasCards = false
    /// The last reading of each measure that has data. nil before the first look.
    private(set) var measures: [String: Date]?

    func load(_ key: Key, store: HKHealthStore, force: Bool = false) async {
        guard force || loaded != key else { return }
        let reader = HealthReader(store: store)
        do {
            async let cards = Self.read(reader, key.range)
            async let training = TrainingData.read(reader, heart: HeartSettings.current(store))
            let new = try await cards
            try Task.checkCancellation()
            (self.cards, shown, problem, hasCards) = (new, key.range, nil, true)
            let sport = try await training
            try Task.checkCancellation()
            (self.training, loaded) = (sport, key)
        } catch {
            // The view went away or asked for another range: what it shows stays right.
            guard !Task.isCancelled else { return }
            problem = Self.problem(error)
        }
    }

    func findMeasures(_ store: HKHealthStore) async {
        do {
            measures = try await HealthReader(store: store).spans().compactMapValues(\.last)
            problem = nil
        } catch {
            guard !Task.isCancelled else { return }
            problem = Self.problem(error)
        }
    }

    nonisolated static func problem(_ error: Error) -> Problem {
        (error as? HKError)?.code == .errorDatabaseInaccessible ? .locked : .other(error.localizedDescription)
    }

    private nonisolated static func read(_ reader: HealthReader, _ range: DashboardRange) async throws -> [String: MeasureCardData] {
        let calendar = Calendar.current, now = Date.now, today = calendar.startOfDay(for: now)
        // Twice the range: the trend compares it with the one before.
        let start = calendar.date(byAdding: .day, value: 1 - 2 * range.rawValue, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        return try await MeasureHistory.read(KeyMeasure.allCases.map(\.rawValue), reader: reader, from: start, to: end, calendar: calendar)
            .compactMapValues { MeasureCardData($0, days: range.rawValue, step: range.step, now: now, calendar: calendar) }
    }
}

/// The cards in the order of the person, kept as `name,-hidden,name`.
struct CardOrder: RawRepresentable, Equatable {
    static let training = "training"
    static let all = [KeyMeasure.steps.rawValue, KeyMeasure.sleep.rawValue, training] + KeyMeasure.allCases.map(\.rawValue).filter { !["step_count", "sleep_analysis"].contains($0) }

    var names: [String]
    var hidden: Set<String>

    init() { (names, hidden) = (Self.all, []) }

    init?(rawValue: String) {
        let parts = rawValue.split(separator: ",").map(String.init)
        hidden = Set(parts.filter { $0.hasPrefix("-") }.map { String($0.dropFirst()) })
        names = parts.map { $0.hasPrefix("-") ? String($0.dropFirst()) : $0 }.filter(Self.all.contains)
        // A card that a later version adds comes last.
        names += Self.all.filter { !names.contains($0) }
    }

    var rawValue: String { names.map { hidden.contains($0) ? "-" + $0 : $0 }.joined(separator: ",") }
    var visible: [String] { names.filter { !hidden.contains($0) } }
}
