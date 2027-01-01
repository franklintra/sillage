/// The SF Symbol of a sport, by the raw value of `HKWorkoutActivityType`.
enum SportSymbol {
    static func name(activity: Int) -> String {
        switch activity {
        case 37: "figure.run"
        case 52: "figure.walk"
        case 24: "figure.hiking"
        case 13, 74: "figure.outdoor.cycle"
        case 46: "figure.pool.swim"
        case 4, 34, 43, 47, 48, 79: "figure.tennis"
        case 61: "figure.skiing.downhill"
        case 60: "figure.skiing.crosscountry"
        case 67: "figure.snowboarding"
        case 11, 20, 50, 59, 63, 73: "figure.strengthtraining.traditional"
        case 57, 62, 66: "figure.yoga"
        case 16: "figure.elliptical"
        case 35: "figure.rower"
        case 44, 68: "figure.stairs"
        case 9: "figure.climbing"
        case 77, 78: "figure.dance"
        default: "figure.mixed.cardio"
        }
    }
}
