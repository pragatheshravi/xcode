import SwiftData
import SwiftUI

struct HabitsView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var entitlements: EntitlementStore
    @EnvironmentObject private var session: AppSession
    @Query private var habits: [Habit]
    @Query private var settingsList: [UserSettings]
    @State private var showSetup = false

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        NavigationStack {
            List {
                ForEach(habits.sorted { $0.createdAt < $1.createdAt }) { habit in
                    NavigationLink {
                        HabitDetailView(habit: habit)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(habit.name).font(.headline)
                                Spacer()
                                Text(habit.state == .paused ? "Paused" : "\(Int(HabitEngine.adherence(for: habit) * 100))%")
                            }
                            Text("Streak \(HabitEngine.streak(for: habit)) · \(habit.action)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            let dividend = HabitEngine.dividend(for: habit, context: context)
                            if dividend.isReady, habit.template != .dailyLog {
                                Text("Dividend \(CurrencyFormatting.string(for: dividend.amount, currency: settings.currency))")
                                    .font(.subheadline)
                            }
                        }
                    }
                    .swipeActions {
                        Button(habit.state == .active ? "Pause" : "Resume") {
                            habit.state = habit.state == .active ? .paused : .active
                            try? context.save()
                        }
                    }
                }
            }
            .navigationTitle("Habits")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add") {
                        if HabitEngine.canAddHabit(isPro: entitlements.isPro || settings.isPro, context: context) {
                            showSetup = true
                        } else {
                            session.paywallTrigger = "habits"
                            session.showPaywall = true
                        }
                    }
                }
            }
            .sheet(isPresented: $showSetup) {
                HabitSetupView()
            }
        }
    }
}

struct HabitDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var habit: Habit
    @Query private var settingsList: [UserSettings]

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        let dividend = HabitEngine.dividend(for: habit, context: context)
        List {
            Section {
                Text(habit.action)
                TextField("Cue", text: $habit.cue)
                Text("Adherence \(Int(HabitEngine.adherence(for: habit) * 100))% · Streak \(HabitEngine.streak(for: habit))")
            }
            Section("8 week check-ins") {
                CheckInCalendar(habit: habit)
            }
            Section("Dividend") {
                if dividend.isReady {
                    Text(CurrencyFormatting.string(for: dividend.amount, currency: settings.currency))
                        .font(.title.bold())
                    Text("Baseline \(CurrencyFormatting.string(for: dividend.baselineWeekly, currency: settings.currency)) minus actual \(CurrencyFormatting.string(for: dividend.actualWeekly, currency: settings.currency))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(dividend.transactions) { tx in
                        TransactionRow(transaction: tx, currency: settings.currency)
                    }
                } else {
                    Text("Dividends wait for 3 weeks of spends unless a statement import seeded the baseline.")
                }
            }
            Section {
                Button(habit.state == .active ? "Pause habit" : "Resume habit") {
                    habit.state = habit.state == .active ? .paused : .active
                    try? context.save()
                }
                Button("Delete habit", role: .destructive) {
                    context.delete(habit)
                    try? context.save()
                    dismiss()
                }
            }
        }
        .navigationTitle(habit.name)
        .onDisappear { try? context.save() }
    }
}

struct CheckInCalendar: View {
    var habit: Habit

    var body: some View {
        let days = (0..<56).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: Date()) }.reversed()
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 6) {
            ForEach(Array(days), id: \.self) { day in
                let status = (habit.checkIns ?? []).first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.status
                Circle()
                    .fill(color(for: status, scheduled: HabitEngine.isScheduled(habit, on: day)))
                    .frame(height: 14)
                    .accessibilityLabel(DateFormatting.day.string(from: day))
            }
        }
    }

    private func color(for status: CheckInStatus?, scheduled: Bool) -> Color {
        guard scheduled else { return Color.secondary.opacity(0.15) }
        switch status {
        case .done, .auto: return .green
        case .missed: return .orange
        case nil: return .secondary.opacity(0.3)
        }
    }
}

struct HabitSetupView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var template: HabitTemplate = .dailyLog
    @State private var cue = HabitTemplate.dailyLog.defaultCue
    @State private var action = HabitTemplate.dailyLog.defaultAction
    @State private var name = HabitTemplate.dailyLog.title
    @State private var weekday = 2

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if step == 0 {
                    Text("Pick a template").font(.title.bold())
                    ForEach(HabitTemplate.allCases) { item in
                        Button(item.title) {
                            template = item
                            cue = item.defaultCue
                            action = item.defaultAction
                            name = item.title
                            step = 1
                        }
                    }
                } else if step == 1 {
                    Text("Set the cue").font(.title.bold())
                    TextField("Name", text: $name)
                    TextField("Cue", text: $cue)
                    TextField("Action", text: $action)
                    if template == .noSpendDay {
                        Picker("Weekday", selection: $weekday) {
                            Text("Sunday").tag(1)
                            Text("Monday").tag(2)
                            Text("Tuesday").tag(3)
                            Text("Wednesday").tag(4)
                            Text("Thursday").tag(5)
                            Text("Friday").tag(6)
                            Text("Saturday").tag(7)
                        }
                    }
                    Button("Continue") { step = 2 }
                        .buttonStyle(.borderedProminent)
                } else {
                    Text("Confirm baseline").font(.title.bold())
                    Text("Fin Streak uses your last 8 weeks in \(template.boundCategoryName ?? "the bound category"). If you imported a statement, the dividend can show from week 1.")
                    Button("Start habit") {
                        HabitEngine.create(
                            template: template,
                            name: name,
                            cue: cue,
                            action: action,
                            weekday: weekday,
                            context: context
                        )
                        NotificationScheduler.reschedule(habits: HabitEngine.activeHabits(in: context), includeApplePayFallback: false)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
                Spacer()
            }
            .padding()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}
