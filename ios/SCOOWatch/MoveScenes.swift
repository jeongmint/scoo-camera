import SwiftUI

/// 달리기·걷기: Mori steps along with you while the ground slides back. Running, it bounces high and leans in,
/// squashing a little as it lands; walking, it sways from side to side. Faster when you are, standing still to
/// catch its breath when you stop. On a treadmill the ground is a moving belt; outdoors trees and clouds drift by.
struct StrideScene: View {
    @EnvironmentObject private var session: ExerciseSession
    let t: Double
    let now: Date
    let height: CGFloat

    var body: some View {
        let speed = session.speed(now: now)
        let stopped = MovePace.isStopped(speed)
        let walking = session.activity == .walk
        let tempo = stopped ? 0 : MovePace.strideTempo(speed: speed, walking: walking)
        let pose = StridePose(t: t, tempo: tempo, walking: walking, stopped: stopped, height: height)
        ZStack(alignment: .bottom) {
            Ground(t: t, pace: tempo * (walking ? 18 : 40), indoor: session.indoor, tint: session.activity.tint)
            MoriPicture()
                .frame(height: height * 0.72)
                .scaleEffect(x: 1, y: pose.squash, anchor: .bottom)
                .rotationEffect(.degrees(pose.degrees), anchor: .bottom)
                .offset(y: pose.lift - 7)
                .animation(.easeInOut(duration: 0.8), value: stopped)
            CheerLine(text: stopped ? MoveCheer.stopLine(session.activity) : MoveCheer.line(session.activity, meters: session.meters, seconds: now.timeIntervalSince(session.startDate ?? now)),
                      tint: session.activity.tint)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// How Mori stands while stepping: how high it is off the ground, how it leans, and its squash on landing.
struct StridePose {
    var lift: CGFloat
    var degrees: Double
    var squash: CGFloat

    init(t: Double, tempo: Double, walking: Bool, stopped: Bool, height: CGFloat) {
        if stopped {
            // Catching its breath: a slow rise and fall.
            let breath: Double = sin(t * 2.2)
            lift = 0
            degrees = 0
            squash = CGFloat(1 + 0.025 * breath)
            return
        }
        // Steps per second, roughly as a person's (a walk ~1.8, a run ~2.8), shown a little slower to read.
        let steps: Double = (walking ? 1.6 : 2.4) * tempo
        let wave: Double = sin(t * .pi * steps)
        let hop: Double = abs(wave)
        if walking {
            lift = -CGFloat(hop) * height * 0.05
            degrees = wave * 5
            squash = 1
        } else {
            lift = -CGFloat(hop) * height * 0.14
            degrees = 7 + wave * 3
            // Squash just as it touches the ground.
            squash = CGFloat(1 - 0.07 * max(0, 1 - hop * 5))
        }
    }
}

/// The ground under Mori, sliding back at `pace` points per second: dashes on a path with trees and clouds outdoors,
/// stripes on a belt indoors.
private struct Ground: View {
    let t: Double
    let pace: Double
    let indoor: Bool
    let tint: Color

    var body: some View {
        Canvas { canvas, size in
            let floor: CGFloat = size.height - 5
            let travelled: Double = t * pace
            if indoor {
                // A treadmill belt with stripes running back.
                let belt = CGRect(x: size.width * 0.12, y: floor - 2, width: size.width * 0.76, height: 6)
                canvas.fill(Path(roundedRect: belt, cornerRadius: 3), with: .color(.gray.opacity(0.5)))
                let gap: CGFloat = 12
                let shift: CGFloat = CGFloat(travelled.truncatingRemainder(dividingBy: Double(gap)))
                var x: CGFloat = belt.minX - shift + gap
                while x < belt.maxX {
                    var stripe = Path()
                    stripe.move(to: CGPoint(x: x, y: belt.minY + 1)); stripe.addLine(to: CGPoint(x: x, y: belt.maxY - 1))
                    canvas.stroke(stripe, with: .color(.white.opacity(0.5)), lineWidth: 1)
                    x += gap
                }
                return
            }
            // Clouds drift slowly, trees pass by, the path's dashes go by fastest.
            let cloudGap: CGFloat = size.width * 0.7
            for index in 0..<3 {
                let x: CGFloat = Self.wrap(CGFloat(index) * cloudGap - CGFloat(travelled * 0.12), span: cloudGap * 3) - cloudGap * 0.5
                let y: CGFloat = size.height * (0.14 + 0.08 * CGFloat(index % 2))
                for (dx, r) in [(CGFloat(0), CGFloat(5)), (CGFloat(6), CGFloat(6.5)), (CGFloat(12), CGFloat(4.5))] {
                    canvas.fill(Path(ellipseIn: CGRect(x: x + dx - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.22)))
                }
            }
            let treeGap: CGFloat = size.width * 0.55
            for index in 0..<4 {
                let x: CGFloat = Self.wrap(CGFloat(index) * treeGap - CGFloat(travelled * 0.5), span: treeGap * 4) - treeGap * 0.5
                let trunk = CGRect(x: x - 1, y: floor - 12, width: 2, height: 12)
                canvas.fill(Path(trunk), with: .color(Color(red: 0.5, green: 0.36, blue: 0.22).opacity(0.7)))
                canvas.fill(Path(ellipseIn: CGRect(x: x - 7, y: floor - 26, width: 14, height: 16)), with: .color(Color.green.opacity(0.45)))
            }
            var line = Path()
            line.move(to: CGPoint(x: 0, y: floor)); line.addLine(to: CGPoint(x: size.width, y: floor))
            canvas.stroke(line, with: .color(tint.opacity(0.35)), lineWidth: 2)
            let dash: CGFloat = 16
            let shift: CGFloat = CGFloat(travelled.truncatingRemainder(dividingBy: Double(dash * 2)))
            var x: CGFloat = -shift
            while x < size.width {
                var piece = Path()
                piece.move(to: CGPoint(x: x, y: floor + 3)); piece.addLine(to: CGPoint(x: x + dash * 0.6, y: floor + 3))
                canvas.stroke(piece, with: .color(.white.opacity(0.45)), lineWidth: 1.5)
                x += dash * 2
            }
        }
    }

    /// Keeps a position moving left inside 0..<span, coming back in on the right.
    static func wrap(_ value: CGFloat, span: CGFloat) -> CGFloat {
        let rest = value.truncatingRemainder(dividingBy: span)
        return rest < 0 ? rest + span : rest
    }
}

/// 바퀴: Mori rides a little bike. The wheels turn and Mori bobs with the pedals at your speed; outdoors the road and
/// wind lines rush past, indoors the bike sits on its trainer stand.
struct WheelScene: View {
    @EnvironmentObject private var session: ExerciseSession
    let t: Double
    let now: Date
    let height: CGFloat

    var body: some View {
        let speed = session.speed(now: now)
        let stopped = MovePace.isStopped(speed)
        let tempo = stopped ? 0 : MovePace.wheelTempo(speed: speed)
        // The wheels have turned this far (a full turn a second at 20 km/h).
        let turned: Double = t * tempo
        let pedal: Double = sin(turned * 2 * .pi)
        ZStack(alignment: .bottom) {
            Bike(turned: turned, travelled: t * tempo * 90, indoor: session.indoor, tint: session.activity.tint)
            MoriPicture()
                .frame(height: height * 0.5)
                .rotationEffect(.degrees(stopped ? 0 : 6))
                .offset(y: -height * 0.32 + CGFloat(pedal) * 1.5)
                .animation(.easeInOut(duration: 0.8), value: stopped)
            CheerLine(text: stopped ? MoveCheer.stopLine(session.activity) : MoveCheer.line(session.activity, meters: session.meters, seconds: now.timeIntervalSince(session.startDate ?? now)),
                      tint: session.activity.tint)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// A small bike under Mori: two turning wheels with spokes and a frame; road dashes and wind outdoors, a stand indoors.
private struct Bike: View {
    let turned: Double
    let travelled: Double
    let indoor: Bool
    let tint: Color

    var body: some View {
        Canvas { canvas, size in
            let floor: CGFloat = size.height - 4
            let radius: CGFloat = size.height * 0.16
            let back = CGPoint(x: size.width / 2 - radius * 1.5, y: floor - radius)
            let front = CGPoint(x: size.width / 2 + radius * 1.5, y: floor - radius)
            if indoor {
                // The trainer stand under the back wheel.
                var stand = Path()
                stand.move(to: CGPoint(x: back.x - radius * 0.9, y: floor + 2))
                stand.addLine(to: back)
                stand.addLine(to: CGPoint(x: back.x + radius * 0.9, y: floor + 2))
                canvas.stroke(stand, with: .color(.gray), lineWidth: 2)
            } else {
                var road = Path()
                road.move(to: CGPoint(x: 0, y: floor)); road.addLine(to: CGPoint(x: size.width, y: floor))
                canvas.stroke(road, with: .color(.gray.opacity(0.5)), lineWidth: 2)
                let dash: CGFloat = 18
                let shift: CGFloat = CGFloat(travelled.truncatingRemainder(dividingBy: Double(dash * 2)))
                var x: CGFloat = -shift
                while x < size.width {
                    var piece = Path()
                    piece.move(to: CGPoint(x: x, y: floor + 3)); piece.addLine(to: CGPoint(x: x + dash * 0.7, y: floor + 3))
                    canvas.stroke(piece, with: .color(.white.opacity(0.5)), lineWidth: 1.5)
                    x += dash * 2
                }
                // Wind rushing past above.
                for (index, y) in [CGFloat(0.22), CGFloat(0.38), CGFloat(0.3)].enumerated() {
                    let span: CGFloat = size.width * 1.4
                    let raw: CGFloat = CGFloat(travelled * 1.3 + Double(index) * 70).truncatingRemainder(dividingBy: span)
                    let start: CGFloat = size.width - raw
                    var wind = Path()
                    wind.move(to: CGPoint(x: start, y: size.height * y))
                    wind.addLine(to: CGPoint(x: start + size.width * 0.22, y: size.height * y))
                    canvas.stroke(wind, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
            }
            // Wheels with turning spokes.
            for center in [back, front] {
                canvas.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                              with: .color(.white.opacity(0.85)), lineWidth: 2)
                for spoke in 0..<3 {
                    let angle: Double = turned * 2 * .pi + Double(spoke) * .pi / 3
                    var line = Path()
                    line.move(to: CGPoint(x: center.x - CGFloat(cos(angle)) * radius, y: center.y - CGFloat(sin(angle)) * radius))
                    line.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * radius, y: center.y + CGFloat(sin(angle)) * radius))
                    canvas.stroke(line, with: .color(.white.opacity(0.4)), lineWidth: 1)
                }
            }
            // The frame: back wheel to seat and pedals, pedals to the front fork and handlebar.
            let seat = CGPoint(x: back.x + radius * 0.6, y: back.y - radius * 1.15)
            let pedals = CGPoint(x: size.width / 2, y: back.y)
            let bar = CGPoint(x: front.x - radius * 0.25, y: front.y - radius * 1.3)
            var frame = Path()
            frame.move(to: back); frame.addLine(to: seat); frame.addLine(to: pedals); frame.addLine(to: back)
            frame.move(to: seat); frame.addLine(to: CGPoint(x: bar.x - radius * 0.1, y: seat.y))
            frame.move(to: pedals); frame.addLine(to: front); frame.addLine(to: bar)
            canvas.stroke(frame, with: .color(tint), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            // A turning pedal crank.
            let crank: Double = turned * 2 * .pi
            var pedal = Path()
            pedal.move(to: pedals)
            pedal.addLine(to: CGPoint(x: pedals.x + CGFloat(cos(crank)) * radius * 0.45, y: pedals.y + CGFloat(sin(crank)) * radius * 0.45))
            canvas.stroke(pedal, with: .color(.white.opacity(0.8)), lineWidth: 2)
        }
    }
}
