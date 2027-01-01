import Foundation

/// Reads a stream of readings second by second. Times must be asked for in order.
struct HeldSeries {
    private let readings: [Reading]
    private let hold: TimeInterval
    private var index = 0

    /// An instant reading stays valid until the next one, at most `hold` seconds.
    init(_ readings: [Reading], hold: TimeInterval) {
        self.readings = readings.filter(\.value.isFinite).sorted { $0.start < $1.start }
        self.hold = hold
    }

    mutating func value(at time: Date) -> Double? {
        while index + 1 < readings.count, readings[index + 1].start <= time { index += 1 }
        guard index < readings.count, readings[index].start <= time else { return nil }
        let reading = readings[index]
        return time < max(reading.end, reading.start.addingTimeInterval(hold)) ? reading.value : nil
    }
}

/// A quantity that adds up (metres, steps): its total at any time, spread evenly inside each reading.
struct RunningTotal {
    private var starts: [Date] = []
    private var ends: [Date] = []
    private var before: [Double] = []
    private var amounts: [Double] = []
    let total: Double

    init(_ readings: [Reading]) {
        var sum = 0.0
        for reading in readings.sorted(by: { $0.start < $1.start }) where reading.value.isFinite && reading.value >= 0 {
            starts.append(reading.start)
            ends.append(reading.end)
            before.append(sum)
            amounts.append(reading.value)
            sum += reading.value
        }
        total = sum
    }

    var isEmpty: Bool { starts.isEmpty }

    func value(at time: Date) -> Double {
        var low = 0, high = starts.count          // first reading that starts after `time`
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= time { low = middle + 1 } else { high = middle }
        }
        guard low > 0 else { return 0 }
        let i = low - 1, length = ends[i].timeIntervalSince(starts[i])
        let part = length <= 0 ? 1 : min(1, time.timeIntervalSince(starts[i]) / length)
        return before[i] + amounts[i] * part
    }

    func amount(_ span: Workout.Span) -> Double { value(at: span.end) - value(at: span.start) }

    /// When the total first reaches `target`; nil when it never does.
    func time(reaching target: Double) -> Date? {
        guard target <= total, let i = before.indices.first(where: { before[$0] + amounts[$0] >= target }) else { return nil }
        let length = ends[i].timeIntervalSince(starts[i])
        return amounts[i] <= 0 ? starts[i] : starts[i].addingTimeInterval(length * (target - before[i]) / amounts[i])
    }
}

struct Statistics {
    private(set) var count = 0
    private(set) var sum = 0.0
    private(set) var low = Double.infinity
    private(set) var high = -Double.infinity

    mutating func add(_ value: Double?) {
        guard let value, value.isFinite else { return }
        count += 1
        sum += value
        low = min(low, value)
        high = max(high, value)
    }

    var average: Double? { count == 0 ? nil : sum / Double(count) }
    var minimum: Double? { count == 0 ? nil : low }
    var maximum: Double? { count == 0 ? nil : high }
}

enum Climb {
    /// Metres up and down along a trace. A change counts once it passes `threshold`, so the noise
    /// of the altimeter does not add up.
    static func measure(_ altitudes: [Double], threshold: Double = 3) -> (up: Double, down: Double) {
        guard var reference = altitudes.first else { return (0, 0) }
        var up = 0.0, down = 0.0
        for altitude in altitudes {
            let change = altitude - reference
            guard abs(change) >= threshold else { continue }
            if change > 0 { up += change } else { down -= change }
            reference = altitude
        }
        return (up, down)
    }

    static func metres(_ a: RoutePoint, _ b: RoutePoint) -> Double {
        let radians = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * radians, dLon = (b.longitude - a.longitude) * radians
        let h = pow(sin(dLat / 2), 2) + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(dLon / 2), 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }
}
