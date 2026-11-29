import SwiftUI
import UIKit

enum Theme {
    static let accent = Color(red: 0.15, green: 0.31, blue: 0.85)
    static let gold = Color(red: 0.79, green: 0.54, blue: 0.02)
    static let good = Color(red: 0.11, green: 0.54, blue: 0.32)
    static let bad = Color(red: 0.76, green: 0.21, blue: 0.18)
    static let background = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.06, green: 0.10, blue: 0.09, alpha: 1)
        : UIColor(red: 0.91, green: 0.94, blue: 0.93, alpha: 1) })
    static let surface = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.09, green: 0.15, blue: 0.14, alpha: 1)
        : .white })
    static let board = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.07, green: 0.13, blue: 0.12, alpha: 1)
        : UIColor(red: 0.85, green: 0.89, blue: 0.88, alpha: 1) })
    static let line = Color.primary.opacity(0.12)

    /// Each number gets its own pastel colour (same formula as the web prototype).
    static func tile(_ value: Int, dark: Bool) -> Color {
        let hue = Double((value * 47 + 160) % 360) / 360
        return dark
            ? Color(hue: hue, saturation: 0.45, brightness: 0.42)
            : Color(hue: hue, saturation: 0.30, brightness: 0.96)
    }

    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// Vibration feedback. Turned off by the player in Settings, or for everyone with feedback.haptics in levels.json.
enum Haptics {
    static var enabled = true
    static var allowedByConfig = true
    private static var on: Bool { enabled && allowedByConfig }

    static func select() {
        guard on else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
    static func match(combo: Int) {
        guard on else { return }
        UIImpactFeedbackGenerator(style: combo > 0 ? .medium : .light).impactOccurred()
    }
    static func wrong() {
        guard on else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
    static func hint() {
        guard on else { return }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.8)
    }
    static func win() {
        guard on else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    static func unlock() {
        guard on else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    static func warning() {
        guard on else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

struct CoinIcon: View {
    var size: CGFloat = 20
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Color(red: 1, green: 0.88, blue: 0.54), Theme.gold],
                                 center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.7))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct CoinsChip: View {
    let coins: Int
    var body: some View {
        HStack(spacing: 6) {
            CoinIcon()
            Text("\(coins)").font(Theme.display(17)).monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 4)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().stroke(Theme.line, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(coins) coins")
    }
}

extension Double {
    /// 2.0 -> "2", 2.5 -> "2.5"
    var compact: String {
        rounded() == self ? String(Int(self)) : String(format: "%.1f", self)
    }
}

func formatTime(_ seconds: Double) -> String {
    let s = Int(seconds.rounded(.up))
    return "\(s / 60):" + String(format: "%02d", s % 60)
}

func goalText(_ level: ResolvedLevel) -> String {
    var t: String
    switch level.goal.type {
    case .clear: t = "Clear the whole board"
    case .matches: t = "Make \(level.goal.value ?? 0) pairs"
    case .score: t = "Score \(level.goal.value ?? 0) points"
    }
    if let time = level.timeLimitSec { t += " in \(formatTime(time))" }
    if let moves = level.moveLimit { t += " in \(moves) moves" }
    return t
}
