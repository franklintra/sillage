import Foundation

public enum ReportWriter {
    /// The files of a report. Every format except `pdf`, which the app draws: `pdf` gives [].
    /// A format that has nothing to hold (CSV without data, GPX without a route) gives [] too.
    public static func files(_ report: Report, format: ExportFormat, translate: Translate = { $0 }) throws -> [ExportFile] {
        try withoutActuallyEscaping(translate) { try write(report, format, $0) }
    }

    private static func write(_ report: Report, _ format: ExportFormat, _ translate: @escaping Translate) throws -> [ExportFile] {
        switch format {
        case .pdf: return []
        case .gpx: return tracks(report, format) { GPXWriter.data($0, translate) }
        case .tcx: return tracks(report, format) { TCXWriter.data($0, translate) }
        case .fit: return tracks(report, format) { WorkoutFile($0).data() }
        case .xlsx, .csv, .json, .markdown: break
        }
        let tables = ReportTables(report, translate)
        switch format {
        case .xlsx:
            let workouts = tables.workouts.isEmpty ? [] : [tables.workoutTable()]
            return [ExportFile(name: name(tables, format), data: try XLSXWriter.data([tables.summary()] + workouts + measures(tables).map(\.table)))]
        case .csv:
            var names = UniqueNames()
            var files = measures(tables).map { ExportFile(name: names.file($0.name, "csv"), data: CSVWriter.data($0.table)) }
            if !tables.workouts.isEmpty { files.append(ExportFile(name: names.file("workouts", "csv"), data: CSVWriter.data(tables.workoutTable()))) }
            return files
        case .json: return [ExportFile(name: name(tables, format), data: JSONWriter.data(tables))]
        default: return [ExportFile(name: name(tables, format), data: MarkdownWriter.data(tables))]
        }
    }

    private static func measures(_ tables: ReportTables) -> [(name: String, table: Table)] {
        if tables.measures.isEmpty { return [] }
        return tables.isWide ? [("measures", tables.wideTable())] : tables.measures.map { ($0.name, tables.table(of: $0)) }
    }

    /// `Title 2026-06-01 2026-06-30.xlsx`
    private static func name(_ tables: ReportTables, _ format: ExportFormat) -> String {
        var days = ByteWriter()
        days.day(tables.firstDay)
        days.raw(" ")
        days.day(tables.lastDay)
        return "\(UniqueNames.safe(tables.title, or: "Sillage")) \(String(decoding: days.bytes, as: UTF8.self)).\(format.fileExtension)"
    }

    private static func tracks(_ report: Report, _ format: ExportFormat, _ write: (Workout) -> Data?) -> [ExportFile] {
        var names = UniqueNames()
        return report.workouts.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }.compactMap { workout in
            write(workout).map { ExportFile(name: names.file(String(workout.fileName.dropLast(4)), format.fileExtension), data: $0) }
        }
    }
}

/// Names that no two files of a folder, or sheets of a workbook, share. Capitals do not count.
struct UniqueNames {
    private var used: Set<String> = []

    private mutating func first(_ make: (_ number: Int) -> String) -> String {
        var number = 1
        while !used.insert(make(number).lowercased()).inserted { number += 1 }
        return make(number)
    }

    mutating func file(_ name: String, _ ending: String) -> String {
        let stem = Self.safe(name, or: "file")
        return first { $0 == 1 ? "\(stem).\(ending)" : "\(stem)-\($0).\(ending)" }
    }

    /// Excel refuses a whole workbook for a name of 32 characters, for one of `[]:*?/\`, for an
    /// apostrophe at an end, and for the name "History".
    mutating func sheet(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "[]:*?/\\").union(.controlCharacters).union(.newlines)
        let ends = CharacterSet(charactersIn: "'").union(.whitespaces)
        func cut(_ text: String, _ length: Int) -> String {
            var text = text
            while text.utf16.count > length { text.removeLast() }
            return text.trimmingCharacters(in: ends)
        }
        let clean = cut(name.components(separatedBy: bad).joined(separator: " "), 31)
        let base = clean.isEmpty ? "Sheet" : clean.lowercased() == "history" ? "History 1" : clean
        return first { $0 == 1 ? base : "\(cut(base, 30 - "\($0)".count)) \($0)" }
    }

    /// Without what iOS, macOS or Windows refuses in a name of file.
    static func safe(_ name: String, or other: String) -> String {
        var clean = Workout.safe(name)
        // The limit of a name is 255 bytes, and an emoji can take 25 of them.
        while clean.utf8.count > 180 { clean.removeLast() }
        clean = clean.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespaces))
        return clean.isEmpty ? other : clean
    }
}
