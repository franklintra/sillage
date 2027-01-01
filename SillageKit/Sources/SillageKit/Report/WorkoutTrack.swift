import Foundation

/// A workout second by second, as in its FIT file, for the other formats.
struct WorkoutTrack {
    typealias Moment = WorkoutFile.Second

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
    /// The cadence is in strides (two steps) or turns of the pedals a minute.
    let moments: [Moment]

    init(_ workout: Workout) {
        var workout = workout
        workout.route = Self.route(workout)
        let file = WorkoutFile(workout)
        (self.workout, distance, steps, pauses, moments) = (workout, file.distance, file.steps, file.pauses, file.seconds())
    }

    /// The points that a map can show, oldest first.
    static func route(_ workout: Workout) -> [RoutePoint] {
        workout.route.filter { abs($0.latitude) <= 90 && abs($0.longitude) <= 180 }.sorted { $0.time < $1.time }
    }

    static func isPaused(_ time: Date, _ pauses: [Workout.Span]) -> Bool { pauses.contains { $0.start <= time && time < $0.end } }

    static func cadence(_ workout: Workout) -> HeldSeries {
        workout.sport.isOnFoot ? HeldSeries(WorkoutFile.rates(workout.steps).map { Reading($0.start, $0.end, $0.value * 30) }, hold: 0)
            : HeldSeries(workout.cyclingCadence, hold: WorkoutFile.hold)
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
