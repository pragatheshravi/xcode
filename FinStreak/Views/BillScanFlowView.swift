import PhotosUI
import SwiftData
import SwiftUI
import VisionKit

struct BillScanFlowView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSession
    @Query private var settingsList: [UserSettings]

    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var extracted: ExtractedBill?
    @State private var merchant = ""
    @State private var totalText = ""
    @State private var taxText = ""
    @State private var date = Date()
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var startedAt = Date()

    var body: some View {
        let settings = settingsList.first ?? Persistence.settings(in: context)
        NavigationStack {
            VStack(spacing: 16) {
                if let extracted {
                    reviewForm(extracted)
                } else {
                    Text("Scan a bill")
                        .font(.title.bold())
                    Text("Merchant, date, total, and tax stay on this iPhone.")
                        .foregroundStyle(.secondary)
                    Button("Open camera") {
                        if ScanQuota.canScan(settings: settings) {
                            showCamera = true
                        } else {
                            session.paywallTrigger = "scan"
                            session.showPaywall = true
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    PhotosPicker("Import from Photos", selection: $photoItem, matching: .images)
                    if isWorking { ProgressView("Reading bill…") }
                    if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .padding()
            .navigationTitle("Bill scan")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .fullScreenCover(isPresented: $showCamera) {
                DocumentCameraView { data in
                    showCamera = false
                    Task { await process(data) }
                }
            }
            .onChange(of: photoItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self) {
                        await process(data)
                    }
                }
            }
            .task {
                let billURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroup)?
                    .appendingPathComponent("Inbox/shared-bill.jpg")
                if let billURL, let data = try? Data(contentsOf: billURL) {
                    try? FileManager.default.removeItem(at: billURL)
                    await process(data)
                }
            }
        }
    }

    private func reviewForm(_ extracted: ExtractedBill) -> some View {
        Form {
            field("Merchant", text: $merchant, low: extracted.merchantConfidence < 0.6)
            DatePicker("Date", selection: $date, displayedComponents: .date)
                .background(extracted.dateConfidence < 0.6 ? Color.yellow.opacity(0.2) : Color.clear)
            field("Total", text: $totalText, low: extracted.totalConfidence < 0.6)
            field("Tax total", text: $taxText, low: extracted.taxConfidence < 0.6)
            Button("Confirm") { confirm() }
                .buttonStyle(.borderedProminent)
        }
    }

    private func field(_ title: String, text: Binding<String>, low: Bool) -> some View {
        TextField(title, text: text)
            .padding(6)
            .background(low ? Color.yellow.opacity(0.25) : Color.clear)
    }

    private func process(_ data: Data) async {
        isWorking = true
        startedAt = Date()
        imageData = data
        defer { isWorking = false }
        do {
            let result = try await BillExtractor.extract(from: data)
            extracted = result
            merchant = result.merchant
            totalText = result.total.map { "\($0)" } ?? ""
            taxText = result.taxTotal.map { "\($0)" } ?? ""
            date = result.date ?? Date()
        } catch {
            errorMessage = "Could not read that bill. Try a clearer photo."
        }
    }

    private func confirm() {
        let settings = Persistence.settings(in: context)
        let amount = Decimal(string: totalText) ?? 0
        var edited = 0
        if merchant != extracted?.merchant { edited += 1 }
        if Decimal(string: totalText) != extracted?.total { edited += 1 }

        if let match = BillMatcher.match(amount: amount, date: date, context: context), let imageData {
            let bill = BillImage(imageData: imageData)
            bill.transaction = match
            match.bill = bill
            context.insert(bill)
            ScanQuota.recordScan(settings: settings)
            try? context.save()
        } else {
            _ = CaptureService.save(
                CaptureDraft(
                    amount: amount,
                    date: date,
                    merchant: merchant,
                    note: taxText.isEmpty ? "" : "Tax \(taxText)",
                    source: .billScan,
                    billData: imageData
                ),
                context: context
            )
            ScanQuota.recordScan(settings: settings)
            try? context.save()
        }

        Analytics.shared.track(
            .billScanned,
            properties: [
                "duration_ms": "\(Int(Date().timeIntervalSince(startedAt) * 1000))",
                "fields_edited": "\(edited)",
                "matched": BillMatcher.match(amount: amount, date: date, context: context) == nil ? "false" : "true"
            ]
        )
        refreshWidgetSnapshot(context: context)
        dismiss()
    }
}

struct DocumentCameraView: UIViewControllerRepresentable {
    var onScan: (Data) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: (Data) -> Void
        init(onScan: @escaping (Data) -> Void) { self.onScan = onScan }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let image = scan.imageOfPage(at: 0)
            if let data = image.jpegData(compressionQuality: 0.8) {
                onScan(data)
            }
            controller.dismiss(animated: true)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            controller.dismiss(animated: true)
        }
    }
}
