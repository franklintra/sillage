import Foundation
import HealthKit
import SillageKit

/// What an export holds. Saved as a preset, and used by the Shortcuts actions.
struct ExportRequest: Codable, Hashable, Sendable {
    var format = ExportFormat.pdf
    /// `.distantPast`: from the first reading.
    var from: Date
    var to: Date
    var grain = Grain.day
    /// Names of measures. Empty: none.
    var measures: [String] = []
    var includesWorkouts = true
    /// Only these workouts. nil: all those of the period.
    var workouts: [UUID]?
}

enum ExportProblem: Error, Equatable, LocalizedError {
    /// Nothing in the period, or no permission: HealthKit does not tell them apart.
    case nothing
    case locked

    var errorDescription: String? {
        switch self {
        case .nothing: String(localized: "Apple Health has nothing for this choice. Try a longer period or other measures, and check the permissions in the Health app.")
        case .locked: String(localized: "Apple Health is closed while the iPhone is locked. Unlock it and try again.")
        }
    }

    static func message(_ error: Error) -> String {
        if let error = error as? HKError, error.code == .errorDatabaseInaccessible { return message(ExportProblem.locked) }
        return error.localizedDescription
    }
}

enum ExportService {
    /// Reads Apple Health and writes the files in a temporary folder of their own. `progress` goes from 0 to 1.
    static func run(_ request: ExportRequest, reader: HealthReader, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> [URL] {
        progress(0)
        // Only the pages of a PDF show it: the other formats read each workout whole.
        let heartFrom = request.format == .pdf ? Date.distantPast : .distantFuture
        let wantsWorkouts = request.includesWorkouts || request.workouts != nil || request.format.isPerWorkout
        let summaries = wantsWorkouts ? try await summaries(request, reader, heartFrom).sorted { $0.start < $1.start } : []
        let measures = request.format.isPerWorkout ? [] : MeasureNames.sorted(Set(request.measures))

        var request = request
        request.to = min(request.to, max(.now, summaries.last?.end ?? .now))
        // For chosen workouts, the period is theirs.
        if request.workouts != nil, measures.isEmpty, request.from == .distantPast, let last = summaries.map(\.end).max() { request.to = last }
        if request.from == .distantPast { request.from = try await first(measures, summaries, reader) ?? request.to }

        let folder = try newFolder()
        do {
            let job = ExportJob(request: request, measures: measures, summaries: summaries, reader: reader, folder: folder, progress: progress)
            let files = try await job.run()
            guard !files.isEmpty else { throw ExportProblem.nothing }
            progress(1)
            return files
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// One archive next to the files, so that it goes when they go. iOS makes it: a coordinated reading "for uploading" turns a folder into a .zip.
    static func zip(_ files: [URL], name: String) async throws -> URL {
        guard let folder = files.first?.deletingLastPathComponent() else { throw ExportProblem.nothing }
        let manager = FileManager.default, content = folder.appending(path: name)
        let archive = folder.appending(path: name + ".zip")
        // What a try that failed left behind.
        for old in [content, archive] { try? manager.removeItem(at: old) }
        try manager.createDirectory(at: content, withIntermediateDirectories: true)
        for file in files {
            try Task.checkCancellation()
            try manager.linkItem(at: file, to: content.appending(path: file.lastPathComponent))
        }
        var problem: NSError?, failure: Error?
        NSFileCoordinator().coordinate(readingItemAt: content, options: .forUploading, error: &problem) { made in
            do { try manager.copyItem(at: made, to: archive) } catch { failure = error }
        }
        if let error = failure ?? problem { throw error }
        try manager.removeItem(at: content)
        return archive
    }

    private static func summaries(_ request: ExportRequest, _ reader: HealthReader, _ heartFrom: Date) async throws -> [WorkoutSummary] {
        let chosen = request.workouts.map(Set.init)
        if let chosen, chosen.count <= 5 {
            // Around each one: the list of every workout takes seconds.
            var found: [WorkoutSummary] = []
            for id in chosen {
                guard let workout = try await reader.workout(id: id) else { continue }
                found += try await reader.summaries(from: workout.start, to: workout.end.addingTimeInterval(1), heartFrom: heartFrom).filter { $0.id == id }
            }
            return found
        }
        let all = try await reader.summaries(from: request.from == .distantPast ? nil : request.from, to: request.to, heartFrom: heartFrom)
        return chosen.map { chosen in all.filter { chosen.contains($0.id) } } ?? all
    }

    private static func first(_ measures: [String], _ summaries: [WorkoutSummary], _ reader: HealthReader) async throws -> Date? {
        let spans = measures.isEmpty ? [:] : try await reader.spans()
        return (measures.compactMap { spans[$0]?.first } + [summaries.first?.start].compactMap { $0 }).min()
            .map { Calendar.current.startOfDay(for: $0) }
    }

    private static let root = URL.temporaryDirectory.appending(path: "Exports")

    /// Health data does not stay behind: each launch and each run removes the files of the others. Those of the last hour
    /// stay, because a shortcut or the share sheet may still read them.
    static func clean() {
        let manager = FileManager.default
        for old in (try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let changed = (try? old.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if changed < .now.addingTimeInterval(-3600) { try? manager.removeItem(at: old) }
        }
    }

    /// When a screen is done with its files. Five minutes later, because the app that they were shared with may still read them.
    static func discard(_ files: [URL]) {
        let folders = Set(files.map { $0.deletingLastPathComponent() })
        Task.detached {
            try? await Task.sleep(for: .seconds(300))
            for folder in folders { try? FileManager.default.removeItem(at: folder) }
        }
    }

    private static func newFolder() throws -> URL {
        clean()
        let folder = root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
