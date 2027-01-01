import SillageKit
import UIKit

/// A report to hand to a doctor or a coach: the key numbers, a block for each measure, the workouts.
struct PDFReport {
    let report: Report
    /// Every electrocardiogram of the period.
    let recordings: [MetricPoint]
    let workouts: [WorkoutSummary]
    /// The workouts that have a page of their own.
    let pages: [WorkoutPage]
    let calendar: Calendar

    private typealias Ink = PDFCanvas.Ink

    func data() throws -> Data {
        let blocks = report.series.map { MeasureBlock($0, report: report, calendar: calendar) }.filter { !$0.points.isEmpty }
        // Each time a new renderer: one that is used twice gives no bytes the second time.
        func make(_ total: Int?) -> (data: Data, pages: Int) {
            let format = UIGraphicsPDFRendererFormat()
            format.documentInfo = [kCGPDFContextTitle as String: report.title, kCGPDFContextCreator as String: "Sillage"]
            var pages = 0
            let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: PDFCanvas.size), format: format).pdfData { pages = draw($0, blocks, total: total) }
            return (data, pages)
        }
        // Once to count the pages, once for good.
        let total = make(nil).pages
        try Task.checkCancellation()
        let data = make(total).data
        try Task.checkCancellation()
        return data
    }

    private func draw(_ context: UIGraphicsPDFRendererContext, _ blocks: [MeasureBlock], total: Int?) -> Int {
        let canvas = PDFCanvas(context, footer: "\(report.title) · \(period)", total: total)
        if !blocks.isEmpty || workouts.count != 1 {
            canvas.newPage()
            cover(canvas, blocks)
            for group in MeasureGroup.allCases {
                let some = blocks.filter { MeasureNames.group($0.name) == group }
                for (index, block) in some.enumerated() {
                    if Task.isCancelled { return canvas.pages }
                    if index == 0 { canvas.heading(String(localized: group.title), color: group.ink, room: 30 + block.height) }
                    block.draw(canvas, report, calendar, color: group.ink)
                    if block.name == EventKind.electrocardiogram.name { list(canvas, recordings) }
                }
            }
            if !workouts.isEmpty { list(canvas) }
        }
        for page in pages {
            if Task.isCancelled { return canvas.pages }
            page.draw(canvas)
        }
        if canvas.pages == 0 { canvas.newPage() }
        return canvas.pages
    }

    private var period: String {
        var style = Date.IntervalFormatStyle(date: .long, time: .omitted)
        style.timeZone = report.timeZone
        // An end at midnight is the end of the day before.
        let end = report.lastMoment
        if calendar.isDate(report.from, inSameDayAs: end) {
            var day = Date.FormatStyle(date: .long, time: .omitted)
            day.timeZone = report.timeZone
            return report.from.formatted(day)
        }
        return (report.from..<end).formatted(style)
    }

    // MARK: - First page

    private func cover(_ canvas: PDFCanvas, _ blocks: [MeasureBlock]) {
        canvas.fill(CGRect(x: 0, y: 0, width: PDFCanvas.size.width, height: 6), Ink.accent)
        canvas.y += 8
        canvas.paragraph(report.title, size: 25, weight: .bold, after: 2)
        canvas.paragraph(period, size: 12.5, color: Ink.second, after: 16)
        tiles(canvas, blocks)
        var note = String(localized: "These numbers come from Apple Health, as the devices and apps of this person recorded them. They are not a diagnosis.")
        if !blocks.isEmpty {
            note += " " + String(localized: "The trend compares the average of the second half of the period with that of the first half.")
        }
        canvas.paragraph(note, size: 8, color: Ink.second, after: 10)
    }

    private func tiles(_ canvas: PDFCanvas, _ blocks: [MeasureBlock]) {
        var tiles: [(title: String, value: String, note: String)] = []
        if !workouts.isEmpty {
            let workouts = workouts.once, time = workouts.map(\.duration).reduce(0, +) / 3600
            tiles.append((String(localized: "Workouts"), workouts.count.formatted(), String(localized: "\(PDFText.hours(time)) in total")))
        }
        let first = ["resting_heart_rate", "blood_pressure_systolic", "blood_pressure_diastolic", "sleep_analysis", "step_count", "weight_body_mass", "vo2_max",
                     "heart_rate_variability", "apple_exercise_time", "blood_oxygen_saturation", "active_energy", "heart_rate"]
        let ranked = first.compactMap { name in blocks.first { $0.name == name } } + blocks.filter { !first.contains($0.name) && $0.isKey }
        for block in ranked.prefix(8 - tiles.count) {
            tiles.append((block.title, block.text(block.average), block.isTotal ? report.grain.average : String(localized: "on average")))
        }
        guard !tiles.isEmpty else { return }
        let gap: CGFloat = 8, width = (canvas.width - 3 * gap) / 4, height: CGFloat = 62
        for (index, tile) in tiles.enumerated() {
            let box = CGRect(x: canvas.left + CGFloat(index % 4) * (width + gap), y: canvas.y + CGFloat(index / 4) * (height + gap), width: width, height: height)
            canvas.fill(box, Ink.tile, radius: 7)
            canvas.text(tile.title, CGRect(x: box.minX + 8, y: box.minY + 7, width: width - 12, height: 11), size: 7.5, weight: .medium, color: Ink.second)
            canvas.text(tile.value, CGRect(x: box.minX + 8, y: box.minY + 19, width: width - 12, height: 22), size: 16, weight: .bold, color: Ink.accent)
            canvas.text(tile.note, CGRect(x: box.minX + 8, y: box.minY + 43, width: width - 12, height: 11), size: 7.5, color: Ink.second)
        }
        canvas.y += CGFloat((tiles.count + 3) / 4) * (height + gap) + 4
    }

    private func list(_ canvas: PDFCanvas, _ recordings: [MetricPoint]) {
        var style = Date.FormatStyle(date: .numeric, time: .shortened)
        style.timeZone = report.timeZone
        canvas.table([
            .init(title: String(localized: "Date"), width: 2.3, align: .left), .init(title: String(localized: "Result"), width: 4, align: .left),
            .init(title: String(localized: "Average bpm"), width: 1.4),
        ], recordings.map { [$0.start.formatted(style), EventText.words($0.text ?? ""), PDFText.whole($0.value)] })
        canvas.y += 14
    }

    // MARK: - Workouts

    private func list(_ canvas: PDFCanvas) {
        canvas.heading(String(localized: "Workouts"))
        let workouts = workouts.once
        let sports = Dictionary(grouping: workouts, by: \.sport).sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
        if sports.count > 1 {
            canvas.table([.init(title: String(localized: "Sport"), width: 3, align: .left), .init(title: String(localized: "Number"), width: 1),
                          .init(title: String(localized: "Duration"), width: 1.4), .init(title: String(localized: "Distance"), width: 1.4)],
                         sports.map { sport, some in
                [MeasureNames.translate(sport), some.count.formatted(), PDFText.hours(some.map(\.duration).reduce(0, +) / 3600),
                 PDFText.kilometres(some.compactMap(\.distance).reduce(0, +))]
            })
            canvas.y += 14
        }
        canvas.table([
            .init(title: String(localized: "Date"), width: 2.3, align: .left), .init(title: String(localized: "Sport"), width: 2.5, align: .left),
            .init(title: String(localized: "Duration"), width: 1.3), .init(title: String(localized: "Distance"), width: 1.4),
            .init(title: String(localized: "Average bpm"), width: 1.4), .init(title: String(localized: "Highest bpm"), width: 1.4), .init(title: "kcal", width: 1),
        ], workouts.map {
            // The clock of the place, as on the page of the workout.
            var style = Date.FormatStyle(date: .numeric, time: .shortened)
            style.timeZone = $0.timeZone
            return [$0.start.formatted(style), MeasureNames.translate($0.sport), PDFText.clock($0.duration), PDFText.kilometres($0.distance),
             PDFText.whole($0.heartRate), PDFText.whole($0.maximumHeartRate), PDFText.whole($0.energy)]
        })
    }
}

extension MeasureGroup {
    fileprivate var ink: UIColor {
        switch self {
        case .heart: PDFCanvas.Ink.red
        case .activity: PDFCanvas.Ink.orange
        case .sleep: PDFCanvas.Ink.indigo
        case .body: PDFCanvas.Ink.accent
        case .gait, .food: PDFCanvas.Ink.green
        case .other: PDFCanvas.Ink.brown
        }
    }
}

extension Grain {
    /// Under the average of an amount.
    fileprivate var average: String {
        switch self {
        case .raw, .minute: String(localized: "per minute")
        case .hour: String(localized: "per hour")
        case .day: String(localized: "per day")
        case .week: String(localized: "per week")
        case .month: String(localized: "per month")
        case .year: String(localized: "per year")
        }
    }

    /// Over the number of steps that had an event.
    fileprivate var steps: String {
        switch self {
        case .raw, .minute: String(localized: "Minutes with it")
        case .hour: String(localized: "Hours with it")
        case .day: String(localized: "Days with it")
        case .week: String(localized: "Weeks with it")
        case .month: String(localized: "Months with it")
        case .year: String(localized: "Years with it")
        }
    }

    fileprivate var component: Calendar.Component {
        switch self {
        case .raw, .minute: .minute
        case .hour: .hour
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }
}

// MARK: - A measure

/// A measure of the report with its numbers and its chart.
private struct MeasureBlock {
    let name, title, unit: String
    let isTotal: Bool
    let points: [PDFChart.Point]
    private let whole: [PDFChart.Point]
    private let isHours: Bool
    /// A symptom or an alert: when it was there says more than its hours.
    private let isMark: Bool
    /// The levels of a symptom, the stages of the sleep, what a state of mind was: what the numbers leave out.
    private let note: String?

    init(_ series: MetricSeries, report: Report, calendar: Calendar) {
        name = series.name
        title = MeasureNames.title(series.name)
        unit = MeasureNames.unit(series.unit, of: series.name)
        isTotal = series.isSum
        let kind = EventKind.all.first { $0.name == series.name }
        isHours = kind?.isTimed == true
        isMark = kind?.isCounted == true
        // In a sum, a point with a text is a part of the one without.
        let all = series.points.filter { !series.isSum || $0.text == nil }
        // Each step is as wide as the calendar says, also the first and the last, which the period cuts.
        var steps: [PDFChart.Point] = [], full: [PDFChart.Point] = []
        for point in all where point.value.isFinite {
            let step = calendar.dateInterval(of: report.grain.component, for: point.start) ?? DateInterval(start: point.start, end: max(point.start, point.end))
            steps.append(.init(start: step.start.timeIntervalSinceReferenceDate, end: step.end.timeIntervalSinceReferenceDate,
                               value: point.value, low: point.low, high: point.high))
            if step.start >= report.from, step.end <= report.to { full.append(steps[steps.count - 1]) }
        }
        points = steps
        // Today is not over: its steps would count as the lowest day. The same holds for a month cut by the period.
        whole = isTotal && !full.isEmpty ? full : steps
        note = Self.note(series, kind, Set(whole.map(\.start)))
    }

    private static func note(_ series: MetricSeries, _ kind: EventKind?, _ whole: Set<Double>) -> String? {
        guard let kind, !whole.isEmpty else { return nil }
        var parts: [String] = []
        if kind == .sleep {
            // Hours for each night, like the average above.
            for stage in SleepNight.stages where stage != "asleep" {
                let hours = series.points.filter { $0.text == stage && whole.contains($0.start.timeIntervalSinceReferenceDate) }.map(\.value).reduce(0, +)
                if hours > 0 { parts.append("\(String(localized: SleepNight.title(stage))) \(PDFText.hours(hours / Double(whole.count)))") }
            }
        } else {
            // In how many steps each word comes.
            let words = series.points.flatMap { $0.text?.components(separatedBy: ", ") ?? [] }
            let counts = Dictionary(words.map { ($0, 1) }, uniquingKeysWith: +).sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            parts = counts.prefix(8).map { "\(EventText.word($0.key)) (\($0.value.formatted()))" }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// What the first page can show in one number.
    var isKey: Bool { !isMark }
    var average: Double? { whole.isEmpty ? nil : whole.map(\.value).reduce(0, +) / Double(whole.count) }
    private var lowest: Double? { whole.map { isTotal ? $0.value : $0.low ?? $0.value }.min() }
    private var highest: Double? { whole.map { isTotal ? $0.value : $0.high ?? $0.value }.max() }

    private var trend: String {
        // A percentage of a scale that goes below zero, like the state of mind, says nothing.
        guard whole.count >= 4, let first = whole.first, let last = whole.last, whole.allSatisfy({ $0.value >= 0 }) else { return PDFText.none }
        let half = (first.start + last.end) / 2
        func mean(_ some: [PDFChart.Point]) -> Double? { some.isEmpty ? nil : some.map(\.value).reduce(0, +) / Double(some.count) }
        guard let old = mean(whole.filter { $0.middle < half }), let new = mean(whole.filter { $0.middle >= half }), old != 0 else { return PDFText.none }
        let change = (new - old) / abs(old)
        if abs(change) < 0.01 { return String(localized: "stable") }
        return (change > 0 ? "↑ " : "↓ ") + abs(change).formatted(.percent.precision(.fractionLength(0)))
    }

    func text(_ value: Double?) -> String {
        guard let value else { return PDFText.none }
        if isHours { return PDFText.hours(value) }
        return unit.isEmpty ? PDFText.number(value) : PDFText.number(value) + (unit.hasPrefix("/") ? "" : " ") + unit
    }

    private var hasChart: Bool { isMark || points.count > 1 }
    private var noteHeight: CGFloat { note == nil ? 0 : 13 }
    var height: CGFloat { (isMark ? 66 : hasChart ? 142 : 48) + noteHeight }

    private func values(_ report: Report, _ calendar: Calendar) -> [(String, String)] {
        guard isMark else {
            return [(String(localized: "Average"), text(average)), (String(localized: "Lowest"), text(lowest)),
                    (String(localized: "Highest"), text(highest)), (String(localized: "Trend"), trend)]
        }
        let all = StepCalendar(grain: report.grain, calendar: calendar).count(from: report.from, to: report.to)
        let found = points.count.formatted(), total = max(all, points.count).formatted()
        return [(report.grain.steps, String(localized: "\(found) of \(total)"))]
    }

    func draw(_ canvas: PDFCanvas, _ report: Report, _ calendar: Calendar, color: UIColor) {
        canvas.need(height)
        canvas.text(title, CGRect(x: canvas.left, y: canvas.y, width: 205, height: 14), size: 10.5, weight: .semibold)
        if isTotal, !isMark {
            canvas.text(report.grain.average, CGRect(x: canvas.left, y: canvas.y + 14, width: 205, height: 11), size: 7.5, color: PDFCanvas.Ink.second)
        }
        let width = (canvas.width - 210) / 4
        for (index, value) in values(report, calendar).enumerated() {
            let x = canvas.left + 210 + CGFloat(index) * width
            canvas.text(value.0, CGRect(x: x, y: canvas.y, width: width - 4, height: 10), size: 7, color: PDFCanvas.Ink.second)
            canvas.text(value.1, CGRect(x: x, y: canvas.y + 9, width: width - 4, height: 14), size: 9.5, weight: .semibold)
        }
        if let note { canvas.text(note, CGRect(x: canvas.left, y: canvas.y + 26, width: canvas.width, height: 11), size: 8, color: PDFCanvas.Ink.second) }
        if hasChart {
            let from = report.from.timeIntervalSinceReferenceDate, to = max(report.to.timeIntervalSinceReferenceDate, from + 1)
            let usual = points.map { $0.end - $0.start }.max() ?? 86400
            let spaces = zip(points.dropFirst(), points).map { $0.middle - $1.middle }.sorted()
            PDFChart(kind: isMark ? .marks : isTotal ? .bars : .line, points: points,
                     domain: min(from, points.first?.start ?? from)...max(to, points.last?.end ?? to),
                     ticks: PDFChart.ticks(from: report.from, to: report.to, calendar: calendar), color: color, average: isMark ? nil : average,
                     gap: max(usual * 1.5, 3.2 * (spaces.isEmpty ? 0 : spaces[spaces.count / 2])))
                .draw(canvas, CGRect(x: canvas.left, y: canvas.y + 27 + noteHeight, width: canvas.width, height: height - noteHeight - 40))
        }
        canvas.y += height
    }
}

// MARK: - A workout

extension WorkoutPage {
    private typealias Ink = PDFCanvas.Ink

    fileprivate func draw(_ canvas: PDFCanvas) {
        canvas.newPage()
        canvas.text(sport, CGRect(x: canvas.left, y: canvas.y, width: canvas.width, height: 24), size: 18, weight: .bold, color: Ink.accent)
        var day = Date.FormatStyle(date: .complete, time: .shortened), hour = Date.FormatStyle(date: .omitted, time: .shortened)
        (day.timeZone, hour.timeZone) = (timeZone, timeZone)
        canvas.text("\(start.formatted(day)) – \(end.formatted(hour)) · \(source)", CGRect(x: canvas.left, y: canvas.y + 23, width: canvas.width, height: 13), size: 9.5, color: Ink.second)
        canvas.y += 46
        numbers(canvas)
        chart(canvas, String(localized: "Heart rate") + " (" + String(localized: "bpm") + ")", heartRate, .line, Ink.red, 128, average: averageHeartRate)
        chart(canvas, String(localized: "Altitude") + " (m)", altitude, .area, Ink.brown, 100)
        let hasZones = !zones.isEmpty, hasRoute = !route.isEmpty
        if hasZones || hasRoute {
            let height: CGFloat = hasRoute ? 186 : 112, half = (canvas.width - 20) / 2
            canvas.need(height)
            if hasZones { drawZones(canvas, CGRect(x: canvas.left, y: canvas.y, width: half, height: height)) }
            if hasRoute { drawRoute(canvas, CGRect(x: hasZones ? canvas.left + half + 20 : canvas.left, y: canvas.y, width: hasZones ? half : canvas.width, height: height - 10)) }
            canvas.y += height
        }
        if splits.count > 1 { drawSplits(canvas) }
    }

    private func numbers(_ canvas: PDFCanvas) {
        let columns = 5, width = canvas.width / CGFloat(columns)
        for (index, value) in values.enumerated() {
            let x = canvas.left + CGFloat(index % columns) * width, y = canvas.y + CGFloat(index / columns) * 32
            canvas.text(value.title, CGRect(x: x, y: y, width: width - 6, height: 10), size: 7.5, color: Ink.second)
            canvas.text(value.text, CGRect(x: x, y: y + 10, width: width - 6, height: 16), size: 12, weight: .semibold)
        }
        canvas.y += CGFloat((values.count + columns - 1) / columns) * 32 + 8
    }

    private func title(_ canvas: PDFCanvas, _ text: String, x: CGFloat, width: CGFloat) {
        canvas.text(text, CGRect(x: x, y: canvas.y, width: width, height: 13), size: 9.5, weight: .semibold)
    }

    private func chart(_ canvas: PDFCanvas, _ name: String, _ line: [Line], _ kind: PDFChart.Kind, _ color: UIColor, _ height: CGFloat, average: Double? = nil) {
        guard line.count > 1 else { return }
        canvas.need(height)
        title(canvas, name, x: canvas.left, width: canvas.width)
        PDFChart(kind: kind, points: line.map { .init(start: $0.x, end: $0.x + step, value: $0.y) }, domain: 0...max(length, 1),
                 ticks: PDFChart.ticks(seconds: length), color: color, average: average, gap: max(step * 2.5, 20))
            .draw(canvas, CGRect(x: canvas.left, y: canvas.y + 13, width: canvas.width, height: height - 22))
        canvas.y += height
    }

    private func drawZones(_ canvas: PDFCanvas, _ box: CGRect) {
        guard let limits, limits.zones.limits.count == 4 else { return }
        title(canvas, String(localized: "Heart rate zones"), x: box.minX, width: box.width)
        let all = max(zones.reduce(0, +), 1), most = max(zones.max() ?? 1, 1), edges = limits.zones.limits.map { PDFText.whole($0) }
        let colors = [UIColor(red: 0.55, green: 0.66, blue: 0.72, alpha: 1), Ink.accent, Ink.green, Ink.orange, Ink.red]
        let bar = box.width - 148
        for (index, time) in zones.enumerated() {
            let y = box.minY + 18 + CGFloat(index) * 15
            let range = index == 0 ? "< \(edges[0])" : index == 4 ? "≥ \(edges[3])" : "\(edges[index - 1])–\(edges[index])"
            canvas.text("\(index + 1)", CGRect(x: box.minX, y: y, width: 10, height: 11), size: 8.5, weight: .semibold, color: colors[index])
            canvas.text(range, CGRect(x: box.minX + 12, y: y, width: 48, height: 11), size: 8, color: Ink.second)
            if time > 0 { canvas.fill(CGRect(x: box.minX + 62, y: y + 1, width: max(1, bar * time / most), height: 8.5), colors[index], radius: 2) }
            canvas.text("\(PDFText.clock(time))  \((time / all).formatted(.percent.precision(.fractionLength(0))))",
                        CGRect(x: box.maxX - 84, y: y, width: 84, height: 11), size: 8, align: .right)
        }
        let (maximum, resting) = (PDFText.whole(limits.maximum), PDFText.whole(limits.resting))
        canvas.text(String(localized: "For a maximum of \(maximum) bpm and \(resting) bpm at rest."),
                    CGRect(x: box.minX, y: box.minY + 95, width: box.width, height: 22), size: 7, color: Ink.second, wraps: true)
    }

    /// The line alone: a map would need the network.
    private func drawRoute(_ canvas: PDFCanvas, _ box: CGRect) {
        title(canvas, String(localized: "Route"), x: box.minX, width: box.width)
        let frame = CGRect(x: box.minX, y: box.minY + 15, width: box.width, height: box.height - 15), inner = frame.insetBy(dx: 12, dy: 14)
        canvas.fill(frame, Ink.tile, radius: 7)
        let places = route.flatMap { $0 }
        guard let low = places.map(\.latitude).min(), let high = places.map(\.latitude).max(), let first = places.first, let last = places.last else { return }
        // Metres east and north of the first point. Longitudes turn around it, so the date line does no harm.
        let perDegree = 111_195.0, shrink = max(0.01, cos((low + high) / 2 * .pi / 180))
        func flat(_ place: Place) -> (x: Double, y: Double) {
            var turn = place.longitude - first.longitude
            if turn > 180 { turn -= 360 } else if turn < -180 { turn += 360 }
            return (turn * perDegree * shrink, (place.latitude - first.latitude) * perDegree)
        }
        let all = places.map(flat), xs = all.map(\.x), ys = all.map(\.y)
        guard let west = xs.min(), let east = xs.max(), let south = ys.min(), let north = ys.max() else { return }
        let scale = min(inner.width / max(east - west, 20), inner.height / max(north - south, 20))
        func point(_ place: Place) -> CGPoint {
            let (x, y) = flat(place)
            return CGPoint(x: inner.midX + (x - (west + east) / 2) * scale, y: inner.midY - (y - (south + north) / 2) * scale)
        }
        canvas.cg.setStrokeColor(Ink.accent.cgColor)
        canvas.cg.setLineWidth(1.6)
        canvas.cg.setLineJoin(.round)
        canvas.cg.setLineCap(.round)
        for part in route { canvas.cg.addLines(between: part.map(point)); canvas.cg.strokePath() }
        for (place, color) in [(last, Ink.red), (first, Ink.green)] {
            let center = point(place)
            canvas.fill(CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8), .white, radius: 4)
            canvas.fill(CGRect(x: center.x - 2.8, y: center.y - 2.8, width: 5.6, height: 5.6), color, radius: 2.8)
        }
        let nice = [10.0, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10_000, 20_000, 50_000, 100_000].last { $0 * scale <= Double(frame.width) / 3 } ?? 10
        let end = CGPoint(x: frame.maxX - 8, y: frame.maxY - 6)
        canvas.line(CGPoint(x: end.x - nice * scale, y: end.y), end, color: Ink.second, width: 1)
        let length = nice >= 1000 ? PDFText.whole(nice / 1000) + " km" : PDFText.whole(nice) + " m"
        canvas.text(length, CGRect(x: end.x - 60, y: end.y - 11, width: 60, height: 10), size: 7, color: Ink.second, align: .right)
    }

    private func drawSplits(_ canvas: PDFCanvas) {
        let inMetres = pace == .hundredMetres, hasClimb = splits.contains { ($0.climb ?? 0) >= 1 }
        let rows = splits.map { split in
            [((Double(split.id - 1) * splitLength + split.distance) / (inMetres ? 1 : 1000)).formatted(.number.precision(.fractionLength(0...(inMetres ? 0 : 2)))),
             PDFText.clock(split.duration), pace.text(split.distance, split.duration), PDFText.whole(split.heartRate)] + (hasClimb ? [PDFText.whole(split.climb)] : [])
        }
        let columns: [PDFCanvas.Column] = [
            .init(title: inMetres ? "m" : "km", width: 1), .init(title: String(localized: "Duration"), width: 1.4), .init(title: pace.title, width: 1.9),
            .init(title: String(localized: "bpm"), width: 1),
        ] + (hasClimb ? [.init(title: String(localized: "Climb (m)"), width: 1.5)] : [])
        // Two columns side by side, so that a long run stays on its page.
        let half = rows.count > 8 ? (rows.count + 1) / 2 : rows.count, height = 16 + CGFloat(half + 1) * 13
        canvas.need(height)
        title(canvas, String(localized: "Splits"), x: canvas.left, width: canvas.width)
        canvas.y += 15
        let top = canvas.y, width = (canvas.width - 20) / 2
        canvas.table(columns, Array(rows.prefix(half)), in: (canvas.left, rows.count > half ? width : canvas.width), size: 7.5, breaks: false)
        let end = canvas.y
        if rows.count > half {
            canvas.y = top
            canvas.table(columns, Array(rows.dropFirst(half)), in: (canvas.left + width + 20, width), size: 7.5, breaks: false)
        }
        canvas.y = end + 10
    }
}
