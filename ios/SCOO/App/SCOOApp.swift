import SwiftUI
import UserNotifications

@main
@MainActor
struct SCOOApp: App {
    @StateObject private var garden = GardenStore()

    init() {
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        // States and recordings from the watch arrive even when nothing was sent to it yet (지금 상태 공유).
        WatchBridge.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            CameraScreen()
                .environmentObject(garden)
                .preferredColorScheme(.light)
                .modifier(OneSizeSmaller())
                .task {
                    await garden.load()
                    await OperatorMode.refresh()
                    // Reschedule bottle notifications at launch (loading the bottles does it). Online, only for an
                    // account that already exists: launching the app must not create one.
                    let bottles = BottleStore.preferred()
                    // `await` is not allowed on the right of `||`, so resolve the account first (online only).
                    let hasAccount = bottles.isOnline ? await SupabaseClient.shared.currentUserID != nil : false
                    if !bottles.isOnline || hasAccount { await bottles.load() }
                }
        }
    }
}

/// All text one step smaller than the iPhone's text size setting (sheets included), so the screens feel lighter
/// while still following the setting.
struct OneSizeSmaller: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size

    func body(content: Content) -> some View {
        content.dynamicTypeSize(Self.smaller(than: size))
    }

    static func smaller(than size: DynamicTypeSize) -> DynamicTypeSize {
        let all = DynamicTypeSize.allCases
        guard let index = all.firstIndex(of: size), index > 0 else { return size }
        return all[index - 1]
    }
}

enum Palette {
    static let cream = Color(red: 0.95, green: 0.95, blue: 0.91)
    static let ink = Color(red: 0.16, green: 0.24, blue: 0.18)
    static let moss = Color(red: 0.27, green: 0.40, blue: 0.28)
    static let sage = Color(red: 0.52, green: 0.62, blue: 0.43)
    static let silver = LinearGradient(colors: [Color(white: 0.93), Color(white: 0.84), Color(white: 0.91)], startPoint: .topLeading, endPoint: .bottomTrailing)
}
