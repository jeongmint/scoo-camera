import SwiftUI
import WatchKit

struct SwimRootView: View {
    @EnvironmentObject private var swim: SwimSession

    var body: some View {
        switch swim.phase {
        case .idle: SwimStartView()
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
                    Label("\(PoolLength.label(lapMeters)) 같이 수영", systemImage: "figure.pool.swim")
                }
                .tint(.teal)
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
/// Mori big in its bubbles, meters and laps, then time, pace, calories and heart rate. 끝내기 shows once unlocked.
struct SwimmingView: View {
    @EnvironmentObject private var swim: SwimSession

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let seconds = context.date.timeIntervalSince(swim.startDate ?? context.date)
            let locked = WKInterfaceDevice.current().isWaterLockEnabled
            VStack(spacing: 3) {
                ZStack(alignment: .bottom) {
                    Bubbles(time: t)
                    MoriPicture()
                        .frame(height: locked ? 84 : 58)
                        .offset(y: sin(t * 1.6) * 5 - 6)
                        .rotationEffect(.degrees(sin(t * 0.9) * 6))
                    Text(SwimCheer.line(meters: swim.meters)).font(.caption2).foregroundStyle(.teal)
                        .padding(.horizontal, 6).background(.black.opacity(0.55), in: Capsule())
                }
                .frame(height: locked ? 92 : 64)
                .animation(.easeInOut(duration: 1), value: Int(t))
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

private struct Bubbles: View {
    let time: TimeInterval

    var body: some View {
        Canvas { context, size in
            for index in 0..<7 {
                let speed = 12.0 + Double(index) * 3
                let y = size.height - (time * speed + Double(index) * 23).truncatingRemainder(dividingBy: size.height)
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
