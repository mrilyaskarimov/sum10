import XCTest
@testable import Sum10

final class GameTests: XCTestCase {
    private func loadConfig() throws -> GameConfig {
        let url = try XCTUnwrap(Bundle(for: GameTests.self).url(forResource: "levels", withExtension: "json")
            ?? Bundle.main.url(forResource: "levels", withExtension: "json"))
        return try GameConfig.load(from: Data(contentsOf: url))
    }

    func testConfigHasFiftyValidLevels() throws {
        let config = try loadConfig()
        XCTAssertEqual(config.levels.count, 50)
        for level in config.levels {
            XCTAssertNoThrow(try ResolvedLevel(config: config, levelId: level.id), "level \(level.id)")
        }
    }

    func testEconomyMatchesSpec() throws {
        let e = try loadConfig().economy
        XCTAssertEqual(e.welcomeBonusCoins, 50)
        XCTAssertEqual(e.hintCostCoins, 10)
        XCTAssertEqual(e.levelCompleteCoins, 5)
    }

    func testLevelOneIsTwoByTwoSumToThree() throws {
        let level = try ResolvedLevel(config: loadConfig(), levelId: 1)
        XCTAssertEqual(level.rows, 2)
        XCTAssertEqual(level.cols, 2)
        XCTAssertEqual(level.target, 3)
        XCTAssertEqual(level.operation, .sum)
        XCTAssertEqual(level.pool, [1, 2])
    }

    func testClearLevelsAreAlwaysSolvableByFollowingHints() throws {
        let config = try loadConfig()
        for level in config.levels where level.goal.type == .clear {
            for seed in UInt64(1)...20 {
                var game = try Game(config: config, levelId: level.id, seed: seed)
                XCTAssertNotNil(game.solveClear(), "level \(level.id) seed \(seed) starts unsolvable")
                while game.status == .playing {
                    let pair = try XCTUnwrap(game.hint(), "level \(level.id) seed \(seed) has no hint")
                    XCTAssertNotNil(game.tryMatch(pair.0, pair.1))
                }
                XCTAssertEqual(game.status, .won, "level \(level.id) seed \(seed)")
            }
        }
    }

    func testRefillBoardsNeverRunOutOfMoves() throws {
        let config = try loadConfig()
        for level in config.levels where level.goal.type != .clear {
            var game = try Game(config: config, levelId: level.id, seed: 42)
            for _ in 0..<60 where game.status == .playing {
                let moves = game.allMoves()
                XCTAssertFalse(moves.isEmpty, "level \(level.id) ran dry")
                let m = moves[0]
                game.tryMatch(m.0, m.1)
            }
        }
    }

    func testComboMultiplierAndWrongPairReset() throws {
        var config = try loadConfig()
        config.levels = [LevelConfig(id: 1, rows: 4, cols: 4, target: 10, operation: .sum,
                                     goal: Goal(type: .matches, value: 100), timeLimitSec: nil, moveLimit: nil,
                                     minTile: nil, maxTile: nil, tileValues: nil, refill: nil, rewardCoins: nil, milestone: nil)]
        var game = try Game(config: config, levelId: 1, seed: 7)
        var m = game.allMoves()[0]
        XCTAssertEqual(game.tryMatch(m.0, m.1)?.multiplier, 1)
        game.tick(1)
        m = game.allMoves()[0]
        XCTAssertEqual(game.tryMatch(m.0, m.1)?.multiplier, 2)
        game.tick(config.scoring.comboWindowSec + 0.5)
        m = game.allMoves()[0]
        XCTAssertEqual(game.tryMatch(m.0, m.1)?.multiplier, 1, "combo should reset after the window")
    }

    func testOperations() {
        XCTAssertEqual(Operation.sum.apply(3, 7), 10)
        XCTAssertEqual(Operation.difference.apply(3, 7), 4)
        XCTAssertEqual(Operation.product.apply(3, 4), 12)
    }

    func testTimedLevelLosesWhenTimeRunsOut() throws {
        let config = try loadConfig()
        let timed = try XCTUnwrap(config.levels.first { $0.timeLimitSec != nil && $0.goal.type != .clear })
        var game = try Game(config: config, levelId: timed.id, seed: 1)
        game.tick((timed.timeLimitSec ?? 0) + 1)
        XCTAssertEqual(game.status, .lost(.time))
    }

    func testRewardsOnlyOnFirstWin() throws {
        let config = try loadConfig()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "sum10.tests"))
        defaults.removePersistentDomain(forName: "sum10.tests")
        let store = PlayerStore(defaults: defaults)
        XCTAssertEqual(store.setUsername("tester", economy: config.economy), 50)
        XCTAssertEqual(store.setUsername("renamed", economy: config.economy), 0, "welcome bonus is given once")
        let level = try ResolvedLevel(config: config, levelId: 1)
        XCTAssertEqual(store.recordWin(level: level, score: 10, economy: config.economy), 5)
        XCTAssertEqual(store.recordWin(level: level, score: 20, economy: config.economy), 0)
        XCTAssertEqual(store.coins, 55)
        XCTAssertTrue(store.spend(10))
        XCTAssertEqual(store.coins, 45)
    }
}
