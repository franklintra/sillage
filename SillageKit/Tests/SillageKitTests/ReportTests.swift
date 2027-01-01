import Foundation
import Testing
@testable import SillageKit

private let zurich = TimeZone(identifier: "Europe/Zurich")!
private let midnight = Date(timeIntervalSince1970: 1_780_264_800)      // 1 June 2026, 00:00 in Zurich

private func series(_ name: String, _ points: [MetricPoint], isSum: Bool = false) -> MetricSeries {
    MetricSeries(name: name, unit: "count/min", isSum: isSum, points: points)
}

private func point(_ seconds: Double, _ value: Double, _ text: String? = nil, from source: String? = nil) -> MetricPoint {
    MetricPoint(start: midnight + seconds, end: midnight + seconds, value: value, text: text, source: source)
}

private func report(_ grain: Grain, _ series: [MetricSeries] = [], workouts: [Workout] = []) -> Report {
    Report(title: "Test", from: midnight, to: midnight + 86400, timeZone: zurich, grain: grain, series: series, workouts: workouts)
}

private func text(_ files: [ExportFile], _ name: String) throws -> String {
    let file = try #require(files.first { $0.name == name })
    return String(decoding: file.data, as: UTF8.self)
}

@Test func numbersHaveNoExponentAndNoUselessZero() {
    func write(_ value: Double, _ places: Int = 6) -> String {
        var bytes = ByteWriter()
        bytes.number(value, places: places)
        return String(decoding: bytes.bytes, as: UTF8.self)
    }
    let values: [(Double, String)] = [(62, "62"), (0, "0"), (-0.0, "0"), (-1.5, "-1.5"), (0.000012, "0.000012"), (1e-7, "0"), (0.1 + 0.2, "0.3"),
                                      (1e12, "1000000000000.0"), (.nan, ""), (.infinity, "")]
    for (value, text) in values { #expect(write(value) == text) }
    #expect(write(47.0000269, 7) == "47.0000269")
}

@Test func timesAreThoseOfTheCalendar() {
    for zone in ["Europe/Zurich", "America/St_Johns", "Asia/Kathmandu"].compactMap(TimeZone.init(identifier:)) {
        let clock = LocalClock(zone)
        // Steps of 5 hours and some over 60 years: leap days, changes of the clock, dates before 1970.
        for step in stride(from: -157_766_400.0, to: 1_893_456_000, by: 18_061 * 97) {
            let date = Date(timeIntervalSince1970: step)
            var bytes = ByteWriter()
            bytes.stamp(date, clock)
            #expect(String(decoding: bytes.bytes, as: UTF8.self) == Stamp.full(date, zone))
        }
    }
    var bytes = ByteWriter()
    bytes.utc(Date(timeIntervalSince1970: 1_780_293_600.25))
    bytes.duration(3725.4)
    #expect(String(decoding: bytes.bytes, as: UTF8.self) == "2026-06-01T06:00:00.250Z1:02:05")
}

@Test func theCheckOfAZIP() {
    var check = CRC32()
    check.add(Array("1234".utf8))
    check.add(Array("56789".utf8))
    #expect(check.value == 0xCBF4_3926)
}

@Test func deflateShrinksWhatRepeats() {
    var deflate = Deflate(), output: [UInt8] = []
    deflate.add([UInt8](repeating: 65, count: 100_000), to: &output)
    deflate.finish(&output)
    #expect(output.count < 1000)
}

@Test func aFormulaIsOnlyText() {
    #expect(CSVWriter.field("=1+1") == "'=1+1")
    #expect(CSVWriter.field("@SUM(A1,\"x\")") == "\"'@SUM(A1,\"\"x\"\")\"")
    #expect(CSVWriter.field("-Watch") == "'-Watch" && CSVWriter.field("My-Watch") == "My-Watch")
    #expect(CSVWriter.field("two\r\nlines") == "\"two\r\nlines\"")
}

@Test func aTextOfACSVIsGuardedButNotANumber() throws {
    let files = try ReportWriter.files(report(.raw, [series("body_temperature", [point(0, -3.5, from: "=cmd")])]), format: .csv)
    #expect(try text(files, "body_temperature.csv") == "\u{FEFF}Date,body temperature (/min),Source\r\n2026-06-01 00:00:00,-3.5,'=cmd\r\n")
}

@Test func namesOfSheets() {
    var names = UniqueNames()
    #expect(names.sheet("Heart/Rate: [a]") == "Heart Rate   a")
    #expect(names.sheet("'quoted'") == "quoted" && names.sheet("QUOTED") == "QUOTED 2")
    #expect(names.sheet("") == "Sheet" && names.sheet("History") == "History 1")
    let long = String(repeating: "é", count: 40)
    #expect(names.sheet(long).count == 31)
    #expect(names.sheet(long) == String(long.prefix(29)) + " 2")
    #expect(names.sheet(String(repeating: "🏃", count: 20)).utf16.count == 30)
}

@Test func namesOfFiles() throws {
    var twin = Samples.run
    twin.id = UUID()
    for format in [ExportFormat.gpx, .tcx, .fit] {
        let names = try ReportWriter.files(report(.day, workouts: [Samples.run, twin]), format: format).map(\.name)
        #expect(names == ["2026-06-01-080000-Running-Apple\u{A0}Watch.\(format)", "2026-06-01-080000-Running-Apple\u{A0}Watch-2.\(format)"])
    }
    var odd = report(.day)
    odd.title = "../a/b: c"
    #expect(try ReportWriter.files(odd, format: .markdown).map(\.name) == ["a b  c 2026-06-01 2026-06-01.md"])
    #expect(UniqueNames.safe("...", or: "x") == "x")
    let families = UniqueNames.safe(String(repeating: "👨‍👩‍👧‍👦", count: 60), or: "x")
    #expect(families.utf8.count <= 180)
}

@Test func columnsOfSheets() {
    #expect([0, 25, 26, 701, 702].map(XLSXWriter.column) == ["A", "Z", "AA", "ZZ", "AAA"])
}

@Test func aLongTableGoesOnInAnotherSheet() {
    let table = Table(name: "Steps", top: [[]], headers: ["Date"], count: 7) { [.number(Double($0))] }
    let sheets = XLSXWriter.sheets([table, table], 5)
    #expect(sheets.map(\.name) == ["Steps", "Steps 2", "Steps 3", "Steps 4", "Steps 5", "Steps 6"])
    #expect(sheets.prefix(3).map(\.rows) == [0..<3, 3..<6, 6..<7])
    #expect(sheets[2].filter == "$A$2:$A$3")
}

@Test func aFormatWithNothingToHoldGivesNoFile() throws {
    let empty = report(.day, [series("heart_rate", [])])
    for format in [ExportFormat.pdf, .csv, .gpx, .tcx, .fit] { #expect(try ReportWriter.files(empty, format: format).isEmpty) }
    for format in [ExportFormat.xlsx, .json, .markdown] { #expect(try ReportWriter.files(empty, format: format).count == 1) }
    #expect(try ReportWriter.files(report(.day, workouts: [Samples.ride]), format: .gpx).isEmpty)
}

@Test func oneLineADayForAllTheMeasures() throws {
    let steps = series("step_count", [point(86400, 5), point(0, 3)], isSum: true)
    let pain = series("headache", [point(0, 1, "2"), point(0, 2, "3"), point(0, 4, "3")], isSum: true)
    let files = try ReportWriter.files(report(.day, [steps, pain]), format: .csv) { $0 == "measure.step_count" ? "Pas" : $0 }
    // Two values of one kind on one day: a second line, and no value is lost.
    #expect(try text(files, "measures.csv") == "\u{FEFF}Date,Pas (/min),headache: 2 (/min),headache: 3 (/min)\r\n2026-06-01,3,1,2\r\n2026-06-01,,,4\r\n2026-06-02,5,,\r\n")
}

@Test func devicesThatCountTheSameStepsAreApart() {
    let steps = series("step_count", [point(0, 100, from: "iPhone"), point(0, 110, from: "Watch"), point(60, 10, from: "Watch")], isSum: true)
    let summary = ReportTables(report(.raw, [steps]), { $0 }).summary()
    let totals = (0..<summary.count).map { summary.row($0) }.map { row -> String in
        guard case .text(let name) = row[0], case .number(let total) = row[3] else { return "" }
        return "\(name) \(total)"
    }
    #expect(totals == ["step count: Watch 120.0", "step count: iPhone 100.0"])
}

@Test func anElectrocardiogramIsNotAddedUp() {
    // An event, but a reading: two heart rates have an average and no total.
    let hearts = series("headache", [point(0, 60, "sinus_rhythm"), point(60, 70, "not_set")])
    let tables = ReportTables(report(.raw, [hearts]), { $0 }), summary = tables.summary()
    #expect(summary.count == 1)
    guard case .empty = summary.row(0)[3], case .number(65) = summary.row(0)[4] else { Issue.record("total or average"); return }
    guard case .text("sinus rhythm") = tables.table(of: tables.measures[0]).row(0)[2] else { Issue.record("kind"); return }
}

@Test func anElectrocardiogramWithoutAHeartRateStays() throws {
    let hearts = report(.raw, [series("electrocardiogram", [point(0, 60, "sinus_rhythm"), point(60, .nan, "inconclusive_other")])])
    let lines = try text(try ReportWriter.files(hearts, format: .csv), "electrocardiogram.csv").split(separator: "\r\n")
    #expect(lines.count == 3 && lines[2] == "2026-06-01 00:01:00,,inconclusive other")
    let day = try JSONDecoder().decode(DayFile.self, from: ReportWriter.files(hearts, format: .json)[0].data)
    #expect(day.data.metrics[0].data.map(\.qty) == [60, nil])
    guard case .number(2) = ReportTables(hearts, { $0 }).summary().row(0)[2] else { Issue.record("count"); return }
}

@Test func theJSONReadsAsADailyFile() throws {
    for report in Samples.reports {
        let data = try ReportWriter.files(report, format: .json)[0].data
        let day = try JSONDecoder().decode(DayFile.self, from: data)
        #expect(day.data.metrics.map(\.name) == report.series.map(\.name).sorted())
        let lines = day.data.metrics.reduce(0) { $0 + $1.data.count }, points = report.series.reduce(0) { $0 + $1.points.count }
        #expect(lines == points)
    }
}

@Test func theLapsOfATCXCoverTheWorkout() {
    for workout in Samples.all {
        let laps = WorkoutTrack(workout).laps()
        #expect(laps.first?.span.start == workout.start && laps.last?.span.end == workout.end)
        #expect(zip(laps, laps.dropFirst()).allSatisfy { $0.span.end == $1.span.start })
    }
    #expect(WorkoutTrack(Samples.swim).laps().map(\.isRest) == [true, false, true, false, true])
    #expect(WorkoutTrack(Samples.run).laps().map(\.trigger) == ["Distance", "Distance", "Distance", "Distance", "Distance", "Manual"])
}

@Test func theSameReportGivesTheSameBytes() throws {
    for report in Samples.reports {
        for format in ExportFormat.allCases {
            #expect(try ReportWriter.files(report, format: format) == ReportWriter.files(report, format: format))
        }
    }
}

private final class Words: @unchecked Sendable {
    private let lock = NSLock()
    private var found: Set<String> = []
    var all: Set<String> { lock.withLock { found } }
    func see(_ word: String) -> String { lock.withLock { _ = found.insert(word) }; return word }
}

@Test func everyWordOfAReportHasAFrenchText() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let folder = root.appendingPathComponent("Strings")
    var french: Set<String> = []
    for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "json" {
        french.formUnion(try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file)).keys)
    }
    let words = Words()
    for kind in EventKind.all where kind != .sleep {
        let points = (0..<10).compactMap { kind.text($0) }.map { point(0, 1, $0) }
        if !points.isEmpty { _ = try ReportWriter.files(report(.raw, [series(kind.name, points)]), format: .csv) { words.see($0) } }
    }
    for value in 1...38 { _ = words.see("event." + MindWord.label(value)) }
    for value in 1...18 { _ = words.see("event." + MindWord.association(value)) }
    let sleep = series("sleep_analysis", ["in_bed", "asleep", "awake", "core", "deep", "rem"].map { point(0, 1, $0) }, isSum: true)
    for var report in Samples.reports + [report(.raw, [sleep])] {
        report.title = "Summary"
        for format in ExportFormat.allCases { _ = try ReportWriter.files(report, format: format) { words.see($0) } }
    }
    for activity in 0...100 {
        for indoor in [true, false] { _ = words.see(Sport(activity: activity, indoor: indoor).label) }
    }
    _ = words.see(Sport(activity: 46, openWater: true).label)
    #expect(words.all.count > 60)
    let missing = words.all.filter { !$0.hasPrefix("measure.") && !french.contains($0) }
    #expect(missing.isEmpty)
}
