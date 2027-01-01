import HealthKit
import SillageKit
import SwiftUI

/// How a sport looks and is called in the app.
enum SportStyle {
    /// `Sport.label` in the language of the person.
    static func name(_ label: String) -> String { String(localized: String.LocalizationValue(label)) }

    static func activity(_ raw: Int) -> HKWorkoutActivityType { UInt(exactly: raw).flatMap(HKWorkoutActivityType.init(rawValue:)) ?? .other }

    static func symbol(_ raw: Int, indoor: Bool = false) -> String {
        switch activity(raw) {
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .hiking: "figure.hiking"
        case .cycling: indoor ? "figure.indoor.cycle" : "figure.outdoor.cycle"
        case .handCycling: "figure.hand.cycling"
        case .swimming: "figure.pool.swim"
        case .tennis: "figure.tennis"
        case .pickleball: "figure.pickleball"
        case .squash: "figure.squash"
        case .racquetball: "figure.racquetball"
        case .badminton: "figure.badminton"
        case .tableTennis: "figure.table.tennis"
        case .downhillSkiing: "figure.skiing.downhill"
        case .crossCountrySkiing: "figure.skiing.crosscountry"
        case .snowboarding: "figure.snowboarding"
        case .snowSports: "snowflake"
        case .traditionalStrengthTraining: "figure.strengthtraining.traditional"
        case .functionalStrengthTraining: "figure.strengthtraining.functional"
        case .coreTraining: "figure.core.training"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .barre: "figure.barre"
        case .flexibility: "figure.flexibility"
        case .cooldown: "figure.cooldown"
        case .mindAndBody: "figure.mind.and.body"
        case .taiChi: "figure.taichi"
        case .highIntensityIntervalTraining: "figure.highintensity.intervaltraining"
        case .crossTraining: "figure.cross.training"
        case .elliptical: "figure.elliptical"
        case .rowing: "figure.rower"
        case .stairs: "figure.stairs"
        case .stairClimbing: "figure.stair.stepper"
        case .stepTraining: "figure.step.training"
        case .jumpRope: "figure.jumprope"
        case .cardioDance: "figure.dance"
        case .socialDance: "figure.socialdance"
        case .basketball: "figure.basketball"
        case .volleyball: "figure.volleyball"
        case .handball: "figure.handball"
        case .baseball: "figure.baseball"
        case .softball: "figure.softball"
        case .soccer: "figure.indoor.soccer"
        case .rugby: "figure.rugby"
        case .hockey: "figure.hockey"
        case .cricket: "figure.cricket"
        case .lacrosse: "figure.lacrosse"
        case .americanFootball: "figure.american.football"
        case .australianFootball: "figure.australian.football"
        case .discSports: "figure.disc.sports"
        case .boxing: "figure.boxing"
        case .kickboxing: "figure.kickboxing"
        case .martialArts: "figure.martial.arts"
        case .wrestling: "figure.wrestling"
        case .fencing: "figure.fencing"
        case .gymnastics: "figure.gymnastics"
        case .trackAndField: "figure.track.and.field"
        case .climbing: "figure.climbing"
        case .archery: "figure.archery"
        case .bowling: "figure.bowling"
        case .curling: "figure.curling"
        case .golf: "figure.golf"
        case .fishing: "figure.fishing"
        case .hunting: "figure.hunting"
        case .play, .fitnessGaming: "figure.play"
        case .equestrianSports: "figure.equestrian.sports"
        case .paddleSports: "oar.2.crossed"
        case .sailing: "figure.sailing"
        case .skatingSports: "figure.skating"
        case .surfingSports: "figure.surfing"
        case .waterFitness, .waterSports: "figure.water.fitness"
        case .waterPolo: "figure.waterpolo"
        case .wheelchairWalkPace: "figure.roll"
        case .wheelchairRunPace: "figure.roll.runningpace"
        default: "figure.mixed.cardio"
        }
    }
}

/// The units are metric, like those of the files.
enum WorkoutFormat {
    /// How the speed of a sport is read.
    enum Rate: Sendable {
        case perKilometre, perHundredMetres, speed

        init(activity: Int) {
            self = switch SportStyle.activity(activity) {
            case .running, .walking, .hiking: .perKilometre
            case .swimming: .perHundredMetres
            default: .speed
            }
        }

        var isPace: Bool { self != .speed }

        /// What a chart shows: seconds for a pace, km/h for a speed.
        func value(_ metresPerSecond: Double) -> Double {
            switch self {
            case .perKilometre: 1000 / metresPerSecond
            case .perHundredMetres: 100 / metresPerSecond
            case .speed: metresPerSecond * 3.6
            }
        }

        var unit: String {
            switch self {
            case .perKilometre: "/km"
            case .perHundredMetres: "/100\u{A0}m"
            case .speed: "km/h"
            }
        }

        func text(value: Double) -> String { number(value) + "\u{A0}" + unit }

        private func number(_ value: Double) -> String { isPace ? WorkoutFormat.clock(value) : value.formatted(.number.precision(.fractionLength(1))) }

        /// For a table, whose header has the unit.
        func number(distance: Double, duration: TimeInterval) -> String? { metresPerSecond(distance, duration).map { number(value($0)) } }

        private func metresPerSecond(_ distance: Double?, _ duration: TimeInterval) -> Double? {
            guard let distance, distance > 0, duration > 0, distance / duration > 0.05 else { return nil }
            return distance / duration
        }

        /// nil when nothing moved: a pace would have no end.
        func text(distance: Double?, duration: TimeInterval) -> String? {
            metresPerSecond(distance, duration).map { text(value: value($0)) }
        }
    }

    static func measure<U: Dimension>(_ value: Double, _ unit: U, digits: Int = 0) -> String {
        Measurement(value: value, unit: unit).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(digits))))
    }

    static func whole(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) }

    static func distance(_ metres: Double, swims: Bool = false) -> String {
        swims ? measure(metres, UnitLength.meters) : measure(metres / 1000, UnitLength.kilometers, digits: 2)
    }

    /// `1:02:03` or `42:10`. A `Duration` made from a number without an end stops the app.
    static func clock(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, abs(seconds) < 1e9 else { return "–" }
        let time = Duration.seconds(seconds.rounded())
        return seconds.rounded() >= 3600
            ? time.formatted(.time(pattern: .hourMinuteSecond))
            : time.formatted(.time(pattern: .minuteSecond))
    }

    static func hours(_ seconds: TimeInterval, spoken: Bool = false) -> String {
        guard seconds.isFinite, abs(seconds) < 1e9 else { return "–" }
        return Duration.seconds(seconds.rounded()).formatted(.units(allowed: [.hours, .minutes], width: spoken ? .wide : .narrow))
    }

    static func beats(_ value: Double) -> String {
        let number = whole(value)
        return String(localized: "\(number) bpm")
    }

    /// Steps a minute on foot, turns a minute by bike.
    static func cadence(_ value: Double, onFoot: Bool) -> String {
        let number = whole(value)
        return onFoot ? String(localized: "\(number) steps/min") : String(localized: "\(number) rpm")
    }
}

/// Why Apple Health gave nothing.
enum WorkoutProblem: Equatable {
    case locked, other(String)

    init(_ error: any Error) {
        self = (error as? HKError)?.code == .errorDatabaseInaccessible ? .locked : .other(error.localizedDescription)
    }
}

struct WorkoutProblemView: View {
    let problem: WorkoutProblem
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Apple Health does not answer", systemImage: "heart.slash")
        } description: {
            switch problem {
            case .locked: Text("iOS keeps Apple Health closed while the iPhone is locked. Unlock it, then try again.")
            case .other(let message): Text(verbatim: message)
            }
        } actions: {
            Button("Try again") { Task { await retry() } }.buttonStyle(.bordered)
        }
    }
}
