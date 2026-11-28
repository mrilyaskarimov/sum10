import Foundation

/// Seeded random generator so levels can be replayed or tested exactly.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

struct Tile: Identifiable, Equatable, Hashable {
    let id: Int
    let value: Int
}

enum GameStatus: Equatable {
    case playing
    case won
    case lost(LoseReason)
}

enum LoseReason: Equatable {
    case time
    case moves
    case stuck
}

struct MatchResult: Equatable {
    let points: Int
    let multiplier: Double
    let combo: Int
}

struct GoalProgress: Equatable {
    let current: Int
    let total: Int
    var fraction: Double { total > 0 ? min(1, Double(current) / Double(total)) : 0 }
}

/// Pure game rules. No UI code. Mirrors engine.js from the web prototype.
struct Game {
    let config: GameConfig
    let level: ResolvedLevel
    var rng: SeededRandom
    private var nextId = 1

    private(set) var grid: [Tile?]
    private(set) var score = 0
    private(set) var matches = 0
    private(set) var moves = 0
    private(set) var combo = 0
    private(set) var multiplier: Double = 1
    private(set) var elapsed: Double = 0
    private(set) var timeLeft: Double?
    private(set) var movesLeft: Int?
    private(set) var status: GameStatus = .playing
    private var lastMatchAt: Double = -.infinity

    var rows: Int { level.rows }
    var cols: Int { level.cols }

    init(config: GameConfig, levelId: Int, seed: UInt64 = UInt64.random(in: 1...UInt64.max)) throws {
        self.config = config
        self.level = try ResolvedLevel(config: config, levelId: levelId)
        self.rng = SeededRandom(seed: seed)
        self.grid = Array(repeating: nil, count: level.rows * level.cols)
        self.timeLeft = level.timeLimitSec
        self.movesLeft = level.moveLimit
        if level.goal.type == .clear { fillClearBoard() } else { fillRandomBoard() }
    }

    // MARK: Grid helpers

    func index(_ r: Int, _ c: Int) -> Int { r * cols + c }
    func rowCol(_ i: Int) -> (Int, Int) { (i / cols, i % cols) }

    func neighbors(of i: Int) -> [Int] {
        let (r, c) = rowCol(i)
        let diagonal = config.rules.adjacency == .eight
        var out: [Int] = []
        for dr in -1...1 {
            for dc in -1...1 {
                if dr == 0 && dc == 0 { continue }
                if !diagonal && dr != 0 && dc != 0 { continue }
                let rr = r + dr, cc = c + dc
                if rr >= 0 && rr < rows && cc >= 0 && cc < cols { out.append(index(rr, cc)) }
            }
        }
        return out
    }

    func partners(of v: Int) -> [Int] {
        level.pool.filter { level.operation.apply(v, $0) == level.target }
    }

    func isValidPair(_ i: Int, _ j: Int) -> Bool {
        guard i != j, let a = grid[i], let b = grid[j], neighbors(of: i).contains(j) else { return false }
        return level.operation.apply(a.value, b.value) == level.target
    }

    func allMoves() -> [(Int, Int)] {
        var out: [(Int, Int)] = []
        for i in grid.indices {
            for j in neighbors(of: i) where j > i && isValidPair(i, j) { out.append((i, j)) }
        }
        return out
    }

    private mutating func makeTile(_ v: Int) -> Tile {
        defer { nextId += 1 }
        return Tile(id: nextId, value: v)
    }

    private mutating func randomPoolValue() -> Int {
        level.pool.randomElement(using: &rng)!
    }

    // MARK: Board generation

    /// Clear boards: random domino tiling, each domino gets a valid pair, so a full solution always exists.
    private mutating func fillClearBoard() {
        var owner = Array(repeating: false, count: grid.count)
        var pairs: [(Int, Int)] = []
        _ = placeDominoes(owner: &owner, pairs: &pairs)
        for (i, j) in pairs {
            let a = randomPoolValue()
            let b = partners(of: a).randomElement(using: &rng)!
            grid[i] = makeTile(a)
            grid[j] = makeTile(b)
        }
    }

    private mutating func placeDominoes(owner: inout [Bool], pairs: inout [(Int, Int)]) -> Bool {
        guard let i = owner.firstIndex(of: false) else { return true }
        let (r, c) = rowCol(i)
        var options: [Int] = []
        if c + 1 < cols && !owner[i + 1] { options.append(i + 1) }
        if r + 1 < rows && !owner[i + cols] { options.append(i + cols) }
        if Bool.random(using: &rng) { options.reverse() }
        for j in options {
            owner[i] = true; owner[j] = true; pairs.append((i, j))
            if placeDominoes(owner: &owner, pairs: &pairs) { return true }
            owner[i] = false; owner[j] = false; pairs.removeLast()
        }
        return false
    }

    private mutating func fillRandomBoard() {
        for i in grid.indices { grid[i] = makeTile(randomPoolValue()) }
        ensureMoves(fresh: Array(grid.indices))
    }

    /// Keeps at least `minMovesOnBoard` valid pairs by rewriting freshly spawned tiles.
    private mutating func ensureMoves(fresh: [Int]) {
        let want = max(1, config.rules.minMovesOnBoard)
        var guardCount = 0
        while allMoves().count < want && guardCount < 50 {
            guardCount += 1
            let i = fresh.randomElement(using: &rng) ?? Int.random(in: 0..<grid.count, using: &rng)
            guard let j = neighbors(of: i).randomElement(using: &rng), let neighbor = grid[j] else { continue }
            guard let v = partners(of: neighbor.value).randomElement(using: &rng) else { continue }
            grid[i] = makeTile(v)
        }
    }

    // MARK: Solving and hints

    /// Bipartite matching on the remaining tiles. Returns a full set of pairs, or nil if the board can't be cleared.
    func solveClear() -> [(Int, Int)]? {
        var left: [Int] = []
        var remaining = 0
        for i in grid.indices where grid[i] != nil {
            remaining += 1
            let (r, c) = rowCol(i)
            if (r + c) % 2 == 0 { left.append(i) }
        }
        if left.count * 2 != remaining { return nil }
        var match: [Int: Int] = [:]
        for u in left {
            var seen = Set<Int>()
            if !augment(u, seen: &seen, match: &match) { return nil }
        }
        return match.map { ($0.value, $0.key) }
    }

    private func augment(_ u: Int, seen: inout Set<Int>, match: inout [Int: Int]) -> Bool {
        for v in neighbors(of: u) where !seen.contains(v) && isValidPair(u, v) {
            seen.insert(v)
            if let other = match[v] {
                if augment(other, seen: &seen, match: &match) { match[v] = u; return true }
            } else {
                match[v] = u
                return true
            }
        }
        return false
    }

    mutating func hint() -> (Int, Int)? {
        if level.goal.type == .clear {
            return solveClear()?.randomElement(using: &rng)
        }
        return allMoves().randomElement(using: &rng)
    }

    // MARK: Playing

    /// The player picked two tiles. Returns nil if the pair is not valid.
    @discardableResult
    mutating func tryMatch(_ i: Int, _ j: Int) -> MatchResult? {
        guard status == .playing else { return nil }
        guard isValidPair(i, j) else {
            if config.rules.wrongPairBreaksCombo { combo = 0; multiplier = 1 }
            return nil
        }
        let s = config.scoring
        combo = (elapsed - lastMatchAt <= s.comboWindowSec) ? combo + 1 : 0
        lastMatchAt = elapsed
        multiplier = min(s.maxMultiplier, 1 + Double(combo) * s.multiplierStep)
        let points = Int((Double(s.pointsPerMatch) * multiplier).rounded())
        score += points
        matches += 1
        moves += 1
        if let m = movesLeft { movesLeft = m - 1 }
        grid[i] = nil
        grid[j] = nil
        if level.refill { applyGravity() }
        checkEnd()
        return MatchResult(points: points, multiplier: multiplier, combo: combo)
    }

    private mutating func applyGravity() {
        var fresh: [Int] = []
        for c in 0..<cols {
            var column: [Tile] = []
            for r in stride(from: rows - 1, through: 0, by: -1) {
                if let t = grid[index(r, c)] { column.append(t) }
            }
            var k = 0
            for r in stride(from: rows - 1, through: 0, by: -1) {
                let i = index(r, c)
                if k < column.count { grid[i] = column[k] } else { grid[i] = makeTile(randomPoolValue()); fresh.append(i) }
                k += 1
            }
        }
        ensureMoves(fresh: fresh)
    }

    mutating func tick(_ dt: Double) {
        guard status == .playing else { return }
        elapsed += dt
        if let t = timeLeft {
            timeLeft = max(0, t - dt)
            if timeLeft == 0 { status = .lost(.time) }
        }
    }

    var goalProgress: GoalProgress {
        switch level.goal.type {
        case .clear:
            let left = grid.compactMap { $0 }.count
            return GoalProgress(current: grid.count - left, total: grid.count)
        case .matches:
            return GoalProgress(current: matches, total: level.goal.value ?? 0)
        case .score:
            return GoalProgress(current: score, total: level.goal.value ?? 0)
        }
    }

    private mutating func checkEnd() {
        let p = goalProgress
        if p.current >= p.total {
            status = .won
            if let t = timeLeft, config.scoring.timeBonusPerSecond > 0 {
                score += Int((config.scoring.timeBonusPerSecond * t).rounded())
            }
            return
        }
        if movesLeft == 0 { status = .lost(.moves); return }
        if level.goal.type == .clear && solveClear() == nil { status = .lost(.stuck) }
    }

    /// Shuffles the remaining tiles (future booster, and a safety net for refill boards).
    mutating func shuffle() {
        let idx = grid.indices.filter { grid[$0] != nil }
        let tiles = idx.compactMap { grid[$0] }.shuffled(using: &rng)
        for (k, i) in idx.enumerated() { grid[i] = tiles[k] }
        if level.refill { ensureMoves(fresh: idx) }
    }
}
