/// The FIT sport of a HealthKit activity, and its name in file names.
public struct Sport: Sendable, Equatable {
    public let sport: UInt8
    public let subSport: UInt8
    public let label: String

    init(_ sport: UInt8, _ subSport: UInt8 = 0, _ label: String) {
        (self.sport, self.subSport, self.label) = (sport, subSport, label)
    }

    var isRunning: Bool { sport == 1 }
    var isSwimming: Bool { sport == 5 }
    /// Sports on foot: a step is half a cycle.
    var isOnFoot: Bool { [1, 11, 17].contains(sport) }
    /// Metres between two automatic laps, for the sports that are read by the kilometre.
    var autoLap: Double? { isOnFoot ? 1000 : (sport == 2 ? 5000 : nil) }

    /// `activity` is the raw value of `HKWorkoutActivityType`.
    public init(activity: Int, indoor: Bool = false, openWater: Bool = false, pool: Bool = false) {
        switch activity {
        case 37: self = indoor ? Sport(1, 1, "Indoor Running") : Sport(1, 0, "Running")
        case 52: self = indoor ? Sport(11, 27, "Indoor Walking") : Sport(11, 0, "Walking")
        case 24: self = Sport(17, 0, "Hiking")
        case 13: self = indoor ? Sport(2, 6, "Indoor Cycling") : Sport(2, 0, "Cycling")
        case 74: self = Sport(2, 12, "Hand Cycling")
        case 46: self = openWater ? Sport(5, 18, "Open Water Swimming") : Sport(5, pool ? 17 : 0, "Swimming")
        case 48: self = Sport(8, 0, "Tennis")
        case 79: self = Sport(64, 84, "Pickleball")
        case 43: self = Sport(64, 94, "Squash")
        case 34: self = Sport(64, 95, "Racquetball")
        case 4: self = Sport(64, 77, "Badminton")
        case 47: self = Sport(64, 97, "Table Tennis")
        case 61: self = Sport(13, 0, "Downhill Skiing")
        case 60: self = Sport(12, 0, "Cross Country Skiing")
        case 67: self = Sport(14, 0, "Snowboarding")
        case 50: self = Sport(10, 20, "Strength Training")
        case 20: self = Sport(10, 20, "Functional Strength Training")
        case 59: self = Sport(10, 20, "Core Training")
        case 57: self = Sport(10, 43, "Yoga")
        case 66: self = Sport(4, 44, "Pilates")
        case 62: self = Sport(10, 19, "Flexibility")
        case 63: self = Sport(62, 70, "HIIT")
        case 11: self = Sport(10, 26, "Cross Training")
        case 73: self = Sport(10, 26, "Mixed Cardio")
        case 16: self = Sport(4, 15, "Elliptical")
        case 35: self = indoor ? Sport(4, 14, "Indoor Rowing") : Sport(15, 0, "Rowing")
        case 44, 68: self = Sport(4, 16, "Stairs")
        case 64: self = Sport(84, 0, "Jump Rope")
        case 77: self = Sport(83, 0, "Cardio Dance")
        case 78: self = Sport(83, 0, "Social Dance")
        case 6: self = Sport(6, 0, "Basketball")
        case 41: self = Sport(7, 0, "Soccer")
        case 1: self = Sport(9, 0, "American Football")
        case 8: self = Sport(47, 0, "Boxing")
        case 9: self = Sport(31, 0, "Climbing")
        case 21: self = Sport(25, 0, "Golf")
        case 17: self = Sport(27, 0, "Horseback Riding")
        case 31: self = Sport(19, 0, "Paddling")
        case 38: self = Sport(32, 0, "Sailing")
        case 39: self = Sport(33, 0, "Skating")
        case 45: self = Sport(38, 0, "Surfing")
        case 55: self = Sport(0, 0, "Water Sports")
        case 82: self = Sport(18, 0, "Multisport")
        default: self = Sport(0, 0, "Other")
        }
    }
}
