import SwiftUI
import MapKit

/// The map guestbook: today's photos that remember where they were taken become small round pins. It starts empty
/// every day (at local midnight); older photos stay in the album, only the map is cleared.
/// Friends who share show up too, as small 3D figures doing what their Apple Watch says they are doing (or what they
/// picked by hand without a watch), rounded to about 100 m and only to friends.
struct PlaceMapScreen: View {
    @EnvironmentObject private var garden: GardenStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var friendMap = FriendMap()
    @ObservedObject private var share = ActivityShare.shared
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: PhotoRecord?
    /// The friend shown in 3D 지도, and where the map camera was when they were tapped.
    @State private var map3DFriend: FriendMap.Friend?
    @State private var map3DCamera: MapCamera?
    @State private var map3DPhotos: [Map3DScene.PhotoCard] = []
    @State private var map3DSource: Map3DScene.PhotoSource?
    /// The pin tap whose photo cards are being made (only the latest tap opens the 3D 지도).
    @State private var opening: UUID?
    /// A short message in the bottom panel ("…님이 상태 공유를 끝냈어요").
    @State private var notice: String?
    /// The map camera, read every frame by the friend pins only (so the rest of this screen is not redrawn).
    @StateObject private var aim = MapAim()
    /// Today's photos with a place, worked out when the photos or the day change rather than on every redraw.
    @State private var pinned: [Pin] = []
    /// Moves the pins to the new day at midnight while the map stays open.
    @State private var midnight: Task<Void, Never>?
    @State private var showsRecordings = false
    @State private var asksSpan = false

    private struct Pin: Identifiable {
        let photo: PhotoRecord
        let coordinate: CLLocationCoordinate2D
        var id: UUID { photo.id }
    }

    private func pinPhotos(now: Date = Date()) {
        let calendar = Calendar.current
        pinned = garden.snapshot.photos.compactMap { photo in
            guard calendar.isDate(photo.date, inSameDayAs: now), let place = photo.location else { return nil }
            return Pin(photo: photo, coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude))
        }
    }

    /// Clears the pins when the day changes, then waits for the next midnight.
    private func waitForMidnight() {
        midnight?.cancel()
        midnight = Task {
            let calendar = Calendar.current
            guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) else { return }
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow + 1)))
            guard !Task.isCancelled else { return }
            pinPhotos()
            waitForMidnight()
        }
    }

    var body: some View {
        NavigationStack {
            Map(position: $position) {
                ForEach(pinned) { pin in
                    Annotation(pin.photo.date.formatted(date: .abbreviated, time: .omitted), coordinate: pin.coordinate) {
                        Button { selected = pin.photo } label: {
                            PhotoThumbnail(url: garden.fileURL(for: pin.photo))
                                .frame(width: 44, height: 44)
                                .clipShape(Circle())
                                .overlay { Circle().stroke(.white, lineWidth: 2.5) }
                                .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(pin.photo.date.formatted(date: .long, time: .shortened))에 찍은 사진")
                    }
                }
                ForEach(Array(friendMap.friends.enumerated()), id: \.element.id) { index, friend in
                    Annotation(friend.name, coordinate: friend.coordinate, anchor: .bottom) {
                        AimedFriendPin(friend: friend, in3D: index < FriendPin.limit3D, aim: aim) {
                            openMap3D(friend)
                        }
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
            .mapControls {
                MapCompass()
                MapPitchToggle()
            }
            // The 3D figures turn and tilt with the map. Only `AimedFriendPin` observes `aim`.
            .onMapCameraChange(frequency: .continuous) { context in
                aim.follow(context.camera)
            }
            .safeAreaInset(edge: .bottom) { bottomPanel }
            .navigationTitle("지도 방명록")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button { showsRecordings = true } label: { Label("워치 녹화 파일", systemImage: "waveform.path.ecg") }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("더 보기")
                }
                ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } }
            }
            .sheet(item: $selected) { photo in PhotoDetail(photo: photo).environmentObject(garden) }
            .sheet(isPresented: $showsRecordings) { RecordingsSheet() }
            .confirmationDialog("얼마 동안 공유할까요?", isPresented: $asksSpan, titleVisibility: .visible) {
                ForEach(ActivityShare.Span.allCases, id: \.self) { span in
                    Button(span.title) { share.setOn(true, for: span) }
                }
            } message: {
                Text("워치가 알아본 상태(또는 직접 고른 상태)와 100m 단위 위치를 친구에게만 보여 줘요. 끝나면 서버에서 지워요.")
            }
        }
        .tint(Palette.moss)
        .overlay {
            if let friend = map3DFriend, let camera = map3DCamera {
                Map3DView(friend: friend, camera: camera, photos: map3DPhotos, photoSource: map3DSource) {
                    closeMap3D()
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            pinPhotos()
            waitForMidnight()
            friendMap.start()
            share.expireIfNeeded()
        }
        .onDisappear {
            friendMap.stop()
            midnight?.cancel()
            midnight = nil
            opening = nil
        }
        .onChange(of: friendMap.refreshes) { _, _ in friendsRefreshed() }
        .onChange(of: garden.snapshot.photos.count) { _, _ in pinPhotos() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // The day may have changed while the app was away (a sleeping task can wake late).
                pinPhotos()
                waitForMidnight()
                share.expireIfNeeded()
                friendMap.start()
            } else {
                friendMap.stop()
            }
        }
        .animation(.easeInOut(duration: 1.2), value: friendMap.friends)
    }

    private var bottomPanel: some View {
        VStack(spacing: 8) {
            Toggle(isOn: Binding(get: { share.isOn }, set: { on in if on { asksSpan = true } else { share.setOn(false) } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("내 상태 공유").font(.subheadline.weight(.semibold))
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(myLine(now: context.date)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            TimelineView(.periodic(from: .now, by: 30)) { context in
                if share.watchIsActive(now: context.date) {
                    Label("워치가 상태를 알아서 바꿔요", systemImage: "applewatch")
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    statePicker
                }
            }
            if let notice {
                Text(notice).font(.caption.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let problem = share.problem ?? friendMap.problem {
                Text(problem).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(summary).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    /// No watch sending: the user picks what they are doing. Picking while sharing is off asks for how long.
    private var statePicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(FriendActivity.pickable, id: \.self) { activity in
                        let chosen = share.mineManual && share.mine == activity
                        Button {
                            share.pick(activity)
                            if !share.isOn { asksSpan = true }
                        } label: {
                            Text("\(activity.emoji) \(activity.short)")
                                .font(.caption.weight(chosen ? .semibold : .regular))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(chosen ? Palette.moss.opacity(0.25) : Color.primary.opacity(0.06), in: Capsule())
                                .overlay { if chosen { Capsule().stroke(Palette.moss, lineWidth: 1) } }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(activity.title)
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
            }
            Text("워치가 없으면 지금 상태를 직접 골라요. 고른 상태는 2시간 동안 보여요.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func myLine(now: Date) -> String {
        let until = share.until.map { " · \($0.formatted(date: .omitted, time: .shortened))까지" } ?? ""
        if let mine = share.mine {
            let how = share.mineManual ? " · 직접 고름" : ""
            return "\(mine.emoji) \(mine.caption(detail: share.mineDetail, since: share.mineSince, now: now))\(how)" + (share.isOn ? " · 친구에게 보여요" + until : " · 나만 보여요")
        }
        return share.isOn
            ? "워치 스쿠의 ‘내 상태’에서 공유를 켜거나, 아래에서 지금 상태를 골라 주세요. 위치는 100m 단위로만."
            : "켜면 워치가 알아본 상태(또는 직접 고른 상태)와 100m 단위 위치를 친구에게만 보여 줘요."
    }

    /// Lands in 3D 지도 from wherever the map camera is now (or from above the friend before the map has moved).
    /// The photo cards are made once here, off the main thread, not on every redraw while the mode is open.
    /// Each tap gets its own token: when two pins are tapped quickly, only the last tap opens, whichever
    /// finishes loading first.
    private func openMap3D(_ friend: FriendMap.Friend) {
        guard map3DFriend == nil else { return }
        let token = UUID()
        opening = token
        let camera = aim.camera ?? MapCamera(centerCoordinate: friend.coordinate, distance: 1_500, heading: 0, pitch: 0)
        let all = pinned.map { (garden.fileURL(for: $0.photo), GeoPoint(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)) }
        let origin = GeoPoint(latitude: friend.latitude, longitude: friend.longitude)
        Task {
            let cards = await Self.cards(near: origin, from: all)
            guard opening == token else { return }
            opening = nil
            map3DPhotos = cards
            map3DCamera = camera
            map3DSource = { point in await Self.cards(near: point, from: all) }
            withAnimation(.easeIn(duration: 0.35)) { map3DFriend = friend }
        }
    }

    private func closeMap3D() {
        opening = nil
        withAnimation(.easeOut(duration: 0.3)) { map3DFriend = nil }
    }

    /// After a successful load: keep the 3D 지도's friend current, or close it when they stopped sharing.
    private func friendsRefreshed() {
        guard let shown = map3DFriend else { return }
        if let latest = friendMap.friends.first(where: { $0.id == shown.id }) {
            map3DFriend = latest
        } else {
            closeMap3D()
            show(notice: "\(shown.name)님이 상태 공유를 끝냈어요.")
        }
    }

    private func show(notice text: String) {
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(5))
            if notice == text { notice = nil }
        }
    }

    /// Cards for my guestbook photos within the scene's 300 m of `origin`, nearest first, made off the main thread.
    private static func cards(near origin: GeoPoint, from all: [(URL, GeoPoint)]) async -> [Map3DScene.PhotoCard] {
        let nearby = all.map { url, point -> (URL, GeoPoint, Double) in
            let p = LocalFrame.project(point, origin: origin)
            return (url, point, (p.x * p.x + p.y * p.y).squareRoot())
        }
        .filter { $0.2 <= CityTiles.radius }
        .sorted { $0.2 < $1.2 }
        .prefix(6)
        .map { ($0.0, $0.1) }
        return await Task.detached(priority: .userInitiated) { Self.photoCards(Array(nearby)) }.value
    }

    /// Small enough for a texture (384 px on the long side).
    private nonisolated static func photoCards(_ photos: [(URL, GeoPoint)]) -> [Map3DScene.PhotoCard] {
        photos.compactMap { url, point in
            guard let image = UIImage(contentsOfFile: url.path) else { return nil }
            let scale = 384 / max(image.size.width, image.size.height, 1)
            let small = image.preparingThumbnail(of: CGSize(width: image.size.width * scale, height: image.size.height * scale)) ?? image
            return Map3DScene.PhotoCard(image: small, coordinate: point)
        }
    }

    private var summary: String {
        let photos = pinned.isEmpty ? "오늘 사진을 찍으면 그 자리에 작은 핀이 남아요. 지도는 매일 새로 시작해요." : "오늘 다녀간 곳 \(pinned.count)군데"
        return friendMap.friends.isEmpty ? photos : "\(photos) · 친구 \(friendMap.friends.count)명"
    }
}

/// Where the map camera is. Published only when heading, pitch or zoom moves enough to matter (not on a plain
/// pan), and read only by `AimedFriendPin`; `camera` is kept for 3D 지도 without publishing.
@MainActor
final class MapAim: ObservableObject {
    @Published private(set) var heading: Double = 0
    @Published private(set) var pitch: Double = 0
    /// The friend pins' side in points: bigger as the map zooms in (`AvatarFraming.pinSide`).
    @Published private(set) var pinSide: Double = 84
    private(set) var camera: MapCamera?

    func follow(_ camera: MapCamera) {
        self.camera = camera
        if abs(camera.heading - heading) > 0.5 { heading = camera.heading }
        if abs(camera.pitch - pitch) > 0.5 { pitch = camera.pitch }
        let side = AvatarFraming.pinSide(mapDistance: camera.distance)
        if abs(side - pinSide) > 3 { pinSide = side }
    }
}

/// A friend pin that follows the map camera by itself.
struct AimedFriendPin: View {
    let friend: FriendMap.Friend
    let in3D: Bool
    @ObservedObject var aim: MapAim
    let action: () -> Void

    var body: some View {
        FriendPin(friend: friend, in3D: in3D, heading: aim.heading, pitch: aim.pitch, side: aim.pinSide, action: action)
    }
}

/// A friend on the map: a small 3D figure (or, past the first few, the state's emoji) over a caption.
struct FriendPin: View {
    /// RealityKit views cost memory and GPU time each; past this many friends the rest are emoji.
    static let limit3D = 6

    let friend: FriendMap.Friend
    let in3D: Bool
    let heading: Double
    let pitch: Double
    /// Side of the 3D figure's square, points (grows when the map zooms in).
    var side: Double = 84
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if in3D {
                    FriendAvatar3D(activity: friend.activity, seed: friend.id, heading: heading, pitch: pitch)
                        .frame(width: side, height: side)
                        .animation(.easeOut(duration: 0.25), value: side)
                } else {
                    Text(friend.activity?.emoji ?? "📍")
                        .font(.system(size: 26))
                        .frame(width: 44, height: 44)
                        .background(.white, in: Circle())
                        .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
                }
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text("\(friend.name) · \(friend.caption(now: context.date))")
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(friend.name), \(friend.caption(now: Date()))")
    }
}

/// The watch's labeled recordings (week 2), to send to a Mac for `tools/activity` and Create ML.
struct RecordingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var files: [URL] = []

    var body: some View {
        NavigationStack {
            List {
                if files.isEmpty {
                    Text("워치 스쿠 › 내 상태 › 녹화 모드에서 자세마다 10분씩 녹화하면 여기로 와요.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Section {
                        ShareLink(items: files) { Label("모두 보내기 (\(files.count)개)", systemImage: "square.and.arrow.up") }
                    } footer: {
                        Text("AirDrop으로 Mac에 보내 tools/activity로 정확도를 재고 Create ML로 학습해요. 서버로는 보내지 않아요.")
                    }
                }
                ForEach(files, id: \.self) { file in
                    let about = SensorRecordings.describe(file)
                    ShareLink(item: file) {
                        VStack(alignment: .leading) {
                            Text("\(about.label?.emoji ?? "📄") \(about.label?.short ?? file.lastPathComponent)")
                            if let date = about.date {
                                Text(date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    offsets.map { files[$0] }.forEach(SensorRecordings.delete)
                    files = SensorRecordings.all()
                }
            }
            .navigationTitle("워치 녹화 파일")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } } }
            .onAppear { files = SensorRecordings.all() }
        }
    }
}
