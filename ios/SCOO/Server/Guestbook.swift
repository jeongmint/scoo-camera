import Foundation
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
        let me = try await requireAccount()
        guard let original = try? Data(contentsOf: file), let jpeg = Self.prepare(original) else {
            throw SCOOError.message("사진 파일을 읽지 못했어요.")
        }
        let path = "\(me)/\(photo.id.uuidString.lowercased()).jpg"
        try await friendly {
            try await client.upload(bucket: Self.bucket, path: path, data: jpeg, contentType: "image/jpeg", replace: true)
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
        guard await isAvailable() else { return }
        let path = try await client.rpc("guestbook_unshare", ["p_id": id.uuidString], as: String?.self)
        if let path {
            forget(path)
            // If this fails the daily sweep deletes the file (no row points at it any more).
            try? await client.remove(bucket: Self.bucket, path: path)
        }
    }

    /// For a photo deleted from the album: takes it off the server, or, if that fails (offline), remembers it and
    /// tries again the next time the map opens (`retryPendingUnshares`), so it never stays on friends' maps.
    func unshareDeleted(_ id: UUID) async {
        do { try await unshare(id) }
        catch { Self.pending.insert(id.uuidString) }
    }

    /// Unshares photos whose earlier unshare failed.
    func retryPendingUnshares() async {
        for text in Self.pending {
            guard let id = UUID(uuidString: text) else { Self.pending.remove(text); continue }
            if (try? await unshare(id)) != nil { Self.pending.remove(text) }
        }
    }

    private static var pending: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "guestbookPendingUnshares") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "guestbookPendingUnshares") }
    }

    func move(_ id: UUID, to place: PhotoLocation) async throws {
        guard await isAvailable() else { return }
        _ = try await client.rpc("guestbook_move", ["p_id": id.uuidString, "p_lat": place.latitude, "p_lng": place.longitude],
                                 as: Bool?.self)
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
            _ = try await client.rpc("guestbook_react", ["p_id": photo.uuidString, "p_emoji": emoji, "p_on": on], as: Bool.self)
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
