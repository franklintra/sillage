import Foundation
import HealthKit

/// The steps, the distance on foot and the floors, which the iPhone counts by itself all day.
///
/// Some apps add one amount for a whole day to them: WHOOP writes its steps from one waking to the next. HealthKit
/// cannot tell that they are the same steps. It spreads the amount over the day, 3 in the morning included, and adds it to
/// what the iPhone and the Watch counted. So these apps are left out wherever the app sums: in the files, on a chart, in an
/// export and in a widget.
actor PhoneCounts {
    static let shared = PhoneCounts()
    private static let types: Set<HKQuantityType> = [HKQuantityType(.stepCount), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.flightsClimbed)]
    private static let long: TimeInterval = 6 * 3600

    private var known: [HKQuantityType: (read: Date, apps: Set<HKSource>)] = [:]

    /// The samples of a period, without those apps.
    func samples(_ type: HKQuantityType, _ start: Date, _ end: Date, _ store: HKHealthStore) async throws -> HKSamplePredicate<HKQuantitySample> {
        let period = HKQuery.predicateForSamples(withStart: start, end: end), apps = try await wholeDayApps(type, store)
        guard !apps.isEmpty else { return .quantitySample(type: type, predicate: period) }
        let others = NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: apps))
        return .quantitySample(type: type, predicate: NSCompoundPredicate(andPredicateWithSubpredicates: [period, others]))
    }

    private func wholeDayApps(_ type: HKQuantityType, _ store: HKHealthStore) async throws -> Set<HKSource> {
        guard Self.types.contains(type) else { return [] }
        if let known = known[type], known.read > .now.addingTimeInterval(-3600) { return known.apps }
        let sources = try await HKSourceQueryDescriptor(predicate: .quantitySample(type: type)).result(for: store)
        func isApple(_ source: HKSource) -> Bool { source.bundleIdentifier.hasPrefix("com.apple.") }
        var apps: Set<HKSource> = []
        // Without an iPhone or a Watch that counts, such an app is all there is.
        if sources.contains(where: isApple) {
            for source in sources where !isApple(source) {
                let newest = try await HKSampleQueryDescriptor(
                    predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForObjects(from: source))],
                    sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 20).result(for: store)
                let lengths = newest.map { $0.endDate.timeIntervalSince($0.startDate) }.sorted()
                if !lengths.isEmpty, lengths[lengths.count / 2] >= Self.long { apps.insert(source) }
            }
        }
        known[type] = (.now, apps)
        return apps
    }
}
