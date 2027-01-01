import Charts
import SillageKit
import SwiftUI

/// The moment under the finger, the same on every chart. A class of its own: only the small views
/// that read it are drawn again during the move, never the curves.
@MainActor @Observable
final class WorkoutSelection {
    var elapsed: TimeInterval?
}

struct WorkoutCharts: View {
    let detail: WorkoutDetail
    @State private var selection = WorkoutSelection()

    var body: some View {
        ForEach(detail.lines) { line in
            WorkoutCard {
                WorkoutChartHeader(line: line, selection: selection)
                WorkoutChart(line: line, length: detail.length, selection: selection)
            }
        }
    }
}

private struct WorkoutChartHeader: View {
    let line: WorkoutLine
    let selection: WorkoutSelection

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { title; Spacer(); value }
            VStack(alignment: .leading) { title; value }
        }
        .accessibilityHidden(true)      // the chart says it
    }

    private var title: some View { Text(line.title).font(.headline) }

    @ViewBuilder private var value: some View {
        Group {
            if let elapsed = selection.elapsed {
                if let point = line.point(at: elapsed) {
                    Text(verbatim: "\(line.text(point.value)) · \(WorkoutFormat.clock(point.elapsed))").foregroundStyle(line.color)
                } else {
                    Text(verbatim: "– · \(WorkoutFormat.clock(elapsed))").foregroundStyle(.secondary)
                }
            } else {
                Text(verbatim: line.summary).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline).monospacedDigit()
    }
}

private extension WorkoutLine {
    /// The average of an altitude says nothing; its range does.
    var summary: String {
        if kind == .altitude { return "\(WorkoutFormat.whole(low)) – \(text(high))" }
        let value = text(average)
        return String(localized: "Average \(value)")
    }
}

private struct WorkoutChart: View {
    let line: WorkoutLine
    let length: TimeInterval
    @Bindable var selection: WorkoutSelection
    // The same width on each chart, so that one moment is at the same place on all.
    @ScaledMetric(relativeTo: .caption) private var axisWidth = 40
    @ScaledMetric(relativeTo: .caption) private var height = 150

    var body: some View {
        scaled
        .chartXAxis { times }
        .chartYAxis { values }
        .chartXSelection(value: $selection.elapsed)
        .chartOverlay { proxy in WorkoutRule(line: line, proxy: proxy, selection: selection) }
        .frame(height: min(height, 240))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(line.title))
        .accessibilityValue(spoken)
    }

    @ViewBuilder private var scaled: some View {
        let chart = Chart(line.points) { curve($0) }.chartXScale(domain: 0...length)
        if let scale = line.scale {
            chart.chartYScale(domain: scale)
        } else {
            chart.chartYScale(domain: .automatic(includesZero: false, reversed: line.isPace))
        }
    }

    private var spoken: Text {
        let low = line.text(line.low), high = line.text(line.high), summary = line.summary
        return Text("\(summary). Lowest \(low), highest \(high).")
    }

    @ChartContentBuilder private func curve(_ point: WorkoutLine.Point) -> some ChartContent {
        let x = PlottableValue.value("Time", point.elapsed), y = PlottableValue.value("Value", point.value)
        let piece = PlottableValue.value("Piece", point.piece)
        if line.kind == .altitude {
            AreaMark(x: x, yStart: .value("Low", line.low), yEnd: y, series: piece)
                .foregroundStyle(line.color.opacity(0.2))
        }
        LineMark(x: x, y: y, series: piece)
            .foregroundStyle(line.color)
            .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
    }

    private var times: some AxisContent {
        // Round minutes: a chart left alone counts in thousands of seconds.
        let step = [60.0, 120, 300, 600, 900, 1800, 3600, 7200, 14400].first { length / $0 <= 5 } ?? 43200
        return AxisMarks(values: Array(stride(from: 0, through: length * 0.92, by: step))) { mark in
            AxisGridLine()
            AxisValueLabel { if let time = mark.as(Double.self) { Text(verbatim: WorkoutFormat.clock(time)) } }
        }
    }

    @AxisContentBuilder private var values: some AxisContent {
        if line.isPace {
            AxisMarks(position: .trailing, values: line.ticks) { level($0) }
        } else {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { level($0) }
        }
    }

    @AxisMarkBuilder private func level(_ mark: AxisValue) -> some AxisMark {
        AxisGridLine()
        AxisValueLabel {
            if let value = mark.as(Double.self) {
                Text(verbatim: line.axis(value)).lineLimit(1).minimumScaleFactor(0.6).frame(width: axisWidth, alignment: .leading)
            }
        }
    }
}

private struct WorkoutRule: View {
    let line: WorkoutLine
    let proxy: ChartProxy
    let selection: WorkoutSelection

    var body: some View {
        GeometryReader { space in
            if let elapsed = selection.elapsed, let frame = proxy.plotFrame, let x = proxy.position(forX: elapsed) {
                let plot = space[frame]
                if x >= 0, x <= plot.width {
                    Rectangle().fill(.secondary).frame(width: 1, height: plot.height).position(x: plot.minX + x, y: plot.midY)
                }
                if let point = line.point(at: elapsed), let px = proxy.position(forX: point.elapsed), let py = proxy.position(forY: point.value) {
                    Circle().fill(line.color).stroke(.background, lineWidth: 2).frame(width: 10, height: 10)
                        .position(x: plot.minX + px, y: plot.minY + py)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
