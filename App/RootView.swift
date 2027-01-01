import SwiftUI

extension ShapeStyle where Self == Color {
    /// Behind white text. The accent of the dark mode is too light for it.
    static var deepAccent: Color { Color(red: 0.043, green: 0.431, blue: 0.549) }
}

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
