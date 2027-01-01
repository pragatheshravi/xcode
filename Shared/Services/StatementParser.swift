import Foundation
import PDFKit

enum StatementBank: String, CaseIterable, Identifiable {
    case hdfc
    case sbi
    case icici
    case axis
    case kotak
    case csv

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .hdfc: return "HDFC Bank"
        case .sbi: return "SBI"
        case .icici: return "ICICI Bank"
        case .axis: return "Axis Bank"
        case .kotak: return "Kotak"
        case .csv: return "CSV"
        }
    }
}

struct StatementRow: Equatable, Identifiable {
    var id = UUID()
    var date: Date
    var narration: String
    var debit: Decimal
    var credit: Decimal
    var balance: Decimal?
    var merchant: String
    var upiHandle: String
}

struct StatementParseResult {
    var bank: StatementBank
    var rows: [StatementRow]
    var openingBalance: Decimal?
    var closingBalance: Decimal?
    var balancePassed: Bool
    var gapAmount: Decimal
    var monthsCovered: Int
}

enum StatementParser {
    static func unlockPDF(data: Data, password: String?) -> PDFDocument? {
        guard let document = PDFDocument(data: data) else { return nil }
        if document.isLocked {
            guard let password, document.unlock(withPassword: password) else { return nil }
        }
        return document
    }

    static func text(from document: PDFDocument) -> String {
        (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
    }

    static func detectBank(in text: String) -> StatementBank {
        let lowered = text.lowercased()
        if lowered.contains("hdfc") { return .hdfc }
        if lowered.contains("state bank") || lowered.contains("sbi") { return .sbi }
        if lowered.contains("icici") { return .icici }
        if lowered.contains("axis") { return .axis }
        if lowered.contains("kotak") { return .kotak }
        return .csv
    }

    static func parsePDF(data: Data, password: String?) -> StatementParseResult? {
        guard let document = unlockPDF(data: data, password: password) else { return nil }
        let text = text(from: document)
        let bank = detectBank(in: text)
        let rows = parseRows(text: text, bank: bank)
        return finalize(rows: rows, bank: bank, text: text)
    }

    static func parseCSV(text: String, mapping: CSVMapping) -> StatementParseResult {
        let lines = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let headerLine = lines.first else {
            return finalize(rows: [], bank: .csv, text: text)
        }
        let headers = splitCSV(headerLine).map { $0.lowercased() }
        func index(_ name: String) -> Int? {
            headers.firstIndex(of: name.lowercased())
        }

        var rows: [StatementRow] = []
        for line in lines.dropFirst() {
            let cols = splitCSV(line)
            func value(_ name: String) -> String {
                guard let idx = index(name), idx < cols.count else { return "" }
                return cols[idx]
            }
            let dateRaw = value(mapping.dateColumn)
            guard let date = SMSParser.parseDate(dateRaw) ?? isoDate(dateRaw) else { continue }
            let narration = value(mapping.narrationColumn)
            let debit = decimal(value(mapping.debitColumn))
            let credit = decimal(value(mapping.creditColumn))
            let signed = decimal(value(mapping.amountColumn))
            let resolvedDebit = debit > 0 ? debit : (signed < 0 ? abs(signed) : 0)
            let resolvedCredit = credit > 0 ? credit : (signed > 0 ? signed : 0)
            let extracted = extractPayee(from: narration)
            rows.append(
                StatementRow(
                    date: date,
                    narration: narration,
                    debit: resolvedDebit,
                    credit: resolvedCredit,
                    balance: optionalDecimal(value(mapping.balanceColumn)),
                    merchant: extracted.merchant,
                    upiHandle: extracted.upi
                )
            )
        }
        return finalize(rows: rows, bank: .csv, text: text)
    }

    static func parseRows(text: String, bank: StatementBank) -> [StatementRow] {
        let lines = text.components(separatedBy: .newlines)
        var rows: [StatementRow] = []
        for line in lines {
            if let row = parseLine(line, bank: bank) {
                rows.append(row)
            }
        }
        return rows
    }

    static func parseLine(_ line: String, bank: StatementBank) -> StatementRow? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > 12 else { return nil }
        let datePattern: String
        switch bank {
        case .sbi:
            datePattern = "^(\\d{2}[ /-][A-Za-z]{3}[ /-]\\d{2,4}|\\d{2}[/-]\\d{2}[/-]\\d{2,4})"
        case .icici:
            datePattern = "^(\\d{2}[.-]\\d{2}[.-]\\d{2,4}|\\d{2}-[A-Za-z]{3}-\\d{2,4})"
        case .kotak:
            datePattern = "^(\\d{2}-[A-Za-z]{3}-\\d{2,4}|\\d{2}[/-]\\d{2}[/-]\\d{2,4})"
        default:
            datePattern = "^(\\d{2}[/-]\\d{2}[/-]\\d{2,4})"
        }

        guard let dateRaw = firstMatch(trimmed, pattern: datePattern),
              let date = SMSParser.parseDate(dateRaw.replacingOccurrences(of: ".", with: "/")) ?? SMSParser.parseDate(dateRaw)
        else { return nil }

        let amounts = moneyValues(in: trimmed)
        guard amounts.count >= 1 else { return nil }

        let balance = amounts.last
        var debit: Decimal = 0
        var credit: Decimal = 0
        let lowered = trimmed.lowercased()

        if amounts.count >= 3 {
            debit = amounts[amounts.count - 3]
            credit = amounts[amounts.count - 2]
        } else if amounts.count == 2 {
            if lowered.contains(" cr") || lowered.contains("(cr)") {
                credit = amounts[0]
            } else {
                debit = amounts[0]
            }
        } else if let only = amounts.first {
            if lowered.contains("cr") { credit = only } else { debit = only }
        }

        if debit == 0 && credit == 0 { return nil }

        let narration = trimmed
            .replacingOccurrences(of: dateRaw, with: "")
            .trimmingCharacters(in: .whitespaces)
        let extracted = extractPayee(from: narration)
        return StatementRow(
            date: date,
            narration: narration,
            debit: debit,
            credit: credit,
            balance: balance,
            merchant: extracted.merchant,
            upiHandle: extracted.upi
        )
    }

    static func extractPayee(from narration: String) -> (merchant: String, upi: String) {
        if let upi = firstMatch(narration, pattern: "([A-Za-z0-9._-]+@[A-Za-z0-9]+)") {
            return (upi, upi)
        }
        let tokens = narration
            .replacingOccurrences(of: "/", with: " ")
            .components(separatedBy: .whitespaces)
            .filter { $0.count > 2 && !$0.contains(where: \.isNumber) }
        let merchant = tokens.suffix(3).joined(separator: " ")
        return (merchant, "")
    }

    static func checkBalance(rows: [StatementRow], opening: Decimal?, closing: Decimal?) -> (passed: Bool, gap: Decimal) {
        guard let opening, let closing else {
            if let first = rows.first?.balance, let last = rows.last?.balance {
                let computed = first + rows.dropFirst().reduce(Decimal(0)) { $0 + $1.credit - $1.debit }
                // first balance is after first row; reconstruct opening
                let reconstructedOpening = first - (rows.first?.credit ?? 0) + (rows.first?.debit ?? 0)
                let reconstructedClose = reconstructedOpening + rows.reduce(Decimal(0)) { $0 + $1.credit - $1.debit }
                let gap = reconstructedClose - last
                _ = computed
                return (gap == 0, gap)
            }
            return (false, 0)
        }
        let computed = opening + rows.reduce(Decimal(0)) { $0 + $1.credit - $1.debit }
        let gap = computed - closing
        return (gap == 0, gap)
    }

    private static func finalize(rows: [StatementRow], bank: StatementBank, text: String) -> StatementParseResult {
        let opening = firstMatch(text, pattern: "(?:opening balance|brought forward|b/f)[^0-9]*([0-9,]+\\.\\d{2})").flatMap(decimalOptional)
        let closing = firstMatch(text, pattern: "(?:closing balance|carried forward|c/f)[^0-9]*([0-9,]+\\.\\d{2})").flatMap(decimalOptional)
            ?? rows.last?.balance
        let check = checkBalance(rows: rows, opening: opening, closing: closing)
        let months = Set(rows.map { DateFormatting.monthKey(for: $0.date) }).count
        return StatementParseResult(
            bank: bank,
            rows: rows,
            openingBalance: opening,
            closingBalance: closing,
            balancePassed: check.passed,
            gapAmount: check.gap,
            monthsCovered: min(months, AppConstants.statementMaxMonths)
        )
    }

    private static func moneyValues(in line: String) -> [Decimal] {
        let pattern = "([0-9]{1,3}(?:,[0-9]{2,3})+(?:\\.\\d{2})|[0-9]+\\.\\d{2})"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        return regex.matches(in: line, range: range).compactMap { match in
            guard let swiftRange = Range(match.range(at: 1), in: line) else { return nil }
            return Decimal(string: String(line[swiftRange]).replacingOccurrences(of: ",", with: ""))
        }
    }

    private static func firstMatch(_ text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1,
              let swiftRange = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[swiftRange])
    }

    private static func splitCSV(_ line: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        for char in line {
            if char == "\"" {
                inQuotes.toggle()
            } else if char == ",", !inQuotes {
                result.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(char)
            }
        }
        result.append(current.trimmingCharacters(in: .whitespaces))
        return result
    }

    private static func decimal(_ raw: String) -> Decimal {
        Decimal(string: raw.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "₹", with: "").trimmingCharacters(in: .whitespaces)) ?? 0
    }

    private static func optionalDecimal(_ raw: String) -> Decimal? {
        let value = decimal(raw)
        return raw.isEmpty ? nil : value
    }

    private static func decimalOptional(_ raw: String) -> Decimal? {
        Decimal(string: raw.replacingOccurrences(of: ",", with: ""))
    }

    private static func isoDate(_ raw: String) -> Date? {
        SMSParser.parseDate(raw)
    }
}

struct CSVMapping {
    var dateColumn: String
    var narrationColumn: String
    var debitColumn: String
    var creditColumn: String
    var amountColumn: String
    var balanceColumn: String

    static let guessed = CSVMapping(
        dateColumn: "date",
        narrationColumn: "narration",
        debitColumn: "debit",
        creditColumn: "credit",
        amountColumn: "amount",
        balanceColumn: "balance"
    )
}
