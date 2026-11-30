import SwiftUI

@main
struct Sum10App: App {
    @State private var config: GameConfig
    @State private var player: PlayerStore
    @State private var store: StoreManager
    @State private var ads: AdManager

    init() {
        let config = GameConfig.bundled()
        let player = PlayerStore()
        Haptics.allowedByConfig = config.feedback.haptics
        _config = State(initialValue: config)
        _player = State(initialValue: player)
        _store = State(initialValue: StoreManager(monetization: config.monetization, player: player))
        _ads = State(initialValue: AdManager(settings: config.monetization.ads, player: player))
    }

    var body: some Scene {
        WindowGroup {
            RootView(config: config, player: player)
                .environment(store)
                .environment(ads)
                .tint(Theme.accent)
                .task {
                    Haptics.prepare()
                    await store.start()
                    if !player.adsRemoved { ads.start() }
                }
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
        .adHost()
        .sheet(item: Binding(get: { welcomeBonus.map { BonusItem(amount: $0) } }, set: { if $0 == nil { welcomeBonus = nil } })) { item in
            WelcomeBonusSheet(name: player.username ?? "", bonus: item.amount, economy: config.economy)
                .presentationDetents([.medium])
        }
    }
}

private struct BonusItem: Identifiable {
    let amount: Int
    var id: Int { amount }
}

extension View {
    /// Shows the current ad on top of this screen. Applied to every screen that can be on top
    /// (map, game, shop), so the ad appears wherever the player is.
    func adHost() -> some View { modifier(AdHost()) }
}

private struct AdHost: ViewModifier {
    @Environment(AdManager.self) private var ads

    func body(content: Content) -> some View {
        content.overlay {
            if let kind = ads.showing {
                PlaceholderAdView(kind: kind) { ads.finish(completed: $0) }
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: ads.showing)
    }
}
