import SillageKit
import SwiftUI

/// Exports one workout and opens the share sheet. For the toolbar of its screen.
struct WorkoutExportMenu: View {
    let id: UUID
    @State private var runner = ExportRunner()

    private static let formats: [ExportFormat] = [.fit, .gpx, .tcx, .csv, .pdf]

    var body: some View {
        Group {
            if runner.isRunning {
                Button { runner.cancel() } label: { ProgressView() }
                    .accessibilityLabel("Cancel the export")
            } else {
                Menu("Export", systemImage: "square.and.arrow.up") {
                    ForEach(Self.formats) { format in
                        Button { runner.start(request(format), name: format.title) } label: {
                            Label { Text(verbatim: format.title) } icon: { Image(systemName: format.symbol) }
                        }
                    }
                }
            }
        }
        .sheet(item: $runner.ready) { files in
            ShareSheet(urls: files.urls).presentationDetents([.medium, .large]).ignoresSafeArea()
        }
        .alert("The export did not work", isPresented: Binding(get: { runner.problem != nil }, set: { if !$0 { runner.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: runner.problem ?? "")
        }
    }

    private func request(_ format: ExportFormat) -> ExportRequest {
        ExportRequest(format: format, from: .distantPast, to: .now, workouts: [id])
    }
}
