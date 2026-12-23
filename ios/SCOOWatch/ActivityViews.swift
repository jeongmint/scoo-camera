import SwiftUI

/// 지금 상태 공유: what the watch thinks you are doing, whether it is being shared, and the week-2 tools
/// (labeled recordings, battery runs) further down. The start screen's second page (inside its NavigationStack).
struct ActivityShareView: View {
    /// Mori moves only while this page is the one on screen: sharing runs for hours.
    var visible = true
    @ObservedObject private var sensor = ActivitySensor.shared
    @ObservedObject private var recorder = SensorRecorder.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(spacing: 2) {
                        StatusScene(activity: sensor.confirmed ?? sensor.guess, moving: visible).frame(height: 70)
                        if let confirmed = sensor.confirmed {
                            Text(confirmed.caption(detail: sensor.workout, since: sensor.confirmedSince, now: context.date))
                                .font(.headline).multilineTextAlignment(.center)
                        } else {
                            Text(sensor.isSharing ? "알아보는 중…" : "꺼져 있어요").font(.headline)
                        }
                        if sensor.isSharing {
                            Text("지금 \(sensor.guess.short) · \(Int((sensor.confidence * 100).rounded()))% · \(sensor.source)")
                                .font(.footnote).foregroundStyle(.secondary)
                            if let arm = sensor.features {
                                Text("팔 \(arm.handDown >= 0 ? "↓" : "↑")\(Int(arm.armTilt.rounded()))°")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            if let battery = sensor.battery.label(now: context.date) {
                                Text(battery).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Button {
                    sensor.isSharing ? sensor.stopSharing() : sensor.startSharing()
                } label: {
                    Label(sensor.isSharing ? "공유 멈추기" : "친구에게 상태 공유",
                          systemImage: sensor.isSharing ? "stop.fill" : "figure.wave")
                }
                .tint(sensor.isSharing ? .red : .green)
                .disabled(recorder.label != nil)
                if let problem = sensor.problem {
                    Text(problem).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Text("iPhone 스쿠의 지도 방명록에서 ‘내 상태 공유’를 켜야 친구에게 보여요.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Text("만드는 사람용").font(.caption2).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                NavigationLink("녹화 모드") { RecordingView() }
                NavigationLink("배터리 기록") { BatteryRunsView() }
                Picker("읽는 빈도", selection: $sensor.rate) {
                    Text("5Hz").tag(5.0)
                    Text("10Hz").tag(10.0)
                }
                .frame(height: 44)
            }
        }
        .navigationTitle("내 상태")
    }
}

/// Mori doing what you are doing: on its cushion, asleep on its mat, waddling along, on its bike, in its car.
struct StatusScene: View {
    let activity: FriendActivity
    var moving = true
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: dimmed || !moving)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { proxy in
                let height = proxy.size.height
                let pose = StatusPose(activity, at: t)
                let side: CGFloat = height * CGFloat(pose.size)
                let stretch = CGFloat(pose.stretch)
                ZStack(alignment: .bottom) {
                    switch pose.prop {
                    case .cushion: Image("Prop-cushion").resizable().scaledToFit().frame(width: height * 0.98)
                    case .mat: Image("Prop-mat").resizable().scaledToFit().frame(width: height * 1.35)
                    case .bike: Bike(turned: t * 0.8, travelled: t * 60, indoor: false, tint: .orange)
                    case .car, .none:
                        Ellipse().fill(.white.opacity(0.13)).frame(width: height * 0.62, height: height * 0.09)
                    }
                    MoriPicture()
                        .frame(width: side, height: side)
                        .scaleEffect(x: 2 - stretch, y: stretch, anchor: .bottom)
                        .rotationEffect(.degrees(pose.degrees), anchor: activity == .lying ? .center : .bottom)
                        .offset(x: height * CGFloat(pose.side), y: -height * CGFloat(pose.lift))
                    if pose.prop == .car {
                        Image("Prop-car").resizable().scaledToFit().frame(width: height * 0.95)
                            .offset(y: height * 0.01 * CGFloat(sin(t * 9)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: activity)
        .accessibilityHidden(true)
    }
}

/// Hold one posture and record it (10 minutes each is the plan). Sharing is paused meanwhile so the two never mix.
struct RecordingView: View {
    @ObservedObject private var recorder = SensorRecorder.shared
    @ObservedObject private var sensor = ActivitySensor.shared
    @State private var label: FriendActivity = .sitting

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let current = recorder.label, let startedAt = recorder.startedAt {
                    Text("\(current.emoji) \(current.short) 녹화 중").font(.headline)
                    Text(startedAt, style: .timer).font(.system(.title2, design: .rounded).monospacedDigit())
                    Text("\(recorder.count)개 읽음").font(.footnote).foregroundStyle(.secondary)
                    Button(role: .destructive) { recorder.stop() } label: { Label("끝내고 iPhone으로", systemImage: "stop.fill") }
                } else {
                    Picker("자세", selection: $label) {
                        ForEach(FriendActivity.recordable, id: \.self) { Text("\($0.emoji) \($0.short)").tag($0) }
                    }
                    .frame(height: 60)
                    Button {
                        if sensor.isSharing { sensor.stopSharing() }
                        recorder.start(label)
                    } label: { Label("녹화 시작", systemImage: "record.circle") }
                    .tint(.red)
                    Text("그 자세로 10분쯤 있어 주세요. 30초보다 짧으면 버려요.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if recorder.pending > 0 {
                    Text("iPhone으로 보내는 중 \(recorder.pending)개").font(.footnote).foregroundStyle(.secondary)
                }
                if let problem = recorder.transferProblem {
                    Text(problem).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
                }
            }
        }
        .navigationTitle("녹화 모드")
    }
}

/// Past sharing runs of 10 minutes or more: how much battery an hour costs at each reading rate.
struct BatteryRunsView: View {
    @ObservedObject private var sensor = ActivitySensor.shared

    var body: some View {
        List {
            if sensor.battery.runs.isEmpty {
                Text("공유를 10분 넘게 켰다 끄면 여기에 남아요. 1시간 켜 두고 재 보세요.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(sensor.battery.runs) { run in
                VStack(alignment: .leading) {
                    Text("\(Int(run.minutes))분 · -\(Int(run.used.rounded()))% · \(Int(run.rate))Hz")
                    Text("시간당 -\(String(format: "%.1f", run.perHour))%").font(.footnote).foregroundStyle(.secondary)
                    Text(run.started.formatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("배터리 기록")
    }
}
