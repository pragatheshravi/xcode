import Combine
import Foundation
import StoreKit
import SwiftData

@MainActor
final class EntitlementStore: ObservableObject {
    @Published var isPro: Bool = false
    @Published var products: [Product] = []
    @Published var isLoading: Bool = false

    func start(context: ModelContext) async {
        isLoading = true
        defer { isLoading = false }
        await refreshProducts()
        await refreshEntitlements(context: context)
        listenForUpdates(context: context)
    }

    func refreshProducts() async {
        do {
            products = try await Product.products(for: [AppConstants.monthlyProductID, AppConstants.annualProductID])
                .sorted { $0.price < $1.price }
        } catch {
            products = []
        }
    }

    func refreshEntitlements(context: ModelContext) async {
        var entitled = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == AppConstants.monthlyProductID || transaction.productID == AppConstants.annualProductID {
                entitled = true
            }
        }
        isPro = entitled
        let settings = Persistence.settings(in: context)
        settings.isPro = entitled
        try? context.save()
    }

    func purchase(_ product: Product, context: ModelContext) async {
        do {
            let result = try await product.purchase()
            if case .success(let verification) = result, case .verified(let transaction) = verification {
                await transaction.finish()
                await refreshEntitlements(context: context)
                Analytics.shared.track(.subscriptionStarted, properties: ["plan": product.id, "market": Persistence.settings(in: context).market.rawValue])
            }
        } catch {
            // Purchase sheet cancellation is ignored.
        }
    }

    func restore(context: ModelContext) async {
        try? await AppStore.sync()
        await refreshEntitlements(context: context)
    }

    private func listenForUpdates(context: ModelContext) {
        Task {
            for await update in StoreKit.Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                    await refreshEntitlements(context: context)
                }
            }
        }
    }
}

enum ScanQuota {
    static func canScan(settings: UserSettings) -> Bool {
        resetIfNeeded(settings)
        return settings.isPro || settings.billScansThisMonth < AppConstants.freeBillScansPerMonth
    }

    static func recordScan(settings: UserSettings) {
        resetIfNeeded(settings)
        settings.billScansThisMonth += 1
    }

    static func shouldPaywall(settings: UserSettings) -> Bool {
        resetIfNeeded(settings)
        return !settings.isPro && settings.billScansThisMonth >= AppConstants.freeBillScansPerMonth
    }

    private static func resetIfNeeded(_ settings: UserSettings) {
        let key = DateFormatting.monthKey()
        if settings.billScanMonthKey != key {
            settings.billScanMonthKey = key
            settings.billScansThisMonth = 0
        }
    }
}
