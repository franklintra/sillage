import Foundation

/// Five heart rate zones between four limits, in beats per minute.
public struct HeartZones: Sendable, Equatable, Codable {
    /// Four rising limits: zone 1 is below the first, zone 5 from the last.
    public var limits: [Double]
    public init(limits: [Double]) { self.limits = limits }
    /// 60, 70, 80 and 90 % of the heart rate reserve (Karvonen).
    public init(maximum: Double, resting: Double) { limits = [] }
    /// 0 to 4.
    public func zone(_ heartRate: Double) -> Int { 0 }
}

public struct Split: Sendable, Equatable, Identifiable {
    public var id: Int                  // from 1
    public var start: Date
    public var distance: Double         // m; the last one can be shorter
    public var duration: TimeInterval   // without the pauses
    public var heartRate: Double?
    public var power: Double?
    public var cadence: Double?         // steps (on foot) or turns (by bike) a minute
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
    /// One point every `step` seconds, averaged over the step. Same rules as the FIT file: nothing is made up.
    func trace(step: TimeInterval) -> [TracePoint] { [] }
    func splits(every metres: Double = 1000) -> [Split] { [] }
    /// Seconds in each of the five zones.
    func time(in zones: HeartZones) -> [TimeInterval] { [0, 0, 0, 0, 0] }
    /// The best average power over each duration (seconds), for those that the workout is long enough for.
    func bestPower(over durations: [TimeInterval]) -> [TimeInterval: Double] { [:] }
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
    public static func trimp(minutes: Double, heartRate: Double?, resting: Double, maximum: Double, isFemale: Bool = false) -> Double { 0 }

    /// One `Day` per local day from the first load to `end`, days without a workout included.
    public static func days(_ loads: [(date: Date, load: Double)], through end: Date, calendar: Calendar) -> [Day] { [] }
}
