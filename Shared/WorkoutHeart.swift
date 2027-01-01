import Foundation
import HealthKit
import Synchronization

/// The heart rate of a workout. One rule for the app and the widgets, because the training load starts from it.
struct WorkoutHeart: Sendable {
    var average: Double?
    var maximum: Double?

    /// Found with a query of their own, for the next time. Only of workouts that are a day old: the readings of a fresh one can still arrive.
    private static let known = Mutex<[UUID: WorkoutHeart]>([:])

    /// By workout. WHOOP and others write a heart rate that is not tied to the workout, and each of those takes a query:
    /// `isWanted` leaves out the workouts that can go without.
    static func read(_ workouts: [HKWorkout], _ store: HKHealthStore, where isWanted: (HKWorkout) -> Bool = { _ in true }) async throws -> [UUID: WorkoutHeart] {
        let type = HKQuantityType(.heartRate)
        var found = known.withLock { $0 }, rest: [HKWorkout] = []
        for workout in workouts {
            if let tied = WorkoutHeart(workout.statistics(for: type)) { found[workout.uuid] = tied } else if found[workout.uuid] == nil, isWanted(workout) { rest.append(workout) }
        }
        let others = try await inTurn(rest) { workout -> WorkoutHeart? in
            do {
                return WorkoutHeart(try await HKStatisticsQueryDescriptor(
                    predicate: .quantitySample(type: type, predicate: sameSource(workout)), options: [.discreteAverage, .discreteMax]).result(for: store))
            } catch let error as HKError where [.errorAuthorizationNotDetermined, .errorNoData].contains(error.code) { return nil }
        }
        for (workout, heart) in zip(rest, others) {
            guard let heart else { continue }
            found[workout.uuid] = heart
            if workout.endDate < .now.addingTimeInterval(-86400) { known.withLock { $0[workout.uuid] = heart } }
        }
        return found
    }

    /// What the app of a workout wrote while it lasted.
    static func sameSource(_ workout: HKWorkout) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate),
            HKQuery.predicateForObjects(from: workout.sourceRevision.source),
        ])
    }

    private init?(_ statistics: HKStatistics?) {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        guard let average = statistics?.averageQuantity()?.doubleValue(for: perMinute) else { return nil }
        (self.average, maximum) = (average, statistics?.maximumQuantity()?.doubleValue(for: perMinute))
    }
}

/// The answers in the order of `items`. A few at a time: HealthKit answers a hundred queries at once more slowly than in turn.
func inTurn<In: Sendable, Out: Sendable>(_ items: [In], _ read: @escaping @Sendable (In) async throws -> Out) async throws -> [Out] {
    try await withThrowingTaskGroup(of: (Int, Out).self) { group in
        var answers: [Int: Out] = [:], next = 0
        func start() {
            guard next < items.count else { return }
            let (index, item) = (next, items[next])
            group.addTask { (index, try await read(item)) }
            next += 1
        }
        for _ in 0..<8 { start() }
        for try await (index, answer) in group {
            answers[index] = answer
            start()
        }
        return items.indices.compactMap { answers[$0] }
    }
}
