import Charts
import SwiftUI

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
