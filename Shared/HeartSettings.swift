import Foundation
import HealthKit
import SillageKit

/// The two heart rates that the zones and the training load start from.
struct HeartSettings: Sendable, Equatable {
    var maximum: Double
    var resting: Double
    /// Banister's formula has other numbers for women.
    var isFemale = false

    static let maximumRange = 120.0...230.0, restingRange = 30.0...110.0
    static let maximumKey = "heart.maximum", restingKey = "heart.resting"

    var zones: HeartZones { HeartZones(maximum: maximum, resting: resting) }

    /// What the person chose in the app, else the defaults. A widget cannot read the choice: that would take an App Group.
    /// Async so that the question to Apple Health leaves the main thread.
    static func current(_ store: HKHealthStore) async -> HeartSettings {
        var settings = defaults(store)
        if let saved = UserDefaults.standard.object(forKey: maximumKey) as? Double, maximumRange.contains(saved) { settings.maximum = saved }
        if let saved = UserDefaults.standard.object(forKey: restingKey) as? Double, restingRange.contains(saved) { settings.resting = saved }
        return settings
    }

    static func standard(_ store: HKHealthStore) async -> HeartSettings { defaults(store) }

    /// Keeps only what differs from the default, so that the default still follows the age.
    func save(over standard: HeartSettings) {
        for (key, value, usual) in [(Self.maximumKey, maximum, standard.maximum), (Self.restingKey, resting, standard.resting)] {
            if value == usual { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set(value, forKey: key) }
        }
    }

    private static func defaults(_ store: HKHealthStore) -> HeartSettings {
        var settings = HeartSettings(maximum: 190, resting: 60)
        // Both throw without the permission, or while the phone is locked.
        if let birth = try? store.dateOfBirthComponents(), let date = Calendar(identifier: .gregorian).date(from: birth),
           let age = Calendar(identifier: .gregorian).dateComponents([.year], from: date, to: .now).year, (5...110).contains(age) {
            settings.maximum = (208 - 0.7 * Double(age)).rounded()      // Tanaka, 2001
        }
        settings.isFemale = (try? store.biologicalSex())?.biologicalSex == .female
        return settings
    }
}
