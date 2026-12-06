import SwiftUI

/// Explains the rules and every icon used on the map and in levels. All numbers come from levels.json.
struct HowToPlayView: View {
    let config: GameConfig
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    section("The idea") {
                        PairDemo(dark: scheme == .dark)
                        Text("Tap two tiles that touch (up, down, left or right) and make the level's number. They disappear and new tiles fall in.")
                    }
                    section("On the map") {
                        row(badge: AnyView(LegendBadge(text: "Make 10")), "Pairs in this level must make 10.")
                        row(icon: "checkmark.circle.fill", tint: Theme.good, "Finished. You can play it again.")
                        row(badge: AnyView(Text("PLAY").font(.system(size: 10, weight: .heavy)).padding(6).background(Theme.accent, in: Capsule()).foregroundStyle(.white)), "Your next level.")
                        row(badge: AnyView(Circle().fill(Theme.accent.opacity(0.7)).background(Circle().fill(.white)).overlay(Circle().stroke(.white, lineWidth: 2)).frame(width: 26, height: 26)), "Open but not finished yet, for example a level you opened early with coins.")
                        row(icon: "lock.fill", tint: .secondary, "Locked. Finish the level before it to open it.")
                        row(badge: AnyView(HStack(spacing: 3) { CoinIcon(size: 12); Text("\(config.economy.unlockLevelCoins)").font(.caption2.weight(.bold)) }), "Open the next locked level early for \(config.economy.unlockLevelCoins) coins.")
                        row(icon: "circle", tint: Theme.gold, "Gold ring: a bonus level that pays extra coins.")
                    }
                    if config.levels.contains(where: { $0.operation != nil && $0.operation != .sum }) {
                        section("New rules in later levels") {
                            row(badge: AnyView(LegendBadge(text: "3 apart", sign: .difference)), "Subtract: two neighbours that are 3 apart, like 7 and 4.")
                            row(badge: AnyView(LegendBadge(text: "Make 12", sign: .product)), "Multiply: two neighbours that multiply to 12, like 3 and 4.")
                            Text("The sign at the top of each level always shows its rule.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    section("Level goals") {
                        row(icon: GoalType.clear.systemImage, "Clear the board: remove every tile.")
                        row(icon: GoalType.matches.systemImage, "Make pairs: make a number of pairs.")
                        row(icon: GoalType.score.systemImage, "Reach a score: get enough points.")
                        row(icon: "timer", "Timed: finish before the clock runs out.")
                        row(icon: "number", "Moves: you only have a set number of moves.")
                    }
                    section("Points and combos") {
                        Text("Each pair gives \(config.scoring.pointsPerMatch) points. Make the next pair within \(Int(config.scoring.comboWindowSec)) seconds to build a combo: ×2, ×3, up to ×\(config.scoring.maxMultiplier.compact).")
                    }
                    section("Coins") {
                        row(icon: "gift.fill", tint: Theme.gold, "\(config.economy.welcomeBonusCoins) coins welcome bonus.")
                        row(icon: "flag.checkered", "\(config.economy.levelCompleteCoins) coins for each new level you finish.")
                        row(icon: "lightbulb.fill", tint: Theme.gold, "A hint costs \(config.economy.hintCostCoins) coins. Showing the same hint again is free.")
                        if config.monetization.ads.enabled {
                            row(icon: "play.rectangle.fill", "Watch an ad in the shop for \(config.monetization.ads.rewardedAdCoins) coins.")
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("How to play")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(Theme.display(20))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    private func row(icon: String, tint: Color = .primary, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 44)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(badge: AnyView, _ text: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            badge.frame(width: 44)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct LegendBadge: View {
    let text: String
    var sign: Operation? = nil
    var body: some View {
        HStack(spacing: 2) {
            if let sign {
                Text(sign.symbol).font(.system(size: 10, weight: .black)).foregroundStyle(sign.badgeColor)
            }
            Text(text).font(.system(size: 9, weight: .semibold)).foregroundStyle(Color(white: 0.25))
        }
            .padding(.horizontal, 5).padding(.vertical, 3)
            .background(.white, in: Capsule())
            .overlay(Capsule().stroke(Theme.line))
            .fixedSize()
    }
}

/// Two tiles that pop away, then come back, over and over.
private struct PairDemo: View {
    let dark: Bool
    @State private var popped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            tile(3, active: true)
            tile(7, active: true)
            tile(5, active: false)
            Text("3 + 7 = 10").font(Theme.display(18)).foregroundStyle(.secondary).padding(.leading, 6)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.7).delay(0.4).repeatForever(autoreverses: true)) { popped = true }
        }
        .accessibilityLabel("Example: 3 and 7 next to each other make 10")
    }

    private func tile(_ v: Int, active: Bool) -> some View {
        Text("\(v)").font(Theme.display(24))
            .frame(width: 48, height: 48)
            .background(Theme.tile(v, dark: dark), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.accent, lineWidth: active && !popped ? 3 : 0))
            .scaleEffect(active && popped ? 0.2 : 1)
            .opacity(active && popped ? 0 : 1)
    }
}
