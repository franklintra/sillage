import Foundation
import SillageKit

/// What the page of a workout shows, without the samples it was made from.
struct WorkoutPage: Sendable {
    struct Place: Sendable { var latitude, longitude: Double }
    struct Value: Sendable { var title, text: String }
    struct Line: Sendable { var x, y: Double }

    var id: UUID
    var fileName: String
    var sport: String
    var start: Date
    var end: Date
    var timeZone: TimeZone
    var source: String
    var values: [Value] = []
    var length: TimeInterval
    /// Seconds between two points of the charts.
    var step: TimeInterval
    var heartRate: [Line] = []
    var altitude: [Line] = []
    var averageHeartRate: Double?
    var zones: [TimeInterval] = []
    var limits: (zones: HeartZones, maximum: Double, resting: Double)?
    var splitLength = 1000.0
    var splits: [Split] = []
    var pace: Pace
    /// Cut where the GPS was silent.
    var route: [[Place]] = []

    enum Pace: Sendable {
        case kilometre, hundredMetres, speed

        init(_ sport: Sport) {
            self = [1, 11, 17].contains(sport.sport) ? .kilometre : sport.sport == 5 ? .hundredMetres : .speed
        }

        var title: String { self == .speed ? String(localized: "Speed") : String(localized: "Pace") }

        func text(_ distance: Double, _ time: TimeInterval) -> String {
            guard distance > 0, time > 0, distance / time > 0.05 else { return PDFText.none }
            return switch self {
            case .kilometre: PDFText.clock(time / distance * 1000) + " /km"
            case .hundredMetres: PDFText.clock(time / distance * 100) + " /100 m"
            case .speed: (distance / time * 3.6).formatted(.number.precision(.fractionLength(1))) + " km/h"
            }
        }
    }

    init(_ w: Workout, _ summary: WorkoutSummary, _ heart: (zones: HeartZones, maximum: Double, resting: Double)?) {
        (id, start, end, timeZone, source) = (w.id, w.start, w.end, w.timeZone, w.sourceName)
        fileName = w.fileName.hasSuffix(".fit") ? String(w.fileName.dropLast(4)) : w.fileName
        sport = MeasureNames.translate(w.sport.label)
        pace = Pace(w.sport)
        length = w.end.timeIntervalSince(w.start)
        step = max(5, (length / 400).rounded(.up))
        let trace = w.trace(step: step)
        heartRate = trace.compactMap { point in point.heartRate.map { Line(x: point.elapsed, y: $0) } }
        altitude = trace.compactMap { point in point.altitude.map { Line(x: point.elapsed, y: $0) } }
        func average(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }
        averageHeartRate = summary.heartRate ?? average(heartRate.map(\.y))
        if let heart, heart.zones.limits.count == 4, !heartRate.isEmpty {
            let times = w.time(in: heart.zones)
            if times.count == 5, times.contains(where: { $0 > 0 }) { (zones, limits) = (times, heart) }
        }
        let distance = w.distance ?? summary.distance ?? 0
        splitLength = [pace == .hundredMetres ? 100 : pace == .speed ? 5000 : 1000, 1000, 2000, 5000, 10000, 20000, 50000]
            .first { distance / $0 <= 30 } ?? 100_000
        splits = distance > 0 ? w.splits(every: splitLength) : []
        route = Self.route(w.route)

        func add(_ title: String, _ text: String?) { if let text { values.append(Value(title: title, text: text)) } }
        add(String(localized: "Duration"), PDFText.clock(w.duration))
        if length - w.duration > 60 { add(String(localized: "With the pauses"), PDFText.clock(length)) }
        if distance > 0 {
            add(String(localized: "Distance"), pace == .hundredMetres ? PDFText.whole(distance) + " m" : PDFText.kilometres(distance))
            add(pace.title, pace.text(distance, w.duration))
        }
        add(String(localized: "Average bpm"), averageHeartRate.map(PDFText.whole))
        add(String(localized: "Highest bpm"), (summary.maximumHeartRate ?? w.heartRate.map(\.value).max()).map(PDFText.whole))
        add(String(localized: "Active energy"), (w.activeEnergy ?? summary.energy).map { PDFText.whole($0) + " kcal" })
        add(String(localized: "Climb"), w.elevationAscended.map { PDFText.whole($0) + " m" })
        add(String(localized: "Average power"), average(trace.compactMap(\.power)).map { PDFText.whole($0) + " W" })
        add(String(localized: "Temperature"), w.temperature.map { PDFText.whole($0) + " °C" })
        add(String(localized: "Humidity"), w.humidity.map { PDFText.whole($0) + " %" })
    }

    private static func route(_ points: [RoutePoint]) -> [[Place]] {
        let points = points.filter { $0.latitude.isFinite && $0.longitude.isFinite }.sorted { $0.time < $1.time }
        let every = max(1, points.count / 2000)
        var parts: [[Place]] = [], last: RoutePoint?
        for (index, point) in points.enumerated() {
            let cut = last.map { point.time.timeIntervalSince($0.time) > 60 } ?? true
            last = point
            if cut { parts.append([]) }
            guard cut || index.isMultiple(of: every) || index == points.count - 1 else { continue }
            parts[parts.count - 1].append(Place(latitude: point.latitude, longitude: point.longitude))
        }
        return parts.filter { $0.count > 1 }
    }
}
