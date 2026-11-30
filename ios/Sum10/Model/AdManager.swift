import Foundation
import Observation

/// Decides when ads appear, and shows them through an AdProvider.
///
/// Kid-friendly rules (all in levels.json, monetization.ads):
/// - no ads before `firstInterstitialAfterLevel`
/// - a full-screen ad at most every `interstitialEveryNWins` wins and `minSecondsBetweenInterstitials` seconds
/// - never during play, only between levels
/// - optional rewarded ad the player chooses to watch for coins
/// - requests are child-directed with a G content rating and no personalised ads
@MainActor
@Observable
final class AdManager {
    enum Kind: Equatable { case interstitial, rewarded }

    /// Set while an ad is on screen; the app shows `provider`'s view for it.
    private(set) var showing: Kind?
    /// Set when the player asked for a rewarded ad but none was ready. The shop shows a short note.
    var noAdAvailable = false

    private let settings: AdSettings
    private let player: PlayerStore
    /// Real ads. If AdMob has nothing loaded yet, interstitials are skipped and rewarded ads fall back to the test ad.
    let admob: AdMobProvider
    private var winsSinceAd = 0
    private var lastAdAt: Date?
    private var continuation: CheckedContinuation<Bool, Never>?

    init(settings: AdSettings, player: PlayerStore) {
        self.settings = settings
        self.player = player
        self.admob = AdMobProvider(settings: settings.admob)
    }

    /// Starts the ad SDK (kid-safe settings). Skipped entirely when ads are off or removed.
    func start() {
        guard settings.enabled else { return }
        admob.start(childDirected: settings.childDirected, maxContentRating: settings.maxAdContentRating)
    }

    var showBannerOnMap: Bool { adsActive && settings.bannerOnMap }
    var bannerUnitId: String { admob.bannerUnit }

    var adsActive: Bool { settings.enabled && !player.adsRemoved }
    var rewardedCoins: Int { settings.rewardedAdCoins }
    var rewardedAvailable: Bool { settings.enabled && settings.rewardedAdCoins > 0 }

    /// Call after each win. Shows an interstitial if the rules allow it, and returns when it is closed.
    func afterWin(levelId: Int) async {
        guard adsActive, levelId >= settings.firstInterstitialAfterLevel else { return }
        winsSinceAd += 1
        guard winsSinceAd >= max(1, settings.interstitialEveryNWins) else { return }
        if let last = lastAdAt, Date().timeIntervalSince(last) < settings.minSecondsBetweenInterstitials { return }
        start()
        // Only count it as shown if AdMob actually had an ad ready. Never fall back to a fake ad here.
        guard await admob.show(.interstitial) != nil else { return }
        winsSinceAd = 0
        lastAdAt = Date()
    }

    /// Player chose "Watch an ad for coins". Returns true and pays the coins if the ad was watched to the end.
    func watchRewarded() async -> Bool {
        guard rewardedAvailable else { return false }
        start()
        let finished: Bool
        if let real = await admob.show(.rewarded) {
            finished = real
        } else {
            #if DEBUG
            finished = await present(.rewarded)   // no AdMob ad loaded yet: use the test ad while developing
            #else
            noAdAvailable = true
            finished = false
            #endif
        }
        if finished {
            player.add(settings.rewardedAdCoins)
            // The player just chose to watch an ad, so don't follow it with a between-levels ad.
            winsSinceAd = 0
            lastAdAt = Date()
        }
        return finished
    }

    /// Called by the ad view when the ad closes. `completed` is true if it was watched to the end.
    func finish(completed: Bool) {
        showing = nil
        continuation?.resume(returning: completed)
        continuation = nil
    }

    private func present(_ kind: Kind) async -> Bool {
        guard showing == nil else { return false }
        return await withCheckedContinuation { c in
            continuation = c
            showing = kind
        }
    }
}
