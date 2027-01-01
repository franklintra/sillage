import MapKit
import SwiftUI

/// The route, coloured by speed. A tap opens it on the whole screen.
struct WorkoutMapCard: View {
    let route: WorkoutRoute
    let rate: WorkoutFormat.Rate
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { isOpen = true } label: {
                // The map of the page only shows: its gestures would hold the scroll of the page.
                WorkoutMap(route: route, isInteractive: false)
                    .allowsHitTesting(false)
                    .frame(height: 260)
                    .clipShape(.rect(cornerRadius: 16))
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.footnote.bold()).padding(8).background(.regularMaterial, in: .circle).padding(8)
                    }
                    .contentShape(.rect(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Map of the route")
            .accessibilityHint("Opens the map on the whole screen")
            WorkoutMapLegend(route: route, rate: rate)
        }
        .fullScreenCover(isPresented: $isOpen) {
            NavigationStack {
                WorkoutMap(route: route, isInteractive: true)
                    .safeAreaInset(edge: .bottom) {
                        if route.speeds != nil {
                            WorkoutMapLegend(route: route, rate: rate)
                                .frame(maxWidth: 400).padding(12).background(.regularMaterial, in: .rect(cornerRadius: 16)).padding()
                        }
                    }
                    .navigationTitle("Route")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { isOpen = false } } }
            }
        }
    }
}

private struct WorkoutMap: View {
    let route: WorkoutRoute
    let isInteractive: Bool

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: isInteractive ? .all : []) {
            ForEach(route.pieces) { piece in
                MapPolyline(coordinates: piece.places)
                    .stroke(WorkoutRoute.colors[piece.level], style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            Annotation(coordinate: route.start) { dot("play.fill", .green) } label: { Text("Start") }
            Annotation(coordinate: route.end) { dot("flag.fill", .red) } label: { Text("Finish") }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .mapControls { if isInteractive { MapCompass(); MapScaleView() } }
    }

    private func dot(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).font(.caption2.bold()).foregroundStyle(.white)
            .padding(5).background(color, in: .circle).overlay { Circle().stroke(.white, lineWidth: 1.5) }
    }
}

private struct WorkoutMapLegend: View {
    let route: WorkoutRoute
    let rate: WorkoutFormat.Rate

    var body: some View {
        if let speeds = route.speeds {
            HStack(spacing: 8) {
                Text(verbatim: text(speeds.lowerBound))
                HStack(spacing: 0) { ForEach(WorkoutRoute.colors.indices, id: \.self) { WorkoutRoute.colors[$0] } }
                    .frame(height: 6).clipShape(.capsule).accessibilityHidden(true)
                Text(verbatim: text(speeds.upperBound))
            }
            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Speed on the map")
            .accessibilityValue(Text(verbatim: "\(text(speeds.lowerBound)) – \(text(speeds.upperBound))"))
        }
    }

    /// A pace has no value at a stop, where the speed still has one.
    private func text(_ speed: Double) -> String {
        rate.isPace && speed < 0.3 ? WorkoutFormat.Rate.speed.text(value: speed * 3.6) : rate.text(value: rate.value(speed))
    }
}
