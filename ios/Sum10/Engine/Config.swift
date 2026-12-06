import Foundation

// Mirrors levels.json exactly. Every gameplay number comes from here.

struct GameConfig: Codable, Equatable {
    var version: Int
    var economy: Economy
    var scoring: Scoring
    var rules: Rules
    var levelDefaults: LevelDefaults?
    var monetization: Monetization
    var feedback: FeedbackSettings
    var tutorial: Tutorial
    var chapters: [ChapterConfig]
    var levels: [LevelConfig]
}

struct ChapterConfig: Codable, Equatable, Identifiable {
    var name: String
    var firstLevel: Int
    var theme: String
    var id: Int { firstLevel }
}

struct Monetization: Codable, Equatable {
    var removeAdsProductId: String
    var removeAdsPriceFallback: String
    var parentalGate: Bool
    var ads: AdSettings
}

struct AdSettings: Codable, Equatable {
    var enabled: Bool
    var firstInterstitialAfterLevel: Int
    var interstitialEveryNWins: Int
    var minSecondsBetweenInterstitials: Double
    var rewardedAdCoins: Int
    var childDirected: Bool
    var maxAdContentRating: String
    var bannerOnMap: Bool
    var admob: AdMobSettings
}

struct AdMobSettings: Codable, Equatable {
    var appId: String
    var bannerUnitId: String
    var interstitialUnitId: String
    var rewardedUnitId: String
    var useTestAdsInDebug: Bool
}

struct FeedbackSettings: Codable, Equatable {
    var haptics: Bool
}

struct Tutorial: Codable, Equatable {
    var tips: [TipConfig]
}

enum TipTrigger: String, Codable {
    case mapOpen
    case levelStart
    case firstMatch
}

enum TipAnchor: String, Codable, Hashable {
    case currentLevel
    case nextLocked
    case board
    case combo
    case hint
    case limit
    case goal
    case help
}

struct TipConfig: Codable, Equatable, Identifiable {
    struct When: Codable, Equatable {
        var level: Int?
        var minLevel: Int?
        var goal: GoalType?
        var timed: Bool?
        var moveLimit: Bool?
        var operation: Operation?
    }
    var id: String
    var trigger: TipTrigger
    var when: When?
    var anchor: TipAnchor
    var demo: String?
    var text: String
}

struct Economy: Codable, Equatable {
    var currency: String
    var welcomeBonusCoins: Int
    var hintCostCoins: Int
    var levelCompleteCoins: Int
    var rewardOnReplay: Bool
    var unlockLevelCoins: Int
}

struct Scoring: Codable, Equatable {
    var pointsPerMatch: Int
    var comboWindowSec: Double
    var multiplierStep: Double
    var maxMultiplier: Double
    var timeBonusPerSecond: Double
}

struct Rules: Codable, Equatable {
    var adjacency: Adjacency
    var minMovesOnBoard: Int
    var wrongPairBreaksCombo: Bool
}

enum Adjacency: String, Codable {
    case orthogonal
    case eight
}

struct LevelDefaults: Codable, Equatable {
    var operation: Operation?
    var timeLimitSec: Double?
    var moveLimit: Int?
}

enum GoalType: String, Codable {
    case clear
    case matches
    case score
}

struct Goal: Codable, Equatable {
    var type: GoalType
    var value: Int?
}

struct LevelConfig: Codable, Equatable, Identifiable {
    var id: Int
    var rows: Int
    var cols: Int
    var target: Int
    var operation: Operation?
    var goal: Goal
    var timeLimitSec: Double?
    var moveLimit: Int?
    var minTile: Int?
    var maxTile: Int?
    var tileValues: [Int]?
    var refill: Bool?
    var rewardCoins: Int?
    var milestone: Bool?
}

/// Add a new operation here and every level can use it by name.
enum Operation: String, Codable, CaseIterable {
    case sum
    case difference
    case product

    func apply(_ a: Int, _ b: Int) -> Int {
        switch self {
        case .sum: return a + b
        case .difference: return abs(a - b)
        case .product: return a * b
        }
    }

    var symbol: String {
        switch self {
        case .sum: return "+"
        case .difference: return "−"   // real minus sign, same width as × and +
        case .product: return "×"
        }
    }
}

enum ConfigError: LocalizedError {
    case unknownLevel(Int)
    case noReachableValues(level: Int, target: Int)
    case oddClearBoard(level: Int)
    case missingGoalValue(level: Int)

    var errorDescription: String? {
        switch self {
        case .unknownLevel(let id): return "Level \(id) is not in the config."
        case .noReachableValues(let id, let t): return "Level \(id): no tile values can make \(t)."
        case .oddClearBoard(let id): return "Level \(id): a clear goal needs an even number of cells."
        case .missingGoalValue(let id): return "Level \(id): goal needs a value."
        }
    }
}

/// A level with defaults applied and the tile pool worked out.
struct ResolvedLevel: Equatable {
    let id: Int
    let rows: Int
    let cols: Int
    let target: Int
    let operation: Operation
    let goal: Goal
    let timeLimitSec: Double?
    let moveLimit: Int?
    let refill: Bool
    let pool: [Int]
    let rewardCoins: Int
    let milestone: Bool

    init(config: GameConfig, levelId: Int) throws {
        guard let raw = config.levels.first(where: { $0.id == levelId }) else {
            throw ConfigError.unknownLevel(levelId)
        }
        let d = config.levelDefaults
        id = raw.id
        rows = raw.rows
        cols = raw.cols
        target = raw.target
        operation = raw.operation ?? d?.operation ?? .sum
        goal = raw.goal
        timeLimitSec = raw.timeLimitSec ?? d?.timeLimitSec
        moveLimit = raw.moveLimit ?? d?.moveLimit
        refill = raw.refill ?? (raw.goal.type != .clear)
        rewardCoins = raw.rewardCoins ?? config.economy.levelCompleteCoins
        milestone = raw.milestone ?? false

        let minV = raw.minTile ?? 1
        let maxV = raw.maxTile ?? max(9, raw.target)
        let candidates = raw.tileValues ?? Array(minV...max(minV, maxV))
        let op = operation
        let t = target
        pool = candidates.filter { v in candidates.contains { w in op.apply(v, w) == t } }

        if pool.isEmpty { throw ConfigError.noReachableValues(level: id, target: target) }
        if goal.type == .clear && (rows * cols) % 2 != 0 { throw ConfigError.oddClearBoard(level: id) }
        if goal.type != .clear && goal.value == nil { throw ConfigError.missingGoalValue(level: id) }
    }
}

extension GameConfig {
    static func load(from data: Data) throws -> GameConfig {
        try JSONDecoder().decode(GameConfig.self, from: data)
    }

    /// The config shipped inside the app. Later this can be replaced by one downloaded from a server.
    static func bundled() -> GameConfig {
        guard let url = Bundle.main.url(forResource: "levels", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let config = try? load(from: data) else {
            fatalError("levels.json is missing or invalid")
        }
        return config
    }
}
