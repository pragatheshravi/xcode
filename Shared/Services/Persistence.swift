import Foundation
import SwiftData

enum Persistence {
    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let schema = Schema(FinStreakSchema.models)
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroup) {
            let storeURL = groupURL.appendingPathComponent("FinStreak.store")
            configuration = ModelConfiguration(
                "FinStreak",
                schema: schema,
                url: storeURL,
                cloudKitDatabase: .private(AppConstants.iCloudContainer)
            )
        } else {
            configuration = ModelConfiguration(
                "FinStreak",
                schema: schema,
                cloudKitDatabase: .private(AppConstants.iCloudContainer)
            )
        }

        if let container = try? ModelContainer(for: schema, configurations: [configuration]) {
            seed(container)
            return container
        }

        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroup) {
            let local = ModelConfiguration(
                "FinStreakLocal",
                schema: schema,
                url: groupURL.appendingPathComponent("FinStreak.store"),
                cloudKitDatabase: .none
            )
            if let container = try? ModelContainer(for: schema, configurations: [local]) {
                seed(container)
                return container
            }
        }

        let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: [fallback])
        seed(container)
        return container
    }

    private static func seed(_ container: ModelContainer) {
        seedIfNeeded(ModelContext(container))
    }

    static func seedIfNeeded(_ context: ModelContext) {
        let categoryCount = (try? context.fetchCount(FetchDescriptor<Category>())) ?? 0
        if categoryCount == 0 {
            for (index, item) in DefaultCategories.names.enumerated() {
                context.insert(Category(name: item.name, icon: item.icon, isDiscretionary: item.discretionary, sortOrder: index))
            }
        }

        let settingsCount = (try? context.fetchCount(FetchDescriptor<UserSettings>())) ?? 0
        if settingsCount == 0 {
            let region = Locale.current.region?.identifier
            context.insert(UserSettings(currency: HomeCurrency.fromRegion(region), market: Market.fromRegion(region)))
        }

        let goalCount = (try? context.fetchCount(FetchDescriptor<Goal>())) ?? 0
        if goalCount == 0 {
            context.insert(Goal())
        }

        try? context.save()
    }

    static func settings(in context: ModelContext) -> UserSettings {
        if let existing = try? context.fetch(FetchDescriptor<UserSettings>()).first {
            return existing
        }
        let region = Locale.current.region?.identifier
        let settings = UserSettings(currency: HomeCurrency.fromRegion(region), market: Market.fromRegion(region))
        context.insert(settings)
        try? context.save()
        return settings
    }

    static func goal(in context: ModelContext) -> Goal {
        if let existing = try? context.fetch(FetchDescriptor<Goal>()).first {
            return existing
        }
        let goal = Goal()
        context.insert(goal)
        try? context.save()
        return goal
    }
}
