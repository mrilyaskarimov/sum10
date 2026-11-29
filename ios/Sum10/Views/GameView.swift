import SwiftUI

/// Owns the current GameSession and swaps it on restart / next level.
struct GameScreen: View {
    let config: GameConfig
    let player: PlayerStore
    @State private var session: GameSession?
    @State private var loadError: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(AdManager.self) private var ads

    init(config: GameConfig, player: PlayerStore, startLevel: Int) {
        self.config = config
        self.player = player
        _session = State(initialValue: try? GameSession(config: config, levelId: startLevel, player: player))
    }

    var body: some View {
        Group {
            if let session {
                GameView(session: session,
                         onRestart: { start(session.level.id) },
                         onNext: { afterLevel(session) { start(session.level.id + 1) } },
                         hasNext: config.levels.contains { $0.id == session.level.id + 1 },
                         onClose: { afterLevel(session) { dismiss() } })
                    .id(ObjectIdentifier(session))
            } else {
                VStack(spacing: 16) {
                    Text(loadError ?? "This level could not be loaded.")
                    Button("Back") { dismiss() }
                }
            }
        }
        .adHost()
    }

    /// Between levels is the only place a full-screen ad may appear (never during play).
    private func afterLevel(_ session: GameSession, then next: @escaping () -> Void) {
        guard session.outcome?.won == true else { next(); return }
        Task {
            await ads.afterWin(levelId: session.level.id)
            next()
        }
    }

    private func start(_ levelId: Int) {
        do { session = try GameSession(config: config, levelId: levelId, player: player) }
        catch { loadError = error.localizedDescription; session = nil }
    }
}

struct GameView: View {
    let session: GameSession
    let onRestart: () -> Void
    let onNext: () -> Void
    let hasNext: Bool
    let onClose: () -> Void

    @State private var inBackground = false
    @State private var shopReason: String?
    @State private var tip: TipConfig?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(StoreManager.self) private var store
    @Environment(AdManager.self) private var ads

    /// The clock stops while the app is in the background, a tip is open, the shop is open or an ad is showing.
    private var paused: Bool { inBackground || tip != nil || shopReason != nil || ads.showing != nil }

    private var game: Game { session.game }

    var body: some View {
        VStack(spacing: 12) {
            topBar
            goalCard
            stats
            ProgressView(value: game.goalProgress.fraction)
                .tint(Theme.good)
                .animation(.easeOut(duration: 0.3), value: game.goalProgress.fraction)
            BoardView(session: session, showDemo: tip?.demo == "pair")
                .tipAnchor(.board)
            feedback
            HStack(spacing: 10) {
                Button(action: onRestart) {
                    Text("Restart").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                Button(action: hint) {
                    HStack(spacing: 6) {
                        Image(systemName: "lightbulb.fill")
                        if session.hintActive {
                            Text("Show again")
                            Text("free").font(.footnote).opacity(0.8)
                        } else {
                            Text("Hint")
                            CoinIcon(size: 14)
                            Text("\(session.config.economy.hintCostCoins)").font(.footnote).opacity(0.8)
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tipAnchor(.hint)
                .accessibilityLabel(session.hintActive ? "Show the hint again, free" : "Hint, costs \(session.config.economy.hintCostCoins) coins")
            }
            .controlSize(.large)
            .font(.headline)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .overlay {
            if let outcome = session.outcome {
                ResultOverlay(level: session.level, outcome: outcome, hasNext: hasNext,
                              onNext: onNext, onRetry: onRestart, onLevels: onClose)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: session.outcome)
        .tipOverlay(tip, text: tip.map { TipEngine.text($0, config: session.config, level: session.level) } ?? "") {
            if let t = tip { session.player.markTipSeen(t.id) }
            withAnimation { tip = nil }
            // Queue the next tip for this level, if any.
            Task { try? await Task.sleep(for: .milliseconds(350)); showTip(.levelStart) }
        }
        .sheet(item: Binding(get: { shopReason.map { ShopReasonItem(text: $0) } }, set: { if $0 == nil { shopReason = nil } })) { r in
            ShopSheet(config: session.config, player: session.player, store: store, ads: ads, reason: r.text).adHost()
        }
        .onChange(of: scenePhase) { _, phase in inBackground = phase != .active }
        .onChange(of: session.game.matches) { old, new in if old == 0 && new == 1 { showTip(.firstMatch) } }
        .onAppear { showTip(.levelStart) }
        .task {
            // Game clock. Pauses when the app goes to the background.
            var last = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                let now = Date()
                if !paused { session.tick(now.timeIntervalSince(last)) }
                last = now
                if session.outcome != nil { break }
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button(action: onClose) {
                Label("Levels", systemImage: "chevron.left").font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            Spacer()
            Text("LEVEL \(session.level.id)").font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
            Spacer()
            CoinsChip(coins: session.player.coins)
        }
    }

    private var goalCard: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    blank
                    Text(session.level.operation.symbol)
                    blank
                    Text("= \(session.level.target)")
                }
                .font(Theme.display(26))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Pair two tiles that make \(session.level.target)")
                Text(goalText(session.level)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if let t = game.timeLeft {
                limitView(title: "TIME", value: formatTime(t), warn: t <= 10)
            } else if let m = game.movesLeft {
                limitView(title: "MOVES", value: "\(m)", warn: m <= 3)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line, lineWidth: 1.5))
        .tipAnchor(.goal)
    }

    private var blank: some View {
        RoundedRectangle(cornerRadius: 7)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            .foregroundStyle(.secondary)
            .frame(width: 24, height: 24)
    }

    private func limitView(title: String, value: String, warn: Bool) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(title).font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
            Text(value).font(Theme.display(26)).monospacedDigit().foregroundStyle(warn ? Theme.bad : .primary)
        }
        .tipAnchor(.limit)
    }

    private var stats: some View {
        HStack {
            stat("SCORE", "\(game.score)")
            stat("PAIRS", "\(game.matches)")
            stat("COMBO", "×\(game.multiplier.compact)").tipAnchor(.combo)
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
            Text(value).font(Theme.display(26)).monospacedDigit().contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var feedback: some View {
        Group {
            switch session.feedback {
            case .instructions(let s), .info(let s), .wrong(let s):
                Text(s).foregroundStyle(.secondary)
            case .points(let p):
                Text("+\(p)").foregroundStyle(.secondary)
            case .combo(let m, let p):
                Text("Combo ×\(m.compact)! +\(p)").font(Theme.display(18)).foregroundStyle(Theme.accent)
            }
        }
        .font(.subheadline.weight(.medium))
        .frame(minHeight: 24)
    }

    private func hint() {
        withAnimation {
            if session.useHint() == .notEnoughCoins {
                shopReason = "A hint costs \(session.config.economy.hintCostCoins) coins and you have \(session.player.coins)."
            }
        }
    }

    private func showTip(_ trigger: TipTrigger) {
        guard tip == nil, session.outcome == nil else { return }
        var available: Set<TipAnchor> = [.board, .combo, .hint, .goal]
        if game.timeLeft != nil || game.movesLeft != nil { available.insert(.limit) }
        if let next = TipEngine.next(trigger, config: session.config, player: session.player,
                                     level: session.level, available: available) {
            withAnimation { tip = next }
        }
    }
}

private struct ShopReasonItem: Identifiable {
    let text: String
    var id: String { text }
}

struct BoardView: View {
    let session: GameSession
    var showDemo = false
    @State private var dragging = false
    @State private var lastIndex: Int?
    @Environment(\.colorScheme) private var scheme

    private struct Placed: Identifiable {
        let index: Int
        let tile: Tile
        var id: Int { tile.id }
    }

    var body: some View {
        let game = session.game
        let placed: [Placed] = game.grid.indices.compactMap { i in game.grid[i].map { Placed(index: i, tile: $0) } }
        GeometryReader { geo in
            let cell = min(geo.size.width / CGFloat(game.cols), geo.size.height / CGFloat(game.rows))
            let width = cell * CGFloat(game.cols)
            let height = cell * CGFloat(game.rows)
            ZStack(alignment: .topLeading) {
                ForEach(placed) { p in
                    let r = p.index / game.cols
                    let c = p.index % game.cols
                    TileView(value: p.tile.value,
                             size: cell,
                             selected: session.selected == p.index,
                             hinted: session.isHinted(p.index),
                             shakeTrigger: session.wrongTick,
                             shaking: session.wrongIndex == p.index,
                             hintTrigger: session.hintTick,
                             dark: scheme == .dark)
                        .position(x: (CGFloat(c) + 0.5) * cell, y: (CGFloat(r) + 0.5) * cell)
                        .transition(.asymmetric(
                            insertion: .offset(y: -cell * 1.5).combined(with: .opacity),
                            removal: .scale(scale: 0.2).combined(with: .opacity)))
                }
                if showDemo, let pair = session.demoPair {
                    PairDemoHand(from: center(pair.0, cell: cell, cols: game.cols),
                                 to: center(pair.1, cell: cell, cols: game.cols))
                }
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                guard let i = index(at: v.location, cell: cell, game: game) else { return }
                withAnimation(.spring(duration: 0.32, bounce: 0.3)) {
                    if !dragging {
                        dragging = true
                        session.tap(i)
                    } else if i != lastIndex {
                        session.dragged(onto: i)
                    }
                }
                lastIndex = i
            }.onEnded { _ in dragging = false; lastIndex = nil })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(CGFloat(game.cols) / CGFloat(game.rows), contentMode: .fit)
        .padding(6)
        .background(Theme.board, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .contain)
    }

    private func center(_ i: Int, cell: CGFloat, cols: Int) -> CGPoint {
        CGPoint(x: (CGFloat(i % cols) + 0.5) * cell, y: (CGFloat(i / cols) + 0.5) * cell)
    }

    private func index(at p: CGPoint, cell: CGFloat, game: Game) -> Int? {
        let c = Int(p.x / cell), r = Int(p.y / cell)
        guard p.x >= 0, p.y >= 0, r < game.rows, c < game.cols else { return nil }
        return game.index(r, c)
    }
}

struct TileView: View {
    let value: Int
    let size: CGFloat
    let selected: Bool
    let hinted: Bool
    let shakeTrigger: Int
    let shaking: Bool
    let hintTrigger: Int
    let dark: Bool
    @State private var pulse = false

    var body: some View {
        let inner = size - 8
        Text("\(value)")
            .font(Theme.display(max(16, inner * 0.45)))
            .frame(width: inner, height: inner)
            .background(Theme.tile(value, dark: dark), in: RoundedRectangle(cornerRadius: inner * 0.2))
            .overlay(RoundedRectangle(cornerRadius: inner * 0.2).stroke(Theme.accent, lineWidth: selected ? 3 : 0))
            .overlay(RoundedRectangle(cornerRadius: inner * 0.2).stroke(Theme.gold, lineWidth: hinted ? 4 : 0))
            .scaleEffect(selected ? 1.06 : (hinted && pulse ? 1.1 : 1))
            .animation(hinted ? .easeInOut(duration: 0.45).repeatForever(autoreverses: true) : .default, value: pulse)
            .onChange(of: hinted, initial: true) { _, on in pulse = on }
            .phaseAnimator([0.0, -6.0, 6.0, 0.0], trigger: shakeTrigger) { content, x in
                content.offset(x: shaking ? x : 0)
            } animation: { _ in .linear(duration: 0.07) }
            .phaseAnimator([1.0, 1.25, 1.0], trigger: hintTrigger) { content, s in
                content.scaleEffect(hinted ? s : 1)
            } animation: { _ in .spring(duration: 0.25, bounce: 0.5) }
            .accessibilityLabel("\(value)\(selected ? ", selected" : "")\(hinted ? ", hint" : "")")
            .accessibilityAddTraits(.isButton)
    }
}

struct ResultOverlay: View {
    let level: ResolvedLevel
    let outcome: GameSession.Outcome
    let hasNext: Bool
    let onNext: () -> Void
    let onRetry: () -> Void
    let onLevels: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            if outcome.won { ConfettiView().ignoresSafeArea() }
            VStack(alignment: .leading, spacing: 14) {
                if outcome.won {
                    Text("Level \(level.id) complete").font(Theme.display(28))
                    Text("Score \(outcome.score) · \(outcome.matches) pairs").foregroundStyle(.secondary)
                    if outcome.reward > 0 {
                        HStack(spacing: 8) {
                            CoinIcon(size: 24)
                            Text("+\(outcome.reward) coins").font(Theme.display(22)).foregroundStyle(Theme.gold)
                        }
                    } else {
                        Text("No coins for replays.").foregroundStyle(.secondary)
                    }
                } else {
                    Text("Not this time").font(Theme.display(28))
                    Text("\(reasonText) \(goalText(level)).").foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Button(action: onLevels) { Text("Levels").frame(maxWidth: .infinity).padding(.vertical, 6) }
                        .buttonStyle(.bordered)
                    if outcome.won && hasNext {
                        Button(action: onNext) { Text("Next level").frame(maxWidth: .infinity).padding(.vertical, 6) }
                            .buttonStyle(.borderedProminent)
                    } else if !outcome.won {
                        Button(action: onRetry) { Text("Try again").frame(maxWidth: .infinity).padding(.vertical, 6) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .controlSize(.large)
                .font(.headline)
            }
            .padding(22)
            .frame(maxWidth: 400)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22))
            .padding(16)
        }
    }

    private var reasonText: String {
        switch outcome.reason {
        case .time: return "Time ran out."
        case .moves: return "You ran out of moves."
        case .stuck: return "The remaining tiles can no longer all be paired."
        case .none: return ""
        }
    }
}
