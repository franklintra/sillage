import Foundation

/// The same effort, recorded by two apps: a Watch and a WHOOP strap both write a workout. Lists show both, and
/// sums count one.
public enum Twins {
    public struct Recording: Sendable {
        public var start: Date, end: Date
        public var hasDistance: Bool, hasHeartRate: Bool
        public init(start: Date, end: Date, hasDistance: Bool, hasHeartRate: Bool) {
            (self.start, self.end, self.hasDistance, self.hasHeartRate) = (start, end, hasDistance, hasHeartRate)
        }
        var rank: Int { (hasDistance ? 2 : 0) + (hasHeartRate ? 1 : 0) }
        var length: TimeInterval { end.timeIntervalSince(start) }
    }

    /// The recordings that count, in their order, each with the others of the same effort. Two are the same effort when
    /// they share more than half of the shorter one. The one with a distance stays, then the one with a heart rate,
    /// then the longer.
    public static func kept(_ all: [Recording]) -> [(index: Int, twins: [Int])] {
        var kept: [(index: Int, twins: [Int])] = []
        for index in all.indices.sorted(by: { (all[$0].rank, all[$0].length, $1) > (all[$1].rank, all[$1].length, $0) }) {
            if let twin = kept.firstIndex(where: { same(all[$0.index], all[index]) }) { kept[twin].twins.append(index) } else { kept.append((index, [])) }
        }
        return kept.sorted { $0.index < $1.index }
    }

    private static func same(_ a: Recording, _ b: Recording) -> Bool {
        let shared = min(a.end, b.end).timeIntervalSince(max(a.start, b.start))
        let shorter = min(a.end.timeIntervalSince(a.start), b.end.timeIntervalSince(b.start))
        return shared > 0 && shared > shorter / 2
    }
}
