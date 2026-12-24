import Foundation
import CoreLocation

/// Friends on the map guestbook: where each one is (rounded to about 100 m) and what they are doing, read with
/// `friends_nearby_v2` every 15 seconds while the map is open. `friend_presence` has no read policy, so there is no
/// Realtime subscription; polling stops when the map closes or the app goes to the background.
@MainActor
final class FriendMap: ObservableObject {
    struct Friend: Identifiable, Equatable {
        let id: UUID
        let name: String
        let hero: String?
        let latitude: Double
        let longitude: Double
        /// Nil when the friend shares a position (주변 친구 보기) but no state.
        let activity: FriendActivity?
        let since: Date?
        let updatedAt: Date
        /// Picked by hand on an iPhone without a watch (it may be up to 2 hours old), not sent by the watch.
        var manual = false
        /// The workout with "운동 중" ("swim").
        var detail: String?
        /// Me, on my own map only (`me`).
        var isMe = false
        /// My position is only roughly known (정확한 위치 is off, or a weak signal).
        var isRough = false

        /// The Mori floating on their camera (모리 when they have not told the server yet).
        var mori: MoriHero { MoriHero(tag: hero) ?? .mori }

        var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }

        func caption(now: Date) -> String {
            guard let activity else { return isMe && !isRough ? "여기 있어요" : "이 근처에 있어요" }
            return activity.caption(detail: detail, since: since, now: now) + (manual && !isMe ? " · 직접" : "")
        }

        /// How long a state from my watch counts for my own pin, as on friends' maps.
        static let watchLife: TimeInterval = 30 * 60

        /// A position with a larger error than this (meters) is only "이 근처".
        static let roughAccuracy = 200.0

        /// My own Mori where I am. Made and shown on this phone only: nothing is sent, whether or not I share.
        /// `sentAt`: when the state was picked by hand or came from the watch; one that is too old is left out.
        static func me(hero: MoriHero, at place: PhotoLocation, accuracy: Double = 0, activity: FriendActivity?, since: Date?, detail: String?,
                       manual: Bool, sentAt: Date?, now: Date = Date()) -> Friend {
            let life = manual ? ActivityShare.manualLife : watchLife
            let counts = activity != nil && sentAt.map { now.timeIntervalSince($0) < life } == true
            return Friend(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)), name: "나", hero: hero.tag,
                          latitude: place.latitude, longitude: place.longitude, activity: counts ? activity : nil,
                          since: counts ? since : nil, updatedAt: sentAt ?? .distantPast, manual: manual,
                          detail: counts ? detail : nil, isMe: true, isRough: accuracy > roughAccuracy)
        }
    }

    /// One row of `friends_nearby_v2`.
    struct Row: Decodable {
        let user_id: UUID
        let nickname: String?
        let hero: String?
        let lat: Double
        let lng: Double
        let updated_at: Date
        let activity: String?
        let activity_since: Date?
        /// Missing before the 20261221045145 migration.
        let activity_manual: Bool?
        /// Missing before the 20261221051731 migration.
        let activity_detail: String?

        var friend: Friend {
            Friend(id: user_id, name: nickname ?? "친구", hero: hero, latitude: lat, longitude: lng,
                   activity: activity.flatMap(FriendActivity.init(rawValue:)), since: activity_since, updatedAt: updated_at,
                   manual: activity_manual ?? false, detail: activity_detail)
        }
    }

    @Published private(set) var friends: [Friend] = []
    @Published private(set) var problem: String?
    /// Counts successful loads, so a screen can tell "this friend is gone from a fresh list" from "the load failed".
    @Published private(set) var refreshes = 0

    nonisolated static let refresh: Duration = .seconds(15)
    private var loop: Task<Void, Never>?

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.load()
                try? await Task.sleep(for: Self.refresh)
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    /// Nearest first is not possible without my own position, so friends are sorted by name for a steady order.
    static func arrange(_ rows: [Row]) -> [Friend] {
        rows.map(\.friend).sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
    }

    private func load() async {
        guard SupabaseConfig.isConfigured else { return }
        // Never create an account just to look.
        guard await SupabaseClient.shared.currentUserID != nil else {
            friends = []
            return
        }
        do {
            let rows = try await SupabaseClient.shared.rpc("friends_nearby_v2", [:], as: [Row].self)
            friends = Self.arrange(rows)
            problem = nil
            refreshes += 1
        } catch is CancellationError {
        } catch {
            problem = error.localizedDescription
        }
    }
}
