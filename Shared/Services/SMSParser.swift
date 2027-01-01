import Foundation

struct ParsedAlert: Equatable {
    var bankID: String
    var bankName: String
    var amount: Decimal
    var isCredit: Bool
    var merchant: String
    var upiHandle: String
    var date: Date
    var succeeded: Bool
}

struct SMSParserRules: Decodable {
    struct Bank: Decodable {
        var id: String
        var name: String
        var detect: [String]
        var forceDebit: [String]
        var forceCredit: [String]
        var amountPatterns: [String]
        var merchantPatterns: [String]
        var datePatterns: [String]
    }

    struct Shared: Decodable {
        var debitWords: [String]
        var creditWords: [String]
        var ignoreWords: [String]
    }

    var version: Int
    var banks: [Bank]
    var shared: Shared
}

enum SMSParser {
    static let rules: SMSParserRules = loadRules()

    static func parse(_ text: String, now: Date = Date()) -> ParsedAlert? {
        let lowered = text.lowercased()
        if rules.shared.ignoreWords.contains(where: { lowered.contains($0) }) {
            return nil
        }

        let bank = detectBank(in: lowered) ?? SMSParserRules.Bank(
            id: "generic",
            name: "Bank",
            detect: [],
            forceDebit: [],
            forceCredit: [],
            amountPatterns: [
                "(?:rs\\.?|inr|₹)\\s*([0-9,]+(?:\\.[0-9]+)?)",
                "debited by\\s*([0-9,]+(?:\\.[0-9]+)?)"
            ],
            merchantPatterns: [
                "to\\s+vpa\\s+([A-Za-z0-9._-]+@[A-Za-z0-9]+)",
                "vpa\\s+([A-Za-z0-9._-]+@[A-Za-z0-9]+)",
                "to\\s+([A-Za-z0-9 .@_-]+?)(?:\\s+on|\\s+ref|$)",
                "trf to\\s+([A-Za-z0-9 .@_-]+?)(?:\\s+ref|$)"
            ],
            datePatterns: [
                "(\\d{2}[/-]\\d{2}[/-]\\d{2,4})",
                "(\\d{2}-[A-Za-z]{3}-\\d{2,4})",
                "(\\d{2}[A-Za-z]{3}\\d{2})"
            ]
        )

        guard let amount = firstAmount(in: text, patterns: bank.amountPatterns), amount > 0 else {
            return ParsedAlert(
                bankID: bank.id,
                bankName: bank.name,
                amount: 0,
                isCredit: false,
                merchant: "",
                upiHandle: "",
                date: now,
                succeeded: false
            )
        }

        let isCredit = directionIsCredit(text: lowered, bank: bank)
        let merchantRaw = firstMatch(in: text, patterns: bank.merchantPatterns) ?? ""
        let cleaned = cleanMerchant(merchantRaw)
        let upi = cleaned.contains("@") ? cleaned : (firstMatch(in: text, patterns: ["([A-Za-z0-9._-]+@[A-Za-z0-9]+)"]) ?? "")
        let date = firstDate(in: text, patterns: bank.datePatterns) ?? now

        return ParsedAlert(
            bankID: bank.id,
            bankName: bank.name,
            amount: amount,
            isCredit: isCredit,
            merchant: upi.isEmpty ? cleaned : cleaned.replacingOccurrences(of: upi, with: "").trimmingCharacters(in: .whitespaces),
            upiHandle: upi,
            date: date,
            succeeded: true
        )
    }

    static func detectBank(in lowered: String) -> SMSParserRules.Bank? {
        rules.banks.first { bank in
            bank.detect.contains { lowered.contains($0) }
        }
    }

    private static func directionIsCredit(text: String, bank: SMSParserRules.Bank) -> Bool {
        if bank.forceCredit.contains(where: { text.contains($0) }) && !bank.forceDebit.contains(where: { text.contains($0) }) {
            return true
        }
        if bank.forceDebit.contains(where: { text.contains($0) }) {
            return false
        }

        let debitIndex = firstIndex(of: rules.shared.debitWords, in: text)
        let creditIndex = firstIndex(of: rules.shared.creditWords, in: text)
        switch (debitIndex, creditIndex) {
        case let (d?, c?):
            return c < d
        case (nil, .some):
            return true
        default:
            return false
        }
    }

    private static func firstIndex(of words: [String], in text: String) -> Int? {
        words.compactMap { word -> Int? in
            guard let range = text.range(of: word) else { return nil }
            return text.distance(from: text.startIndex, to: range.lowerBound)
        }.min()
    }

    private static func firstAmount(in text: String, patterns: [String]) -> Decimal? {
        for pattern in patterns {
            if let raw = firstMatch(in: text, patterns: [pattern]) {
                let normalized = raw.replacingOccurrences(of: ",", with: "")
                if let value = Decimal(string: normalized) {
                    return value
                }
            }
        }
        return nil
    }

    private static func firstDate(in text: String, patterns: [String]) -> Date? {
        for pattern in patterns {
            if let raw = firstMatch(in: text, patterns: [pattern]), let date = parseDate(raw) {
                return date
            }
        }
        return nil
    }

    static func parseDate(_ raw: String) -> Date? {
        let formats = ["dd/MM/yy", "dd/MM/yyyy", "dd-MM-yy", "dd-MM-yyyy", "dd-MMM-yy", "dd-MMM-yyyy", "ddMMMyy", "yyyy-MM-dd", "dd.MM.yyyy", "dd MMM yyyy"]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: raw) {
                return date
            }
        }
        return nil
    }

    private static func firstMatch(in text: String, patterns: [String]) -> String? {
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: range), match.numberOfRanges > 1,
               let swiftRange = Range(match.range(at: 1), in: text) {
                return String(text[swiftRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private static func cleanMerchant(_ value: String) -> String {
        var cleaned = value.replacingOccurrences(of: "Not You?", with: "", options: .caseInsensitive)
        let suffixes = ["axis bank", "hdfc bank", "icici bank", "kotak bank", "kotak", "sbi"]
        let lowered = cleaned.lowercased()
        for suffix in suffixes where lowered.hasSuffix(suffix) {
            cleaned = String(cleaned.dropLast(suffix.count))
            break
        }
        return cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " .;,-"))
    }

    private static func loadRules() -> SMSParserRules {
        let bundles = [Bundle.main, Bundle(for: BundleToken.self)]
        for bundle in bundles {
            if let url = bundle.url(forResource: "sms-parser-rules", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode(SMSParserRules.self, from: data) {
                return decoded
            }
        }
        return SMSParserRules(
            version: 1,
            banks: [],
            shared: .init(debitWords: ["debited", "spent", "sent"], creditWords: ["credited", "received"], ignoreWords: ["otp"])
        )
    }
}

private final class BundleToken {}
