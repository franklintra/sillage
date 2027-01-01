import Foundation

enum Cell {
    case empty
    case text(String)
    case number(Double)
    /// Seconds of local time since 1970: a date alone, or with its time.
    case day(Int), time(Int)
    case duration(TimeInterval)
}

/// Lines and columns for a sheet, a CSV file or a Markdown table. Lines are made when they are
/// written: a year of heart rate has 500,000.
struct Table {
    var name: String
    /// Lines above the headers, in a sheet.
    var top: [[Cell]] = []
    var headers: [String]
    var count: Int
    var row: (Int) -> [Cell]
}

/// A measure ready to be written, oldest first. Only an event can have a value that is not finite: it then has none.
struct Measure {
    var name: String
    var title: String
    var unit: String
    var isSum: Bool
    var isEvent: Bool
    /// Its texts make lines of their own: kinds of an event, which overlap ("in bed" and "deep"), and
    /// devices of raw amounts, which count the same steps twice.
    var isSplit: Bool
    var points: [MetricPoint]

    /// What sets the lines of a measure apart.
    func kind(_ point: MetricPoint) -> String? { isEvent ? point.text : point.source }

    var header: String { unit.isEmpty ? title : "\(title) (\(unit))" }
}

struct ReportTables {
    let report: Report
    let translate: Translate
    let clock: LocalClock
    let measures: [Measure]
    let workouts: [Workout]

    init(_ report: Report, _ translate: @escaping Translate) {
        (self.report, self.translate, clock) = (report, translate, LocalClock(report.timeZone))
        measures = report.series.compactMap { Self.measure($0, report.grain, translate) }
        workouts = report.workouts.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
    }

    /// With days or longer steps, the measures share one table with a line per step.
    var isWide: Bool { [.day, .week, .month, .year].contains(report.grain) }
    var title: String { translate(report.title) }
    var firstDay: Int { clock.seconds(report.from) }
    var lastDay: Int { clock.seconds(report.lastMoment) }

    private static let eventNames = Set(EventKind.all.map(\.name))

    private static func measure(_ series: MetricSeries, _ grain: Grain, _ translate: Translate) -> Measure? {
        let isEvent = eventNames.contains(series.name)
        var points = series.points.filter { $0.value.isFinite || isEvent && $0.text != nil }
        guard !points.isEmpty else { return nil }
        func precedes(_ a: MetricPoint, _ b: MetricPoint) -> Bool {
            (a.start, a.end, a.text ?? "", a.source ?? "", a.value) < (b.start, b.end, b.text ?? "", b.source ?? "", b.value)
        }
        if zip(points, points.dropFirst()).contains(where: { precedes($1, $0) }) { points.sort(by: precedes) }
        let key = "measure.\(series.name)", title = translate(key)
        let hasDevices = grain == .raw && points.contains { $0.source != points[0].source }
        return Measure(name: series.name, title: title == key ? series.name.replacingOccurrences(of: "_", with: " ") : title,
                       unit: unit(series.unit), isSum: series.isSum, isEvent: isEvent, isSplit: series.isSum && (isEvent || hasDevices), points: points)
    }

    /// The unit as people write it. The daily files call the hours of an event "stage" or "event".
    private static func unit(_ unit: String) -> String {
        switch unit {
        case "count", "appleEffortScore", "valence": ""
        case "stage", "event": "h"
        case "count/min": "/min"
        case "km/hr": "km/h"
        case "degC": "°C"
        case "dBASPL": "dB"
        default: unit
        }
    }

    private static let stages = ["in_bed": "In bed", "asleep": "Asleep", "awake": "Awake", "core": "Core sleep", "deep": "Deep sleep", "rem": "REM sleep"]

    private func label(_ text: String, of measure: Measure) -> String {
        guard measure.isEvent else { return text }
        if measure.name == EventKind.sleep.name, let stage = Self.stages[text] { return translate(stage) }
        return text.components(separatedBy: ", ").map { word in
            let key = "event.\(word)", found = translate(key)
            return found == key ? word.replacingOccurrences(of: "_", with: " ") : found
        }.joined(separator: ", ")
    }

    private func title(_ measure: Measure, _ text: String?) -> String {
        text.map { "\(measure.title): \(label($0, of: measure))" } ?? measure.title
    }

    // MARK: - Summary

    /// The points of a measure by text, when its texts are apart. Otherwise all of them.
    private func totals(_ points: some Sequence<MetricPoint>, of measure: Measure) -> [(text: String?, count: Int, all: Statistics, range: Statistics)] {
        var found: [String?: (count: Int, all: Statistics, range: Statistics)] = [:]
        for point in points {
            let kind = measure.isSplit ? measure.kind(point) : nil
            var entry = found.removeValue(forKey: kind) ?? (0, Statistics(), Statistics())
            entry.count += 1
            entry.all.add(point.value)
            entry.range.add(point.low ?? point.value)
            entry.range.add(point.high ?? point.value)
            found[kind] = entry
        }
        return found.sorted { ($0.key ?? "") < ($1.key ?? "") }.map { ($0.key, $0.value.count, $0.value.all, $0.value.range) }
    }

    func summary() -> Table {
        let lines = measures.flatMap { measure in
            totals(measure.points, of: measure).map { text, count, all, range -> [Cell] in
                [.text(title(measure, text)), measure.unit.isEmpty ? .empty : .text(measure.unit), .number(Double(count)),
                 measure.isSum ? .number(all.sum) : .empty, measure.isSum ? .empty : Self.number(all.average),
                 Self.number(range.minimum), Self.number(range.maximum)]
            }
        }
        let top: [[Cell]] = [
            [.text(title)], [.text(translate("Period")), .day(firstDay), .day(lastDay)],
            [.text(translate("Workouts")), .number(Double(workouts.count))], [],
        ]
        return Table(name: translate("Summary"), top: top,
                     headers: ["Measure", "Unit", "Count", "Total", "Average", "Lowest", "Highest"].map(translate), count: lines.count) { lines[$0] }
    }

    static func number(_ value: Double?) -> Cell { value.flatMap { $0.isFinite ? .number($0) : nil } ?? .empty }

    // MARK: - Workouts

    func workoutTable() -> Table {
        let lines = workouts.map { workout -> [Cell] in
            let clock = LocalClock(workout.timeZone), totals = WorkoutTrack(workout).totals
            return [
                .time(clock.seconds(workout.start)), .time(clock.seconds(workout.end)), .text(translate(workout.sport.label)), .text(workout.sourceName),
                .duration(workout.duration), Self.number(totals.distance.map { $0 / 1000 }),
                workout.sport.isOnFoot ? totals.speed.map { .duration(1000 / $0) } ?? .empty : .empty,
                workout.sport.isSwimming ? totals.speed.map { .duration(100 / $0) } ?? .empty : .empty,
                Self.number(totals.speed.map { $0 * 3.6 }), Self.number(totals.heart.average), Self.number(totals.heart.maximum),
                Self.number(workout.activeEnergy), Self.number(totals.climb), Self.number(totals.power.average), Self.number(totals.cadence),
            ]
        }
        let headers = [("Date", ""), ("End", ""), ("Sport", ""), ("Source", ""), ("Duration", ""), ("Distance", "km"), ("Pace", "/km"), ("Pace", "/100 m"),
                       ("Speed", "km/h"), ("Average heart rate", "/min"), ("Highest heart rate", "/min"), ("Active energy", "kcal"),
                       ("Climb", "m"), ("Average power", "W"), ("Cadence", "/min")]
        return Table(name: translate("Workouts"), headers: headers.map { $1.isEmpty ? translate($0) : "\(translate($0)) (\($1))" }, count: lines.count) { lines[$0] }
    }

    // MARK: - Measures

    /// Every point of one measure.
    func table(of measure: Measure) -> Table {
        let points = measure.points, clock = self.clock, isWide = self.isWide
        let hasEnd = report.grain == .raw && points.contains { $0.end > $0.start }
        let hasRange = Self.hasRange(points), hasText = points.contains { $0.text != nil }, hasSource = points.contains { $0.source != nil }
        var headers = [translate(hasEnd ? "Start time" : "Date")]
        if hasEnd { headers.append(translate("End")) }
        headers.append(measure.header)
        if hasRange { headers += [translate("Lowest"), translate("Highest")] }
        if hasText { headers.append(translate("Type")) }
        if hasSource { headers.append(translate("Source")) }
        let texts = Dictionary(uniqueKeysWithValues: Set(points.compactMap(\.text)).map { ($0, label($0, of: measure)) })
        return Table(name: measure.title, headers: headers, count: points.count) { index in
            let point = points[index], start = clock.seconds(point.start)
            var cells: [Cell] = [isWide ? .day(start) : .time(start)]
            if hasEnd { cells.append(.time(clock.seconds(point.end))) }
            cells.append(Self.number(point.value))
            if hasRange { cells += [Self.number(point.low), Self.number(point.high)] }
            if hasText { cells.append(point.text.map { .text(texts[$0] ?? $0) } ?? .empty) }
            if hasSource { cells.append(point.source.map(Cell.text) ?? .empty) }
            return cells
        }
    }

    private static func hasRange(_ points: [MetricPoint]) -> Bool {
        points.contains { point in [point.low, point.high].contains { $0 != nil && $0 != point.value } }
    }

    /// A line per step, and a column per measure. Three when its steps have extremes, one more for its words; one per kind of event.
    func wideTable() -> Table {
        struct Line: Hashable { var day: Int; var turn: Int }
        var headers = [translate("Date")]
        var columns: [[Line: Cell]] = []
        for measure in measures {
            let kinds = measure.isSplit ? Set(measure.points.map(measure.kind)).sorted { ($0 ?? "") < ($1 ?? "") } : [nil]
            for kind in kinds {
                let points = measure.isSplit ? measure.points.filter { measure.kind($0) == kind } : measure.points
                var values: [Line: Cell] = [:], lows = values, highs = values, words = values
                for point in points {
                    // Two values on the same day get two lines: nothing is dropped.
                    var line = Line(day: ByteWriter.floor(clock.seconds(point.start), 86400) * 86400, turn: 0)
                    while values[line] != nil { line.turn += 1 }
                    values[line] = Self.number(point.value)
                    lows[line] = point.low.map(Self.number)
                    highs[line] = point.high.map(Self.number)
                    words[line] = point.text.map { .text(label($0, of: measure)) }
                }
                let name = title(measure, kind), unit = measure.unit.isEmpty ? "" : " (\(measure.unit))"
                headers.append(name + unit)
                columns.append(values)
                if Self.hasRange(points) {
                    headers += [translate("Lowest"), translate("Highest")].map { "\(name), \($0)\(unit)" }
                    columns += [lows, highs]
                }
                if !measure.isSplit, !words.isEmpty {
                    headers.append("\(name), \(translate("Details"))")
                    columns.append(words)
                }
            }
        }
        let lines = Set(columns.flatMap(\.keys)).sorted { ($0.day, $0.turn) < ($1.day, $1.turn) }
        return Table(name: translate("Measures"), headers: headers, count: lines.count) { index in
            [.day(lines[index].day)] + columns.map { $0[lines[index]] ?? .empty }
        }
    }

    /// One line a day, for a measure with too many points to read.
    func dailyTable(of measure: Measure) -> Table {
        var lines: [[Cell]] = []
        var index = 0
        while index < measure.points.count {
            let day = ByteWriter.floor(clock.seconds(measure.points[index].start), 86400)
            let end = measure.points[index...].firstIndex { ByteWriter.floor(clock.seconds($0.start), 86400) != day } ?? measure.points.count
            for (text, count, all, range) in totals(measure.points[index..<end], of: measure) {
                lines.append([.day(day * 86400), text.map { .text(label($0, of: measure)) } ?? .empty, .number(Double(count)),
                              Self.number(measure.isSum ? all.sum : all.average), Self.number(range.minimum), Self.number(range.maximum)])
            }
            index = end
        }
        let unit = measure.unit.isEmpty ? "" : " (\(measure.unit))"
        let headers = [translate("Date"), translate(measure.isEvent ? "Type" : "Source"), translate("Count"),
                       translate(measure.isSum ? "Total" : "Average") + unit, translate("Lowest"), translate("Highest")]
        return Table(name: measure.title, headers: headers, count: lines.count) { lines[$0] }
    }
}
