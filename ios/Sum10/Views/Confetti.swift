import SwiftUI

/// Short confetti burst for a finished level. Drawn with Canvas, no assets.
struct ConfettiView: View {
    private struct Piece {
        let x: CGFloat, delay: Double, speed: CGFloat, drift: CGFloat, spin: Double, size: CGFloat, color: Color
    }
    @State private var start = Date()
    private let pieces: [Piece]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(count: Int = 90) {
        var rng = SystemRandomNumberGenerator()
        let colors: [Color] = [.pink, .orange, .yellow, .mint, .cyan, .purple, Theme.accent]
        pieces = (0..<count).map { _ in
            Piece(x: .random(in: 0...1, using: &rng), delay: .random(in: 0...0.6, using: &rng),
                  speed: .random(in: 260...480, using: &rng), drift: .random(in: -60...60, using: &rng),
                  spin: .random(in: 2...8, using: &rng), size: .random(in: 6...11, using: &rng),
                  color: colors.randomElement(using: &rng)!)
        }
    }

    var body: some View {
        if reduceMotion {
            EmptyView()
        } else {
            TimelineView(.animation) { timeline in
                let t = timeline.date.timeIntervalSince(start)
                Canvas { ctx, size in
                    for p in pieces {
                        let lt = t - p.delay
                        guard lt > 0, lt < 3.2 else { continue }
                        let y = -20 + p.speed * CGFloat(lt)
                        let x = p.x * size.width + p.drift * CGFloat(sin(lt * 2))
                        guard y < size.height + 20 else { continue }
                        var c = ctx
                        c.translateBy(x: x, y: y)
                        c.rotate(by: .radians(p.spin * lt))
                        c.fill(Path(CGRect(x: -p.size / 2, y: -p.size / 4, width: p.size, height: p.size / 2)),
                               with: .color(p.color.opacity(lt > 2.6 ? (3.2 - lt) / 0.6 : 1)))
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
