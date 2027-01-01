import Foundation
import Testing
@testable import SillageKit

private func recording(_ from: Double, _ to: Double, distance: Bool = false, heart: Bool = false) -> Twins.Recording {
    let day = Date(timeIntervalSince1970: 1_780_293_600)
    return .init(start: day + from * 60, end: day + to * 60, hasDistance: distance, hasHeartRate: heart)
}

@Test func oneEffortInTwoAppsCountsOnce() {
    // A strap that started 5 minutes early, the Watch with the distance, and another run in the evening.
    let kept = Twins.kept([recording(-5, 60, heart: true), recording(0, 58, distance: true), recording(600, 640, heart: true)])
    #expect(kept.map(\.index) == [1, 2])
    #expect(kept.map(\.twins) == [[0], []])
}

@Test func effortsThatFollowEachOtherBothCount() {
    #expect(Twins.kept([recording(0, 60), recording(55, 120)]).count == 2)
    #expect(Twins.kept([recording(0, 60), recording(60, 120)]).count == 2)
    #expect(Twins.kept([]).isEmpty)
}

@Test func equalRecordingsKeepTheFirst() {
    #expect(Twins.kept([recording(0, 60), recording(0, 60)]).map(\.index) == [0])
}
