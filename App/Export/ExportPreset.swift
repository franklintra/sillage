import Foundation
import Observation
import SillageKit

enum ExportPeriod: String, CaseIterable, Codable, Sendable, Identifiable {
    case today, week, month, quarter, thisYear, lastYear, all, custom
    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .today: "Today"
        case .week: "Last 7 days"
        case .month: "Last 30 days"
        case .quarter: "Last 90 days"
        case .thisYear: "This year"
        case .lastYear: "Last year"
        case .all: "Everything"
        case .custom: "Own dates"
        }
    }

    /// Whole days, up to now. nil for `custom`.
    func dates(now: Date = .now, calendar: Calendar = .current) -> (from: Date, to: Date)? {
        let today = calendar.startOfDay(for: now)
        func back(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today) ?? today }
        switch self {
        case .today: return (today, now)
        case .week: return (back(6), now)
        case .month: return (back(29), now)
        case .quarter: return (back(89), now)
        case .thisYear: return (calendar.dateInterval(of: .year, for: now)?.start ?? today, now)
        case .lastYear:
            guard let first = calendar.dateInterval(of: .year, for: now)?.start,
                  let before = calendar.dateInterval(of: .year, for: first.addingTimeInterval(-1)) else { return (today, now) }
            return (before.start, before.end)
        case .all: return (.distantPast, now)
        case .custom: return nil
        }
    }
}

extension ExportFormat {
    var title: String {
        switch self {
        case .pdf: "PDF"
        case .xlsx: "Excel"
        case .csv: "CSV"
        case .json: "JSON"
        case .markdown: "Markdown"
        case .gpx: "GPX"
        case .tcx: "TCX"
        case .fit: "FIT"
        }
    }

    var purpose: LocalizedStringResource {
        switch self {
        case .pdf: "A report with charts, to read, print or give to a doctor"
        case .xlsx: "A workbook with one sheet for each subject, to sort and calculate"
        case .csv: "Plain tables with commas, for programs. For a spreadsheet, choose Excel."
        case .json: "Every detail, for programs"
        case .markdown: "Short tables in plain text, for notes or an AI assistant"
        case .gpx: "The route of each workout, for maps"
        case .tcx: "Each workout with laps and heart rate, for older training sites"
        case .fit: "Each workout with everything, for Garmin, Strava and the like"
        }
    }

    var symbol: String {
        switch self {
        case .pdf: "doc.richtext"
        case .xlsx, .csv: "tablecells"
        case .json: "curlybraces"
        case .markdown: "text.alignleft"
        case .gpx: "map"
        case .tcx: "stopwatch"
        case .fit: "figure.run"
        }
    }

    /// The steps that make sense. None for a file of one workout.
    var grains: [Grain] {
        switch self {
        case .pdf, .markdown: [.hour, .day, .week, .month, .year]
        case .xlsx, .csv, .json: Grain.allCases
        case .gpx, .tcx, .fit: []
        }
    }
}

extension Grain {
    var title: LocalizedStringResource {
        switch self {
        case .raw: "Every reading"
        case .minute: "By minute"
        case .hour: "By hour"
        case .day: "By day"
        case .week: "By week"
        case .month: "By month"
        case .year: "By year"
        }
    }
}

/// The choices of the form. The period stays relative, so a preset follows the calendar.
struct ExportForm: Codable, Hashable, Sendable {
    var format = ExportFormat.pdf
    var period = ExportPeriod.month
    /// The own dates, both included.
    var from = Calendar.current.date(byAdding: .day, value: -29, to: .now) ?? .now
    var to = Date.now
    var grain = Grain.day
    var measures = Set(MeasureNames.usual)
    var includesWorkouts = true

    var isEmpty: Bool { !format.isPerWorkout && measures.isEmpty && !includesWorkouts }

    func request(now: Date = .now, calendar: Calendar = .current) -> ExportRequest {
        var request: ExportRequest
        if let dates = period.dates(now: now, calendar: calendar) {
            request = ExportRequest(from: dates.from, to: dates.to)
        } else {
            let first = calendar.startOfDay(for: min(from, to)), last = calendar.startOfDay(for: max(from, to))
            request = ExportRequest(from: first, to: calendar.date(byAdding: .day, value: 1, to: last) ?? last)
        }
        request.format = format
        request.grain = format.grains.contains(grain) ? grain : .day
        request.measures = format.isPerWorkout ? [] : MeasureNames.sorted(measures)
        request.includesWorkouts = includesWorkouts || format.isPerWorkout
        return request
    }
}

struct ExportPreset: Codable, Hashable, Identifiable, Sendable {
    var id: String
    /// Empty for a preset of the app that was not renamed: its name follows the language.
    var name = ""
    var form: ExportForm

    var title: String { name.isEmpty ? Self.ownTitle(id) : name }

    private static func ownTitle(_ id: String) -> String {
        switch id {
        case "doctor": String(localized: "Month for my doctor")
        case "excel": String(localized: "Everything in Excel")
        default: String(localized: "Workouts of the year")
        }
    }

    static let builtIn: [ExportPreset] = [
        ExportPreset(id: "doctor", form: ExportForm()),
        ExportPreset(id: "excel", form: ExportForm(format: .xlsx, period: .all, measures: Set(HealthReader.names))),
        ExportPreset(id: "year", form: ExportForm(format: .fit, period: .thisYear)),
    ]

    private static let key = "export.presets"

    static func load() -> [ExportPreset] {
        guard let data = UserDefaults.standard.data(forKey: key), let saved = try? JSONDecoder().decode([ExportPreset].self, from: data) else { return builtIn }
        return saved
    }

    static func save(_ presets: [ExportPreset]) {
        if let data = try? JSONEncoder().encode(presets) { UserDefaults.standard.set(data, forKey: key) }
    }
}

@MainActor @Observable
final class ExportPresets {
    private(set) var all = ExportPreset.load()

    func add(_ name: String, _ form: ExportForm) { change { $0.append(ExportPreset(id: UUID().uuidString, name: name, form: form)) } }
    func delete(_ preset: ExportPreset) { change { $0.removeAll { $0.id == preset.id } } }
    func rename(_ preset: ExportPreset, _ name: String) {
        change { all in
            if let index = all.firstIndex(where: { $0.id == preset.id }) { all[index].name = name }
        }
    }

    private func change(_ edit: (inout [ExportPreset]) -> Void) {
        edit(&all)
        ExportPreset.save(all)
    }
}
