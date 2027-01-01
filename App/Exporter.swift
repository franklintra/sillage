import Foundation
import HealthKit
import Observation
import SillageKit

/// What was written already. Kept in the app, never in the chosen folder.
struct Ledger: Codable {
    var anchor: Data?                       // where the last reading of the workouts stopped
    var files: [UUID: String] = [:]         // workout to file
    var unsettled: [UUID: Date] = [:]       // workouts whose route or readings may still arrive, until then
    var historyNext: String?                // next day to write, going back in time
    var historyFirst: String?               // the oldest day
    var historyDone = false
    var days = 0                            // daily files written by the history
    var lastRun: Date?
    var lastDeepRun: Date?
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

    /// Called at every launch: HealthKit forgets the observers of an app that ended.
    func observe() {
        guard asked, observers.isEmpty, HKHealthStore.isHealthDataAvailable() else { return }
        let hourly: [HKSampleType] = [HKCategoryType(.sleepAnalysis), HKQuantityType(.restingHeartRate), HKQuantityType(.vo2Max)]
        for (type, frequency) in [(HKObjectType.workoutType() as HKSampleType, HKUpdateFrequency.immediate)] + hourly.map({ ($0, .hourly) }) {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                // Always answered: after three silences HealthKit stops waking the app.
                let done = Done(call: completion)
                guard error == nil else { return done.call() }
                Task { @MainActor in
                    await Exporter.shared.sync(history: false)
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
            try Folder.choose(url)
            folderChosen = true
            await startOver()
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
        }
        current = task
        await task.value
    }

    func stop() { current?.cancel() }

    private func run(history: Bool) async {
        do {
            let folder = try Folder.open()
            defer { folder.close() }
            problem = nil
            try await exportWorkouts(folder)
            try await exportRecentDays(folder)
            ledger.lastRun = .now
            try save()
            if history { try await exportHistory(folder) }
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
                if let path = ledger.files.removeValue(forKey: gone.uuid) { try folder.remove(path) }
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
        try folder.write(data, to: path)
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
    private func exportDay(_ date: Date, _ folder: Folder) async throws -> Bool {
        try Task.checkCancellation()
        let calendar = Calendar.current, start = calendar.startOfDay(for: date)
        let day = try await reader.day(start, calendar.date(byAdding: .day, value: 1, to: start)!, zone: calendar.timeZone, without: off)
        guard !day.isEmpty else { return false }
        let data = try await Task.detached { try day.encoded() }.value
        try folder.write(data, to: "Metrics/\(Stamp.day(start, calendar.timeZone)).json")
        return true
    }

    /// From yesterday back to the first measure. It stops and goes on where it was.
    private func exportHistory(_ folder: Folder) async throws {
        guard !ledger.historyDone else { return }
        let zone = TimeZone.current, calendar = Calendar.current
        if ledger.historyFirst == nil {
            guard let first = try await reader.firstDate() else { return }
            ledger.historyFirst = Stamp.day(first, zone)
            ledger.historyNext = Stamp.day(calendar.date(byAdding: .day, value: -1, to: .now)!, zone)
        }
        while let next = ledger.historyNext, let first = ledger.historyFirst, next >= first, let date = Self.date(next) {
            phase = .history(next)
            if try await exportDay(date, folder) { ledger.days += 1 }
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
