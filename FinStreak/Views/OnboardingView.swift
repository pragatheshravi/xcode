import SwiftData
import SwiftUI

struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [UserSettings]
    @State private var step = 0
    @State private var importedSuggestions: [HabitSuggestion] = []

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                ProgressView(value: Double(step + 1), total: settings.market == .india ? 6 : 5)
                switch step {
                case 0:
                    currencyStep(settings)
                case 1:
                    if settings.market == .india {
                        dpdpStep(settings)
                    } else {
                        statementStep
                    }
                case 2:
                    if settings.market == .india {
                        statementStep
                    } else {
                        habitStep
                    }
                case 3:
                    if settings.market == .india {
                        habitStep
                    } else {
                        AutomationSetupView(onDone: { step += 1 })
                    }
                case 4:
                    if settings.market == .india {
                        AutomationSetupView(onDone: { step += 1 })
                    } else {
                        notificationStep(settings)
                    }
                default:
                    notificationStep(settings)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Fin Streak")
            .onAppear {
                Analytics.shared.track(.onboardingStepViewed, properties: ["step": "\(step)", "market": settings.market.rawValue])
            }
        }
    }

    private func currencyStep(_ settings: UserSettings) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your home currency")
                .font(.title.bold())
            Text("Set from your device region. You can change it later in Settings.")
                .foregroundStyle(.secondary)
            Picker("Currency", selection: Binding(
                get: { settings.currency },
                set: { settings.currency = $0; try? context.save() }
            )) {
                ForEach(HomeCurrency.allCases) { currency in
                    Text(currency.rawValue).tag(currency)
                }
            }
            .pickerStyle(.segmented)
            Button("Continue") { step += 1 }
                .buttonStyle(.borderedProminent)
        }
    }

    private func dpdpStep(_ settings: UserSettings) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your data stays on this iPhone")
                .font(.title.bold())
            Text("Fin Streak stores spends, bills, and habits on device and in your private iCloud. We do not run a server that holds your financial records.")
            Text("डीपीडीपी सूचना: फिन स्ट्रीक आपके खर्च, बिल और आदतें केवल आपके डिवाइस और निजी iCloud में रखता है। कच्चा बैंक एसएमएस पार्स के बाद हटा दिया जाता है।")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("I understand and consent", isOn: Binding(
                get: { settings.dpdpConsentGiven },
                set: { settings.dpdpConsentGiven = $0; try? context.save() }
            ))
            Button("Continue") { step += 1 }
                .buttonStyle(.borderedProminent)
                .disabled(!settings.dpdpConsentGiven)
        }
    }

    private var statementStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Optional: import a statement")
                .font(.title.bold())
            Text("Parsing happens on this iPhone. The PDF password is never stored.")
                .foregroundStyle(.secondary)
            NavigationLink("Import statement") {
                StatementImportView { report in
                    importedSuggestions = report.suggestions
                }
            }
            Button("Skip for now") { step += 1 }
            Button("Continue") { step += 1 }
                .buttonStyle(.borderedProminent)
        }
    }

    private var habitStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pick your first habit")
                .font(.title.bold())
            if importedSuggestions.isEmpty {
                ForEach(HabitTemplate.allCases.filter { $0 != .custom }) { template in
                    Button(template.title) {
                        HabitEngine.create(template: template, context: context)
                        step += 1
                    }
                }
            } else {
                ForEach(importedSuggestions, id: \.template) { suggestion in
                    Button("\(suggestion.template.title) · about \(suggestion.estimatedMonthlyDividend.description) / month") {
                        HabitEngine.create(template: suggestion.template, boundCategoryName: suggestion.categoryName, context: context)
                        Analytics.shared.track(.suggestedHabitStarted, properties: ["template": suggestion.template.rawValue])
                        step += 1
                    }
                }
            }
            Button("Skip") { step += 1 }
        }
    }

    private func notificationStep(_ settings: UserSettings) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Calm reminders")
                .font(.title.bold())
            Text("Fin Streak sends at most 2 prompts a day, each tied to a cue you chose.")
                .foregroundStyle(.secondary)
            Button("Allow notifications") {
                Task {
                    settings.notificationsEnabled = await NotificationScheduler.requestPermission()
                    settings.onboardingComplete = true
                    try? context.save()
                    NotificationScheduler.reschedule(habits: HabitEngine.activeHabits(in: context), includeApplePayFallback: false)
                }
            }
            .buttonStyle(.borderedProminent)
            Button("Not now") {
                settings.onboardingComplete = true
                try? context.save()
            }
        }
    }
}
