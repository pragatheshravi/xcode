import Foundation
import SwiftData

enum DuplicateMerger {
    static func findMatch(for incoming: Transaction, in context: ModelContext) -> Transaction? {
        let windowStart = incoming.date.addingTimeInterval(-AppConstants.duplicateWindow)
        let windowEnd = incoming.date.addingTimeInterval(AppConstants.duplicateWindow)
        let amount = incoming.amount
        let descriptor = FetchDescriptor<Transaction>()
        let all = ((try? context.fetch(descriptor)) ?? []).filter(\.isActiveSpend)
        return all.first { candidate in
            candidate.id != incoming.id
                && candidate.amount == amount
                && candidate.date >= windowStart
                && candidate.date <= windowEnd
                && candidate.source != incoming.source
        }
    }

    static func registerIfNeeded(incoming: Transaction, context: ModelContext) -> PendingDuplicate? {
        guard let match = findMatch(for: incoming, in: context) else { return nil }
        let pending = PendingDuplicate(existingID: match.id, incomingID: incoming.id)
        context.insert(pending)
        return pending
    }

    static func merge(pending: PendingDuplicate, context: ModelContext) {
        let transactions = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        guard
            let existing = transactions.first(where: { $0.id == pending.existingID }),
            let incoming = transactions.first(where: { $0.id == pending.incomingID })
        else { return }

        if existing.merchant.isEmpty { existing.merchant = incoming.merchant }
        if existing.upiHandle.isEmpty { existing.upiHandle = incoming.upiHandle }
        if existing.note.isEmpty { existing.note = incoming.note }
        if existing.bill == nil, let bill = incoming.bill {
            existing.bill = bill
            bill.transaction = existing
        }
        incoming.mergedIntoID = existing.id
        pending.resolved = true
        try? context.save()
    }

    static func undo(pending: PendingDuplicate, context: ModelContext) {
        let transactions = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        if let incoming = transactions.first(where: { $0.id == pending.incomingID }) {
            incoming.mergedIntoID = nil
        }
        pending.resolved = false
        try? context.save()
    }

    static func statementDuplicate(date: Date, amount: Decimal, context: ModelContext) -> Bool {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let transactions = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).filter(\.isActiveSpend)
        return transactions.contains { tx in
            tx.amount == amount && calendar.startOfDay(for: tx.date) == day
        }
    }
}
