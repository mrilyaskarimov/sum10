import SwiftUI

/// Stand-in for real ads until an ad network account (e.g. Google AdMob) is connected.
/// Same timing and flow as a real ad, so the game can be tested end to end.
struct PlaceholderAdView: View {
    let kind: AdManager.Kind
    let onClose: (_ completed: Bool) -> Void
    @State private var remaining = 5

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.accent, Theme.good], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                Text("TEST AD").font(.caption.weight(.bold)).tracking(2).foregroundStyle(.white.opacity(0.8))
                Text(kind == .rewarded ? "Watch to the end to earn coins" : "Ad break")
                    .font(Theme.display(28)).foregroundStyle(.white).multilineTextAlignment(.center)
                Text("Real, kid-safe ads appear here once the ad account is connected.")
                    .font(.footnote).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
            }
            .padding(32)
        }
        .overlay(alignment: .topTrailing) {
            Button {
                onClose(remaining == 0)
            } label: {
                Group {
                    if remaining > 0 { Text("\(remaining)").monospacedDigit() } else { Image(systemName: "xmark") }
                }
                .font(.headline)
                .frame(width: 40, height: 40)
                .background(.black.opacity(0.35), in: Circle())
                .foregroundStyle(.white)
            }
            .disabled(remaining > 0 && kind == .interstitial)
            .padding(16)
            .accessibilityLabel(remaining > 0 ? "Ad ends in \(remaining) seconds" : "Close ad")
        }
        .task {
            while remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                remaining -= 1
            }
        }
    }
}

/// "Ask a grown-up" check shown before any purchase. Required for the App Store Kids category
/// and good practice for a kid-friendly game.
struct ParentalGateView: View {
    let onPass: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var a = Int.random(in: 11...19)
    @State private var b = Int.random(in: 3...9)
    @State private var answer = ""
    @State private var wrong = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Ask a grown-up", systemImage: "person.2.fill").font(Theme.display(26))
            Text("To continue, type the answer:").foregroundStyle(.secondary)
            Text("\(a) × \(b) = ?").font(Theme.display(34)).monospacedDigit()
            TextField("Answer", text: $answer)
                .keyboardType(.numberPad)
                .font(Theme.display(24))
                .padding(12)
                .background(Theme.board, in: RoundedRectangle(cornerRadius: 12))
            if wrong { Text("That's not right. Try again.").foregroundStyle(Theme.bad).font(.footnote) }
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(.bordered)
                Spacer()
                Button("Continue") {
                    if Int(answer) == a * b { dismiss(); onPass() }
                    else { wrong = true; answer = ""; a = Int.random(in: 11...19); b = Int.random(in: 3...9); Haptics.wrong() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(answer.isEmpty)
            }
            .controlSize(.large)
        }
        .padding(24)
    }
}

/// Coins and purchases: watch an ad for coins, remove ads, restore purchases.
struct ShopSheet: View {
    let config: GameConfig
    let player: PlayerStore
    let store: StoreManager
    let ads: AdManager
    var reason: String?
    @Environment(\.dismiss) private var dismiss
    @State private var gate = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                if let reason {
                    Section { Text(reason).foregroundStyle(.secondary) }
                }
                Section {
                    HStack {
                        CoinIcon(size: 28)
                        Text("\(player.coins) coins").font(Theme.display(22)).contentTransition(.numericText())
                    }
                }
                if ads.rewardedAvailable {
                    Section {
                        Button {
                            Task {
                                if await ads.watchRewarded() {
                                    Haptics.win()
                                    message = "+\(ads.rewardedCoins) coins added."
                                } else if ads.noAdAvailable {
                                    ads.noAdAvailable = false
                                    message = "No ad is ready right now. Please try again in a minute."
                                }
                            }
                        } label: {
                            Label("Watch an ad for \(ads.rewardedCoins) coins", systemImage: "play.rectangle.fill")
                        }
                    } footer: {
                        Text("Optional. You choose when to watch.")
                    }
                }
                Section {
                    if player.adsRemoved {
                        Label("Ads removed. Thank you!", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.good)
                    } else {
                        Button {
                            if config.monetization.parentalGate { gate = true } else { buy() }
                        } label: {
                            HStack {
                                Label("Remove ads forever", systemImage: "nosign")
                                Spacer()
                                Text(store.removeAdsPrice).font(.headline)
                            }
                        }
                        .disabled(store.isPurchasing)
                    }
                    Button("Restore purchases") { Task { await store.restore(); message = player.adsRemoved ? "Purchases restored." : "No purchases to restore." } }
                } footer: {
                    Text("One payment removes all ads. Hints and level unlocks still use coins.")
                }
                if let message {
                    Section { Text(message).foregroundStyle(Theme.good) }
                }
            }
            .navigationTitle("Coins")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $gate) {
                ParentalGateView { buy() }.presentationDetents([.medium])
            }
        }
    }

    private func buy() {
        Task {
            if await store.buyRemoveAds() { Haptics.win(); message = "Ads removed. Thank you!" }
            else if let e = store.lastError { message = e }
        }
    }
}

struct SettingsSheet: View {
    let player: PlayerStore
    let store: StoreManager
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Vibration", isOn: Binding(get: { player.hapticsOn }, set: { player.setHaptics($0); if $0 { Haptics.select() } }))
                }
                Section {
                    Button("Show tips again") { player.resetTips(); dismiss() }
                    Button("Restore purchases") { Task { await store.restore() } }
                }
                #if DEBUG
                Section("Testing") {
                    Button("Add 100 coins") { player.add(100) }
                    Button("Reset progress", role: .destructive) { confirmReset = true }
                }
                #endif
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Reset progress?", isPresented: $confirmReset) {
                Button("Reset", role: .destructive) { player.reset(); dismiss() }
            } message: {
                Text("This clears your username, coins and finished levels on this device.")
            }
        }
    }
}
