import AppIntents
import SillageKit

// The choices of the Shortcuts actions. They are types of their own because the build reads their titles
// from literals, in the module of the app.

enum FormatChoice: String, AppEnum {
    case pdf, xlsx, csv, json, markdown, gpx, tcx, fit

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Format")
    static let caseDisplayRepresentations: [FormatChoice: DisplayRepresentation] = [
        .pdf: "PDF", .xlsx: "Excel", .csv: "CSV", .json: "JSON", .markdown: "Markdown", .gpx: "GPX", .tcx: "TCX", .fit: "FIT",
    ]

    var format: ExportFormat { ExportFormat(rawValue: rawValue) ?? .pdf }
}

enum PeriodChoice: String, AppEnum {
    case today, week, month, quarter, thisYear, lastYear, all, custom

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Period")
    static let caseDisplayRepresentations: [PeriodChoice: DisplayRepresentation] = [
        .today: "Today", .week: "Last 7 days", .month: "Last 30 days", .quarter: "Last 90 days", .thisYear: "This year",
        .lastYear: "Last year", .all: "Everything", .custom: "Own dates",
    ]

    var period: ExportPeriod { ExportPeriod(rawValue: rawValue) ?? .month }
}

enum GrainChoice: String, AppEnum {
    case raw, minute, hour, day, week, month, year

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Step")
    static let caseDisplayRepresentations: [GrainChoice: DisplayRepresentation] = [
        .raw: "Every reading", .minute: "By minute", .hour: "By hour", .day: "By day", .week: "By week", .month: "By month", .year: "By year",
    ]

    var grain: Grain { Grain(rawValue: rawValue) ?? .day }
}

struct MeasureEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Measure")
    static let defaultQuery = MeasureQuery()

    let id: String
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(MeasureNames.title(id))", subtitle: "\(String(localized: MeasureNames.group(id).title))")
    }
}

struct MeasureQuery: EntityStringQuery {
    private var all: [MeasureEntity] { MeasureNames.sorted(HealthReader.names).map(MeasureEntity.init) }

    func entities(for identifiers: [String]) async throws -> [MeasureEntity] { all.filter { identifiers.contains($0.id) } }
    func entities(matching string: String) async throws -> [MeasureEntity] { all.filter { MeasureNames.title($0.id).localizedStandardContains(string) } }
    func suggestedEntities() async throws -> [MeasureEntity] { all }
}

struct PresetEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Preset")
    static let defaultQuery = PresetQuery()

    let id: String
    let title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    init(_ preset: ExportPreset) { (id, title) = (preset.id, preset.title) }
}

struct PresetQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [PresetEntity] { ExportPreset.load().filter { identifiers.contains($0.id) }.map(PresetEntity.init) }
    func entities(matching string: String) async throws -> [PresetEntity] { ExportPreset.load().filter { $0.title.localizedStandardContains(string) }.map(PresetEntity.init) }
    func suggestedEntities() async throws -> [PresetEntity] { ExportPreset.load().map(PresetEntity.init) }
}
