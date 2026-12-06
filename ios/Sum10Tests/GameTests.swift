import XCTest
@testable import Sum10

final class GameTests: XCTestCase {
    private func loadConfig() throws -> GameConfig {
        let url = try XCTUnwrap(Bundle(for: GameTests.self).url(forResource: "levels", withExtension: "json")
            ?? Bundle.main.url(forResource: "levels", withExtension: "json"))
        return try GameConfig.load(from: Data(contentsOf: url))
    }

    func testConfigHasHundredValidLevels() throws {
        let config = try loadConfig()
        XCTAssertEqual(config.levels.count, 100)
        XCTAssertEqual(config.levels.map(\.id), Array(1...100))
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

    // MARK: UX round 1

    private func freshStore(_ name: String) throws -> PlayerStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return PlayerStore(defaults: defaults)
    }

    func testHintIsChargedOnlyOnceUntilUsed() throws {
        let config = try loadConfig()
        let store = try freshStore("sum10.tests.hint")
        store.add(50)
        let session = try GameSession(config: config, levelId: 6, player: store)
        XCTAssertEqual(session.useHint(), .shown)
        XCTAssertEqual(store.coins, 40)
        XCTAssertEqual(session.useHint(), .reshown, "second tap re-shows the same hint")
        XCTAssertEqual(session.useHint(), .reshown)
        XCTAssertEqual(store.coins, 40, "re-showing is free")
        let pair = try XCTUnwrap(session.hintPair)
        session.tap(pair.0)
        session.tap(pair.1)
        XCTAssertFalse(session.hintActive, "hint is used up after pairing its tiles")
        XCTAssertEqual(session.useHint(), .shown)
        XCTAssertEqual(store.coins, 30)
    }

    func testUnlockNextLevelWithCoins() throws {
        let config = try loadConfig()
        let store = try freshStore("sum10.tests.unlock")
        XCTAssertEqual(store.highestUnlocked(in: config), 1)
        XCTAssertEqual(store.nextLockedLevel(in: config), 2)
        XCTAssertEqual(store.unlock(2, config: config), .notEnoughCoins)
        store.add(config.economy.unlockLevelCoins)
        XCTAssertEqual(store.unlock(3, config: config), .notAllowed, "only the next locked level can be bought")
        XCTAssertEqual(store.unlock(2, config: config), .unlocked)
        XCTAssertEqual(store.coins, 0)
        XCTAssertTrue(store.isUnlocked(1, in: config), "earlier levels stay playable")
        XCTAssertTrue(store.isUnlocked(2, in: config))
        XCTAssertFalse(store.isUnlocked(3, in: config))
        XCTAssertEqual(store.highestUnlocked(in: config), 2)
    }

    func testTipsShowOnceAndMatchTheirLevel() throws {
        let config = try loadConfig()
        let store = try freshStore("sum10.tests.tips")
        let level1 = try ResolvedLevel(config: config, levelId: 1)
        let level3 = try ResolvedLevel(config: config, levelId: 3)
        XCTAssertEqual(TipEngine.next(.levelStart, config: config, player: store, level: level1)?.id, "pair-demo")
        store.markTipSeen("pair-demo")
        XCTAssertNil(TipEngine.next(.levelStart, config: config, player: store, level: level1))
        XCTAssertEqual(TipEngine.next(.levelStart, config: config, player: store, level: level3)?.id, "hint")
        store.markTipSeen("hint")
        XCTAssertEqual(TipEngine.next(.levelStart, config: config, player: store, level: level3)?.id, "timer")
        let tip = try XCTUnwrap(config.tutorial.tips.first { $0.id == "unlock" })
        XCTAssertTrue(TipEngine.text(tip, config: config, level: nil).contains("50"))
    }

    func testLaterLevelsUseSubtractAndMultiply() throws {
        let config = try loadConfig()
        let l51 = try ResolvedLevel(config: config, levelId: 51)
        XCTAssertEqual(l51.operation, .difference)
        XCTAssertTrue(l51.pool.allSatisfy { v in l51.pool.contains { abs(v - $0) == l51.target } })
        let l71 = try ResolvedLevel(config: config, levelId: 71)
        XCTAssertEqual(l71.operation, .product)
        XCTAssertFalse(l71.pool.contains(1), "multiply levels leave out 1 so 1 x target never helps")
        // Every chapter theme in the config has its own look (none fall back to the meadow by accident).
        for chapter in config.chapters where chapter.theme != "meadow" {
            XCTAssertNotEqual(MapTheme(chapter.theme).kind, .meadow, chapter.name)
        }
        XCTAssertEqual(config.chapters.count, 10)
    }

    func testNewRuleTipsShowOnTheirFirstLevel() throws {
        let config = try loadConfig()
        let store = try freshStore("sum10.tests.optips")
        for id in ["hint", "timer", "score", "moves", "clear"] { store.markTipSeen(id) }
        let l51 = try ResolvedLevel(config: config, levelId: 51)
        let subtract = try XCTUnwrap(TipEngine.next(.levelStart, config: config, player: store, level: l51))
        XCTAssertEqual(subtract.id, "op-difference")
        XCTAssertEqual(TipEngine.text(subtract, config: config, level: l51),
                       "New rule: subtract! Find two neighbours that are 3 apart, like 4 and 1.")
        let l71 = try ResolvedLevel(config: config, levelId: 71)
        let multiply = try XCTUnwrap(TipEngine.next(.levelStart, config: config, player: store, level: l71))
        XCTAssertEqual(multiply.id, "op-product")
        XCTAssertTrue(TipEngine.text(multiply, config: config, level: l71).hasSuffix("like 3 and 4."))
        // A plain sum level never shows them.
        let l61 = try ResolvedLevel(config: config, levelId: 61)
        XCTAssertNil(TipEngine.next(.levelStart, config: config, player: store, level: l61))
    }

    func testOldSavesStillLoad() throws {
        let name = "sum10.tests.oldsave"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        let old = #"{"username":"ilyas","coins":75,"welcomeBonusGranted":true,"bestScores":{"1":30}}"#
        defaults.set(Data(old.utf8), forKey: "sum10.save.v1")
        let store = PlayerStore(defaults: defaults)
        XCTAssertEqual(store.username, "ilyas")
        XCTAssertEqual(store.coins, 75)
        XCTAssertTrue(store.isCompleted(1))
        XCTAssertFalse(store.adsRemoved)
    }
}
