import Foundation
import CoreGraphics

/// Any character can float in Mori's place and be photographed together with the user ("같이 찍기"):
/// the picked character's image is composited into the saved photo at the same spot and size.
extension Species {
    /// The seasonal friend open to everyone right now in the test build (해피 in winter, 보미 in spring,
    /// 소르 in summer, 도토 in autumn). Return [] to stop handing them out.
    static func openEvents(at date: Date = Date()) -> [String] {
        let season = Season.of(date)
        return all.filter { $0.season == season }.map(\.id)
    }
    /// The regular characters (everything but event friends).
    static var regulars: [Species] { all.filter { !$0.isEvent } }
    var menuTitle: String { isEvent ? "\(name) · 이벤트" : name }
}

/// Where the floating friend sits, independent of screen or photo size: its center as a fraction of the frame
/// and its width as a fraction of the frame width. The friend's image is square.
struct CompanionSpot: Equatable {
    var center: CGPoint
    var width: CGFloat

    /// Width used when the on-screen size is not known (imported photos).
    static let defaultWidth: CGFloat = 0.24

    /// The square the friend occupies inside a canvas of the given size.
    func frame(in size: CGSize) -> CGRect {
        let side = size.width * width
        return CGRect(x: size.width * center.x - side / 2, y: size.height * center.y - side / 2, width: side, height: side)
    }

    /// For a photo of another shape than the screen (an imported one): small enough for its shorter side, and moved
    /// in from the edges, so all of the friend is in the picture.
    func fitted(in size: CGSize) -> CompanionSpot {
        guard size.width > 0, size.height > 0 else { return self }
        let side = min(size.width * width, min(size.width, size.height) * CGFloat(MoriSize.widest))
        let halfX = side / size.width / 2, halfY = side / size.height / 2
        return CompanionSpot(center: CGPoint(x: min(max(center.x, halfX), 1 - halfX), y: min(max(center.y, halfY), 1 - halfY)),
                             width: side / size.width)
    }
}

/// Who floats on the camera: one particular friend (two of the same kind are told apart) or a bred baby.
/// nil only before the first friend has come.
/// Stored in UserDefaults "companion" as "friend:" + the friend's id, or "baby:" + the baby's id. Older installs
/// stored a species id; that still resolves to the first friend of that kind.
enum Floater: Equatable {
    case friend(OwnedFriend)
    case baby(Breed)

    static let babyPrefix = "baby:"
    static let friendPrefix = "friend:"

    static func tag(_ baby: Breed) -> String { babyPrefix + baby.id.uuidString }
    static func tag(_ friend: OwnedFriend) -> String { friendPrefix + friend.id.uuidString }

    /// The baby a stored tag points at, if it is a baby tag.
    static func babyID(_ raw: String) -> UUID? {
        guard raw.hasPrefix(babyPrefix) else { return nil }
        return UUID(uuidString: String(raw.dropFirst(babyPrefix.count)))
    }

    /// The friend a stored tag points at, if it is a friend tag.
    static func friendID(_ raw: String) -> UUID? {
        guard raw.hasPrefix(friendPrefix) else { return nil }
        return UUID(uuidString: String(raw.dropFirst(friendPrefix.count)))
    }

    /// Resolves a stored tag against who this user has now; nil when that one left (`current` then falls back).
    static func resolve(_ raw: String, friends: [OwnedFriend], babies: [Breed]) -> Floater? {
        if let id = babyID(raw) { return babies.first { $0.id == id }.map(Floater.baby) }
        if let id = friendID(raw) { return friends.first { $0.id == id }.map(Floater.friend) }
        guard !raw.isEmpty else { return nil }
        // An older species id: the first friend of that kind.
        return friends.first { $0.species == raw }.map(Floater.friend)
    }

    /// Who floats now: the picked friend or baby; if that one left (in a bottle), the first friend, else the oldest
    /// friend, else a baby. Bottles never take the last one, so someone is always there once the first friend came.
    @MainActor
    static func current(_ raw: String, babies: [Breed]) -> Floater? {
        let store = FriendStore.shared
        return resolve(raw, friends: store.friends, babies: babies)
            ?? store.fallbackFriend.map(Floater.friend)
            ?? babies.first.map(Floater.baby)
    }

    var tag: String {
        switch self {
        case .friend(let friend): return Floater.tag(friend)
        case .baby(let baby): return Floater.tag(baby)
        }
    }

    var name: String {
        switch self {
        case .friend(let friend): return friend.name
        case .baby(let baby): return baby.name
        }
    }

    /// The floating friend's kind (picture, voice, daisy spot).
    var species: Species? {
        if case .friend(let friend) = self { return friend.character }
        return nil
    }
    var friend: OwnedFriend? {
        if case .friend(let friend) = self { return friend }
        return nil
    }
    var baby: Breed? {
        if case .baby(let baby) = self { return baby }
        return nil
    }
}
