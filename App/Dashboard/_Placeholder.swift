import Observation

/// Stands in for App/Workouts/HeartSettings.swift, which replaces this file.
@MainActor @Observable
final class HeartSettings {
    static let shared = HeartSettings()
    var maximum: Double = 190
    var resting: Double = 60
}
