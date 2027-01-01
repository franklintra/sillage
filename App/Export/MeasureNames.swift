import Foundation
import SillageKit
import SwiftUI

enum MeasureGroup: String, CaseIterable, Identifiable, Sendable {
    case heart, activity, sleep, body, gait, food, other
    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .heart: "Heart"
        case .activity: "Activity"
        case .sleep: "Sleep"
        case .body: "Body"
        case .gait: "Running and gait"
        case .food: "Food"
        case .other: "Other"
        }
    }
}

/// The names of the measures that a person reads. The English ones are here, by group; the French ones are in
/// Strings/measures.json under "measure.<name>".
enum MeasureNames {
    /// "Resting heart rate" for "resting_heart_rate", in the language of the app.
    static func title(_ name: String) -> String {
        guard let english = english[name] else { return name.replacingOccurrences(of: "_", with: " ").capitalizedFirst }
        let key = "measure." + name
        let found = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
        return found == key || found.isEmpty ? english : found
    }

    static func group(_ name: String) -> MeasureGroup { groups[name] ?? .other }

    /// What this system has, in the order of the table.
    static func names(_ group: MeasureGroup) -> [String] { byGroup[group] ?? [] }

    /// What a new export starts with.
    static let usual = [
        "heart_rate", "resting_heart_rate", "heart_rate_variability", "vo2_max", "blood_oxygen_saturation", "respiratory_rate",
        "blood_pressure_systolic", "blood_pressure_diastolic", "step_count", "walking_running_distance", "active_energy",
        "apple_exercise_time", "sleep_analysis", "weight_body_mass",
    ]

    /// In the order of the table, whatever the order of the choice.
    static func sorted(_ names: some Collection<String>) -> [String] {
        names.sorted { (order[$0] ?? .max, $0) < (order[$1] ?? .max, $1) }
    }

    /// A unit as people write it. The files keep those of `Metric`.
    static func unit(_ unit: String, of name: String) -> String {
        switch unit {
        case "count/min": name.contains("heart") || ["cardio_recovery", "electrocardiogram"].contains(name) ? String(localized: "bpm") : "/min"
        case "count", "event", "valence": ""
        case "stage": "h"
        case "km/hr": "km/h"
        case "kcal/hr·kg": "kcal/h·kg"
        case "degC": "°C"
        case "dBASPL": "dB"
        case "appleEffortScore": "/10"
        default: unit
        }
    }

    /// The words of a report: measures (`measure.step_count`), kinds of events (`event.mild`), sports, titles of columns.
    static let translate: Translate = { word in
        if word.hasPrefix("measure.") { return title(String(word.dropFirst(8))) }
        return english[word] == nil ? Bundle.main.localizedString(forKey: word, value: word, table: nil) : title(word)
    }

    private static let rows: [(group: MeasureGroup, name: String, title: String)] = {
        var group = MeasureGroup.other
        return table.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            guard parts[0] != "#" else { group = MeasureGroup(rawValue: parts[1]) ?? .other; return nil }
            return (group, parts[0], parts[1])
        }
    }()
    private static let english = Dictionary(rows.map { ($0.name, $0.title) }, uniquingKeysWith: { first, _ in first })
    private static let groups = Dictionary(rows.map { ($0.name, $0.group) }, uniquingKeysWith: { first, _ in first })
    private static let order = Dictionary(rows.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { first, _ in first })
    private static let byGroup = Dictionary(grouping: sorted(HealthReader.names), by: group)

    private static let table = """
    # heart
    heart_rate Heart rate
    resting_heart_rate Resting heart rate
    walking_heart_rate_average Walking heart rate
    heart_rate_variability Heart rate variability
    cardio_recovery Cardio recovery after 1 minute
    atrial_fibrillation_burden Time in atrial fibrillation
    vo2_max VO2 max
    blood_oxygen_saturation Blood oxygen
    peripheral_perfusion_index Perfusion index
    respiratory_rate Breathing rate
    blood_pressure_systolic Blood pressure, systolic
    blood_pressure_diastolic Blood pressure, diastolic
    forced_vital_capacity Forced vital capacity
    forced_expiratory_volume_1 Air breathed out in 1 second
    peak_expiratory_flow_rate Peak flow
    inhaler_usage Inhaler use
    high_heart_rate_event High heart rate alerts
    low_heart_rate_event Low heart rate alerts
    irregular_heart_rhythm_event Irregular rhythm alerts
    low_cardio_fitness_event Low cardio fitness alerts
    electrocardiogram Electrocardiogram
    # activity
    step_count Steps
    walking_running_distance Walking and running distance
    cycling_distance Cycling distance
    swimming_distance Swimming distance
    wheelchair_distance Wheelchair distance
    distance_downhill_snow_sports Downhill snow distance
    distance_cross_country_skiing Cross-country skiing distance
    distance_paddle_sports Paddling distance
    distance_rowing Rowing distance
    distance_skating_sports Skating distance
    flights_climbed Flights climbed
    push_count Wheelchair pushes
    swimming_stroke_count Swimming strokes
    active_energy Active energy
    basal_energy_burned Resting energy
    apple_exercise_time Exercise minutes
    apple_move_time Move minutes
    apple_stand_time Stand minutes
    apple_stand_hour Stand hours
    physical_effort Physical effort
    workout_effort_score Workout effort
    estimated_workout_effort_score Estimated workout effort
    time_in_daylight Time in daylight
    # sleep
    sleep_analysis Sleep
    breathing_disturbances Breathing disturbances in sleep
    apple_sleeping_wrist_temperature Wrist temperature in sleep
    sleep_apnea_event Sleep apnoea alerts
    sleep_changes Sleep changes
    # body
    weight_body_mass Weight
    body_mass_index Body mass index
    body_fat_percentage Body fat
    lean_body_mass Lean body mass
    height Height
    waist_circumference Waist
    body_temperature Body temperature
    basal_body_temperature Basal body temperature
    electrodermal_activity Skin conductance
    blood_glucose Blood glucose
    insulin_delivery Insulin
    blood_alcohol_content Blood alcohol
    # gait
    walking_speed Walking speed
    walking_step_length Step length
    walking_asymmetry_percentage Walking asymmetry
    walking_double_support_percentage Both feet on the ground
    walking_steadiness Walking steadiness
    walking_steadiness_event Walking steadiness alerts
    six_minute_walking_test_distance Six-minute walk
    stair_speed_up Speed up the stairs
    stair_speed_down Speed down the stairs
    running_speed Running speed
    running_power Running power
    running_stride_length Running stride length
    running_ground_contact_time Ground contact time
    running_vertical_oscillation Vertical oscillation
    cycling_speed Cycling speed
    cycling_power Cycling power
    cycling_cadence Cycling cadence
    cycling_functional_threshold_power Cycling threshold power
    rowing_speed Rowing speed
    paddle_sports_speed Paddling speed
    cross_country_skiing_speed Cross-country skiing speed
    underwater_depth Depth under water
    underwater_temperature Water temperature
    # food
    dietary_energy Energy eaten
    dietary_water Water
    protein Protein
    carbohydrates Carbohydrates
    dietary_sugar Sugar
    fiber Fibre
    total_fat Fat
    saturated_fat Saturated fat
    monounsaturated_fat Monounsaturated fat
    polyunsaturated_fat Polyunsaturated fat
    cholesterol Cholesterol
    caffeine Caffeine
    alcohol_consumption Alcoholic drinks
    sodium Sodium
    potassium Potassium
    calcium Calcium
    chloride Chloride
    iron Iron
    magnesium Magnesium
    manganese Manganese
    phosphorus Phosphorus
    zinc Zinc
    copper Copper
    chromium Chromium
    iodine Iodine
    molybdenum Molybdenum
    selenium Selenium
    biotin Biotin
    folate Folate
    niacin Niacin
    pantothenic_acid Pantothenic acid
    riboflavin Riboflavin
    thiamin Thiamin
    vitamin_a Vitamin A
    vitamin_b6 Vitamin B6
    vitamin_b12 Vitamin B12
    vitamin_c Vitamin C
    vitamin_d Vitamin D
    vitamin_e Vitamin E
    vitamin_k Vitamin K
    # other
    environmental_audio_exposure Noise around you
    headphone_audio_exposure Headphone sound level
    environmental_sound_reduction Noise reduction of the headphones
    environmental_audio_exposure_event Loud noise alerts
    headphone_audio_exposure_event Loud headphone alerts
    uv_exposure UV index
    number_of_times_fallen Falls
    mindful_minutes Mindful time
    handwashing Handwashing
    toothbrushing Toothbrushing
    sexual_activity Sexual activity
    state_of_mind State of mind
    menstrual_flow Menstrual flow
    intermenstrual_bleeding Bleeding between periods
    persistent_intermenstrual_bleeding Persistent bleeding between periods
    prolonged_menstrual_periods Long periods
    irregular_menstrual_cycles Irregular cycles
    infrequent_menstrual_cycles Infrequent cycles
    cervical_mucus_quality Cervical mucus
    ovulation_test_result Ovulation test
    progesterone_test_result Progesterone test
    pregnancy_test_result Pregnancy test
    contraceptive Contraceptive
    pregnancy Pregnancy
    lactation Breastfeeding
    bleeding_during_pregnancy Bleeding during pregnancy
    bleeding_after_pregnancy Bleeding after pregnancy
    bleeding_after_menopause Bleeding after menopause
    menopausal_state Menopause
    abdominal_cramps Abdominal cramps
    acne Acne
    appetite_changes Appetite changes
    bladder_incontinence Bladder incontinence
    bloating Bloating
    breast_pain Breast pain
    chest_tightness_or_pain Chest tightness or pain
    chills Chills
    constipation Constipation
    coughing Coughing
    diarrhea Diarrhoea
    dizziness Dizziness
    dry_skin Dry skin
    fainting Fainting
    fatigue Fatigue
    fever Fever
    generalized_body_ache Body aches
    hair_loss Hair loss
    headache Headache
    heartburn Heartburn
    hot_flashes Hot flushes
    loss_of_smell Loss of smell
    loss_of_taste Loss of taste
    lower_back_pain Lower back pain
    memory_lapse Memory lapse
    mood_changes Mood changes
    nausea Nausea
    night_sweats Night sweats
    pelvic_pain Pelvic pain
    rapid_pounding_or_fluttering_heartbeat Rapid or pounding heartbeat
    runny_nose Runny nose
    shortness_of_breath Shortness of breath
    sinus_congestion Sinus congestion
    skipped_heartbeat Skipped heartbeat
    sore_throat Sore throat
    vaginal_dryness Vaginal dryness
    vomiting Vomiting
    wheezing Wheezing
    """
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
