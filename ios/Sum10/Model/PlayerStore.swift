import Foundation
import Observation

/// The player's username, coins and finished levels.
/// MVP: saved on the device (UserDefaults). Later: move to a server so coins survive reinstalls and resist cheating.
@Observable
final class PlayerStore {
    struct Save: Codable {
        var username: String?
        var coins: Int = 0
        var welcomeBonusGranted = false
        var bestScores: [Int: Int] = [:]   // level id -> best score, present = completed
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
    }

    var username: String? { save.username }
    var coins: Int { save.coins }
    func isCompleted(_ levelId: Int) -> Bool { save.bestScores[levelId] != nil }
    var completedCount: Int { save.bestScores.count }

    /// Highest level the player can open.
    func highestUnlocked(in config: GameConfig) -> Int {
        var n = config.levels.map(\.id).min() ?? 1
        while isCompleted(n) { n += 1 }
        return n
    }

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

    func reset() {
        save = Save()
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(save) { defaults.set(data, forKey: key) }
    }
}
