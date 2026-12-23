import SwiftUI

// The groups that are not about distance (or not only): each shows Mori doing it its own way.
// How hard Mori goes follows your heart rate (`ExerciseSession.effort`, 1 at 120 bpm).

/// The line Mori says at the top of a scene.
@MainActor
private func cheer(_ session: ExerciseSession, now: Date) -> String {
    MoveCheer.line(session.activity, meters: session.meters, seconds: now.timeIntervalSince(session.startDate ?? now))
}

// MARK: - 오르기

/// 오르기 (등산): Mori steps up a slope, leaning into the hill, while the path slides down behind it; little flags
/// planted along the way go by, and mountains drift far behind. Stands to catch its breath when you stop.
struct ClimbScene: View {
    @EnvironmentObject private var session: ExerciseSession
    let t: Double
    let now: Date
    let height: CGFloat

    var body: some View {
        let speed = session.speed(now: now)
        let stopped = MovePace.isStopped(speed)
        let tempo: Double = stopped ? 0 : MovePace.strideTempo(speed: speed, walking: true)
        let steps: Double = 1.4 * tempo
        let wave: Double = sin(t * .pi * steps)
        ZStack(alignment: .bottom) {
            Hill(travelled: t * tempo * 14, tint: session.activity.tint)
            MoriPicture()
                .frame(height: height * 0.5)
                .rotationEffect(.degrees(stopped ? 4 : 12 + wave * 3), anchor: .bottom)
                .offset(y: -height * 0.24 - CGFloat(abs(wave)) * height * 0.05)
                .animation(.easeInOut(duration: 0.8), value: stopped)
            CheerLine(text: stopped ? MoveCheer.stopLine(session.activity) : cheer(session, now: now), tint: session.activity.tint)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// A slope going up to the right, with dashes and flags sliding down it, and far mountains.
private struct Hill: View {
    let travelled: Double
    let tint: Color

    var body: some View {
        Canvas { canvas, size in
            // Far mountains, drifting slowly.
            let span: CGFloat = size.width * 1.6
            for index in 0..<3 {
                let raw: CGFloat = CGFloat(Double(index) * Double(span) / 3 - travelled * 0.15)
                let x: CGFloat = raw.truncatingRemainder(dividingBy: span) + (raw < 0 ? span : 0) - size.width * 0.3
                var peak = Path()
                peak.move(to: CGPoint(x: x - size.width * 0.3, y: size.height * 0.75))
                peak.addLine(to: CGPoint(x: x, y: size.height * (0.2 + 0.1 * CGFloat(index % 2))))
                peak.addLine(to: CGPoint(x: x + size.width * 0.3, y: size.height * 0.75))
                peak.closeSubpath()
                canvas.fill(peak, with: .color(.gray.opacity(0.22)))
            }
            // The slope: from the bottom left up to the right.
            let low = CGPoint(x: 0, y: size.height - 2)
            let high = CGPoint(x: size.width, y: size.height * 0.5)
            var ground = Path()
            ground.move(to: low); ground.addLine(to: high)
            ground.addLine(to: CGPoint(x: size.width, y: size.height)); ground.addLine(to: CGPoint(x: 0, y: size.height))
            ground.closeSubpath()
            canvas.fill(ground, with: .color(tint.opacity(0.25)))
            var edge = Path()
            edge.move(to: low); edge.addLine(to: high)
            canvas.stroke(edge, with: .color(tint.opacity(0.7)), lineWidth: 2)
            // Flags along the path, sliding down as Mori climbs.
            let gap: CGFloat = size.width * 0.6
            let shift: CGFloat = CGFloat(travelled.truncatingRemainder(dividingBy: Double(gap)))
            var x: CGFloat = size.width + gap - shift
            while x > -gap {
                if x > 0 && x < size.width {
                    let foot = CGPoint(x: x, y: low.y + (high.y - low.y) * x / size.width)
                    var pole = Path()
                    pole.move(to: foot); pole.addLine(to: CGPoint(x: foot.x, y: foot.y - 14))
                    canvas.stroke(pole, with: .color(.white.opacity(0.7)), lineWidth: 1)
                    var cloth = Path()
                    cloth.move(to: CGPoint(x: foot.x, y: foot.y - 14))
                    cloth.addLine(to: CGPoint(x: foot.x + 8, y: foot.y - 11))
                    cloth.addLine(to: CGPoint(x: foot.x, y: foot.y - 8))
                    cloth.closeSubpath()
                    canvas.fill(cloth, with: .color(Color(red: 1, green: 0.45, blue: 0.3)))
                }
                x -= gap
            }
        }
    }
}

// MARK: - 근력

/// 근력: Mori lifts a little dumbbell over its head and lowers it, straining a bit on the way up, faster when your heart
/// is up. When your heart rate comes down between sets, it puts the dumbbell down and catches its breath.
struct StrengthScene: View {
    @EnvironmentObject private var session: ExerciseSession
    let t: Double
    let now: Date
    let height: CGFloat

    var body: some View {
        let resting = session.catchingBreath(now: now)
        let period: Double = 2.8 / session.effort
        let phase: Double = (t / period).truncatingRemainder(dividingBy: 1)
        // Up, hold, down, pause.
        let lift: Double = resting ? 0 : Self.lift(phase)
        let moriHeight: CGFloat = height * 0.54
        ZStack(alignment: .bottom) {
            floor
            MoriPicture()
                .frame(height: moriHeight)
                .scaleEffect(x: 1, y: resting ? CGFloat(1 + 0.025 * sin(t * 2.2)) : CGFloat(1 - 0.05 * sin(lift * .pi)), anchor: .bottom)
                .offset(y: -6)
            Dumbbell(lift: lift, resting: resting, moriHeight: moriHeight, tint: session.activity.tint)
                .animation(.easeInOut(duration: 0.6), value: resting)
            CheerLine(text: resting ? MoveCheer.stopLine(session.activity) : cheer(session, now: now), tint: session.activity.tint)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private var floor: some View {
        Rectangle().fill(.gray.opacity(0.35)).frame(height: 2).padding(.bottom, 5)
    }

    /// 0 at the chest, 1 over the head: up in 35 % of the rep, held, down slower, then a short pause.
    static func lift(_ phase: Double) -> Double {
        switch phase {
        case ..<0.35: return (1 - cos(phase / 0.35 * .pi)) / 2
        case ..<0.5: return 1
        case ..<0.9: return (1 + cos((phase - 0.5) / 0.4 * .pi)) / 2
        default: return 0
        }
    }
}

/// The dumbbell: in Mori's hands between its chest and over its head, or on the floor beside it while resting.
private struct Dumbbell: View {
    let lift: Double
    let resting: Bool
    let moriHeight: CGFloat
    let tint: Color

    var body: some View {
        Canvas { canvas, size in
            let floor: CGFloat = size.height - 6
            let moriTop: CGFloat = floor - moriHeight
            let width: CGFloat = resting ? moriHeight * 0.45 : moriHeight * 0.8
            let center: CGPoint = resting
                ? CGPoint(x: size.width / 2 + moriHeight * 0.75, y: floor - 4)
                : CGPoint(x: size.width / 2, y: moriTop + moriHeight * 0.5 - CGFloat(lift) * (moriHeight * 0.5 + 6))
            var bar = Path()
            bar.move(to: CGPoint(x: center.x - width / 2, y: center.y)); bar.addLine(to: CGPoint(x: center.x + width / 2, y: center.y))
            canvas.stroke(bar, with: .color(.gray), lineWidth: 2)
            for side in [-1.0, 1.0] {
                let plate = CGRect(x: center.x + CGFloat(side) * width / 2 - 3, y: center.y - 6, width: 6, height: 12)
                canvas.fill(Path(roundedRect: plate, cornerRadius: 1.5), with: .color(tint))
            }
        }
    }
}

// MARK: - 유연·호흡

/// 유연·호흡 (요가·필라테스): Mori breathes slowly with you on a mat (in for 5 s, out for 5 s, with the cue on top)
/// and changes pose every 20 s: tall stretch, side bend, curled up small. A soft glow breathes behind it.
struct FlowScene: View {
    @EnvironmentObject private var session: ExerciseSession
    let t: Double
    let now: Date
    let height: CGFloat

    var body: some View {
        let breath: Double = (1 - cos(t / 10 * 2 * .pi)) / 2
        let inhaling: Bool = (t / 10).truncatingRemainder(dividingBy: 1) < 0.5
        let elapsed: TimeInterval = now.timeIntervalSince(session.startDate ?? now)
        let poseIndex: Int = Int(elapsed / 20)
        let pose = FlowPose(index: poseIndex)
        let grow: CGFloat = CGFloat(1 + 0.04 * breath)
        ZStack(alignment: .bottom) {
            Ellipse()
                .fill(session.activity.tint.opacity(0.12 + 0.12 * breath))
                .frame(width: height * (0.9 + 0.15 * CGFloat(breath)), height: height * (0.75 + 0.12 * CGFloat(breath)))
                .blur(radius: 6)
                .offset(y: -height * 0.12)
            Capsule().fill(session.activity.tint.opacity(0.45)).frame(width: height * 1.4, height: 4).padding(.bottom, 4)
            MoriPicture()
                .frame(height: height * 0.56)
                .scaleEffect(x: pose.scaleX * grow, y: pose.scaleY * grow, anchor: .bottom)
                .rotationEffect(.degrees(pose.degrees), anchor: .bottom)
                .offset(y: -7)
                .animation(.easeInOut(duration: 2.5), value: poseIndex)
            CheerLine(text: inhaling ? "들이쉬고…" : "내쉬고…", tint: session.activity.tint)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// A slow pose: tall stretch, a side bend (left, then right the next time), curled up small.
struct FlowPose {
    var scaleX: CGFloat
    var scaleY: CGFloat
    var degrees: Double

    init(index: Int) {
        switch index % 3 {
        case 0: scaleX = 0.9; scaleY = 1.12; degrees = 0
        case 1: scaleX = 1; scaleY = 1; degrees = (index / 3) % 2 == 0 ? -14 : 14
        default: scaleX = 1.08; scaleY = 0.86; degrees = 0
        }
    }
}

// MARK: - 춤

/// 춤: Mori sways and hops on the beat (faster when your heart is up) and spins around every 8 beats, under sweeping
/// colored lights with music notes floating up.
struct DanceScene: View {
    @EnvironmentObject private var session: ExerciseSession
    let t: Double
    let now: Date
    let height: CGFloat

    var body: some View {
        let beatsPerSecond: Double = 1.6 * session.effort
        let beats: Double = t * beatsPerSecond
        let wave: Double = sin(beats * .pi)
        // A spin during the first beat of every 8.
        let inBar: Double = beats.truncatingRemainder(dividingBy: 8)
        let spin: CGFloat = inBar < 1 ? CGFloat(cos(inBar * 2 * .pi)) : 1
        ZStack(alignment: .bottom) {
            Lights(t: t)
            Rectangle().fill(session.activity.tint.opacity(0.4)).frame(height: 2).padding(.bottom, 5)
            MoriPicture()
                .frame(height: height * 0.56)
                .scaleEffect(x: spin, y: 1)
                .rotationEffect(.degrees(wave * 12), anchor: .bottom)
                .offset(y: -6 - CGFloat(abs(wave)) * height * 0.08)
            CheerLine(text: cheer(session, now: now), tint: session.activity.tint)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// Colored spotlights sweeping and music notes floating up.
private struct Lights: View {
    let t: Double

    var body: some View {
        Canvas { canvas, size in
            let colors: [Color] = [.pink, .purple, .cyan]
            for (index, color) in colors.enumerated() {
                let x: CGFloat = size.width * CGFloat(0.5 + 0.42 * sin(t * 0.9 + Double(index) * 2.1))
                let r: CGFloat = size.height * 0.35
                canvas.fill(Path(ellipseIn: CGRect(x: x - r, y: size.height * 0.3 - r, width: r * 2, height: r * 2)),
                            with: .color(color.opacity(0.18)))
            }
            for index in 0..<3 {
                let phase: Double = (t / 2.6 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                let fade: Double = phase < 0.2 ? phase / 0.2 : (1 - phase) / 0.8
                let x: CGFloat = size.width * (index % 2 == 0 ? 0.15 : 0.85) + CGFloat(sin(t * 3 + Double(index))) * 4
                let note = Text(Image(systemName: "music.note")).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.purple.opacity(fade))
                canvas.draw(note, at: CGPoint(x: x, y: size.height * (0.85 - 0.7 * CGFloat(phase))))
            }
        }
    }
}

// MARK: - 라켓·공

/// 라켓·공 (테니스·배드민턴): the ball (or shuttlecock) goes over the net and comes back, and Mori swings its racket
/// each time it arrives. The rally gets quicker when your heart is up.
struct RallyScene: View {
    @EnvironmentObject private var session: ExerciseSession
    let t: Double
    let now: Date
    let height: CGFloat

    var body: some View {
        let period: Double = 2.4 / session.effort
        let phase: Double = (t / period).truncatingRemainder(dividingBy: 1)
        // How close the ball is to Mori in time (0 when it arrives), for the swing.
        let near: Double = min(phase, 1 - phase) * period
        let swing: Double = exp(-near * near * 40)
        ZStack(alignment: .bottom) {
            Court(phase: phase, swing: swing, shuttle: session.activity == .badminton, height: height)
            CheerLine(text: cheer(session, now: now), tint: session.activity.tint)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// The court: Mori on the left with its racket, the net, and the ball flying between them.
private struct Court: View {
    let phase: Double
    let swing: Double
    let shuttle: Bool
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Canvas { canvas, size in
                let floor: CGFloat = size.height - 5
                var line = Path()
                line.move(to: CGPoint(x: 0, y: floor)); line.addLine(to: CGPoint(x: size.width, y: floor))
                canvas.stroke(line, with: .color(.white.opacity(0.4)), lineWidth: 1.5)
                // The net.
                let netX: CGFloat = size.width * 0.68
                canvas.stroke(Path(CGRect(x: netX - 1, y: floor - size.height * 0.28, width: 2, height: size.height * 0.28)),
                              with: .color(.white.opacity(0.6)), lineWidth: 1)
                // Out from Mori to the far side and back, in an arc over the net.
                let from: CGFloat = size.width * 0.34
                let to: CGFloat = size.width * 1.02
                let out: Bool = phase < 0.5
                let progress: CGFloat = CGFloat(out ? phase * 2 : (phase - 0.5) * 2)
                let x: CGFloat = out ? from + (to - from) * progress : to - (to - from) * progress
                let arc: CGFloat = 4 * progress * (1 - progress)
                let y: CGFloat = floor - size.height * 0.45 - arc * size.height * 0.35
                if shuttle {
                    var cone = Path()
                    let tip = CGPoint(x: x, y: y)
                    let back: CGFloat = out ? -7 : 7
                    cone.move(to: tip)
                    cone.addLine(to: CGPoint(x: x + back, y: y - 4)); cone.addLine(to: CGPoint(x: x + back, y: y + 4))
                    cone.closeSubpath()
                    canvas.fill(cone, with: .color(.white.opacity(0.9)))
                    canvas.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)), with: .color(.white))
                } else {
                    canvas.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: y - 3.5, width: 7, height: 7)),
                                with: .color(Color(red: 0.85, green: 0.95, blue: 0.2)))
                }
                // The racket in front of Mori, swinging up as the ball arrives.
                let hand = CGPoint(x: size.width * 0.3, y: floor - height * 0.3)
                let angle: Double = (-60 + 80 * swing) * .pi / 180
                let reach: CGFloat = height * 0.28
                let head = CGPoint(x: hand.x + CGFloat(cos(angle)) * reach, y: hand.y + CGFloat(sin(angle)) * reach)
                var handle = Path()
                handle.move(to: hand); handle.addLine(to: head)
                canvas.stroke(handle, with: .color(.gray), lineWidth: 2)
                canvas.stroke(Path(ellipseIn: CGRect(x: head.x - 5, y: head.y - 6, width: 10, height: 12)), with: .color(.white), lineWidth: 1.5)
            }
            MoriPicture()
                .frame(height: height * 0.55)
                .rotationEffect(.degrees(-6 + 14 * swing), anchor: .bottom)
                .offset(x: 6, y: -6)
        }
    }
}

// MARK: - 기타

/// 기타: Mori hops in place, squashing as it lands with a little burst of sparkles, faster when your heart is up.
struct BounceScene: View {
    @EnvironmentObject private var session: ExerciseSession
    let t: Double
    let now: Date
    let height: CGFloat

    var body: some View {
        let hopsPerSecond: Double = 1.2 * session.effort
        let wave: Double = sin(t * .pi * hopsPerSecond)
        let hop: Double = abs(wave)
        ZStack(alignment: .bottom) {
            Sparkles(burst: 1 - hop)
            Rectangle().fill(session.activity.tint.opacity(0.4)).frame(height: 2).padding(.bottom, 5)
            MoriPicture()
                .frame(height: height * 0.55)
                .scaleEffect(x: 1, y: CGFloat(1 - 0.08 * max(0, 1 - hop * 5)), anchor: .bottom)
                .offset(y: -6 - CGFloat(hop) * height * 0.16)
            CheerLine(text: cheer(session, now: now), tint: session.activity.tint)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// Four-pointed sparkles on both sides that flash as Mori lands (`burst` 1 on landing).
private struct Sparkles: View {
    let burst: Double

    var body: some View {
        Canvas { canvas, size in
            let glint: Double = max(0, (burst - 0.6) / 0.4)
            guard glint > 0 else { return }
            for (x, y) in [(CGFloat(0.22), CGFloat(0.7)), (CGFloat(0.78), CGFloat(0.66)), (CGFloat(0.3), CGFloat(0.45))] {
                let center = CGPoint(x: size.width * x, y: size.height * y)
                let r: CGFloat = 6 * CGFloat(glint)
                var star = Path()
                star.move(to: CGPoint(x: center.x, y: center.y - r))
                star.addQuadCurve(to: CGPoint(x: center.x + r, y: center.y), control: center)
                star.addQuadCurve(to: CGPoint(x: center.x, y: center.y + r), control: center)
                star.addQuadCurve(to: CGPoint(x: center.x - r, y: center.y), control: center)
                star.addQuadCurve(to: CGPoint(x: center.x, y: center.y - r), control: center)
                canvas.fill(star, with: .color(Color.yellow.opacity(glint)))
            }
        }
    }
}
