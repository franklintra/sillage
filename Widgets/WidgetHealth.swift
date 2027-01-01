import Foundation
import HealthKit
import SillageKit

/// What a measure widget shows.
struct MeasureSnapshot: Codable, Sendable, Equatable {
    struct Day: Codable, Sendable, Equatable, Identifiable {
        var date: Date
        var value: Double
        var id: Date { date }
    }
    var measure: KeyMeasure
    var unit: String
    var isSum: Bool
    var days: [Day]
    var newest: Day? { days.last }
}

struct WorkoutSnapshot: Codable, Sendable, Equatable {
    var activity: Int
    var sport: String
    var start: Date
    var duration: TimeInterval
    var distance: Double?   // m
    var energy: Double?     // kcal
    var heartRate: Double?
}

struct FormSnapshot: Codable, Sendable, Equatable {
    var date: Date
    var fitness: Double
    var fatigue: Double
    var form: Double
}

/// The few questions of the widgets to Apple Health. An extension has little memory and time, so none reads samples by the thousand.
struct WidgetHealth: Sendable {
    let store = HKHealthStore()
    private var calendar: Calendar { .current }
    private static let perMinute = HKUnit.count().unitDivided(by: .minute())

    /// Days to look back: the rarer the readings, the longer.
    private static func days(_ measure: KeyMeasure) -> Int {
        switch measure {
        case .steps, .activeEnergy, .walkingDistance, .sleep: 7
        case .weight, .vo2Max: 180
        default: 30
        }
    }

    func measure(_ measure: KeyMeasure) async throws -> MeasureSnapshot? {
        let today = calendar.startOfDay(for: .now)
        guard let start = calendar.date(byAdding: .day, value: 1 - Self.days(measure), to: today),
              let end = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        if measure == .sleep {
            let nights = try await SleepNight.read(store, from: start, to: end, calendar: calendar)
            return nights.isEmpty ? nil : MeasureSnapshot(measure: measure, unit: "hr", isSum: true, days: nights.map { .init(date: $0.day, value: $0.asleep) })
        }
        guard let metric = Metric.quantities.first(where: { $0.name == measure.rawValue }),
              let type = HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: metric.identifier)) else { return nil }
        let unit = HKUnit(from: metric.healthUnit), isSum = metric.kind == .sum
        // A unit or an option that does not fit the type ends the extension.
        guard type.is(compatibleWith: unit), isSum == (type.aggregationStyle == .cumulative) else { return nil }
        let collection = try await HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: isSum ? .cumulativeSum : .discreteAverage, anchorDate: start, intervalComponents: DateComponents(day: 1)
        ).result(for: store)
        var days: [MeasureSnapshot.Day] = []
        collection.enumerateStatistics(from: start, to: end.addingTimeInterval(-1)) { statistics, _ in
            guard let value = (isSum ? statistics.sumQuantity() : statistics.averageQuantity())?.doubleValue(for: unit) else { return }
            days.append(.init(date: statistics.startDate, value: value * metric.factor))
        }
        return days.isEmpty ? nil : MeasureSnapshot(measure: measure, unit: metric.unit, isSum: isSum, days: days)
    }

    func lastWorkout() async throws -> WorkoutSnapshot? {
        guard let workout = try await HKSampleQueryDescriptor(predicates: [.workout()], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
            .result(for: store).first else { return nil }
        let metadata = workout.metadata ?? [:], water = metadata[HKMetadataKeySwimmingLocationType] as? Int
        let sport = Sport(activity: Int(workout.workoutActivityType.rawValue), indoor: metadata[HKMetadataKeyIndoorWorkout] as? Bool == true,
                          openWater: water == HKWorkoutSwimmingLocationType.openWater.rawValue, pool: water == HKWorkoutSwimmingLocationType.pool.rawValue)
        // A workout counts one distance, whatever its sport; walking during a ride is the smaller one.
        let distance = workout.allStatistics.values.filter { $0.quantityType.is(compatibleWith: .meter()) && $0.quantityType.aggregationStyle == .cumulative }
            .compactMap { $0.sumQuantity()?.doubleValue(for: .meter()) }.max()
        return WorkoutSnapshot(activity: Int(workout.workoutActivityType.rawValue), sport: sport.label, start: workout.startDate, duration: workout.duration, distance: distance,
                               energy: workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                               heartRate: workout.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: Self.perMinute))
    }

    /// `maximum` and `resting`: nil takes them from Apple Health.
    func form(maximum: Double?, resting: Double?) async throws -> FormSnapshot? {
        // After a year, a load weighs nothing in an average of 42 days.
        let start = calendar.date(byAdding: .year, value: -1, to: .now)
        let workouts = try await HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate))], sortDescriptors: [SortDescriptor(\.startDate)]
        ).result(for: store)
        let heart = workouts.map { $0.statistics(for: HKQuantityType(.heartRate)) }
        var low = resting
        if low == nil { low = try await restingHeartRate() }
        let highest = heart.compactMap { $0?.maximumQuantity()?.doubleValue(for: Self.perMinute) }.max()
        let rest = low ?? 60, top = max(maximum ?? highest ?? 190, rest + 20)
        let loads = zip(workouts, heart).map { workout, heart in
            (date: workout.startDate, load: TrainingLoad.trimp(minutes: workout.duration / 60, heartRate: heart?.averageQuantity()?.doubleValue(for: Self.perMinute), resting: rest, maximum: top))
        }
        guard loads.contains(where: { $0.load > 0 }), let day = TrainingLoad.days(loads, through: .now, calendar: calendar).last else { return nil }
        return FormSnapshot(date: day.date, fitness: day.fitness, fatigue: day.fatigue, form: day.form)
    }

    private func restingHeartRate() async throws -> Double? {
        let days = try await measure(.restingHeartRate)?.days.map(\.value) ?? []
        return days.isEmpty ? nil : days.reduce(0, +) / Double(days.count)
    }
}
