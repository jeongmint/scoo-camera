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
        return (0..<110).map { _ in
            let depth = random.next()
            return Flake(x: random.next(), phase: random.next(), speed: 0.04 + depth * 0.09,
                         size: 2.4 + depth * 5, sway: 6 + random.next() * 14)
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
                    context.fill(Path(ellipseIn: rect.insetBy(dx: -flake.size * 0.6, dy: -flake.size * 0.6)),
                                 with: .color(.white.opacity(0.22)))
                    context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.95)))
                }
            }
        }
    }
}

/// Rain beading on the lens: round drops appear one by one, sit, and now and then one grows heavy and runs down.
private struct RainBeads: View {
    let still: Bool
    private struct Drop { let x, y, size, born, life, runsAt: Double; let runs: Bool }
    /// How long one drop's cycle lasts before it comes back somewhere else.
    private static let cycle = 14.0
    private let drops: [Drop] = {
        var random = Seeded(7)
        return (0..<56).map { _ in
            let size = 5 + pow(random.next(), 2) * 18
            return Drop(x: random.next(), y: random.next(), size: size, born: random.next() * cycle,
                        life: 8 + random.next() * 5, runsAt: 3 + random.next() * 4, runs: size > 12 && random.next() < 0.5)
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { timeline in
            let t = still ? 6 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                for (index, drop) in drops.enumerated() {
                    // Each drop has its own clock; every cycle it shows up in a slightly different place.
                    let local = (t + drop.born).truncatingRemainder(dividingBy: Self.cycle)
                    let round = Double(Int((t + drop.born) / Self.cycle) % 5)
                    guard local < drop.life else { continue }
                    let appear = min(1, local / 1.2), fade = min(1, (drop.life - local) / 1.0)
                    let alpha = appear * fade
                    var x = (drop.x + round * 0.173 + Double(index) * 0.011).truncatingRemainder(dividingBy: 1) * size.width
                    var y = (drop.y + round * 0.291).truncatingRemainder(dividingBy: 1) * size.height
                    var height = drop.size * 1.12
                    if drop.runs, local > drop.runsAt {
                        // It ran: slides down faster and faster, stretching a little.
                        let run = local - drop.runsAt
                        y += run * run * 26
                        x += sin(run * 2 + drop.x * 9) * 2
                        height *= 1 + min(0.6, run * 0.25)
                    }
                    draw(&context, center: CGPoint(x: x, y: y), width: drop.size, height: height, alpha: alpha)
                }
            }
        }
    }

    /// A water bead: clear body with a darker rim at the bottom, light caught at the top left.
    private func draw(_ context: inout GraphicsContext, center: CGPoint, width: Double, height: Double, alpha: Double) {
        let rect = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        let bead = Path(ellipseIn: rect)
        // A soft shadow under the bead, then the bead: lighter inside, a darker rim like a lens edge.
        context.fill(Path(ellipseIn: rect.offsetBy(dx: 0, dy: height * 0.12)), with: .color(.black.opacity(0.18 * alpha)))
        context.fill(bead, with: .radialGradient(
            Gradient(colors: [.white.opacity(0.16 * alpha), .white.opacity(0.34 * alpha), .black.opacity(0.38 * alpha)]),
            center: CGPoint(x: rect.midX, y: rect.midY - height * 0.1), startRadius: 0, endRadius: max(width, height) * 0.6))
        context.stroke(bead, with: .color(.white.opacity(0.45 * alpha)), lineWidth: 0.8)
        // light caught at the top left, and a faint bounce at the bottom right
        let glint = CGRect(x: rect.minX + width * 0.2, y: rect.minY + height * 0.15, width: width * 0.3, height: height * 0.22)
        context.fill(Path(ellipseIn: glint), with: .color(.white.opacity(0.9 * alpha)))
        let bounce = CGRect(x: rect.minX + width * 0.55, y: rect.minY + height * 0.68, width: width * 0.25, height: height * 0.12)
        context.fill(Path(ellipseIn: bounce), with: .color(.white.opacity(0.35 * alpha)))
    }
}
