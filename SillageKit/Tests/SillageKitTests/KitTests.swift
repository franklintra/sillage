import Foundation
import Testing
@testable import SillageKit

@Test func crcOfAKnownString() {
    // CRC-16/ARC, the one FIT uses: its published check value.
    #expect(FITEncoder.crc(Data("123456789".utf8)) == 0xBB3D)
}

@Test func valuesThatDoNotFitAreLeftOut() {
    #expect(FITEncoder.encode(.number(255), .init(3, .uint8)) == nil)          // 255 is the "invalid" mark
    #expect(FITEncoder.encode(.number(-1), .init(3, .uint8)) == nil)
    #expect(FITEncoder.encode(.number(.nan), .init(3, .uint8)) == nil)
    #expect(FITEncoder.encode(.number(-3), .init(57, .sint8)) == [0xFD])
    #expect(FITEncoder.encode(.number(400), .init(78, .uint32, scale: 5, offset: 500)) == [0x94, 0x11, 0, 0])
}

@Test func textIsNeverCutInsideACharacter() throws {
    let bytes = try #require(FITEncoder.encode(.text(String(repeating: "é", count: 60)), .init(3, .string)))
    #expect(bytes.count == 63 && bytes.last == 0)
    #expect(String(bytes: bytes.dropLast(), encoding: .utf8) == String(repeating: "é", count: 31))
}

@Test func aReadingIsNotHeldForEver() {
    let start = Date(timeIntervalSince1970: 1000)
    var series = HeldSeries([Reading(start, start, 100), Reading(start + 60, start + 60, 120)], hold: 15)
    #expect(series.value(at: start - 1) == nil)
    #expect(series.value(at: start + 14) == 100)
    #expect(series.value(at: start + 15) == nil)
    #expect(series.value(at: start + 61) == 120)
}

@Test func aTotalGrowsInsideItsReadings() throws {
    let start = Date(timeIntervalSince1970: 0)
    let total = RunningTotal([Reading(start + 10, start + 20, 100), Reading(start, start + 10, 50)])
    #expect(total.total == 150)
    #expect(total.value(at: start + 5) == 25)
    #expect(total.value(at: start + 15) == 100)
    #expect(total.value(at: start + 99) == 150)
    #expect(total.time(reaching: 100) == start + 15)
    #expect(total.time(reaching: 151) == nil)
}

@Test func theNoiseOfTheAltimeterDoesNotAddUp() {
    let noise = (0..<1000).map { 400 + ($0.isMultiple(of: 2) ? 1.0 : 0) }
    #expect(Climb.measure(noise).up == 0)
    #expect(Climb.measure([400, 450, 420]) == (50, 30))
}

@Test func fileNames() {
    #expect(Samples.run.fileName == "2026-06-01-080000-Running-Apple\u{A0}Watch.fit")
    var odd = Samples.run
    odd.sourceName = "My-App: 2/3"
    #expect(odd.fileName == "2026-06-01-080000-Running-My App  2 3.fit")
    odd.sourceName = ""
    #expect(odd.fileName.hasSuffix("-Unknown.fit"))
}

@Test func stampsFollowTheZone() {
    let winter = Date(timeIntervalSince1970: 1_767_225_600)      // 1 January 2026, 00:00 UTC
    #expect(Stamp.full(winter, TimeZone(identifier: "Europe/Paris")!) == "2026-01-01 01:00:00 +0100")
    #expect(Stamp.full(winter, TimeZone(identifier: "America/St_Johns")!) == "2025-12-31 20:30:00 -0330")
}

@Test func theSameWorkoutGivesTheSameBytes() {
    for workout in Samples.all { #expect(WorkoutFile(workout).data() == WorkoutFile(workout).data()) }
}

@Test func aDayIsSortedAndStable() throws {
    let day = Samples.day
    #expect(day.data.metrics.map(\.name) == ["heart_rate_variability", "resting_heart_rate", "step_count", "vo2_max", "walking_asymmetry_percentage"])
    #expect(day.data.metrics[2].data.map(\.qty) == [800, 1200])
    #expect(try JSONDecoder().decode(DayFile.self, from: day.encoded()) == day)
    #expect(DayFile([]).isEmpty)
}

@Test func namesAreUnique() {
    let names = Metric.quantities.map(\.name) + EventKind.all.map(\.name)
    #expect(Set(names).count == names.count)
    let identifiers = Metric.quantities.map(\.identifier) + EventKind.all.map(\.identifier)
    #expect(Set(identifiers).count == identifiers.count)
}
