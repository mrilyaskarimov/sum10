import SwiftUI

/// Picks first-time tips from levels.json (tutorial.tips). Each tip shows once per player.
enum TipEngine {
    /// The first unseen tip for this moment, or nil.
    static func next(_ trigger: TipTrigger, config: GameConfig, player: PlayerStore,
                     level: ResolvedLevel? = nil, mapLevel: Int? = nil,
                     available: Set<TipAnchor>? = nil) -> TipConfig? {
        config.tutorial.tips.first { tip in
            guard tip.trigger == trigger, !player.hasSeenTip(tip.id) else { return false }
            if let available, !available.contains(tip.anchor) { return false }
            return matches(tip.when, level: level, mapLevel: mapLevel)
        }
    }

    private static func matches(_ when: TipConfig.When?, level: ResolvedLevel?, mapLevel: Int?) -> Bool {
        guard let when else { return true }
        let id = level?.id ?? mapLevel ?? 0
        if let l = when.level, l != id { return false }
        if let m = when.minLevel, id < m { return false }
        if let g = when.goal, level?.goal.type != g { return false }
        if let t = when.timed, (level?.timeLimitSec != nil) != t { return false }
        if let m = when.moveLimit, (level?.moveLimit != nil) != m { return false }
        if let o = when.operation, level?.operation != o { return false }
        return true
    }

    /// A small worked pair for the level's rule, e.g. "4 and 1" for subtract 3 or "3 and 4" for multiply 12.
    /// Same choice as the web prototype.
    static func example(_ level: ResolvedLevel?) -> String {
        guard let level else { return "" }
        for a in level.pool {
            for b in level.pool where a >= b && level.operation.apply(a, b) == level.target {
                return level.operation == .difference ? "\(a) and \(b)" : "\(b) and \(a)"
            }
        }
        return ""
    }

    /// Fills {target}, {example}, {hintCost} and {unlockCost}.
    static func text(_ tip: TipConfig, config: GameConfig, level: ResolvedLevel?) -> String {
        tip.text
            .replacingOccurrences(of: "{example}", with: example(level))
            .replacingOccurrences(of: "{target}", with: level.map { String($0.target) } ?? "")
            .replacingOccurrences(of: "{hintCost}", with: String(config.economy.hintCostCoins))
            .replacingOccurrences(of: "{unlockCost}", with: String(config.economy.unlockLevelCoins))
    }
}

// MARK: Anchors

/// Views mark themselves with `.tipAnchor(.hint)` so a tip can point at them.
struct TipAnchorKey: PreferenceKey {
    static var defaultValue: [TipAnchor: Anchor<CGRect>] = [:]
    static func reduce(value: inout [TipAnchor: Anchor<CGRect>], nextValue: () -> [TipAnchor: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func tipAnchor(_ anchor: TipAnchor) -> some View {
        anchorPreference(key: TipAnchorKey.self, value: .bounds) { [anchor: $0] }
    }

    /// Shows `tip` as a bubble with a bouncing arrow pointing at its anchor.
    /// `onVisibleChange` reports whether the bubble is actually on screen (a tip whose target is off screen
    /// stays hidden), so callers such as the game clock only pause while the player can see it.
    func tipOverlay(_ tip: TipConfig?, text: String, onVisibleChange: @escaping (Bool) -> Void = { _ in },
                    onDismiss: @escaping () -> Void) -> some View {
        overlayPreferenceValue(TipAnchorKey.self) { anchors in
            GeometryReader { geo in
                // Only show when the target is fully on screen, so a tip can never dim a screen
                // whose highlighted part is scrolled out of view.
                if let tip, let anchor = anchors[tip.anchor],
                   CGRect(origin: .zero, size: geo.size).contains(geo[anchor]) {
                    TipBubble(text: text, target: geo[anchor], container: geo.size, onDismiss: onDismiss)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                        .onAppear { onVisibleChange(true) }
                        .onDisappear { onVisibleChange(false) }
                }
            }
        }
    }
}

// MARK: Bubble

private struct TipBubble: View {
    let text: String
    let target: CGRect
    let container: CGSize
    let onDismiss: () -> Void
    @State private var bounce = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Put the bubble below the target if there is room, otherwise above it.
        let below = target.maxY + 150 < container.height
        let arrowY = below ? target.maxY + 10 : target.minY - 10
        let bubbleWidth = min(320, container.width - 32)
        let bubbleX = min(max(target.midX, 16 + bubbleWidth / 2), container.width - 16 - bubbleWidth / 2)

        ZStack(alignment: .topLeading) {
            // Light dim with a highlight ring around the target. Tap anywhere to close.
            // Even-odd fill: a big rectangle with a rounded hole over the target, drawn in the same
            // coordinate space as the target so the hole always lines up with the gold outline.
            Path { p in
                p.addRect(CGRect(x: -400, y: -400, width: container.width + 800, height: container.height + 800))
                p.addRoundedRect(in: target.insetBy(dx: -6, dy: -6), cornerSize: CGSize(width: 16, height: 16))
            }
            .fill(Color.black.opacity(0.28), style: FillStyle(eoFill: true))
            .contentShape(Rectangle())
            .onTapGesture(perform: onDismiss)

            RoundedRectangle(cornerRadius: 16)
                .stroke(Theme.gold, lineWidth: 3)
                .frame(width: target.width + 12, height: target.height + 12)
                .position(x: target.midX, y: target.midY)
                .allowsHitTesting(false)

            Image(systemName: below ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                .font(.system(size: 26))
                .foregroundStyle(Theme.accent)
                .offset(y: bounce ? (below ? 6 : -6) : 0)
                .position(x: target.midX, y: arrowY + (below ? 10 : -10))
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 12) {
                Text(text)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: onDismiss) {
                    Text("Got it").font(.subheadline.weight(.bold)).padding(.horizontal, 14).padding(.vertical, 6)
                        .background(.white, in: Capsule())
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(16)
            .frame(width: bubbleWidth, alignment: .leading)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18))
            .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
            .position(x: bubbleX, y: below ? arrowY + 80 : arrowY - 80)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { bounce = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// Animated hand that slides from one tile to its partner, used by the "pair" demo tip.
struct PairDemoHand: View {
    let from: CGPoint
    let to: CGPoint
    @State private var atEnd = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "hand.point.up.left.fill")
            .font(.system(size: 40))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
            .position(x: (atEnd ? to.x : from.x) + 14, y: (atEnd ? to.y : from.y) + 22)
            .allowsHitTesting(false)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).delay(0.3).repeatForever(autoreverses: true)) { atEnd = true }
            }
            .accessibilityHidden(true)
    }
}
