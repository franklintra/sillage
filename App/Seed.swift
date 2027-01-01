#if DEBUG
import CoreLocation
import Foundation
import HealthKit
import SillageKit
import SwiftUI

/// Puts made-up data in Apple Health, to check the whole export in the simulator. Debug builds only,
/// and only when the variable SILLAGE_SEED is set. `history` gives the day that Tools/check-simulator.py checks and
/// two months around it, then makes an export in every format; `report` only makes the PDF again, in the language of
/// the app; any other value gives only the checked day.
@MainActor
enum Seed {
    private static let mode = ProcessInfo.processInfo.environment["SILLAGE_SEED"]
    static let isOn = mode != nil
    /// XCTest cannot turn the simulator dark.
    static let scheme: ColorScheme? = ProcessInfo.processInfo.environment["SILLAGE_DARK"] == nil ? nil : .dark
    static let types: Set<HKSampleType> = [
        .workoutType(), HKSeriesType.workoutRoute(), HKQuantityType(.heartRate), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.stepCount),
        HKQuantityType(.activeEnergyBurned), HKQuantityType(.runningPower), HKQuantityType(.runningSpeed), HKQuantityType(.runningStrideLength),
        HKQuantityType(.runningGroundContactTime), HKQuantityType(.runningVerticalOscillation), HKQuantityType(.swimmingStrokeCount),
        HKQuantityType(.distanceSwimming), HKQuantityType(.restingHeartRate), HKQuantityType(.vo2Max), HKQuantityType(.oxygenSaturation),
        HKCategoryType(.sleepAnalysis), HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.bodyMass), HKQuantityType(.distanceCycling),
        HKCategoryType(.menstrualFlow), HKCategoryType(.headache), .stateOfMindType(),
    ]

    static func runIfAsked() async {
        guard isOn else { return }
        print("seed: every unit is accepted:", HealthReader.quantities.count, "of", Metric.quantities.count)
        for metric in Metric.quantities where !HealthReader.quantities.contains(where: { $0.metric == metric }) { print("seed: unknown here:", metric.name) }
        for kind in EventKind.all where !HealthReader.events.contains(where: { $0.kind == kind }) { print("seed: unknown here:", kind.name) }
        let store = Exporter.shared.store
        UserDefaults.standard.removeObject(forKey: SeedMark.key)
        defer { UserDefaults.standard.set(mode, forKey: SeedMark.key) }
        if mode == "report" { return await export([.pdf], to: "report", reader: HealthReader(store: store)) }
        do {
            try await store.requestAuthorization(toShare: types, read: HealthReader.readTypes)
            try await write(store)
            if mode == "history" { try await writeHistory(store) }
            if mode == "history" { Exporter.shared.off = added }
            await Exporter.shared.authorize()
            if mode == "history" { await update() }
            try Data(await HealthReader(store: store).undetermined().joined(separator: ", ").utf8).write(to: Folder.own.root.appending(path: "undetermined"))
            if mode == "history" { await exports(HealthReader(store: store)) }
            try Data("done".utf8).write(to: Folder.own.root.appending(path: "done"))
        } catch {
            try? FileManager.default.createDirectory(at: Folder.own.root, withIntermediateDirectories: true)
            try? Data("\(error)".utf8).write(to: Folder.own.root.appending(path: "done"))
        }
    }

    private static let added: Set = ["menstrual_flow", "headache", "state_of_mind"]

    /// As after an update that adds measures, for a person who turned another one off since: the past days get the first and keep the second.
    private static func update() async {
        UserDefaults.standard.set(HealthReader.asked.filter { !added.contains($0) }, forKey: "askedFor")
        Exporter.shared.off = ["heart_rate_variability"]
        await Exporter.shared.askForNew()
        await Exporter.shared.sync()
        Exporter.shared.off = []
    }

    // MARK: - Exports

    /// In `exports`, next to the files of the sync: 30 days in each format, then small steps of the checked day and one workout.
    private static func exports(_ reader: HealthReader) async {
        for format in ExportFormat.allCases { await export([format], to: format.rawValue, reader: reader) }
        let day = Calendar.current.startOfDay(for: .now.addingTimeInterval(-2 * 86400)), next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? .now
        let measures = ["heart_rate", "step_count", "sleep_analysis", "resting_heart_rate"]
        await export([.csv, .json], to: "minute", reader: reader) { ($0.from, $0.to, $0.grain, $0.measures) = (day, next, .minute, measures) }
        await export([.xlsx, .json], to: "raw", reader: reader) { ($0.from, $0.to, $0.grain, $0.measures) = (day, next, .raw, measures) }
        // A period that is over, with what people note themselves.
        let first = Calendar.current.date(byAdding: .day, value: -25, to: day) ?? day
        await export([.csv, .json, .pdf], to: "events", reader: reader) { ($0.from, $0.to, $0.measures) = (first, day, added.sorted() + ["sleep_analysis"]) }
        await export([.csv], to: "events-raw", reader: reader) { ($0.from, $0.to, $0.grain, $0.measures) = (first, day, .raw, added.sorted()) }
        let run = try? await reader.summaries(from: day, to: next).first { $0.sport == "Running" }?.id
        await export([.pdf, .gpx, .fit, .csv], to: "workout", reader: reader) { ($0.from, $0.measures, $0.workouts) = (.distantPast, [], [run].compactMap { $0 }) }
    }

    private static func export(_ formats: [ExportFormat], to name: String, reader: HealthReader, _ change: (inout ExportRequest) -> Void = { _ in }) async {
        let folder = Folder.own.root.appending(path: "exports").appending(path: name), manager = FileManager.default, start = Date.now
        try? manager.removeItem(at: folder)
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        for format in formats {
            var form = ExportForm()
            form.format = format
            var request = form.request()
            change(&request)
            do {
                for file in try await ExportService.run(request, reader: reader) { try manager.copyItem(at: file, to: folder.appending(path: file.lastPathComponent)) }
            } catch { try? Data("\(format.rawValue): \(error)".utf8).write(to: folder.appending(path: "error-\(format.rawValue).txt")) }
        }
        let log = Folder.own.root.appending(path: "exports").appending(path: "times.txt"), line = "\(name): \(Int(Date.now.timeIntervalSince(start).rounded())) s\n"
        try? ((try? String(contentsOf: log, encoding: .utf8)) ?? "").appending(line).write(to: log, atomically: true, encoding: .utf8)
    }

    // MARK: - Data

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
        let moved = day.addingTimeInterval(8 * 3600).timeIntervalSince(Samples.run.start)
        for sample in [Samples.run, Samples.swim] { try await save(sample, moved: moved, store) }
        // As WHOOP does it: the heart rate is there, and nothing ties it to the workout.
        var strap = Samples.strap
        let beats = strap.heartRate
        strap.heartRate = []
        try await save(strap, moved: moved, store)
        try await store.save(beats.map { one(.heartRate, perMinute, $0.value, $0.start + moved) })
    }

    /// 60 days before the checked day, and the two days since. Made from waves, so each run gives the same numbers.
    private static func writeHistory(_ store: HKHealthStore) async throws {
        let calendar = Calendar.current, perMinute = HKUnit.count().unitDivided(by: .minute())
        let checked = calendar.startOfDay(for: .now.addingTimeInterval(-2 * 86400))
        func wave(_ n: Int, _ salt: Double) -> Double { sin(Double(n) * 12.9898 + salt * 78.233) }
        var samples: [HKSample] = []
        for offset in -60...2 where offset != 0 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: checked) else { continue }
            func at(_ hours: Double) -> Date { day.addingTimeInterval(hours * 3600) }
            func add(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ value: Double, _ start: Date, _ end: Date? = nil) {
                samples.append(HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: unit, doubleValue: value), start: start, end: end ?? start))
            }
            let progress = Double(offset + 60) / 62
            for hour in 8..<21 { add(.stepCount, .count(), (620 + 380 * wave(offset * 24 + hour, 1)).rounded(), at(Double(hour)), at(Double(hour) + 0.5)) }
            add(.restingHeartRate, perMinute, (55 - 5 * progress + 2 * wave(offset, 2)).rounded(), at(7))
            add(.heartRateVariabilitySDNN, .secondUnit(with: .milli), (52 + 12 * progress + 9 * wave(offset, 3)).rounded(), at(4))
            if offset.isMultiple(of: 3) { add(.bodyMass, .gramUnit(with: .kilo), ((74.5 - 1.5 * progress + 0.3 * wave(offset, 4)) * 10).rounded() / 10, at(7.5)) }
            if offset.isMultiple(of: 7) { add(.vo2Max, HKUnit(from: "ml/kg*min"), ((47 + 3 * progress + 0.4 * wave(offset, 5)) * 10).rounded() / 10, at(19)) }
            // The night before. Those next to the checked day start after midnight, to add nothing to that day.
            var time = offset == 1 ? 0.25 : -0.75 + 0.5 * wave(offset, 6)
            for cycle in 0..<5 {
                let stages: [(HKCategoryValueSleepAnalysis, Double)] = [
                    (.asleepCore, 0.75 + 0.15 * wave(offset * 5 + cycle, 7)), (.asleepDeep, max(0.1, 0.5 - 0.12 * Double(cycle))),
                    (.asleepREM, 0.15 + 0.08 * Double(cycle)), (.awake, 0.05),
                ]
                for (stage, hours) in stages {
                    samples.append(HKCategorySample(type: HKCategoryType(.sleepAnalysis), value: stage.rawValue, start: at(time), end: at(time + hours)))
                    time += hours
                }
            }
        }
        func note(_ id: HKCategoryTypeIdentifier, _ value: Int, _ offset: Int, hours: Double = 0, _ metadata: [String: Any]? = nil) {
            guard let start = calendar.date(byAdding: .day, value: offset, to: checked)?.addingTimeInterval(9 * 3600) else { return }
            samples.append(HKCategorySample(type: HKCategoryType(id), value: value, start: start, end: start + hours * 3600, metadata: metadata))
        }
        // Five days without a level (1), then one that says "none" (5). A severe headache of one moment, a mild one of two hours, and none.
        for offset in -20 ... -15 { note(.menstrualFlow, offset == -15 ? 5 : 1, offset, [HKMetadataKeyMenstrualCycleStart: offset == -20]) }
        note(.headache, 4, -10)
        note(.headache, 2, -5, hours: 2)
        note(.headache, 1, -4)
        for (offset, valence, labels, about) in [(-12, 0.5, [HKStateOfMind.Label.calm, .happy], [HKStateOfMind.Association.family]), (-8, -0.25, [.calm], [.work])] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: checked) else { continue }
            samples.append(HKStateOfMind(date: day.addingTimeInterval(20 * 3600), kind: .dailyMood, valence: valence, labels: labels, associations: about))
        }
        try await store.save(samples.filter { $0.endDate < .now })

        // Two workouts a week: runs that grow longer, rides, and strength training.
        for index in 0..<12 {
            guard let day = calendar.date(byAdding: .day, value: -42 + index * 7 / 2, to: checked) else { continue }
            let activity: HKWorkoutActivityType = index % 6 == 2 ? .cycling : index % 6 == 5 ? .traditionalStrengthTraining : .running
            let minutes = activity == .cycling ? 75.0 : activity == .running ? Double(30 + 3 * index) : 45, start = day.addingTimeInterval(17.5 * 3600)
            var metres = 0.0
            var w = Workout(id: UUID(), activity: Int(activity.rawValue), start: start, end: start.addingTimeInterval(minutes * 60),
                            duration: minutes * 60, timeZone: calendar.timeZone, sourceName: "")
            (w.isIndoor, w.activeEnergy) = (activity == .traditionalStrengthTraining, minutes * (activity == .traditionalStrengthTraining ? 6 : 11))
            let effort = activity == .running ? 152.0 : activity == .cycling ? 138 : 112
            for second in stride(from: 0.0, to: minutes * 60, by: 10) {
                let from = start.addingTimeInterval(second), n = Int(second / 10)
                let warm = 1 - exp(-second / 240), hills = sin(second / 300)
                w.heartRate.append(Reading(from, from, (85 + (effort - 85) * warm + 6 * hills + 2 * wave(n, 8)).rounded()))
                if activity == .traditionalStrengthTraining { continue }
                let speed = (activity == .cycling ? 7.8 : 2.9 + 0.02 * Double(index)) * (1 - 0.06 * hills)
                w.distances.append(Reading(from, from.addingTimeInterval(10), speed * 10))
                if activity == .running {
                    w.steps.append(Reading(from, from.addingTimeInterval(10), 28))
                    // Around a hill, on a way that is not a circle.
                    for part in stride(from: 0.0, to: 10, by: 2) {
                        let turn = (metres + speed * part) / 520, far = 480 + 70 * sin(3 * turn)
                        w.route.append(RoutePoint(time: from.addingTimeInterval(part), latitude: 47.0502 + far * sin(turn) / 111_195,
                                                  longitude: 8.3093 + far * cos(turn) / 75_760, altitude: 520 + 35 * sin(turn), horizontalAccuracy: 4, speed: speed))
                    }
                }
                metres += speed * 10
            }
            try await save(w, moved: 0, store)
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
            + samples(swims ? .distanceSwimming : w.activity == 13 ? .distanceCycling : .distanceWalkingRunning, .meter(), w.distances)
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

/// Tells the test of the screens that the data and the exports are there.
struct SeedMark: View {
    static let key = "seeded"
    @AppStorage(SeedMark.key) private var seeded = ""

    var body: some View {
        if Seed.isOn, !seeded.isEmpty { Text(verbatim: seeded).font(.system(size: 1)).opacity(0.02).accessibilityIdentifier("seeded") }
    }
}
#endif
