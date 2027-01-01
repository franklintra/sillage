import Foundation

/// The size of the steps of an export. `raw` keeps every reading as Apple Health has it.
public enum Grain: String, CaseIterable, Codable, Sendable, Identifiable {
    case raw, minute, hour, day, week, month, year
    public var id: String { rawValue }
}

/// One step of a measure. For a sum (steps, energy) `value` is the total of the step; for a reading
/// (heart rate, weight) it is the average, and `low` and `high` are the extremes.
public struct MetricPoint: Sendable, Equatable, Codable {
    public var start: Date
    public var end: Date
    /// `nan` for an event without a number, like an electrocardiogram without a heart rate.
    public var value: Double
    public var low: Double?
    public var high: Double?
    /// What an event was ("deep", "mild"). Several words are separated by ", ". In a step, a sum without a text counts
    /// all the events, and those with a text are parts of it.
    public var text: String?
    /// The app or the device. Only raw readings have one.
    public var source: String?
    public init(start: Date, end: Date, value: Double, low: Double? = nil, high: Double? = nil, text: String? = nil, source: String? = nil) {
        (self.start, self.end, self.value, self.low, self.high) = (start, end, value, low, high)
        (self.text, self.source) = (text, source)
    }
}

/// A measure over the time of a report, oldest first. `name` and `unit` are those of `Metric` and `EventKind`.
public struct MetricSeries: Sendable, Equatable, Identifiable {
    public var name: String
    public var unit: String
    public var isSum: Bool
    public var points: [MetricPoint]
    public var id: String { name }
    public init(name: String, unit: String, isSum: Bool, points: [MetricPoint]) {
        (self.name, self.unit, self.isSum, self.points) = (name, unit, isSum, points)
    }
}

/// Everything that an export holds, whatever its format.
public struct Report: Sendable {
    public var title: String
    public var from: Date
    public var to: Date
    public var timeZone: TimeZone
    public var grain: Grain
    public var series: [MetricSeries]
    public var workouts: [Workout]
    public init(title: String, from: Date, to: Date, timeZone: TimeZone, grain: Grain, series: [MetricSeries] = [], workouts: [Workout] = []) {
        (self.title, self.from, self.to, self.timeZone) = (title, from, to, timeZone)
        (self.grain, self.series, self.workouts) = (grain, series, workouts)
    }

    /// A period that is over ends at midnight of the next day. This is still in its last day.
    public var lastMoment: Date { max(from, to.addingTimeInterval(-1)) }
}

public enum ExportFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case pdf, xlsx, csv, json, markdown, gpx, tcx, fit
    public var id: String { rawValue }
    public var fileExtension: String { self == .markdown ? "md" : rawValue }
    /// The formats made for one workout; each workout is then its own file.
    public var isPerWorkout: Bool { [.gpx, .tcx, .fit].contains(self) }
}

public struct ExportFile: Sendable, Equatable {
    public var name: String
    public var data: Data
    public init(name: String, data: Data) { (self.name, self.data) = (name, data) }
}

/// Turns an English word of a report ("Distance", "Running", "step_count") into the language of the person.
public typealias Translate = @Sendable (String) -> String
