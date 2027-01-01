import Foundation

/// A workout second by second, with the rules of `WorkoutFile`: a reading is held for a short time,
/// nothing is made up, and a pause has no seconds.
struct WorkoutTrack {
    struct Moment {
        var time: Date
        var heartRate, power, speed, distance, altitude: Double?
        /// Strides (two steps) or turns of the pedals a minute.
        var cadence: Double?
        var point: RoutePoint?
    }

    struct Lap {
        var span: Workout.Span
        var trigger: String
        var isRest = false
    }

    struct Totals {
        var heart = Statistics(), power = Statistics()
        var distance: Double?
        /// m/s, over the time without the pauses.
        var speed: Double?
        /// Steps, turns of the pedals or strokes a minute.
        var cadence: Double?
        var climb: Double?
    }

    let workout: Workout
    let distance: RunningTotal
    let steps: RunningTotal
    let pauses: [Workout.Span]
    let moments: [Moment]

    init(_ workout: Workout) {
        self.workout = workout
        pauses = workout.pauses.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        steps = RunningTotal(workout.steps)
        var metres = workout.distances
        let route = Self.route(workout)
        if metres.isEmpty, route.count > 1 {
            metres = zip(route, route.dropFirst()).map { Reading($0.time, $1.time, Climb.metres($0, $1)) }
        }
        let measured = metres.reduce(0) { $0 + max(0, $1.value) }
        if let total = workout.distance, total > 0, measured > 0 {
            metres = metres.map { Reading($0.start, $0.end, $0.value * total / measured) }
        }
        distance = RunningTotal(metres)
        moments = Self.moments(workout, route, distance, pauses)
    }

    /// The points that a map can show, oldest first.
    static func route(_ workout: Workout) -> [RoutePoint] {
        workout.route.filter { abs($0.latitude) <= 90 && abs($0.longitude) <= 180 }.sorted { $0.time < $1.time }
    }

    static func isPaused(_ time: Date, _ pauses: [Workout.Span]) -> Bool { pauses.contains { $0.start <= time && time < $0.end } }

    private static func moments(_ workout: Workout, _ route: [RoutePoint], _ distance: RunningTotal, _ pauses: [Workout.Span]) -> [Moment] {
        let first = workout.start.timeIntervalSince1970.rounded(.down)
        let length = workout.end.timeIntervalSince1970.rounded(.down) - first
        guard length >= 0, length < 7 * 86400 else { return [] }
        var heart = HeldSeries(workout.heartRate, hold: WorkoutFile.hold), power = HeldSeries(workout.power, hold: WorkoutFile.hold)
        var speed = HeldSeries(workout.speed, hold: WorkoutFile.hold), cadence = Self.cadence(workout)
        var pace = HeldSeries(rates(workout.distances, 1), hold: 0)
        var place = 0
        var result: [Moment] = []
        for second in 0...Int(length) {
            let time = Date(timeIntervalSince1970: first + Double(second))
            var moment = Moment(time: time)
            (moment.heartRate, moment.power, moment.cadence) = (heart.value(at: time), power.value(at: time), cadence.value(at: time))
            while place + 1 < route.count, route[place + 1].time <= time.addingTimeInterval(0.999) { place += 1 }
            if place < route.count, abs(route[place].time.timeIntervalSince(time)) < 3 {
                moment.point = route[place]
                moment.altitude = route[place].altitude
            }
            let moving = pace.value(at: time)
            moment.speed = speed.value(at: time) ?? moment.point?.speed.flatMap { $0 >= 0 ? $0 : nil } ?? moving
            let measured = moment.heartRate != nil || moment.point != nil || moment.power != nil || moment.cadence != nil || moment.speed != nil
            guard measured, !isPaused(time, pauses) else { continue }
            if !distance.isEmpty { moment.distance = distance.value(at: time) }
            result.append(moment)
        }
        return result
    }

    static func cadence(_ workout: Workout) -> HeldSeries {
        workout.sport.isOnFoot ? HeldSeries(rates(workout.steps, 30), hold: 0) : HeldSeries(workout.cyclingCadence, hold: WorkoutFile.hold)
    }

    /// Amount per second of each reading, times `factor`.
    private static func rates(_ readings: [Reading], _ factor: Double) -> [Reading] {
        readings.compactMap { reading in
            let length = reading.end.timeIntervalSince(reading.start)
            return length > 0 ? Reading(reading.start, reading.end, reading.value / length * factor) : nil
        }
    }

    var totals: Totals {
        var totals = Totals(), turns = Statistics()
        for moment in moments {
            totals.heart.add(moment.heartRate)
            totals.power.add(moment.power)
            turns.add(moment.cadence)
        }
        let metres = workout.distance ?? (distance.isEmpty ? nil : distance.total), minutes = workout.duration / 60
        totals.distance = metres
        totals.speed = metres.flatMap { $0 > 0 && minutes > 0 ? $0 / workout.duration : nil }
        let altitudes = moments.compactMap(\.altitude)
        totals.climb = workout.elevationAscended ?? (altitudes.isEmpty ? nil : Climb.measure(altitudes).up)
        let counted = workout.sport.isSwimming ? workout.strokes : workout.sport.isOnFoot ? workout.steps : []
        if !counted.isEmpty, minutes > 0 {
            totals.cadence = RunningTotal(counted).total / minutes
        } else if !workout.sport.isOnFoot {
            totals.cadence = turns.average
        }
        return totals
    }

    /// Time of a span without its pauses.
    func moving(_ span: Workout.Span) -> TimeInterval {
        pauses.reduce(span.duration) { time, pause in
            time - max(0, min(pause.end, span.end).timeIntervalSince(max(pause.start, span.start)))
        }
    }

    /// The laps of the FIT file, and the rests between them: together they cover the whole workout.
    func laps() -> [Lap] {
        let sport = workout.sport
        let marks = sport.isSwimming || [13, 14].contains(sport.sport) ? workout.segments : workout.laps
        var laps: [Lap] = []
        var start = workout.start
        for mark in marks.filter({ $0.duration >= 1 }).sorted(by: { $0.start < $1.start }) {
            let end = min(mark.end, workout.end)
            guard end.timeIntervalSince(max(start, mark.start)) >= 1 else { continue }
            if mark.start.timeIntervalSince(start) >= 1 {
                laps.append(Lap(span: .init(start, mark.start), trigger: "Manual", isRest: true))
                start = mark.start
            }
            laps.append(Lap(span: .init(start, end), trigger: "Manual"))
            start = end
        }
        if laps.isEmpty, let step = sport.autoLap {
            var target = step
            while let end = distance.time(reaching: target), end < workout.end, end > start {
                laps.append(Lap(span: .init(start, end), trigger: "Distance"))
                start = end
                target += step
            }
            if !laps.isEmpty { laps.append(Lap(span: .init(start, workout.end), trigger: "Manual")) }
        } else if !laps.isEmpty, workout.end.timeIntervalSince(start) >= 1 {
            laps.append(Lap(span: .init(start, workout.end), trigger: "Manual", isRest: true))
        }
        return laps.isEmpty ? [Lap(span: .init(workout.start, workout.end), trigger: "Manual")] : laps
    }
}
