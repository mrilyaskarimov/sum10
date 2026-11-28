import SwiftUI

@main
struct Sum10App: App {
    @State private var config = GameConfig.bundled()
    @State private var player = PlayerStore()

    var body: some Scene {
        WindowGroup {
            RootView(config: config, player: player)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    let config: GameConfig
    let player: PlayerStore
    @State private var welcomeBonus: Int?

    var body: some View {
        Group {
            if player.username == nil {
                WelcomeView(economy: config.economy) { name in
                    let bonus = player.setUsername(name, economy: config.economy)
                    if bonus > 0 { welcomeBonus = bonus }
                }
            } else {
                NavigationStack {
                    LevelMapView(config: config, player: player)
                }
            }
        }
        .sheet(item: Binding(get: { welcomeBonus.map(BonusItem.init) }, set: { if $0 == nil { welcomeBonus = nil } })) { item in
            WelcomeBonusSheet(name: player.username ?? "", bonus: item.amount, economy: config.economy)
                .presentationDetents([.medium])
        }
    }
}

private struct BonusItem: Identifiable {
    let amount: Int
    var id: Int { amount }
}
