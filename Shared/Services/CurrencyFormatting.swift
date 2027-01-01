import Foundation

enum CurrencyFormatting {
    static func string(for amount: Decimal, currency: HomeCurrency, showSign: Bool = false) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency.rawValue
        formatter.locale = Locale(identifier: currency.localeIdentifier)
        formatter.maximumFractionDigits = 2
        formatter.minimumFractionDigits = amount.isInteger ? 0 : 2
        let number = NSDecimalNumber(decimal: amount)
        let formatted = formatter.string(from: number) ?? "\(currency.symbol)\(number)"
        if showSign, amount > 0 {
            return "+\(formatted)"
        }
        return formatted
    }

    static func compact(for amount: Decimal, currency: HomeCurrency) -> String {
        string(for: amount, currency: currency)
    }
}

private extension Decimal {
    var isInteger: Bool {
        var value = self
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        return rounded == self
    }
}

enum DateFormatting {
    static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    static let dayTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    static let monthYear: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "LLLL yyyy"
        return formatter
    }()

    static func startOfDay(_ date: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: date)
    }

    static func monthKey(for date: Date = Date(), calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", comps.year ?? 0, comps.month ?? 0)
    }
}
