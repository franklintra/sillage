import HealthKit
import Observation
import SillageKit
import SwiftUI
import UIKit

/// Files that are ready to go somewhere.
struct ExportedFiles: Identifiable {
    let id = UUID()
    var name: String
    var urls: [URL]
}

/// One export at a time, for a screen: its progress, its files or what went wrong.
@MainActor @Observable
final class ExportRunner {
    private(set) var progress: Double?
    /// nil again when the person closes them.
    var ready: ExportedFiles? {
        didSet { if let old = oldValue, old.id != ready?.id { ExportService.discard(old.urls) } }
    }
    var problem: String?
    private var task: Task<Void, Never>?

    var isRunning: Bool { progress != nil }

    func start(_ request: ExportRequest, name: String) {
        guard !isRunning else { return }
        (progress, problem, ready) = (0, nil, nil)
        // A locked phone closes Apple Health, so the screen stays on until the end.
        UIApplication.shared.isIdleTimerDisabled = true
        let reader = HealthReader(store: Exporter.shared.store)
        task = Task {
            do {
                let urls = try await ExportService.run(request, reader: reader) { value in
                    Task { @MainActor in self.advance(value) }
                }
                try Task.checkCancellation()
                ready = ExportedFiles(name: name, urls: urls)
            } catch {
                // HealthKit has an error of its own for a query that was cancelled.
                if !Task.isCancelled { problem = ExportProblem.message(error) }
            }
            UIApplication.shared.isIdleTimerDisabled = false
            progress = nil
        }
    }

    func cancel() { task?.cancel() }

    /// The steps can arrive out of order.
    private func advance(_ value: Double) { if let now = progress { progress = max(now, value) } }
}

/// The share sheet of iOS.
struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: urls, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Copies files to a folder that the person picks.
struct SaveToFiles: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController { UIDocumentPickerViewController(forExporting: urls, asCopy: true) }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}
