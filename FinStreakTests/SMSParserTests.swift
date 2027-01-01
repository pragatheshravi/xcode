import XCTest
@testable import FinStreak

final class SMSParserTests: XCTestCase {
    func testHDFCUPIDebit() {
        let text = "Sent Rs.250.00 From HDFC Bank A/C *1234 To SWIGGY On 05/11/26 Ref 412345678901"
        let parsed = SMSParser.parse(text)
        XCTAssertEqual(parsed?.succeeded, true)
        XCTAssertEqual(parsed?.bankID, "hdfc")
        XCTAssertEqual(parsed?.amount, Decimal(250))
        XCTAssertEqual(parsed?.isCredit, false)
        XCTAssertEqual(parsed?.merchant, "SWIGGY")
    }

    func testSBIAmountWithoutCurrencyPrefix() {
        let text = "Dear UPI user A/C X9876 debited by 300.0 on date 05Nov26 trf to UBER INDIA Refno 412345678904. -SBI"
        let parsed = SMSParser.parse(text)
        XCTAssertEqual(parsed?.succeeded, true)
        XCTAssertEqual(parsed?.bankID, "sbi")
        XCTAssertEqual(parsed?.amount, Decimal(string: "300.0"))
        XCTAssertEqual(parsed?.merchant, "UBER INDIA")
    }

    func testICICIDebitWithCreditedCounterparty() {
        let text = "ICICI Bank Acct XX123 debited for Rs 250.00 on 05-Nov-26; Swiggy credited. UPI:412345678901."
        let parsed = SMSParser.parse(text)
        XCTAssertEqual(parsed?.succeeded, true)
        XCTAssertEqual(parsed?.isCredit, false)
        XCTAssertEqual(parsed?.merchant, "Swiggy")
    }

    func testAxisUPIMerchant() {
        let text = "INR 750.00 debited A/c no. XX1234 05-11-26 UPI/P2M/412345678906/BLINKIT Axis Bank"
        let parsed = SMSParser.parse(text)
        XCTAssertEqual(parsed?.succeeded, true)
        XCTAssertEqual(parsed?.amount, Decimal(750))
        XCTAssertEqual(parsed?.merchant, "BLINKIT")
    }

    func testKotakCredit() {
        let text = "Received Rs.450.00 in your Kotak Bank AC X5678 from anita@oksbi on 05-11-26.UPI Ref:412345678908."
        let parsed = SMSParser.parse(text)
        XCTAssertEqual(parsed?.succeeded, true)
        XCTAssertEqual(parsed?.isCredit, true)
        XCTAssertEqual(parsed?.upiHandle, "anita@oksbi")
    }

    func testOTPIgnored() {
        XCTAssertNil(SMSParser.parse("Your OTP is 123456. Do not share."))
    }
}
