import Foundation
import SwiftData

struct StatementReport {
    var moneyIn: Decimal
    var moneyOut: Decimal
    var spendByCategory: [(String, Decimal)]
    var topMerchants: [(String, Decimal)]
    var recurring: [(String, Decimal)]
    var monthOverMonth: Decimal
    var suggestions: [HabitSuggestion]
}

enum StatementImportService {
    static func canImport(settings: UserSettings) -> Bool {
        settings.isPro || settings.statementImportCount < AppConstants.freeStatementImports
    }

    @discardableResult
    static func importResult(
        _ result: StatementParseResult,
        originalData: Data?,
        keepOriginal: Bool,
        context: ModelContext
    ) -> StatementReport {
        let cutoff = Calendar.current.date(byAdding: .month, value: -AppConstants.statementMaxMonths, to: Date()) ?? Date.distantPast
        var imported: [Transaction] = []

        for row in result.rows where row.date >= cutoff {
            let amount = row.debit > 0 ? row.debit : row.credit
            guard amount > 0 else { continue }
            if DuplicateMerger.statementDuplicate(date: row.date, amount: amount, context: context) {
                continue
            }
            let category = CategoryEngine.categorize(
                merchant: row.merchant,
                upiHandle: row.upiHandle,
                note: row.narration,
                context: context
            )
            let tx = Transaction(
                amount: amount,
                date: row.date,
                merchant: row.merchant,
                upiHandle: row.upiHandle,
                categoryName: category,
                note: row.narration,
                source: .statement,
                isCredit: row.credit > 0 && row.debit == 0
            )
            context.insert(tx)
            imported.append(tx)
        }

        let record = StatementImportRecord(
            bank: result.bank.displayName,
            months: result.monthsCovered,
            rowCount: result.rows.count,
            balancePassed: result.balancePassed,
            gapAmount: result.gapAmount,
            keptOriginal: keepOriginal
        )
        if keepOriginal {
            record.keptFileData = originalData
        }
        context.insert(record)

        let settings = Persistence.settings(in: context)
        settings.statementImportCount += 1
        settings.keepStatementFiles = keepOriginal

        for habit in (try? context.fetch(FetchDescriptor<Habit>())) ?? [] {
            HabitEngine.seedBaseline(for: habit, context: context)
        }

        try? context.save()

        Analytics.shared.track(
            .statementImported,
            properties: [
                "bank": result.bank.rawValue,
                "months": "\(result.monthsCovered)",
                "rows": "\(result.rows.count)",
                "balance": result.balancePassed ? "pass" : "gap"
            ]
        )

        return report(from: imported.isEmpty ? resultRowsAsTransactions(result, context: context) : imported, context: context)
    }

    static func report(from transactions: [Transaction], context: ModelContext) -> StatementReport {
        let spends = transactions.filter(\.isActiveSpend)
        let credits = transactions.filter(\.isCredit)
        let moneyIn = credits.reduce(Decimal(0)) { $0 + $1.amount }
        let moneyOut = spends.reduce(Decimal(0)) { $0 + $1.amount }

        var byCategory: [String: Decimal] = [:]
        var byMerchant: [String: Decimal] = [:]
        for tx in spends {
            byCategory[tx.categoryName, default: 0] += tx.amount
            byMerchant[tx.displayName, default: 0] += tx.amount
        }

        let topMerchants = byMerchant.sorted { $0.value > $1.value }.prefix(10).map { ($0.key, $0.value) }
        let spendByCategory = byCategory.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }

        var recurringMap: [String: [Decimal]] = [:]
        for tx in spends {
            recurringMap[tx.displayName, default: []].append(tx.amount)
        }
        let recurring = recurringMap.compactMap { name, amounts -> (String, Decimal)? in
            let grouped = Dictionary(grouping: amounts, by: { $0 })
            guard let match = grouped.first(where: { $0.value.count >= 3 }) else { return nil }
            return (name, match.key)
        }

        let calendar = Calendar.current
        let thisMonth = spends.filter { calendar.isDate($0.date, equalTo: Date(), toGranularity: .month) }.reduce(Decimal(0)) { $0 + $1.amount }
        let lastMonthDate = calendar.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        let lastMonth = spends.filter { calendar.isDate($0.date, equalTo: lastMonthDate, toGranularity: .month) }.reduce(Decimal(0)) { $0 + $1.amount }

        return StatementReport(
            moneyIn: moneyIn,
            moneyOut: moneyOut,
            spendByCategory: spendByCategory,
            topMerchants: Array(topMerchants),
            recurring: recurring,
            monthOverMonth: thisMonth - lastMonth,
            suggestions: HabitEngine.suggestions(from: spends, currency: Persistence.settings(in: context).currency)
        )
    }

    private static func resultRowsAsTransactions(_ result: StatementParseResult, context: ModelContext) -> [Transaction] {
        result.rows.map { row in
            Transaction(
                amount: row.debit > 0 ? row.debit : row.credit,
                date: row.date,
                merchant: row.merchant,
                upiHandle: row.upiHandle,
                categoryName: CategoryEngine.categorize(merchant: row.merchant, upiHandle: row.upiHandle, note: row.narration, context: context),
                note: row.narration,
                source: .statement,
                isCredit: row.credit > 0 && row.debit == 0
            )
        }
    }
}
