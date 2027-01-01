import SwiftUI

struct RootView: View {
    @Environment(Exporter.self) private var exporter

    var body: some View {
        if exporter.asked {
            TabView {
                Tab("Overview", systemImage: "chart.line.uptrend.xyaxis") { DashboardView() }
                Tab("Workouts", systemImage: "figure.run") { WorkoutsView() }
                Tab("Export", systemImage: "square.and.arrow.up") { ExportView() }
                Tab("Sync", systemImage: "arrow.triangle.2.circlepath.icloud") { HomeView() }
            }
            .tabViewStyle(.sidebarAdaptable)
        } else {
            HomeView()
        }
    }
}
