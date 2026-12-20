import SwiftUI
import WatchKit

struct ExerciseRootView: View {
    @EnvironmentObject private var session: ExerciseSession

    var body: some View {
        switch session.phase {
        case .idle, .starting: ExerciseStartView()
        case .active, .saving: ExerciseActiveView()
        case .done: ExerciseSummaryView()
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

/// Pick what to do with Mori (remembered), then the pool's lane length or indoors/outdoors.
struct ExerciseStartView: View {
    @EnvironmentObject private var session: ExerciseSession
    @EnvironmentObject private var phone: PhoneLink
    @AppStorage("watchActivity") private var activityRaw = WatchActivity.swim.rawValue
    @AppStorage("watchIndoor") private var indoor = false
    /// The pool's lane length in meters, remembered for next time.
    @AppStorage("lapMeters") private var lapMeters = PoolLength.standard
    @State private var custom = false
    @State private var showsActivity = false
    @ObservedObject private var sensor = ActivitySensor.shared

    private var activity: WatchActivity { WatchActivity(rawValue: activityRaw) ?? .swim }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                MoriPicture().frame(height: 60)
                Text("\(Particle.with(phone.name)) 뭐 할까?").font(.headline).multilineTextAlignment(.center)
                Picker("운동", selection: $activityRaw) {
                    ForEach(WatchActivity.allCases) { item in
                        Label(item.title, systemImage: item.symbol).tag(item.rawValue)
                    }
                }
                .frame(height: 50)
                if activity == .swim {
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
                } else if activity.canBeIndoor {
                    Toggle(indoorTitle, isOn: $indoor)
                }
                Button {
                    Task { await session.start(activity, lapLength: lapMeters, indoor: indoor) }
                } label: {
                    if session.phase == .starting {
                        Label("준비 중…", systemImage: "hourglass")
                    } else {
                        Label(startTitle, systemImage: activity.symbol)
                    }
                }
                .tint(activity.tint)
                .disabled(session.phase == .starting)
                if let problem = session.problem {
                    Text(problem).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Button { showsActivity = true } label: {
                    Label(sensor.isSharing ? "\(sensor.confirmed?.short ?? "상태") 공유 중" : "지금 상태 공유", systemImage: "figure.wave")
                }
            }
        }
        .sheet(isPresented: $showsActivity) { ActivityShareView() }
    }

    private var indoorTitle: String { activity == .cycle ? "실내 자전거" : "러닝머신 (실내)" }

    private var startTitle: String {
        switch activity {
        case .swim: "\(PoolLength.label(lapMeters)) 같이 수영"
        case .other: "같이 운동"
        default: "같이 \(activity.title)"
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
        Binding(get: { min(PoolLength.customRange.upperBound, max(PoolLength.customRange.lowerBound, Int(lapMeters.rounded()))) },
                set: { lapMeters = Double($0) })
    }
}

/// Glance-only: Mori doing it with you on top (each group in its own way), then the numbers that matter for it.
/// In the pool water lock stops touches, so everything fits one screen; 끝내기 shows once unlocked.
struct ExerciseActiveView: View {
    @EnvironmentObject private var session: ExerciseSession
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        // Smooth while the screen is up; once a second with the wrist down (always on).
        TimelineView(.animation(minimumInterval: dimmed ? 1 : 0.1, paused: false)) { context in
            let now = context.date
            let t = now.timeIntervalSinceReferenceDate
            let seconds = now.timeIntervalSince(session.startDate ?? now)
            let swim = session.activity == .swim
            let locked = swim && WKInterfaceDevice.current().isWaterLockEnabled
            let height: CGFloat = locked ? 92 : (swim ? 64 : 72)
            VStack(spacing: 3) {
                scene(t: t, now: now, height: height)
                    .frame(height: height)
                    .clipped()
                    .animation(dimmed ? Animation.easeInOut(duration: 1) : nil, value: Int(t))
                headline(seconds: seconds)
                numbers(seconds: seconds)
                if locked {
                    Text("Crown을 돌려 잠금 풀기").font(.system(size: 10)).foregroundStyle(.secondary)
                } else {
                    Button(role: .destructive) { session.end() } label: {
                        Text(session.phase == .saving ? "저장 중…" : "끝내기")
                    }
                    .disabled(session.phase == .saving)
                }
            }
        }
    }

    @ViewBuilder private func scene(t: Double, now: Date, height: CGFloat) -> some View {
        switch session.activity.style {
        case .water: SwimScene(t: t, now: now, height: height)
        case .stride: StrideScene(t: t, now: now, height: height)
        case .wheel: WheelScene(t: t, now: now, height: height)
        case .climb: ClimbScene(t: t, now: now, height: height)
        case .strength: StrengthScene(t: t, now: now, height: height)
        case .flow: FlowScene(t: t, now: now, height: height)
        case .dance: DanceScene(t: t, now: now, height: height)
        case .rally: RallyScene(t: t, now: now, height: height)
        case .other: BounceScene(t: t, now: now, height: height)
        }
    }

    private func headline(seconds: TimeInterval) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if session.activity == .swim {
                Text("\(session.meters.formatted())m").font(.system(size: 30, weight: .semibold, design: .rounded))
                Text("\(session.laps)랩").font(.footnote).foregroundStyle(.secondary)
            } else if !session.activity.hasDistance {
                // Time is what counts here.
                Text(SwimCheer.clock(seconds)).font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
            } else {
                let distance = MovePace.distance(Double(session.meters))
                Text(distance.value).font(.system(size: 30, weight: .semibold, design: .rounded))
                Text(distance.unit).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func numbers(seconds: TimeInterval) -> some View {
        let meters = Double(session.meters)
        return Grid(horizontalSpacing: 10, verticalSpacing: 2) {
            if session.activity.hasDistance {
                GridRow {
                    Metric(symbol: "stopwatch", value: SwimCheer.clock(seconds), tint: .yellow)
                    switch session.activity {
                    case .swim:
                        Metric(symbol: "figure.pool.swim", value: SwimCheer.pace(meters: session.meters, seconds: seconds), unit: "/100m", tint: .teal)
                    case .cycle:
                        Metric(symbol: "speedometer", value: MovePace.kilometersPerHour(meters: meters, seconds: seconds), unit: "km/h", tint: .yellow)
                    default:
                        Metric(symbol: session.activity.symbol, value: MovePace.perKilometer(meters: meters, seconds: seconds), unit: "/km", tint: session.activity.tint)
                    }
                }
            }
            GridRow {
                Metric(symbol: "flame.fill", value: "\(session.calories)", unit: "kcal", tint: .orange)
                Metric(symbol: "heart.fill", value: session.heartRate.map(String.init) ?? "--", unit: "bpm", tint: .red)
            }
        }
    }
}

/// What Mori says, on a dark pill at the bottom of the scene.
struct CheerLine: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2).foregroundStyle(tint)
            .padding(.horizontal, 6).background(.black.opacity(0.55), in: Capsule())
    }
}

/// One small number with its symbol.
struct Metric: View {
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

struct ExerciseSummaryView: View {
    @EnvironmentObject private var session: ExerciseSession
    @EnvironmentObject private var phone: PhoneLink

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                MoriPicture().frame(height: 60)
                if let summary = session.summary {
                    Text(MoveCheer.summary(summary.activity, meters: summary.meters, minutes: Int(summary.duration / 60)))
                        .font(.headline).multilineTextAlignment(.center)
                    Grid(horizontalSpacing: 10, verticalSpacing: 4) {
                        GridRow {
                            Metric(symbol: "stopwatch", value: SwimCheer.clock(summary.duration), tint: .yellow)
                            if summary.activity == .swim {
                                Metric(symbol: "arrow.left.arrow.right", value: "\(summary.laps)", unit: "랩", tint: .teal)
                            } else if !summary.activity.hasDistance {
                                Metric(symbol: "flame.fill", value: "\(summary.calories)", unit: "kcal", tint: .orange)
                            } else {
                                let distance = MovePace.distance(Double(summary.meters))
                                Metric(symbol: "point.topleft.down.to.point.bottomright.curvepath", value: distance.value, unit: distance.unit,
                                       tint: summary.activity.tint)
                            }
                        }
                        if summary.activity.hasDistance {
                            GridRow {
                                switch summary.activity {
                                case .swim:
                                    Metric(symbol: "figure.pool.swim", value: SwimCheer.pace(meters: summary.meters, seconds: summary.duration), unit: "/100m", tint: .teal)
                                case .cycle:
                                    Metric(symbol: "speedometer", value: MovePace.kilometersPerHour(meters: Double(summary.meters), seconds: summary.duration), unit: "km/h", tint: .yellow)
                                default:
                                    Metric(symbol: summary.activity.symbol, value: MovePace.perKilometer(meters: Double(summary.meters), seconds: summary.duration), unit: "/km", tint: summary.activity.tint)
                                }
                                Metric(symbol: "flame.fill", value: "\(summary.calories)", unit: "kcal", tint: .orange)
                            }
                        }
                        GridRow {
                            Metric(symbol: "heart.fill", value: summary.heartRate.map(String.init) ?? "--", unit: "평균 bpm", tint: .red)
                            Color.clear.frame(height: 1)
                        }
                    }
                }
                // Mori grows from what Health has; a workout that did not reach it does not count.
                if session.summary?.saved == true {
                    Text("iPhone에서 스쿠카메라를 열면 \(Particle.subject(phone.name)) 자라 있어요").font(.footnote).multilineTextAlignment(.center)
                }
                if let problem = session.problem {
                    Text(problem).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Button("완료") { session.reset() }
            }
        }
    }
}
