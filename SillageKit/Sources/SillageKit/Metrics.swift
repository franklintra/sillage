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

/// An event of Apple Health: something with a duration, a level or a result instead of an amount.
public struct EventKind: Sendable, Hashable, Identifiable {
    public let identifier: String
    public let name: String
    /// What the values of HealthKit mean, by number. An empty word is a number that HealthKit does not use.
    private let words: [String]
    public var id: String { name }

    private init(_ identifier: String, _ name: String, _ words: [String] = []) {
        (self.identifier, self.name, self.words) = ("HKCategoryTypeIdentifier" + identifier, name, words)
    }

    /// The kinds that HealthKit keeps in a class of their own.
    private init(own identifier: String, _ name: String, _ words: [String]) {
        (self.identifier, self.name, self.words) = (identifier, name, words)
    }

    /// The word for a value ("deep", "mild"). nil when the kind has no levels.
    public func text(_ value: Int) -> String? {
        words.indices.contains(value) && !words[value].isEmpty ? words[value] : nil
    }

    /// Apple Health also keeps that something was not there: an hour without standing, "no headache".
    public func isAbsence(_ value: Int) -> Bool {
        ["idle", "not_present", "no_change", "none"].contains(text(value))
    }

    /// As Apple Health has it, an event counts as hours. An electrocardiogram and a state of mind are readings.
    public var isSum: Bool { self != .electrocardiogram && self != .stateOfMind }
    /// The unit of every reading in a report.
    public var unit: String { self == .electrocardiogram ? "count/min" : self == .stateOfMind ? "valence" : "h" }
    /// What counts by its time, also over a day or a month.
    public var isTimed: Bool { ["sleep_analysis", "apple_stand_hour", "mindful_minutes", "handwashing", "toothbrushing"].contains(name) }
    /// What counts as entries over a day or a month: a symptom of one moment has no hours, and the average heart rate
    /// of two electrocardiograms says nothing.
    public var isCounted: Bool { !isTimed && self != .stateOfMind }
    /// The unit in the daily files.
    public var dayUnit: String { self == .sleep ? "stage" : isSum ? "event" : unit }

    public static let sleep = EventKind("SleepAnalysis", "sleep_analysis", SleepStage.names)
    /// Its reading is the average heart rate.
    public static let electrocardiogram = EventKind(own: "HKElectrocardiogram", "electrocardiogram", [
        "not_set", "sinus_rhythm", "atrial_fibrillation", "inconclusive_low_heart_rate", "inconclusive_high_heart_rate",
        "inconclusive_poor_reading", "inconclusive_other",
    ])
    /// Its reading is the valence, from -1 (very unpleasant) to 1 (very pleasant).
    public static let stateOfMind = EventKind(own: "HKStateOfMind", "state_of_mind", ["", "momentary_emotion", "daily_mood"])
    public static let menstrualFlow = EventKind("MenstrualFlow", "menstrual_flow", bleeding)

    public static let all: [EventKind] = [
        sleep, electrocardiogram, stateOfMind,
        EventKind("AppleStandHour", "apple_stand_hour", ["stood", "idle"]), EventKind("MindfulSession", "mindful_minutes"),
        EventKind("HandwashingEvent", "handwashing"), EventKind("ToothbrushingEvent", "toothbrushing"),
        EventKind("HighHeartRateEvent", "high_heart_rate_event"), EventKind("LowHeartRateEvent", "low_heart_rate_event"),
        EventKind("IrregularHeartRhythmEvent", "irregular_heart_rhythm_event"),
        EventKind("LowCardioFitnessEvent", "low_cardio_fitness_event"),
        EventKind("SleepApneaEvent", "sleep_apnea_event"),
        EventKind("AppleWalkingSteadinessEvent", "walking_steadiness_event", ["", "low", "very_low", "repeated_low", "repeated_very_low"]),
        EventKind("AudioExposureEvent", "environmental_audio_exposure_event"),
        EventKind("HeadphoneAudioExposureEvent", "headphone_audio_exposure_event"),
        EventKind("SexualActivity", "sexual_activity"),
        // Cycle and pregnancy
        menstrualFlow,
        EventKind("IntermenstrualBleeding", "intermenstrual_bleeding"),
        EventKind("PersistentIntermenstrualBleeding", "persistent_intermenstrual_bleeding"),
        EventKind("ProlongedMenstrualPeriods", "prolonged_menstrual_periods"),
        EventKind("IrregularMenstrualCycles", "irregular_menstrual_cycles"),
        EventKind("InfrequentMenstrualCycles", "infrequent_menstrual_cycles"),
        EventKind("CervicalMucusQuality", "cervical_mucus_quality", ["", "dry", "sticky", "creamy", "watery", "egg_white"]),
        EventKind("OvulationTestResult", "ovulation_test_result", ["", "negative", "luteinizing_hormone_surge", "indeterminate", "estrogen_surge"]),
        EventKind("ProgesteroneTestResult", "progesterone_test_result", result),
        EventKind("PregnancyTestResult", "pregnancy_test_result", result),
        EventKind("Contraceptive", "contraceptive", [
            "", "unspecified", "implant", "injection", "intrauterine_device", "intravaginal_ring", "oral", "patch",
        ]),
        EventKind("Pregnancy", "pregnancy"), EventKind("Lactation", "lactation"),
        EventKind("BleedingDuringPregnancy", "bleeding_during_pregnancy", bleeding),
        EventKind("BleedingAfterPregnancy", "bleeding_after_pregnancy", bleeding),
        EventKind("BleedingAfterMenopause", "bleeding_after_menopause", bleeding),
        EventKind("MenopausalState", "menopausal_state", ["", "menopause", "perimenopause", "none"]),
        // Symptoms that are not a matter of degree
        EventKind("AppetiteChanges", "appetite_changes", ["unspecified", "no_change", "decreased", "increased"]),
        EventKind("MoodChanges", "mood_changes", presence), EventKind("SleepChanges", "sleep_changes", presence),
    ] + symptoms.map { EventKind($0.0, $0.1, ["unspecified", "not_present", "mild", "moderate", "severe"]) }

    private static let bleeding = ["", "unspecified", "light", "medium", "heavy", "none"]
    private static let result = ["", "negative", "positive", "indeterminate"]
    private static let presence = ["present", "not_present"]

    private static let symptoms = [
        ("AbdominalCramps", "abdominal_cramps"), ("Acne", "acne"),
        ("BladderIncontinence", "bladder_incontinence"), ("Bloating", "bloating"), ("BreastPain", "breast_pain"),
        ("ChestTightnessOrPain", "chest_tightness_or_pain"), ("Chills", "chills"), ("Constipation", "constipation"),
        ("Coughing", "coughing"), ("Diarrhea", "diarrhea"), ("Dizziness", "dizziness"), ("DrySkin", "dry_skin"),
        ("Fainting", "fainting"), ("Fatigue", "fatigue"), ("Fever", "fever"), ("GeneralizedBodyAche", "generalized_body_ache"),
        ("HairLoss", "hair_loss"), ("Headache", "headache"), ("Heartburn", "heartburn"), ("HotFlashes", "hot_flashes"),
        ("LossOfSmell", "loss_of_smell"), ("LossOfTaste", "loss_of_taste"), ("LowerBackPain", "lower_back_pain"),
        ("MemoryLapse", "memory_lapse"), ("Nausea", "nausea"), ("NightSweats", "night_sweats"),
        ("PelvicPain", "pelvic_pain"), ("RapidPoundingOrFlutteringHeartbeat", "rapid_pounding_or_fluttering_heartbeat"),
        ("RunnyNose", "runny_nose"), ("ShortnessOfBreath", "shortness_of_breath"), ("SinusCongestion", "sinus_congestion"),
        ("SkippedHeartbeat", "skipped_heartbeat"), ("SoreThroat", "sore_throat"),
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
    /// Of a state of mind: what it felt like, and what it was about.
    public var labels: [String]?
    public var associations: [String]?
    /// Of a menstrual flow: true on the first day of a cycle.
    public var cycleStart: Bool?

    enum CodingKeys: String, CodingKey { case date, end, qty, value, source, labels, associations, cycleStart = "cycle_start" }

    public init(date: Date, end: Date? = nil, qty: Double? = nil, value: String? = nil, source: String, zone: TimeZone) {
        self.date = Stamp.full(date, zone)
        self.end = end.flatMap { $0 > date ? Stamp.full($0, zone) : nil }
        self.qty = qty.map { ($0 * 1e6).rounded() / 1e6 }
        (self.value, self.source) = (value, source)
    }
}

/// The words of `HKStateOfMind`, by raw value less one.
public enum MindWord {
    public static func label(_ value: Int) -> String { word(labels, value) }
    public static func association(_ value: Int) -> String { word(associations, value) }

    private static func word(_ words: [String], _ value: Int) -> String {
        words.indices.contains(value - 1) ? words[value - 1] : String(value)
    }

    private static let labels = [
        "amazed", "amused", "angry", "anxious", "ashamed", "brave", "calm", "content", "disappointed", "discouraged", "disgusted",
        "embarrassed", "excited", "frustrated", "grateful", "guilty", "happy", "hopeless", "irritated", "jealous", "joyful", "lonely",
        "passionate", "peaceful", "proud", "relieved", "sad", "scared", "stressed", "surprised", "worried", "annoyed", "confident",
        "drained", "hopeful", "indifferent", "overwhelmed", "satisfied",
    ]
    private static let associations = [
        "community", "current_events", "dating", "education", "family", "fitness", "friends", "health", "hobbies", "identity", "money",
        "partner", "self_care", "spirituality", "tasks", "travel", "work", "weather",
    ]
}

/// One electrocardiogram, with its curve: a file of its own.
public struct ElectrocardiogramFile: Codable, Sendable, Equatable {
    public var date: String
    public var end: String?
    public var classification: String
    public var averageHeartRate: Double?
    /// `not_set`, `none` or `present`.
    public var symptoms: String
    /// Readings a second.
    public var samplingFrequency: Double?
    public var units = "µV"
    /// In order, one every 1 / `samplingFrequency` seconds. null where the Watch gave none.
    public var voltages: [Double?]
    public var source: String
    /// Not in the file.
    public private(set) var fileName = ""

    enum CodingKeys: String, CodingKey {
        case date, end, classification, symptoms, units, voltages, source
        case averageHeartRate = "average_heart_rate", samplingFrequency = "sampling_frequency"
    }

    public init(start: Date, end: Date, classification: Int, averageHeartRate: Double?, symptoms: Int, samplingFrequency: Double?,
                voltages: [Double?], source: String, zone: TimeZone) {
        (date, self.end) = (Stamp.full(start, zone), end > start ? Stamp.full(end, zone) : nil)
        self.classification = EventKind.electrocardiogram.text(classification) ?? "unrecognized"
        self.symptoms = symptoms == 1 ? "none" : symptoms == 2 ? "present" : "not_set"
        (self.averageHeartRate, self.samplingFrequency) = (averageHeartRate, samplingFrequency)
        self.voltages = voltages.map { $0.map { ($0 * 1000).rounded() / 1000 } }
        (self.source, fileName) = (source, Stamp.fileName(start, zone) + ".json")
    }

    public func encoded() throws -> Data { try DayFile.encoder.encode(self) }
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

    /// With the measures of `other` that this day lacks. What is here stays as it is.
    public func adding(_ other: DayFile) -> DayFile {
        let known = Set(data.metrics.map(\.name))
        var day = self
        day.data.metrics = (data.metrics + other.data.metrics.filter { !known.contains($0.name) }).sorted { $0.name < $1.name }
        return day
    }

    /// The same measures always give the same bytes, so an unchanged day is not written again.
    public func encoded() throws -> Data {
        try Self.encoder.encode(self)
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

/// The names of `HKCategoryValueSleepAnalysis`, by raw value.
public enum SleepStage {
    static let names = ["in_bed", "asleep", "awake", "core", "deep", "rem"]
    public static func name(_ value: Int) -> String { names.indices.contains(value) ? names[value] : "unknown" }
}

/// Time asleep, from what several devices wrote about the same nights.
public enum SleepTime {
    /// One sample of sleep. `stage` is a name of `SleepStage`.
    public struct Stretch: Sendable, Equatable {
        public var start: Date
        public var end: Date
        public var stage: String
        public var source: String
        public init(_ start: Date, _ end: Date, stage: String, source: String) {
            (self.start, self.end, self.stage, self.source) = (start, end, stage, source)
        }
    }

    public struct Night: Sendable, Equatable {
        /// Apart from each other and in order: their sum is the time asleep.
        public var asleep: [DateInterval]
        public var end: Date
        /// When each stage was: deep, core, rem, asleep (no stage known) and awake. Without awake, they add up to `asleep`.
        public var spans: [String: [DateInterval]]
        /// Hours by stage.
        public var stages: [String: Double] { spans.mapValues { SleepTime.length($0) / 3600 } }
        public var hours: Double { SleepTime.length(asleep) / 3600 }
    }

    /// Where two stages of one source overlap, the first of this list counts.
    private static let stages = ["deep", "rem", "core"]
    /// A longer time awake ends the night: what follows is a nap or the next night.
    private static let pause: TimeInterval = 3 * 3600

    /// In each night, a minute counts once. The source that knows the stages decides, also when it says
    /// "awake"; the others only fill the minutes that it says nothing about.
    public static func nights(_ stretches: [Stretch]) -> [Night] {
        var groups: [[Stretch]] = [], last = Date.distantPast
        for stretch in stretches.sorted(by: { $0.start < $1.start }) where stretch.end > stretch.start && stretch.stage != "in_bed" {
            if groups.isEmpty || stretch.start.timeIntervalSince(last) > pause { groups.append([]) }
            groups[groups.count - 1].append(stretch)
            last = max(last, stretch.end)
        }
        return groups.compactMap { group in
            let sources = Dictionary(grouping: group, by: \.source).map { name, all in
                func spans(_ wanted: (Stretch) -> Bool) -> [DateInterval] { union(all.filter(wanted).map { DateInterval(start: $0.start, end: $0.end) }) }
                let awake = spans { $0.stage == "awake" }
                return (name: name, hasStages: all.contains { stages.contains($0.stage) }, all: spans { _ in true }, awake: awake,
                        asleep: subtract(awake, from: spans { $0.stage != "awake" }), stages: stages.map { stage in spans { $0.stage == stage } })
            }.sorted {
                if $0.hasStages != $1.hasStages { return $0.hasStages }
                let (a, b) = (length($0.asleep), length($1.asleep))
                return a == b ? $0.name < $1.name : a > b
            }
            var known: [DateInterval] = [], asleep: [DateInterval] = [], found: [String: [DateInterval]] = [:]
            for source in sources {
                var rest = subtract(known, from: source.asleep)
                asleep += rest
                for (stage, spans) in zip(stages, source.stages) {
                    let left = subtract(spans, from: rest)
                    found[stage, default: []] += subtract(left, from: rest)
                    rest = left
                }
                found["asleep", default: []] += rest
                found["awake", default: []] += subtract(known, from: source.awake)
                known = union(known + source.all)
            }
            asleep = union(asleep)
            return asleep.last.map { Night(asleep: asleep, end: $0.end, spans: found.filter { length($0.value) > 3.6 }) }
        }
    }

    fileprivate static func length(_ spans: [DateInterval]) -> TimeInterval { spans.reduce(0) { $0 + $1.duration } }

    private static func union(_ spans: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, span.start <= last.end {
                result[result.count - 1].end = max(last.end, span.end)
            } else { result.append(span) }
        }
        return result
    }

    /// Both lists are unions: in order, without overlap.
    private static func subtract(_ holes: [DateInterval], from spans: [DateInterval]) -> [DateInterval] {
        spans.flatMap { span in
            var start = span.start, pieces: [DateInterval] = []
            for hole in holes where hole.end > span.start && hole.start < span.end {
                if hole.start > start { pieces.append(DateInterval(start: start, end: hole.start)) }
                start = max(start, hole.end)
            }
            if start < span.end { pieces.append(DateInterval(start: start, end: span.end)) }
            return pieces
        }
    }
}

/// Cuts time in the steps of a report, in the calendar of the person: days from midnight, weeks from
/// their first day, months from the first.
public struct StepCalendar: Sendable {
    public let grain: Grain
    public let calendar: Calendar
    public init(grain: Grain, calendar: Calendar) { (self.grain, self.calendar) = (grain, calendar) }

    /// Shorter than a day. `raw` has no steps; asked for one, it gives minutes.
    public var isFine: Bool { [.raw, .minute, .hour].contains(grain) }

    public func step(_ date: Date) -> DateInterval {
        let unit: Calendar.Component
        switch grain {
        case .raw, .minute, .hour:
            // From midnight in real seconds, as HealthKit counts: the calendar gives an hour twice when the clocks change.
            let size: TimeInterval = grain == .hour ? 3600 : 60, midnight = calendar.startOfDay(for: date)
            return DateInterval(start: midnight.addingTimeInterval((date.timeIntervalSince(midnight) / size).rounded(.down) * size), duration: size)
        case .day: unit = .day
        case .week: unit = .weekOfYear
        case .month: unit = .month
        case .year: unit = .year
        }
        return calendar.dateInterval(of: unit, for: date) ?? DateInterval(start: date, duration: 86400)
    }

    /// The total of the amounts in each step.
    public func sums(_ amounts: [(date: Date, value: Double)]) -> [MetricPoint] {
        points(amounts) { MetricPoint(start: $0.start, end: $0.end, value: $1.reduce(0, +)) }
    }

    /// The average of the readings in each step, the extremes, and the words of them all, the most frequent first.
    public func averages(_ readings: [(date: Date, value: Double, words: [String])]) -> [MetricPoint] {
        let words = Dictionary(grouping: readings) { step($0.date).start }.mapValues { some in
            Dictionary(some.flatMap(\.words).map { ($0, 1) }, uniquingKeysWith: +).sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
        }
        return points(readings.map { ($0.date, $0.value) }) { step, values in
            let words = words[step.start] ?? []
            return MetricPoint(start: step.start, end: step.end, value: values.reduce(0, +) / Double(values.count), low: values.min(), high: values.max(),
                               text: words.isEmpty ? nil : words.joined(separator: ", "))
        }
    }

    /// How many entries each step has: all of them in a point without a text, then those of each word ("mild"). An entry
    /// counts in every step that it touches.
    public func counts(_ entries: [(span: DateInterval, words: [String])]) -> [MetricPoint] {
        var found: [Date: (step: DateInterval, all: Double, words: [String: Double])] = [:]
        for entry in entries {
            var step = step(entry.span.start)
            while true {
                found[step.start, default: (step, 0, [:])].all += 1
                for word in Set(entry.words) { found[step.start]?.words[word, default: 0] += 1 }
                guard step.end < entry.span.end else { break }
                step = self.step(step.end)
            }
        }
        return found.values.sorted { $0.step.start < $1.step.start }.flatMap { step, all, words in
            [MetricPoint(start: step.start, end: step.end, value: all)]
                + words.sorted { $0.key < $1.key }.map { MetricPoint(start: step.start, end: step.end, value: $0.value, text: $0.key) }
        }
    }

    /// The hours asleep in each step between two dates, in a point without a text, then those of each stage. In days or
    /// longer, a night counts whole on the day it ends.
    public func sleep(_ nights: [SleepTime.Night], from start: Date, to end: Date) -> [MetricPoint] {
        func named(_ points: [MetricPoint], _ text: String?) -> [MetricPoint] { points.map { var point = $0; point.text = text; return point } }
        let stages = Set(nights.flatMap(\.spans.keys)).sorted(), all: [MetricPoint]
        if isFine {
            func inside(_ spans: [DateInterval]) -> [MetricPoint] { hours(Self.clip(spans, from: start, to: end)) }
            all = inside(nights.flatMap(\.asleep)) + stages.flatMap { stage in named(inside(nights.flatMap { $0.spans[stage] ?? [] }), stage) }
        } else {
            let nights = nights.filter { $0.end >= start && $0.end < end }
            all = sums(nights.map { ($0.end, $0.hours) }) + stages.flatMap { stage in
                named(sums(nights.compactMap { night in night.stages[stage].map { (night.end, $0) } }), stage)
            }
        }
        return all.sorted { ($0.start, $0.text ?? "") < ($1.start, $1.text ?? "") }
    }

    /// What lies between two dates. A moment stays when it is not before the first, and is before the second.
    public static func clip(_ spans: [DateInterval], from start: Date, to end: Date) -> [DateInterval] {
        spans.compactMap { span in
            guard span.start < end, span.end > start || span.start >= start else { return nil }
            return DateInterval(start: max(span.start, start), end: min(span.end, end))
        }
    }

    /// How many steps a period touches. Its end is not in it: midnight of 1 July ends June.
    public func count(from start: Date, to end: Date) -> Int {
        let first = step(start).start, last = step(max(start, end.addingTimeInterval(-1))).start
        return switch grain {
        case .raw, .minute: Int((last.timeIntervalSince(first) / 60).rounded()) + 1
        case .hour: Int((last.timeIntervalSince(first) / 3600).rounded()) + 1
        case .day: (calendar.dateComponents([.day], from: first, to: last).day ?? 0) + 1
        case .week: (calendar.dateComponents([.day], from: first, to: last).day ?? 0) / 7 + 1
        case .month: (calendar.dateComponents([.month], from: first, to: last).month ?? 0) + 1
        case .year: (calendar.dateComponents([.year], from: first, to: last).year ?? 0) + 1
        }
    }

    /// The hours that the spans fill in each step. An event without a duration counts as 0 hours.
    public func hours(_ spans: [DateInterval]) -> [MetricPoint] {
        sums(spans.flatMap { span in
            var pieces: [(date: Date, value: Double)] = [], start = span.start
            repeat {
                let stop = min(max(step(start).end, start.addingTimeInterval(1)), span.end)
                pieces.append((start, stop.timeIntervalSince(start) / 3600))
                start = stop
            } while start < span.end
            return pieces
        })
    }

    private func points(_ items: [(date: Date, value: Double)], _ make: (DateInterval, [Double]) -> MetricPoint) -> [MetricPoint] {
        Dictionary(grouping: items) { step($0.date) }.map { make($0.key, $0.value.map(\.value)) }.sorted { $0.start < $1.start }
    }
}
