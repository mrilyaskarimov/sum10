import SwiftUI
import UIKit
import CoreHaptics

enum Theme {
    /// Brand blue. Lighter in dark mode so blue text (buttons, links in lists) stays readable on dark backgrounds.
    static let accent = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.40, green: 0.57, blue: 1.00, alpha: 1)
        : UIColor(red: 0.15, green: 0.31, blue: 0.85, alpha: 1) })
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
///
/// Uses Core Haptics (the Taptic Engine directly, like most games) and falls back to UIKit feedback
/// generators. Generators are kept alive and prepared ahead of time: a generator created and fired in
/// the same moment is often too late to wake the Taptic Engine on a real iPhone, so nothing is felt.
enum Haptics {
    static var enabled = true
    static var allowedByConfig = true
    private static var on: Bool { enabled && allowedByConfig }

    private static let supportsCore = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private static var engine: CHHapticEngine?
    private static let selection = UISelectionFeedbackGenerator()
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let notify = UINotificationFeedbackGenerator()

    /// Call once at launch (and again when the app comes back) so the first tap already vibrates.
    static func prepare() {
        selection.prepare(); light.prepare(); medium.prepare(); rigid.prepare(); notify.prepare()
        guard supportsCore, engine == nil else { return }
        do {
            let e = try CHHapticEngine()
            e.isAutoShutdownEnabled = true
            e.playsHapticsOnly = true
            e.resetHandler = { [weak e] in try? e?.start() }
            e.stoppedHandler = { _ in DispatchQueue.main.async { engine = nil } }
            try e.start()
            engine = e
        } catch {
            engine = nil
        }
    }

    /// Plays short taps. Each pair is (delay in seconds, intensity 0...1); sharpness sets how crisp it feels.
    private static func play(_ taps: [(Double, Float)], sharpness: Float, fallback: () -> Void) {
        guard on else { return }
        if engine == nil { prepare() }
        if let engine {
            let events = taps.map { t, i in
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: i),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
                ], relativeTime: t)
            }
            do {
                try engine.start()
                let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
                try player.start(atTime: CHHapticTimeImmediate)
                return
            } catch {
                // fall through to UIKit
            }
        }
        fallback()
    }

    static func select() { play([(0, 0.45)], sharpness: 0.8) { selection.selectionChanged(); selection.prepare() } }
    static func match(combo: Int) {
        play([(0, combo > 0 ? 0.85 : 0.6)], sharpness: 0.5) { (combo > 0 ? medium : light).impactOccurred(); medium.prepare(); light.prepare() }
    }
    static func wrong() { play([(0, 0.9), (0.12, 0.9)], sharpness: 0.2) { notify.notificationOccurred(.error); notify.prepare() } }
    static func hint() { play([(0, 0.8)], sharpness: 0.9) { rigid.impactOccurred(intensity: 0.8); rigid.prepare() } }
    static func win() { play([(0, 0.6), (0.1, 0.8), (0.22, 1.0)], sharpness: 0.6) { notify.notificationOccurred(.success); notify.prepare() } }
    static func unlock() { win() }
    static func warning() { play([(0, 0.7), (0.15, 0.5)], sharpness: 0.4) { notify.notificationOccurred(.warning); notify.prepare() } }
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
