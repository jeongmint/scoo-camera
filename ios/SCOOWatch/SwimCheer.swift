import Foundation

/// What Mori says while swimming and after: changes every 100 m so a glance in the water shows something new.
enum SwimCheer {
    static let lines = ["가 보자!", "물 시원해~", "잘하고 있어!", "같이 가는 중!", "보글보글", "조금만 더!", "최고야!"]

    static func line(meters: Int) -> String { lines[(max(0, meters) / 100) % lines.count] }

    /// While resting at the wall.
    static let restLines = ["쉬어 가자~", "둥둥…", "숨 고르는 중", "물 위에 누웠어"]

    static func restLine(meters: Int) -> String { restLines[(max(0, meters) / 100) % restLines.count] }

    /// How long a lap usually takes: the last one, or 2:00 per 100 m before the first.
    static func typicalLap(lastLapSeconds: TimeInterval?, lapLength: Double) -> TimeInterval {
        if let seconds = lastLapSeconds, seconds > 0 { return seconds }
        return max(10, lapLength) * 1.2
    }

    /// Resting: no lap for twice the usual lap time, and at least a minute.
    static func isResting(idle: TimeInterval, typicalLap: TimeInterval) -> Bool { idle > max(60, typicalLap * 2) }

    /// How fast Mori kicks: 1 at 2:30 per 100 m, faster when you are (0.6…1.8).
    static func tempo(lapSeconds: TimeInterval?, lapLength: Double) -> Double {
        guard let seconds = lapSeconds, seconds > 0, lapLength > 0 else { return 1 }
        let per100 = seconds / lapLength * 100
        return min(1.8, max(0.6, 150 / per100))
    }

    static func crossedHundred(from before: Int, to after: Int) -> Bool { after / 100 > before / 100 }

    /// Pace per 100 m, "2:01", or "--:--" before the first meters.
    static func pace(meters: Int, seconds: TimeInterval) -> String {
        guard meters >= 25, seconds > 0 else { return "--:--" }
        let per100 = Int((seconds / Double(meters) * 100).rounded())
        return String(format: "%d:%02d", per100 / 60, per100 % 60)
    }

    /// "9:42" or "1:02:05".
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600, m = total / 60 % 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "같이 800m 헤엄쳤어요"
    static func summary(meters: Int, minutes: Int) -> String {
        meters > 0 ? "같이 \(meters.formatted())m 헤엄쳤어요" : "같이 \(minutes)분 물놀이했어요"
    }
}

/// What Mori says while you move: a new line every 500 m (250 m on a walk or a hike), or every 3 minutes when the
/// distance does not matter; another one while you stop or rest.
enum MoveCheer {
    static func lines(_ activity: WatchActivity) -> [String] {
        switch activity {
        case .swim: SwimCheer.lines
        case .run: ["가 보자!", "발이 가벼워~", "숨 쉬고, 착착!", "같이 달리는 중!", "조금만 더!", "최고야!"]
        case .walk: ["산책 좋다~", "느긋하게 가자", "바람 좋다", "같이 걷는 중!", "한 걸음씩!", "저기까지 가 볼까?"]
        case .cycle: ["출발~!", "바람 시원해!", "쌩쌩!", "같이 달리는 중!", "페달 착착!", "최고야!"]
        case .hike: ["영차, 영차", "공기 좋다~", "한 칸씩 올라가자", "저 위에 뭐가 있을까?", "거의 다 왔어!", "경치 최고!"]
        case .strength: ["하나, 둘!", "끙차!", "힘이 솟는다!", "자세 좋아!", "한 번만 더!", "근육아 자라라~"]
        case .yoga, .pilates: ["천천히…", "어깨 힘 빼고~", "좋아, 그대로", "몸이 늘어난다~", "마음이 말랑해", "잘하고 있어"]
        case .dance: ["둠칫둠칫!", "왼쪽, 오른쪽!", "리듬 좋아~", "빙글빙글!", "한 번 더!", "신난다!"]
        case .tennis, .badminton: ["받아라!", "좋은 공!", "랠리 계속!", "나이스 샷!", "한 판 더!", "집중, 집중!"]
        case .other: ["가 보자!", "잘하고 있어!", "같이 하는 중!", "조금만 더!", "최고야!", "땀 난다!"]
        }
    }

    static func line(_ activity: WatchActivity, meters: Int, seconds: TimeInterval) -> String {
        let all = lines(activity)
        guard activity.hasDistance else { return all[(max(0, Int(seconds)) / 180) % all.count] }
        let step = activity == .walk || activity == .hike ? 250 : 500
        return all[(max(0, meters) / step) % all.count]
    }

    static func stopLine(_ activity: WatchActivity) -> String {
        switch activity {
        case .cycle: "잠깐 멈춤!"
        case .strength: "쉬는 시간~ 후우"
        case .tennis, .badminton: "물 한 모금!"
        default: "잠깐 숨 고르기~"
        }
    }

    /// "같이 3.21km 달렸어요", "같이 30분 요가했어요"
    static func summary(_ activity: WatchActivity, meters: Int, minutes: Int) -> String {
        if activity == .swim { return SwimCheer.summary(meters: meters, minutes: minutes) }
        let verb: String
        switch activity {
        case .walk: verb = "걸었어요"
        case .cycle: verb = "자전거 탔어요"
        case .hike: verb = "산에 올랐어요"
        case .strength: verb = "근력 운동했어요"
        case .yoga: verb = "요가했어요"
        case .pilates: verb = "필라테스했어요"
        case .dance: verb = "춤췄어요"
        case .tennis: verb = "테니스 쳤어요"
        case .badminton: verb = "배드민턴 쳤어요"
        case .other: verb = "운동했어요"
        default: verb = "달렸어요"
        }
        guard activity.hasDistance, meters > 0 else { return "같이 \(minutes)분 \(verb)" }
        let distance = MovePace.distance(Double(meters))
        return "같이 \(distance.value)\(distance.unit) \(verb)"
    }
}

/// 랑/이랑, 가/이 after a name, by its last syllable's final consonant (받침).
enum Particle {
    static func hasFinal(_ word: String) -> Bool {
        guard let scalar = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(scalar.value) else { return false }
        return (scalar.value - 0xAC00) % 28 != 0
    }

    /// 모리랑 / 별님이랑
    static func with(_ name: String) -> String { name + (hasFinal(name) ? "이랑" : "랑") }

    /// 모리가 / 별님이
    static func subject(_ name: String) -> String { name + (hasFinal(name) ? "이" : "가") }
}
