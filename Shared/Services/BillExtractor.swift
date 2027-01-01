import Foundation
import SwiftData
import UIKit
import Vision

struct ExtractedBill: Equatable {
    var merchant: String
    var date: Date?
    var total: Decimal?
    var taxTotal: Decimal?
    var merchantConfidence: Float
    var dateConfidence: Float
    var totalConfidence: Float
    var taxConfidence: Float
    var rawText: String
}

enum BillExtractor {
    static func extract(from imageData: Data) async throws -> ExtractedBill {
        let request = RecognizeDocumentsRequest()
        let observations = try await request.perform(on: imageData)
        let document = observations.first?.document
        var transcript = document?.text.transcript ?? ""
        if transcript.isEmpty {
            var textRequest = RecognizeTextRequest()
            textRequest.recognitionLevel = .accurate
            let textObservations = try await textRequest.perform(on: imageData)
            transcript = textObservations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }
        let lines = transcript
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let merchant = lines.first(where: { line in
            let lower = line.lowercased()
            return line.count >= 3 && !lower.contains("gst") && !lower.contains("invoice") && !lower.contains("tax")
        }) ?? ""

        let amounts = extractAmounts(from: transcript)
        let total = pickTotal(from: transcript, amounts: amounts)
        let tax = pickTax(from: transcript, amounts: amounts)
        let date = extractDate(from: transcript, document: document)

        return ExtractedBill(
            merchant: merchant,
            date: date,
            total: total,
            taxTotal: tax,
            merchantConfidence: merchant.isEmpty ? 0.2 : 0.8,
            dateConfidence: date == nil ? 0.3 : 0.85,
            totalConfidence: total == nil ? 0.2 : 0.9,
            taxConfidence: tax == nil ? 0.4 : 0.75,
            rawText: transcript
        )
    }

    static func extractAmounts(from text: String) -> [Decimal] {
        let pattern = "(?:rs\\.?|inr|₹|\\$|£)?\\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\\.[0-9]{1,2})|[0-9]+(?:\\.[0-9]{1,2})?)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: range).compactMap { match in
            guard match.numberOfRanges > 1, let swiftRange = Range(match.range(at: 1), in: text) else { return nil }
            let raw = String(text[swiftRange]).replacingOccurrences(of: ",", with: "")
            return Decimal(string: raw)
        }
    }

    static func pickTotal(from text: String, amounts: [Decimal]) -> Decimal? {
        let lines = text.lowercased().components(separatedBy: .newlines)
        for line in lines.reversed() {
            if line.contains("grand total") || line.contains("amount due") || line.contains("total") {
                if let amount = extractAmounts(from: line).last {
                    return amount
                }
            }
        }
        return amounts.max()
    }

    static func pickTax(from text: String, amounts: [Decimal]) -> Decimal? {
        let lines = text.lowercased().components(separatedBy: .newlines)
        for line in lines {
            if line.contains("gst") || line.contains("tax") || line.contains("vat") {
                if let amount = extractAmounts(from: line).last {
                    return amount
                }
            }
        }
        _ = amounts
        return nil
    }

    static func extractDate(from text: String, document: DocumentObservation.Container?) -> Date? {
        _ = document
        let patterns = [
            "\\b(\\d{2}[/-]\\d{2}[/-]\\d{2,4})\\b",
            "\\b(\\d{2}-[A-Za-z]{3}-\\d{2,4})\\b",
            "\\b(\\d{4}-\\d{2}-\\d{2})\\b",
            "\\b(\\d{2} [A-Za-z]{3} \\d{4})\\b"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
               let range = Range(match.range(at: 1), in: text),
               let date = SMSParser.parseDate(String(text[range])) {
                return date
            }
        }
        return nil
    }
}

enum BillMatcher {
    static func match(amount: Decimal, date: Date, context: ModelContext) -> Transaction? {
        let calendar = Calendar.current
        let transactions = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).filter { $0.isActiveSpend && $0.bill == nil }
        return transactions.first { tx in
            tx.amount == amount && abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: tx.date), to: calendar.startOfDay(for: date)).day ?? 99) <= 1
        }
    }
}
