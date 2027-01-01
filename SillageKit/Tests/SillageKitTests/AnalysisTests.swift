import Foundation
import Testing
@testable import SillageKit

private func close(_ a: Double?, _ b: Double, _ near: Double = 1e-6) -> Bool { a.map { abs($0 - b) <= near } ?? false }

private func calendar(_ zone: String = "Europe/Zurich", firstWeekday: Int = 2) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.firstWeekday = firstWeekday
    return calendar
}

private func date(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

// MARK: - Zones

@Test func zonesFollowTheReserve() {
    let zones = HeartZones(maximum: 190, resting: 50)
    #expect(zones.limits == [134, 148, 162, 176])
    #expect([40, 133.9, 134, 148, 162, 175.9, 176, 250].map(zones.zone) == [0, 0, 1, 2, 3, 3, 4, 4])
}

@Test func timeInZones() {
    let zones = HeartZones(maximum: 190, resting: 50)
    #expect(Samples.run.time(in: zones) == [900, 0, 900, 0, 0])
    #expect(Samples.ride.time(in: zones) == [0, 0, 3000, 0, 0])             // not the pause
    // 2100 s of readings, and the last one before the hole is held for 15 s instead of 5.
    #expect(Samples.strap.time(in: zones) == [2110, 0, 0, 0, 0])
    #expect(Samples.empty.time(in: zones) == [0, 0, 0, 0, 0])
}

// MARK: - Trace

@Test func traceOfARun() throws {
    let run = Samples.run, trace = run.trace(step: 10)
    #expect(trace.count == 181)
    let point = try #require(trace.dropFirst(10).first)
    #expect(point.elapsed == 100 && point.time == run.start + 100)
    #expect(point.heartRate == 120 && point.power == 250 && point.speed == 3)
    #expect(close(point.cadence, 180))                                      // steps, not strides
    #expect(close(point.distance, 300))
    #expect(close(point.altitude, 400 + 104.5 / 18))
    #expect(close(point.latitude, 47 + 300 / 111_195, 1e-9) && point.longitude == 8.5)
    #expect(close(trace.last?.distance, 5400))
    #expect(run.trace(step: 1).count == 1801)
    #expect(run.trace(step: 0).count == 1801)
}

@Test func aStepIsAveraged() {
    // 20 seconds on each side of the change from 120 to 160.
    #expect(Samples.run.trace(step: 40).first { $0.elapsed == 880 }?.heartRate == 140)
}

@Test func aTraceHasHolesWhereNothingWasMeasured() {
    let ride = Samples.ride.trace(step: 10)
    #expect(!ride.contains { $0.elapsed >= 1800 && $0.elapsed < 2400 })
    #expect(ride.first { $0.elapsed == 2400 }?.distance == 18000)
    #expect(ride.first?.cadence == 90)
    let strap = Samples.strap.trace(step: 10)
    #expect(!strap.contains { $0.elapsed >= 610 && $0.elapsed < 900 })
    #expect(strap.allSatisfy { $0.heartRate == 110 && $0.speed == nil && $0.distance == nil && $0.latitude == nil })
    #expect(Samples.empty.trace(step: 10).isEmpty)
}

@Test func strokesAMinuteInTheWater() {
    let swim = Samples.swim.trace(step: 10)
    #expect(close(swim.first { $0.elapsed == 20 }?.cadence, 24))            // 20 strokes in 50 s
    #expect(swim.contains { $0.elapsed == 120 && $0.cadence == nil && $0.heartRate == 140 })
}

@Test func aTraceStartsOnAWholeSecond() {
    var run = Samples.run
    run.start += 0.4
    let trace = run.trace(step: 5)
    #expect(trace.first?.elapsed == 0 && Set(trace.map(\.id)).count == trace.count)
}

@Test func aLongTraceIsFast() {
    var long = Samples.ride
    long.pauses = []
    long.end = long.start + 6 * 3600
    (long.duration, long.distance) = (6 * 3600, 216_000)
    let each = (0..<(6 * 3600)).map { long.start + Double($0) }
    func readings(_ value: Double) -> [Reading] { each.map { Reading($0, $0 + 1, value) } }
    (long.heartRate, long.power, long.cyclingCadence) = (readings(150), readings(200), readings(90))
    (long.speed, long.distances) = (readings(10), readings(10))
    long.route = each.enumerated().map { RoutePoint(time: $1, latitude: 47 + Double($0) / 11_119.5, longitude: 8.5, altitude: 400) }
    var count = 0
    let time = ContinuousClock().measure { count = long.trace(step: 10).count }
    print("trace of 6 hours: \(time)")
    #expect(count == 2161)
    #expect(time < .seconds(1))
}

// MARK: - Splits

@Test func splitsOfARun() throws {
    let run = Samples.run, splits = run.splits()
    #expect(splits.map(\.id) == [1, 2, 3, 4, 5, 6])
    #expect(zip(splits, [1000, 1000, 1000, 1000, 1000, 400]).allSatisfy { close($0.distance, $1) })
    #expect(close(splits[0].duration, 1000 / 3.0, 1e-3) && close(splits[5].duration, 400 / 3.0, 1e-3))
    #expect(close(splits[1].start.timeIntervalSince(run.start), 1000 / 3.0, 1e-3))
    #expect(splits[0].heartRate == 120 && splits[5].heartRate == 160 && splits[0].power == 250)
    #expect(close(splits[0].cadence, 180, 1e-3))
    #expect(close(splits[0].climb, 1000 / 3.0 / 18, 3))                     // 18.5 m, less what is under the threshold
}

@Test func splitsLeaveThePauseOut() {
    let splits = Samples.ride.splits(every: 5000)
    #expect(splits.count == 6)
    #expect(splits.allSatisfy { close($0.distance, 5000) && close($0.duration, 500, 1e-3) && $0.cadence == 90 && $0.climb == nil })
}

@Test func splitsFollowTheDistanceOfTheWorkout() {
    var run = Samples.run
    run.distance = 2700                                                    // half of what the readings say
    #expect(run.splits().count == 3)
    #expect(close(run.splits().reduce(0) { $0 + $1.distance }, 2700))
    #expect(close(run.splits()[0].duration, 2000 / 3.0, 1e-3))
}

@Test func splitsInTheWater() {
    let splits = Samples.swim.splits(every: 100)
    #expect(splits.count == 2 && splits.allSatisfy { close($0.distance, 100) })
    #expect(close(splits[0].duration, 112))                                // 10 s before, 2 × 50 s, a turn of 2 s
    #expect(close(splits[0].cadence, 40 / 112.0 * 60))
}

@Test func noDistanceNoSplits() {
    #expect(Samples.strap.splits().isEmpty && Samples.empty.splits().isEmpty)
    #expect(Samples.run.splits(every: 0).isEmpty)
}

// MARK: - Power

@Test func bestPower() {
    var ride = Samples.ride
    #expect(ride.bestPower(over: [1, 1800, 3000, 3600, 3601]) == [1: 200, 1800: 200, 3000: 160, 3600: 600_000 / 3600.0])
    // 60 seconds at 300 W, from 600 s on.
    ride.power = ride.power.map { reading in
        let at = reading.start.timeIntervalSince(ride.start)
        return Reading(reading.start, reading.end, at >= 600 && at < 660 ? 300 : 200)
    }
    #expect(ride.bestPower(over: [60, 120]) == [60: 300, 120: 250])
    #expect(Samples.strap.bestPower(over: [60]).isEmpty && Samples.empty.bestPower(over: [60]).isEmpty)
}

// MARK: - Training load

@Test func trimp() {
    // Reserve of one half: 60 × 0.5 × 0.64 × e^0.96, and 60 × 0.5 × 0.86 × e^0.835.
    #expect(close(TrainingLoad.trimp(minutes: 60, heartRate: 120, resting: 50, maximum: 190), 50.1446, 0.001))
    #expect(close(TrainingLoad.trimp(minutes: 60, heartRate: 120, resting: 50, maximum: 190, isFemale: true), 59.4642, 0.001))
    #expect(close(TrainingLoad.trimp(minutes: 1, heartRate: 250, resting: 50, maximum: 190), 0.64 * exp(1.92)))
    #expect(TrainingLoad.trimp(minutes: 60, heartRate: 40, resting: 50, maximum: 190) == 0)
    #expect(TrainingLoad.trimp(minutes: 60, heartRate: nil, resting: 50, maximum: 190) == 0)
    #expect(TrainingLoad.trimp(minutes: 60, heartRate: 120, resting: 50, maximum: 50) == 0)
}

@Test func fitnessFatigueAndForm() throws {
    let first = try date("2026-06-01T06:00:00Z")
    let days = TrainingLoad.days([(first + 86400 * 2, 50), (first, 60), (first + 3600, 40)], through: first + 86400 * 3, calendar: calendar())
    #expect(days.map(\.load) == [100, 0, 50, 0])
    #expect(days[0].date == (try date("2026-05-31T22:00:00Z")))
    // 100 × (1 − e^(−1/42)) and 100 × (1 − e^(−1/7)).
    #expect(close(days[0].fitness, 2.35283, 1e-4) && close(days[0].fatigue, 13.31221, 1e-4))
    #expect(days[0].form == 0)
    #expect(close(days[1].form, 2.35283 - 13.31221, 1e-4))
    #expect(close(days[1].fitness, 2.35283 * exp(-1 / 42.0), 1e-4) && close(days[1].fatigue, 13.31221 * exp(-1 / 7.0), 1e-4))
    #expect(days[3].form == days[2].fitness - days[2].fatigue)
    #expect(TrainingLoad.days([], through: first, calendar: calendar()).isEmpty)
}

@Test func daysFollowTheCalendarWhenTheClocksChange() throws {
    // Zurich: 29 March 2026 has 23 hours, 25 October has 25. Beirut: 29 March starts at 01:00.
    for (zone, from) in [("Europe/Zurich", "2026-03-27T12:00:00Z"), ("Europe/Zurich", "2026-10-23T12:00:00Z"), ("Asia/Beirut", "2026-03-27T12:00:00Z")] {
        let start = try date(from), calendar = calendar(zone)
        let days = TrainingLoad.days([(start, 10), (start + 86400 * 4, 20)], through: start + 86400 * 4, calendar: calendar)
        #expect(days.map(\.load) == [10, 0, 0, 0, 20])
        #expect(days.allSatisfy { calendar.startOfDay(for: $0.date) == $0.date })
    }
}

// MARK: - Aggregates

private func instant(_ time: Date, _ value: Double) -> MetricPoint { MetricPoint(start: time, end: time, value: value) }

@Test func totalsAndAverages() throws {
    let start = try date("2026-06-01T06:10:00Z")
    let points = [instant(start + 3600, 30), instant(start, 10), instant(start + 60, 20)]
    let sums = Aggregate.points(points, grain: .hour, isSum: true, calendar: calendar())
    #expect(sums == [MetricPoint(start: start - 600, end: start + 3000, value: 30), MetricPoint(start: start + 3000, end: start + 6600, value: 30)])
    let averages = Aggregate.points(points, grain: .day, isSum: false, calendar: calendar())
    #expect(averages == [MetricPoint(start: try date("2026-05-31T22:00:00Z"), end: try date("2026-06-01T22:00:00Z"), value: 20, low: 10, high: 30)])
    // The extremes of the steps before are kept.
    let again = Aggregate.points(averages, grain: .month, isSum: false, calendar: calendar())
    #expect(again.map(\.low) == [10] && again.map(\.high) == [30])
    #expect(Aggregate.points(points, grain: .minute, isSum: true, calendar: calendar()).count == 3)
    #expect(Aggregate.points(points, grain: .raw, isSum: true, calendar: calendar()) == points)
    #expect(Aggregate.points([], grain: .day, isSum: true, calendar: calendar()).isEmpty)
}

@Test func weeksStartOnTheDayOfTheCalendar() throws {
    // Saturday 30 May to Monday 1 June 2026, at noon.
    let days = try ["2026-05-30T10:00:00Z", "2026-05-31T10:00:00Z", "2026-06-01T10:00:00Z"].map { instant(try date($0), 1) }
    #expect(Aggregate.points(days, grain: .week, isSum: true, calendar: calendar(firstWeekday: 2)).map(\.value) == [2, 1])
    #expect(Aggregate.points(days, grain: .week, isSum: true, calendar: calendar(firstWeekday: 1)).map(\.value) == [1, 2])
    #expect(Aggregate.points(days, grain: .month, isSum: true, calendar: calendar()).map(\.value) == [2, 1])
    #expect(Aggregate.points(days, grain: .year, isSum: true, calendar: calendar()).map(\.value) == [3])
}

@Test func theHourThatComesTwiceGivesTwoSteps() throws {
    // 25 October 2026: 02:30 in Zurich is 00:30 UTC, then 01:30 UTC.
    let points = [instant(try date("2026-10-25T00:30:00Z"), 1), instant(try date("2026-10-25T01:30:00Z"), 2)]
    #expect(Aggregate.points(points, grain: .hour, isSum: true, calendar: calendar()).map(\.value) == [1, 2])
    let day = Aggregate.points(points, grain: .day, isSum: true, calendar: calendar())
    #expect(day.map { $0.end.timeIntervalSince($0.start) } == [90_000.0])
}

@Test func trends() throws {
    let start = try date("2026-06-01T00:00:00Z")
    func days(_ values: [Double]) -> [MetricPoint] {
        values.enumerated().map { MetricPoint(start: start + Double($0) * 86400, end: start + Double($0 + 1) * 86400, value: $1) }
    }
    #expect(close(Aggregate.trend(days([10, 10, 11, 13])), 0.2))
    #expect(close(Aggregate.trend(days([20, 10])), -0.5))
    #expect(Aggregate.trend(days([0, 10])) == nil)
    #expect(Aggregate.trend(days([10])) == nil)
    #expect(Aggregate.trend([]) == nil)
}
