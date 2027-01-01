import Foundation
import SwiftData

enum CategoryEngine {
    static let keywordMap: [(pattern: String, category: String)] = [
        ("swiggy", "Food delivery"),
        ("zomato", "Food delivery"),
        ("uber eats", "Food delivery"),
        ("doordash", "Food delivery"),
        ("deliveroo", "Food delivery"),
        ("starbucks", "Coffee and snacks"),
        ("costa", "Coffee and snacks"),
        ("chai", "Coffee and snacks"),
        ("cafe", "Coffee and snacks"),
        ("coffee", "Coffee and snacks"),
        ("blinkit", "Groceries"),
        ("zepto", "Groceries"),
        ("bigbasket", "Groceries"),
        ("tesco", "Groceries"),
        ("sainsbury", "Groceries"),
        ("walmart", "Groceries"),
        ("whole foods", "Groceries"),
        ("uber", "Transport"),
        ("ola", "Transport"),
        ("lyft", "Transport"),
        ("tfl", "Transport"),
        ("shell", "Fuel"),
        ("hpcl", "Fuel"),
        ("bp ", "Fuel"),
        ("apollo", "Pharmacy"),
        ("cvs", "Pharmacy"),
        ("boots", "Pharmacy"),
        ("netflix", "Subscriptions"),
        ("spotify", "Subscriptions"),
        ("amazon prime", "Subscriptions"),
        ("electricity", "Bills and utilities"),
        ("bescom", "Bills and utilities"),
        ("rent", "Rent and housing"),
        ("amazon", "Shopping"),
        ("flipkart", "Shopping"),
        ("myntra", "Shopping")
    ]

    static func categorize(
        merchant: String,
        upiHandle: String,
        note: String,
        context: ModelContext
    ) -> String {
        let haystack = [merchant, upiHandle, note]
            .joined(separator: " ")
            .lowercased()

        if let rules = try? context.fetch(FetchDescriptor<CategoryRule>()) {
            for rule in rules {
                if !rule.pattern.isEmpty, haystack.contains(rule.pattern.lowercased()) {
                    return rule.categoryName
                }
            }
        }

        let keys = [merchant, upiHandle]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        if let memories = try? context.fetch(FetchDescriptor<MerchantMemory>()) {
            for key in keys {
                if let match = memories.first(where: { $0.key == key }) {
                    match.lastUsedAt = Date()
                    return match.categoryName
                }
            }
        }

        for item in keywordMap where haystack.contains(item.pattern) {
            return item.category
        }

        return "Other"
    }

    static func remember(merchant: String, upiHandle: String, categoryName: String, context: ModelContext) {
        let keys = [merchant, upiHandle]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard !keys.isEmpty else { return }

        let memories = (try? context.fetch(FetchDescriptor<MerchantMemory>())) ?? []
        for key in keys {
            if let existing = memories.first(where: { $0.key == key }) {
                existing.categoryName = categoryName
                existing.lastUsedAt = Date()
            } else {
                context.insert(MerchantMemory(key: key, categoryName: categoryName))
            }
        }
    }

    static func suggestedCategory(context: ModelContext) -> String {
        let descriptor = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        let recent = ((try? context.fetch(descriptor)) ?? []).filter(\.isActiveSpend)
        return recent.first?.categoryName ?? "Other"
    }
}
