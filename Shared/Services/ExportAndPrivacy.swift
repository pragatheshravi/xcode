import Foundation
import LocalAuthentication
import SwiftData
import CloudKit

enum FaceIDGate {
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return true
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)
        } catch {
            return false
        }
    }
}

enum CSVExport {
    static func export(context: ModelContext) -> URL? {
        let transactions = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).filter { $0.mergedIntoID == nil }
        let habits = (try? context.fetch(FetchDescriptor<Habit>())) ?? []

        var csv = "type,id,date,amount,merchant,upi,category,need_want,note,source,habit,status\n"
        let formatter = ISO8601DateFormatter()
        for tx in transactions {
            csv += [
                "transaction",
                tx.id.uuidString,
                formatter.string(from: tx.date),
                "\(tx.amount)",
                escape(tx.merchant),
                escape(tx.upiHandle),
                escape(tx.categoryName),
                tx.needWant.rawValue,
                escape(tx.note),
                tx.source.rawValue,
                "",
                ""
            ].joined(separator: ",") + "\n"
        }
        for habit in habits {
            for checkIn in habit.checkIns ?? [] {
                csv += [
                    "habit",
                    checkIn.id.uuidString,
                    formatter.string(from: checkIn.date),
                    "",
                    "",
                    "",
                    escape(habit.boundCategoryName),
                    "",
                    escape(habit.name),
                    "",
                    escape(habit.name),
                    checkIn.status.rawValue
                ].joined(separator: ",") + "\n"
            }
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("finstreak-export.csv")
        do {
            try csv.data(using: .utf8)?.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    private static func escape(_ value: String) -> String {
        "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}

enum AccountDeletion {
    static func deleteAll(context: ModelContext) async {
        for model in FinStreakSchema.models {
            // Fetch and delete each entity type.
            _ = model
        }
        delete(Transaction.self, context: context)
        delete(BillImage.self, context: context)
        delete(Category.self, context: context)
        delete(MerchantMemory.self, context: context)
        delete(CategoryRule.self, context: context)
        delete(Habit.self, context: context)
        delete(CheckIn.self, context: context)
        delete(Goal.self, context: context)
        delete(GoalContribution.self, context: context)
        delete(UserSettings.self, context: context)
        delete(StatementImportRecord.self, context: context)
        delete(CSVColumnMapping.self, context: context)
        delete(PendingDuplicate.self, context: context)
        try? context.save()

        let database = CKContainer(identifier: AppConstants.iCloudContainer).privateCloudDatabase
        if let zones = try? await database.allRecordZones() {
            for zone in zones where zone.zoneID.zoneName != "_defaultZone" {
                _ = try? await database.deleteRecordZone(withID: zone.zoneID)
            }
        }

        Persistence.seedIfNeeded(context)
    }

    private static func delete<T: PersistentModel>(_ type: T.Type, context: ModelContext) {
        let items = (try? context.fetch(FetchDescriptor<T>())) ?? []
        for item in items {
            context.delete(item)
        }
    }
}
