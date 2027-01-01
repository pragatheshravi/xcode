import Combine
import SwiftData
import SwiftUI
import UserNotifications

@main
struct FinStreakApp: App {
    private let container = Persistence.makeContainer()
    @StateObject private var entitlements = EntitlementStore()
    @StateObject private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(entitlements)
                .environmentObject(session)
                .modelContainer(container)
                .task {
                    NotificationScheduler.registerCategories()
                    HabitEngine.markMisses(context: container.mainContext)
                    HabitEngine.evaluateAutoCheckIns(context: container.mainContext)
                    importSharedInbox(context: container.mainContext, session: session)
                    await entitlements.start(context: container.mainContext)
                    refreshWidgetSnapshot(context: container.mainContext)
                }
                .onOpenURL { url in
                    session.handle(url: url)
                }
        }
    }
}

@MainActor
final class AppSession: ObservableObject {
    @Published var showQuickAdd = false
    @Published var showScan = false
    @Published var showWeeklyReview = false
    @Published var showPaywall = false
    @Published var showStatementImport = false
    @Published var paywallTrigger = "dividend"
    @Published var pendingDuplicate: PendingDuplicate?
    @Published var unlocked = true

    func handle(url: URL) {
        switch url.host {
        case "quick-add": showQuickAdd = true
        case "scan": showScan = true
        case "import": showStatementImport = true
        case "review": showWeeklyReview = true
        default: break
        }
    }
}

@MainActor
func importSharedInbox(context: ModelContext, session: AppSession) {
    guard let inbox = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroup)?
        .appendingPathComponent("Inbox", isDirectory: true) else { return }
    let billURL = inbox.appendingPathComponent("shared-bill.jpg")
    if FileManager.default.fileExists(atPath: billURL.path) {
        session.showScan = true
    }
    let pdfURL = inbox.appendingPathComponent("shared-statement.pdf")
    let csvURL = inbox.appendingPathComponent("shared-statement.csv")
    if FileManager.default.fileExists(atPath: pdfURL.path) || FileManager.default.fileExists(atPath: csvURL.path) {
        session.showStatementImport = true
    }
    _ = context
}

@MainActor
func refreshWidgetSnapshot(context: ModelContext) {
    let settings = Persistence.settings(in: context)
    let calendar = Calendar.current
    let today = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? [])
        .filter { $0.isActiveSpend && calendar.isDateInToday($0.date) }
        .reduce(Decimal(0)) { $0 + $1.amount }
    let habits = HabitEngine.activeHabits(in: context).prefix(3).map { habit in
        let checked = (habit.checkIns ?? []).contains {
            calendar.isDateInToday($0.date) && ($0.status == .done || $0.status == .auto)
        }
        return WidgetHabitSnapshot(id: habit.id, name: habit.name, checkedIn: checked, adherence: HabitEngine.adherence(for: habit))
    }
    let goal = Persistence.goal(in: context)
    let progress = goal.targetAmount > 0 ? NSDecimalNumber(decimal: goal.collectedAmount / goal.targetAmount).doubleValue : 0
    WidgetSnapshotStore.save(
        WidgetSnapshot(
            todaySpend: today,
            currencyCode: settings.currency.rawValue,
            habits: Array(habits),
            goalProgress: min(progress, 1),
            updatedAt: Date()
        )
    )
}
