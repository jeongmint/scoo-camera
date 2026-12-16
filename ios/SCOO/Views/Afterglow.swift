import SwiftUI

/// Drops on Mori after a workout: water running down after a swim, a few sweat drops by the head after anything else.
struct AfterglowDrops: View {
    let kind: WorkoutAfterglow.Kind

    /// Where each drop starts (0…1 of Mori's box) and how far it runs down.
    private var drops: [(x: CGFloat, y: CGFloat, size: CGFloat, run: CGFloat)] {
        switch kind {
        case .wet:
            // Water running down the body.
            return [(0.24, 0.16, 0.1, 0.2), (0.68, 0.1, 0.085, 0.16), (0.82, 0.36, 0.075, 0.2),
                    (0.16, 0.46, 0.08, 0.18), (0.48, 0.04, 0.07, 0.12), (0.6, 0.52, 0.065, 0.18)]
        case .sweaty:
            // A few big sweat drops just off the head, where they show against the background.
            return [(0.08, 0.14, 0.12, 0.05), (0.92, 0.1, 0.11, 0.05), (0.93, 0.32, 0.08, 0.04)]
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                for (index, drop) in drops.enumerated() {
                    // Each drop slides down, fades, and starts again, out of step with the others.
                    let period: Double = kind == .wet ? 2.6 : 3.4
                    let phase: Double = ((t + Double(index) * 0.73) / period).truncatingRemainder(dividingBy: 1)
                    let width: CGFloat = size.width * drop.size
                    let rect = CGRect(x: size.width * drop.x - width / 2,
                                      y: size.height * (drop.y + drop.run * CGFloat(phase)),
                                      width: width, height: width * 1.45)
                    let fade: Double = phase < 0.15 ? phase / 0.15 : (1 - phase) / 0.85
                    let path = Self.drop(in: rect)
                    // Wet: clear water with a cyan edge. Sweaty: a white drop with a blue edge, a little bigger.
                    let edge: Color = kind == .wet ? .cyan : Color(red: 0.3, green: 0.45, blue: 0.9)
                    let fill: Color = kind == .wet ? Color(red: 0.85, green: 0.97, blue: 1) : .white
                    canvas.fill(path, with: .color(fill.opacity(0.9 * fade)))
                    canvas.stroke(path, with: .color(edge.opacity(0.9 * fade)), lineWidth: max(1, width * 0.12))
                    // A little shine.
                    let shine = CGRect(x: rect.minX + rect.width * 0.28, y: rect.maxY - rect.width * 0.75,
                                       width: rect.width * 0.22, height: rect.width * 0.3)
                    canvas.fill(Path(ellipseIn: shine), with: .color(.white.opacity(fade)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A teardrop: pointed at the top, round at the bottom.
    static func drop(in rect: CGRect) -> Path {
        var path = Path()
        let radius = rect.width / 2
        let center = CGPoint(x: rect.midX, y: rect.maxY - radius)
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: center.y), control: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.45))
        path.addArc(center: center, radius: radius, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.45))
        path.closeSubpath()
        return path
    }
}

extension View {
    /// Mori wet or sweaty after a workout (nothing when `kind` is nil).
    func afterglow(_ kind: WorkoutAfterglow.Kind?) -> some View {
        overlay { if let kind { AfterglowDrops(kind: kind) } }
    }
}
