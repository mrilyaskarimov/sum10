import SwiftUI

/// Levels as a winding path from 1 to the last level. Finished levels can be replayed, the current level pulses,
/// later levels are locked. The next locked level can be opened with coins.
struct LevelMapView: View {
    let config: GameConfig
    let player: PlayerStore
    @Environment(StoreManager.self) private var store
    @Environment(AdManager.self) private var ads
    @State private var playing: PlayRequest?
    @State private var unlockCandidate: Int?
    @State private var shopReason: ShopReason?
    @State private var showSettings = false
    @State private var showHelp = false
    @State private var lockedNote: String?
    @State private var tip: TipConfig?

    struct PlayRequest: Identifiable { let levelId: Int; var id: Int { levelId } }
    struct ShopReason: Identifiable { let text: String?; var id: String { text ?? "" } }

    private let rowHeight: CGFloat = 104
    private var levelIds: [Int] { config.levels.map(\.id).sorted() }

    var body: some View {
        let current = player.highestUnlocked(in: config)
        let purchasable = player.nextLockedLevel(in: config)
        ScrollViewReader { proxy in
            ScrollView {
                GeometryReader { geo in
                    pathLine(width: geo.size.width, current: current)
                }
                .frame(height: rowHeight * CGFloat(levelIds.count))
                .overlay(alignment: .top) {
                    // One fixed-height row per level, so each scroll id covers only its own row
                    // (a bare .position view would fill the whole map and break scrollTo).
                    GeometryReader { geo in
                        VStack(spacing: 0) {
                            ForEach(Array(levelIds.enumerated()), id: \.element) { k, id in
                                Color.clear
                                    .frame(height: rowHeight)
                                    .overlay {
                                        if let level = try? ResolvedLevel(config: config, levelId: id) {
                                            node(level, current: current, purchasable: purchasable)
                                                .position(x: point(k, width: geo.size.width).x, y: rowHeight / 2)
                                        }
                                    }
                                    .overlay(alignment: point(k, width: geo.size.width).x > geo.size.width / 2 ? .topLeading : .topTrailing) {
                                        if let chapter = config.chapters.first(where: { $0.firstLevel == id }) {
                                            ChapterBanner(number: (config.chapters.firstIndex(of: chapter) ?? 0) + 1, name: chapter.name)
                                                .padding(.horizontal, 12)
                                                .offset(y: -6)
                                        }
                                    }
                                    .id(MapRowID.level(id))
                            }
                        }
                    }
                }
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
                .background(alignment: .bottom) {
                    MapBackground(chapters: config.chapters, levelIds: levelIds, rowHeight: rowHeight)
                        .frame(height: rowHeight * CGFloat(levelIds.count))
                }
            }
            .background {
                // Above the map shows the first chapter's sky, below level 100 the last chapter's colour.
                VStack(spacing: 0) {
                    config.chapters.first.map { MapTheme($0.theme).top } ?? Theme.background
                    config.chapters.last.map { MapTheme($0.theme).bottom } ?? Theme.background
                }
                .ignoresSafeArea()
            }
            .safeAreaInset(edge: .top) { header }
            .safeAreaInset(edge: .bottom) {
                if ads.showBannerOnMap {
                    AdMobBanner(unitId: ads.bannerUnitId)
                        .frame(width: 320, height: 50)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
            }
            .onAppear {
                Task {
                    // Wait one layout pass so the rows exist before scrolling to the current level.
                    try? await Task.sleep(for: .milliseconds(50))
                    proxy.scrollTo(MapRowID.level(current), anchor: .center)
                    showMapTip()
                }
            }
            .onChange(of: playing == nil) { _, closed in
                if closed {
                    withAnimation { proxy.scrollTo(MapRowID.level(player.highestUnlocked(in: config)), anchor: .center) }
                    showMapTip()
                }
            }
        }
        .tipOverlay(tip, text: tip.map { TipEngine.text($0, config: config, level: nil) } ?? "") {
            if let t = tip { player.markTipSeen(t.id) }
            withAnimation { tip = nil }
        }
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .bottom) {
            if let note = lockedNote {
                Text(note)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .fullScreenCover(item: $playing) { req in
            GameScreen(config: config, player: player, startLevel: req.levelId)
                .environment(store)
                .environment(ads)
        }
        .sheet(item: $shopReason) { r in
            ShopSheet(config: config, player: player, store: store, ads: ads, reason: r.text).adHost()
        }
        .sheet(isPresented: $showSettings, onDismiss: showMapTip) { SettingsSheet(player: player, store: store) }
        .sheet(isPresented: $showHelp, onDismiss: showMapTip) { HowToPlayView(config: config) }
        .alert("Open level \(unlockCandidate ?? 0)?",
               isPresented: Binding(get: { unlockCandidate != nil }, set: { if !$0 { unlockCandidate = nil } })) {
            Button("Open for \(config.economy.unlockLevelCoins) coins") { buyUnlock() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Skip ahead without finishing level \((unlockCandidate ?? 1) - 1). You have \(player.coins) coins.")
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Hi, \(player.username ?? "")").font(.subheadline.weight(.semibold))
                Text("\(player.completedCount) of \(levelIds.count) levels").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { shopReason = ShopReason(text: nil) } label: { CoinsChip(coins: player.coins) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the coin shop")
            Button { showHelp = true } label: {
                Image(systemName: "questionmark").font(.title3.weight(.bold)).frame(width: 40, height: 40)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().stroke(Theme.line, lineWidth: 1.5))   // same gray edge as the coins chip
            }
            .buttonStyle(.plain)
            .tipAnchor(.help)
            .accessibilityLabel("How to play")
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill").font(.title3).frame(width: 40, height: 40)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().stroke(Theme.line, lineWidth: 1.5))   // same gray edge as the coins chip
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: Path

    /// Node centre for the k-th level: rows go down, x swings left and right.
    private func point(_ k: Int, width: CGFloat) -> CGPoint {
        let amplitude = min(110, width / 2 - 56)
        return CGPoint(x: width / 2 + amplitude * sin(Double(k) * 0.85), y: rowHeight / 2 + rowHeight * CGFloat(k))
    }

    private func pathLine(width: CGFloat, current: Int) -> some View {
        let currentIndex = levelIds.firstIndex(of: current) ?? 0
        func curve(_ range: ClosedRange<Int>) -> Path {
            Path { p in
                guard range.lowerBound < levelIds.count else { return }
                p.move(to: point(range.lowerBound, width: width))
                for k in range.dropFirst() where k < levelIds.count {
                    let a = point(k - 1, width: width), b = point(k, width: width)
                    p.addCurve(to: b, control1: CGPoint(x: a.x, y: a.y + rowHeight / 2), control2: CGPoint(x: b.x, y: b.y - rowHeight / 2))
                }
            }
        }
        return ZStack {
            curve(0...max(0, levelIds.count - 1))
                .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 8, lineCap: .round, dash: [2, 14]))
            curve(0...currentIndex)
                .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 10, lineCap: .round))
        }
    }

    @ViewBuilder
    private func node(_ level: ResolvedLevel, current: Int, purchasable: Int?) -> some View {
        let unlocked = player.isUnlocked(level.id, in: config)
        let done = player.isCompleted(level.id)
        let isCurrent = level.id == current
        LevelNode(level: level, done: done, isCurrent: isCurrent, unlocked: unlocked,
                  purchasable: level.id == purchasable, unlockCost: config.economy.unlockLevelCoins,
                  best: player.bestScore(level.id)) {
            tap(level.id, unlocked: unlocked, purchasable: level.id == purchasable)
        }
        .modifier(OptionalTipAnchor(anchor: isCurrent ? .currentLevel : (level.id == purchasable ? .nextLocked : nil)))
    }

    private func tap(_ id: Int, unlocked: Bool, purchasable: Bool) {
        if unlocked {
            Haptics.select()
            playing = PlayRequest(levelId: id)
        } else if purchasable {
            Haptics.select()
            unlockCandidate = id
        } else {
            Haptics.warning()
            let prev = player.highestUnlocked(in: config)
            withAnimation { lockedNote = "Finish level \(prev) to get closer." }
            Task { try? await Task.sleep(for: .seconds(2)); withAnimation { lockedNote = nil } }
        }
    }

    private func buyUnlock() {
        guard let id = unlockCandidate else { return }
        switch player.unlock(id, config: config) {
        case .unlocked:
            Haptics.unlock()
        case .notEnoughCoins:
            Haptics.warning()
            shopReason = ShopReason(text: "Opening level \(id) costs \(config.economy.unlockLevelCoins) coins. You have \(player.coins).")
        case .notAllowed:
            break
        }
        unlockCandidate = nil
    }

    private func showMapTip() {
        guard playing == nil, tip == nil else { return }
        var available: Set<TipAnchor> = [.currentLevel, .help]
        if player.nextLockedLevel(in: config) != nil { available.insert(.nextLocked) }
        let next = TipEngine.next(.mapOpen, config: config, player: player,
                                  mapLevel: player.highestUnlocked(in: config), available: available)
        Task {
            try? await Task.sleep(for: .milliseconds(600))   // let the scroll settle first
            withAnimation { tip = next }
        }
    }
}

private struct OptionalTipAnchor: ViewModifier {
    let anchor: TipAnchor?
    func body(content: Content) -> some View {
        if let anchor { content.tipAnchor(anchor) } else { content }
    }
}

private struct LevelNode: View {
    let level: ResolvedLevel
    let done: Bool
    let isCurrent: Bool
    let unlocked: Bool
    let purchasable: Bool
    let unlockCost: Int
    let best: Int?
    let action: () -> Void
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var size: CGFloat { isCurrent ? 82 : (level.milestone ? 70 : 62) }

    var body: some View {
        Button(action: action) {
            ZStack {
                if isCurrent {
                    Circle().stroke(Theme.accent.opacity(0.35), lineWidth: 6)
                        .frame(width: size + 18, height: size + 18)
                        .scaleEffect(pulse ? 1.12 : 0.96)
                        .opacity(pulse ? 0 : 1)
                }
                Circle()
                    .fill(fill)
                    .background(Circle().fill(.white))   // solid, so the map art never shows through a level
                    .frame(width: size, height: size)
                    .overlay(Circle().stroke(level.milestone ? Theme.gold : (unlocked && !done && !isCurrent ? .white : .clear), lineWidth: level.milestone ? 4 : 3))
                    .shadow(color: .black.opacity(unlocked ? 0.15 : 0), radius: 6, y: 4)
                VStack(spacing: 0) {
                    if unlocked {
                        Text("\(level.id)").font(Theme.display(isCurrent ? 30 : 24, .bold))
                        if isCurrent { Text("PLAY").font(.system(size: 10, weight: .heavy)).tracking(1) }
                        else if done { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)) }
                    } else {
                        Image(systemName: "lock.fill").font(.system(size: 18, weight: .bold))
                        Text("\(level.id)").font(.system(size: 12, weight: .bold))
                    }
                }
                .foregroundStyle(unlocked ? Color.white : Color.secondary)
            }
            .frame(width: size + 20, height: size + 20)
            .overlay(alignment: .bottom) {
                if purchasable {
                    HStack(spacing: 3) { CoinIcon(size: 12); Text("\(unlockCost)").font(.caption2.weight(.bold)) }
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().stroke(Theme.gold, lineWidth: 1.5))
                        .offset(y: 8)
                }
            }
            .overlay(alignment: .bottom) {
                if unlocked {
                    LevelBadge(level: level)
                        .offset(y: 12)
                }
            }
        }
        .buttonStyle(.plain)
        .onAppear {
            guard isCurrent, !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityLabel(accessibility)
    }

    private var fill: Color {
        if isCurrent { return Theme.accent }
        if done { return Theme.good }
        if unlocked { return Theme.accent.opacity(0.7) }
        return Theme.board
    }

    private var accessibility: String {
        var s = "Level \(level.id), \(goalText(level))"
        if done { s += ", done" + (best.map { ", best score \($0)" } ?? "") }
        if isCurrent { s += ", current level" }
        if !unlocked { s += purchasable ? ", locked, open for \(unlockCost) coins" : ", locked" }
        return s
    }
}

/// Small chip next to a node: operation and target, plus the goal and limit icons.
private struct LevelBadge: View {
    let level: ResolvedLevel
    var body: some View {
        HStack(spacing: 3) {
            if level.operation != .sum {
                // Subtract and multiply levels get a coloured sign, so the new rule stands out on the map.
                Text(level.operation.symbol)
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(level.operation.badgeColor)
            }
            // "3 apart" reads more clearly than "Make 3" for subtraction.
            Text(level.operation == .difference ? "\(level.target) apart" : "Make \(level.target)")
            Image(systemName: level.goal.type.systemImage)
            if level.timeLimitSec != nil { Image(systemName: "timer") }
            else if level.moveLimit != nil { Image(systemName: "number") }
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(Color(white: 0.25))
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(.white.opacity(0.92), in: Capsule())
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// "Chapter 2 · Beach Bay" label at the start of each chapter.
private struct ChapterBanner: View {
    let number: Int
    let name: String
    var body: some View {
        HStack(spacing: 6) {
            Text("CHAPTER \(number)").font(.system(size: 10, weight: .heavy)).tracking(1).opacity(0.7)
            Text(name).font(Theme.display(14, .bold))
        }
        .foregroundStyle(Color(white: 0.15))
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.white.opacity(0.9), in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        .accessibilityElement(children: .combine)
    }
}

extension GoalType {
    var systemImage: String {
        switch self {
        case .clear: return "square.dashed"
        case .matches: return "arrow.left.arrow.right"
        case .score: return "star"
        }
    }
}

extension Operation {
    /// Colour of the sign on map badges and in How to play.
    var badgeColor: Color {
        switch self {
        case .sum: return Color(white: 0.25)
        case .difference: return Color(red: 0.13, green: 0.45, blue: 0.85)
        case .product: return Color(red: 0.80, green: 0.30, blue: 0.10)
        }
    }
}

/// Scroll id of a level's row on the map. Its own type, so no other view's id (a plain Int from a
/// ForEach, for example) can ever be mistaken for a level when the map scrolls.
enum MapRowID: Hashable {
    case level(Int)
}
