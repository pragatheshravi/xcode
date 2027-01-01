import SwiftData
import SwiftUI
import UIKit

struct SpendingView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @Query private var settingsList: [UserSettings]
    @State private var range: SpendRange = .month
    @State private var selectedCategory: String?

    enum SpendRange: String, CaseIterable, Identifiable {
        case week, month
        var id: String { rawValue }
    }

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        let filtered = visibleTransactions
        NavigationStack {
            List {
                Section {
                    Picker("Range", selection: $range) {
                        Text("Week").tag(SpendRange.week)
                        Text("Month").tag(SpendRange.month)
                    }
                    .pickerStyle(.segmented)
                    Text(CurrencyFormatting.string(for: total(filtered), currency: settings.currency))
                        .font(.largeTitle.bold())
                }

                Section("Categories") {
                    ForEach(categories) { category in
                        let spent = spend(for: category.name)
                        Button {
                            selectedCategory = selectedCategory == category.name ? nil : category.name
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Label(category.name, systemImage: category.icon)
                                    Spacer()
                                    Text(CurrencyFormatting.string(for: spent, currency: settings.currency))
                                }
                                if category.monthlyLimit > 0 {
                                    LimitPacingBar(spent: spent, limit: category.monthlyLimit)
                                }
                            }
                        }
                        .swipeActions {
                            Button("Set limit") {
                                category.monthlyLimit = spent == 0 ? 100 : spent
                                try? context.save()
                            }
                        }
                    }
                }

                Section("Transactions") {
                    ForEach(grouped(filtered), id: \.day) { group in
                        Text(DateFormatting.day.string(from: group.day))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(group.items) { tx in
                            NavigationLink {
                                TransactionDetailView(transaction: tx)
                            } label: {
                                TransactionRow(transaction: tx, currency: settings.currency)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Spending")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink("Import") { StatementImportView() }
                }
                ToolbarItem(placement: .topBarTrailing) { CaptureMenuButton() }
            }
        }
    }

    private var visibleTransactions: [Transaction] {
        let calendar = Calendar.current
        return transactions.filter { tx in
            guard tx.mergedIntoID == nil else { return false }
            if let selectedCategory, tx.categoryName != selectedCategory { return false }
            switch range {
            case .week:
                return calendar.isDate(tx.date, equalTo: Date(), toGranularity: .weekOfYear)
            case .month:
                return calendar.isDate(tx.date, equalTo: Date(), toGranularity: .month)
            }
        }
    }

    private func total(_ items: [Transaction]) -> Decimal {
        items.filter(\.isActiveSpend).reduce(0) { $0 + $1.amount }
    }

    private func spend(for category: String) -> Decimal {
        let calendar = Calendar.current
        return transactions
            .filter { $0.isActiveSpend && $0.categoryName == category && calendar.isDate($0.date, equalTo: Date(), toGranularity: .month) }
            .reduce(0) { $0 + $1.amount }
    }

    private func grouped(_ items: [Transaction]) -> [(day: Date, items: [Transaction])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: items) { calendar.startOfDay(for: $0.date) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0] ?? []) }
    }
}

struct LimitPacingBar: View {
    var spent: Decimal
    var limit: Decimal

    var body: some View {
        let calendar = Calendar.current
        let day = Decimal(calendar.component(.day, from: Date()))
        let days = Decimal(calendar.range(of: .day, in: .month, for: Date())?.count ?? 30)
        let pace = limit * day / days
        let spentValue = NSDecimalNumber(decimal: spent).doubleValue
        let limitValue = max(NSDecimalNumber(decimal: limit).doubleValue, 1)
        let paceValue = NSDecimalNumber(decimal: pace).doubleValue / limitValue

        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: min(spentValue / limitValue, 1))
            GeometryReader { proxy in
                Rectangle()
                    .fill(.orange)
                    .frame(width: 2, height: 8)
                    .offset(x: proxy.size.width * min(paceValue, 1))
            }
            .frame(height: 8)
            Text(spent > pace ? "Ahead of the month's straight line" : "On or under the month's straight line")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .accessibilityLabel("Category limit pacing")
    }
}

struct TransactionDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var transaction: Transaction
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @Query private var settingsList: [UserSettings]

    var body: some View {
        let currency = settingsList.first?.currency ?? .usd
        Form {
            Section {
                Text(CurrencyFormatting.string(for: transaction.amount, currency: currency))
                    .font(.largeTitle.bold())
                TextField("Merchant or UPI handle", text: $transaction.merchant)
                Text(DateFormatting.dayTime.string(from: transaction.date))
                Text("Source: \(transaction.source.badge)")
            }
            Section("Category") {
                Picker("Category", selection: $transaction.categoryName) {
                    ForEach(categories) { category in
                        Text(category.name).tag(category.name)
                    }
                }
                .onChange(of: transaction.categoryName) { _, newValue in
                    CaptureService.recategorize(transaction, to: newValue, context: context)
                }
            }
            Section("Need or want") {
                Picker("Tag", selection: $transaction.needWantRaw) {
                    ForEach(NeedWant.allCases) { tag in
                        Text(tag.label).tag(tag.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            }
            Section("Note") {
                TextField("Note", text: $transaction.note)
            }
            if let data = transaction.bill?.imageData, let image = UIImage(data: data) {
                Section("Bill") {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                    Button("Delete bill", role: .destructive) {
                        if let bill = transaction.bill {
                            context.delete(bill)
                            transaction.bill = nil
                            try? context.save()
                        }
                    }
                }
            }
            Section {
                Button("Delete entry", role: .destructive) {
                    context.delete(transaction)
                    try? context.save()
                    dismiss()
                }
            }
        }
        .navigationTitle("Entry")
    }
}
