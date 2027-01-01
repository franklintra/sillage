#if DEBUG
import CoreLocation
import Foundation
import HealthKit
import SillageKit

/// Puts made-up data in Apple Health, to check the whole export in the simulator. Debug builds only,
/// and only when the variable SILLAGE_SEED is set.
@MainActor
enum Seed {
    static let isOn = ProcessInfo.processInfo.environment["SILLAGE_SEED"] != nil
    static let types: Set<HKSampleType> = [
        .workoutType(), HKSeriesType.workoutRoute(), HKQuantityType(.heartRate), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.stepCount),
        HKQuantityType(.activeEnergyBurned), HKQuantityType(.runningPower), HKQuantityType(.runningSpeed), HKQuantityType(.runningStrideLength),
        HKQuantityType(.runningGroundContactTime), HKQuantityType(.runningVerticalOscillation), HKQuantityType(.swimmingStrokeCount),
        HKQuantityType(.distanceSwimming), HKQuantityType(.restingHeartRate), HKQuantityType(.vo2Max), HKQuantityType(.oxygenSaturation),
        HKCategoryType(.sleepAnalysis),
    ]

    static func runIfAsked() async {
        guard isOn else { return }
        print("seed: every unit is accepted:", HealthReader.quantities.count, "of", Metric.quantities.count)
        for metric in Metric.quantities where !HealthReader.quantities.contains(where: { $0.metric == metric }) { print("seed: unknown here:", metric.name) }
        for kind in EventKind.all where !HealthReader.events.contains(where: { $0.kind == kind }) { print("seed: unknown here:", kind.name) }
        let store = Exporter.shared.store
        do {
            try await store.requestAuthorization(toShare: types, read: HealthReader.readTypes)
            try await write(store)
            await Exporter.shared.authorize()
            try Data(await HealthReader(store: store).undetermined().joined(separator: ", ").utf8).write(to: Folder.own.root.appending(path: "undetermined"))
            try Data("done".utf8).write(to: Folder.own.root.appending(path: "done"))
        } catch {
            try? FileManager.default.createDirectory(at: Folder.own.root, withIntermediateDirectories: true)
            try? Data("\(error)".utf8).write(to: Folder.own.root.appending(path: "done"))
        }
    }

    private static func write(_ store: HKHealthStore) async throws {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        let day = Calendar.current.startOfDay(for: .now.addingTimeInterval(-2 * 86400))
        func at(_ hours: Double) -> Date { day.addingTimeInterval(hours * 3600) }
        func one(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ value: Double, _ start: Date, _ end: Date? = nil) -> HKQuantitySample {
            HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: unit, doubleValue: value), start: start, end: end ?? start)
        }
        func stage(_ value: HKCategoryValueSleepAnalysis, _ from: Double, _ to: Double) -> HKCategorySample {
            HKCategorySample(type: HKCategoryType(.sleepAnalysis), value: value.rawValue, start: at(from), end: at(to))
        }
        try await store.save([
            one(.restingHeartRate, perMinute, 48, at(7)), one(.vo2Max, HKUnit(from: "ml/kg*min"), 51.5, at(9)), one(.oxygenSaturation, .percent(), 0.97, at(3)),
            one(.stepCount, .count(), 600, at(12), at(12.1)),
            stage(.asleepCore, 1, 3), stage(.asleepDeep, 3, 4), stage(.awake, 4, 4.1), stage(.asleepREM, 4.1, 6),
        ])
        for sample in [Samples.run, Samples.swim, Samples.strap] {
            try await save(sample, moved: day.addingTimeInterval(8 * 3600).timeIntervalSince(Samples.run.start), store)
        }
    }

    private static func save(_ w: Workout, moved: TimeInterval, _ store: HKHealthStore) async throws {
        let setup = HKWorkoutConfiguration()
        setup.activityType = HKWorkoutActivityType(rawValue: UInt(w.activity)) ?? .other
        setup.locationType = w.isIndoor == true ? .indoor : .outdoor
        if let pool = w.poolLength { (setup.swimmingLocationType, setup.lapLength) = (.pool, HKQuantity(unit: .meter(), doubleValue: pool)) }
        let builder = HKWorkoutBuilder(healthStore: store, configuration: setup, device: .local())
        try await builder.beginCollection(at: w.start + moved)
        func samples(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ readings: [Reading]) -> [HKSample] {
            readings.map { HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: unit, doubleValue: $0.value), start: $0.start + moved, end: min($0.end, w.end) + moved) }
        }
        let swims = w.activity == 46
        var all = samples(.heartRate, HKUnit.count().unitDivided(by: .minute()), w.heartRate)
            + samples(swims ? .distanceSwimming : .distanceWalkingRunning, .meter(), w.distances)
            + samples(.stepCount, .count(), w.steps) + samples(.swimmingStrokeCount, .count(), w.strokes)
            + samples(.runningPower, .watt(), w.power) + samples(.runningSpeed, HKUnit.meter().unitDivided(by: .second()), w.speed)
            + samples(.runningStrideLength, .meter(), w.strideLength) + samples(.runningGroundContactTime, .secondUnit(with: .milli), w.contactTime)
            + samples(.runningVerticalOscillation, .meterUnit(with: .centi), w.oscillation)
        if let energy = w.activeEnergy { all += samples(.activeEnergyBurned, .kilocalorie(), [Reading(w.start, w.end, energy)]) }
        try await builder.addSamples(all)
        var events = w.lengths.map {
            HKWorkoutEvent(type: .lap, dateInterval: DateInterval(start: $0.span.start + moved, end: $0.span.end + moved), metadata: [HKMetadataKeySwimmingStrokeStyle: $0.style ?? 0])
        }
        events += w.segments.map { HKWorkoutEvent(type: .segment, dateInterval: DateInterval(start: $0.start + moved, end: $0.end + moved), metadata: nil) }
        if !events.isEmpty { try await builder.addWorkoutEvents(events) }
        var metadata: [String: Any] = [HKMetadataKeyIndoorWorkout: w.isIndoor == true, HKMetadataKeyTimeZone: TimeZone.current.identifier]
        if let pool = w.poolLength {
            metadata[HKMetadataKeyLapLength] = HKQuantity(unit: .meter(), doubleValue: pool)
            metadata[HKMetadataKeySwimmingLocationType] = HKWorkoutSwimmingLocationType.pool.rawValue
        }
        if let degrees = w.temperature { metadata[HKMetadataKeyWeatherTemperature] = HKQuantity(unit: .degreeCelsius(), doubleValue: degrees) }
        try await builder.addMetadata(metadata)
        try await builder.endCollection(at: w.end + moved)
        guard let saved = try await builder.finishWorkout(), !w.route.isEmpty else { return }
        let route = HKWorkoutRouteBuilder(healthStore: store, device: .local())
        try await route.insertRouteData(w.route.map {
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude), altitude: $0.altitude ?? 0,
                       horizontalAccuracy: 4, verticalAccuracy: 3, course: 0, speed: $0.speed ?? -1, timestamp: $0.time + moved)
        })
        try await route.finishRoute(with: saved, metadata: nil)
    }
}
#endif
