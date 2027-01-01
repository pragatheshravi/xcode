import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        handleShare()
    }

    private func handleShare() {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            finish()
            return
        }

        let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroup)
        let inbox = group?.appendingPathComponent("Inbox", isDirectory: true)
        if let inbox {
            try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        }

        let providers = items.flatMap { $0.attachments ?? [] }
        let groupTask = DispatchGroup()

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                groupTask.enter()
                provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, _ in
                    defer { groupTask.leave() }
                    let data: Data?
                    if let url = item as? URL {
                        data = try? Data(contentsOf: url)
                    } else if let image = item as? UIImage {
                        data = image.jpegData(compressionQuality: 0.8)
                    } else {
                        data = item as? Data
                    }
                    if let data, let inbox {
                        try? data.write(to: inbox.appendingPathComponent("shared-bill.jpg"))
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
                groupTask.enter()
                provider.loadItem(forTypeIdentifier: UTType.pdf.identifier, options: nil) { item, _ in
                    defer { groupTask.leave() }
                    if let url = item as? URL, let data = try? Data(contentsOf: url), let inbox {
                        try? data.write(to: inbox.appendingPathComponent("shared-statement.pdf"))
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.commaSeparatedText.identifier) {
                groupTask.enter()
                provider.loadItem(forTypeIdentifier: UTType.commaSeparatedText.identifier, options: nil) { item, _ in
                    defer { groupTask.leave() }
                    if let url = item as? URL, let data = try? Data(contentsOf: url), let inbox {
                        try? data.write(to: inbox.appendingPathComponent("shared-statement.csv"))
                    }
                }
            }
        }

        groupTask.notify(queue: .main) {
            let inbox = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroup)?
                .appendingPathComponent("Inbox", isDirectory: true)
            let hasStatement = inbox.map {
                FileManager.default.fileExists(atPath: $0.appendingPathComponent("shared-statement.pdf").path)
                    || FileManager.default.fileExists(atPath: $0.appendingPathComponent("shared-statement.csv").path)
            } ?? false
            let urlString = hasStatement ? "finstreak://import" : "finstreak://scan"
            if let url = URL(string: urlString) {
                self.extensionContext?.open(url)
            }
            self.finish()
        }
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
