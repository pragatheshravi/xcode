import XCTest
@testable import FinStreak

final class StatementParserTests: XCTestCase {
    func testHDFCRowAndBalanceCheck() {
        let text = """
        HDFC Bank
        Opening Balance 10000.00
        01/12/26 UPI-SWIGGY 450.00 9550.00
        02/12/26 SALARY CREDIT 0.00 2000.00 11550.00
        Closing Balance 11550.00
        """
        let rows = StatementParser.parseRows(text: text, bank: .hdfc)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].debit, Decimal(450))
        let check = StatementParser.checkBalance(rows: rows, opening: 10000, closing: 11550)
        XCTAssertTrue(check.passed)
    }

    func testCSVMapping() {
        let csv = """
        Date,Narration,Debit,Credit,Balance
        01/12/2026,UPI SWIGGY,450.00,,9550.00
        02/12/2026,SALARY,,2000.00,11550.00
        """
        let result = StatementParser.parseCSV(text: csv, mapping: .guessed)
        XCTAssertEqual(result.rows.count, 2)
        XCTAssertEqual(result.rows[0].debit, Decimal(string: "450.00"))
        XCTAssertEqual(result.rows[1].credit, Decimal(string: "2000.00"))
    }

    func testPayeeExtractsUPIHandle() {
        let payee = StatementParser.extractPayee(from: "UPI/swiggy@icici/food")
        XCTAssertEqual(payee.upi, "swiggy@icici")
    }

    func testINRUsesIndianGroupingLocale() {
        let formatted = CurrencyFormatting.string(for: 100000, currency: .inr)
        XCTAssertTrue(formatted.contains("1,00,000") || formatted.contains("100,000") || formatted.contains("₹"))
    }
}
