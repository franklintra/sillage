// Writes made-up data in every format, for Tools/check-files.py and Tools/check-reports.py: workouts as
// FIT files, one day of measures, and the exports in "reports".
// Usage: sillage-samples FOLDER
//        sillage-samples --year FOLDER     a year of heart rate by minute, with the time that each format takes
import Foundation
import SillageKit

var arguments = Array(CommandLine.arguments.dropFirst())
let isYear = arguments.first == "--year"
if isYear { arguments.removeFirst() }
let folder = URL(fileURLWithPath: arguments.first ?? "samples")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

if isYear {
    let report = Samples.year
    for format in [ExportFormat.xlsx, .csv, .json, .markdown] {
        let start = Date()
        let files = try ReportWriter.files(report, format: format)
        let time = Date().timeIntervalSince(start)
        for file in files {
            try file.data.write(to: folder.appendingPathComponent(file.name))
            print("\(file.name): \(file.data.count / 1000) kB in \((time * 100).rounded() / 100) s")
        }
    }
} else {
    for workout in Samples.all {
        try WorkoutFile(workout).data().write(to: folder.appendingPathComponent(workout.fileName))
    }
    try Samples.day.encoded().write(to: folder.appendingPathComponent("2026-06-01.json"))

    // A few French words, so that the check sees where a text is translated.
    let french = ["measure.step_count": "Nombre de pas", "Running": "Course à pied", "Workouts": "Séances", "Lowest": "Minimum"]
    for report in Samples.reports {
        let reports = folder.appendingPathComponent("reports/\(report.grain.rawValue)")
        try FileManager.default.createDirectory(at: reports, withIntermediateDirectories: true)
        for format in ExportFormat.allCases {
            for file in try ReportWriter.files(report, format: format, translate: { french[$0] ?? $0 }) {
                try file.data.write(to: reports.appendingPathComponent(file.name))
            }
        }
    }
}
