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
    var duration: TimeInterval
    var distance: Double?       // m
    var energy: Double?         // kcal
    var heartRate: Double?      // average
    var maximumHeartRate: Double?
    var source: String
    var isIndoor: Bool
}

extension HealthReader {
    /// Newest first.
    func summaries(from start: Date? = nil, to end: Date? = nil) async throws -> [WorkoutSummary] {
        let perMinute = HKUnit.count().unitDivided(by: .minute()), rate = HKQuantityType(.heartRate)
        let workouts = Array(try await workouts(from: start, to: end).reversed())
        func positive(_ value: Double?) -> Double? { value.flatMap { $0 > 0 ? $0 : nil } }
        var summaries = workouts.map { hk in
            let w = outline(hk), heart = hk.statistics(for: rate)
            return WorkoutSummary(
                id: w.id, activity: w.activity, sport: w.sport.label, start: w.start, end: w.end, duration: w.duration,
                distance: positive(w.distance), energy: positive(w.activeEnergy),
                heartRate: heart?.averageQuantity()?.doubleValue(for: perMinute), maximumHeartRate: heart?.maximumQuantity()?.doubleValue(for: perMinute),
                source: w.sourceName, isIndoor: w.isIndoor == true)
        }
        // WHOOP and others write a heart rate that is not tied to the workout. One query each, so only for the newest.
        let without = Array(summaries.indices.filter { summaries[$0].heartRate == nil }.prefix(200))
        let found = try await Self.inTurn(without) { index -> [Double?] in
            try await ifAllowed([]) {
                let heart = try await HKStatisticsQueryDescriptor(
                    predicate: .quantitySample(type: rate, predicate: Self.sameSource(workouts[index])), options: [.discreteAverage, .discreteMax]
                ).result(for: store)
                return [heart?.averageQuantity()?.doubleValue(for: perMinute), heart?.maximumQuantity()?.doubleValue(for: perMinute)]
            }
        }
        for (index, heart) in zip(without, found) where heart.count == 2 {
            (summaries[index].heartRate, summaries[index].maximumHeartRate) = (heart[0], heart[1])
        }
        return summaries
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
        return try await Self.inTurn(names) { name -> MetricSeries? in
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
                return MetricSeries(name: name, unit: kind.unit, isSum: kind.isSum, points: points)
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

        guard kind.isSum else {
            let readings = samples.compactMap { sample -> MetricPoint? in
                switch sample {
                case let ecg as HKElectrocardiogram:
                    Self.heartRate(ecg).map { MetricPoint(start: ecg.startDate, end: ecg.endDate, value: $0, text: kind.text(ecg.classification.rawValue) ?? "unrecognized",
                                                            source: ecg.sourceRevision.source.name) }
                case let mind as HKStateOfMind:
                    MetricPoint(start: mind.startDate, end: mind.endDate, value: mind.valence,
                                text: ([kind.text(mind.kind.rawValue)].compactMap { $0 } + mind.labels.map { MindWord.label($0.rawValue) }.sorted()).joined(separator: ", "), source: mind.sourceRevision.source.name)
                default: nil
                }
            }
            return isRaw ? readings : steps.averages(readings.map { ($0.start, $0.value) })
        }

        let all = samples.compactMap { $0 as? HKCategorySample }
        /// What goes on has no end yet.
        func stop(_ event: HKCategorySample) -> Date { event.hasUndeterminedDuration ? max(event.startDate, min(.now, end)) : event.endDate }
        if isRaw {
            return all.map {
                MetricPoint(start: $0.startDate, end: stop($0), value: stop($0).timeIntervalSince($0.startDate) / 3600,
                            text: kind.text($0.value), source: $0.sourceRevision.source.name)
            }
        }
        var spans = all.filter { !kind.isAbsence($0.value) }.map { DateInterval(start: $0.startDate, end: stop($0)) }
        if kind == .sleep {
            let nights = SleepTime.nights(all.map { .init($0.startDate, $0.endDate, stage: SleepStage.name($0.value), source: $0.sourceRevision.source.name) })
            guard steps.isFine else { return steps.sums(nights.filter { $0.end >= start && $0.end < end }.map { ($0.end, $0.hours) }) }
            spans = nights.flatMap(\.asleep)
        }
        return steps.hours(spans.compactMap { span in
            guard span.start < end, span.end > start || span.start >= start else { return nil }
            return DateInterval(start: max(span.start, start), end: min(span.end, end))
        })
    }
}
