import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var entitlements: EntitlementStore
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]
    @Query private var habits: [Habit]
    @Query private var settingsList: [UserSettings]
    @Query private var goals: [Goal]

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        let todaySpend = transactions.filter { $0.isActiveSpend && Calendar.current.isDateInToday($0.date) }.reduce(Decimal(0)) { $0 + $1.amount }
        let dailyPace = monthPace(settings: settings)
        let active = habits.filter { $0.state == .active }.prefix(3)
        let goal = goals.first ?? Persistence.goal(in: context)

        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Today")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(CurrencyFormatting.string(for: todaySpend, currency: settings.currency))
                            .font(.largeTitle.bold())
                        Text("Daily pace \(CurrencyFormatting.string(for: dailyPace, currency: settings.currency))")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section("Habits") {
                    if active.isEmpty {
                        Text("Add a money habit to start the loop.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(active)) { habit in
                        HabitCard(habit: habit, currency: settings.currency)
                    }
                }

                Section("Goal jar") {
                    GoalRing(goal: goal, currency: settings.currency)
                }

                if Calendar.current.component(.weekday, from: Date()) == 1 {
                    Section {
                        Button("Open weekly review") { session.showWeeklyReview = true }
                    }
                }

                Section("Recent entries") {
                    ForEach(transactions.filter { $0.mergedIntoID == nil }.prefix(5)) { tx in
                        NavigationLink {
                            TransactionDetailView(transaction: tx)
                        } label: {
                            TransactionRow(transaction: tx, currency: settings.currency)
                        }
                    }
                }
            }
            .navigationTitle("Today")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CaptureMenuButton() } }
            .onAppear {
                refreshWidgetSnapshot(context: context)
                maybeShowDividendPaywall(settings: settings)
            }
        }
    }

    private func monthPace(settings: UserSettings) -> Decimal {
        let calendar = Calendar.current
        let days = calendar.range(of: .day, in: .month, for: Date())?.count ?? 30
        let monthSpend = transactions.filter {
            $0.isActiveSpend && calendar.isDate($0.date, equalTo: Date(), toGranularity: .month)
        }.reduce(Decimal(0)) { $0 + $1.amount }
        return monthSpend / Decimal(max(calendar.component(.day, from: Date()), 1)) * 1 + (monthSpend / Decimal(days) - monthSpend / Decimal(days))
    }

    private func maybeShowDividendPaywall(settings: UserSettings) {
        guard !settings.isPro, !settings.firstDividendPaywallShown else { return }
        let ready = habits.contains { HabitEngine.dividend(for: $0, context: context).isReady && HabitEngine.dividend(for: $0, context: context).amount > 0 }
        if ready {
            settings.firstDividendPaywallShown = true
            try? context.save()
            session.paywallTrigger = "dividend"
            session.showPaywall = true
        }
    }
}

struct HabitCard: View {
    @Environment(\.modelContext) private var context
    var habit: Habit
    var currency: HomeCurrency

    var body: some View {
        let dividend = HabitEngine.dividend(for: habit, context: context)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading) {
                    Text(habit.name).font(.headline)
                    Text(habit.cue).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(Int(HabitEngine.adherence(for: habit) * 100))%")
                    .font(.subheadline.monospacedDigit())
            }
            if dividend.isReady, habit.template != .dailyLog {
                Text("Saved \(CurrencyFormatting.string(for: dividend.amount, currency: currency)) this week")
                    .font(.subheadline)
            } else if habit.template != .dailyLog {
                Text("Dividend appears after 3 weeks of spends, or immediately after a statement import.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let recovery = HabitEngine.recoveryPrompt(for: habit) {
                Text(recovery).font(.caption).foregroundStyle(.orange)
            }
            if let milestone = HabitEngine.milestoneCopy(for: habit) {
                Text(milestone).font(.caption)
            }
            Button("Check in") {
                HabitEngine.checkIn(habit, status: .done, surface: "today", context: context)
                refreshWidgetSnapshot(context: context)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.vertical, 4)
    }
}

struct GoalRing: View {
    var goal: Goal
    var currency: HomeCurrency

    var body: some View {
        let progress = goal.targetAmount > 0 ? min(NSDecimalNumber(decimal: goal.collectedAmount / goal.targetAmount).doubleValue, 1) : 0
        HStack {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 8)
                Circle()
                    .trim(from: 0, end: progress)
                    .stroke(.tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(progress * 100))%")
                    .font(.caption.bold())
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading) {
                Text(goal.name).font(.headline)
                Text("\(CurrencyFormatting.string(for: goal.collectedAmount, currency: currency)) collected")
                if goal.targetAmount > 0 {
                    Text("Target \(CurrencyFormatting.string(for: goal.targetAmount, currency: currency))")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Goal jar \(Int(progress * 100)) percent")
    }
}

struct TransactionRow: View {
    var transaction: Transaction
    var currency: HomeCurrency

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(transaction.displayName)
                Text(transaction.categoryName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(CurrencyFormatting.string(for: transaction.amount, currency: currency))
                Text(transaction.source.badge)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
        }
    }
}
