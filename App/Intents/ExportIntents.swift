import AppIntents
import HealthKit
import SillageKit
import UniformTypeIdentifiers

enum IntentProblem: Error, CustomLocalizedStringResourceConvertible {
    case notAllowed, noWorkout, noPreset, folder
    case other(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notAllowed: "Open Sillage first and allow Apple Health."
        case .noWorkout: "Apple Health has no workout."
        case .noPreset: "This preset is gone. Choose another one."
        case .folder: "The folder cannot be opened. Choose it again in Sillage."
        case .other(let message): "\(message)"
        }
    }
}

struct ExportHealthIntent: AppIntent, ProgressReportingIntent {
    static let title: LocalizedStringResource = "Export health data"
    static let description = IntentDescription("Makes files from Apple Health: a report, tables or workouts.")
    // Apple Health is closed while the iPhone is locked.
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresLocalDeviceAuthentication

    @Parameter(title: "Preset", description: "With a preset, the other choices do not count.")
    var preset: PresetEntity?
    @Parameter(title: "Format", default: .pdf)
    var format: FormatChoice
    @Parameter(title: "Period", default: .month)
    var period: PeriodChoice
    @Parameter(title: "From", kind: .date)
    var from: Date?
    @Parameter(title: "To", kind: .date)
    var to: Date?
    @Parameter(title: "Step", default: .day)
    var step: GrainChoice
    @Parameter(title: "Measures", description: "Empty: the usual measures.")
    var measures: [MeasureEntity]?
    @Parameter(title: "Workouts", default: true)
    var workouts: Bool

    static var parameterSummary: some ParameterSummary {
        When(\.$preset, .hasAnyValue) {
            Summary("Export the preset \(\.$preset)")
        } otherwise: {
            When(\.$period, .equalTo, .custom) {
                Summary("Export \(\.$period) as \(\.$format)") { \.$from; \.$to; \.$step; \.$measures; \.$workouts; \.$preset }
            } otherwise: {
                Summary("Export \(\.$period) as \(\.$format)") { \.$step; \.$measures; \.$workouts; \.$preset }
            }
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        var form = ExportForm()
        if let preset {
            guard let saved = ExportPreset.load().first(where: { $0.id == preset.id }) else { throw IntentProblem.noPreset }
            form = saved.form
        } else {
            form.format = format.format
            form.period = period.period
            form.grain = step.grain
            form.includesWorkouts = workouts
            if let measures, !measures.isEmpty { form.measures = Set(measures.map(\.id)) }
            if period == .custom {
                // A date that is missing makes one day of the other.
                guard let day = from ?? to else { throw $from.needsValueError() }
                (form.from, form.to) = (from ?? day, to ?? day)
            }
        }
        return .result(value: try await IntentExport.files(form.request(), progress))
    }
}

struct ExportLastWorkoutIntent: AppIntent, ProgressReportingIntent {
    static let title: LocalizedStringResource = "Export the last workout"
    static let description = IntentDescription("Makes a file of your newest workout.")
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresLocalDeviceAuthentication

    @Parameter(title: "Format", default: .fit)
    var format: FormatChoice

    static var parameterSummary: some ParameterSummary { Summary("Export the last workout as \(\.$format)") }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let reader = try await IntentExport.reader()
        do {
            // Most people trained this month; the list of every workout is slower.
            var last = try await reader.summaries(from: .now.addingTimeInterval(-31 * 86400), heartFrom: .distantFuture).first
            if last == nil { last = try await reader.summaries(heartFrom: .distantFuture).first }
            guard let last else { throw IntentProblem.noWorkout }
            let request = ExportRequest(format: format.format, from: .distantPast, to: .now, workouts: [last.id])
            guard let file = try await IntentExport.files(request, progress).first else { throw IntentProblem.noWorkout }
            return .result(value: file)
        } catch { throw IntentExport.readable(error) }
    }
}

struct SyncIntent: AppIntent {
    static let title: LocalizedStringResource = "Sync now"
    static let description = IntentDescription("Writes the new workouts and the last days in your folder.")

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let exporter = Exporter.shared
        guard exporter.asked else { throw IntentProblem.notAllowed }
        // Without the history: iOS gives an action about half a minute.
        await exporter.sync(history: false)
        switch exporter.problem {
        case nil: return .result(dialog: "Your files are up to date.")
        case .folder: throw IntentProblem.folder
        case .locked: throw IntentProblem.other(ExportProblem.message(ExportProblem.locked))
        case .other(let message): throw IntentProblem.other(message)
        }
    }
}

private enum IntentExport {
    static func reader() async throws -> HealthReader {
        try await MainActor.run {
            guard Exporter.shared.asked else { throw IntentProblem.notAllowed }
            return HealthReader(store: Exporter.shared.store)
        }
    }

    static func files(_ request: ExportRequest, _ progress: Progress) async throws -> [IntentFile] {
        let reader = try await reader()
        progress.totalUnitCount = 100
        do {
            return try await ExportService.run(request, reader: reader) { progress.completedUnitCount = Int64($0 * 100) }.map {
                IntentFile(fileURL: $0, filename: $0.lastPathComponent, type: UTType(filenameExtension: $0.pathExtension))
            }
        } catch { throw readable(error) }
    }

    /// Shortcuts shows only errors that bring their own text.
    static func readable(_ error: Error) -> Error {
        error is IntentProblem || error is CancellationError ? error : IntentProblem.other(ExportProblem.message(error))
    }
}

/// The French phrases are in AppShortcuts.xcstrings: iOS looks for phrases there and nowhere else.
struct SillageShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SyncIntent(), phrases: [
            "Sync \(.applicationName)", "Sync my health data with \(.applicationName)",
        ], shortTitle: "Sync now", systemImageName: "arrow.triangle.2.circlepath")
        AppShortcut(intent: ExportHealthIntent(), phrases: [
            "Export my health data with \(.applicationName)", "Make a health report with \(.applicationName)",
        ], shortTitle: "Export health data", systemImageName: "square.and.arrow.up")
        AppShortcut(intent: ExportLastWorkoutIntent(), phrases: [
            "Export my last workout with \(.applicationName)", "Export the last workout with \(.applicationName)",
        ], shortTitle: "Export the last workout", systemImageName: "figure.run")
    }
}
