# Sum10

Number pairing puzzle for iOS: tap two neighbouring tiles that make the target number (sum to 10 by default). Working title.

Everything in the game comes from one file, [`levels.json`](levels.json): grid sizes, operation (sum, difference, product), targets, goals (clear the board, make N pairs, reach a score), time and move limits, scoring, and the coin economy.

## Folders

| Path | What it is |
|---|---|
| `levels.json` | The config. Shared by the iOS app and the web prototype |
| `ios/` | Native SwiftUI app (iOS 17+) |
| `engine.js` | Same game rules in JavaScript, used by the prototype and the balancing tool |
| `tools/build-levels.js` | Level table + simulated player that balances goal numbers. Writes `levels.json` and `balance-report.txt` |
| `tools/build-prototype.js` | Builds `prototype/index.html` from the engine and config |
| `prototype/` | Playable web prototype |

## Run the iOS app (Mac)

1. Install Xcode 16 or newer from the App Store, and XcodeGen: `brew install xcodegen`
2. `cd ios && xcodegen` (creates `Sum10.xcodeproj`)
3. `open Sum10.xcodeproj`, pick an iPhone simulator, press Run
4. To run on your own iPhone, set your team under Signing & Capabilities

Tests: press Cmd+U in Xcode. GitHub Actions also builds and tests on every push.

## Change levels or economy

Edit `levels.json` directly, or edit the table in `tools/build-levels.js` and run `node tools/build-levels.js` to rebalance. Then `node tools/build-prototype.js` to refresh the web prototype. The iOS app picks up the new file on the next build.

The engine logic exists twice (`engine.js` and `ios/Sum10/Engine/Game.swift`). Keep them in sync when rules change.
