import Foundation
import SwiftData

struct HabitDividend {
    var amount: Decimal
    var baselineWeekly: Decimal
    var actualWeekly: Decimal
    var transactions: [Transaction]
    var isReady: Bool
}

struct HabitSuggestion {
    var template: HabitTemplate
    var estimatedMonthlyDividend: Decimal
    var categoryName: String
}

enum HabitEngine {
    static func activeHabits(in context: ModelContext) -> [Habit] {
        ((try? context.fetch(FetchDescriptor<Habit>())) ?? [])
            .filter { $0.state == .active }
            .sorted { $0.createdAt < $1.createdAt }
    }

    static func canAddHabit(isPro: Bool, context: ModelContext) -> Bool {
        let limit = isPro ? AppConstants.proHabitLimit : AppConstants.freeHabitLimit
        return activeHabits(in: context).count < limit
    }

    @discardableResult
    static func create(
        template: HabitTemplate,
        name: String? = nil,
        cue: String? = nil,
        action: String? = nil,
        boundCategoryName: String? = nil,
        weekday: Int = 2,
        context: ModelContext
    ) -> Habit {
        let habit = Habit(
            template: template,
            name: name ?? template.title,
            cue: cue ?? template.defaultCue,
            action: action ?? template.defaultAction,
            boundCategoryName: boundCategoryName ?? template.boundCategoryName ?? "",
            weekday: weekday,
            cueHour: template.cueHour
        )
        seedBaseline(for: habit, context: context)
        context.insert(habit)
        try? context.save()
        Analytics.shared.track(.habitCreated, properties: ["template": template.rawValue])
        return habit
    }

    static func seedBaseline(for habit: Habit, context: ModelContext) {
        let weekly = weeklySpend(for: habit, weeksBack: AppConstants.baselineWeeks, context: context)
        if weekly.sampleDays >= AppConstants.dividendWaitDays || weekly.fromImport {
            habit.baselineWeeklySpend = weekly.average
            habit.baselineReady = true
        } else {
            habit.baselineWeeklySpend = weekly.average
            habit.baselineReady = weekly.sampleDays >= AppConstants.dividendWaitDays
        }
    }

    static func refreshBaselinesIfNeeded(context: ModelContext) {
        for habit in (try? context.fetch(FetchDescriptor<Habit>())) ?? [] where !habit.baselineReady {
            seedBaseline(for: habit, context: context)
        }
        try? context.save()
    }

    static func checkIn(_ habit: Habit, status: CheckInStatus, on date: Date = Date(), surface: String, context: ModelContext) {
        let day = Calendar.current.startOfDay(for: date)
        if let existing = (habit.checkIns ?? []).first(where: { Calendar.current.isDate($0.date, inSameDayAs: day) }) {
            existing.status = status
        } else {
            let checkIn = CheckIn(date: day, status: status, habit: habit)
            context.insert(checkIn)
            var list = habit.checkIns ?? []
            list.append(checkIn)
            habit.checkIns = list
        }
        applyNeverMissTwice(habit, context: context)
        try? context.save()
        Analytics.shared.track(
            .habitCheckedIn,
            properties: [
                "status": status.rawValue,
                "surface": surface,
                "auto": status == .auto ? "true" : "false"
            ]
        )
    }

    static func adherence(for habit: Habit, now: Date = Date()) -> Double {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -(AppConstants.adherenceWindowDays - 1), to: calendar.startOfDay(for: now)) ?? now
        let scheduled = scheduledDays(for: habit, from: start, to: now)
        guard scheduled > 0 else { return 0 }
        let completed = (habit.checkIns ?? []).filter { checkIn in
            checkIn.date >= start && checkIn.date <= now && (checkIn.status == .done || checkIn.status == .auto)
        }.count
        return Double(completed) / Double(scheduled)
    }

    static func streak(for habit: Habit, now: Date = Date()) -> Int {
        let calendar = Calendar.current
        var day = calendar.startOfDay(for: now)
        var count = 0
        var missedYesterday = false
        for _ in 0..<120 {
            if isScheduled(habit, on: day) {
                let status = status(for: habit, on: day)
                if status == .done || status == .auto {
                    count += 1
                    missedYesterday = false
                } else if status == .missed || (day < calendar.startOfDay(for: now) && status == nil) {
                    if missedYesterday { break }
                    missedYesterday = true
                }
            }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    static func dividend(for habit: Habit, context: ModelContext, now: Date = Date()) -> HabitDividend {
        refreshBaselinesIfNeeded(context: context)
        let weekStart = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: now)) ?? now
        let transactions = spendTransactions(for: habit, from: weekStart, to: now, context: context)
        let actual = transactions.reduce(Decimal(0)) { $0 + $1.amount }

        if habit.template == .dailyLog {
            return HabitDividend(amount: 0, baselineWeekly: 0, actualWeekly: actual, transactions: transactions, isReady: true)
        }

        if habit.template == .roundUpToGoal {
            let contributions = ((try? context.fetch(FetchDescriptor<GoalContribution>())) ?? [])
                .filter { $0.source == "roundup" && $0.date >= weekStart }
            let total = contributions.reduce(Decimal(0)) { $0 + $1.amount }
            return HabitDividend(amount: total, baselineWeekly: 0, actualWeekly: 0, transactions: transactions, isReady: true)
        }

        if habit.template == .noSpendDay {
            let avgDay = habit.baselineWeeklySpend / 7
            let saved = max(0, avgDay - actual)
            return HabitDividend(
                amount: saved,
                baselineWeekly: habit.baselineWeeklySpend,
                actualWeekly: actual,
                transactions: transactions,
                isReady: habit.baselineReady
            )
        }

        let saved = max(0, habit.baselineWeeklySpend - actual)
        return HabitDividend(
            amount: saved,
            baselineWeekly: habit.baselineWeeklySpend,
            actualWeekly: actual,
            transactions: transactions,
            isReady: habit.baselineReady
        )
    }

    static func applyDividendToGoal(habit: Habit, context: ModelContext) {
        let result = dividend(for: habit, context: context)
        guard result.isReady, result.amount > 0, habit.template != .roundUpToGoal else { return }
        let goal = Persistence.goal(in: context)
        goal.collectedAmount += result.amount
        context.insert(GoalContribution(amount: result.amount, source: "dividend", note: habit.name))
        try? context.save()
    }

    static func evaluateAutoCheckIns(on date: Date = Date(), context: ModelContext) {
        let calendar = Calendar.current
        for habit in activeHabits(in: context) where habit.template.supportsAutoCheckIn {
            guard isScheduled(habit, on: date) else { continue }
            let dayStart = calendar.startOfDay(for: date)
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? date
            let spends = spendTransactions(for: habit, from: dayStart, to: dayEnd, context: context)

            let completed: Bool
            switch habit.template {
            case .coffeeCap:
                completed = spends.count <= 1
            case .cookAtHome:
                let hour = calendar.component(.hour, from: date)
                completed = spends.isEmpty && hour >= 23
            case .noSpendDay:
                completed = spends.isEmpty
            default:
                completed = false
            }

            if completed {
                checkIn(habit, status: .auto, on: date, surface: "auto", context: context)
            }
        }
    }

    static func markMisses(now: Date = Date(), context: ModelContext) {
        let calendar = Calendar.current
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) else { return }
        for habit in activeHabits(in: context) where isScheduled(habit, on: yesterday) {
            if status(for: habit, on: yesterday) == nil {
                checkIn(habit, status: .missed, on: yesterday, surface: "system", context: context)
            }
        }
    }

    static func recoveryPrompt(for habit: Habit, now: Date = Date()) -> String? {
        guard habit.smallerVersionActive, let until = habit.recoveryUntil, until >= now else { return nil }
        return "Try a smaller version of \(habit.name) for 3 days: \(smallerAction(for: habit))"
    }

    static func milestoneCopy(for habit: Habit, now: Date = Date()) -> String? {
        let days = Calendar.current.dateComponents([.day], from: habit.createdAt, to: now).day ?? 0
        switch days {
        case 7: return "Day 7: the first week of \(habit.name) is in. Keep the cue small and specific."
        case 21: return "Day 21: \(habit.name) is starting to feel familiar."
        case 45: return "Day 45: more than halfway to automatic. Your dividend is the proof."
        case 66: return "Day 66: this is the median window for a habit to become automatic."
        default: return nil
        }
    }

    static func suggestions(from spends: [Transaction], currency _: HomeCurrency) -> [HabitSuggestion] {
        var totals: [String: Decimal] = [:]
        for tx in spends where tx.isActiveSpend {
            totals[tx.categoryName, default: 0] += tx.amount
        }
        let ranked = totals.sorted { $0.value > $1.value }
        var suggestions: [HabitSuggestion] = []
        for (category, total) in ranked {
            if suggestions.count == 3 { break }
            if category == "Coffee and snacks" {
                suggestions.append(HabitSuggestion(template: .coffeeCap, estimatedMonthlyDividend: total * Decimal(string: "0.25")!, categoryName: category))
            } else if category == "Food delivery" {
                suggestions.append(HabitSuggestion(template: .cookAtHome, estimatedMonthlyDividend: total * Decimal(string: "0.30")!, categoryName: category))
            } else if DefaultCategories.discretionaryNames.contains(category) {
                suggestions.append(HabitSuggestion(template: .noSpendDay, estimatedMonthlyDividend: total * Decimal(string: "0.15")!, categoryName: category))
            }
        }
        if suggestions.isEmpty {
            suggestions.append(HabitSuggestion(template: .dailyLog, estimatedMonthlyDividend: 0, categoryName: "All"))
        }
        return suggestions
    }

    // MARK: - Internals

    private static func applyNeverMissTwice(_ habit: Habit, context: ModelContext) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
              let dayBefore = calendar.date(byAdding: .day, value: -2, to: today) else { return }

        let yesterdayMissed = isScheduled(habit, on: yesterday) && (status(for: habit, on: yesterday) == .missed || status(for: habit, on: yesterday) == nil)
        let dayBeforeMissed = isScheduled(habit, on: dayBefore) && (status(for: habit, on: dayBefore) == .missed || status(for: habit, on: dayBefore) == nil)

        if yesterdayMissed && dayBeforeMissed {
            habit.state = .paused
            habit.smallerVersionActive = true
            habit.recoveryUntil = calendar.date(byAdding: .day, value: 3, to: today)
        } else if status(for: habit, on: today) == .done || status(for: habit, on: today) == .auto {
            if let until = habit.recoveryUntil, until < today {
                habit.smallerVersionActive = false
                habit.recoveryUntil = nil
                if habit.state == .paused { habit.state = .active }
            }
        }
        _ = context
    }

    private static func smallerAction(for habit: Habit) -> String {
        switch habit.template {
        case .coffeeCap: return "Skip one bought drink today"
        case .cookAtHome: return "Cook one meal instead of ordering"
        case .noSpendDay: return "Skip one discretionary purchase"
        case .dailyLog: return "Log one spend"
        case .roundUpToGoal: return "Round up one purchase"
        case .custom: return "Do the smallest version of the action"
        }
    }

    static func isScheduled(_ habit: Habit, on date: Date) -> Bool {
        let weekday = Calendar.current.component(.weekday, from: date)
        switch habit.template {
        case .cookAtHome:
            return weekday >= 2 && weekday <= 6
        case .noSpendDay:
            return weekday == habit.weekday
        default:
            return true
        }
    }

    private static func scheduledDays(for habit: Habit, from start: Date, to end: Date) -> Int {
        var count = 0
        var day = Calendar.current.startOfDay(for: start)
        let last = Calendar.current.startOfDay(for: end)
        while day <= last {
            if isScheduled(habit, on: day) { count += 1 }
            guard let next = Calendar.current.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return count
    }

    private static func status(for habit: Habit, on date: Date) -> CheckInStatus? {
        (habit.checkIns ?? []).first(where: { Calendar.current.isDate($0.date, inSameDayAs: date) })?.status
    }

    private static func spendTransactions(for habit: Habit, from start: Date, to end: Date, context: ModelContext) -> [Transaction] {
        let all = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).filter(\.isActiveSpend)
        return all.filter { tx in
            guard tx.date >= start && tx.date <= end else { return false }
            if habit.template == .noSpendDay {
                return DefaultCategories.discretionaryNames.contains(tx.categoryName)
            }
            if habit.boundCategoryName.isEmpty || habit.template == .dailyLog || habit.template == .roundUpToGoal {
                return habit.template == .dailyLog || habit.template == .roundUpToGoal
            }
            return tx.categoryName == habit.boundCategoryName
        }
    }

    private static func weeklySpend(for habit: Habit, weeksBack: Int, context: ModelContext) -> (average: Decimal, sampleDays: Int, fromImport: Bool) {
        let now = Date()
        let start = Calendar.current.date(byAdding: .day, value: -(weeksBack * 7), to: now) ?? now
        let transactions = spendTransactions(for: habit, from: start, to: now, context: context)
        let total = transactions.reduce(Decimal(0)) { $0 + $1.amount }
        let days = Set(transactions.map { Calendar.current.startOfDay(for: $0.date) }).count
        let fromImport = transactions.contains { $0.source == .statement }
        let weeks = max(1, weeksBack)
        return (total / Decimal(weeks), days, fromImport)
    }
}
