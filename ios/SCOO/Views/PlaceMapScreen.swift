import SwiftUI
import MapKit

/// The map guestbook: every photo that remembers where it was taken becomes a small round pin.
/// Friends who share show up too, as small 3D figures doing what their Apple Watch says they are doing
/// (lying · sitting · standing · walking · running · cycling · in a car), rounded to about 100 m and only to friends.
struct PlaceMapScreen: View {
    @EnvironmentObject private var garden: GardenStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var friendMap = FriendMap()
    @ObservedObject private var share = ActivityShare.shared
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: PhotoRecord?
    /// The friend shown in 테슬라 모드, and where the map camera was when they were tapped.
    @State private var teslaFriend: FriendMap.Friend?
    @State private var teslaCamera: MapCamera?
    @State private var mapCamera: MapCamera?
    @State private var heading: Double = 0
    @State private var pitch: Double = 0
    @State private var showsRecordings = false
    @State private var asksSpan = false

    private struct Pin: Identifiable {
        let photo: PhotoRecord
        let coordinate: CLLocationCoordinate2D
        var id: UUID { photo.id }
    }

    private var pinned: [Pin] {
        garden.snapshot.photos.compactMap { photo in
            photo.location.map { Pin(photo: photo, coordinate: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)) }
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
                        FriendPin(friend: friend, in3D: index < FriendPin.limit3D, heading: heading, pitch: pitch) {
                            openTesla(friend)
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
            // The 3D figures turn and tilt with the map.
            .onMapCameraChange(frequency: .continuous) { context in
                heading = context.camera.heading
                pitch = context.camera.pitch
                mapCamera = context.camera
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
                Text("워치가 알아본 상태와 100m 단위 위치를 친구에게만 보여 줘요. 끝나면 서버에서 지워요.")
            }
        }
        .tint(Palette.moss)
        .overlay {
            if let friend = teslaFriend, let camera = teslaCamera {
                TeslaModeView(friend: friendMap.friends.first { $0.id == friend.id } ?? friend, camera: camera,
                              photos: photoCards(near: friend)) {
                    withAnimation(.easeOut(duration: 0.3)) { teslaFriend = nil }
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            friendMap.start()
            share.expireIfNeeded()
        }
        .onDisappear { friendMap.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { friendMap.start() } else { friendMap.stop() }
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

    private func myLine(now: Date) -> String {
        let until = share.until.map { " · \($0.formatted(date: .omitted, time: .shortened))까지" } ?? ""
        if let mine = share.mine {
            return "\(mine.emoji) \(mine.caption(since: share.mineSince, now: now))" + (share.isOn ? " · 친구에게 보여요" + until : " · 나만 보여요")
        }
        return share.isOn
            ? "워치 스쿠에서 ‘지금 상태 공유’를 켜면 친구에게 보여요. 위치는 100m 단위로만."
            : "켜면 워치가 알아본 상태와 100m 단위 위치를 친구에게만 보여 줘요."
    }

    /// Lands in 테슬라 모드 from wherever the map camera is now (or from above the friend before the map has moved).
    private func openTesla(_ friend: FriendMap.Friend) {
        teslaCamera = mapCamera ?? MapCamera(centerCoordinate: friend.coordinate, distance: 1_500, heading: 0, pitch: 0)
        withAnimation(.easeIn(duration: 0.35)) { teslaFriend = friend }
    }

    /// My guestbook photos within the scene's 300 m, nearest first, small enough for a texture.
    private func photoCards(near friend: FriendMap.Friend) -> [TeslaScene.PhotoCard] {
        let origin = GeoPoint(latitude: friend.latitude, longitude: friend.longitude)
        let nearby = pinned.map { pin -> (Pin, Double) in
            let p = LocalFrame.project(GeoPoint(latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude), origin: origin)
            return (pin, (p.x * p.x + p.y * p.y).squareRoot())
        }
        .filter { $0.1 <= CityTiles.radius }
        .sorted { $0.1 < $1.1 }
        .prefix(6)
        return nearby.compactMap { pin, _ in
            guard let image = UIImage(contentsOfFile: garden.fileURL(for: pin.photo).path) else { return nil }
            let scale = 384 / max(image.size.width, image.size.height, 1)
            let small = image.preparingThumbnail(of: CGSize(width: image.size.width * scale, height: image.size.height * scale)) ?? image
            return TeslaScene.PhotoCard(image: small, coordinate: GeoPoint(latitude: pin.coordinate.latitude, longitude: pin.coordinate.longitude))
        }
    }

    private var summary: String {
        let photos = pinned.isEmpty ? "사진을 찍으면 그 자리에 작은 핀이 남아요." : "다녀간 곳 \(pinned.count)군데"
        return friendMap.friends.isEmpty ? photos : "\(photos) · 친구 \(friendMap.friends.count)명"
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if in3D {
                    FriendAvatar3D(activity: friend.activity, seed: friend.id, heading: heading, pitch: pitch)
                        .frame(width: 84, height: 84)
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
                    Text("워치 스쿠 › 지금 상태 공유 › 녹화 모드에서 자세마다 10분씩 녹화하면 여기로 와요.")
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
