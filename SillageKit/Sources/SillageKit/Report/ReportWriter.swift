import Foundation

public enum ReportWriter {
    /// The files of a report. Every format except `pdf`, which the app draws: `pdf` gives [].
    public static func files(_ report: Report, format: ExportFormat, translate: Translate = { $0 }) throws -> [ExportFile] { [] }
}
