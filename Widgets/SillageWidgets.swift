import SwiftUI
import WidgetKit

@main
struct SillageWidgets: WidgetBundle {
    var body: some Widget {
        MeasureWidget()
        LastWorkoutWidget()
        FormWidget()
    }
}

/// The last thing that each widget showed. While the iPhone is locked, Apple Health does not answer: the
/// widget then shows this, never nothing.
enum LastEntry {
    static func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// What Apple Health says now, or else the last entry. It also answers nothing when it may not be read.
    static func refresh<T: Codable>(_ key: String, _ read: () async throws -> T?) async -> T? {
        if let new = try? await read() {
            save(new, key)
            return new
        }
        return load(T.self, key)
    }
}

/// How soon iOS may ask again. The app also asks for it after each sync.
enum NextLook {
    static var date: Date { .now.addingTimeInterval(30 * 60) }
}

/// Before the first answer of Apple Health.
struct NothingYet: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline, .accessoryCircular: Image(systemName: "heart.text.clipboard").accessibilityLabel("No data yet")
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "heart.text.clipboard").font(.title3).foregroundStyle(Color("AccentColor")).accessibilityHidden(true)
                Text("No data yet").font(.headline)
                Text("Unlock the iPhone and open Sillage.").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
