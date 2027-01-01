import Foundation

/// One reading, in the unit that its stream names. An instant reading has `start == end`.
public struct Reading: Sendable, Equatable {
    public var start: Date
    public var end: Date
    public var value: Double
    public init(_ start: Date, _ end: Date, _ value: Double) {
        (self.start, self.end, self.value) = (start, end, value)
    }
}

public struct RoutePoint: Sendable, Equatable {
    public var time: Date
    public var latitude: Double
    public var longitude: Double
    public var altitude: Double?
    public var horizontalAccuracy: Double?
    public var speed: Double?
    public init(time: Date, latitude: Double, longitude: Double, altitude: Double? = nil,
                horizontalAccuracy: Double? = nil, speed: Double? = nil) {
        (self.time, self.latitude, self.longitude) = (time, latitude, longitude)
        (self.altitude, self.horizontalAccuracy, self.speed) = (altitude, horizontalAccuracy, speed)
    }
}

/// A workout as Apple Health holds it, without HealthKit's types, so that the file can be built
/// and tested anywhere.
public struct Workout: Sendable {
    public struct Span: Sendable, Equatable {
        public var start: Date
        public var end: Date
        public init(_ start: Date, _ end: Date) { (self.start, self.end) = (start, end) }
        var duration: TimeInterval { end.timeIntervalSince(start) }
    }

    public struct Length: Sendable {
        public var span: Span
        /// Raw value of `HKSwimmingStrokeStyle`.
        public var style: Int?
        public init(_ span: Span, style: Int? = nil) { (self.span, self.style) = (span, style) }
    }

    public var id: UUID
    /// Raw value of `HKWorkoutActivityType`.
    public var activity: Int
    public var start: Date
    public var end: Date
    /// Time without the pauses, in seconds.
    public var duration: TimeInterval
    public var timeZone: TimeZone
    public var sourceName: String
    public var sourceVersion: String?
    public var productType: String?
    public var isIndoor: Bool?
    public var isOpenWater = false
    public var isPool = false

    public var activeEnergy: Double?      // kcal
    public var basalEnergy: Double?       // kcal
    public var distance: Double?          // m
    public var elevationAscended: Double? // m
    public var elevationDescended: Double?
    public var temperature: Double?       // °C
    public var humidity: Double?          // %
    public var averageMETs: Double?
    public var poolLength: Double?        // m

    public var heartRate: [Reading] = []       // beats per minute
    public var power: [Reading] = []           // W
    public var speed: [Reading] = []           // m/s
    public var distances: [Reading] = []       // m in each reading
    public var steps: [Reading] = []           // steps in each reading
    public var cyclingCadence: [Reading] = []  // turns per minute
    public var strokes: [Reading] = []         // strokes in each reading
    public var strideLength: [Reading] = []    // m
    public var contactTime: [Reading] = []     // ms
    public var oscillation: [Reading] = []     // cm
    public var route: [RoutePoint] = []

    public var pauses: [Span] = []
    public var laps: [Span] = []
    public var segments: [Span] = []
    public var lengths: [Length] = []

    public init(id: UUID, activity: Int, start: Date, end: Date, duration: TimeInterval,
                timeZone: TimeZone, sourceName: String) {
        (self.id, self.activity, self.start, self.end) = (id, activity, start, end)
        (self.duration, self.timeZone, self.sourceName) = (duration, timeZone, sourceName)
    }

    public var sport: Sport { Sport(activity: activity, indoor: isIndoor == true, openWater: isOpenWater, pool: isPool || poolLength != nil) }

    /// `2026-11-01-170749-Running-Apple Watch.fit`: local date and time, sport, source.
    public var fileName: String {
        let source = Self.safe(sourceName.replacingOccurrences(of: "-", with: " "))
        return "\(Stamp.fileName(start, timeZone))-\(sport.label)-\(source.isEmpty ? "Unknown" : source).fit"
    }

    static func safe(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.controlCharacters).union(.newlines)
        let clean = name.components(separatedBy: bad).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return String(clean.prefix(60))
    }
}

public enum Stamp {
    static func parts(_ date: Date, _ zone: TimeZone) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    }

    static func two(_ n: Int?) -> String { let n = n ?? 0; return n < 10 ? "0\(n)" : "\(n)" }

    public static func day(_ date: Date, _ zone: TimeZone) -> String {
        let p = parts(date, zone)
        return "\(p.year ?? 0)-\(two(p.month))-\(two(p.day))"
    }

    static func fileName(_ date: Date, _ zone: TimeZone) -> String {
        let p = parts(date, zone)
        return "\(day(date, zone))-\(two(p.hour))\(two(p.minute))\(two(p.second))"
    }

    /// `2026-09-11 08:44:00 +0200`
    public static func full(_ date: Date, _ zone: TimeZone) -> String {
        let p = parts(date, zone), offset = zone.secondsFromGMT(for: date)
        let sign = offset < 0 ? "-" : "+", minutes = abs(offset) / 60
        return "\(day(date, zone)) \(two(p.hour)):\(two(p.minute)):\(two(p.second)) \(sign)\(two(minutes / 60))\(two(minutes % 60))"
    }
}
