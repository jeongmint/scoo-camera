import SwiftUI
import WatchKit

struct SwimRootView: View {
    @EnvironmentObject private var swim: SwimSession

    var body: some View {
        switch swim.phase {
        case .idle, .starting: SwimStartView()
        case .swimming, .saving: SwimmingView()
        case .done: SwimSummaryView()
        }
    }
}

/// Mori's picture from the iPhone, or the default Mori before the first sync.
struct MoriPicture: View {
    @EnvironmentObject private var phone: PhoneLink

    var body: some View {
        Group {
            if let image = phone.image { Image(uiImage: image).resizable() } else { Image("Companion-mori").resizable() }
        }
        .scaledToFit()
    }
}

struct SwimStartView: View {
    @EnvironmentObject private var swim: SwimSession
    @EnvironmentObject private var phone: PhoneLink
    /// The pool's lane length in meters, remembered for next time.
    @AppStorage("lapMeters") private var lapMeters = PoolLength.standard
    @State private var custom = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                MoriPicture().frame(height: 70)
                Text("\(Particle.with(phone.name)) 수영할까?").font(.headline).multilineTextAlignment(.center)
                Picker("레인 길이", selection: presetSelection) {
                    ForEach(PoolLength.presets, id: \.self) { Text(PoolLength.label($0)).tag($0) }
                    Text("직접 고르기").tag(PoolLength.customTag)
                }
                .frame(height: 50)
                if custom || !PoolLength.isPreset(lapMeters) {
                    Picker("길이", selection: customMeters) {
                        ForEach(Array(PoolLength.customRange), id: \.self) { Text("\($0)m").tag($0) }
                    }
                    .frame(height: 50)
                }
                Button {
                    Task { await swim.start(lapLength: lapMeters) }
                } label: {
                    if swim.phase == .starting {
                        Label("준비 중…", systemImage: "hourglass")
                    } else {
                        Label("\(PoolLength.label(lapMeters)) 같이 수영", systemImage: "figure.pool.swim")
                    }
                }
                .tint(.teal)
                .disabled(swim.phase == .starting)
                if let problem = swim.problem {
                    Text(problem).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
        }
    }

    private var presetSelection: Binding<Double> {
        Binding(get: { custom || !PoolLength.isPreset(lapMeters) ? PoolLength.customTag : lapMeters },
                set: { value in
                    if value == PoolLength.customTag {
                        custom = true
                        if PoolLength.isPreset(lapMeters) { lapMeters = Double(Int(lapMeters.rounded())) }
                    } else {
                        custom = false
                        lapMeters = value
                    }
                })
    }

    private var customMeters: Binding<Int> {
        Binding(get: { min(PoolLength.customRange.upperBound, max(PoolLength.customRange.lowerBound, Int(lapMeters.rounded())) ) },
                set: { lapMeters = Double($0) })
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

/// Glance-only in the water: water lock stops touches and the crown scrolling, so everything fits one screen.
/// Mori swimming with you: half in the water, crossing the lane and turning at the wall on each of your laps, kicking at
/// your pace, floating on its back when you rest. Then meters and laps, time, pace, calories and heart rate.
/// 끝내기 shows once unlocked.
struct SwimmingView: View {
    @EnvironmentObject private var swim: SwimSession
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        // Smooth while the screen is up; once a second with the wrist down (always on).
        TimelineView(.animation(minimumInterval: dimmed ? 1 : 0.1, paused: false)) { context in
            let now = context.date
            let t = now.timeIntervalSinceReferenceDate
            let seconds = now.timeIntervalSince(swim.startDate ?? now)
            let locked = WKInterfaceDevice.current().isWaterLockEnabled
            let typical = SwimCheer.typicalLap(lastLapSeconds: swim.lastLapSeconds, lapLength: swim.lapLength)
            let idle = now.timeIntervalSince(swim.lastLapDate ?? swim.startDate ?? now)
            let resting = SwimCheer.isResting(idle: idle, typicalLap: typical)
            let tempo = SwimCheer.tempo(lapSeconds: swim.lastLapSeconds, lapLength: swim.lapLength)
            let height: CGFloat = locked ? 92 : 64
            let pose = MoriPose(t: t, laps: swim.laps, idle: idle, typicalLap: typical, resting: resting, tempo: tempo, height: height)
            VStack(spacing: 3) {
                ZStack(alignment: .bottom) {
                    Bubbles(time: t, speed: resting ? 0.4 : tempo, count: resting ? 3 : (tempo > 1.2 ? 10 : 7))
                    MoriPicture()
                        .frame(height: height - 8)
                        .scaleEffect(x: pose.scaleX, y: pose.scaleY)
                        .rotationEffect(.degrees(pose.degrees))
                        .offset(x: pose.x, y: pose.y)
                        .animation(.spring(duration: 0.6), value: swim.laps)
                        .animation(.easeInOut(duration: 1.2), value: resting)
                    // The water over Mori's lower part (below the face), with a moving surface.
                    Water(phase: t * 2, level: 0.7).fill(.teal.opacity(0.35))
                    Water(phase: t * 2, level: 0.7, surfaceOnly: true).stroke(.white.opacity(0.7), lineWidth: 1.5)
                    Text(resting ? SwimCheer.restLine(meters: swim.meters) : SwimCheer.line(meters: swim.meters))
                        .font(.caption2).foregroundStyle(.teal)
                        .padding(.horizontal, 6).background(.black.opacity(0.55), in: Capsule())
                }
                .frame(height: height)
                .clipped()
                .animation(dimmed ? Animation.easeInOut(duration: 1) : nil, value: Int(t))
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(swim.meters.formatted())m").font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text("\(swim.laps)랩").font(.footnote).foregroundStyle(.secondary)
                }
                Grid(horizontalSpacing: 10, verticalSpacing: 2) {
                    GridRow {
                        Metric(symbol: "stopwatch", value: SwimCheer.clock(seconds), tint: .yellow)
                        Metric(symbol: "figure.pool.swim", value: SwimCheer.pace(meters: swim.meters, seconds: seconds), unit: "/100m", tint: .teal)
                    }
                    GridRow {
                        Metric(symbol: "flame.fill", value: "\(swim.calories)", unit: "kcal", tint: .orange)
                        Metric(symbol: "heart.fill", value: swim.heartRate.map(String.init) ?? "--", unit: "bpm", tint: .red)
                    }
                }
                if locked {
                    Text("Crown을 돌려 잠금 풀기").font(.system(size: 10)).foregroundStyle(.secondary)
                } else {
                    Button(role: .destructive) { swim.end() } label: {
                        Text(swim.phase == .saving ? "저장 중…" : "끝내기")
                    }
                    .disabled(swim.phase == .saving)
                }
            }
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

/// One small number with its symbol, for the swim screen.
private struct Metric: View {
    let symbol: String
    let value: String
    var unit = ""
    let tint: Color

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 10)).foregroundStyle(tint)
            Text(value).font(.system(size: 14, weight: .medium, design: .rounded)).monospacedDigit()
            if !unit.isEmpty { Text(unit).font(.system(size: 9)).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1).minimumScaleFactor(0.7)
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

struct SwimSummaryView: View {
    @EnvironmentObject private var swim: SwimSession
    @EnvironmentObject private var phone: PhoneLink

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                MoriPicture().frame(height: 60)
                if let summary = swim.summary {
                    Text(SwimCheer.summary(meters: summary.meters, minutes: Int(summary.duration / 60)))
                        .font(.headline).multilineTextAlignment(.center)
                    Grid(horizontalSpacing: 10, verticalSpacing: 4) {
                        GridRow {
                            Metric(symbol: "stopwatch", value: SwimCheer.clock(summary.duration), tint: .yellow)
                            Metric(symbol: "arrow.left.arrow.right", value: "\(summary.laps)", unit: "랩", tint: .teal)
                        }
                        GridRow {
                            Metric(symbol: "figure.pool.swim", value: SwimCheer.pace(meters: summary.meters, seconds: summary.duration), unit: "/100m", tint: .teal)
                            Metric(symbol: "flame.fill", value: "\(summary.calories)", unit: "kcal", tint: .orange)
                        }
                        GridRow {
                            Metric(symbol: "heart.fill", value: summary.heartRate.map(String.init) ?? "--", unit: "평균 bpm", tint: .red)
                            Color.clear.frame(height: 1)
                        }
                    }
                }
                Text("iPhone에서 스쿠카메라를 열면 \(Particle.subject(phone.name)) 자라 있어요").font(.footnote).multilineTextAlignment(.center)
                if let problem = swim.problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                Button("완료") { swim.reset() }
            }
        }
    }
}
