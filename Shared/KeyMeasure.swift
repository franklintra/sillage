import SwiftUI

/// The measures that the overview and the widgets know by name. The raw value is the name in the files.
enum KeyMeasure: String, CaseIterable, Codable, Sendable, Identifiable {
    case steps = "step_count", activeEnergy = "active_energy", sleep = "sleep_analysis", restingHeartRate = "resting_heart_rate"
    case variability = "heart_rate_variability", vo2Max = "vo2_max", weight = "weight_body_mass", bloodOxygen = "blood_oxygen_saturation"
    case respiratoryRate = "respiratory_rate", walkingDistance = "walking_running_distance"

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .steps: "Steps"
        case .activeEnergy: "Active energy"
        case .sleep: "Sleep"
        case .restingHeartRate: "Resting heart rate"
        case .variability: "Heart rate variability"
        case .vo2Max: "VO2 max"
        case .weight: "Weight"
        case .bloodOxygen: "Blood oxygen"
        case .respiratoryRate: "Breathing rate"
        case .walkingDistance: "Walking and running distance"
        }
    }

    var symbol: String {
        switch self {
        case .steps: "shoeprints.fill"
        case .activeEnergy: "flame.fill"
        case .sleep: "bed.double.fill"
        case .restingHeartRate: "heart.fill"
        case .variability: "waveform.path.ecg"
        case .vo2Max: "bolt.heart.fill"
        case .weight: "scalemass.fill"
        case .bloodOxygen: "drop.fill"
        case .respiratoryRate: "lungs.fill"
        case .walkingDistance: "figure.walk"
        }
    }

    var color: Color {
        switch self {
        case .steps, .walkingDistance: .green
        case .activeEnergy: .orange
        case .sleep: .indigo
        case .restingHeartRate, .variability: .pink
        case .vo2Max: .accentColor
        case .weight: .purple
        case .bloodOxygen, .respiratoryRate: .blue
        }
    }
}

/// How a value is written for a person.
enum MeasureText {
    static func number(_ value: Double, _ name: String) -> String {
        if name == KeyMeasure.sleep.rawValue { return time(hours: value) }
        // The digits that the sensors give: a resting heart rate of 48.3 says no more than 48.
        let whole = ["heart_rate", "resting_heart_rate", "walking_heart_rate_average", "heart_rate_variability", "blood_oxygen_saturation"].contains(name)
        let digits = whole || abs(value) >= 1000 ? 0 : (abs(value) < 1 ? 2 : 1)
        return value.formatted(.number.precision(.fractionLength(0...digits)))
    }

    static func unit(_ unit: String, _ name: String) -> String {
        // Its number already says hours and minutes.
        if name == KeyMeasure.sleep.rawValue { return "" }
        return switch unit {
        case "count", "appleEffortScore", "stage", "event", "valence": ""
        case "count/min":
            if name.contains("heart_rate") || ["cardio_recovery", "electrocardiogram"].contains(name) { String(localized: "bpm") }
            else if name == KeyMeasure.respiratoryRate.rawValue { String(localized: "breaths/min") }
            else { String(localized: "per min") }
        case "degC": "°C"
        case "km/hr": "km/h"
        case "kcal/hr·kg": "kcal/h·kg"
        case "dBASPL": "dB"
        default: unit
        }
    }

    static func full(_ value: Double, unit: String, name: String) -> String {
        let text = Self.unit(unit, name)
        return number(value, name) + (text.isEmpty ? "" : "\u{A0}" + text)
    }

    static func time(hours: Double) -> String {
        Duration.seconds((hours * 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    /// Today, yesterday or the date: a value that is not of today must say so.
    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return String(localized: "Today") }
        if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
        let sameYear = calendar.isDate(date, equalTo: .now, toGranularity: .year)
        return date.formatted(sameYear ? .dateTime.day().month() : .dateTime.day().month().year())
    }
}
