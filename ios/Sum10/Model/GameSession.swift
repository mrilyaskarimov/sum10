import Foundation
import Observation

/// Connects the pure Game to the screen: selection, hints, feedback text, and the end-of-level result.
@Observable
final class GameSession {
    enum Feedback: Equatable {
        case instructions(String)
        case points(Int)
        case combo(multiplier: Double, points: Int)
        case wrong(String)
        case info(String)
    }

    struct Outcome: Equatable {
        let won: Bool
        let reason: LoseReason?
        let reward: Int
        let score: Int
        let matches: Int
    }

    private(set) var game: Game
    var selected: Int?
    private(set) var hintPair: (Int, Int)?
    private(set) var feedback: Feedback
    private(set) var outcome: Outcome?
    /// Bumped on a wrong pair so the view can shake that tile.
    private(set) var wrongTick = 0
    private(set) var wrongIndex: Int?

    let config: GameConfig
    let player: PlayerStore

    init(config: GameConfig, levelId: Int, player: PlayerStore) throws {
        self.config = config
        self.player = player
        let game = try Game(config: config, levelId: levelId)
        self.game = game
        self.feedback = .instructions(GameSession.instructions(for: game.level))
    }

    static func instructions(for level: ResolvedLevel) -> String {
        switch level.operation {
        case .sum: return "Find two neighbours that add up to \(level.target)"
        case .difference: return "Find two neighbours that are \(level.target) apart"
        case .product: return "Find two neighbours that multiply to \(level.target)"
        }
    }

    var level: ResolvedLevel { game.level }

    func isHinted(_ i: Int) -> Bool {
        guard let h = hintPair else { return false }
        return h.0 == i || h.1 == i
    }

    /// Tap or drag-start on a tile.
    func tap(_ i: Int) {
        guard game.status == .playing, game.grid[i] != nil else { return }
        if let s = selected {
            if s == i { selected = nil; return }
            attempt(s, i)
        } else {
            selected = i
        }
    }

    /// Finger dragged from the selected tile onto another tile.
    func dragged(onto i: Int) {
        guard let s = selected, s != i, game.neighbors(of: s).contains(i) else { return }
        attempt(s, i)
    }

    private func attempt(_ a: Int, _ b: Int) {
        guard game.neighbors(of: a).contains(b) else { selected = b; return }
        let va = game.grid[a]?.value ?? 0, vb = game.grid[b]?.value ?? 0
        guard let result = game.tryMatch(a, b) else {
            let op = game.level.operation
            feedback = .wrong("\(va) \(op.symbol) \(vb) = \(op.apply(va, vb)), not \(game.level.target)")
            wrongIndex = b
            wrongTick += 1
            selected = b
            Haptics.wrong()
            return
        }
        selected = nil
        hintPair = nil
        feedback = result.combo > 0 ? .combo(multiplier: result.multiplier, points: result.points) : .points(result.points)
        Haptics.match(combo: result.combo)
        finishIfNeeded()
    }

    enum HintResult { case shown, notEnoughCoins, noMove }

    func useHint() -> HintResult {
        guard game.status == .playing else { return .noMove }
        guard player.coins >= config.economy.hintCostCoins else { return .notEnoughCoins }
        guard let pair = game.hint() else { feedback = .info("No pair to show. Try Restart."); return .noMove }
        _ = player.spend(config.economy.hintCostCoins)
        hintPair = pair
        selected = nil
        return .shown
    }

    func tick(_ dt: Double) {
        guard outcome == nil else { return }
        game.tick(dt)
        finishIfNeeded()
    }

    private func finishIfNeeded() {
        guard outcome == nil else { return }
        switch game.status {
        case .playing:
            return
        case .won:
            let reward = player.recordWin(level: game.level, score: game.score, economy: config.economy)
            outcome = Outcome(won: true, reason: nil, reward: reward, score: game.score, matches: game.matches)
            Haptics.win()
        case .lost(let reason):
            outcome = Outcome(won: false, reason: reason, reward: 0, score: game.score, matches: game.matches)
            Haptics.wrong()
        }
    }
}
