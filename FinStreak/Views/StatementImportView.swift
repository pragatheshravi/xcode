import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct StatementImportView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsList: [UserSettings]
    var onImported: ((StatementReport) -> Void)?

    @State private var showImporter = false
    @State private var password = ""
    @State private var pendingPDF: Data?
    @State private var needsPassword = false
    @State private var parseResult: StatementParseResult?
    @State private var report: StatementReport?
    @State private var keepOriginal = false
    @State private var csvText: String?
    @State private var mapping = CSVMapping.guessed
    @State private var showMapping = false
    @State private var showPaperScan = false
    @State private var errorMessage: String?
    @State private var unlocked = false

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        Form {
            Section {
                Text("Statements are parsed on this iPhone. The password is never stored. The original file is deleted after import unless you keep it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !unlocked && settings.faceIDEnabled {
                Button("Unlock with Face ID to import") {
                    Task { unlocked = await FaceIDGate.authenticate(reason: "Import a bank statement") }
                }
            } else {
                Button("Choose PDF or CSV") {
                    if StatementImportService.canImport(settings: settings) {
                        showImporter = true
                    } else {
                        errorMessage = "Free includes 1 statement import. Upgrade to Pro for more."
                    }
                }
                Button("Scan a paper statement") { showPaperScan = true }
            }

            if needsPassword {
                SecureField("PDF password", text: $password)
                Button("Unlock and parse") { parsePendingPDF() }
            }

            if showMapping, csvText != nil {
                TextField("Date column", text: $mapping.dateColumn)
                TextField("Narration column", text: $mapping.narrationColumn)
                TextField("Debit column", text: $mapping.debitColumn)
                TextField("Credit column", text: $mapping.creditColumn)
                TextField("Amount column", text: $mapping.amountColumn)
                TextField("Balance column", text: $mapping.balanceColumn)
                Button("Parse CSV") { parseCSV() }
            }

            if let parseResult {
                Section("Balance check") {
                    Text(parseResult.balancePassed ? "Pass" : "Flagged gap \(parseResult.gapAmount.description)")
                    Text("\(parseResult.rows.count) rows · \(parseResult.bank.displayName)")
                    Toggle("Keep original file in iCloud", isOn: $keepOriginal)
                    Button("Import rows") { commit(parseResult) }
                        .buttonStyle(.borderedProminent)
                }
            }

            if let report {
                StatementReportView(report: report, currency: settings.currency)
            }

            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            }
        }
        .navigationTitle("Statement import")
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.pdf, .commaSeparatedText, .plainText]) { result in
            handleFile(result)
        }
        .fullScreenCover(isPresented: $showPaperScan) {
            DocumentCameraView { data in
                showPaperScan = false
                Task { await parsePaper(data) }
            }
        }
        .onAppear {
            unlocked = !(settingsList.first?.faceIDEnabled ?? false)
            consumeSharedStatement()
        }
    }

    private func consumeSharedStatement() {
        guard let inbox = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroup)?
            .appendingPathComponent("Inbox", isDirectory: true) else { return }
        let pdfURL = inbox.appendingPathComponent("shared-statement.pdf")
        let csvURL = inbox.appendingPathComponent("shared-statement.csv")
        if let data = try? Data(contentsOf: pdfURL) {
            try? FileManager.default.removeItem(at: pdfURL)
            pendingPDF = data
            if StatementParser.unlockPDF(data: data, password: nil) == nil {
                needsPassword = true
            } else {
                parsePendingPDF()
            }
        } else if let data = try? Data(contentsOf: csvURL) {
            try? FileManager.default.removeItem(at: csvURL)
            csvText = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
            showMapping = true
        }
    }

    private func handleFile(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        if url.pathExtension.lowercased() == "pdf" {
            pendingPDF = data
            if StatementParser.unlockPDF(data: data, password: nil) == nil {
                needsPassword = true
            } else {
                parsePendingPDF()
            }
        } else {
            csvText = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
            showMapping = true
        }
    }

    private func parsePendingPDF() {
        guard let pendingPDF else { return }
        if let result = StatementParser.parsePDF(data: pendingPDF, password: password.isEmpty ? nil : password) {
            parseResult = result
            needsPassword = false
            password = ""
        } else {
            needsPassword = true
            errorMessage = "Could not unlock or read that PDF."
        }
    }

    private func parseCSV() {
        guard let csvText else { return }
        parseResult = StatementParser.parseCSV(text: csvText, mapping: mapping)
        let mappingRecord = CSVColumnMapping(bankKey: "csv")
        mappingRecord.dateColumn = mapping.dateColumn
        mappingRecord.narrationColumn = mapping.narrationColumn
        mappingRecord.debitColumn = mapping.debitColumn
        mappingRecord.creditColumn = mapping.creditColumn
        mappingRecord.amountColumn = mapping.amountColumn
        mappingRecord.balanceColumn = mapping.balanceColumn
        context.insert(mappingRecord)
        try? context.save()
    }

    private func parsePaper(_ data: Data) async {
        do {
            let extracted = try await BillExtractor.extract(from: data)
            let fake = StatementParser.parseRows(text: extracted.rawText, bank: .csv)
            parseResult = StatementParseResult(
                bank: .csv,
                rows: fake,
                openingBalance: nil,
                closingBalance: fake.last?.balance,
                balancePassed: StatementParser.checkBalance(rows: fake, opening: nil, closing: fake.last?.balance).passed,
                gapAmount: StatementParser.checkBalance(rows: fake, opening: nil, closing: fake.last?.balance).gap,
                monthsCovered: 1
            )
        } catch {
            errorMessage = "Could not read that paper statement."
        }
    }

    private func commit(_ result: StatementParseResult) {
        let imported = StatementImportService.importResult(
            result,
            originalData: keepOriginal ? pendingPDF : nil,
            keepOriginal: keepOriginal,
            context: context
        )
        report = imported
        pendingPDF = nil
        csvText = nil
        onImported?(imported)
    }
}

struct StatementReportView: View {
    var report: StatementReport
    var currency: HomeCurrency

    var body: some View {
        Section("Report") {
            Text("In \(CurrencyFormatting.string(for: report.moneyIn, currency: currency))")
            Text("Out \(CurrencyFormatting.string(for: report.moneyOut, currency: currency))")
            Text("Month over month \(CurrencyFormatting.string(for: report.monthOverMonth, currency: currency, showSign: true))")
        }
        Section("Spend by category") {
            ForEach(report.spendByCategory, id: \.0) { item in
                HStack {
                    Text(item.0)
                    Spacer()
                    Text(CurrencyFormatting.string(for: item.1, currency: currency))
                }
            }
        }
        Section("Top merchants") {
            ForEach(report.topMerchants, id: \.0) { item in
                HStack {
                    Text(item.0)
                    Spacer()
                    Text(CurrencyFormatting.string(for: item.1, currency: currency))
                }
            }
        }
        Section("Recurring") {
            if report.recurring.isEmpty {
                Text("No payee repeated with the same amount for 3 months.")
            }
            ForEach(report.recurring, id: \.0) { item in
                HStack {
                    Text(item.0)
                    Spacer()
                    Text(CurrencyFormatting.string(for: item.1, currency: currency))
                }
            }
        }
        Section("Suggested habits") {
            ForEach(report.suggestions, id: \.template) { suggestion in
                Text("\(suggestion.template.title) · est. \(CurrencyFormatting.string(for: suggestion.estimatedMonthlyDividend, currency: currency)) / month")
            }
        }
    }
}
