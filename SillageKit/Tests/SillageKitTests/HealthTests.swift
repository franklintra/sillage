import Foundation
import Testing
@testable import SillageKit

private let zone = TimeZone(identifier: "Europe/Zurich")!
private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = zone; c.firstWeekday = 2; return c }
private func at(_ d: Int, _ h: Double, month: Int = 6) -> Date { cal.date(from: DateComponents(year: 2026, month: month, day: d))!.addingTimeInterval(h * 3600) }
private func s(_ a: Date, _ b: Date, _ stage: String, _ source: String = "Watch") -> SleepTime.Stretch { .init(a, b, stage: stage, source: source) }

@Test func nightCountsOnceOnTheDayItEnds() {
    let nights = SleepTime.nights([
        s(at(1, 22), at(2, 7), "in_bed", "iPhone"), s(at(1, 22.5), at(2, 7), "asleep", "Strap"),
        s(at(1, 23), at(2, 1), "core"), s(at(2, 1), at(2, 2), "deep"), s(at(2, 2), at(2, 2.5), "awake"), s(at(2, 2.5), at(2, 6.5), "rem"),
        s(at(2, 14), at(2, 14.5), "asleep"),
    ])
    #expect(nights.count == 2)
    // 22:30 to 7:00 less the half hour awake that the Watch saw.
    #expect(abs(nights[0].hours - 8) < 1e-9)
    #expect(nights[0].end == at(2, 7))
    // The Watch knows the stages, and the strap only adds the minutes before and after.
    #expect(nights[0].stages == ["core": 2, "deep": 1, "rem": 4, "asleep": 1, "awake": 0.5])
    let day = StepCalendar(grain: .day, calendar: cal).sums(nights.map { ($0.end, $0.hours) })
    #expect(day.count == 1 && day[0].start == at(2, 0) && abs(day[0].value - 8.5) < 1e-9)
}

@Test func ownAwakeAndOverlap() {
    let n = SleepTime.nights([s(at(1, 0), at(1, 8), "asleep", "A"), s(at(1, 3), at(1, 4), "awake", "A"), s(at(1, 1), at(1, 9), "asleep", "B")])
    #expect(n.count == 1 && abs(n[0].hours - 9) < 1e-9)   // B slept longer, A adds the first hour
    #expect(SleepTime.nights([s(at(1, 0), at(1, 1), "in_bed"), s(at(1, 1), at(1, 2), "awake")]).isEmpty)
}

@Test func stepsOfTheCalendar() {
    #expect(StepCalendar(grain: .week, calendar: cal).step(at(7, 12)).start == at(1, 0))
    #expect(StepCalendar(grain: .month, calendar: cal).step(at(7, 12)) == DateInterval(start: at(1, 0), end: at(1, 0, month: 7)))
    let hours = StepCalendar(grain: .hour, calendar: cal).hours([DateInterval(start: at(1, 1.5), end: at(1, 3.25)), DateInterval(start: at(1, 5), duration: 0)])
    #expect(hours.map(\.value) == [0.5, 1, 0.25, 0])
    // 25 October 2026: 25 hours, every step of an hour, no endless loop.
    let long = StepCalendar(grain: .hour, calendar: cal).hours([DateInterval(start: at(25, 0, month: 10), end: at(26, 0, month: 10))])
    #expect(long.count == 25 && long.allSatisfy { $0.value == 1 })
    #expect(StepCalendar(grain: .day, calendar: cal).hours([DateInterval(start: at(25, 0, month: 10), end: at(26, 0, month: 10))]).map(\.value) == [25])
    let mean = StepCalendar(grain: .day, calendar: cal).averages([(at(1, 1), -0.5), (at(1, 2), 1)])
    #expect(mean.count == 1 && mean[0].value == 0.25 && mean[0].low == -0.5 && mean[0].high == 1)
}

@Test func wordsAndBytes() throws {
    func kind(_ n: String) -> EventKind { EventKind.all.first { $0.name == n }! }
    #expect(kind("headache").text(4) == "severe" && kind("headache").isAbsence(1) && !kind("headache").isAbsence(0))
    #expect(kind("menstrual_flow").isAbsence(5) && kind("menstrual_flow").text(0) == nil && !kind("mindful_minutes").isAbsence(0))
    #expect(kind("apple_stand_hour").isAbsence(1) && kind("sleep_analysis").text(5) == "rem")
    #expect(MindWord.label(1) == "amazed" && MindWord.label(38) == "satisfied" && MindWord.label(39) == "39")
    #expect(MindWord.association(18) == "weather")
    let old = DayFile([.init(name: "x", units: "event", data: [Entry(date: at(1, 0), end: at(1, 1), qty: 1, value: "0", source: "a/b", zone: zone)])])
    #expect(String(decoding: try old.encoded(), as: UTF8.self) == #"{"data":{"metrics":[{"data":[{"date":"2026-06-01 00:00:00 +0200","end":"2026-06-01 01:00:00 +0200","qty":1,"source":"a/b","value":"0"}],"name":"x","units":"event"}]}}"#)
    let ecg = ElectrocardiogramFile(start: at(1, 9), end: at(1, 9).addingTimeInterval(30), classification: 1, averageHeartRate: 61, symptoms: 1, samplingFrequency: 512, voltages: [1.23456, nil, -3], source: "Watch", zone: zone)
    #expect(String(decoding: try ecg.encoded(), as: UTF8.self).contains(#""units":"µV","voltages":[1.235,null,-3]"#))
    #expect(ecg.fileName == "2026-06-01-090000.json")
}
