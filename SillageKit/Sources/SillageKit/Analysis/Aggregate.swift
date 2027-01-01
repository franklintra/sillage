import Foundation

public enum Aggregate {
    /// Totals (`isSum`) or averages per step, oldest first. A step without a point is left out. `raw` returns the input.
    ///
    /// A point belongs to the step in which it starts. An average has the extremes of its points; a total
    /// has none. The texts are dropped, so choose the stages of the sleep before: `in_bed` and `deep` overlap.
    public static func points(_ points: [MetricPoint], grain: Grain, isSum: Bool, calendar: Calendar) -> [MetricPoint] {
        guard grain != .raw else { return points }
        var result: [MetricPoint] = []
        var step: DateInterval?
        var values = Statistics(), extremes = Statistics()
        func close() {
            guard let step, let average = values.average else { return }
            result.append(MetricPoint(start: step.start, end: step.end, value: isSum ? values.sum : average,
                                      low: isSum ? nil : extremes.minimum, high: isSum ? nil : extremes.maximum))
        }
        for point in points.sorted(by: { $0.start < $1.start }) where point.value.isFinite {
            if step.map({ point.start >= $0.end }) ?? true {
                close()
                step = interval(grain, point.start, calendar)
                (values, extremes) = (Statistics(), Statistics())
            }
            values.add(point.value)
            extremes.add(point.low ?? point.value)
            extremes.add(point.high ?? point.value)
        }
        close()
        return result
    }

    /// Relative change of the average of the second half of the period against the first: 0.1 is 10 % more.
    /// nil when a half has no point, or when the first average is 0.
    public static func trend(_ points: [MetricPoint]) -> Double? {
        guard let first = points.map(\.start).min(), let last = points.map(\.end).max() else { return nil }
        let half = last.timeIntervalSince(first) / 2
        var before = Statistics(), after = Statistics()
        for point in points {
            // The middle of a point, so that a day of 25 hours does not move its neighbours to the other half.
            let middle = (point.start.timeIntervalSince(first) + point.end.timeIntervalSince(first)) / 2
            if middle < half { before.add(point.value) } else { after.add(point.value) }
        }
        guard let old = before.average, let new = after.average, old != 0 else { return nil }
        return (new - old) / abs(old)
    }

    private static func interval(_ grain: Grain, _ date: Date, _ calendar: Calendar) -> DateInterval? {
        switch grain {
        case .raw: nil
        case .minute: clock(60, date, calendar)
        case .hour: clock(3600, date, calendar)
        case .day: calendar.dateInterval(of: .day, for: date)
        case .week: calendar.dateInterval(of: .weekOfYear, for: date)
        case .month: calendar.dateInterval(of: .month, for: date)
        case .year: calendar.dateInterval(of: .year, for: date)
        }
    }

    /// From the offset of the zone, so that the hour that comes twice in autumn gives two steps.
    private static func clock(_ length: TimeInterval, _ date: Date, _ calendar: Calendar) -> DateInterval {
        let offset = Double(calendar.timeZone.secondsFromGMT(for: date))
        let local = ((date.timeIntervalSince1970 + offset) / length).rounded(.down) * length
        return DateInterval(start: Date(timeIntervalSince1970: local - offset), duration: length)
    }
}
