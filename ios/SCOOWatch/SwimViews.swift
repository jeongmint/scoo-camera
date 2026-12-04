import SwiftUI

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
    @AppStorage("lapLength") private var lapLength = 25

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                MoriPicture().frame(height: 70)
                Text("\(Particle.with(phone.name)) 수영할까?").font(.headline).multilineTextAlignment(.center)
                Picker("레인 길이", selection: $lapLength) {
                    Text("25m").tag(25)
                    Text("50m").tag(50)
                }
                .frame(height: 50)
                Button {
                    Task { await swim.start(lapLength: Double(lapLength)) }
                } label: {
                    Label("같이 수영 시작", systemImage: "figure.pool.swim")
                }
                .tint(.teal)
                if let problem = swim.problem {
                    Text(problem).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
        }
    }
}

/// Glance-only in the water (water lock is on): Mori bobbing in bubbles, meters, laps, time.
struct SwimmingView: View {
    @EnvironmentObject private var swim: SwimSession
    @EnvironmentObject private var phone: PhoneLink

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ScrollView {
                VStack(spacing: 4) {
                    ZStack {
                        Bubbles(time: t)
                        MoriPicture()
                            .frame(height: 64)
                            .offset(y: sin(t * 1.6) * 5)
                            .rotationEffect(.degrees(sin(t * 0.9) * 6))
                    }
                    .frame(height: 74)
                    .animation(.easeInOut(duration: 1), value: Int(t))
                    Text(SwimCheer.line(meters: swim.meters)).font(.footnote).foregroundStyle(.teal)
                    Text("\(swim.meters.formatted())m").font(.system(size: 34, weight: .semibold, design: .rounded))
                    HStack {
                        Text("\(swim.laps)랩")
                        Spacer()
                        Text(elapsed(at: context.date)).monospacedDigit()
                    }
                    .font(.footnote)
                    Button(role: .destructive) { swim.end() } label: {
                        Text(swim.phase == .saving ? "저장 중…" : "끝내기")
                    }
                    .disabled(swim.phase == .saving)
                    Text("물에서 나오면 Digital Crown을 돌려 잠금을 풀어요").font(.caption2).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    private func elapsed(at now: Date) -> String {
        let seconds = Int(now.timeIntervalSince(swim.startDate ?? now))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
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
                    Text("\(summary.laps)랩 · \(Int(summary.duration / 60))분").font(.footnote).foregroundStyle(.secondary)
                }
                Text("iPhone에서 스쿠카메라를 열면 \(Particle.subject(phone.name)) 자라 있어요").font(.footnote).multilineTextAlignment(.center)
                if let problem = swim.problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                Button("완료") { swim.reset() }
            }
        }
    }
}
