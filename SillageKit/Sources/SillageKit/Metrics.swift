import Foundation

/// A quantity of Apple Health and how it is written: the name and unit in the files, and the
/// HealthKit unit it is read in. `factor` turns HealthKit's 0 to 1 into percent.
public struct Metric: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable { case sum, reading }
    public let identifier: String
    public let name: String
    public let healthUnit: String
    public let unit: String
    public let kind: Kind
    public let factor: Double
    public var id: String { name }

    init(_ identifier: String, _ name: String, _ healthUnit: String, _ kind: Kind = .reading,
         unit: String? = nil, factor: Double = 1) {
        self.identifier = "HKQuantityTypeIdentifier" + identifier
        (self.name, self.healthUnit, self.kind, self.factor) = (name, healthUnit, kind, factor)
        self.unit = unit ?? healthUnit
    }

    private static func percent(_ identifier: String, _ name: String) -> Metric {
        Metric(identifier, name, "%", factor: 100)
    }

    private static func food(_ identifier: String, _ name: String, _ unit: String) -> Metric {
        Metric("Dietary" + identifier, name, unit, .sum, unit: unit == "mcg" ? "µg" : unit)
    }

    /// Every quantity. A type that the system does not know is skipped when the app reads.
    public static let quantities: [Metric] = [
        // Heart and breath
        Metric("HeartRate", "heart_rate", "count/min"),
        Metric("RestingHeartRate", "resting_heart_rate", "count/min"),
        Metric("WalkingHeartRateAverage", "walking_heart_rate_average", "count/min"),
        Metric("HeartRateVariabilitySDNN", "heart_rate_variability", "ms"),
        Metric("HeartRateRecoveryOneMinute", "cardio_recovery", "count/min"),
        percent("AtrialFibrillationBurden", "atrial_fibrillation_burden"),
        Metric("VO2Max", "vo2_max", "ml/kg*min", unit: "ml/(kg·min)"),
        percent("OxygenSaturation", "blood_oxygen_saturation"),
        percent("PeripheralPerfusionIndex", "peripheral_perfusion_index"),
        Metric("RespiratoryRate", "respiratory_rate", "count/min"),
        Metric("AppleSleepingBreathingDisturbances", "breathing_disturbances", "count"),
        Metric("BloodPressureSystolic", "blood_pressure_systolic", "mmHg"),
        Metric("BloodPressureDiastolic", "blood_pressure_diastolic", "mmHg"),
        Metric("ForcedVitalCapacity", "forced_vital_capacity", "L"),
        Metric("ForcedExpiratoryVolume1", "forced_expiratory_volume_1", "L"),
        Metric("PeakExpiratoryFlowRate", "peak_expiratory_flow_rate", "L/min"),
        Metric("InhalerUsage", "inhaler_usage", "count", .sum),
        // Activity
        Metric("StepCount", "step_count", "count", .sum),
        Metric("DistanceWalkingRunning", "walking_running_distance", "km", .sum),
        Metric("DistanceCycling", "cycling_distance", "km", .sum),
        Metric("DistanceSwimming", "swimming_distance", "m", .sum),
        Metric("DistanceWheelchair", "wheelchair_distance", "km", .sum),
        Metric("DistanceDownhillSnowSports", "distance_downhill_snow_sports", "km", .sum),
        Metric("DistanceCrossCountrySkiing", "distance_cross_country_skiing", "km", .sum),
        Metric("DistancePaddleSports", "distance_paddle_sports", "km", .sum),
        Metric("DistanceRowing", "distance_rowing", "km", .sum),
        Metric("DistanceSkatingSports", "distance_skating_sports", "km", .sum),
        Metric("FlightsClimbed", "flights_climbed", "count", .sum),
        Metric("PushCount", "push_count", "count", .sum),
        Metric("SwimmingStrokeCount", "swimming_stroke_count", "count", .sum),
        Metric("ActiveEnergyBurned", "active_energy", "kcal", .sum),
        Metric("BasalEnergyBurned", "basal_energy_burned", "kcal", .sum),
        Metric("AppleExerciseTime", "apple_exercise_time", "min", .sum),
        Metric("AppleMoveTime", "apple_move_time", "min", .sum),
        Metric("AppleStandTime", "apple_stand_time", "min", .sum),
        Metric("PhysicalEffort", "physical_effort", "kcal/hr*kg", unit: "kcal/hr·kg"),
        Metric("WorkoutEffortScore", "workout_effort_score", "appleEffortScore"),
        Metric("EstimatedWorkoutEffortScore", "estimated_workout_effort_score", "appleEffortScore"),
        Metric("TimeInDaylight", "time_in_daylight", "min", .sum),
        // Gait and sport
        Metric("WalkingSpeed", "walking_speed", "km/hr"),
        Metric("WalkingStepLength", "walking_step_length", "cm"),
        percent("WalkingAsymmetryPercentage", "walking_asymmetry_percentage"),
        percent("WalkingDoubleSupportPercentage", "walking_double_support_percentage"),
        percent("AppleWalkingSteadiness", "walking_steadiness"),
        Metric("SixMinuteWalkTestDistance", "six_minute_walking_test_distance", "m"),
        Metric("StairAscentSpeed", "stair_speed_up", "m/s"),
        Metric("StairDescentSpeed", "stair_speed_down", "m/s"),
        Metric("RunningSpeed", "running_speed", "km/hr"),
        Metric("RunningPower", "running_power", "W"),
        Metric("RunningStrideLength", "running_stride_length", "m"),
        Metric("RunningGroundContactTime", "running_ground_contact_time", "ms"),
        Metric("RunningVerticalOscillation", "running_vertical_oscillation", "cm"),
        Metric("CyclingSpeed", "cycling_speed", "km/hr"),
        Metric("CyclingPower", "cycling_power", "W"),
        Metric("CyclingCadence", "cycling_cadence", "count/min"),
        Metric("CyclingFunctionalThresholdPower", "cycling_functional_threshold_power", "W"),
        Metric("RowingSpeed", "rowing_speed", "km/hr"),
        Metric("PaddleSportsSpeed", "paddle_sports_speed", "km/hr"),
        Metric("CrossCountrySkiingSpeed", "cross_country_skiing_speed", "km/hr"),
        Metric("UnderwaterDepth", "underwater_depth", "m"),
        Metric("WaterTemperature", "underwater_temperature", "degC"),
        // Body
        Metric("BodyMass", "weight_body_mass", "kg"),
        Metric("BodyMassIndex", "body_mass_index", "count"),
        percent("BodyFatPercentage", "body_fat_percentage"),
        Metric("LeanBodyMass", "lean_body_mass", "kg"),
        Metric("Height", "height", "cm"),
        Metric("WaistCircumference", "waist_circumference", "cm"),
        Metric("BodyTemperature", "body_temperature", "degC"),
        Metric("BasalBodyTemperature", "basal_body_temperature", "degC"),
        Metric("AppleSleepingWristTemperature", "apple_sleeping_wrist_temperature", "degC"),
        Metric("ElectrodermalActivity", "electrodermal_activity", "mcS", unit: "µS"),
        Metric("BloodGlucose", "blood_glucose", "mg/dL"),
        Metric("InsulinDelivery", "insulin_delivery", "IU", .sum),
        percent("BloodAlcoholContent", "blood_alcohol_content"),
        Metric("NumberOfAlcoholicBeverages", "alcohol_consumption", "count", .sum),
        Metric("NumberOfTimesFallen", "number_of_times_fallen", "count", .sum),
        // Surroundings
        Metric("EnvironmentalAudioExposure", "environmental_audio_exposure", "dBASPL"),
        Metric("HeadphoneAudioExposure", "headphone_audio_exposure", "dBASPL"),
        Metric("EnvironmentalSoundReduction", "environmental_sound_reduction", "dBASPL"),
        Metric("UVExposure", "uv_exposure", "count"),
        // Food
        food("EnergyConsumed", "dietary_energy", "kcal"), food("Water", "dietary_water", "mL"),
        food("Protein", "protein", "g"), food("Carbohydrates", "carbohydrates", "g"), food("Sugar", "dietary_sugar", "g"),
        food("Fiber", "fiber", "g"), food("FatTotal", "total_fat", "g"), food("FatSaturated", "saturated_fat", "g"),
        food("FatMonounsaturated", "monounsaturated_fat", "g"), food("FatPolyunsaturated", "polyunsaturated_fat", "g"),
        food("Cholesterol", "cholesterol", "mg"), food("Caffeine", "caffeine", "mg"), food("Sodium", "sodium", "mg"),
        food("Potassium", "potassium", "mg"), food("Calcium", "calcium", "mg"), food("Chloride", "chloride", "mg"),
        food("Iron", "iron", "mg"), food("Magnesium", "magnesium", "mg"), food("Manganese", "manganese", "mg"),
        food("Phosphorus", "phosphorus", "mg"), food("Zinc", "zinc", "mg"), food("Copper", "copper", "mg"),
        food("Chromium", "chromium", "mcg"), food("Iodine", "iodine", "mcg"), food("Molybdenum", "molybdenum", "mcg"),
        food("Selenium", "selenium", "mcg"), food("Biotin", "biotin", "mcg"), food("Folate", "folate", "mcg"),
        food("Niacin", "niacin", "mg"), food("PantothenicAcid", "pantothenic_acid", "mg"), food("Riboflavin", "riboflavin", "mg"),
        food("Thiamin", "thiamin", "mg"), food("VitaminA", "vitamin_a", "mcg"), food("VitaminB6", "vitamin_b6", "mg"),
        food("VitaminB12", "vitamin_b12", "mcg"), food("VitaminC", "vitamin_c", "mg"), food("VitaminD", "vitamin_d", "mcg"),
        food("VitaminE", "vitamin_e", "mg"), food("VitaminK", "vitamin_k", "mcg"),
    ]
}

/// An event of Apple Health that has a duration or a level instead of an amount.
public struct EventKind: Sendable, Hashable, Identifiable {
    public let identifier: String
    public let name: String
    public var id: String { name }

    init(_ identifier: String, _ name: String) {
        (self.identifier, self.name) = ("HKCategoryTypeIdentifier" + identifier, name)
    }

    public static let sleep = EventKind("SleepAnalysis", "sleep_analysis")

    public static let all: [EventKind] = [
        sleep,
        EventKind("AppleStandHour", "apple_stand_hour"), EventKind("MindfulSession", "mindful_minutes"),
        EventKind("HandwashingEvent", "handwashing"), EventKind("ToothbrushingEvent", "toothbrushing"),
        EventKind("HighHeartRateEvent", "high_heart_rate_event"), EventKind("LowHeartRateEvent", "low_heart_rate_event"),
        EventKind("IrregularHeartRhythmEvent", "irregular_heart_rhythm_event"),
        EventKind("LowCardioFitnessEvent", "low_cardio_fitness_event"),
        EventKind("SleepApneaEvent", "sleep_apnea_event"),
        EventKind("AppleWalkingSteadinessEvent", "walking_steadiness_event"),
        EventKind("AudioExposureEvent", "environmental_audio_exposure_event"),
        EventKind("HeadphoneAudioExposureEvent", "headphone_audio_exposure_event"),
        EventKind("SexualActivity", "sexual_activity"),
    ] + symptoms.map { EventKind($0.0, $0.1) }

    private static let symptoms = [
        ("AbdominalCramps", "abdominal_cramps"), ("Acne", "acne"), ("AppetiteChanges", "appetite_changes"),
        ("BladderIncontinence", "bladder_incontinence"), ("Bloating", "bloating"), ("BreastPain", "breast_pain"),
        ("ChestTightnessOrPain", "chest_tightness_or_pain"), ("Chills", "chills"), ("Constipation", "constipation"),
        ("Coughing", "coughing"), ("Diarrhea", "diarrhea"), ("Dizziness", "dizziness"), ("DrySkin", "dry_skin"),
        ("Fainting", "fainting"), ("Fatigue", "fatigue"), ("Fever", "fever"), ("GeneralizedBodyAche", "generalized_body_ache"),
        ("HairLoss", "hair_loss"), ("Headache", "headache"), ("Heartburn", "heartburn"), ("HotFlashes", "hot_flashes"),
        ("LossOfSmell", "loss_of_smell"), ("LossOfTaste", "loss_of_taste"), ("LowerBackPain", "lower_back_pain"),
        ("MemoryLapse", "memory_lapse"), ("MoodChanges", "mood_changes"), ("Nausea", "nausea"), ("NightSweats", "night_sweats"),
        ("PelvicPain", "pelvic_pain"), ("RapidPoundingOrFlutteringHeartbeat", "rapid_pounding_or_fluttering_heartbeat"),
        ("RunnyNose", "runny_nose"), ("ShortnessOfBreath", "shortness_of_breath"), ("SinusCongestion", "sinus_congestion"),
        ("SkippedHeartbeat", "skipped_heartbeat"), ("SleepChanges", "sleep_changes"), ("SoreThroat", "sore_throat"),
        ("VaginalDryness", "vaginal_dryness"), ("Vomiting", "vomiting"), ("Wheezing", "wheezing"),
    ]
}

/// One line of a daily file.
public struct Entry: Codable, Sendable, Equatable {
    public var date: String
    public var end: String?
    public var qty: Double?
    public var value: String?
    public var source: String

    public init(date: Date, end: Date? = nil, qty: Double? = nil, value: String? = nil, source: String, zone: TimeZone) {
        self.date = Stamp.full(date, zone)
        self.end = end.flatMap { $0 > date ? Stamp.full($0, zone) : nil }
        self.qty = qty.map { ($0 * 1e6).rounded() / 1e6 }
        (self.value, self.source) = (value, source)
    }
}

/// The measures of one local day, in the layout of the daily JSON of Health Auto Export, so that a
/// program written for it reads these files too. `end` and `value` are additions.
public struct DayFile: Codable, Sendable, Equatable {
    public struct Series: Codable, Sendable, Equatable {
        public var name: String
        public var units: String
        public var data: [Entry]
        public init(name: String, units: String, data: [Entry]) { (self.name, self.units, self.data) = (name, units, data) }
    }
    public struct Content: Codable, Sendable, Equatable { public var metrics: [Series] }

    public var data: Content

    public init(_ series: [Series]) {
        data = Content(metrics: series.filter { !$0.data.isEmpty }.sorted { $0.name < $1.name }.map { series in
            var series = series
            series.data.sort { ($0.date, $0.source, $0.value ?? "", $0.qty ?? 0) < ($1.date, $1.source, $1.value ?? "", $1.qty ?? 0) }
            return series
        })
    }

    public var isEmpty: Bool { data.metrics.isEmpty }

    /// The same measures always give the same bytes, so an unchanged day is not written again.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

/// The names of `HKCategoryValueSleepAnalysis`, by raw value.
public enum SleepStage {
    private static let names = ["in_bed", "asleep", "awake", "core", "deep", "rem"]
    public static func name(_ value: Int) -> String { names.indices.contains(value) ? names[value] : "unknown" }
}
