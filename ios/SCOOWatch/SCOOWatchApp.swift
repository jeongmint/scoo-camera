import SwiftUI

/// The Apple Watch app: swim, run, walk or ride with the floating Mori. The workout is saved to Health, and the iPhone app turns it into
/// EXP the next time it opens (운동하며 자라기, `DailyActivity.creditWorkouts`).
@main
struct SCOOWatchApp: App {
    @StateObject private var session = ExerciseSession()
    @StateObject private var phone = PhoneLink.shared

    var body: some Scene {
        WindowGroup {
            ExerciseRootView()
                .environmentObject(session)
                .environmentObject(phone)
                .onAppear { phone.activate() }
        }
    }
}
