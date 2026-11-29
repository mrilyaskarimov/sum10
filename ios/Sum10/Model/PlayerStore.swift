import Foundation
import Observation

/// The player's username, coins, progress, purchases and settings.
/// MVP: saved on the device (UserDefaults). Later: move to a server so coins survive reinstalls and resist cheating.
@Observable
final class PlayerStore {
    struct Save: Codable {
        var username: String?
        var coins = 0
        var welcomeBonusGranted = false
        var bestScores: [Int: Int] = [:]      // level id -> best score, present = completed
        var purchasedLevels: Set<Int> = []    // levels opened with coins
        var seenTips: Set<String> = []
        var adsRemoved = false
        var hapticsOn = true

        init() {}

        // Older saves don't have the newer fields, so every field falls back to its default.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            username = try c.decodeIfPresent(String.self, forKey: .username)
            coins = try c.decodeIfPresent(Int.self, forKey: .coins) ?? 0
            welcomeBonusGranted = try c.decodeIfPresent(Bool.self, forKey: .welcomeBonusGranted) ?? false
            bestScores = try c.decodeIfPresent([Int: Int].self, forKey: .bestScores) ?? [:]
            purchasedLevels = try c.decodeIfPresent(Set<Int>.self, forKey: .purchasedLevels) ?? []
            seenTips = try c.decodeIfPresent(Set<String>.self, forKey: .seenTips) ?? []
            adsRemoved = try c.decodeIfPresent(Bool.self, forKey: .adsRemoved) ?? false
            hapticsOn = try c.decodeIfPresent(Bool.self, forKey: .hapticsOn) ?? true
        }
    }

    private(set) var save: Save
    private let defaults: UserDefaults
    private let key = "sum10.save.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key), let s = try? JSONDecoder().decode(Save.self, from: data) {
            save = s
        } else {
            save = Save()
        }
        Haptics.enabled = save.hapticsOn
    }

    var username: String? { save.username }
    var coins: Int { save.coins }
    var adsRemoved: Bool { save.adsRemoved }
    var hapticsOn: Bool { save.hapticsOn }
    func isCompleted(_ levelId: Int) -> Bool { save.bestScores[levelId] != nil }
    func bestScore(_ levelId: Int) -> Int? { save.bestScores[levelId] }
    var completedCount: Int { save.bestScores.count }

    // MARK: Unlocking
    // A level is open if it is the first one, the level before it is finished, or it was bought with coins.

    func isUnlocked(_ levelId: Int, in config: GameConfig) -> Bool {
        let first = config.levels.map(\.id).min() ?? 1
        return levelId <= first || isCompleted(levelId - 1) || save.purchasedLevels.contains(levelId)
    }

    /// The furthest level the player can open. Shown as "your level" on the map.
    func highestUnlocked(in config: GameConfig) -> Int {
        let ids = config.levels.map(\.id).sorted()
        return ids.last { isUnlocked($0, in: config) } ?? (ids.first ?? 1)
    }

    /// The one locked level that can be bought right now (the level after the furthest open one).
    func nextLockedLevel(in config: GameConfig) -> Int? {
        let next = highestUnlocked(in: config) + 1
        return config.levels.contains { $0.id == next } ? next : nil
    }

    enum UnlockResult { case unlocked, notEnoughCoins, notAllowed }

    func unlock(_ levelId: Int, config: GameConfig) -> UnlockResult {
        guard levelId == nextLockedLevel(in: config) else { return .notAllowed }
        guard spend(config.economy.unlockLevelCoins) else { return .notEnoughCoins }
        save.purchasedLevels.insert(levelId)
        persist()
        return .unlocked
    }

    // MARK: Coins

    /// Sets the username and grants the welcome bonus once. Returns the bonus given (0 if already granted).
    @discardableResult
    func setUsername(_ name: String, economy: Economy) -> Int {
        save.username = name
        var bonus = 0
        if !save.welcomeBonusGranted {
            bonus = economy.welcomeBonusCoins
            save.coins += bonus
            save.welcomeBonusGranted = true
        }
        persist()
        return bonus
    }

    func spend(_ amount: Int) -> Bool {
        guard save.coins >= amount else { return false }
        save.coins -= amount
        persist()
        return true
    }

    func add(_ amount: Int) {
        save.coins += amount
        persist()
    }

    /// Records a win and returns the coins earned.
    func recordWin(level: ResolvedLevel, score: Int, economy: Economy) -> Int {
        let firstTime = !isCompleted(level.id)
        save.bestScores[level.id] = max(score, save.bestScores[level.id] ?? 0)
        let reward = (firstTime || economy.rewardOnReplay) ? level.rewardCoins : 0
        save.coins += reward
        persist()
        return reward
    }

    // MARK: Tips, purchases, settings

    func hasSeenTip(_ id: String) -> Bool { save.seenTips.contains(id) }
    func markTipSeen(_ id: String) { save.seenTips.insert(id); persist() }
    func resetTips() { save.seenTips = []; persist() }

    func setAdsRemoved(_ removed: Bool) {
        guard save.adsRemoved != removed else { return }
        save.adsRemoved = removed
        persist()
    }

    func setHaptics(_ on: Bool) {
        save.hapticsOn = on
        Haptics.enabled = on
        persist()
    }

    func reset() {
        let keepAdsRemoved = save.adsRemoved   // a purchase is not progress, keep it
        save = Save()
        save.adsRemoved = keepAdsRemoved
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(save) { defaults.set(data, forKey: key) }
    }
}
