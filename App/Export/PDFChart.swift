import SillageKit
import UIKit

/// A chart of a report: lines of the PDF, so it stays sharp at any size.
struct PDFChart {
    struct Point {
        var start, end, value: Double
        var low, high: Double?
        var middle: Double { (start + end) / 2 }
    }

    /// `marks`: only when something was there, without a scale.
    enum Kind { case bars, line, area, marks }

    var kind: Kind
    var points: [Point]             // by rising x
    var domain: ClosedRange<Double>
    var ticks: [(x: Double, label: String)]
    var color: UIColor
    /// A dashed line across.
    var average: Double?
    /// Points further apart than this are not joined: nothing was measured between them.
    var gap: Double

    /// The box holds the plot, and the labels of both axes.
    func draw(_ canvas: PDFCanvas, _ box: CGRect) {
        let plot = CGRect(x: box.minX + 34, y: box.minY + 4, width: box.width - 36, height: box.height - 16)
        let marks = Self.marks(low: kind == .bars ? 0 : points.map { $0.low ?? $0.value }.min() ?? 0,
                               high: points.map { max($0.high ?? $0.value, $0.value) }.max() ?? 1)
        guard let bottom = marks.first, let top = marks.last, top > bottom, domain.upperBound > domain.lowerBound else { return }
        func x(_ value: Double) -> CGFloat { plot.minX + plot.width * (value - domain.lowerBound) / (domain.upperBound - domain.lowerBound) }
        func y(_ value: Double) -> CGFloat { plot.maxY - plot.height * (value - bottom) / (top - bottom) }

        // As many digits as the steps need: 73.25 must not read 73.2.
        let step = marks[1] - marks[0], digits = (0...4).first { abs(step * pow(10, Double($0)) - (step * pow(10, Double($0))).rounded()) < 1e-6 } ?? 4
        for mark in kind == .marks ? [bottom] : marks {
            canvas.line(CGPoint(x: plot.minX, y: y(mark)), CGPoint(x: plot.maxX, y: y(mark)))
            guard kind != .marks else { break }
            canvas.text(mark.formatted(.number.precision(.fractionLength(digits))), CGRect(x: box.minX, y: y(mark) - 4.5, width: 30, height: 10), size: 7, color: PDFCanvas.Ink.second, align: .right)
        }
        var free = -CGFloat.infinity
        for tick in ticks where domain.contains(tick.x) {
            let place = x(tick.x), width = PDFCanvas.width(tick.label, size: 7)
            canvas.line(CGPoint(x: place, y: plot.maxY), CGPoint(x: place, y: plot.maxY + 3))
            guard place >= free, place + width <= box.maxX + 2 else { continue }
            canvas.text(tick.label, CGRect(x: place, y: plot.maxY + 3, width: width + 2, height: 10), size: 7, color: PDFCanvas.Ink.second)
            free = place + width + 6
        }

        canvas.cg.saveGState()
        canvas.cg.clip(to: plot.insetBy(dx: -2, dy: -2))
        switch kind {
        case .bars:
            for point in points where point.value > 0 {
                let from = max(x(point.start), plot.minX), to = min(x(point.end), plot.maxX), width = max(0.5, (to - from) * 0.76)
                canvas.fill(CGRect(x: (from + to - width) / 2, y: y(point.value), width: width, height: plot.maxY - y(point.value)), color, radius: 1.5)
            }
        case .marks:
            for point in points {
                let from = max(x(point.start), plot.minX), to = min(x(point.end), plot.maxX)
                canvas.fill(CGRect(x: from, y: plot.minY, width: max(1, (to - from) * 0.76), height: plot.height), color, radius: 1.5)
            }
        case .line, .area:
            for run in runs() { draw(run, canvas, x, y, plot) }
        }
        if let average, (bottom...top).contains(average) {
            canvas.line(CGPoint(x: plot.minX, y: y(average)), CGPoint(x: plot.maxX, y: y(average)), color: PDFCanvas.Ink.second, width: 0.7, dash: [3, 2])
        }
        canvas.cg.restoreGState()
    }

    private func draw(_ run: [Point], _ canvas: PDFCanvas, _ x: (Double) -> CGFloat, _ y: (Double) -> CGFloat, _ plot: CGRect) {
        let cg = canvas.cg, places = run.map { CGPoint(x: x($0.middle), y: y($0.value)) }
        guard let first = places.first, let last = places.last else { return }
        cg.setFillColor(color.withAlphaComponent(0.18).cgColor)
        if kind == .area {
            cg.addLines(between: [CGPoint(x: first.x, y: plot.maxY)] + places + [CGPoint(x: last.x, y: plot.maxY)])
            cg.fillPath()
        } else if run.contains(where: { ($0.high ?? $0.value) > ($0.low ?? $0.value) }) {
            // From the lowest to the highest reading of each step.
            if run.count == 1 {
                let point = run[0], top = y(point.high ?? point.value)
                canvas.fill(CGRect(x: first.x - 1.5, y: top, width: 3, height: y(point.low ?? point.value) - top), color.withAlphaComponent(0.18))
            } else {
                cg.addLines(between: run.map { CGPoint(x: x($0.middle), y: y($0.high ?? $0.value)) }
                            + run.reversed().map { CGPoint(x: x($0.middle), y: y($0.low ?? $0.value)) })
                cg.fillPath()
            }
        }
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(1.2)
        cg.setLineJoin(.round)
        cg.addLines(between: places)
        cg.strokePath()
        if kind == .line, run.count == 1 || points.count <= 45 {
            for place in places { canvas.fill(CGRect(x: place.x - 1.6, y: place.y - 1.6, width: 3.2, height: 3.2), color, radius: 1.6) }
        }
    }

    private func runs() -> [[Point]] {
        var runs: [[Point]] = []
        for point in points {
            if let last = runs.last?.last, point.middle - last.middle <= gap { runs[runs.count - 1].append(point) } else { runs.append([point]) }
        }
        return runs
    }

    // MARK: - Axes

    /// Round values from under the lowest to over the highest.
    static func marks(low: Double, high: Double, about count: Double = 4) -> [Double] {
        guard low.isFinite, high.isFinite else { return [] }
        let (low, high) = high > low ? (low, high) : (low - max(abs(low) * 0.05, 0.5), high + max(abs(high) * 0.05, 0.5))
        let rough = (high - low) / count, power = pow(10, log10(rough).rounded(.down))
        let step = ([1, 2, 2.5, 5, 10].first { $0 * power >= rough * 0.999 } ?? 10) * power
        let first = (low / step + 1e-9).rounded(.down), last = (high / step - 1e-9).rounded(.up)
        return stride(from: first, through: max(last, first + 1), by: 1).map { $0 * step }
    }

    /// Dates at round places of the calendar, a dozen at most.
    static func ticks(from: Date, to: Date, calendar: Calendar) -> [(x: Double, label: String)] {
        let days = to.timeIntervalSince(from) / 86400
        var style = Date.FormatStyle(locale: .current, calendar: calendar, timeZone: calendar.timeZone)
        let unit: Calendar.Component, count: Int
        switch days {
        case ...1.6: (unit, count, style) = (.hour, 4, style.hour())
        case ...10: (unit, count, style) = (.day, 1, style.weekday().day())
        case ...100: (unit, count, style) = (.weekOfYear, days > 50 ? 2 : 1, style.day().month())
        case ...400: (unit, count, style) = (.month, 1, style.month())
        case ...1200: (unit, count, style) = (.month, 3, style.month().year(.twoDigits))
        default: (unit, count, style) = (.year, max(1, Int((days / 365 / 10).rounded(.up))), style.year())
        }
        guard var date = calendar.dateInterval(of: unit == .hour ? .day : unit, for: from)?.start else { return [] }
        var ticks: [(Double, String)] = []
        while date <= to, ticks.count < 60 {
            if date >= from { ticks.append((date.timeIntervalSinceReferenceDate, date.formatted(style))) }
            guard let next = calendar.date(byAdding: unit, value: count, to: date), next > date else { break }
            date = next
        }
        return ticks
    }

    /// The time of a workout: `10 min`, `1 h`.
    static func ticks(seconds: Double) -> [(x: Double, label: String)] {
        let step = [60.0, 120, 300, 600, 900, 1800, 3600, 7200, 14400, 43200].first { seconds / $0 <= 9 } ?? 86400
        return stride(from: 0, through: seconds, by: step).map { ($0, PDFText.clock($0)) }
    }
}

/// Numbers as the report writes them.
enum PDFText {
    static let none = "–"

    static func number(_ value: Double) -> String {
        guard value.isFinite else { return none }
        let digits = abs(value) >= 100 ? 0 : abs(value) >= 10 ? 1 : 2
        return value.formatted(.number.precision(.fractionLength(0...digits)))
    }

    static func whole(_ value: Double?) -> String {
        guard let value, value.isFinite else { return none }
        return value.formatted(.number.precision(.fractionLength(0)))
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, abs(seconds) < 1e9 else { return none }
        let time = Duration.seconds(seconds.rounded())
        return time.formatted(.time(pattern: seconds.rounded() >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    static func hours(_ hours: Double) -> String {
        guard hours.isFinite, abs(hours) < 1e6 else { return none }
        return Duration.seconds((hours * 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    static func kilometres(_ metres: Double?) -> String {
        guard let metres, metres.isFinite, metres > 0 else { return none }
        return (metres / 1000).formatted(.number.precision(.fractionLength(2))) + " km"
    }
}
