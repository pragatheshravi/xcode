import SwiftData
import SwiftUI

struct QuickAddView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSession
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @Query private var settingsList: [UserSettings]

    @State private var digits = ""
    @State private var categoryName = "Other"
    @State private var merchant = ""
    @State private var note = ""
    @State private var needWant: NeedWant = .unset
    @State private var startedAt = Date()

    var body: some View {
        let currency = settingsList.first?.currency ?? .usd
        NavigationStack {
            VStack(spacing: 16) {
                Text(displayAmount(currency: currency))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity)
                    .padding(.top)

                keypad

                Picker("Category", selection: $categoryName) {
                    ForEach(categories) { category in
                        Text(category.name).tag(category.name)
                    }
                }
                TextField("Merchant", text: $merchant)
                    .textFieldStyle(.roundedBorder)
                TextField("Note", text: $note)
                    .textFieldStyle(.roundedBorder)
                Picker("Need or want", selection: $needWant) {
                    ForEach(NeedWant.allCases) { tag in
                        Text(tag.label).tag(tag)
                    }
                }
                .pickerStyle(.segmented)

                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(amount == 0)
            }
            .padding()
            .navigationTitle("Quick add")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onAppear {
                startedAt = Date()
                categoryName = CategoryEngine.suggestedCategory(context: context)
            }
        }
    }

    private var amount: Decimal {
        Decimal(string: digits.isEmpty ? "0" : digits) ?? 0
    }

    private func displayAmount(currency: HomeCurrency) -> String {
        CurrencyFormatting.string(for: amount, currency: currency)
    }

    private var keypad: some View {
        let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "⌫"]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 12) {
            ForEach(keys, id: \.self) { key in
                Button(key) { tap(key) }
                    .font(.title)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func tap(_ key: String) {
        if key == "⌫" {
            if !digits.isEmpty { digits.removeLast() }
        } else if key == "." {
            if !digits.contains(".") { digits += digits.isEmpty ? "0." : "." }
        } else if digits.count < 10 {
            digits += key
        }
    }

    private func save() {
        let result = CaptureService.save(
            CaptureDraft(amount: amount, merchant: merchant, categoryName: categoryName, needWant: needWant, note: note, source: .manual),
            context: context
        )
        let duration = Int(Date().timeIntervalSince(startedAt) * 1000)
        Analytics.shared.track(.expenseLogged, properties: ["source": "manual", "duration_ms": "\(duration)"])
        refreshWidgetSnapshot(context: context)
        if let duplicate = result.duplicate {
            session.pendingDuplicate = duplicate
        }
        dismiss()
    }
}

struct DuplicateMergeSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var pending: PendingDuplicate
    @State private var merged = false

    var body: some View {
        VStack(spacing: 16) {
            Text("Possible duplicate")
                .font(.title.bold())
            Text("The same amount arrived from two sources within 10 minutes.")
            if merged {
                Button("Undo merge") {
                    DuplicateMerger.undo(pending: pending, context: context)
                    merged = false
                }
            } else {
                Button("Merge") {
                    DuplicateMerger.merge(pending: pending, context: context)
                    merged = true
                }
                .buttonStyle(.borderedProminent)
            }
            Button("Keep both") { dismiss() }
        }
        .padding()
        .presentationDetents([.medium])
    }
}
