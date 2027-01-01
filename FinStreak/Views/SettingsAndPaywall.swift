import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var entitlements: EntitlementStore
    @EnvironmentObject private var session: AppSession
    @Query private var settingsList: [UserSettings]
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @State private var exportURL: URL?
    @State private var showExporter = false
    @State private var rulePattern = ""
    @State private var ruleCategory = "Other"

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        NavigationStack {
            Form {
                Section("Automations") {
                    NavigationLink("Set up SMS and Apple Pay") { AutomationSetupView(onDone: {}) }
                    NavigationLink("Paste a bank alert") { PasteAlertView() }
                }
                Section("Currency") {
                    Picker("Home currency", selection: Binding(
                        get: { settings.currency },
                        set: { settings.currency = $0; try? context.save() }
                    )) {
                        ForEach(HomeCurrency.allCases) { currency in
                            Text(currency.rawValue).tag(currency)
                        }
                    }
                }
                Section("Face ID") {
                    Toggle("Lock the app", isOn: Binding(
                        get: { settings.faceIDEnabled },
                        set: { settings.faceIDEnabled = $0; try? context.save() }
                    ))
                }
                Section("Categories and rules") {
                    ForEach(categories) { category in
                        HStack {
                            Text(category.name)
                            Spacer()
                            TextField("Limit", value: Binding(
                                get: { category.monthlyLimit },
                                set: { category.monthlyLimit = $0; try? context.save() }
                            ), format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                        }
                    }
                    TextField("Rule contains", text: $rulePattern)
                    Picker("Then category", selection: $ruleCategory) {
                        ForEach(categories) { category in
                            Text(category.name).tag(category.name)
                        }
                    }
                    Button("Save rule") {
                        context.insert(CategoryRule(pattern: rulePattern, categoryName: ruleCategory))
                        try? context.save()
                        rulePattern = ""
                    }
                }
                Section("Pro") {
                    Text(entitlements.isPro || settings.isPro ? "Pro is active" : "Free plan")
                    Button("View plans") {
                        session.paywallTrigger = "settings"
                        session.showPaywall = true
                    }
                    Button("Restore purchases") {
                        Task { await entitlements.restore(context: context) }
                    }
                }
                Section("Data") {
                    Button("Export CSV") {
                        Task {
                            if settings.faceIDEnabled {
                                guard await FaceIDGate.authenticate(reason: "Export Fin Streak data") else { return }
                            }
                            exportURL = CSVExport.export(context: context)
                            showExporter = exportURL != nil
                        }
                    }
                    Button("Delete all data", role: .destructive) {
                        Task { await AccountDeletion.deleteAll(context: context) }
                    }
                }
                Section("Privacy") {
                    Text("Grievance officer: \(AppConstants.grievanceOfficerEmail)")
                    Link("Privacy policy", destination: AppConstants.privacyPolicyURL)
                }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $showExporter) {
                if let exportURL {
                    ShareLink(item: exportURL)
                        .padding()
                }
            }
        }
    }
}

struct PasteAlertView: View {
    @Environment(\.modelContext) private var context
    @State private var text = ""
    @State private var message = ""

    var body: some View {
        Form {
            TextEditor(text: $text)
                .frame(minHeight: 140)
            Button("Parse and log") {
                guard let parsed = SMSParser.parse(text), parsed.succeeded else {
                    message = "Could not parse that alert."
                    Analytics.shared.track(.smsAlertParsed, properties: ["bank": "unknown", "parse_success": "false"])
                    return
                }
                _ = CaptureService.save(
                    CaptureDraft(
                        amount: parsed.amount,
                        date: parsed.date,
                        merchant: parsed.merchant,
                        upiHandle: parsed.upiHandle,
                        source: .paste,
                        isCredit: parsed.isCredit
                    ),
                    context: context
                )
                Analytics.shared.track(.smsAlertParsed, properties: ["bank": parsed.bankID, "parse_success": "true"])
                message = "Logged \(parsed.merchant.isEmpty ? parsed.upiHandle : parsed.merchant)."
            }
            if !message.isEmpty { Text(message) }
        }
        .navigationTitle("Paste to log")
    }
}

struct AutomationSetupView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [UserSettings]
    var onDone: () -> Void
    @State private var step = 0

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        VStack(alignment: .leading, spacing: 16) {
            Text("Automation setup")
                .font(.title.bold())
            if settings.market.showsSMSCapture {
                smsSteps
            }
            applePaySteps
            if settings.market == .india {
                Text("In India, Apple Pay currently supports Axis Bank credit cards. SMS capture covers UPI spends.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button("Mark setup done") {
                settings.automationSetupComplete = true
                try? context.save()
                Analytics.shared.track(.shortcutAutomationConfigured, properties: ["type": settings.market.showsSMSCapture ? "message" : "transaction", "success": "true"])
                onDone()
            }
            .buttonStyle(.borderedProminent)
            Button("Skip for now", action: onDone)
            Spacer()
        }
        .padding()
        .navigationTitle("Shortcuts")
    }

    private var smsSteps: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Bank SMS · 4 steps").font(.headline)
            Text("1. Open Shortcuts → Automation → New.")
            Text("2. Choose Message. Filter on words such as debited, spent, or credited. Banks send from short codes, so match the text.")
            Text("3. Add the Fin Streak action Log bank alert and pass the message text.")
            Text("4. Turn off Ask Before Running.")
        }
    }

    private var applePaySteps: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Apple Pay · 4 steps").font(.headline)
            Text("1. Open Shortcuts → Automation → New.")
            Text("2. Choose Wallet → Transaction and pick your cards.")
            Text("3. Add Log expense and pass Merchant, Amount, and Card.")
            Text("4. Run immediately. If a tap times out, Fin Streak sends a reminder.")
        }
    }
}

struct PaywallView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var entitlements: EntitlementStore
    @Query private var settingsList: [UserSettings]
    var trigger: String

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        NavigationStack {
            VStack(spacing: 16) {
                Text("Fin Streak Pro")
                    .font(.largeTitle.bold())
                Text("Unlimited bill scans and statement imports, 3 habits, dividends, category limits, and CSV export.")
                    .multilineTextAlignment(.center)
                Text(priceCopy(for: settings.currency))
                    .font(.headline)
                ForEach(entitlements.products, id: \.id) { product in
                    Button("\(product.displayName) · \(product.displayPrice)") {
                        Task { await entitlements.purchase(product, context: context) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if entitlements.products.isEmpty {
                    Text("Plans load from the App Store. Use Products.storekit in Xcode to test locally.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button("Restore purchases") {
                    Task { await entitlements.restore(context: context) }
                }
                Spacer()
            }
            .padding()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onAppear {
                Analytics.shared.track(.paywallViewed, properties: ["trigger": trigger, "market": settings.market.rawValue])
            }
            .onChange(of: entitlements.isPro) { _, isPro in
                if isPro { dismiss() }
            }
        }
    }

    private func priceCopy(for currency: HomeCurrency) -> String {
        switch currency {
        case .inr: return "149 INR / month or 999 INR / year · 14 day trial"
        case .usd: return "4.99 USD / month or 39.99 USD / year · 14 day trial"
        case .gbp: return "4.49 GBP / month or 34.99 GBP / year · 14 day trial"
        }
    }
}

struct WeeklyReviewView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var habits: [Habit]
    @Query private var settingsList: [UserSettings]
    @State private var card = 0
    @State private var startedAt = Date()

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        let active = habits.filter { $0.state == .active }
        VStack(alignment: .leading, spacing: 16) {
            Text("Weekly review")
                .font(.largeTitle.bold())
            if card == 0 {
                Text("This week's dividends")
                    .font(.title2)
                ForEach(active) { habit in
                    let dividend = HabitEngine.dividend(for: habit, context: context)
                    Text("\(habit.name): \(dividend.isReady ? CurrencyFormatting.string(for: dividend.amount, currency: settings.currency) : "baseline still forming")")
                }
            } else if card == 1 {
                Text("Adherence")
                    .font(.title2)
                ForEach(active) { habit in
                    Text("\(habit.name): \(Int(HabitEngine.adherence(for: habit) * 100))%")
                }
            } else {
                Text("Tune next week")
                    .font(.title2)
                Text("Keep the habits that paid a dividend. If a cue slipped twice, use the smaller version for 3 days.")
            }
            Spacer()
            Button(card == 2 ? "Done" : "Next") {
                if card == 2 {
                    for habit in active {
                        HabitEngine.applyDividendToGoal(habit: habit, context: context)
                    }
                    Analytics.shared.track(.weeklyReviewCompleted, properties: ["duration_s": "\(Int(Date().timeIntervalSince(startedAt)))"])
                    dismiss()
                } else {
                    card += 1
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}
