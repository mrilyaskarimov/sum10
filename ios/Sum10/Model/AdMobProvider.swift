import Foundation
import GoogleMobileAds
import SwiftUI
import UIKit

/// Real ads through Google AdMob. Ad unit ids come from levels.json (monetization.ads.admob).
/// The AdMob App ID itself must live in Info.plist (GADApplicationIdentifier, set in project.yml).
@MainActor
final class AdMobProvider: NSObject, FullScreenContentDelegate {
    // Google's public test units. Debug builds always use these, so we never click our own live ads.
    static let testInterstitial = "ca-app-pub-3940256099942544/4411468910"
    static let testRewarded = "ca-app-pub-3940256099942544/1712485313"
    static let testBanner = "ca-app-pub-3940256099942544/2934735716"

    let interstitialUnit: String
    let rewardedUnit: String
    let bannerUnit: String

    private var interstitial: InterstitialAd?
    private var rewarded: RewardedAd?
    private var dismissContinuation: CheckedContinuation<Void, Never>?
    private var started = false

    init(settings: AdMobSettings) {
        #if DEBUG
        let useTest = settings.useTestAdsInDebug
        #else
        let useTest = false
        #endif
        interstitialUnit = useTest ? Self.testInterstitial : settings.interstitialUnitId
        rewardedUnit = useTest ? Self.testRewarded : settings.rewardedUnitId
        bannerUnit = useTest ? Self.testBanner : settings.bannerUnitId
        super.init()
    }

    /// Starts the SDK with kid-safe settings and preloads one interstitial and one rewarded ad.
    func start(childDirected: Bool, maxContentRating: String) {
        guard !started else { return }
        started = true
        let rc = MobileAds.shared.requestConfiguration
        // Set through key-value coding so this keeps working across SDK versions that changed the Swift types.
        rc.setValue(NSNumber(value: childDirected), forKey: "tagForChildDirectedTreatment")
        rc.setValue(maxContentRating, forKey: "maxAdContentRating")   // "G", "PG", "T" or "MA"
        MobileAds.shared.start()
        Task { await preload() }
    }

    func preload() async {
        if interstitial == nil {
            interstitial = try? await InterstitialAd.load(with: interstitialUnit, request: Request())
            interstitial?.fullScreenContentDelegate = self
        }
        if rewarded == nil {
            rewarded = try? await RewardedAd.load(with: rewardedUnit, request: Request())
            rewarded?.fullScreenContentDelegate = self
        }
    }

    /// Shows an ad if one is loaded. Returns nil when nothing was ready, so the caller can skip or fall back.
    /// For rewarded ads, the Bool says whether the reward was earned.
    func show(_ kind: AdManager.Kind) async -> Bool? {
        let root = Self.topViewController()
        switch kind {
        case .interstitial:
            guard let ad = interstitial else { Task { await preload() }; return nil }
            interstitial = nil
            ad.present(from: root)
            await waitForDismiss()
            Task { await preload() }
            return true
        case .rewarded:
            guard let ad = rewarded else { Task { await preload() }; return nil }
            rewarded = nil
            var earned = false
            ad.present(from: root) { earned = true }
            await waitForDismiss()
            Task { await preload() }
            return earned
        }
    }

    private func waitForDismiss() async {
        await withCheckedContinuation { c in dismissContinuation = c }
    }

    nonisolated func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        Task { @MainActor in self.resumeDismiss() }
    }

    nonisolated func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        Task { @MainActor in self.resumeDismiss() }
    }

    private func resumeDismiss() {
        dismissContinuation?.resume()
        dismissContinuation = nil
    }

    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

/// Small banner for the level map only (never during play).
struct AdMobBanner: UIViewRepresentable {
    let unitId: String

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: AdSizeBanner)
        banner.adUnitID = unitId
        banner.rootViewController = AdMobProvider.topViewController()
        banner.load(Request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {}
}
