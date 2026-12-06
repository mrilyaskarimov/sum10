import SwiftUI

/// Colourful, original illustrated background for the level path. One theme per chapter (levels.json "chapters").
/// Everything is drawn with simple shapes, so there are no image assets or licensed artwork.
struct MapBackground: View {
    let chapters: [ChapterConfig]
    let levelIds: [Int]
    let rowHeight: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // One Canvas per chapter instead of one for the whole map. With 100 levels the map is over
        // 10,000 points tall, and a single Canvas that size can go past the GPU's largest texture
        // (16,384 pixels on a 3x screen) and draw nothing.
        VStack(spacing: 0) {
            ForEach(Array(chapters.indices), id: \.self) { ci in
                let rows = rowRange(ci)
                if !rows.isEmpty {
                    chapterCanvas(ci)
                        .frame(height: CGFloat(rows.count) * rowHeight)
                        // The map scrolls with ScrollViewReader.scrollTo(levelId). A plain Int id here
                        // (0, 1, 2...) would also answer scrollTo(1) and jump to the Beach Bay chapter,
                        // so the backgrounds get string ids that can never match a level.
                        .id("map-background-\(ci)")
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func chapterCanvas(_ ci: Int) -> some View {
        let dark = scheme == .dark
        return Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            let theme = MapTheme(chapters[ci].theme)
            ctx.fill(Path(rect), with: .linearGradient(
                Gradient(colors: [theme.top, theme.bottom]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
            var rng = SeededRandom(seed: UInt64(ci + 1) &* 7919)
            theme.decorate(ctx, rect: rect, rng: &rng)
            // Wavy edge into the next chapter
            if ci + 1 < chapters.count {
                let next = MapTheme(chapters[ci + 1].theme)
                ctx.fill(wave(at: rect.maxY, width: size.width, amplitude: 14), with: .color(next.top))
            }
            if dark {
                ctx.fill(Path(rect), with: .color(.black.opacity(0.28)))
            }
        }
    }

    /// Rows (level indexes) that belong to chapter `ci`.
    func rowRange(_ ci: Int) -> Range<Int> {
        let start = levelIds.firstIndex { $0 >= chapters[ci].firstLevel } ?? levelIds.count
        let end = ci + 1 < chapters.count ? (levelIds.firstIndex { $0 >= chapters[ci + 1].firstLevel } ?? levelIds.count) : levelIds.count
        return start..<max(start, end)
    }

    private func wave(at y: CGFloat, width: CGFloat, amplitude: CGFloat) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: y))
            var x: CGFloat = 0
            while x <= width {
                p.addLine(to: CGPoint(x: x, y: y - amplitude + amplitude * CGFloat(sin(Double(x) / 38))))
                x += 6
            }
            p.addLine(to: CGPoint(x: width, y: y + 2))
            p.addLine(to: CGPoint(x: 0, y: y + 2))
            p.closeSubpath()
        }
    }
}

/// The chapter looks. Unknown names fall back to the meadow.
struct MapTheme {
    enum Kind: String { case meadow, beach, candy, sunset, space, snow, reef, jungle, volcano, rainbow }
    let kind: Kind
    init(_ name: String) { kind = Kind(rawValue: name) ?? .meadow }

    var top: Color {
        switch kind {
        case .meadow: return Color(red: 0.75, green: 0.91, blue: 1.00)
        case .beach: return Color(red: 0.55, green: 0.85, blue: 0.97)
        case .candy: return Color(red: 1.00, green: 0.84, blue: 0.92)
        case .sunset: return Color(red: 1.00, green: 0.80, blue: 0.55)
        case .space: return Color(red: 0.20, green: 0.19, blue: 0.47)
        case .snow: return Color(red: 0.80, green: 0.90, blue: 1.00)
        case .reef: return Color(red: 0.25, green: 0.78, blue: 0.85)
        case .jungle: return Color(red: 0.55, green: 0.85, blue: 0.55)
        case .volcano: return Color(red: 0.98, green: 0.62, blue: 0.40)
        case .rainbow: return Color(red: 0.80, green: 0.75, blue: 1.00)
        }
    }

    var bottom: Color {
        switch kind {
        case .meadow: return Color(red: 0.62, green: 0.86, blue: 0.55)
        case .beach: return Color(red: 1.00, green: 0.91, blue: 0.70)
        case .candy: return Color(red: 0.87, green: 0.79, blue: 1.00)
        case .sunset: return Color(red: 1.00, green: 0.56, blue: 0.62)
        case .space: return Color(red: 0.42, green: 0.30, blue: 0.76)
        case .snow: return Color(red: 0.93, green: 0.96, blue: 1.00)
        case .reef: return Color(red: 0.10, green: 0.42, blue: 0.70)
        case .jungle: return Color(red: 0.20, green: 0.58, blue: 0.38)
        case .volcano: return Color(red: 0.62, green: 0.25, blue: 0.30)
        case .rainbow: return Color(red: 1.00, green: 0.80, blue: 0.88)
        }
    }

    /// Path dots between levels: light on dark themes, white elsewhere.
    var trail: Color { .white.opacity(0.85) }

    func decorate(_ ctx: GraphicsContext, rect: CGRect, rng: inout SeededRandom) {
        func r(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b, using: &rng) }
        let w = rect.width
        switch kind {
        case .meadow:
            for k in 0..<5 {   // rolling hills on alternate sides
                let y = rect.minY + rect.height * (0.15 + 0.19 * CGFloat(k))
                let left = k % 2 == 0
                let hill = CGRect(x: left ? -w * 0.35 : w * 0.55, y: y, width: w * 0.8, height: 160)
                ctx.fill(Path(ellipseIn: hill), with: .color(Color(red: 0.49, green: 0.79, blue: 0.45).opacity(0.55)))
            }
            for _ in 0..<6 { cloud(ctx, at: CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY)), scale: r(0.7, 1.3)) }
            for _ in 0..<40 {  // flowers
                let c = [Color.white, Color.yellow, Color.pink][Int(r(0, 2.99))]
                let p = CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: 7, height: 7)), with: .color(c.opacity(0.9)))
            }
        case .beach:
            for k in 0..<9 {   // gentle waves in the top half
                let y = rect.minY + 60 + CGFloat(k) * 52
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y))
                var x: CGFloat = 0
                while x <= w { p.addLine(to: CGPoint(x: x, y: y + 6 * CGFloat(sin(Double(x) / 22 + Double(k))))); x += 6 }
                ctx.stroke(p, with: .color(.white.opacity(0.45)), lineWidth: 3)
            }
            let sun = CGRect(x: w - 110, y: rect.minY + 40, width: 80, height: 80)
            ctx.fill(Path(ellipseIn: sun.insetBy(dx: -18, dy: -18)), with: .color(Color.yellow.opacity(0.25)))
            ctx.fill(Path(ellipseIn: sun), with: .color(Color(red: 1, green: 0.85, blue: 0.3)))
            for _ in 0..<14 {  // shells and starfish dots on the sand
                let p = CGPoint(x: r(0, w), y: r(rect.midY, rect.maxY))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: r(8, 16), height: r(6, 12))),
                         with: .color(Color(red: 1, green: 0.7, blue: 0.6).opacity(0.8)))
            }
        case .candy:
            for _ in 0..<7 {   // lollipops
                let c = CGPoint(x: r(20, w - 20), y: r(rect.minY + 40, rect.maxY - 40))
                let rad = r(18, 30)
                ctx.fill(Path(CGRect(x: c.x - 2, y: c.y, width: 4, height: rad * 2.2)), with: .color(.white.opacity(0.8)))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - rad, y: c.y - rad, width: rad * 2, height: rad * 2)),
                         with: .color([Color.pink, Color.purple, Color.orange][Int(r(0, 2.99))].opacity(0.55)))
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rad * 0.55, y: c.y - rad * 0.55, width: rad * 1.1, height: rad * 1.1)),
                           with: .color(.white.opacity(0.7)), lineWidth: 3)
            }
            for _ in 0..<70 {  // sprinkles
                let p = CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY))
                let rot = CGAffineTransform(rotationAngle: r(0, .pi))
                let piece = Path(roundedRect: CGRect(x: -5, y: -1.5, width: 10, height: 3), cornerRadius: 1.5)
                    .applying(rot).applying(CGAffineTransform(translationX: p.x, y: p.y))
                ctx.fill(piece, with: .color([Color.white, Color.yellow, Color.mint, Color.pink][Int(r(0, 3.99))].opacity(0.9)))
            }
        case .sunset:
            let sun = CGRect(x: w * 0.5 - 70, y: rect.minY + 50, width: 140, height: 140)
            ctx.fill(Path(ellipseIn: sun), with: .color(Color(red: 1, green: 0.93, blue: 0.6).opacity(0.8)))
            for k in 0..<6 {   // dunes
                let y = rect.minY + rect.height * (0.2 + 0.14 * CGFloat(k))
                let left = k % 2 == 1
                let dune = CGRect(x: left ? -w * 0.4 : w * 0.45, y: y, width: w * 0.95, height: 130)
                ctx.fill(Path(ellipseIn: dune), with: .color(Color(red: 0.96, green: 0.55, blue: 0.4).opacity(0.35)))
            }
            for _ in 0..<5 { cloud(ctx, at: CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY)), scale: r(0.6, 1.0), opacity: 0.5) }
        case .space:
            for _ in 0..<90 {  // stars
                let p = CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY))
                let s = r(1.5, 3.5)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: s, height: s)), with: .color(.white.opacity(Double(r(0.5, 1)))))
            }
            for k in 0..<4 {   // planets with rings
                let c = CGPoint(x: k % 2 == 0 ? r(30, w * 0.3) : r(w * 0.7, w - 30), y: rect.minY + rect.height * (0.15 + 0.22 * CGFloat(k)))
                let rad = r(18, 34)
                let col = [Color.orange, Color.cyan, Color.pink, Color.mint][k % 4]
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - rad, y: c.y - rad, width: rad * 2, height: rad * 2)), with: .color(col.opacity(0.85)))
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rad * 1.7, y: c.y - rad * 0.45, width: rad * 3.4, height: rad * 0.9)),
                           with: .color(.white.opacity(0.6)), lineWidth: 2.5)
            }
        case .snow, .reef, .jungle, .volcano, .rainbow:
            decorateMore(ctx, rect: rect, rng: &rng)
        }
    }

    private func decorateMore(_ ctx: GraphicsContext, rect: CGRect, rng: inout SeededRandom) {
        func r(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b, using: &rng) }
        let w = rect.width
        switch kind {
        case .snow:
            for k in 0..<5 {   // snowy mountains with white caps, alternating sides
                let baseY = rect.minY + rect.height * (0.18 + 0.18 * CGFloat(k))
                let peakX = k % 2 == 0 ? r(w * 0.05, w * 0.3) : r(w * 0.7, w * 0.95)
                let half: CGFloat = r(90, 130), h: CGFloat = r(110, 150)
                var m = Path()
                m.move(to: CGPoint(x: peakX - half, y: baseY + h))
                m.addLine(to: CGPoint(x: peakX, y: baseY))
                m.addLine(to: CGPoint(x: peakX + half, y: baseY + h))
                m.closeSubpath()
                ctx.fill(m, with: .color(Color(red: 0.62, green: 0.74, blue: 0.92).opacity(0.7)))
                var cap = Path()
                cap.move(to: CGPoint(x: peakX - half * 0.32, y: baseY + h * 0.32))
                cap.addLine(to: CGPoint(x: peakX, y: baseY))
                cap.addLine(to: CGPoint(x: peakX + half * 0.32, y: baseY + h * 0.32))
                cap.addLine(to: CGPoint(x: peakX + half * 0.1, y: baseY + h * 0.26))
                cap.addLine(to: CGPoint(x: peakX - half * 0.08, y: baseY + h * 0.34))
                cap.closeSubpath()
                ctx.fill(cap, with: .color(.white))
            }
            for _ in 0..<80 {  // falling snow
                let p = CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY)), d = r(3, 7)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: d, height: d)), with: .color(.white.opacity(0.9)))
            }
        case .reef:
            for _ in 0..<40 {  // bubbles
                let p = CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY)), d = r(6, 16)
                ctx.stroke(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: d, height: d)), with: .color(.white.opacity(0.55)), lineWidth: 2)
            }
            for _ in 0..<9 {   // coral branches
                let base = CGPoint(x: r(10, w - 10), y: r(rect.minY + 80, rect.maxY - 10))
                let col = [Color.pink, Color.orange, Color(red: 1, green: 0.45, blue: 0.55)][Int(r(0, 2.99))].opacity(0.75)
                for b in 0..<3 {
                    var c = Path()
                    c.move(to: base)
                    let ang = -CGFloat.pi / 2 + CGFloat(b - 1) * 0.5
                    let len = r(28, 46)
                    c.addLine(to: CGPoint(x: base.x + cos(ang) * len, y: base.y + sin(ang) * len))
                    ctx.stroke(c, with: .color(col), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                }
            }
            for _ in 0..<6 {   // little round fish
                let p = CGPoint(x: r(20, w - 40), y: r(rect.minY, rect.maxY))
                let col = [Color.yellow, Color.orange, Color.mint][Int(r(0, 2.99))]
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: 26, height: 16)), with: .color(col.opacity(0.9)))
                var tail = Path()
                tail.move(to: CGPoint(x: p.x + 24, y: p.y + 8))
                tail.addLine(to: CGPoint(x: p.x + 36, y: p.y + 1))
                tail.addLine(to: CGPoint(x: p.x + 36, y: p.y + 15))
                tail.closeSubpath()
                ctx.fill(tail, with: .color(col.opacity(0.9)))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x + 5, y: p.y + 5, width: 4, height: 4)), with: .color(.black.opacity(0.6)))
            }
        case .jungle:
            for _ in 0..<14 {  // big leaves
                let c = CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY))
                let len = r(40, 70)
                let rot = CGAffineTransform(rotationAngle: r(0, .pi * 2))
                let leaf = Path(ellipseIn: CGRect(x: -len / 2, y: -len / 5, width: len, height: len / 2.5))
                    .applying(rot).applying(CGAffineTransform(translationX: c.x, y: c.y))
                ctx.fill(leaf, with: .color(Color(red: 0.13, green: 0.55, blue: 0.30).opacity(0.55)))
            }
            for k in 0..<3 {   // waterfalls
                let x = k % 2 == 0 ? r(w * 0.05, w * 0.2) : r(w * 0.8, w * 0.92)
                let y = rect.minY + rect.height * (0.1 + 0.3 * CGFloat(k))
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: 26, height: 140), cornerRadius: 10),
                         with: .linearGradient(Gradient(colors: [.white.opacity(0.85), Color.cyan.opacity(0.5)]),
                                               startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: y + 140)))
                ctx.fill(Path(ellipseIn: CGRect(x: x - 16, y: y + 130, width: 58, height: 18)), with: .color(.white.opacity(0.6)))
            }
            for _ in 0..<20 {  // flowers
                let p = CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: 9, height: 9)), with: .color([Color.pink, Color.yellow, Color.orange][Int(r(0, 2.99))]))
            }
        case .volcano:
            for k in 0..<3 {   // volcanoes with lava tops
                let peakX = k % 2 == 0 ? r(w * 0.1, w * 0.3) : r(w * 0.7, w * 0.9)
                let baseY = rect.minY + rect.height * (0.12 + 0.3 * CGFloat(k))
                var v = Path()
                v.move(to: CGPoint(x: peakX - 120, y: baseY + 170))
                v.addLine(to: CGPoint(x: peakX - 24, y: baseY))
                v.addLine(to: CGPoint(x: peakX + 24, y: baseY))
                v.addLine(to: CGPoint(x: peakX + 120, y: baseY + 170))
                v.closeSubpath()
                ctx.fill(v, with: .color(Color(red: 0.42, green: 0.22, blue: 0.24).opacity(0.75)))
                var lava = Path()
                lava.move(to: CGPoint(x: peakX - 24, y: baseY))
                lava.addLine(to: CGPoint(x: peakX + 24, y: baseY))
                lava.addLine(to: CGPoint(x: peakX + 14, y: baseY + 30))
                lava.addLine(to: CGPoint(x: peakX + 4, y: baseY + 18))
                lava.addLine(to: CGPoint(x: peakX - 8, y: baseY + 40))
                lava.addLine(to: CGPoint(x: peakX - 16, y: baseY + 20))
                lava.closeSubpath()
                ctx.fill(lava, with: .color(Color(red: 1, green: 0.55, blue: 0.1)))
                for _ in 0..<3 { cloud(ctx, at: CGPoint(x: peakX + r(-30, 10), y: baseY - r(20, 60)), scale: r(0.5, 0.8), opacity: 0.45) }
            }
            for _ in 0..<40 {  // embers
                let p = CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY)), d = r(3, 6)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: d, height: d)), with: .color(Color(red: 1, green: 0.8, blue: 0.3).opacity(0.85)))
            }
        case .rainbow:
            let bands: [Color] = [.red, .orange, .yellow, .green, .blue, .purple]
            for k in 0..<3 {   // rainbows
                let c = CGPoint(x: k % 2 == 0 ? w * 0.2 : w * 0.8, y: rect.minY + rect.height * (0.25 + 0.3 * CGFloat(k)))
                for (i, col) in bands.enumerated() {
                    let rad = 110 - CGFloat(i) * 9
                    var a = Path()
                    a.addArc(center: c, radius: rad, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                    ctx.stroke(a, with: .color(col.opacity(0.45)), lineWidth: 9)
                }
                cloud(ctx, at: CGPoint(x: c.x - 125, y: c.y), scale: 0.7, opacity: 0.95)
                cloud(ctx, at: CGPoint(x: c.x + 85, y: c.y), scale: 0.7, opacity: 0.95)
            }
            for _ in 0..<30 {  // sparkles
                let p = CGPoint(x: r(0, w), y: r(rect.minY, rect.maxY)), s = r(4, 9)
                var st = Path()
                st.move(to: CGPoint(x: p.x, y: p.y - s)); st.addLine(to: CGPoint(x: p.x + s * 0.3, y: p.y))
                st.addLine(to: CGPoint(x: p.x, y: p.y + s)); st.addLine(to: CGPoint(x: p.x - s * 0.3, y: p.y)); st.closeSubpath()
                ctx.fill(st, with: .color(.white.opacity(0.9)))
            }
        default:
            break
        }
    }

    private func cloud(_ ctx: GraphicsContext, at p: CGPoint, scale s: CGFloat, opacity: Double = 0.8) {
        for (dx, dy, rad) in [(0.0, 0.0, 22.0), (24.0, -10.0, 26.0), (50.0, 0.0, 20.0)] {
            let r = CGFloat(rad) * s
            ctx.fill(Path(ellipseIn: CGRect(x: p.x + CGFloat(dx) * s - r, y: p.y + CGFloat(dy) * s - r, width: r * 2, height: r * 2)),
                     with: .color(.white.opacity(opacity)))
        }
    }
}
