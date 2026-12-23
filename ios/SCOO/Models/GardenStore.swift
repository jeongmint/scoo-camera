import Foundation
import Combine

actor PhotoRepository {
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SCOO", isDirectory: true)
    private var snapshot: GardenSnapshot?

    func load() throws -> GardenSnapshot {
        if let snapshot { return snapshot }
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        let url = Self.directory.appendingPathComponent("garden.json")
        let value: GardenSnapshot
        if FileManager.default.fileExists(atPath: url.path) {
            // Preserve an unreadable index rather than replacing it with an empty garden.
            value = try JSONDecoder().decode(GardenSnapshot.self, from: Data(contentsOf: url))
        } else {
            value = GardenSnapshot()
        }
        snapshot = value
        return value
    }

    private func persist(_ next: GardenSnapshot) throws {
        let data = try JSONEncoder().encode(next)
        try data.write(to: Self.directory.appendingPathComponent("garden.json"), options: .atomic)
        snapshot = next
    }

    /// `extra` is bonus EXP on top of the usual reward (e.g. 오늘의 미션).
    /// `video` is a finished clip to keep with this moment; it is moved into the garden folder.
    /// `friend`: the floating character that gets this EXP; nil = the first friend (see `Floater.current`).
    func add(_ processed: ProcessedPhoto, filter: FilmLook, mode: CaptureMode, location: PhotoLocation? = nil, extra: Int = 0,
             video: URL? = nil, friend: String? = nil, takenAt: Date? = nil) throws -> GardenSnapshot {
        var next = try load()
        let id = UUID()
        let filename = "\(id.uuidString).jpg"
        let videoFilename = video.map { _ in "\(id.uuidString).mov" }
        let gain = GrowthRules.reward(isFood: processed.isFood, bonus: processed.bonus) + max(0, extra)
        let photo = PhotoRecord(id: id, date: Date(), filename: filename, filter: filter.rawValue,
                                isFood: processed.isFood, mode: mode, experience: gain,
                                bonus: processed.bonus, classificationNote: processed.classificationNote, location: location,
                                videoFilename: videoFilename, friend: friend, takenAt: takenAt)
        let url = Self.directory.appendingPathComponent(filename)
        try processed.jpeg.write(to: url, options: .atomic)
        if let video, let videoFilename {
            do { try FileManager.default.moveItem(at: video, to: Self.directory.appendingPathComponent(videoFilename)) }
            catch { try? FileManager.default.removeItem(at: url); throw error }
        }
        next.photos.insert(photo, at: 0)
        if friend == nil { next.experience += gain }
        next.moments += 1
        do { try persist(next) }
        catch {
            try? FileManager.default.removeItem(at: url)
            if let videoFilename { try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent(videoFilename)) }
            throw error
        }
        return next
    }

    func rename(_ name: String) throws -> GardenSnapshot {
        var next = try load()
        next.name = try NameFilter.accept(name).get()
        try persist(next)
        return next
    }

    /// Changes one photo's record (its place on the map, 친구 공개). Nil when the photo is gone.
    func update(_ id: UUID, _ change: (inout PhotoRecord) -> Void) throws -> GardenSnapshot? {
        var next = try load()
        guard let index = next.photos.firstIndex(where: { $0.id == id }) else { return nil }
        change(&next.photos[index])
        try persist(next)
        return next
    }

    func delete(_ photo: PhotoRecord) throws -> GardenSnapshot {
        var next = try load()
        next.photos.removeAll { $0.id == photo.id }
        // The metadata commits before file removal. Orphan cleanup is safe on a later load.
        try persist(next)
        try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent(photo.filename))
        if let video = photo.videoFilename { try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent(video)) }
        return next
    }
}

@MainActor
final class GardenStore: ObservableObject {
    @Published private(set) var snapshot = GardenSnapshot()
    /// When 친구 공개 was last changed on this phone (`reconcileShared` skips server lists older than that).
    private var lastShareChange: Date?
    /// Photos being turned to 친구 공개 right now (their record still says 나만 보기).
    private var sharing: [UUID: Int] = [:]
    @Published private(set) var ready = false
    @Published var message: String?
    private let repository = PhotoRepository()

    var growth: Growth { GrowthRules.growth(for: snapshot.experience) }
    var day: Int { max(1, Calendar.current.dateComponents([.day], from: snapshot.birthday, to: Date()).day.map { $0 + 1 } ?? 1) }

    func load() async {
        do {
            snapshot = try await repository.load(); ready = true; WidgetBridge.publish(snapshot)
            Task { await Guestbook.shared.syncPending() }
        } catch { message = "기록을 읽지 못했어요. 기존 데이터는 보존했어요. \(error.localizedDescription)" }
    }

    @discardableResult
    /// `friend`: the floating one's tag (a species id or a baby tag, see `Floater`); its own EXP grows.
    /// nil, or one that has left = the first friend. Returns the EXP gained.
    func add(_ photo: ProcessedPhoto, filter: FilmLook, mode: CaptureMode, location: PhotoLocation? = nil, extra: Int = 0,
             video: URL? = nil, friend: String? = nil, takenAt: Date? = nil) async throws -> Int {
        let babies = BreedStore.shared
        let grower = Floater.current(friend ?? "", babies: babies.breeds)
        let moments = snapshot.moments
        snapshot = try await repository.add(photo, filter: filter, mode: mode, location: location, extra: extra, video: video,
                                            friend: grower?.tag, takenAt: takenAt)
        let gain = snapshot.photos.first?.experience ?? 0
        switch grower {
        case .friend(let friend): FriendStore.shared.gain(gain, id: friend.id)
        case .baby(let baby): babies.gain(gain, id: baby.id, moments: moments)
        case nil: break
        }
        // Everyone else who lives together grows a little too (`FriendGrowth.sharePercent`).
        if grower != nil {
            let share = FriendGrowth.share(of: gain)
            FriendStore.shared.share(share, exceptID: grower?.friend?.id)
            babies.share(share, except: grower?.baby?.id, moments: moments)
        }
        WidgetBridge.publish(snapshot)
        return gain
    }

    /// EXP from something other than a photo (걷기·대화·쓰다듬기, `DailyActivity`): the floating one gets it,
    /// everyone else their share, like a photo. Returns who got it: nil before the first friend, or when the
    /// floating one's record could not be saved (then nobody got anything, and the caller keeps the EXP owed).
    @discardableResult
    func reward(_ exp: Int, floating raw: String) -> Floater? {
        guard exp > 0, let grower = Floater.current(raw, babies: BreedStore.shared.breeds) else { return nil }
        let moments = snapshot.moments
        let saved: Bool
        switch grower {
        case .friend(let friend): saved = FriendStore.shared.absorb(exp, id: friend.id)
        case .baby(let baby): saved = BreedStore.shared.absorb(exp, id: baby.id, moments: moments)
        }
        guard saved else { return nil }
        let share = FriendGrowth.share(of: exp)
        FriendStore.shared.share(share, exceptID: grower.friend?.id)
        BreedStore.shared.share(share, except: grower.baby?.id, moments: moments)
        WidgetBridge.refresh()
        return grower
    }

    func rename(_ name: String) async {
        do { snapshot = try await repository.rename(name); WidgetBridge.publish(snapshot) }
        catch { message = error.localizedDescription }
    }

    func delete(_ photo: PhotoRecord) async {
        // A photo shared in the map guestbook leaves friends' maps with it, also when it is still being uploaded.
        // Written down before the album forgets it, so it is not lost when the app closes.
        let listed = await Guestbook.shared.planRemoval(photo.id, shared: maybeShared(photo.id) || photo.isShared)
        do {
            snapshot = try await repository.delete(photo)
            WidgetBridge.publish(snapshot)
            if listed { Task { await Guestbook.shared.finishRemoval(photo.id) } }
        } catch {
            if listed { await Guestbook.shared.cancelRemoval(photo.id) }
            message = error.localizedDescription
        }
    }

    private func maybeShared(_ id: UUID) -> Bool {
        sharing[id] != nil || snapshot.photos.first { $0.id == id }?.isShared == true
    }

    /// Moves a photo's pin on the map guestbook (and on friends' maps, rounded, when it is shared).
    /// False when it moved here but friends still see the old place: it is sent again later (`Guestbook.syncPending`).
    func move(_ photo: PhotoRecord, to place: PhotoLocation) async -> Bool {
        do {
            guard let next = try await repository.update(photo.id, { $0.location = place }) else { return true }
            snapshot = next
            return await Guestbook.shared.move(photo.id, to: place, shared: maybeShared(photo.id))
        } catch { message = error.localizedDescription; return true }
    }

    /// Photos the server no longer lists (an operator took one down, or this phone uses another account now)
    /// go back to 나만 보기. One that it does list, though this phone never got the answer to its upload, is 친구 공개.
    /// `asked`: when the server list was requested. A photo shared or unshared since then is left alone (the list
    /// may predate it).
    func reconcileShared(_ onServer: Set<UUID>, asked: Date) async {
        guard lastShareChange.map({ $0 < asked }) ?? true else { return }
        let gone = snapshot.photos.filter { $0.isShared && !onServer.contains($0.id) }
        for photo in gone {
            if let next = try? await repository.update(photo.id, { $0.shared = nil }) { snapshot = next }
        }
        for photo in snapshot.photos where !photo.isShared && onServer.contains(photo.id) {
            if let next = try? await repository.update(photo.id, { $0.shared = true }) { snapshot = next }
        }
    }

    /// 친구 공개 (uploads the photo, its day and its place rounded to about 100 m) or 나만 보기 (takes it off the server).
    func setShared(_ photo: PhotoRecord, _ shared: Bool) async throws {
        lastShareChange = Date()
        defer { lastShareChange = Date() }
        if shared {
            sharing[photo.id, default: 0] += 1
            defer { sharing[photo.id] = sharing[photo.id].flatMap { $0 > 1 ? $0 - 1 : nil } }
            guard let place = photo.location else { throw SCOOError.message("자리가 있는 사진만 지도 방명록에 올릴 수 있어요.") }
            try await Guestbook.shared.share(photo, file: fileURL(for: photo), place: place)
            // Nil when it was deleted meanwhile: `delete` takes it off the server right after this upload.
            if let next = try await repository.update(photo.id, { $0.shared = true }) { snapshot = next }
        } else {
            try await Guestbook.shared.unshare(photo.id)
            if let next = try await repository.update(photo.id, { $0.shared = false }) { snapshot = next }
        }
    }

    func fileURL(for photo: PhotoRecord) -> URL {
        PhotoRepository.directory.appendingPathComponent(photo.filename)
    }

    func videoURL(for photo: PhotoRecord) -> URL? {
        photo.videoFilename.map { PhotoRepository.directory.appendingPathComponent($0) }
    }
}
