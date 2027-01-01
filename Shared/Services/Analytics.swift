import Foundation

enum AnalyticsEvent: String {
    case onboardingStepViewed = "onboarding_step_viewed"
    case shortcutAutomationConfigured = "shortcut_automation_configured"
    case smsAlertParsed = "sms_alert_parsed"
    case expenseLogged = "expense_logged"
    case categoryCorrected = "category_corrected"
    case billScanned = "bill_scanned"
    case statementImported = "statement_imported"
    case suggestedHabitStarted = "suggested_habit_started"
    case habitCreated = "habit_created"
    case habitCheckedIn = "habit_checked_in"
    case weeklyReviewCompleted = "weekly_review_completed"
    case paywallViewed = "paywall_viewed"
    case subscriptionStarted = "subscription_started"
}

protocol AnalyticsTracking {
    func track(_ event: AnalyticsEvent, properties: [String: String])
}

/// On-device analytics sink. Amounts, merchants, bill text, and notes never leave the device.
final class Analytics: AnalyticsTracking {
    static let shared = Analytics()
    private(set) var events: [(AnalyticsEvent, [String: String], Date)] = []
    private let blockedKeys: Set<String> = ["merchant", "amount", "note", "bill_text", "upi"]

    func track(_ event: AnalyticsEvent, properties: [String: String] = [:]) {
        let sanitized = properties.filter { !blockedKeys.contains($0.key.lowercased()) }
        events.append((event, sanitized, Date()))
    }
}
