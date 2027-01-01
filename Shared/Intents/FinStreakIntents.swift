import AppIntents
import Foundation
import SwiftData
import WidgetKit

struct LogExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "Log expense"
    static var description = IntentDescription("Logs an Apple Pay or manual expense in Fin Streak.")
    static var openAppWhenRun = false

    @Parameter(title: "Amount")
    var amount: Double

    @Parameter(title: "Merchant")
    var merchant: String

    @Parameter(title: "Card")
    var card: String?

    init() {
        amount = 0
        merchant = ""
        card = nil
    }

    init(amount: Double, merchant: String, card: String?) {
        self.amount = amount
        self.merchant = merchant
        self.card = card
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard amount > 0 else {
            NotificationScheduler.scheduleApplePayFallback()
            return .result(dialog: "Fin Streak could not read that payment. A reminder is set.")
        }

        let container = Persistence.makeContainer()
        let context = container.mainContext
        let note = card.map { "Card \($0)" } ?? ""
        _ = CaptureService.save(
            CaptureDraft(
                amount: Decimal(amount),
                merchant: merchant.isEmpty ? "Apple Pay" : merchant,
                note: note,
                source: .applePay
            ),
            context: context
        )
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "Logged \(merchant.isEmpty ? "Apple Pay spend" : merchant).")
    }
}

struct LogBankAlertIntent: AppIntent {
    static var title: LocalizedStringResource = "Log bank alert"
    static var description = IntentDescription("Parses an Indian bank SMS alert on device and logs the spend.")
    static var openAppWhenRun = false

    @Parameter(title: "Message")
    var message: String

    init() { message = "" }
    init(message: String) { self.message = message }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let parsed = SMSParser.parse(message)
        Analytics.shared.track(
            .smsAlertParsed,
            properties: [
                "bank": parsed?.bankID ?? "unknown",
                "parse_success": parsed?.succeeded == true ? "true" : "false"
            ]
        )
        guard let parsed, parsed.succeeded else {
            return .result(dialog: "Fin Streak could not parse that alert.")
        }

        let container = Persistence.makeContainer()
        _ = CaptureService.save(
            CaptureDraft(
                amount: parsed.amount,
                date: parsed.date,
                merchant: parsed.merchant,
                upiHandle: parsed.upiHandle,
                source: .sms,
                isCredit: parsed.isCredit
            ),
            context: container.mainContext
        )
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: parsed.isCredit ? "Logged a credit." : "Logged \(parsed.merchant.isEmpty ? parsed.upiHandle : parsed.merchant).")
    }
}

struct CheckInHabitIntent: AppIntent {
    static var title: LocalizedStringResource = "Check in habit"
    static var description = IntentDescription("Marks a Fin Streak habit done for today.")
    static var openAppWhenRun = false

    @Parameter(title: "Habit ID")
    var habitID: String

    init() { habitID = "" }
    init(habitID: String) { self.habitID = habitID }

    @MainActor
    func perform() async throws -> some IntentResult {
        let container = Persistence.makeContainer()
        let context = container.mainContext
        let habits = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        if let habit = habits.first(where: { $0.id.uuidString == habitID }) {
            HabitEngine.checkIn(habit, status: .done, surface: "intent", context: context)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct FinStreakShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogExpenseIntent(),
            phrases: ["Log expense in \(.applicationName)"],
            shortTitle: "Log expense",
            systemImageName: "wallet.pass"
        )
        AppShortcut(
            intent: LogBankAlertIntent(),
            phrases: ["Log bank alert in \(.applicationName)"],
            shortTitle: "Log bank alert",
            systemImageName: "message"
        )
        AppShortcut(
            intent: CheckInHabitIntent(),
            phrases: ["Check in habit in \(.applicationName)"],
            shortTitle: "Check in habit",
            systemImageName: "checkmark.circle"
        )
    }
}
