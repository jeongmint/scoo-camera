import SwiftUI

/// 오늘의 미션 on the camera: today's subject, or done for today. Tapping explains it (`tap`).
struct MissionChip: View {
    let mission: DailyMission
    let done: Bool
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 4) {
                Image(systemName: done ? "checkmark.circle.fill" : mission.systemImage)
                Text(done ? "미션 완료" : mission.title)
            }
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(.black.opacity(0.25), in: Capsule())
        }
        .accessibilityLabel(done ? "오늘의 미션 완료" : "오늘의 미션, \(mission.title)")
    }
}
