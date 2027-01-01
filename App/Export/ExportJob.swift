import Foundation
import HealthKit
import SillageKit

/// One run of `ExportService`, with its choices settled. It holds one part of the period in memory at a time.
final class ExportJob {
    private let request: ExportRequest
    private let measures: [String]
    private let summaries: [WorkoutSummary]
    private let reader: HealthReader
    private let folder: URL
    private let progress: @Sendable (Double) -> Void
    private let calendar = Calendar.current
    private var files: [URL] = []
    private var done = 0.0, total = 1.0

    init(request: ExportRequest, measures: [String], summaries: [WorkoutSummary], reader: HealthReader, folder: URL,
         progress: @escaping @Sendable (Double) -> Void) {
        (self.request, self.measures, self.summaries) = (request, measures, summaries)
        (self.reader, self.folder, self.progress) = (reader, folder, progress)
    }

    func run() async throws -> [URL] {
        switch request.format {
        case .pdf: try await pdf()
        case .gpx, .tcx, .fit: try await eachWorkout()
        default: try await tables()
        }
        return files
    }

    // MARK: - Formats

    private func eachWorkout() async throws {
        total = Double(summaries.count)
        for summary in summaries {
            try Task.checkCancellation()
            if let workout = try await reader.workout(id: summary.id) {
                try write(report(summary.start, summary.end, [], [workout]))
            }
            advance()
        }
    }

    private func tables() async throws {
        let parts = self.parts()
        total = Double(parts.count * measures.count + summaries.count * 2)
        for part in parts {
            let series = try await series(part.start, part.end)
            var workouts: [Workout] = []
            // A workout that began before the period but ended in it belongs to the first part.
            for summary in summaries where part == parts.last || summary.start < part.end {
                guard part == parts.first || summary.start >= part.start else { continue }
                try Task.checkCancellation()
                if let workout = try await reader.workout(id: summary.id) { workouts.append(request.format == .json ? workout : Self.totals(workout)) }
                advance(2)
            }
            guard !series.isEmpty || !workouts.isEmpty else { continue }
            try write(report(part.start, part.end, series, workouts), isPart: parts.count > 1)
        }
    }

    /// A table has one line for each workout, so the samples behind its columns are enough. Years of routes do not fit in memory.
    private static func totals(_ workout: Workout) -> Workout {
        var w = workout
        func sum(_ readings: [Reading]) -> [Reading] {
            readings.isEmpty ? [] : [Reading(w.start, w.end, readings.reduce(0) { $0 + ($1.value.isFinite ? max(0, $1.value) : 0) })]
        }
        // Without a distance or a climb of its own, they come from the route.
        if w.elevationAscended != nil, w.distance != nil || !w.distances.isEmpty { w.route = [] }
        (w.steps, w.strokes, w.distances) = (sum(w.steps), sum(w.strokes), sum(w.distances))
        (w.speed, w.strideLength, w.contactTime, w.oscillation) = ([], [], [], [])
        return w
    }

    private func pdf() async throws {
        let detailed = summaries.count <= 20 ? summaries : []
        total = Double(measures.count + detailed.count + 1)
        let series = try await series(request.from, request.to)
        guard !series.isEmpty || !summaries.isEmpty else { return }
        let zones = detailed.isEmpty ? nil : HeartLimits.current(reader.store)
        var pages: [WorkoutPage] = []
        for summary in detailed {
            try Task.checkCancellation()
            // Only what the page shows stays in memory.
            if let workout = try await reader.workout(id: summary.id) { pages.append(WorkoutPage(workout, summary, zones)) }
            advance()
        }
        let single = request.workouts?.count == 1 && series.isEmpty ? pages.first : nil
        let report = report(request.from, request.to, series, [])
        let data = try PDFReport(report: report, workouts: summaries, pages: pages, calendar: calendar).data()
        let name = single?.fileName ?? "\(report.title) \(Stamp.day(report.from, report.timeZone)) \(Stamp.day(report.to, report.timeZone))"
        try save([ExportFile(name: name + ".pdf", data: data)])
    }

    // MARK: - Parts

    /// A year of minutes is half a million lines for each measure. Fine steps are cut by month or by year, each
    /// with its own file, so that neither the app nor the spreadsheet runs out of room.
    private func parts() -> [DateInterval] {
        let whole = DateInterval(start: request.from, end: max(request.from, request.to)), days = whole.duration / 86400
        let size: Calendar.Component? = switch request.grain {
        case .raw, .minute: days > 62 ? .month : nil
        case .hour: days > 2 * 366 ? .year : nil
        // JSON holds every second of the routes.
        default: request.format == .json && summaries.count > 300 ? .year : nil
        }
        guard let size, !measures.isEmpty || request.format == .json else { return [whole] }
        var parts: [DateInterval] = [], start = whole.start
        while start < whole.end, let end = calendar.dateInterval(of: size, for: start)?.end, end > start {
            parts.append(DateInterval(start: start, end: min(end, whole.end)))
            start = end
        }
        return parts
    }

    /// A few measures at a time, so that the progress moves and a cancelled run stops soon.
    private func series(_ start: Date, _ end: Date) async throws -> [MetricSeries] {
        var result: [MetricSeries] = []
        for index in stride(from: 0, to: measures.count, by: 4) {
            try Task.checkCancellation()
            let some = Array(measures[index..<min(index + 4, measures.count)])
            result += try await reader.series(some, from: start, to: end, grain: request.grain, zone: calendar.timeZone)
            advance(Double(some.count))
        }
        return result.filter { !$0.points.isEmpty }
    }

    private func report(_ from: Date, _ to: Date, _ series: [MetricSeries], _ workouts: [Workout]) -> Report {
        Report(title: String(localized: "Health report"), from: from, to: to, timeZone: calendar.timeZone, grain: request.grain,
               series: series, workouts: workouts)
    }

    private func advance(_ steps: Double = 1) {
        done += steps
        progress(min(0.97, done / max(total, 1)))
    }

    // MARK: - Files

    private func write(_ report: Report, isPart: Bool = false) throws {
        var made = try ReportWriter.files(report, format: request.format, translate: MeasureNames.translate)
        if isPart, request.format == .csv {
            // Each measure has its file, and its name does not say the period.
            let day = Stamp.day(report.from, report.timeZone)
            made = made.map { ExportFile(name: "\($0.name.hasSuffix(".csv") ? String($0.name.dropLast(4)) : $0.name) \(day).csv", data: $0.data) }
        }
        if request.workouts?.count == 1, report.series.isEmpty, made.count == 1, let workout = report.workouts.first, workout.fileName.hasSuffix(".fit") {
            made[0].name = workout.fileName.dropLast(3) + request.format.fileExtension
        }
        try save(made)
    }

    private func save(_ made: [ExportFile]) throws {
        for file in made {
            try Task.checkCancellation()
            let name = file.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            var url = folder.appending(path: name), number = 2
            while FileManager.default.fileExists(atPath: url.path) {
                let plain = URL(filePath: name)
                url = folder.appending(path: "\(plain.deletingPathExtension().lastPathComponent) (\(number)).\(plain.pathExtension)")
                number += 1
            }
            try file.data.write(to: url)
            files.append(url)
        }
    }
}

/// The zones of the workout screens: what the person set there, else the age, else 190 and 60.
enum HeartLimits {
    static func current(_ store: HKHealthStore) -> (zones: HeartZones, maximum: Double, resting: Double) {
        var maximum = 190.0
        // It throws without the permission.
        if let birth = try? store.dateOfBirthComponents(), let date = Calendar(identifier: .gregorian).date(from: birth),
           let age = Calendar(identifier: .gregorian).dateComponents([.year], from: date, to: .now).year, (5...110).contains(age) {
            maximum = (208 - 0.7 * Double(age)).rounded()
        }
        maximum = UserDefaults.standard.object(forKey: "heart.maximum") as? Double ?? maximum
        let resting = UserDefaults.standard.object(forKey: "heart.resting") as? Double ?? 60
        return (HeartZones(maximum: maximum, resting: resting), maximum, resting)
    }
}
