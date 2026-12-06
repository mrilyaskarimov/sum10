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
    /// The paid hint, stored by tile id so it survives tiles falling. Cleared once either tile is used.
    private var hintTileIds: (Int, Int)?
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

    /// Board positions of the current hint, if it is still on the board and still a valid pair.
    var hintPair: (Int, Int)? {
        guard let ids = hintTileIds,
              let a = game.grid.firstIndex(where: { $0?.id == ids.0 }),
              let b = game.grid.firstIndex(where: { $0?.id == ids.1 }),
              game.isValidPair(a, b) else { return nil }
        return (a, b)
    }

    /// True while a paid hint is showing; tapping Hint again re-shows it for free.
    var hintActive: Bool { hintPair != nil }

    func isHinted(_ i: Int) -> Bool {
        guard let h = hintPair else { return false }
        return h.0 == i || h.1 == i
    }

    /// A valid pair for the first-time "pair" demo (does not cost anything or change the board).
    var demoPair: (Int, Int)? {
        if game.level.goal.type == .clear { return game.solveClear()?.first }
        return game.allMoves().first
    }

    /// Tap or drag-start on a tile.
    func tap(_ i: Int) {
        guard game.status == .playing, game.grid[i] != nil else { return }
        if let s = selected {
            if s == i { selected = nil; return }
            attempt(s, i)
        } else {
            selected = i
            Haptics.select()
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
            // For subtraction show the bigger number first, so it reads "7 − 4 = 3", never "4 − 7 = 3".
            let (x, y) = op == .difference ? (max(va, vb), min(va, vb)) : (va, vb)
            feedback = .wrong("\(x) \(op.symbol) \(y) = \(op.apply(x, y)), not \(game.level.target)")
            wrongIndex = b
            wrongTick += 1
            selected = b
            Haptics.wrong()
            return
        }
        selected = nil
        if hintPair == nil { hintTileIds = nil }
        feedback = result.combo > 0 ? .combo(multiplier: result.multiplier, points: result.points) : .points(result.points)
        Haptics.match(combo: result.combo)
        finishIfNeeded()
    }

    enum HintResult { case shown, reshown, notEnoughCoins, noMove }

    /// Bumped every time the hint is shown or re-shown, so the view can replay its animation.
    private(set) var hintTick = 0

    func useHint() -> HintResult {
        guard game.status == .playing else { return .noMove }
        // Already paid for and still on the board: show it again for free.
        if hintActive {
            hintTick += 1
            selected = nil
            feedback = .info("Here is your hint again. No extra coins.")
            Haptics.hint()
            return .reshown
        }
        guard player.coins >= config.economy.hintCostCoins else { Haptics.warning(); return .notEnoughCoins }
        guard let pair = game.hint(), let a = game.grid[pair.0], let b = game.grid[pair.1] else {
            feedback = .info("No pair to show. Try Restart.")
            return .noMove
        }
        _ = player.spend(config.economy.hintCostCoins)
        hintTileIds = (a.id, b.id)
        hintTick += 1
        selected = nil
        feedback = .info("Pair the glowing tiles.")
        Haptics.hint()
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
