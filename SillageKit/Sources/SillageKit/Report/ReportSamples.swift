import Foundation

public extension Samples {
    /// Made-up exports with round numbers, one for each way to lay out a table.
    static var reports: [Report] {
        func point(_ seconds: Double, _ length: Double, _ value: Double, _ low: Double? = nil, _ high: Double? = nil, _ text: String? = nil, from source: String? = nil) -> MetricPoint {
            let start = midnight.addingTimeInterval(seconds)
            return MetricPoint(start: start, end: start.addingTimeInterval(length), value: value, low: low, high: high, text: text, source: source)
        }
        let day = 86400.0, month = midnight.addingTimeInterval(30 * 86400), tomorrow = midnight.addingTimeInterval(86400)
        let days = Report(title: "Été & santé", from: midnight, to: month, timeZone: zone, grain: .day, series: [
            MetricSeries(name: "step_count", unit: "count", isSum: true, points: (0..<30).map { point(Double($0) * day, day, 8000 + 100 * Double($0)) }),
            MetricSeries(name: "heart_rate", unit: "count/min", isSum: false, points: (0..<30).map { point(Double($0) * day, day, 60.5, 45, 150 + Double($0)) }),
            MetricSeries(name: "weight_body_mass", unit: "kg", isSum: false, points: [0, 7, 14].map { point($0 * day, day, 72 - $0 / 7) }),
            MetricSeries(name: "sleep_analysis", unit: "h", isSum: true, points: (0..<30).flatMap { index in
                [("core", 4), ("deep", 1.5), ("rem", 1.75)].map { point(Double(index) * day, day, $1, nil, nil, $0) }
            }),
        ], workouts: all)
        let minutes = Report(title: "Minutes", from: midnight, to: tomorrow, timeZone: zone, grain: .minute, series: [
            MetricSeries(name: "heart_rate", unit: "count/min", isSum: false, points: (0..<1440).map { point(Double($0) * 60, 60, 60 + Double($0 % 60), 50, 130) }),
            MetricSeries(name: "step_count", unit: "count", isSum: true, points: (480..<600).map { point(Double($0) * 60, 60, 100) }),
        ])
        let raw = Report(title: "Raw", from: midnight, to: tomorrow, timeZone: zone, grain: .raw, series: [
            MetricSeries(name: "step_count", unit: "count", isSum: true, points: [
                point(28800, 600, 800, from: "iPhone"), point(28800, 600, 1000, from: "Apple\u{A0}Watch"), point(30000, 60, 200, from: "Apple\u{A0}Watch"),
            ]),
            MetricSeries(name: "vo2_max", unit: "ml/(kg·min)", isSum: false, points: [point(28800, 0, 51.5, from: "=1+1 <&> \u{1}\"a\", _x0041_")]),
            MetricSeries(name: "headache", unit: "h", isSum: true, points: [point(28800, 3600, 1, nil, nil, "mild", from: "iPhone")]),
        ])
        return [days, minutes, raw]
    }

    /// A heart rate every minute for a year, to measure the time and the memory of an export.
    static var year: Report {
        let points = (0..<525_600).map { minute in
            let start = midnight.addingTimeInterval(Double(minute) * 60), value = 60 + Double(minute &* 7919 % 9001) / 100
            return MetricPoint(start: start, end: start.addingTimeInterval(60), value: value, low: value.rounded() - 3, high: value.rounded() + 5)
        }
        return Report(title: "Year", from: midnight, to: midnight.addingTimeInterval(365 * 86400), timeZone: zone, grain: .minute,
                      series: [MetricSeries(name: "heart_rate", unit: "count/min", isSum: false, points: points)])
    }

    /// 1 June 2026 in Zurich.
    private static var midnight: Date { morning.addingTimeInterval(-8 * 3600) }
}
