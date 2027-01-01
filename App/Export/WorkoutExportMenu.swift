import SillageKit
import SwiftUI

/// The formats of one workout, for the toolbar of its screen. The page itself shows the result, with `shares(_:)`:
/// a sheet that belongs to a button of the toolbar never opens.
struct WorkoutExportMenu: View {
    let id: UUID
    let hasRoute: Bool
    let runner: ExportRunner

    /// A GPX file holds a route and nothing else.
    private var formats: [ExportFormat] { [.fit, .gpx, .tcx, .csv, .pdf].filter { hasRoute || $0 != .gpx } }

    var body: some View {
        if runner.isRunning {
            Button { runner.cancel() } label: { ProgressView() }
                .accessibilityLabel("Cancel the export")
        } else {
            Menu("Export", systemImage: "square.and.arrow.up") {
                ForEach(formats) { format in
                    Button { runner.start(request(format), name: format.title) } label: {
                        Label { Text(verbatim: format.title) } icon: { Image(systemName: format.symbol) }
                    }
                }
            }
        }
    }

    private func request(_ format: ExportFormat) -> ExportRequest {
        ExportRequest(format: format, from: .distantPast, to: .now, workouts: [id])
    }
}

extension View {
    /// Opens the share sheet with the files of `runner`, or says what went wrong.
    func shares(_ runner: ExportRunner) -> some View {
        sheet(item: Binding(get: { runner.ready }, set: { runner.ready = $0 })) { files in
            ShareSheet(urls: files.urls).presentationDetents([.medium, .large]).ignoresSafeArea()
        }
        .alert("The export did not work", isPresented: Binding(get: { runner.problem != nil }, set: { if !$0 { runner.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: runner.problem ?? "")
        }
    }
}
