import Foundation
import SwiftData

struct CaptureDraft {
    var amount: Decimal
    var date: Date = Date()
    var merchant: String = ""
    var upiHandle: String = ""
    var categoryName: String?
    var needWant: NeedWant = .unset
    var note: String = ""
    var source: TransactionSource = .manual
    var isCredit: Bool = false
    var billData: Data?
}

enum CaptureService {
    @discardableResult
    static func save(_ draft: CaptureDraft, context: ModelContext) -> (transaction: Transaction, duplicate: PendingDuplicate?) {
        let category = draft.categoryName ?? CategoryEngine.categorize(
            merchant: draft.merchant,
            upiHandle: draft.upiHandle,
            note: draft.note,
            context: context
        )

        let transaction = Transaction(
            amount: draft.amount,
            date: draft.date,
            merchant: draft.merchant,
            upiHandle: draft.upiHandle,
            categoryName: category,
            needWant: draft.needWant,
            note: draft.note,
            source: draft.source,
            isCredit: draft.isCredit
        )
        context.insert(transaction)

        if let data = draft.billData {
            let bill = BillImage(imageData: data)
            bill.transaction = transaction
            transaction.bill = bill
            context.insert(bill)
        }

        if !draft.merchant.isEmpty || !draft.upiHandle.isEmpty {
            CategoryEngine.remember(
                merchant: draft.merchant,
                upiHandle: draft.upiHandle,
                categoryName: category,
                context: context
            )
        }

        applyRoundUpIfNeeded(for: transaction, context: context)
        let duplicate = DuplicateMerger.registerIfNeeded(incoming: transaction, context: context)
        HabitEngine.evaluateAutoCheckIns(on: draft.date, context: context)
        try? context.save()

        Analytics.shared.track(
            .expenseLogged,
            properties: [
                "source": draft.source.rawValue,
                "amount_band": AmountBand.from(amount: draft.amount, currency: Persistence.settings(in: context).currency).rawValue
            ]
        )
        return (transaction, duplicate)
    }

    static func recategorize(_ transaction: Transaction, to categoryName: String, context: ModelContext) {
        let previous = transaction.categoryName
        transaction.categoryName = categoryName
        CategoryEngine.remember(
            merchant: transaction.merchant,
            upiHandle: transaction.upiHandle,
            categoryName: categoryName,
            context: context
        )
        try? context.save()
        Analytics.shared.track(.categoryCorrected, properties: ["from": previous, "to": categoryName])
    }

    static func applyRoundUpIfNeeded(for transaction: Transaction, context: ModelContext) {
        guard transaction.isActiveSpend else { return }
        let habits = ((try? context.fetch(FetchDescriptor<Habit>())) ?? []).filter {
            $0.state == .active && $0.template == .roundUpToGoal
        }
        guard !habits.isEmpty else { return }

        var amount = transaction.amount
        var rounded = Decimal()
        NSDecimalRound(&rounded, &amount, 0, .up)
        let delta = rounded - transaction.amount
        guard delta > 0 else { return }

        let goal = Persistence.goal(in: context)
        goal.collectedAmount += delta
        context.insert(GoalContribution(amount: delta, source: "roundup", note: transaction.displayName))
    }
}
