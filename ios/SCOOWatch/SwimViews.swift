import SwiftUI

/// Mori swimming with you: half in the water, crossing the lane and turning at the wall on each of your laps, kicking at
/// your pace, floating on its back when you rest.
struct SwimScene: View {
    @EnvironmentObject private var session: ExerciseSession
    let t: Double
    let now: Date
    let height: CGFloat

    var body: some View {
        let typical = SwimCheer.typicalLap(lastLapSeconds: session.lastLapSeconds, lapLength: session.lapLength)
        let idle = now.timeIntervalSince(session.lastLapDate ?? session.startDate ?? now)
        let resting = SwimCheer.isResting(idle: idle, typicalLap: typical)
        let tempo = SwimCheer.tempo(lapSeconds: session.lastLapSeconds, lapLength: session.lapLength)
        let pose = MoriPose(t: t, laps: session.laps, idle: idle, typicalLap: typical, resting: resting, tempo: tempo, height: height)
        ZStack(alignment: .bottom) {
            Bubbles(time: t, speed: resting ? 0.4 : tempo, count: resting ? 3 : (tempo > 1.2 ? 10 : 7))
            MoriPicture()
                .frame(height: height - 8)
                .scaleEffect(x: pose.scaleX, y: pose.scaleY)
                .rotationEffect(.degrees(pose.degrees))
                .offset(x: pose.x, y: pose.y)
                .animation(.spring(duration: 0.6), value: session.laps)
                .animation(.easeInOut(duration: 1.2), value: resting)
            // The water over Mori's lower part (below the face), with a moving surface.
            Water(phase: t * 2, level: 0.7).fill(.teal.opacity(0.35))
            Water(phase: t * 2, level: 0.7, surfaceOnly: true).stroke(.white.opacity(0.7), lineWidth: 1.5)
            CheerLine(text: resting ? SwimCheer.restLine(meters: session.meters) : SwimCheer.line(meters: session.meters), tint: .teal)
        }
    }
}

/// Where Mori is in the swim box: crossing the lane each lap and turning at the wall, leaning into the stroke and
/// kicking at your pace; on its back, a little smaller and higher in the water, while resting.
private struct MoriPose {
    var scaleX: CGFloat
    var scaleY: CGFloat
    var degrees: Double
    var x: CGFloat
    var y: CGFloat

    init(t: Double, laps: Int, idle: Double, typicalLap: Double, resting: Bool, tempo: Double, height: CGFloat) {
        let facing: Double = laps % 2 == 0 ? 1 : -1
        let kick: Double = sin(t * 3 * tempo)
        if resting {
            scaleX = CGFloat(facing * 0.85)
            scaleY = 0.85
            degrees = -80 * facing
            x = 0
            y = CGFloat(sin(t * 0.8) * 2) - height * 0.12
        } else {
            let across: Double = min(1, idle / typicalLap)
            scaleX = CGFloat(facing)
            scaleY = 1
            degrees = 8 * facing + kick * 5
            x = CGFloat((across - 0.5) * 44 * facing)
            y = CGFloat(kick * 3 - 4)
        }
    }
}

/// Water from `level` (0 top … 1 bottom) down, its surface a gentle wave; or just the surface line.
private struct Water: Shape {
    var phase: Double
    var level: CGFloat
    var surfaceOnly = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let top = rect.minY + rect.height * level
        let points = stride(from: rect.minX, through: rect.maxX + 4, by: 4).map { x in
            CGPoint(x: x, y: top + CGFloat(sin(Double(x) / 14 + phase) * 2.5))
        }
        guard let first = points.first else { return path }
        path.move(to: first)
        points.dropFirst().forEach { path.addLine(to: $0) }
        if !surfaceOnly {
            path.addLine(to: CGPoint(x: rect.maxX + 4, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

/// Bubbles rising; more and faster when you swim fast, a few lazy ones while resting.
private struct Bubbles: View {
    let time: TimeInterval
    var speed: Double = 1
    var count = 7

    var body: some View {
        Canvas { context, size in
            for index in 0..<count {
                let rise = (12.0 + Double(index) * 3) * speed
                let y = size.height - CGFloat((time * rise + Double(index) * 23).truncatingRemainder(dividingBy: Double(size.height)))
                let x = size.width * (0.15 + 0.7 * Double((index * 37) % 10) / 10) + sin(time + Double(index)) * 4
                let r = 2.0 + Double(index % 3)
                context.stroke(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)), with: .color(.teal.opacity(0.7)))
            }
        }
    }
}

/// Lane lengths: the common ones first, any whole meter from 10 to 100 for the rest.
enum PoolLength {
    static let standard = 25.0
    /// 33⅓ m pools exist (three lengths make 100 m).
    static let presets: [Double] = [15, 20, 25, 100.0 / 3, 50]
    static let customRange = 10...100
    static let customTag = -1.0

    static func isPreset(_ meters: Double) -> Bool { presets.contains { abs($0 - meters) < 0.01 } }

    static func label(_ meters: Double) -> String {
        if abs(meters - 100.0 / 3) < 0.01 { return "33⅓m" }
        return "\(Int(meters.rounded()))m"
    }
}
