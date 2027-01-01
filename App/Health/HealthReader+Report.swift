import Foundation
import HealthKit
import SillageKit

/// A workout in a list: what HealthKit gives without reading every sample.
struct WorkoutSummary: Identifiable, Sendable, Hashable {
    var id: UUID
    var activity: Int
    var sport: String           // `Sport.label`, in English
    var start: Date
    var end: Date
    /// Where it was. Its day and its hours are those of this zone, in the lists too.
    var timeZone: TimeZone
    var duration: TimeInterval
    var distance: Double?       // m
    var energy: Double?         // kcal
    var heartRate: Double?      // average
    var maximumHeartRate: Double?
    var source: String
    var isIndoor: Bool
}

extension [WorkoutSummary] {
    /// Without the second recording of an effort that two apps recorded, for everything that adds workouts up.
    var once: [WorkoutSummary] {
        Twins.kept(map { .init(start: $0.start, end: $0.end, hasDistance: ($0.distance ?? 0) > 0, hasHeartRate: $0.heartRate != nil) }).map { kept in
            var workout = self[kept.index]
            if workout.heartRate == nil, let twin = kept.twins.first(where: { self[$0].heartRate != nil }) {
                (workout.heartRate, workout.maximumHeartRate) = (self[twin].heartRate, self[twin].maximumHeartRate)
            }
            return workout
        }
    }
}

extension HealthReader {
    /// Newest first. `heartFrom`: for the workouts before it, a heart rate that takes a query of its own is left out.
    func summaries(from start: Date? = nil, to end: Date? = nil, heartFrom: Date = .distantPast) async throws -> [WorkoutSummary] {
        let workouts = Array(try await workouts(from: start, to: end).reversed())
        let hearts = try await WorkoutHeart.read(workouts, store) { $0.startDate >= heartFrom }
        func positive(_ value: Double?) -> Double? { value.flatMap { $0 > 0 ? $0 : nil } }
        return workouts.map { hk in
            let w = outline(hk), heart = hearts[hk.uuid]
            return WorkoutSummary(
                id: w.id, activity: w.activity, sport: w.sport.label, start: w.start, end: w.end, timeZone: w.timeZone, duration: w.duration,
                distance: positive(w.distance), energy: positive(w.activeEnergy), heartRate: heart?.average, maximumHeartRate: heart?.maximum,
                source: w.sourceName, isIndoor: w.isIndoor == true)
        }
    }

    /// A whole workout, with every sample and its route. nil when Apple Health no longer has it.
    func workout(id: UUID) async throws -> Workout? {
        let found = try await HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1).result(for: store)
        guard let hk = found.first else { return nil }
        return try await workout(hk)
    }

    /// Measures by name (`Metric.name` or `EventKind.name`), in the order of `names`, those without data left out.
    /// The first and the last step hold only what lies between `start` and `end`.
    func series(_ names: [String], from start: Date, to end: Date, grain: Grain, zone: TimeZone = .current) async throws -> [MetricSeries] {
        guard start < end else { return [] }
        // The week starts on the day that the person chose in the settings.
        var calendar = Calendar.current
        calendar.timeZone = zone
        let steps = StepCalendar(grain: grain, calendar: calendar)
        return try await inTurn(names) { name -> MetricSeries? in
            if let (metric, type, unit) = Self.quantities.first(where: { $0.metric.name == name }) {
                let points = try await ifAllowed([]) {
                    grain == .raw
                        ? try await samples(metric, type, unit, start, end)
                        : try await statistics(metric, type, unit, start, end, steps)
                }
                return MetricSeries(name: name, unit: metric.unit, isSum: metric.kind == .sum, points: points)
            }
            if let (kind, type) = Self.events.first(where: { $0.kind.name == name }) {
                let points = try await ifAllowed([]) { try await events(kind, type, start, end, steps) }
                let isCount = grain != .raw && kind.isCounted
                return MetricSeries(name: name, unit: isCount ? "count" : kind.unit, isSum: isCount || kind.isSum, points: points)
            }
            return nil
        }.compactMap { $0 }.filter { !$0.points.isEmpty }
    }

    private func samples(_ metric: Metric, _ type: HKQuantityType, _ unit: HKUnit, _ start: Date, _ end: Date) async throws -> [MetricPoint] {
        try await HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: Self.startsIn(start, end))], sortDescriptors: [SortDescriptor(\.startDate)]
        ).result(for: store).map {
            MetricPoint(start: $0.startDate, end: $0.endDate, value: $0.quantity.doubleValue(for: unit) * metric.factor, source: $0.sourceRevision.source.name)
        }
    }

    private func statistics(_ metric: Metric, _ type: HKQuantityType, _ unit: HKUnit, _ start: Date, _ end: Date, _ steps: StepCalendar) async throws -> [MetricPoint] {
        // The wrong option for a type ends the app, so the type decides and not our table.
        let adds = type.aggregationStyle == .cumulative
        let calendar = steps.calendar, midnight = calendar.startOfDay(for: start)
        // Minutes and hours are scaled to the total of their day (see below), so they need whole days.
        let scaled = adds && steps.isFine
        let from = scaled ? midnight : start
        let to = scaled ? StepCalendar(grain: .day, calendar: calendar).step(end).end : end
        let options: HKStatisticsOptions = adds ? .cumulativeSum : [.discreteAverage, .discreteMin, .discreteMax]
        let predicate = HKSamplePredicate.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: to))
        let size: DateComponents = switch steps.grain {
        case .raw, .minute: DateComponents(minute: 1)
        case .hour: DateComponents(hour: 1)
        case .day: DateComponents(day: 1)
        case .week: DateComponents(day: 7)
        case .month: DateComponents(month: 1)
        case .year: DateComponents(year: 1)
        }
        func value(_ quantity: HKQuantity?) -> Double? { quantity.map { $0.doubleValue(for: unit) * metric.factor } }
        func read(_ anchor: Date, _ size: DateComponents) async throws -> [MetricPoint] {
            try await HKStatisticsCollectionQueryDescriptor(predicate: predicate, options: options, anchorDate: anchor, intervalComponents: size)
                .result(for: store).statistics().compactMap { step in
                    guard let middle = value(adds ? step.sumQuantity() : step.averageQuantity()) else { return nil }
                    return MetricPoint(start: step.startDate, end: step.endDate, value: middle, low: value(step.minimumQuantity()), high: value(step.maximumQuantity()))
                }.sorted { $0.start < $1.start }
        }
        var points = try await read(steps.isFine ? midnight : steps.step(start).start, size)
        if scaled {
            // An amount written for a whole day adds to what the phone counted in the same minutes. The daily files correct it the same way.
            let totals = Dictionary(try await read(midnight, DateComponents(day: 1)).map { ($0.start, $0.value) }, uniquingKeysWith: +)
            let sums = Dictionary(points.map { (calendar.startOfDay(for: $0.start), $0.value) }, uniquingKeysWith: +)
            points = points.map { point in
                var point = point
                let day = calendar.startOfDay(for: point.start)
                if let total = totals[day], let sum = sums[day], total > 0, sum > 0 { point.value *= total / sum }
                return point
            }
        }
        // A sample that began earlier also fills the step before the first.
        return points.filter { $0.end > start && $0.start < end }
    }

    private func events(_ kind: EventKind, _ type: HKSampleType, _ start: Date, _ end: Date, _ steps: StepCalendar) async throws -> [MetricPoint] {
        let isRaw = steps.grain == .raw
        // A night is read whole, also when it starts before the first day.
        let margin: TimeInterval = kind == .sleep ? 86400 : 0
        let range = isRaw || !kind.isSum ? Self.startsIn(start, end)
            : HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-margin), end: end.addingTimeInterval(margin))
        let samples = try await HKSampleQueryDescriptor(predicates: [.sample(type: type, predicate: range)], sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        /// What goes on has no end yet.
        func stop(_ event: HKCategorySample) -> Date { event.hasUndeterminedDuration ? max(event.startDate, min(.now, end)) : event.endDate }

        if isRaw {
            return samples.compactMap { sample in
                let value: Double, stop = (sample as? HKCategorySample).map(stop) ?? sample.endDate
                switch sample {
                case let ecg as HKElectrocardiogram: value = Self.heartRate(ecg) ?? .nan
                case let mind as HKStateOfMind: value = mind.valence
                case is HKCategorySample: value = stop.timeIntervalSince(sample.startDate) / 3600
                default: return nil
                }
                let words = Self.words(kind, sample, isRaw: true)
                return MetricPoint(start: sample.startDate, end: stop, value: value, text: words.isEmpty ? nil : words.joined(separator: ", "),
                                   source: sample.sourceRevision.source.name)
            }
        }
        if kind == .stateOfMind {
            return steps.averages(samples.compactMap { $0 as? HKStateOfMind }.map { ($0.startDate, $0.valence, Self.words(kind, $0, isRaw: false)) })
        }
        if kind == .electrocardiogram {
            return steps.counts(samples.map { (DateInterval(start: $0.startDate, duration: 0), Self.words(kind, $0, isRaw: false)) })
        }
        let all = samples.compactMap { $0 as? HKCategorySample }
        if kind == .sleep {
            let nights = SleepTime.nights(all.map { .init($0.startDate, $0.endDate, stage: SleepStage.name($0.value), source: $0.sourceRevision.source.name) })
            return steps.sleep(nights, from: start, to: end)
        }
        let present = all.filter { !kind.isAbsence($0.value) }
        func span(_ event: HKCategorySample) -> DateInterval? { StepCalendar.clip([DateInterval(start: event.startDate, end: stop(event))], from: start, to: end).first }
        return kind.isCounted
            ? steps.counts(present.compactMap { event in span(event).map { ($0, Self.words(kind, event, isRaw: false)) } })
            : steps.hours(present.compactMap(span))
    }

    /// What an entry says besides its number: its level or its result, and what the person noted with it.
    private static func words(_ kind: EventKind, _ sample: HKSample, isRaw: Bool) -> [String] {
        switch sample {
        case let ecg as HKElectrocardiogram: return [kind.text(ecg.classification.rawValue) ?? "unrecognized"]
        case let mind as HKStateOfMind:
            return (isRaw ? [kind.text(mind.kind.rawValue)].compactMap { $0 } : [])
                + mind.labels.map { MindWord.label($0.rawValue) }.sorted() + mind.associations.map { MindWord.association($0.rawValue) }.sorted()
        case let event as HKCategorySample:
            let isFirst = kind == .menstrualFlow && event.metadata?[HKMetadataKeyMenstrualCycleStart] as? Bool == true
            return [kind.text(event.value)].compactMap { $0 } + (isFirst ? ["cycle_start"] : [])
        default: return []
        }
    }
}
