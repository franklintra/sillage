import Charts
import SillageKit
import SwiftUI

/// The title, symbol and colour of any measure or card.
struct MeasureLook {
    let name: String
    let title: String
    let symbol: String
    let color: Color

    init(_ name: String) {
        self.name = name
        if name == CardOrder.training {
            (title, symbol, color) = (String(localized: "Training"), "figure.run", .accentColor)
        } else if let known = KeyMeasure(rawValue: name) {
            (title, symbol, color) = (MeasureNames.title(name), known.symbol, known.color)
        } else {
            (title, symbol, color) = (MeasureNames.title(name), "chart.xyaxis.line", .accentColor)
        }
    }
}

/// Bars for an amount, a line with its extremes for a reading, stacked stages for the sleep.
struct MeasureChart: View {
    let history: MeasureHistory
    let buckets: [MeasureHistory.Bucket]
    let step: Calendar.Component
    var isSmall = false
    var selected: MeasureHistory.Bucket?

    private var isSleep: Bool { history.name == KeyMeasure.sleep.rawValue }
    private var stages: [String] { SleepNight.stages.filter { stage in buckets.contains { $0.stages[stage] != nil } } }
    /// Without any stage, the night is one bar in the colour of the sleep.
    private var isStaged: Bool { isSleep && stages.contains { ["deep", "core", "rem"].contains($0) } }

    var body: some View {
        if isStaged {
            chart.chartForegroundStyleScale(domain: stages.map { String(localized: SleepNight.title($0)) }, range: stages.map(SleepNight.color))
        } else {
            chart
        }
    }

    private var chart: some View {
        let color = MeasureLook(history.name).color
        return Chart {
            if let selected {
                RuleMark(x: .value("Date", selected.start, unit: step)).foregroundStyle(.secondary.opacity(0.4))
            }
            if isStaged {
                ForEach(buckets) { bucket in
                    ForEach(stages, id: \.self) { stage in
                        BarMark(x: .value("Date", bucket.start, unit: step), y: .value("Hours", bucket.stages[stage] ?? 0))
                            .foregroundStyle(by: .value("Stage", String(localized: SleepNight.title(stage))))
                    }
                }
            } else if history.isSum || isSleep {
                ForEach(buckets) { bucket in
                    BarMark(x: .value("Date", bucket.start, unit: step), y: .value("Value", bucket.value))
                        .foregroundStyle(color.opacity(bucket.isPartial ? 0.5 : 1))
                        .cornerRadius(2)
                }
            } else {
                if !isSmall {
                    ForEach(buckets.filter { $0.high > $0.low }) { bucket in
                        BarMark(x: .value("Date", bucket.start, unit: step), yStart: .value("Lowest", bucket.low), yEnd: .value("Highest", bucket.high))
                            .foregroundStyle(color.opacity(0.2))
                    }
                }
                ForEach(buckets) { bucket in
                    LineMark(x: .value("Date", bucket.start, unit: step), y: .value("Value", bucket.value))
                        .foregroundStyle(color).lineStyle(.init(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    if buckets.count <= 31 || !isSmall {
                        PointMark(x: .value("Date", bucket.start, unit: step), y: .value("Value", bucket.value))
                            .foregroundStyle(color).symbolSize(isSmall ? 14 : 24)
                    }
                }
            }
        }
        .chartYScale(domain: .automatic(includesZero: history.isSum || isSleep))
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: isSmall ? 3 : 5)) }
        .chartXAxis { dateAxis(from: isSmall ? buckets.first?.start : nil, to: buckets.last?.start, count: isSmall ? 4 : 5) }
    }
}

/// Dates under a chart. A label too near the end stays away, because the chart would cut it to "28…". `from`: nil when the chart scrolls.
@AxisContentBuilder func dateAxis(from start: Date?, to end: Date?, count: Int = 4) -> some AxisContent {
    let limit = start.flatMap { start in end.map { $0.addingTimeInterval(86400 - 0.14 * ($0.timeIntervalSince(start) + 86400)) } } ?? .distantFuture
    AxisMarks(values: .automatic(desiredCount: count)) { mark in
        AxisGridLine()
        if let date = mark.as(Date.self), date <= limit {
            AxisTick()
            AxisValueLabel()
        }
    }
}
