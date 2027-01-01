import Foundation

/// Made-up workouts, for the tests and the demo. Their numbers are round on purpose: a reader can
/// check the files against them.
public enum Samples {
    static let zone = TimeZone(identifier: "Europe/Zurich")!
    /// 1 June 2026, 08:00:00 in Zurich.
    static let morning = Date(timeIntervalSince1970: 1_780_293_600)

    private static func base(_ activity: Int, hour: Double, minutes: Double, source: String) -> Workout {
        let start = morning.addingTimeInterval(hour * 3600)
        return Workout(id: UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, UInt8(activity), UInt8(hour))), activity: activity,
                       start: start, end: start.addingTimeInterval(minutes * 60), duration: minutes * 60, timeZone: zone, sourceName: source)
    }

    private static func every(_ step: Double, _ workout: Workout, _ value: (Double) -> Double) -> [Reading] {
        stride(from: 0, to: workout.end.timeIntervalSince(workout.start), by: step).map {
            Reading(workout.start.addingTimeInterval($0), workout.start.addingTimeInterval($0 + step), value($0))
        }
    }

    /// 30 minutes at 3 m/s and 180 steps a minute, heart rate 120 then 160, with a route due north.
    public static var run: Workout {
        var w = base(37, hour: 0, minutes: 30, source: "Apple\u{A0}Watch")
        (w.productType, w.isIndoor, w.activeEnergy, w.basalEnergy, w.distance) = ("Watch6,15", false, 400, 40, 5400)
        (w.temperature, w.humidity, w.averageMETs) = (-3, 64, 9.5)
        w.heartRate = every(5, w) { $0 < 900 ? 120 : 160 }.map { Reading($0.start, $0.start, $0.value) }
        w.distances = every(3, w) { _ in 9 }
        w.steps = every(3, w) { _ in 9 }
        w.speed = every(3, w) { _ in 3 }
        w.power = every(3, w) { _ in 250 }
        w.strideLength = every(3, w) { _ in 1 }
        w.contactTime = every(3, w) { _ in 240 }
        w.oscillation = every(3, w) { _ in 9 }
        w.route = (0...1800).map { second in
            RoutePoint(time: w.start.addingTimeInterval(Double(second)), latitude: 47 + Double(second) * 3 / 111_195, longitude: 8.5,
                       altitude: 400 + Double(second) / 18, horizontalAccuracy: 4, speed: 3)
        }
        return w
    }

    /// Four lengths of 50 m in 50 s with 20 strokes, a rest of 30 s in the middle, turns of 2 s.
    public static var swim: Workout {
        var w = base(46, hour: 2, minutes: 5, source: "Apple\u{A0}Watch")
        (w.productType, w.isIndoor, w.activeEnergy, w.distance, w.poolLength) = ("Watch6,15", true, 60, 200, 50)
        let starts = [10.0, 62, 142, 194]
        for start in starts {
            let from = w.start.addingTimeInterval(start), to = from.addingTimeInterval(50)
            w.lengths.append(.init(.init(from, to), style: 2))
            w.strokes.append(Reading(from, to, 20))
            w.distances.append(Reading(from, to, 50))
        }
        w.segments = [.init(w.start.addingTimeInterval(10), w.start.addingTimeInterval(112)),
                      .init(w.start.addingTimeInterval(142), w.start.addingTimeInterval(244))]
        w.heartRate = every(5, w) { _ in 140 }.map { Reading($0.start, $0.start, $0.value) }
        return w
    }

    /// An hour indoors at 200 W and 90 turns a minute, with a pause of ten minutes.
    public static var ride: Workout {
        var w = base(13, hour: 4, minutes: 60, source: "Wahoo")
        (w.isIndoor, w.activeEnergy, w.distance, w.duration) = (true, 600, 30000, 3000)
        let pause = Workout.Span(w.start.addingTimeInterval(1800), w.start.addingTimeInterval(2400))
        w.pauses = [pause]
        func moving(_ readings: [Reading]) -> [Reading] { readings.filter { $0.end <= pause.start || $0.start >= pause.end } }
        w.heartRate = moving(every(5, w) { _ in 150 })
        w.power = moving(every(1, w) { _ in 200 })
        w.cyclingCadence = moving(every(1, w) { _ in 90 })
        w.speed = moving(every(1, w) { _ in 10 })
        w.distances = moving(every(1, w) { _ in 10 })
        return w
    }

    /// A strap that gives the heart rate and the energy, nothing else, and stops for five minutes.
    public static var strap: Workout {
        var w = base(50, hour: 6, minutes: 40, source: "WHOOP")
        w.activeEnergy = 210
        w.heartRate = every(5, w) { _ in 110 }.filter { !(600..<900).contains($0.start.timeIntervalSince(w.start)) }
            .map { Reading($0.start, $0.start, $0.value) }
        return w
    }

    /// A workout typed in by hand: no reading at all.
    public static var empty: Workout { base(57, hour: 8, minutes: 20, source: "Health") }

    public static var all: [Workout] { [run, swim, ride, strap, empty] }

    public static var day: DayFile {
        func entry(_ hour: Double, _ qty: Double, _ source: String) -> Entry {
            Entry(date: morning.addingTimeInterval(hour * 3600), qty: qty, source: source, zone: zone)
        }
        return DayFile([
            .init(name: "step_count", units: "count", data: [entry(1, 1200, "iPhone"), entry(0, 800, "iPhone|Apple\u{A0}Watch")]),
            .init(name: "vo2_max", units: "ml/(kg·min)", data: [entry(1, 51.5, "Apple\u{A0}Watch")]),
            .init(name: "resting_heart_rate", units: "count/min", data: [entry(0, 48, "Apple\u{A0}Watch"), entry(0, 50, "WHOOP")]),
            .init(name: "heart_rate_variability", units: "ms", data: [entry(0, 62.25, "Apple\u{A0}Watch")]),
            .init(name: "walking_asymmetry_percentage", units: "%", data: [entry(3, 2, "iPhone")]),
            .init(name: "uv_exposure", units: "count", data: []),
        ])
    }
}
