import Foundation

/// What Mori says while swimming and after: changes every 100 m so a glance in the water shows something new.
enum SwimCheer {
    static let lines = ["가 보자!", "물 시원해~", "잘하고 있어!", "같이 가는 중!", "보글보글", "조금만 더!", "최고야!"]

    static func line(meters: Int) -> String { lines[(max(0, meters) / 100) % lines.count] }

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
