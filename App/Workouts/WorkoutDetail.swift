import CoreLocation
import Foundation
import SillageKit
import SwiftUI

/// Everything the page of a workout shows, worked out once, away from the main thread.
struct WorkoutDetail: Sendable {
    struct Fact: Identifiable, Sendable {
        var id: String { title.key }
        var title: LocalizedStringResource
        var value: String
    }

    var workout: Workout
    var rate: WorkoutFormat.Rate
    var facts: [Fact]
    var lines: [WorkoutLine]
    var length: TimeInterval
    var route: WorkoutRoute?
    var splits: [Split]
    var splitLength: Double
    var laps: [Split]
    var heart: Heart?

    struct Heart: Sendable {
        var settings: HeartSettings
        var times: [TimeInterval]
        var load: Double
    }

    private var averageHeartRate: Double?

    static func load(_ id: UUID, _ reader: HealthReader) async throws -> WorkoutDetail? {
        guard let workout = try await reader.workout(id: id) else { return nil }
        try Task.checkCancellation()
        // The average of the list and of the training load, so that one workout never shows two.
        let summary = try await reader.summaries(from: workout.start, to: workout.end.addingTimeInterval(1)).first { $0.id == id }
        var detail = WorkoutDetail(workout, heartRate: summary?.heartRate)
        detail.heart = await detail.heart(HeartSettings.current(reader.store))
        return detail
    }

    /// Apart from the rest, because the person can change the settings. nil without a heart rate.
    func heart(_ settings: HeartSettings) async -> Heart? {
        guard let averageHeartRate else { return nil }
        return Heart(settings: settings, times: workout.time(in: settings.zones),
                     load: TrainingLoad.trimp(minutes: workout.duration / 60, heartRate: averageHeartRate, resting: settings.resting,
                                              maximum: settings.maximum, isFemale: settings.isFemale))
    }

    private init(_ w: Workout, heartRate: Double?) {
        let kind = SportStyle.activity(w.activity), swims = kind == .swimming
        let onFoot = [.running, .walking, .hiking].contains(kind)
        let rate = WorkoutFormat.Rate(activity: w.activity)
        (workout, self.rate) = (w, rate)
        length = max(1, w.end.timeIntervalSince(w.start))
        // A chart is some 350 points wide on an iPhone: more would only cost time.
        let step = max(1, (length / 400).rounded(.up))
        let trace = w.trace(step: step)
        averageHeartRate = heartRate ?? Self.average(trace.compactMap(\.heartRate)) ?? Self.average(w.heartRate.map(\.value))
        splitLength = swims ? 100 : ([.cycling, .handCycling].contains(kind) ? 5000 : 1000)
        let all = w.splits(every: splitLength)
        splits = all.count > 1 ? all : []
        laps = Self.laps(w, swims || [.downhillSkiing, .snowboarding].contains(kind) ? w.segments : w.laps)
        route = WorkoutRoute(w.route)
        lines = WorkoutLine.Kind.allCases.compactMap {
            WorkoutLine($0, trace, step: step, rate: rate, onFoot: onFoot, average: w.distance.map { $0 / max(1, w.duration) })
        }
        if let averageHeartRate, let index = lines.firstIndex(where: { $0.kind == .heartRate }) { lines[index].average = averageHeartRate }

        var facts: [Fact] = []
        func add(_ title: LocalizedStringResource, _ value: String?) { if let value { facts.append(Fact(title: title, value: value)) } }
        func positive(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } }
        add("Duration", WorkoutFormat.clock(w.duration))
        if length - w.duration >= 60 { add("With the pauses", WorkoutFormat.clock(length)) }
        add("Distance", positive(w.distance).map { WorkoutFormat.distance($0, swims: swims) })
        add(rate.isPace ? "Average pace" : "Average speed", rate.text(distance: w.distance, duration: w.duration))
        add("Active energy", positive(w.activeEnergy).map { WorkoutFormat.measure($0, UnitEnergy.kilocalories) })
        add("Average heart rate", averageHeartRate.map(WorkoutFormat.beats))
        add("Highest heart rate", w.heartRate.map(\.value).max().map(WorkoutFormat.beats))
        add("Climb", positive(w.climb).map { WorkoutFormat.measure($0, UnitLength.meters) })
        add("Average power", positive(Self.average(trace.compactMap(\.power))).map { WorkoutFormat.measure($0, UnitPower.watts) })
        add("Highest power", positive(w.power.map(\.value).max()).map { WorkoutFormat.measure($0, UnitPower.watts) })
        let steps = w.steps.reduce(0) { $0 + $1.value }
        let cadence = onFoot ? steps / max(1, w.duration) * 60 : Self.average(w.cyclingCadence.map(\.value))
        add("Average cadence", positive(cadence).map { WorkoutFormat.cadence($0, onFoot: onFoot) })
        if swims {
            add("Pool length", positive(w.poolLength).map { WorkoutFormat.measure($0, UnitLength.meters, digits: $0 == $0.rounded() ? 0 : 2) })
            add("Lengths", w.lengths.isEmpty ? nil : w.lengths.count.formatted())
            add("Strokes", positive(w.strokes.reduce(0) { $0 + $1.value }).map(WorkoutFormat.whole))
        }
        self.facts = facts
    }

    private static func average(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// The laps that the person or the app marked, with what was measured in each.
    private static func laps(_ w: Workout, _ spans: [Workout.Span]) -> [Split] {
        func shared(_ a: Date, _ b: Date, _ span: Workout.Span) -> TimeInterval {
            max(0, min(b, span.end).timeIntervalSince(max(a, span.start)))
        }
        // The readings can add up to a little more or less than the total that the recording app gives.
        let measured = w.distances.reduce(0) { $0 + $1.value }
        let scale = measured > 0 ? (w.distance.map { $0 / measured } ?? 1) : 1
        let marks = spans.filter { $0.end.timeIntervalSince($0.start) >= 1 }.sorted { $0.start < $1.start }
        guard marks.count > 1 else { return [] }
        return marks.enumerated().map { index, span in
            let distance = w.distances.reduce(0.0) { sum, reading in
                let time = reading.end.timeIntervalSince(reading.start)
                if time <= 0 { return sum + (reading.start >= span.start && reading.start < span.end ? reading.value : 0) }
                return sum + reading.value * shared(reading.start, reading.end, span) / time
            }
            func within(_ readings: [Reading]) -> Double? {
                average(readings.filter { $0.start >= span.start && $0.start < span.end }.map(\.value))
            }
            let rest = w.pauses.reduce(0) { $0 + shared($1.start, $1.end, span) }
            return Split(id: index + 1, start: span.start, distance: distance * scale,
                         duration: max(0, span.end.timeIntervalSince(span.start) - rest),
                         heartRate: within(w.heartRate), power: within(w.power))
        }
    }
}

/// One curve of a workout.
struct WorkoutLine: Identifiable, Sendable {
    enum Kind: CaseIterable, Sendable { case heartRate, rate, altitude, power, cadence }

    struct Point: Identifiable, Sendable {
        var id: TimeInterval { elapsed }
        var elapsed: TimeInterval
        var value: Double
        /// A hole in the readings starts a new piece, so that no line crosses it.
        var piece: Int
    }

    var id: Kind { kind }
    var kind: Kind
    var rate: WorkoutFormat.Rate
    var onFoot: Bool
    var points: [Point] = []
    var low = 0.0, high = 0.0, average = 0.0
    var ticks: [Double] = []
    /// From the bottom to the top of the chart, for a curve that is almost flat: left alone, it has no scale or a far too fine one.
    var scale: [Double]?
    private var reach: TimeInterval

    /// nil with too little to draw. `average` is the speed of the whole workout, in metres a second.
    init?(_ kind: Kind, _ trace: [TracePoint], step: TimeInterval, rate: WorkoutFormat.Rate, onFoot: Bool, average speed: Double?) {
        (self.kind, self.rate, self.onFoot, reach) = (kind, rate, onFoot, max(15, step * 2))
        // A stop has no pace, and one near it would flatten the rest of the curve.
        let slowest = max(0.1, (speed ?? 0) / 3)
        for moment in trace {
            let value: Double? = switch kind {
            case .heartRate: moment.heartRate
            case .rate: moment.speed.flatMap { !rate.isPace || $0 >= slowest ? rate.value($0) : nil }
            case .altitude: moment.altitude
            case .power: moment.power
            case .cadence: moment.cadence
            }
            guard let value, value.isFinite else { continue }
            let hole = points.last.map { moment.elapsed - $0.elapsed > max(30, step * 3) } ?? false
            points.append(Point(elapsed: moment.elapsed, value: value, piece: (points.last?.piece ?? 0) + (hole ? 1 : 0)))
        }
        guard points.count > 2 else { return nil }
        let values = points.map(\.value)
        (low, high) = (values.min() ?? 0, values.max() ?? 0)
        average = values.reduce(0, +) / Double(values.count)
        if kind == .rate, let speed, speed > 0.05 { average = rate.value(speed) }
        let least: Double = kind == .rate ? (rate.isPace ? 20 : 2) : kind == .power ? 40 : 20
        var (bottom, top) = (low, high)
        if high - low < least {
            (bottom, top) = (max(0, (low + high - least) / 2), (low + high + least) / 2)
            scale = isPace ? [top, bottom] : [bottom, top]
        }
        ticks = isPace ? Self.paces(bottom, top) : []
    }

    var isPace: Bool { kind == .rate && rate.isPace }

    var title: LocalizedStringResource {
        switch kind {
        case .heartRate: "Heart rate"
        case .rate: rate.isPace ? "Pace" : "Speed"
        case .altitude: "Altitude"
        case .power: "Power"
        case .cadence: "Cadence"
        }
    }

    var color: Color {
        switch kind {
        case .heartRate: .red
        case .rate: .blue
        case .altitude: .green
        case .power: .orange
        case .cadence: .purple
        }
    }

    func text(_ value: Double) -> String {
        switch kind {
        case .heartRate: WorkoutFormat.beats(value)
        case .rate: rate.text(value: value)
        case .altitude: WorkoutFormat.measure(value, UnitLength.meters)
        case .power: WorkoutFormat.measure(value, UnitPower.watts)
        case .cadence: WorkoutFormat.cadence(value, onFoot: onFoot)
        }
    }

    func axis(_ value: Double) -> String { isPace ? WorkoutFormat.clock(value) : WorkoutFormat.whole(value) }

    /// The reading nearest to a moment; nil in a hole.
    func point(at elapsed: TimeInterval) -> Point? {
        var first = 0, end = points.count
        while first < end {
            let middle = (first + end) / 2
            if points[middle].elapsed < elapsed { first = middle + 1 } else { end = middle }
        }
        return points[max(0, first - 1)..<min(points.count, first + 1)]
            .min { abs($0.elapsed - elapsed) < abs($1.elapsed - elapsed) }
            .flatMap { abs($0.elapsed - elapsed) <= reach ? $0 : nil }
    }

    /// Round paces: a chart left alone would write 6:40 and 8:20.
    private static func paces(_ low: Double, _ high: Double) -> [Double] {
        let steps: [Double] = [5, 10, 15, 30, 60, 120, 300, 600]
        let step = steps.first { (high - low) / $0 <= 4 } ?? 1800
        return Array(stride(from: (low / step).rounded(.up) * step, through: high, by: step))
    }
}

/// The way of a workout, cut in pieces of one colour.
struct WorkoutRoute: Sendable {
    struct Piece: Identifiable, Sendable {
        var id: Int
        var level: Int
        var places: [CLLocationCoordinate2D]
    }

    static let colors: [Color] = [.blue, .cyan, .green, .yellow, .orange, .red]

    var pieces: [Piece] = []
    var start: CLLocationCoordinate2D
    var end: CLLocationCoordinate2D
    /// Metres a second where the colours begin and end. nil when the speed hardly changes.
    var speeds: ClosedRange<Double>?

    init?(_ all: [RoutePoint]) {
        let valid = all.filter { CLLocationCoordinate2DIsValid(.init(latitude: $0.latitude, longitude: $0.longitude)) }.sorted { $0.time < $1.time }
        guard valid.count > 1, let first = valid.first, let last = valid.last else { return nil }
        func place(_ p: RoutePoint) -> CLLocationCoordinate2D { .init(latitude: p.latitude, longitude: p.longitude) }
        (start, end) = (place(first), place(last))

        // Some 1500 points draw any route. The distance is measured before the others go, so the speed stays right.
        let every = max(1, (valid.count + 1499) / 1500)
        var kept = [first], measured: [Double] = [], metres = 0.0
        for index in 1..<valid.count {
            let a = valid[index - 1], b = valid[index]
            metres += CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
            guard index % every == 0 || index == valid.count - 1, let from = kept.last else { continue }
            let time = b.time.timeIntervalSince(from.time)
            measured.append(time > 0 ? metres / time : measured.last ?? 0)
            kept.append(b)
            metres = 0
        }

        // The map draws one line per piece. A speed that jumps around would give a thousand of them, so it is smoothed until they are few.
        var width = 2
        repeat {
            let speeds = Self.smooth(measured, width), sorted = speeds.sorted()
            let low = sorted[sorted.count / 20], high = sorted[sorted.count - 1 - sorted.count / 20]
            self.speeds = high - low > 0.1 ? low...high : nil
            pieces = []
            for (index, speed) in speeds.enumerated() {
                let level = high - low > 0.1 ? max(0, min(5, Int((speed - low) / (high - low) * 6))) : 0
                let from = kept[index], to = kept[index + 1]
                // Without a position for a minute, nobody knows the way in between.
                if to.time.timeIntervalSince(from.time) > max(60, Double(every) * 5) { continue }
                if let piece = pieces.last, piece.level == level, let end = piece.places.last, end.latitude == from.latitude, end.longitude == from.longitude {
                    pieces[pieces.count - 1].places.append(place(to))
                } else {
                    pieces.append(Piece(id: pieces.count, level: level, places: [place(from), place(to)]))
                }
            }
            width *= 2
        } while pieces.count > 200 && width <= 128
        if pieces.isEmpty { return nil }
    }

    private static func smooth(_ values: [Double], _ width: Int) -> [Double] {
        var sums = [0.0]
        for value in values { sums.append((sums.last ?? 0) + value) }
        return values.indices.map { index in
            let from = max(0, index - width), to = min(values.count, index + width + 1)
            return (sums[to] - sums[from]) / Double(to - from)
        }
    }
}
