import Foundation

/// 성장을 숫자보다 사진과 표정으로: the next change to look forward to, shown under the friend after a photo.
enum GrowthNote {
    /// The next thing that happens: a new growth stage for friends and babies, otherwise the next level.
    static func next(xp: Int, hasStages: Bool) -> String {
        if hasStages, let left = FriendGrowth.toNextStage(xp: xp) {
            let stage = GrowthRules.growth(for: xp).level < FriendGrowth.growingLevel ? "성장기" : "만개"
            return "\(stage)까지 \(left) EXP"
        }
        return "다음 레벨까지 \(100 - GrowthRules.growth(for: xp).progress) EXP"
    }

    /// Photos together worth a small celebration.
    static let milestones: Set<Int> = [1, 3, 5, 10, 20, 30, 50, 100]

    static func milestone(together: Int?) -> String? {
        guard let together, milestones.contains(together) else { return nil }
        return together == 1 ? "함께 찍은 첫 사진!" : "함께 찍은 사진 \(together)장!"
    }
}
