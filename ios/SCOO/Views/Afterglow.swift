import SwiftUI

/// Mori after a workout, in the way of its group (`WorkoutStyle`), for a few hours (`WorkoutAfterglow`):
/// 물 water running down · 달리기·걷기 sweat and a beating heart · 오르기 a little flag on top ·
/// 바퀴 wind going past · 근력 sparkles of strength · 유연·호흡 a calm, breathing glow ·
/// 춤 music notes floating up · 라켓·공 a ball bouncing beside · 기타 sweat drops.
struct AfterglowDrops: View {
    let glow: WorkoutAfterglow.Glow

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                switch glow.style {
                case .water: Self.drawDrops(Self.wetDrops, wet: true, period: 2.6, t: t, in: &canvas, size: size)
                case .other: Self.drawDrops(Self.sweatDrops, wet: false, period: 3.4, t: t, in: &canvas, size: size)
                case .stride:
                    Self.drawDrops(Array(Self.sweatDrops.prefix(2)), wet: false, period: 3.4, t: t, in: &canvas, size: size)
                    Self.drawHeart(t: t, slow: glow.walking, in: &canvas, size: size)
                case .climb: Self.drawFlag(t: t, in: &canvas, size: size)
                case .wheel: Self.drawWind(t: t, in: &canvas, size: size)
                case .strength: Self.drawSparkles(t: t, in: &canvas, size: size)
                case .flow: Self.drawHalo(t: t, in: &canvas, size: size)
                case .dance: Self.drawNotes(t: t, in: &canvas, size: size)
                case .rally: Self.drawBall(t: t, in: &canvas, size: size)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Drops

    private typealias Drop = (x: CGFloat, y: CGFloat, size: CGFloat, run: CGFloat)
    /// Where each drop starts (0…1 of Mori's box), its size and how far it runs down.
    private static let wetDrops: [Drop] = [(0.24, 0.16, 0.1, 0.2), (0.68, 0.1, 0.085, 0.16), (0.82, 0.36, 0.075, 0.2),
                                           (0.16, 0.46, 0.08, 0.18), (0.48, 0.04, 0.07, 0.12), (0.6, 0.52, 0.065, 0.18)]
    /// A few big sweat drops just off the head, where they show against the background.
    private static let sweatDrops: [Drop] = [(0.08, 0.14, 0.12, 0.05), (0.92, 0.1, 0.11, 0.05), (0.93, 0.32, 0.08, 0.04)]

    private static func drawDrops(_ drops: [Drop], wet: Bool, period: Double, t: Double, in canvas: inout GraphicsContext, size: CGSize) {
        for (index, drop) in drops.enumerated() {
            // Each drop slides down, fades, and starts again, out of step with the others.
            let phase: Double = ((t + Double(index) * 0.73) / period).truncatingRemainder(dividingBy: 1)
            let width: CGFloat = size.width * drop.size
            let rect = CGRect(x: size.width * drop.x - width / 2,
                              y: size.height * (drop.y + drop.run * CGFloat(phase)),
                              width: width, height: width * 1.45)
            let fade: Double = phase < 0.15 ? phase / 0.15 : (1 - phase) / 0.85
            let path = Self.drop(in: rect)
            // Wet: clear water with a cyan edge. Sweat: a white drop with a blue edge.
            let edge: Color = wet ? .cyan : Color(red: 0.3, green: 0.45, blue: 0.9)
            let fill: Color = wet ? Color(red: 0.85, green: 0.97, blue: 1) : .white
            canvas.fill(path, with: .color(fill.opacity(0.9 * fade)))
            canvas.stroke(path, with: .color(edge.opacity(0.9 * fade)), lineWidth: max(1, width * 0.12))
            // A little shine.
            let shine = CGRect(x: rect.minX + rect.width * 0.28, y: rect.maxY - rect.width * 0.75,
                               width: rect.width * 0.22, height: rect.width * 0.3)
            canvas.fill(Path(ellipseIn: shine), with: .color(.white.opacity(fade)))
        }
    }

    // MARK: Each group

    /// 콩콩: a heart by the head beating twice, then a pause (slower after a walk).
    private static func drawHeart(t: Double, slow: Bool, in canvas: inout GraphicsContext, size: CGSize) {
        let period: Double = slow ? 1.4 : 0.9
        let phase: Double = (t / period).truncatingRemainder(dividingBy: 1)
        let beat: Double = phase < 0.12 ? sin(phase / 0.12 * .pi) : (phase > 0.22 && phase < 0.34 ? 0.7 * sin((phase - 0.22) / 0.12 * .pi) : 0)
        let side: CGFloat = min(size.width, size.height) * CGFloat(0.13 + 0.03 * beat)
        let symbol = Text(Image(systemName: "heart.fill")).font(.system(size: side)).foregroundStyle(Color(red: 1, green: 0.4, blue: 0.5))
        canvas.draw(symbol, at: CGPoint(x: size.width * 0.86, y: size.height * 0.08))
    }

    /// A little flag planted on top, waving.
    private static func drawFlag(t: Double, in canvas: inout GraphicsContext, size: CGSize) {
        let unit: CGFloat = min(size.width, size.height)
        let foot = CGPoint(x: size.width * 0.72, y: size.height * 0.12)
        let top = CGPoint(x: foot.x, y: foot.y - unit * 0.24)
        var pole = Path()
        pole.move(to: foot); pole.addLine(to: top)
        canvas.stroke(pole, with: .color(Color(red: 0.45, green: 0.32, blue: 0.2)), lineWidth: max(1.5, unit * 0.014))
        let wave: CGFloat = CGFloat(sin(t * 4)) * unit * 0.02
        var cloth = Path()
        cloth.move(to: top)
        cloth.addQuadCurve(to: CGPoint(x: top.x + unit * 0.15, y: top.y + unit * 0.05 + wave),
                           control: CGPoint(x: top.x + unit * 0.07, y: top.y - wave))
        cloth.addQuadCurve(to: CGPoint(x: top.x, y: top.y + unit * 0.1),
                           control: CGPoint(x: top.x + unit * 0.07, y: top.y + unit * 0.1 + wave))
        cloth.closeSubpath()
        canvas.fill(cloth, with: .color(Color(red: 1, green: 0.45, blue: 0.3)))
    }

    /// Wind lines going past on both sides, right to left.
    private static func drawWind(t: Double, in canvas: inout GraphicsContext, size: CGSize) {
        let rows: [(y: CGFloat, length: CGFloat, offset: Double)] = [(0.22, 0.3, 0), (0.42, 0.22, 0.35), (0.62, 0.28, 0.7), (0.8, 0.2, 0.15)]
        for row in rows {
            let phase: Double = (t / 1.2 + row.offset).truncatingRemainder(dividingBy: 1)
            let fade: Double = sin(phase * .pi)
            let x: CGFloat = size.width * (1.15 - CGFloat(phase) * 1.5)
            let y: CGFloat = size.height * row.y
            var line = Path()
            line.move(to: CGPoint(x: x, y: y))
            line.addQuadCurve(to: CGPoint(x: x + size.width * row.length, y: y),
                              control: CGPoint(x: x + size.width * row.length / 2, y: y - size.height * 0.025))
            canvas.stroke(line, with: .color(.white.opacity(0.85 * fade)),
                          style: StrokeStyle(lineWidth: max(1.5, size.width * 0.012), lineCap: .round))
        }
    }

    /// Four-pointed sparkles of strength twinkling by the arms.
    private static func drawSparkles(t: Double, in canvas: inout GraphicsContext, size: CGSize) {
        let spots: [(x: CGFloat, y: CGFloat, size: CGFloat, offset: Double)] =
            [(0.06, 0.42, 0.12, 0), (0.94, 0.4, 0.12, 0.5), (0.12, 0.2, 0.07, 0.25), (0.9, 0.18, 0.07, 0.75)]
        for spot in spots {
            let phase: Double = (t / 1.6 + spot.offset).truncatingRemainder(dividingBy: 1)
            let glint: Double = max(0, sin(phase * .pi * 2))
            guard glint > 0.02 else { continue }
            let radius: CGFloat = min(size.width, size.height) * spot.size * CGFloat(0.5 + 0.5 * glint)
            let center = CGPoint(x: size.width * spot.x, y: size.height * spot.y)
            canvas.fill(Self.sparkle(center: center, radius: radius), with: .color(Color(red: 1, green: 0.85, blue: 0.3).opacity(glint)))
        }
    }

    /// A soft glow around Mori, growing and settling like slow breathing (about 6 breaths a minute).
    private static func drawHalo(t: Double, in canvas: inout GraphicsContext, size: CGSize) {
        let breath: Double = (1 - cos(t / 10 * 2 * .pi)) / 2
        let grow: CGFloat = 0.94 + 0.08 * CGFloat(breath)
        let rect = CGRect(x: size.width * (1 - grow) / 2, y: size.height * (1 - grow) / 2,
                          width: size.width * grow, height: size.height * grow)
        let glow = Color(red: 0.75, green: 0.95, blue: 0.8)
        for layer in 0..<4 {
            let inset: CGFloat = CGFloat(layer) * size.width * 0.012
            canvas.stroke(Path(ellipseIn: rect.insetBy(dx: inset, dy: inset)),
                          with: .color(glow.opacity((0.35 - Double(layer) * 0.08) * (0.6 + 0.4 * breath))),
                          lineWidth: max(1.5, size.width * 0.014))
        }
    }

    /// Music notes floating up from both sides, swaying.
    private static func drawNotes(t: Double, in canvas: inout GraphicsContext, size: CGSize) {
        let notes: [(x: CGFloat, symbol: String, offset: Double)] =
            [(0.08, "music.note", 0), (0.9, "music.note", 0.33), (0.2, "music.quarternote.3", 0.66), (0.82, "music.note", 0.85)]
        for note in notes {
            let phase: Double = (t / 2.8 + note.offset).truncatingRemainder(dividingBy: 1)
            let fade: Double = phase < 0.2 ? phase / 0.2 : (1 - phase) / 0.8
            let sway: CGFloat = CGFloat(sin(t * 3 + note.offset * 6)) * size.width * 0.03
            let point = CGPoint(x: size.width * note.x + sway, y: size.height * (0.55 - 0.55 * CGFloat(phase)))
            let side: CGFloat = min(size.width, size.height) * 0.12
            let text = Text(Image(systemName: note.symbol)).font(.system(size: side, weight: .semibold))
                .foregroundStyle(Color(red: 0.75, green: 0.5, blue: 1).opacity(fade))
            canvas.draw(text, at: point)
        }
    }

    /// A ball bouncing beside Mori.
    private static func drawBall(t: Double, in canvas: inout GraphicsContext, size: CGSize) {
        let hop: Double = abs(sin(t * 2.6))
        let side: CGFloat = min(size.width, size.height) * 0.13
        let ground: CGFloat = size.height * 0.95
        let center = CGPoint(x: size.width * 0.93, y: ground - side / 2 - size.height * 0.22 * CGFloat(hop))
        // A shadow that shrinks as the ball goes up.
        let shadowWidth: CGFloat = side * CGFloat(0.9 - 0.4 * hop)
        canvas.fill(Path(ellipseIn: CGRect(x: center.x - shadowWidth / 2, y: ground - side * 0.08, width: shadowWidth, height: side * 0.16)),
                    with: .color(.black.opacity(0.18)))
        let ball = Text(Image(systemName: "tennisball.fill")).font(.system(size: side))
            .foregroundStyle(Color(red: 0.8, green: 0.9, blue: 0.2))
        canvas.draw(ball, at: center)
    }

    // MARK: Shapes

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

    /// A four-pointed star.
    static func sparkle(center: CGPoint, radius: CGFloat) -> Path {
        var path = Path()
        let waist: CGFloat = radius * 0.22
        path.move(to: CGPoint(x: center.x, y: center.y - radius))
        path.addQuadCurve(to: CGPoint(x: center.x + radius, y: center.y), control: CGPoint(x: center.x + waist, y: center.y - waist))
        path.addQuadCurve(to: CGPoint(x: center.x, y: center.y + radius), control: CGPoint(x: center.x + waist, y: center.y + waist))
        path.addQuadCurve(to: CGPoint(x: center.x - radius, y: center.y), control: CGPoint(x: center.x - waist, y: center.y + waist))
        path.addQuadCurve(to: CGPoint(x: center.x, y: center.y - radius), control: CGPoint(x: center.x - waist, y: center.y - waist))
        path.closeSubpath()
        return path
    }
}

extension View {
    /// Mori after a workout, in its group's way (nothing when `glow` is nil).
    func afterglow(_ glow: WorkoutAfterglow.Glow?) -> some View {
        overlay { if let glow { AfterglowDrops(glow: glow) } }
    }
}
