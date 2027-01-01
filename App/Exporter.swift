import CryptoKit
import Foundation
import HealthKit
import Observation
import SillageKit
import UIKit
import WidgetKit

/// What was written already. Kept in the app, never in the chosen folder.
struct Ledger: Codable {
    /// Raised when the content of the files changes: everything is then read again, and the files that differ are written.
    static let currentFormat = 2
    var format = Ledger.currentFormat
    var anchor: Data?                       // where the last reading of the workouts stopped
    var files: [UUID: String] = [:]         // workout to file
    var curves: [UUID: String] = [:]        // electrocardiogram to file
    var written: [String: String] = [:]     // file to the digest of its bytes: an unchanged file is not written again
    var onPhone: Set<String> = []           // files whose copy on the phone can go once iCloud has them
    var spans: [String: [Date]] = [:]       // measure to its first and last reading, so that the history skips the others
    var unsettled: [UUID: Date] = [:]       // workouts whose route or readings may still arrive, until then
    var historyNext: String?                // next day to write, going back in time
    var historyFirst: String?               // the oldest day
    var historyDone = false
    var days = 0                            // daily files written by the history
    var lastRun: Date?
    var lastDeepRun: Date?

    init() {}

    /// A field that an older version did not write starts empty, so an update never exports everything again.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ empty: T) -> T { (try? box.decodeIfPresent(T.self, forKey: key)) ?? empty }
        format = read(.format, 1)
        anchor = read(.anchor, nil)
        files = read(.files, [:])
        curves = read(.curves, [:])
        written = read(.written, [:])
        onPhone = read(.onPhone, [])
        spans = read(.spans, [:])
        unsettled = read(.unsettled, [:])
        historyNext = read(.historyNext, nil)
        historyFirst = read(.historyFirst, nil)
        historyDone = read(.historyDone, false)
        days = read(.days, 0)
        lastRun = read(.lastRun, nil)
        lastDeepRun = read(.lastDeepRun, nil)
    }
}

@MainActor @Observable
final class Exporter {
    static let shared = Exporter()

    enum Phase: Equatable { case idle, workouts(Int), days, history(String) }
    enum Problem: Equatable { case folder, locked, other(String) }

    private(set) var phase = Phase.idle
    private(set) var problem: Problem?
    private(set) var ledger = Ledger()
    private(set) var asked = UserDefaults.standard.bool(forKey: "asked")
    private(set) var folderChosen = Folder.isChosen
    var off: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "off") ?? []) {
        didSet { UserDefaults.standard.set(off.sorted(), forKey: "off") }
    }

    let store = HKHealthStore()
    private var reader: HealthReader { HealthReader(store: store) }
    private var observers: [HKObserverQuery] = []
    private var current: Task<Void, Never>?
    private var again = false
    private let ledgerURL = URL.applicationSupportDirectory.appending(path: "ledger.json")

    /// A Watch sends the route and the last readings of a workout after the workout itself.
    private static let settling: TimeInterval = 24 * 3600
    private static let recentDays = 3, deepDays = 14

    private init() {
        if let data = try? Data(contentsOf: ledgerURL), let saved = try? JSONDecoder().decode(Ledger.self, from: data) { ledger = saved }
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(ledger).write(to: ledgerURL, options: .atomic)
    }

    // MARK: - Setting up

    func authorize() async {
        do {
            try await store.requestAuthorization(toShare: Self.shareTypes, read: HealthReader.readTypes)
            asked = true
            UserDefaults.standard.set(true, forKey: "asked")
            UserDefaults.standard.set(HealthReader.asked, forKey: "askedFor")
            observe()
            await sync()
        } catch { problem = .other(error.localizedDescription) }
    }

    private static var shareTypes: Set<HKSampleType> {
        #if DEBUG
        if Seed.isOn { return Seed.types }
        #endif
        return []
    }

    /// Asks once for the measures that were never asked for, after an update of iOS or of the app. Some, like
    /// the blood pressure, can stay without an answer: asking at every launch would bring the sheet back each time.
    func askForNew() async {
        let all = HealthReader.asked, known = Set(UserDefaults.standard.stringArray(forKey: "askedFor") ?? [])
        guard asked, !known.isSuperset(of: all) else { return }
        UserDefaults.standard.set(all, forKey: "askedFor")
        try? await store.requestAuthorization(toShare: Self.shareTypes, read: HealthReader.readTypes)
        guard !known.isSuperset(of: HealthReader.names) else { return }
        // The past days were written without them.
        current?.cancel()
        await current?.value
        (ledger.historyNext, ledger.historyFirst, ledger.historyDone, ledger.days) = (nil, nil, false, 0)
        try? save()
    }

    /// Called at every launch: HealthKit forgets the observers of an app that ended.
    func observe() {
        guard asked, observers.isEmpty, HKHealthStore.isHealthDataAvailable() else { return }
        let hourly: [HKSampleType] = [HKCategoryType(.sleepAnalysis), HKQuantityType(.restingHeartRate), HKQuantityType(.vo2Max), HKQuantityType(.stepCount)]
        for (type, frequency) in [(HKObjectType.workoutType() as HKSampleType, HKUpdateFrequency.immediate)] + hourly.map({ ($0, .hourly) }) {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                // Always answered: after three silences HealthKit stops waking the app.
                let done = Done(call: completion)
                guard error == nil else { return done.call() }
                Task { @MainActor in
                    await Exporter.shared.syncInBackground()
                    done.call()
                }
            }
            observers.append(query)
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: frequency) { _, _ in }
        }
    }

    private struct Done: @unchecked Sendable { let call: () -> Void }

    func choose(_ url: URL) async {
        do {
            let first = !Folder.isChosen
            try Folder.choose(url)
            folderChosen = true
            // What the app kept for itself moves there. From one chosen folder to another, all is written again.
            if first { await sync() } else { await startOver() }
        } catch { problem = .folder }
    }

    /// Writes everything again, in the folder as it is now.
    func startOver() async {
        current?.cancel()
        await current?.value
        ledger = Ledger()
        try? save()
        await sync()
    }

    // MARK: - Running

    /// One run at a time. A call during a run asks for one more.
    func sync(history: Bool = true) async {
        guard asked else { return }
        if let current {
            again = true
            return await current.value
        }
        let task = Task {
            repeat {
                again = false
                await run(history: history)
            } while again && !Task.isCancelled
            // Here and not after the wait: whoever waits for the end can start a new run at once.
            current = nil
            phase = .idle
            WidgetCenter.shared.reloadAllTimelines()
        }
        current = task
        await task.value
    }

    func stop() { current?.cancel() }

    /// A wake-up by HealthKit. iOS gives little time: the last days, never the history.
    func syncInBackground() async {
        let extra = UIApplication.shared.beginBackgroundTask { Task { @MainActor in Exporter.shared.stop() } }
        await sync(history: UIApplication.shared.applicationState == .active)
        // Apple Health is closed while the phone is locked, and it does not call again for the same workout.
        Background.schedule()
        UIApplication.shared.endBackgroundTask(extra)
    }

    // Every access to the folder leaves the main thread: iCloud can take seconds to answer, and iOS
    // ends an app that does not react.

    private func write(_ data: Data, _ path: String, _ folder: Folder) async throws {
        let digest = SHA256.hash(data: data).prefix(12).map { String($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
        guard ledger.written[path] != digest else { return }
        try await Task.detached { try folder.write(data, to: path) }.value
        ledger.written[path] = digest
        if !folder.isOwn { ledger.onPhone.insert(path) }
    }

    /// Into the chosen folder, what was written before there was one. The app keeps nothing.
    private func moveOut(_ folder: Folder) async throws {
        guard !folder.isOwn else { return }
        for old in [Folder.own, Folder.former] {
            for part in ["Workouts", "Metrics", "ECG"] {
                let place = old.root.appending(path: part)
                guard let names = try? FileManager.default.contentsOfDirectory(atPath: place.path) else { continue }
                for some in Self.batches(names.filter { $0.hasSuffix(".fit") || $0.hasSuffix(".json") }) {
                    try Task.checkCancellation()
                    let paths = some.map { part + "/" + $0 }
                    try await Task.detached {
                        for path in paths {
                            try folder.write(try Data(contentsOf: old.root.appending(path: path)), to: path)
                            try old.remove(path)
                        }
                    }.value
                    ledger.onPhone.formUnion(paths)
                    try save()
                }
                // rmdir refuses a folder that still holds something.
                rmdir(place.path)
            }
        }
    }

    /// Leaves in iCloud only what iCloud has.
    private func freePhone(_ folder: Folder) async throws {
        for paths in Self.batches(ledger.onPhone.sorted()) {
            try Task.checkCancellation()
            let gone = await Task.detached { paths.filter { folder.free($0) != .uploading } }.value
            ledger.onPhone.subtract(gone)
            if !gone.isEmpty { try save() }
        }
    }

    private static func batches(_ all: [String]) -> [[String]] {
        stride(from: 0, to: all.count, by: 40).map { Array(all[$0..<min($0 + 40, all.count)]) }
    }

    private func run(history: Bool) async {
        do {
            let folder = try await Task.detached { try Folder.open() }.value
            defer { folder.close() }
            problem = nil
            if ledger.format != Ledger.currentFormat {
                (ledger.anchor, ledger.historyNext, ledger.historyFirst, ledger.historyDone, ledger.days) = (nil, nil, nil, false, 0)
                (ledger.lastDeepRun, ledger.format) = (nil, Ledger.currentFormat)
                try save()
            }
            try await moveOut(folder)
            try await exportWorkouts(folder)
            try await exportRecentDays(folder)
            ledger.lastRun = .now
            try await freePhone(folder)
            if history {
                try await exportHistory(folder)
                try await freePhone(folder)
            }
        } catch is CancellationError {
        } catch Folder.Problem.gone {
            problem = .folder
        } catch let error as HKError where error.code == .errorDatabaseInaccessible {
            problem = .locked
        } catch {
            problem = .other(error.localizedDescription)
        }
    }

    private func exportWorkouts(_ folder: Folder) async throws {
        phase = .workouts(0)
        var count = 0
        while true {
            let anchor = ledger.anchor.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) }
            let result = try await HKAnchoredObjectQueryDescriptor(predicates: [.workout()], anchor: anchor, limit: 25).result(for: store)
            for workout in result.addedSamples {
                try Task.checkCancellation()
                try await export(workout, folder)
                count += 1
                phase = .workouts(count)
            }
            // Only what HealthKit says was deleted: an empty answer can also mean "no permission".
            for gone in result.deletedObjects {
                if let path = ledger.files.removeValue(forKey: gone.uuid) {
                    try await Task.detached { try folder.remove(path) }.value
                    ledger.written[path] = nil
                    ledger.onPhone.remove(path)
                }
                ledger.unsettled[gone.uuid] = nil
            }
            ledger.anchor = try NSKeyedArchiver.archivedData(withRootObject: result.newAnchor, requiringSecureCoding: true)
            try save()
            if result.addedSamples.isEmpty && result.deletedObjects.isEmpty { break }
        }
        // Once more for the workouts that were still fresh the last time.
        guard let oldest = ledger.unsettled.values.min() else { return }
        let fresh = try await reader.workouts(from: oldest.addingTimeInterval(-8 * 86400))
        for workout in fresh where ledger.unsettled[workout.uuid] != nil {
            try Task.checkCancellation()
            try await export(workout, folder)
        }
        ledger.unsettled = ledger.unsettled.filter { $0.value > .now.addingTimeInterval(-7 * 86400) }
        try save()
    }

    private func export(_ hk: HKWorkout, _ folder: Folder) async throws {
        let workout = try await reader.workout(hk)
        let data = await Task.detached { WorkoutFile(workout).data() }.value
        var path = ledger.files[hk.uuid] ?? "Workouts/" + workout.fileName
        if ledger.files[hk.uuid] == nil, ledger.files.values.contains(path) {
            path = String(path.dropLast(4)) + " (\(hk.uuid.uuidString.prefix(4))).fit"
        }
        try await write(data, path, folder)
        ledger.files[hk.uuid] = path
        let settled = hk.endDate.addingTimeInterval(Self.settling)
        ledger.unsettled[hk.uuid] = settled > .now ? settled : nil
    }

    private func exportRecentDays(_ folder: Folder) async throws {
        phase = .days
        let deep = ledger.lastDeepRun.map { $0 < .now.addingTimeInterval(-20 * 3600) } ?? true
        for back in 0..<(deep ? Self.deepDays : Self.recentDays) {
            try await exportDay(Calendar.current.date(byAdding: .day, value: -back, to: .now)!, folder)
        }
        if deep { ledger.lastDeepRun = .now }
    }

    @discardableResult
    private func exportDay(_ date: Date, _ folder: Folder, skip: Set<String> = []) async throws -> Bool {
        try Task.checkCancellation()
        let calendar = Calendar.current, start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        let day = try await reader.day(start, end, zone: calendar.timeZone, without: off.union(skip))
        guard !day.isEmpty else { return false }
        let data = try await Task.detached { try day.encoded() }.value
        try await write(data, "Metrics/\(Stamp.day(start, calendar.timeZone)).json", folder)
        if day.data.metrics.contains(where: { $0.name == EventKind.electrocardiogram.name }) {
            for (id, file) in try await reader.electrocardiograms(start, end, zone: calendar.timeZone) {
                // The name holds the local time: the first one stays when the phone changes its time zone.
                let path = ledger.curves[id] ?? "ECG/" + file.fileName
                try await write(try await Task.detached { try file.encoded() }.value, path, folder)
                ledger.curves[id] = path
            }
        }
        return true
    }

    /// From yesterday back to the first measure. It stops and goes on where it was.
    private func exportHistory(_ folder: Folder) async throws {
        guard !ledger.historyDone else { return }
        let zone = TimeZone.current, calendar = Calendar.current
        if ledger.historyFirst == nil {
            ledger.spans = try await reader.spans()
            guard let first = (ledger.spans.values.compactMap(\.first) + [try await reader.firstWorkout()].compactMap { $0 }).min() else { return }
            ledger.historyFirst = Stamp.day(first, zone)
            ledger.historyNext = Stamp.day(calendar.date(byAdding: .day, value: -1, to: .now)!, zone)
        }
        while let next = ledger.historyNext, let first = ledger.historyFirst, next >= first, let date = Self.date(next) {
            phase = .history(next)
            let midnight = calendar.startOfDay(for: date)
            let skip = ledger.spans.isEmpty ? [] : Set(HealthReader.names.filter { name in
                // A day of margin: a night starts the day before.
                guard let span = ledger.spans[name] else { return true }
                return span[0] > midnight.addingTimeInterval(2 * 86400) || span[1] < midnight.addingTimeInterval(-86400)
            })
            if try await exportDay(date, folder, skip: skip) { ledger.days += 1 }
            if ledger.days.isMultiple(of: 200) { try await freePhone(folder) }
            ledger.historyNext = Stamp.day(calendar.date(byAdding: .day, value: -1, to: date)!, zone)
            try save()
        }
        ledger.historyDone = true
        try save()
    }

    /// Noon of a day written `2026-06-01`, so that a change of clocks never moves it to another day.
    static func date(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// 0 to 1, by days.
    var historyProgress: Double {
        guard !ledger.historyDone else { return 1 }
        guard let first = ledger.historyFirst.flatMap(Self.date), let next = ledger.historyNext.flatMap(Self.date) else { return 0 }
        return min(1, max(0, Date.now.timeIntervalSince(next) / max(1, Date.now.timeIntervalSince(first))))
    }
}
