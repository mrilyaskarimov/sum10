import SwiftUI

struct LevelMapView: View {
    let config: GameConfig
    let player: PlayerStore
    @State private var playing: PlayRequest?
    @State private var confirmReset = false

    struct PlayRequest: Identifiable, Hashable {
        let levelId: Int
        var id: Int { levelId }
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)

    var body: some View {
        let current = player.highestUnlocked(in: config)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Levels").font(Theme.display(28))
                    Text("\(player.completedCount) of \(config.levels.count) complete")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                legend
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(config.levels) { raw in
                        if let level = try? ResolvedLevel(config: config, levelId: raw.id) {
                            LevelCell(level: level,
                                      done: player.isCompleted(raw.id),
                                      current: raw.id == current,
                                      locked: raw.id > current) {
                                playing = PlayRequest(levelId: raw.id)
                            }
                        }
                    }
                }
                #if DEBUG
                Button("Reset progress (testing)", role: .destructive) { confirmReset = true }
                    .font(.footnote)
                    .padding(.top, 8)
                #endif
            }
            .padding(16)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Text("Hi, \(player.username ?? "")").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            ToolbarItem(placement: .topBarTrailing) { CoinsChip(coins: player.coins) }
        }
        .fullScreenCover(item: $playing) { req in
            GameScreen(config: config, player: player, startLevel: req.levelId)
        }
        .confirmationDialog("Reset progress?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { player.reset() }
        } message: {
            Text("This clears your username, coins and finished levels on this device.")
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            Label("clear", systemImage: "square.dashed")
            Label("pairs", systemImage: "arrow.left.arrow.right")
            Label("score", systemImage: "star")
            Label("timed", systemImage: "timer")
            Label("moves", systemImage: "number")
        }
        .labelStyle(CompactLabel())
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

private struct CompactLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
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

private struct LevelCell: View {
    let level: ResolvedLevel
    let done: Bool
    let current: Bool
    let locked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text("\(level.id)")
                    .font(Theme.display(20))
                    .underline(level.milestone, color: Theme.gold)
                HStack(spacing: 2) {
                    Text("\(level.operation.symbol)\(level.target)")
                    Image(systemName: level.goal.type.systemImage)
                    if level.timeLimitSec != nil { Image(systemName: "timer") }
                    else if level.moveLimit != nil { Image(systemName: "number") }
                }
                .font(.system(size: 9, weight: .medium))
                .opacity(0.8)
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .foregroundStyle(current ? Color.white : (locked ? Color.secondary : Color.primary))
            .background(background, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(done ? Theme.good : (locked ? .clear : Theme.line), lineWidth: 1.5))
            .overlay(alignment: .topTrailing) {
                if done { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.good).padding(5) }
            }
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .accessibilityLabel("Level \(level.id), \(goalText(level))\(locked ? ", locked" : "")\(done ? ", done" : "")")
    }

    private var background: Color {
        if current { return Theme.accent }
        if locked { return Theme.board }
        return Theme.surface
    }
}
