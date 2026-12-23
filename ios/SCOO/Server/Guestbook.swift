import Foundation
import Combine
import UIKit

/// 지도 방명록 with friends: photos the owner turned to 친구 공개, their reactions and one-line comments.
/// A shared photo goes to the private `guestbook` bucket as `<me>/<photo id>.jpg` (shrunk, metadata dropped); its
/// place is rounded to about 100 m by the server. Only friends (no block either way) can see it. Each day stands
/// alone on the map: today by default, earlier days with the date arrows.
actor Guestbook {
    static let shared = Guestbook()
    static let bucket = "guestbook"
    /// The reactions offered first on a photo (the server takes these and a few more, `extraEmoji`).
    static let quickEmoji = ["💚", "🥺", "📸"]
    static let extraEmoji = ["😍", "😂", "👍", "🔥", "🎉"]

    /// A shared photo on one day's map: mine or a friend's.
    struct Pin: Decodable, Identifiable, Equatable {
        let id: UUID
        let owner: UUID
        let nickname: String?
        let hero: String?
        let mine: Bool
        let taken_at: Date
        let lat: Double
        let lng: Double
        let path: String
        let reactions: Int
        let comments: Int

        var name: String { nickname ?? "친구" }
        var heroSpecies: Species? { MoriHero(tag: hero)?.species }
    }

    struct Reaction: Decodable, Identifiable, Equatable {
        let emoji: String
        let count: Int
        let mine: Bool
        var id: String { emoji }
    }

    struct Comment: Decodable, Identifiable, Equatable {
        let id: Int64
        let author: UUID
        let nickname: String?
        let hero: String?
        let body: String
        let created_at: Date
        let mine: Bool
        let can_delete: Bool

        var name: String { nickname ?? "친구" }
        var heroSpecies: Species? { MoriHero(tag: hero)?.species }
    }

    private let client = SupabaseClient.shared
    private var images: [String: UIImage] = [:]
    private var imageOrder: [String] = []

    /// The day a photo belongs to on the map (its own date, in this phone's time zone), as the server stores it.
    nonisolated static func dayKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// Whether this phone already has a server account. Sharing never creates one.
    func isAvailable() async -> Bool {
        guard SupabaseConfig.isConfigured else { return false }
        return await client.currentUserID != nil
    }

    private func requireAccount() async throws -> String {
        guard SupabaseConfig.isConfigured, let me = await client.currentUserID else {
            throw SCOOError.message("설정에서 서버에 연결하면 친구와 지도 방명록을 나눌 수 있어요.")
        }
        return me.lowercased()
    }

    // MARK: My photos

    /// 친구 공개: uploads the photo (or replaces it) and lists it on its day with its place, rounded by the server.
    func share(_ photo: PhotoRecord, file: URL, place: PhotoLocation) async throws {
        // Written down first: from here on the server may have it, whatever becomes of the answer.
        Self.ledger.change { $0.shareTried.insert(photo.id) }
        try await turns.run(photo.id) { try await self.upload(photo, file: file, place: place) }
    }

    private func upload(_ photo: PhotoRecord, file: URL, place: PhotoLocation) async throws {
        let me = try await requireAccount()
        guard let original = try? Data(contentsOf: file), let jpeg = Self.prepare(original) else {
            throw SCOOError.message("사진 파일을 읽지 못했어요.")
        }
        let path = "\(me)/\(photo.id.uuidString.lowercased()).jpg"
        try await friendly {
            try await client.upload(bucket: Self.bucket, path: path, data: jpeg, contentType: "image/jpeg", replace: true)
            // Deleted from the album while it was uploading: never listed (the daily sweep deletes the file).
            guard !Self.ledger.value.removals.contains(photo.id) else { throw SCOOError.message("지운 사진이라 올리지 않았어요.") }
            try await client.call(rpc: "guestbook_share", [
                "p_id": photo.id.uuidString,
                "p_taken_at": ISO8601DateFormatter().string(from: photo.shotDate),
                "p_day": Self.dayKey(photo.shotDate),
                "p_lat": place.latitude,
                "p_lng": place.longitude,
            ])
        }
    }

    /// 나만 보기 again: the photo, its reactions and comments leave the server, then its file.
    /// Without an account there is nothing on the server to take down.
    func unshare(_ id: UUID) async throws {
        _ = try await turns.run(id) { try await self.takeDown(id) }
    }

    /// Whether the server answered that the photo is gone; false without an account (nothing could be asked).
    private func takeDown(_ id: UUID) async throws -> Bool {
        guard await isAvailable() else { return false }
        let path = try await client.rpc("guestbook_unshare", ["p_id": id.uuidString], as: String?.self)
        Self.ledger.change { $0.takenDown(id) }
        if let path {
            forget(path)
            // If this fails the daily sweep deletes the file (no row points at it any more).
            try? await client.remove(bucket: Self.bucket, path: path)
        }
        return true
    }

    // MARK: What the server still has to hear

    private static let ledger = GuestbookLedgerFile()
    /// One request at a time per photo, in the order they were asked for.
    private let turns = PhotoTurns()
    private var syncing = false

    /// Before a photo is deleted from the album: remembers, on disk, that it has to leave the server too, also when
    /// its upload is still on the way. False when it was never sent anywhere.
    func planRemoval(_ id: UUID, shared: Bool) -> Bool {
        guard shared || Self.ledger.value.shareTried.contains(id) else { return false }
        Self.ledger.change { $0.removals.insert(id) }
        return true
    }

    /// The photo could not be deleted after all.
    func cancelRemoval(_ id: UUID) {
        Self.ledger.change { $0.removals.remove(id) }
    }

    /// Takes a deleted photo off the server once any upload of it has ended. If that fails (offline, or the app
    /// closes first) it stays in the ledger and `syncPending` tries again.
    func finishRemoval(_ id: UUID) async {
        _ = try? await turns.run(id) {
            guard Self.ledger.value.removals.contains(id) else { return }
            if try await self.takeDown(id) { Self.ledger.change { $0.removals.remove(id) } }
        }
    }

    /// My photo's pin was moved. Kept in the ledger until the server has it; only the last place is sent.
    /// False when friends still see the old place.
    func move(_ id: UUID, to place: PhotoLocation, shared: Bool) async -> Bool {
        guard shared || Self.ledger.value.shareTried.contains(id) else { return true }
        Self.ledger.change { $0.moves[id] = place }
        return await sendMove(id)
    }

    private func sendMove(_ id: UUID) async -> Bool {
        let sent = try? await turns.run(id) { () -> Bool in
            guard let place = Self.ledger.value.moves[id] else { return true }
            guard await self.isAvailable() else { return false }
            // No row (taken down since): nothing left to move.
            _ = try await self.client.rpc("guestbook_move", ["p_id": id.uuidString, "p_lat": place.latitude, "p_lng": place.longitude],
                                          as: Bool?.self)
            Self.ledger.change { $0.moved(id, to: place) }
            return Self.ledger.value.moves[id] == nil
        }
        return sent ?? false
    }

    /// Sends what earlier failed: deleted photos to take down, and moved pins. Called when the app opens, when the
    /// map opens and while it is open.
    func syncPending() async {
        guard !syncing, Self.ledger.value.isWaiting else { return }
        syncing = true
        defer { syncing = false }
        guard await isAvailable() else { return }
        for id in Self.ledger.value.removals { await finishRemoval(id) }
        for id in Self.ledger.value.moves.keys { _ = await sendMove(id) }
    }

    /// Which of my photos are on the server (an operator may have taken one down, or the account changed).
    func mySharedIDs() async throws -> Set<UUID> {
        _ = try await requireAccount()
        struct Row: Decodable { let id: UUID }
        return Set(try await client.rpc("guestbook_my_shared", [:], as: [Row].self).map(\.id))
    }

    // MARK: A day

    /// My shared photos and my friends' on that day.
    func day(_ date: Date) async throws -> [Pin] {
        _ = try await requireAccount()
        return try await client.rpc("guestbook_day", ["p_day": Self.dayKey(date)], as: [Pin].self)
    }

    /// Days (yyyy-MM-dd) in the last two months that have shared photos to see, for the date arrows.
    func recentDays(until today: Date) async throws -> Set<String> {
        _ = try await requireAccount()
        let from = Calendar.current.date(byAdding: .day, value: -61, to: today) ?? today
        struct Row: Decodable { let day: String }
        let rows = try await client.rpc("guestbook_days", ["p_from": Self.dayKey(from), "p_to": Self.dayKey(today)], as: [Row].self)
        return Set(rows.map(\.day))
    }

    /// A shared photo's picture (mine or a friend's), kept for a while.
    func image(_ path: String) async -> UIImage? {
        if let image = images[path] { return image }
        guard let data = try? await client.download(bucket: Self.bucket, path: path),
              let image = UIImage(data: data) else { return nil }
        images[path] = image
        imageOrder.append(path)
        if imageOrder.count > 40 { images[imageOrder.removeFirst()] = nil }
        return image
    }

    private func forget(_ path: String) {
        images[path] = nil
        imageOrder.removeAll { $0 == path }
    }

    // MARK: Reactions and comments

    func reactions(_ photo: UUID) async throws -> [Reaction] {
        try await client.rpc("guestbook_photo_reactions", ["p_id": photo.uuidString], as: [Reaction].self)
    }

    func react(_ photo: UUID, _ emoji: String, on: Bool) async throws {
        try await friendly {
            let kept = try await client.rpc("guestbook_react", ["p_id": photo.uuidString, "p_emoji": emoji, "p_on": on], as: Bool.self)
            guard kept else { throw SCOOError.message("이 사진은 이제 볼 수 없어요.") }
        }
    }

    func comments(_ photo: UUID) async throws -> [Comment] {
        try await client.rpc("guestbook_photo_comments", ["p_id": photo.uuidString], as: [Comment].self)
    }

    func comment(_ photo: UUID, _ body: String) async throws {
        let line = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        try await friendly {
            _ = try await client.rpc("guestbook_comment", ["p_id": photo.uuidString, "p_body": String(line.prefix(200))],
                                     as: Int64.self)
        }
    }

    func deleteComment(_ id: Int64) async throws {
        _ = try await client.rpc("guestbook_delete_comment", ["p_id": id], as: Bool?.self)
    }

    /// Reports a friend's photo (comment nil) or a comment on a photo; `block` also blocks them.
    func report(photo: UUID, comment: Int64?, reason: String, block: Bool) async throws {
        var params: [String: Any] = ["p_photo": photo.uuidString, "p_reason": reason, "p_block": block]
        params["p_comment"] = comment.map { $0 as Any } ?? NSNull()
        _ = try await client.rpc("guestbook_report", params, as: Bool.self)
    }

    // MARK: Helpers

    /// Server refusals in the guestbook's own words.
    private func friendly(_ work: () async throws -> Void) async throws {
        do { try await work() }
        catch SupabaseClient.ServerError.http(_, let body) where body.contains("slow down") {
            throw SCOOError.message("댓글을 너무 빨리 남기고 있어요. 잠시 뒤에 남겨 주세요.")
        } catch SupabaseClient.ServerError.http(_, let body) where body.contains("not friends") {
            throw SCOOError.message("이 사진은 이제 볼 수 없어요.")
        } catch SupabaseClient.ServerError.http(_, let body) where body.contains("photo limit reached") {
            throw SCOOError.message("지도 방명록에는 하루 50장까지 올릴 수 있어요.")
        } catch SupabaseClient.ServerError.http(_, let body) where body.contains("taken down") {
            throw SCOOError.message("운영 규칙에 어긋나 내려간 사진이라 다시 올릴 수 없어요.")
        } catch SupabaseClient.ServerError.http(_, let body) where body.contains("not yours") {
            throw SCOOError.message("이 사진은 친구 공개로 올릴 수 없어요.")
        }
    }

    /// Shrunk to 1600 px and re-encoded, which also drops the GPS and other metadata from the file.
    nonisolated static func prepare(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: 0.8)
    }
}

// MARK: - Keeping the phone and the server the same

/// What the server still has to hear about my guestbook photos. Kept on disk, so closing the app loses nothing.
struct GuestbookLedger: Codable, Equatable {
    /// Photos sent to the server at least once and not known to be gone from it (the answer may have been lost).
    var shareTried: Set<UUID> = []
    /// Photos deleted from the album that must leave the server.
    var removals: Set<UUID> = []
    /// Pins moved on this phone but not yet on the server: the last place of each.
    var moves: [UUID: PhotoLocation] = [:]

    var isWaiting: Bool { !removals.isEmpty || !moves.isEmpty }

    /// The server has no such photo any more.
    mutating func takenDown(_ id: UUID) {
        shareTried.remove(id)
        moves[id] = nil
    }

    /// The server has this place. A newer one, picked while this was on its way, stays to be sent.
    mutating func moved(_ id: UUID, to place: PhotoLocation) {
        if moves[id] == place { moves[id] = nil }
    }
}

/// The ledger in UserDefaults.
final class GuestbookLedgerFile: @unchecked Sendable {
    private static let key = "guestbookLedger"
    /// Older versions kept only the photos to take down.
    private static let oldKey = "guestbookPendingUnshares"
    private let defaults: UserDefaults
    private let lock = NSLock()
    private var ledger: GuestbookLedger

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode(GuestbookLedger.self, from: data) {
            ledger = saved
        } else {
            ledger = GuestbookLedger(removals: Set((defaults.stringArray(forKey: Self.oldKey) ?? []).compactMap(UUID.init(uuidString:))))
        }
    }

    var value: GuestbookLedger {
        lock.lock()
        defer { lock.unlock() }
        return ledger
    }

    func change(_ edit: (inout GuestbookLedger) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var next = ledger
        edit(&next)
        guard next != ledger, let data = try? JSONEncoder().encode(next) else { return }
        ledger = next
        defaults.set(data, forKey: Self.key)
        defaults.removeObject(forKey: Self.oldKey)
    }
}

/// Runs the work for one photo one after another, in the order asked; different photos do not wait for each other.
actor PhotoTurns {
    private var last: [UUID: (turn: Int, task: Task<Void, Never>)] = [:]
    private var count = 0

    func run<T: Sendable>(_ id: UUID, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let before = last[id]?.task
        let mine = Task { () async throws -> T in
            await before?.value
            return try await work()
        }
        count += 1
        let turn = count
        last[id] = (turn, Task { _ = await mine.result })
        defer { if last[id]?.turn == turn { last[id] = nil } }
        return try await mine.value
    }
}

/// The reactions under a photo: what the server last said, with the taps it has not answered yet on top.
struct ReactionBoard: Equatable {
    struct Tap: Equatable {
        let emoji: String
        var on: Bool
    }

    private(set) var server: [Guestbook.Reaction] = []
    private(set) var waiting: [Tap] = []
    /// Goes up with every change, so a list asked for before a tap does not undo it.
    private(set) var revision = 0

    var shown: [Guestbook.Reaction] { waiting.reduce(server, Self.applying) }
    /// The next tap to send.
    var next: Tap? { waiting.first }

    mutating func tap(_ emoji: String) {
        let on = !(shown.first { $0.emoji == emoji }?.mine ?? false)
        if let index = waiting.firstIndex(where: { $0.emoji == emoji }) { waiting[index].on = on }
        else { waiting.append(Tap(emoji: emoji, on: on)) }
        revision += 1
    }

    /// The server took it. If the user has changed their mind since, that choice still waits.
    mutating func sent(_ tap: Tap) {
        server = Self.applying(server, tap)
        waiting.removeAll { $0 == tap }
        revision += 1
    }

    /// Not saved: back to what the server last said, unless the user has changed their mind since.
    mutating func failed(_ tap: Tap) {
        waiting.removeAll { $0 == tap }
        revision += 1
    }

    /// A fresh list from the server. `asked`: the revision when it was requested.
    mutating func refresh(_ list: [Guestbook.Reaction], asked: Int? = nil) {
        guard asked == nil || asked == revision else { return }
        server = list
        waiting.removeAll { tap in (list.first { $0.emoji == tap.emoji }?.mine ?? false) == tap.on }
        revision += 1
    }

    mutating func clear() {
        server = []
        waiting = []
        revision += 1
    }

    private static func applying(_ list: [Guestbook.Reaction], _ tap: Tap) -> [Guestbook.Reaction] {
        var list = list
        guard let index = list.firstIndex(where: { $0.emoji == tap.emoji }) else {
            return tap.on ? list + [.init(emoji: tap.emoji, count: 1, mine: true)] : list
        }
        let old = list[index]
        guard old.mine != tap.on else { return list }
        let count = old.count + (tap.on ? 1 : -1)
        if count > 0 { list[index] = .init(emoji: tap.emoji, count: count, mine: tap.on) } else { list.remove(at: index) }
        return list
    }
}

/// Sends the reaction taps of one photo one at a time and keeps the board true to the server.
@MainActor
final class ReactionDesk: ObservableObject {
    @Published private(set) var board = ReactionBoard()
    @Published private(set) var problem: String?
    private var working = false

    func load(_ photo: UUID) async throws {
        let asked = board.revision
        let list = try await Guestbook.shared.reactions(photo)
        board.refresh(list, asked: asked)
    }

    func clear() { board.clear(); problem = nil }

    func tap(_ emoji: String, on photo: UUID) {
        problem = nil
        board.tap(emoji)
        guard !working else { return }
        working = true
        Task {
            while let tap = board.next {
                do {
                    try await Guestbook.shared.react(photo, tap.emoji, on: tap.on)
                    board.sent(tap)
                } catch {
                    board.failed(tap)
                    problem = "반응을 저장하지 못했어요. \(error.localizedDescription)"
                }
                // The true counts; when they cannot be read either, the last known ones stay.
                if let list = try? await Guestbook.shared.reactions(photo) { board.refresh(list) }
            }
            working = false
        }
    }
}
