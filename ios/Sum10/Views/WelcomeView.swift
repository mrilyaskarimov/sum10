import SwiftUI

struct WelcomeView: View {
    let economy: Economy
    let onStart: (String) -> Void
    @State private var name = ""
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer()
            logo
            Text("Sum10").font(Theme.display(44, .bold))
            Text("Tap two neighbouring tiles that make the target number. They vanish, new ones fall in, and quick pairs build a combo.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                Text("PICK A USERNAME").font(.caption.weight(.semibold)).tracking(1.2).foregroundStyle(.secondary)
                TextField("e.g. tenmaster", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .submitLabel(.go)
                    .onSubmit(start)
                    .onChange(of: name) { _, new in if new.count > 16 { name = String(new.prefix(16)) } }
                    .padding(14)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1.5))
                Button(action: start) {
                    Text("Start playing").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .controlSize(.large)
                .disabled(trimmed.isEmpty)
            }
            HStack(spacing: 8) {
                CoinIcon(size: 16)
                Text("\(economy.welcomeBonusCoins) coin welcome bonus when you set your username")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
    }

    private var logo: some View {
        let cells: [(String, Int)] = [("3", 3), ("7", 7), ("=", 10), ("6", 6), ("4", 4), ("10", 1)]
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(64), spacing: 8), count: 3), alignment: .leading, spacing: 8) {
            ForEach(cells.indices, id: \.self) { k in
                Text(cells[k].0)
                    .font(Theme.display(30, .bold))
                    .frame(width: 64, height: 64)
                    .background(Theme.tile(cells[k].1, dark: scheme == .dark), in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .frame(width: 208, alignment: .leading)
        .accessibilityHidden(true)
    }

    private func start() {
        guard !trimmed.isEmpty else { return }
        onStart(trimmed)
    }
}

struct WelcomeBonusSheet: View {
    let name: String
    let bonus: Int
    let economy: Economy
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome, \(name)!").font(Theme.display(28))
            HStack(spacing: 8) {
                CoinIcon(size: 24)
                Text("+\(bonus) welcome bonus").font(Theme.display(22)).foregroundStyle(Theme.gold)
            }
            Text("Use coins for hints (\(economy.hintCostCoins) each). Every level you finish pays \(economy.levelCompleteCoins) more.")
                .foregroundStyle(.secondary)
            Button { dismiss() } label: {
                Text("Let's go").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(24)
    }
}
