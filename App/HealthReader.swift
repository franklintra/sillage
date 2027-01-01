import CoreLocation
import Foundation
import HealthKit
import SillageKit

/// Reads Apple Health and gives SillageKit's plain types.
struct HealthReader: Sendable {
    let store: HKHealthStore

    // MARK: - Types

    /// The quantities this system knows, with a unit it accepts. A wrong unit would end the app.
    static let quantities: [(metric: Metric, type: HKQuantityType, unit: HKUnit)] = Metric.quantities.compactMap { metric in
        guard let type = HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: metric.identifier)) else { return nil }
        let unit = HKUnit(from: metric.healthUnit)
        return type.is(compatibleWith: unit) ? (metric, type, unit) : nil
    }

    static let events: [(kind: EventKind, type: HKSampleType)] = EventKind.all.compactMap { kind in
        switch kind {
        case .electrocardiogram: (kind, HKObjectType.electrocardiogramType())
        case .stateOfMind: (kind, HKObjectType.stateOfMindType())
        default: HKObjectType.categoryType(forIdentifier: HKCategoryTypeIdentifier(rawValue: kind.identifier)).map { (kind, $0) }
        }
    }

    static var measureTypes: [HKSampleType] { quantities.map(\.type) + events.map(\.type) }
    static var readTypes: Set<HKObjectType> {
        Set(measureTypes as [HKObjectType] + [HKObjectType.workoutType(), HKSeriesType.workoutRoute()] + traits)
    }
    /// For the heart rate zones and the training load.
    private static var traits: [HKObjectType] { [HKCharacteristicType(.dateOfBirth), HKCharacteristicType(.biologicalSex)] }

    // MARK: - Workouts

    func workouts(from start: Date? = nil, to end: Date? = nil) async throws -> [HKWorkout] {
        let range = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        return try await HKSampleQueryDescriptor(predicates: [.workout(range)], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
    }

    /// What a workout says of itself, without its samples.
    func outline(_ hk: HKWorkout) -> Workout {
        let metadata = hk.metadata ?? [:]
        func quantity(_ key: String, _ unit: HKUnit) -> Double? {
            guard let value = metadata[key] as? HKQuantity, value.is(compatibleWith: unit) else { return nil }
            return value.doubleValue(for: unit)
        }
        let zone = (metadata[HKMetadataKeyTimeZone] as? String).flatMap(TimeZone.init(identifier:)) ?? .current
        var w = Workout(id: hk.uuid, activity: Int(hk.workoutActivityType.rawValue), start: hk.startDate, end: hk.endDate,
                        duration: hk.duration, timeZone: zone, sourceName: hk.sourceRevision.source.name)
        w.sourceVersion = hk.sourceRevision.version
        w.productType = hk.device?.hardwareVersion ?? hk.sourceRevision.productType
        w.isIndoor = metadata[HKMetadataKeyIndoorWorkout] as? Bool
        let water = metadata[HKMetadataKeySwimmingLocationType] as? Int
        w.isOpenWater = water == HKWorkoutSwimmingLocationType.openWater.rawValue
        w.isPool = water == HKWorkoutSwimmingLocationType.pool.rawValue
        w.poolLength = quantity(HKMetadataKeyLapLength, .meter())
        w.elevationAscended = quantity(HKMetadataKeyElevationAscended, .meter())
        w.elevationDescended = quantity(HKMetadataKeyElevationDescended, .meter())
        w.temperature = quantity(HKMetadataKeyWeatherTemperature, .degreeCelsius())
        w.humidity = quantity(HKMetadataKeyWeatherHumidity, .percent()).map { $0 > 1 ? $0 : $0 * 100 }
        w.averageMETs = quantity(HKMetadataKeyAverageMETs, HKUnit(from: "kcal/(kg*hr)"))
        w.activeEnergy = Self.total(.activeEnergyBurned, .kilocalorie(), hk)
        w.basalEnergy = Self.total(.basalEnergyBurned, .kilocalorie(), hk)
        w.distance = Self.total(Self.travel(hk.workoutActivityType), .meter(), hk)
        return w
    }

    private static func total(_ identifier: HKQuantityTypeIdentifier, _ unit: HKUnit, _ hk: HKWorkout) -> Double? {
        hk.statistics(for: HKQuantityType(identifier))?.sumQuantity()?.doubleValue(for: unit)
    }

    private static func travel(_ activity: HKWorkoutActivityType) -> HKQuantityTypeIdentifier {
        switch activity {
        case .cycling, .handCycling: .distanceCycling
        case .swimming: .distanceSwimming
        case .downhillSkiing, .snowboarding: .distanceDownhillSnowSports
        case .crossCountrySkiing: .distanceCrossCountrySkiing
        case .rowing: .distanceRowing
        case .paddleSports: .distancePaddleSports
        case .skatingSports: .distanceSkatingSports
        case .wheelchairRunPace, .wheelchairWalkPace: .distanceWheelchair
        default: .distanceWalkingRunning
        }
    }

    func workout(_ hk: HKWorkout) async throws -> Workout {
        var w = outline(hk)
        let perMinute = HKUnit.count().unitDivided(by: .minute()), pace = HKUnit.meter().unitDivided(by: .second())
        w.distances = try await readings(Self.travel(hk.workoutActivityType), .meter(), hk)
        // Workouts written by other apps often have a heart rate that is not tied to the workout.
        w.heartRate = try await readings(.heartRate, perMinute, hk, orSameSource: true)
        w.steps = try await readings(.stepCount, .count(), hk)
        switch hk.workoutActivityType {
        case .swimming:
            w.strokes = try await readings(.swimmingStrokeCount, .count(), hk)
        case .cycling, .handCycling:
            w.power = try await readings(.cyclingPower, .watt(), hk)
            w.speed = try await readings(.cyclingSpeed, pace, hk)
            w.cyclingCadence = try await readings(.cyclingCadence, perMinute, hk)
        case .running, .walking, .hiking:
            w.power = try await readings(.runningPower, .watt(), hk)
            w.speed = try await readings(.runningSpeed, pace, hk)
            w.strideLength = try await readings(.runningStrideLength, .meter(), hk)
            w.contactTime = try await readings(.runningGroundContactTime, .secondUnit(with: .milli), hk)
            w.oscillation = try await readings(.runningVerticalOscillation, .meterUnit(with: .centi), hk)
        default: break
        }
        w.route = try await route(hk)
        events(hk, into: &w)
        return w
    }

    /// The readings tied to a workout. `orSameSource`: when there is none, those the same app wrote
    /// during the workout. Never another device's: two sensors do not agree.
    private func readings(_ identifier: HKQuantityTypeIdentifier, _ unit: HKUnit, _ workout: HKWorkout,
                          orSameSource: Bool = false) async throws -> [Reading] {
        let type = HKQuantityType(identifier)
        let tied = try await ifAllowed([]) { try await series(type, unit, HKQuery.predicateForObjects(from: workout)) }
        guard tied.isEmpty, orSameSource else { return tied }
        return try await ifAllowed([]) { try await series(type, unit, Self.sameSource(workout)) }
    }

    /// What the app of a workout wrote while it lasted.
    static func sameSource(_ workout: HKWorkout) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate),
            HKQuery.predicateForObjects(from: workout.sourceRevision.source),
        ])
    }

    /// A type that the person was never asked about (iOS can add some) has no data yet. It must not stop the rest.
    func ifAllowed<T>(_ empty: T, _ read: () async throws -> T) async throws -> T {
        do { return try await read() }
        catch let error as HKError where [.errorAuthorizationNotDetermined, .errorNoData].contains(error.code) { return empty }
    }

    /// The answers in the order of `items`. A few at a time: HealthKit answers a hundred queries at once more slowly than in turn.
    static func inTurn<In: Sendable, Out: Sendable>(_ items: [In], _ read: @escaping @Sendable (In) async throws -> Out) async throws -> [Out] {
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

    /// Every value, also those that HealthKit packs many to a sample.
    private func series(_ type: HKQuantityType, _ unit: HKUnit, _ predicate: NSPredicate) async throws -> [Reading] {
        let descriptor = HKQuantitySeriesSampleQueryDescriptor(predicate: .quantitySample(type: type, predicate: predicate), options: .orderByQuantitySampleStartDate)
        var result: [Reading] = []
        for try await item in descriptor.results(for: store) {
            result.append(Reading(item.dateInterval.start, item.dateInterval.end, item.quantity.doubleValue(for: unit)))
        }
        return result
    }

    private func route(_ workout: HKWorkout) async throws -> [RoutePoint] {
        let routes = try await HKSampleQueryDescriptor(
            predicates: [.sample(type: HKSeriesType.workoutRoute(), predicate: HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        ).result(for: store)
        var points: [RoutePoint] = []
        for case let route as HKWorkoutRoute in routes {
            for try await place in HKWorkoutRouteQueryDescriptor(route).results(for: store) where place.horizontalAccuracy >= 0 {
                points.append(RoutePoint(
                    time: place.timestamp, latitude: place.coordinate.latitude, longitude: place.coordinate.longitude,
                    altitude: place.verticalAccuracy > 0 ? place.altitude : nil, horizontalAccuracy: place.horizontalAccuracy,
                    speed: place.speed >= 0 ? place.speed : nil))
            }
        }
        return points
    }

    private func events(_ hk: HKWorkout, into w: inout Workout) {
        var paused: Date?
        for event in (hk.workoutEvents ?? []).sorted(by: { $0.dateInterval.start < $1.dateInterval.start }) {
            let span = Workout.Span(event.dateInterval.start, event.dateInterval.end)
            switch event.type {
            case .pause, .motionPaused:
                paused = paused ?? span.start
            case .resume, .motionResumed:
                if let from = paused { w.pauses.append(.init(from, span.start)) }
                paused = nil
            case .lap where hk.workoutActivityType == .swimming:
                w.lengths.append(.init(span, style: event.metadata?[HKMetadataKeySwimmingStrokeStyle] as? Int))
            case .lap: w.laps.append(span)
            case .segment: w.segments.append(span)
            default: break
            }
        }
        if let from = paused { w.pauses.append(.init(from, hk.endDate)) }
    }

    // MARK: - Measures of a day

    func day(_ start: Date, _ end: Date, zone: TimeZone, without off: Set<String>) async throws -> DayFile {
        var work: [@Sendable () async throws -> DayFile.Series] = []
        for (metric, type, unit) in Self.quantities where !off.contains(metric.name) {
            work.append {
                let data = try await ifAllowed([]) {
                    metric.kind == .sum
                        ? try await minutes(metric, type, unit, start, end, zone)
                        : try await values(metric, type, unit, start, end, zone)
                }
                return .init(name: metric.name, units: metric.unit, data: data)
            }
        }
        for (kind, type) in Self.events where !off.contains(kind.name) {
            work.append { .init(name: kind.name, units: kind.dayUnit, data: try await ifAllowed([]) { try await self.events(kind, type, start, end, zone) }) }
        }
        return DayFile(try await Self.inTurn(work) { try await $0() })
    }

    /// Amounts by the minute. HealthKit's own sum: an iPhone and a Watch that count the same steps count once.
    private func minutes(_ metric: Metric, _ type: HKQuantityType, _ unit: HKUnit, _ start: Date, _ end: Date, _ zone: TimeZone) async throws -> [Entry] {
        let predicate = HKSamplePredicate.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: end))
        let collection = try await HKStatisticsCollectionQueryDescriptor(
            predicate: predicate, options: [.cumulativeSum, .separateBySource], anchorDate: start, intervalComponents: DateComponents(minute: 1)
        ).result(for: store)
        // Some apps write one amount for a whole day. Cut in minutes, it fills those where the phone counted
        // nothing, and the minutes add up to more than the day. The total of the day is the right one.
        let whole = try await HKStatisticsQueryDescriptor(predicate: predicate, options: .cumulativeSum).result(for: store)?.sumQuantity()?.doubleValue(for: unit) ?? 0
        var sum = 0.0
        collection.enumerateStatistics(from: start, to: end.addingTimeInterval(-1)) { statistics, _ in
            sum += statistics.sumQuantity()?.doubleValue(for: unit) ?? 0
        }
        let scale = sum > 0 && whole > 0 ? whole / sum : 1
        var entries: [Entry] = []
        collection.enumerateStatistics(from: start, to: end.addingTimeInterval(-1)) { statistics, _ in
            guard let amount = statistics.sumQuantity()?.doubleValue(for: unit), amount > 0 else { return }
            let sources = (statistics.sources ?? []).map(\.name).sorted().joined(separator: "|")
            entries.append(Entry(date: statistics.startDate, qty: amount * scale * metric.factor, source: sources, zone: zone))
        }
        return entries
    }

    /// A reading belongs to the day when it starts.
    static func startsIn(_ start: Date, _ end: Date) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
    }

    private func values(_ metric: Metric, _ type: HKQuantityType, _ unit: HKUnit, _ start: Date, _ end: Date, _ zone: TimeZone) async throws -> [Entry] {
        let samples = try await HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: Self.startsIn(start, end))], sortDescriptors: [SortDescriptor(\.startDate)]
        ).result(for: store)
        return samples.map {
            Entry(date: $0.startDate, end: $0.endDate, qty: $0.quantity.doubleValue(for: unit) * metric.factor, source: $0.sourceRevision.source.name, zone: zone)
        }
    }

    private func events(_ kind: EventKind, _ type: HKSampleType, _ start: Date, _ end: Date, _ zone: TimeZone) async throws -> [Entry] {
        let samples = try await HKSampleQueryDescriptor(
            predicates: [.sample(type: type, predicate: Self.startsIn(start, end))], sortDescriptors: [SortDescriptor(\.startDate)]
        ).result(for: store)
        return samples.compactMap { sample in
            let source = sample.sourceRevision.source.name
            switch sample {
            case let ecg as HKElectrocardiogram:
                return Entry(date: ecg.startDate, end: ecg.endDate, qty: Self.heartRate(ecg),
                             value: kind.text(ecg.classification.rawValue) ?? "unrecognized", source: source, zone: zone)
            case let mind as HKStateOfMind:
                var entry = Entry(date: mind.startDate, end: mind.endDate, qty: mind.valence,
                                  value: kind.text(mind.kind.rawValue) ?? String(mind.kind.rawValue), source: source, zone: zone)
                entry.labels = mind.labels.map { MindWord.label($0.rawValue) }.sorted()
                entry.associations = mind.associations.map { MindWord.association($0.rawValue) }.sorted()
                return entry
            case let event as HKCategorySample:
                // A pregnancy that goes on ends in the year 4001.
                let end = event.hasUndeterminedDuration ? nil : event.endDate
                var entry = Entry(date: event.startDate, end: end, qty: end.map { $0.timeIntervalSince(event.startDate) / 3600 },
                                  value: kind == .sleep ? SleepStage.name(event.value) : String(event.value), source: source, zone: zone)
                if kind == .menstrualFlow { entry.cycleStart = event.metadata?[HKMetadataKeyMenstrualCycleStart] as? Bool }
                return entry
            default: return nil
            }
        }
    }

    static func heartRate(_ ecg: HKElectrocardiogram) -> Double? {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        guard let rate = ecg.averageHeartRate, rate.is(compatibleWith: perMinute) else { return nil }
        return rate.doubleValue(for: perMinute)
    }

    /// The electrocardiograms that start in this time, with their curves.
    func electrocardiograms(_ start: Date, _ end: Date, zone: TimeZone) async throws -> [(id: UUID, file: ElectrocardiogramFile)] {
        try await ifAllowed([]) {
            let samples = try await HKSampleQueryDescriptor(
                predicates: [.electrocardiogram(Self.startsIn(start, end))], sortDescriptors: [SortDescriptor(\.startDate)]
            ).result(for: store)
            var files: [(id: UUID, file: ElectrocardiogramFile)] = []
            for ecg in samples {
                var voltages: [Double?] = []
                voltages.reserveCapacity(ecg.numberOfVoltageMeasurements)
                for try await measurement in HKElectrocardiogramQueryDescriptor(ecg).results(for: store) {
                    voltages.append(measurement.quantity(for: .appleWatchSimilarToLeadI)?.doubleValue(for: .voltUnit(with: .micro)))
                }
                files.append((ecg.uuid, ElectrocardiogramFile(
                    start: ecg.startDate, end: ecg.endDate, classification: ecg.classification.rawValue, averageHeartRate: Self.heartRate(ecg),
                    symptoms: ecg.symptomsStatus.rawValue, samplingFrequency: ecg.samplingFrequency?.doubleValue(for: .hertz()),
                    voltages: voltages, source: ecg.sourceRevision.source.name, zone: zone)))
            }
            return files
        }
    }

    /// The measures that iOS never asked about.
    func undetermined() async -> [String] {
        var names: [String] = []
        for (name, type) in Self.quantities.map({ ($0.metric.name, $0.type as HKSampleType) }) + Self.events.map({ ($0.kind.name, $0.type) }) {
            do { _ = try await HKSampleQueryDescriptor(predicates: [.sample(type: type)], sortDescriptors: [], limit: 1).result(for: store) }
            catch let error as HKError where error.code == .errorAuthorizationNotDetermined { names.append(name) } catch {}
        }
        return names
    }

    /// Everything that the person is asked about once. A name that an update adds brings the sheet back.
    static var asked: [String] { names + traits.map(\.identifier) }

    static var names: [String] { quantities.map(\.metric.name) + events.map(\.kind.name) }

    /// The first and last reading of each measure. One that is absent has no data, or no permission.
    func spans() async throws -> [String: [Date]] {
        var spans: [String: [Date]] = [:]
        for (name, type) in Self.quantities.map({ ($0.metric.name, $0.type as HKSampleType) }) + Self.events.map({ ($0.kind.name, $0.type) }) {
            if let first = try await edge(type, .forward), let last = try await edge(type, .reverse) { spans[name] = [first, last] }
        }
        return spans
    }

    func firstWorkout() async throws -> Date? { try await edge(.workoutType(), .forward) }

    private func edge(_ type: HKSampleType, _ order: SortOrder) async throws -> Date? {
        try await ifAllowed(nil) {
            try await HKSampleQueryDescriptor(predicates: [.sample(type: type)], sortDescriptors: [SortDescriptor(\.startDate, order: order)], limit: 1)
                .result(for: store).first?.startDate
        }
    }
}
