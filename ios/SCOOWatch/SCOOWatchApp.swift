import SwiftUI

/// The Apple Watch app: swim with the floating Mori. The swim is saved to Health, and the iPhone app turns it into
/// EXP the next time it opens (운동하며 자라기, `DailyActivity.creditWorkouts`).
@main
struct SCOOWatchApp: App {
    @StateObject private var swim = SwimSession()
    @StateObject private var phone = PhoneLink.shared

    var body: some Scene {
        WindowGroup {
            SwimRootView()
                .environmentObject(swim)
                .environmentObject(phone)
                .onAppear { phone.activate() }
        }
    }
}
