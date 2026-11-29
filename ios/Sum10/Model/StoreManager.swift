import Foundation
import Observation
import StoreKit

/// In-app purchases (StoreKit 2). For now one product: Remove Ads, a non-consumable.
/// Prices come from the App Store. In the simulator they come from Sum10.storekit.
@MainActor
@Observable
final class StoreManager {
    private(set) var removeAdsProduct: Product?
    private(set) var isPurchasing = false
    private(set) var lastError: String?

    private let productId: String
    private let fallbackPrice: String
    private let player: PlayerStore
    private var updatesTask: Task<Void, Never>?

    init(monetization: Monetization, player: PlayerStore) {
        self.productId = monetization.removeAdsProductId
        self.fallbackPrice = monetization.removeAdsPriceFallback
        self.player = player
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                await self?.handle(update)
            }
        }
    }

    var removeAdsPrice: String { removeAdsProduct?.displayPrice ?? fallbackPrice }

    func start() async {
        do {
            removeAdsProduct = try await Product.products(for: [productId]).first
        } catch {
            lastError = error.localizedDescription
        }
        await refreshEntitlements()
    }

    /// Returns true when the player now owns Remove Ads.
    func buyRemoveAds() async -> Bool {
        guard let product = removeAdsProduct else {
            lastError = "The store is not available right now. Please try again later."
            return false
        }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                await handle(verification)
                return player.adsRemoved
            case .pending, .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// "Restore Purchases" (required by App Review for non-consumables).
    func restore() async {
        try? await AppStore.sync()
        await refreshEntitlements()
    }

    private func refreshEntitlements() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == productId, t.revocationDate == nil { owned = true }
        }
        player.setAdsRemoved(owned)
    }

    private func handle(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result else { return }
        if transaction.productID == productId {
            player.setAdsRemoved(transaction.revocationDate == nil)
        }
        await transaction.finish()
    }
}
