import Foundation

struct WidgetHabitSnapshot: Codable, Identifiable {
    var id: UUID
    var name: String
    var checkedIn: Bool
    var adherence: Double
}

struct WidgetSnapshot: Codable {
    var todaySpend: Decimal
    var currencyCode: String
    var habits: [WidgetHabitSnapshot]
    var goalProgress: Double
    var updatedAt: Date

    static let empty = WidgetSnapshot(todaySpend: 0, currencyCode: "USD", habits: [], goalProgress: 0, updatedAt: Date())
}

enum WidgetSnapshotStore {
    static var defaults: UserDefaults {
        UserDefaults(suiteName: AppConstants.appGroup) ?? .standard
    }

    static func save(_ snapshot: WidgetSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: "widget-snapshot")
        }
    }

    static func load() -> WidgetSnapshot {
        guard let data = defaults.data(forKey: "widget-snapshot"),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return .empty
        }
        return snapshot
    }
}
