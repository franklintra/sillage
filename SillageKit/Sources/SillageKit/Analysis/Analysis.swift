import Foundation

/// Five heart rate zones between four limits, in beats per minute.
public struct HeartZones: Sendable, Equatable, Codable {
    /// Four rising limits: zone 1 is below the first, zone 5 from the last.
    public var limits: [Double]
    public init(limits: [Double]) { self.limits = limits }
    /// 60, 70, 80 and 90 % of the heart rate reserve (Karvonen).
    public init(maximum: Double, resting: Double) {
        let reserve = max(0, maximum - resting)
        limits = [60, 70, 80, 90].map { resting + reserve * $0 / 100 }
    }
    /// 0 to 4.
    public func zone(_ heartRate: Double) -> Int { min(4, limits.filter { $0 <= heartRate }.count) }
}

public struct Split: Sendable, Equatable, Identifiable {
    public var id: Int                  // from 1
    public var start: Date
    public var distance: Double         // m; the last one can be shorter
    public var duration: TimeInterval   // without the pauses
    public var heartRate: Double?
    public var power: Double?
    public var cadence: Double?         // steps (on foot), turns (by bike) or strokes (in the water) a minute
    public var climb: Double?
    public init(id: Int, start: Date, distance: Double, duration: TimeInterval, heartRate: Double? = nil, power: Double? = nil, cadence: Double? = nil, climb: Double? = nil) {
        (self.id, self.start, self.distance, self.duration) = (id, start, distance, duration)
        (self.heartRate, self.power, self.cadence, self.climb) = (heartRate, power, cadence, climb)
    }
}

/// A moment of a workout, for the charts and the map.
public struct TracePoint: Sendable, Equatable, Identifiable {
    public var id: TimeInterval { elapsed }
    public var time: Date
    public var elapsed: TimeInterval
    public var heartRate, speed, power, cadence, altitude, distance: Double?
    public var latitude, longitude: Double?
    public init(time: Date, elapsed: TimeInterval) { (self.time, self.elapsed) = (time, elapsed) }
}

public extension Workout {
    /// One point every `step` seconds (at least 1), averaged over the step. Same rules as the FIT file: nothing is made up.
    ///
    /// `elapsed` counts the pauses. A step inside a pause, or without any reading, has no point, so a
    /// chart must cut its line where two points are more than `step` apart. The place and the distance
    /// are those of the beginning of the step.
    func trace(step: TimeInterval) -> [TracePoint] {
        let step = step.isFinite ? max(1, step) : 1
        let file = WorkoutFile(self), seconds = file.seconds()
        // The seconds of the file are whole, so the steps start on a whole second too.
        let first = start.timeIntervalSince1970.rounded(.down)
        // The file has no cadence in the water.
        var strokeRate = HeldSeries(file.sport.isSwimming ? WorkoutFile.rates(strokes) : [], hold: 0)
        var result: [TracePoint] = []
        var index = 0
        while index < seconds.count {
            let number = ((seconds[index].time.timeIntervalSince1970 - first) / step).rounded(.down)
            var point = TracePoint(time: Date(timeIntervalSince1970: first + number * step), elapsed: number * step)
            var heart = Statistics(), speed = Statistics(), power = Statistics(), cadence = Statistics(), altitude = Statistics()
            while index < seconds.count, seconds[index].time.timeIntervalSince1970 - first < (number + 1) * step {
                let second = seconds[index]
                heart.add(second.heartRate)
                speed.add(second.speed)
                power.add(second.power)
                altitude.add(second.altitude)
                cadence.add(file.sport.isSwimming ? strokeRate.value(at: second.time).map { $0 * 60 }
                            : second.cadence.map { file.sport.isOnFoot ? $0 * 2 : $0 })
                point.distance = point.distance ?? second.distance
                if point.latitude == nil, let place = second.point { (point.latitude, point.longitude) = (place.latitude, place.longitude) }
                index += 1
            }
            (point.heartRate, point.speed, point.power) = (heart.average, speed.average, power.average)
            (point.cadence, point.altitude) = (cadence.average, altitude.average)
            result.append(point)
        }
        return result
    }

    /// Empty when the workout has no distance. The splits add up to its distance.
    func splits(every metres: Double = 1000) -> [Split] {
        let file = WorkoutFile(self)
        guard metres.isFinite, metres >= 1, file.distance.total > 0 else { return [] }
        let seconds = file.seconds()
        var result: [Split] = []
        func add(_ span: Span) {
            let inside = WorkoutFile.slice(seconds, span), stats = WorkoutFile.Totals(inside), time = file.moving(span)
            let altitudes = inside.compactMap(\.altitude)
            result.append(Split(id: result.count + 1, start: span.start, distance: file.distance.amount(span), duration: time,
                                heartRate: stats.heart.average, power: stats.power.average,
                                cadence: file.cadence(stats, span, time).map { file.sport.isOnFoot ? $0 * 2 : $0 },
                                climb: altitudes.isEmpty ? nil : Climb.measure(altitudes).up))
        }
        var from = start, target = metres
        while let to = file.distance.time(reaching: target), to < end {
            // A single reading can hold several splits at one moment: they stay together.
            if to > from { add(Span(from, to)); from = to }
            target += metres
        }
        // Standing still after the last full split is not a split.
        if file.distance.amount(Span(from, end)) >= 1 { add(Span(from, end)) }
        return result
    }

    /// Metres up: what the recording app gives, else from the altitudes of the route. nil without any.
    var climb: Double? {
        if let elevationAscended { return elevationAscended }
        let altitudes = WorkoutFile(self).seconds().compactMap(\.altitude)
        return altitudes.isEmpty ? nil : Climb.measure(altitudes).up
    }

    /// Seconds in each of the five zones. Time in a pause or without a heart rate is in none.
    func time(in zones: HeartZones) -> [TimeInterval] {
        var result = [TimeInterval](repeating: 0, count: 5)
        for second in WorkoutFile(self).seconds() where second.time < end {
            if let rate = second.heartRate { result[zones.zone(rate)] += 1 }
        }
        return result
    }

    /// The best average power over each duration (seconds), for those that the workout is long enough for.
    ///
    /// The time is that of the clock, and a second in a pause or without a reading counts as 0 W. So two
    /// efforts with a rest between them never look like a single one.
    func bestPower(over durations: [TimeInterval]) -> [TimeInterval: Double] {
        let first = start.timeIntervalSince1970.rounded(.down), length = end.timeIntervalSince(start)
        let seconds = WorkoutFile(self).seconds().filter { $0.time < end }
        guard seconds.contains(where: { $0.power != nil }) else { return [:] }
        var watts = [Double](repeating: 0, count: Int((end.timeIntervalSince1970 - first).rounded(.up)))
        for second in seconds { watts[Int(second.time.timeIntervalSince1970 - first)] = second.power ?? 0 }
        var sums = [0.0]                          // energy from the start to each second
        sums.reserveCapacity(watts.count + 1)
        for value in watts { sums.append(sums[sums.count - 1] + value) }
        var result: [TimeInterval: Double] = [:]
        for duration in durations where duration >= 1 && duration <= length {
            let window = Int(duration.rounded(.down))
            let best = (window..<sums.count).reduce(0) { max($0, sums[$1] - sums[$1 - window]) }
            result[duration] = best / Double(window)
        }
        return result
    }
}

public enum TrainingLoad {
    public struct Day: Sendable, Equatable, Identifiable {
        public var id: Date { date }
        public var date: Date
        public var load: Double
        /// 42-day average of the load (CTL).
        public var fitness: Double
        /// 7-day average of the load (ATL).
        public var fatigue: Double
        /// Fitness less fatigue, both of the day before (TSB).
        public var form: Double
        public init(date: Date, load: Double, fitness: Double, fatigue: Double, form: Double) {
            (self.date, self.load, self.fitness, self.fatigue, self.form) = (date, load, fitness, fatigue, form)
        }
    }

    /// Banister's TRIMP from an average heart rate. 0 without one.
    public static func trimp(minutes: Double, heartRate: Double?, resting: Double, maximum: Double, isFemale: Bool = false) -> Double {
        guard let heartRate, heartRate.isFinite, minutes > 0, maximum > resting else { return 0 }
        let reserve = min(1, max(0, (heartRate - resting) / (maximum - resting)))
        return minutes * reserve * (isFemale ? 0.86 * exp(1.67 * reserve) : 0.64 * exp(1.92 * reserve))
    }

    /// One `Day` per local day from the first load to `end`, days without a workout included.
    /// The averages start at 0, so they are too low for the first weeks: give loads from well before the days to show.
    public static func days(_ loads: [(date: Date, load: Double)], through end: Date, calendar: Calendar) -> [Day] {
        var totals: [Date: Double] = [:]
        for item in loads where item.load.isFinite { totals[calendar.startOfDay(for: item.date), default: 0] += item.load }
        guard var day = totals.keys.min() else { return [] }
        let slow = 1 - exp(-1.0 / 42), fast = 1 - exp(-1.0 / 7)
        var fitness = 0.0, fatigue = 0.0
        var result: [Day] = []
        while day <= end {
            let load = totals[day] ?? 0, form = fitness - fatigue
            fitness += (load - fitness) * slow
            fatigue += (load - fatigue) * fast
            result.append(Day(date: day, load: load, fitness: fitness, fatigue: fatigue, form: form))
            // A day has 23 or 25 hours when the clocks change, and may not start at midnight.
            guard let next = calendar.date(byAdding: .day, value: 1, to: day).map(calendar.startOfDay), next > day else { break }
            day = next
        }
        return result
    }
}
