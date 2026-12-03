import SwiftUI

/// Snow or rain over the camera picture, only on screen (never in the photo). Gentle and few, so the picture stays
/// clear; still when the iPhone asks for reduced motion.
struct WeatherOverlay: View {
    let kind: WeatherKind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch kind {
            case .snow: Snowfall(still: reduceMotion)
            case .rain: RainBeads(still: reduceMotion)
            case .clear: EmptyView()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.opacity)
    }
}

/// A small stable random source, so every flake and drop keeps its own path from frame to frame.
private struct Seeded {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state % 1_000_000) / 1_000_000
    }
}

/// Soft snowflakes drifting down, swaying a little, nearer ones bigger and faster.
private struct Snowfall: View {
    let still: Bool
    private struct Flake { let x, phase, speed, size, sway: Double }
    private let flakes: [Flake] = {
        var random = Seeded(42)
        return (0..<130).map { _ in
            let depth = random.next()
            return Flake(x: random.next(), phase: random.next(), speed: 0.035 + depth * 0.08,
                         size: 1.1 + pow(depth, 1.5) * 2.6, sway: 5 + random.next() * 12)
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for flake in flakes {
                    let y = (flake.phase + t * flake.speed).truncatingRemainder(dividingBy: 1.1) - 0.05
                    let x = flake.x * size.width + sin(t * 0.8 + flake.phase * 6.28) * flake.sway
                    let rect = CGRect(x: x - flake.size / 2, y: y * size.height - flake.size / 2, width: flake.size, height: flake.size)
                    context.fill(Path(ellipseIn: rect.insetBy(dx: -flake.size * 0.45, dy: -flake.size * 0.45)),
                                 with: .color(.white.opacity(0.18)))
                    context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.95)))
                }
            }
        }
    }
}

/// Rain on the lens, drawn like real water on glass: each drop is a little lens, so it shows the world upside
/// down (dark ground at its top, bright sky at its bottom), with a thin dark edge, a sharp highlight and light
/// gathered along its lower rim. Drops are slightly uneven and heavier at the bottom; big ones now and then run down
/// and leave a wet trail of tiny beads. A fine mist of droplets sits between them.
private struct RainBeads: View {
    let still: Bool
    private struct Drop { let x, y, size, born, life, runsAt, wobble: Double; let runs: Bool }
    private struct Mist { let x, y, size: Double }
    /// How long one drop's cycle lasts before it comes back somewhere else.
    private static let cycle = 16.0
    private let drops: [Drop] = {
        var random = Seeded(7)
        return (0..<34).map { _ in
            let size = 4 + pow(random.next(), 2.2) * 20
            return Drop(x: random.next(), y: random.next(), size: size, born: random.next() * cycle,
                        life: 9 + random.next() * 6, runsAt: 3 + random.next() * 5, wobble: random.next() * 6.28,
                        runs: size > 13 && random.next() < 0.55)
        }
    }()
    private let mist: [Mist] = {
        var random = Seeded(11)
        return (0..<160).map { _ in Mist(x: random.next(), y: random.next(), size: 0.6 + pow(random.next(), 3) * 2.4) }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { timeline in
            let t = still ? 6 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for speck in mist {
                    bead(&context, center: CGPoint(x: speck.x * size.width, y: speck.y * size.height),
                         radius: speck.size, stretch: 1.05, wobble: 0, alpha: 0.75, detailed: false)
                }
                for (index, drop) in drops.enumerated() {
                    // Each drop has its own clock; every cycle it shows up in a slightly different place.
                    let local = (t + drop.born).truncatingRemainder(dividingBy: Self.cycle)
                    let round = Double(Int((t + drop.born) / Self.cycle) % 5)
                    guard local < drop.life else { continue }
                    let alpha = min(1, local / 1.5) * min(1, (drop.life - local) / 1.2)
                    let x0 = (drop.x + round * 0.173 + Double(index) * 0.011).truncatingRemainder(dividingBy: 1) * size.width
                    let y0 = (drop.y + round * 0.291).truncatingRemainder(dividingBy: 1) * size.height
                    var center = CGPoint(x: x0, y: y0)
                    var stretch = 1.1
                    var radius = drop.size / 2
                    if drop.runs, local > drop.runsAt {
                        // Heavy enough: it slides down, faster and faster, a little thinner and longer.
                        let run = local - drop.runsAt
                        center.y += run * run * 30
                        center.x += sin(run * 2.2 + drop.wobble) * 2.5
                        stretch += min(0.5, run * 0.2)
                        radius *= max(0.75, 1 - run * 0.05)
                        trail(&context, from: CGPoint(x: x0, y: y0), to: center, width: radius * 0.55, alpha: alpha)
                    }
                    bead(&context, center: center, radius: radius, stretch: stretch, wobble: drop.wobble, alpha: alpha, detailed: true)
                }
            }
        }
    }

    /// A slightly uneven, bottom-heavy round shape: water on a vertical glass sags.
    private func shape(center: CGPoint, radius: Double, stretch: Double, wobble: Double) -> Path {
        let count = 18
        let points: [CGPoint] = (0..<count).map { i in
            let angle = Double(i) / Double(count) * 2 * .pi
            let uneven = 1 + 0.045 * sin(angle * 3 + wobble) + 0.03 * sin(angle * 5 + wobble * 1.7)
            let sag = sin(angle) > 0 ? 1 + 0.12 * sin(angle) : 1.0   // lower half (y grows down) bulges
            return CGPoint(x: center.x + cos(angle) * radius * uneven,
                           y: center.y + sin(angle) * radius * stretch * uneven * sag)
        }
        var path = Path()
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: mid(points[count - 1], points[0]))
        for i in 0..<count { path.addQuadCurve(to: mid(points[i], points[(i + 1) % count]), control: points[i]) }
        path.closeSubpath()
        return path
    }

    private func bead(_ context: inout GraphicsContext, center: CGPoint, radius: Double, stretch: Double, wobble: Double,
                      alpha: Double, detailed: Bool) {
        let outline = shape(center: center, radius: radius, stretch: stretch, wobble: wobble)
        let box = outline.boundingRect
        // 1. a soft contact shadow just under it
        if detailed {
            context.fill(shape(center: CGPoint(x: center.x + radius * 0.06, y: center.y + radius * 0.22), radius: radius * 0.98,
                               stretch: stretch, wobble: wobble),
                         with: .color(.black.opacity(0.16 * alpha)))
        }
        // 2. the body works like a small upside-down lens: dark at the top, bright at the bottom
        context.fill(outline, with: .linearGradient(
            Gradient(stops: [.init(color: .black.opacity(0.34 * alpha), location: 0),
                             .init(color: .black.opacity(0.08 * alpha), location: 0.45),
                             .init(color: .white.opacity(0.10 * alpha), location: 0.7),
                             .init(color: .white.opacity(0.32 * alpha), location: 1)]),
            startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY)))
        guard detailed else {
            context.fill(Path(ellipseIn: CGRect(x: box.minX + box.width * 0.25, y: box.minY + box.height * 0.2,
                                                width: box.width * 0.35, height: box.height * 0.3)),
                         with: .color(.white.opacity(0.55 * alpha)))
            return
        }
        // 3. a thin dark edge, only inside the drop
        var inside = context
        inside.clip(to: outline)
        inside.stroke(outline, with: .color(.black.opacity(0.42 * alpha)), lineWidth: max(1, radius * 0.16))
        // 4. light gathered along the lower rim (a bright crescent)
        var rim = Path()
        rim.addArc(center: CGPoint(x: center.x, y: center.y - radius * 0.05), radius: radius * 0.8,
                   startAngle: .degrees(25), endAngle: .degrees(155), clockwise: false)
        inside.stroke(rim, with: .color(.white.opacity(0.55 * alpha)),
                      style: StrokeStyle(lineWidth: max(0.8, radius * 0.16), lineCap: .round))
        // 5. a sharp highlight at the top left, and a tiny second one
        var highlight = context
        highlight.translateBy(x: center.x - radius * 0.34, y: center.y - radius * stretch * 0.42)
        highlight.rotate(by: .degrees(-35))
        highlight.fill(Path(ellipseIn: CGRect(x: -radius * 0.2, y: -radius * 0.11, width: radius * 0.4, height: radius * 0.22)),
                       with: .color(.white.opacity(0.95 * alpha)))
        context.fill(Path(ellipseIn: CGRect(x: center.x + radius * 0.22, y: center.y - radius * 0.55,
                                            width: radius * 0.1, height: radius * 0.1)),
                     with: .color(.white.opacity(0.7 * alpha)))
        // 6. a hair-thin light outline where the water meets the glass
        context.stroke(outline, with: .color(.white.opacity(0.18 * alpha)), lineWidth: 0.5)
    }

    /// The wet path a running drop leaves: a faint streak with a few tiny beads left behind.
    private func trail(_ context: inout GraphicsContext, from start: CGPoint, to end: CGPoint, width: Double, alpha: Double) {
        guard end.y - start.y > 4 else { return }
        var streak = Path()
        streak.move(to: start)
        streak.addQuadCurve(to: end, control: CGPoint(x: (start.x + end.x) / 2 + 2, y: (start.y + end.y) / 2))
        context.stroke(streak, with: .color(.white.opacity(0.09 * alpha)), style: StrokeStyle(lineWidth: width, lineCap: .round))
        context.stroke(streak, with: .color(.black.opacity(0.07 * alpha)), style: StrokeStyle(lineWidth: max(0.5, width * 0.25), lineCap: .round))
        let steps = Int((end.y - start.y) / 14)
        for step in 0..<max(0, steps) {
            let f = (Double(step) + 0.5) / Double(max(1, steps))
            let point = CGPoint(x: start.x + (end.x - start.x) * f + sin(f * 9) * 1.2, y: start.y + (end.y - start.y) * f)
            bead(&context, center: point, radius: max(0.8, width * (0.35 + 0.25 * sin(f * 13))), stretch: 1.05, wobble: f * 6,
                 alpha: alpha * 0.9, detailed: false)
        }
    }
}
