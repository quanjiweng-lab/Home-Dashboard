import Combine
import StoreKit
import SwiftUI

@MainActor
final class WeatherSubscription: ObservableObject {
    static let productID = "quanjiweng.Home--Dashboard.weather.monthly"

    @Published private(set) var expiration: Date?

    static func currentExpiration() async -> Date? {
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.productID == productID,
                  transaction.productType == .autoRenewable,
                  transaction.revocationDate == nil else { continue }

            if let expiration = transaction.expirationDate, expiration > .now {
                return expiration
            }
            if let status = await transaction.subscriptionStatus,
               status.state == .inGracePeriod,
               case .verified(let renewal) = status.renewalInfo,
               let expiration = renewal.gracePeriodExpirationDate, expiration > .now {
                return expiration
            }
        }
        return nil
    }

    func refresh() async {
        let expiration = await Self.currentExpiration()
        guard !Task.isCancelled else { return }
        self.expiration = expiration
        WeatherWidgetCache.updateSubscriptionExpiration(expiration)
    }

    func observeSubscriptionStatus() async {
        for await status in Product.SubscriptionInfo.Status.updates {
            guard case .verified(let transaction) = status.transaction,
                  transaction.productID == Self.productID else { continue }
            await refresh()
        }
    }

    func observeTransactions() async {
        for await result in StoreKit.Transaction.updates {
            guard case .verified(let transaction) = result,
                  transaction.productID == Self.productID else { continue }
            await refresh()
            await transaction.finish()
        }
    }
}

struct WeatherSubscriptionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var subscription: WeatherSubscription

    var body: some View {
        NavigationStack {
            SubscriptionStoreView(productIDs: [WeatherSubscription.productID]) {
                EmptyView()
            }
            .navigationTitle("Weather Subscription")
            .navigationBarTitleDisplayMode(.inline)
            .storeButton(.visible, for: .restorePurchases)
            .onInAppPurchaseCompletion { _, result in
                if case .success(.success(.verified(let transaction))) = result {
                    await subscription.refresh()
                    await transaction.finish()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
