import Foundation

/// The line shown after a photo: the first photo together, today's mission, a new growth stage or level, or the
/// usual cheer. `name` is the floating one (a friend, a baby, or 모리); `together` is whether a friend or baby
/// floated (only they have growth stages).
enum ShotMessage {
    static func text(name: String, together: Bool, firstTogether: Bool, mission: String?, isFood: Bool,
                     gain: Int, oldLevel: Int, growth: Growth) -> String {
        if firstTogether {
            return "첫 사진 찰칵! \(LetterWords.withSubject(name)) +\(gain) EXP 받았어요 · LV.\(growth.level) \(growth.progress)/100"
        }
        if let mission {
            return "오늘의 미션 성공! \(mission) 찰칵 · +\(gain) EXP (미션 +\(DailyMission.bonus))"
        }
        let newStage = FriendGrowth.stage(level: growth.level)
        if together, newStage > FriendGrowth.stage(level: oldLevel) {
            return "\(LetterWords.withSubject(name)) " + (newStage == .bloom ? "활짝 만개했어! 이제 교배할 수 있어요 🌼" : "성장기에 들어섰어! 🌿")
        }
        if growth.level > oldLevel {
            return "\(name), LV.\(growth.level)! 또 자랐어 🌱"
        }
        let prefix = together ? "\(LetterWords.withAnd(name)) 같이 찰칵! " : ""
        return prefix + (isFood ? "냠냠, 든든한 한 끼" : "이 순간 마음에 들어") + " · +\(gain) EXP"
    }
}
