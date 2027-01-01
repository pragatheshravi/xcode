import Foundation
import UserNotifications

enum NotificationScheduler {
    static func requestPermission() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    static func reschedule(habits: [Habit], includeApplePayFallback: Bool) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()

        var scheduled = 0
        for habit in habits where habit.state == .active {
            guard scheduled < AppConstants.maxNotificationsPerDay else { break }
            var components = DateComponents()
            components.hour = habit.cueHour
            components.minute = 0
            if habit.template == .noSpendDay {
                components.weekday = habit.weekday
            }

            let content = UNMutableNotificationContent()
            content.title = habit.name
            content.body = habit.action
            content.sound = .default
            content.userInfo = ["habitID": habit.id.uuidString]
            content.categoryIdentifier = "HABIT_CHECKIN"

            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let request = UNNotificationRequest(identifier: "habit-\(habit.id.uuidString)", content: content, trigger: trigger)
            center.add(request)
            scheduled += 1
        }

        var sunday = DateComponents()
        sunday.weekday = 1
        sunday.hour = 18
        let review = UNMutableNotificationContent()
        review.title = "Weekly review"
        review.body = "Three cards. See what your habits saved this week."
        review.sound = .default
        center.add(UNNotificationRequest(identifier: "weekly-review", content: review, trigger: UNCalendarNotificationTrigger(dateMatching: sunday, repeats: true)))

        if includeApplePayFallback, scheduled < AppConstants.maxNotificationsPerDay {
            let content = UNMutableNotificationContent()
            content.title = "Log that Apple Pay tap"
            content.body = "The Wallet automation did not arrive. Add the spend in 5 seconds."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 15 * 60, repeats: false)
            center.add(UNNotificationRequest(identifier: "apple-pay-fallback", content: content, trigger: trigger))
        }
    }

    static func scheduleApplePayFallback() {
        let content = UNMutableNotificationContent()
        content.title = "Log that Apple Pay tap"
        content.body = "The Wallet automation did not arrive. Add the spend in 5 seconds."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 15 * 60, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "apple-pay-fallback", content: content, trigger: trigger)
        )
    }

    static func registerCategories() {
        let done = UNNotificationAction(identifier: "CHECK_IN", title: "Check in", options: [])
        let category = UNNotificationCategory(identifier: "HABIT_CHECKIN", actions: [done], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }
}
