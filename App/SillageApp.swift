import BackgroundTasks
import SwiftUI

@main
struct SillageApp: App {
    @Environment(\.scenePhase) private var scene
    @State private var exporter = Exporter.shared

    init() {
        Background.register()
        Exporter.shared.observe()
        // Health data does not stay behind. No page shows the files of an export yet.
        ExportService.clean()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(exporter)
                #if DEBUG
                .overlay(alignment: .bottom) { SeedMark() }
                .preferredColorScheme(Seed.scheme)
                .task { await Seed.runIfAsked() }
                #endif
        }
        .onChange(of: scene) { _, now in
            switch now {
            case .active: Task { await exporter.askForNew(); await exporter.sync() }
            case .background: Background.schedule()
            default: break
            }
        }
    }
}

/// The times when iOS lets the app work on its own, next to the wake-ups of HealthKit.
enum Background {
    private static let bundle = Bundle.main.bundleIdentifier ?? "sillage"
    private static let refresh = bundle + ".refresh", history = bundle + ".history"

    static func register() {
        for id in [refresh, history] {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
                let task = Box(task)
                MainActor.assumeIsolated {
                    let work = Task {
                        await Exporter.shared.sync(history: id == history)
                        schedule()
                        task.value.setTaskCompleted(success: !Task.isCancelled)
                    }
                    task.value.expirationHandler = {
                        Task { @MainActor in Exporter.shared.stop() }
                        work.cancel()
                    }
                }
            }
        }
    }

    private struct Box: @unchecked Sendable {
        let value: BGTask
        init(_ value: BGTask) { self.value = value }
    }

    @MainActor static func schedule() {
        let soon = BGAppRefreshTaskRequest(identifier: refresh)
        // After a run that found the phone locked, soon: the data of a workout wait for it.
        soon.earliestBeginDate = .now.addingTimeInterval(Exporter.shared.problem == .locked ? 10 * 60 : 3 * 3600)
        try? BGTaskScheduler.shared.submit(soon)
        guard !Exporter.shared.isPastDone else { return }
        let long = BGProcessingTaskRequest(identifier: history)
        long.requiresExternalPower = true
        try? BGTaskScheduler.shared.submit(long)
    }
}
