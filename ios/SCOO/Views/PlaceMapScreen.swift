import SwiftUI
import MapKit

/// The map guestbook: photos that remember where they were taken become small round pins on their own day. Today is
/// shown first (it starts empty at local midnight); the date arrows go back to earlier days. A photo stays 나만 보기
/// unless its owner turns it to 친구 공개: then friends see it too (placed to about 100 m) and can leave a reaction
/// or one line. Its pin can be moved by hand.
/// Friends who share show up on today's map as small 3D figures doing what their Apple Watch says they are doing
/// (or what they picked by hand without a watch), rounded to about 100 m and only to friends.
/// My own Mori stands where I am on today's map, on this phone only.
struct PlaceMapScreen: View {
    @EnvironmentObject private var garden: GardenStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var friendMap = FriendMap()
    @StateObject private var locator = DistrictLocator()
    /// Who floats on my camera.
    @AppStorage("companion") private var companionRaw = ""
    /// My own Mori on the map; nil without a position.
    @State private var me: FriendMap.Friend?
    @State private var myFix: CLLocation?
    /// When the phone last knew where I am.
    @State private var myFixAt = Date.distantPast
    @State private var locationOff = false
    @ObservedObject private var share = ActivityShare.shared
    @State private var position: MapCameraPosition = .automatic
    /// The day on the map (its start): today unless the date arrows moved it.
    @State private var day = Calendar.current.startOfDay(for: Date())
    /// Whether `day` is today because the user is on today (it moves on at midnight), not a day they stepped to.
    @State private var followsToday = true
    @State private var selected: GuestbookSelection?
    /// My photo whose pin is being moved: the map shows a marker at its center until 여기로 옮기기 or 취소.
    @State private var moving: PhotoRecord?
    /// Where the moving marker's tip is, in the map's coordinate space.
    @State private var moveSpot: CGPoint?
    /// Friends' shared photos on `day`, and mine as the server has them (for their reaction counts).
    @State private var friendPhotos: [Guestbook.Pin] = []
    @State private var myServerPins: [UUID: Guestbook.Pin] = [:]
    /// Days with friends' shared photos (last two months), for the date arrows.
    @State private var serverDays: Set<String> = []
    @State private var guestbookProblem: String?
    /// Only the latest request for a day's photos is shown (closing the map ends them all).
    @State private var dayRequest = 0
    /// Whether the next answer moves the map to friends' photos (a day without mine).
    @State private var framesFriends = false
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
    /// My photos on `day` with a place, worked out when the photos or the day change rather than on every redraw.
    @State private var pinned: [Pin] = []
    /// Moves today's map to the new day at midnight while the map stays open.
    @State private var midnight: Task<Void, Never>?
    @State private var showsRecordings = false
    @State private var asksSpan = false

    private static let mapSpace = "guestbook-map"

    private struct Pin: Identifiable {
        let photo: PhotoRecord
        let coordinate: CLLocationCoordinate2D
        var id: UUID { photo.id }
    }

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    private func pinPhotos() {
        let calendar = Calendar.current
        pinned = garden.snapshot.photos.compactMap { photo in
            guard calendar.isDate(photo.shotDate, inSameDayAs: day), let place = photo.location else { return nil }
            return Pin(photo: photo, coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude))
        }
    }

    /// Back to today when the day changes while today is shown, then waits for the next midnight.
    private func waitForMidnight() {
        midnight?.cancel()
        midnight = Task {
            let calendar = Calendar.current
            guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) else { return }
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow + 1)))
            guard !Task.isCancelled else { return }
            catchUpWithToday()
            waitForMidnight()
        }
    }

    /// The map was on today and the date has changed since: show the new today (an earlier day picked with the
    /// arrows stays).
    private func catchUpWithToday() {
        let today = Calendar.current.startOfDay(for: Date())
        if followsToday && day != today { show(day: today) } else { pinPhotos() }
    }

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                map
                    .safeAreaInset(edge: .top) { topBar }
                    .safeAreaInset(edge: .bottom) {
                        if let moving { movePanel(moving, proxy: proxy) } else { bottomPanel }
                    }
            }
            .navigationTitle("지도 방명록")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Palette.cream, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button { showsRecordings = true } label: { Label("워치 녹화 파일", systemImage: "waveform.path.ecg") }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("더 보기")
                }
                ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } }
            }
            .sheet(item: $selected, onDismiss: { Task { await loadGuestbook() } }) { selection in
                GuestbookPhotoSheet(selection: selection) { photo in startMoving(photo) }
                    .environmentObject(garden)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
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
        .task { await openGuestbook() }
        .task(id: scenePhase == .active && isToday) {
            guard scenePhase == .active, isToday else { return }
            await followMe()
        }
        .onChange(of: myState) { _, _ in updateMe() }
        .onDisappear {
            friendMap.stop()
            midnight?.cancel()
            midnight = nil
            opening = nil
            dayRequest += 1
        }
        .onChange(of: friendMap.refreshes) { _, _ in
            friendsRefreshed()
            // The server just answered: a good moment for what could not be sent before.
            Task { await Guestbook.shared.syncPending() }
        }
        .onChange(of: garden.snapshot.photos) { _, _ in pinPhotos() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // The day may have changed while the app was away (a sleeping task can wake late).
                catchUpWithToday()
                waitForMidnight()
                share.expireIfNeeded()
                friendMap.start()
                Task {
                    await Guestbook.shared.syncPending()
                    await loadGuestbook()
                }
            } else {
                friendMap.stop()
            }
        }
        .animation(.easeInOut(duration: 1.2), value: friendMap.friends)
    }

    // MARK: Map

    private var map: some View {
        Map(position: $position) {
            ForEach(pinned.filter { $0.id != moving?.id }) { pin in
                Annotation("", coordinate: pin.coordinate, anchor: .bottom) {
                    GuestbookPhotoPin(label: pin.photo.shotDate.formatted(date: .omitted, time: .shortened),
                                      hearts: myServerPins[pin.id]?.reactions ?? 0,
                                      ringed: pin.photo.isShared) {
                        selected = .mine(pin.photo.id)
                    } thumbnail: {
                        PhotoThumbnail(url: garden.fileURL(for: pin.photo), maxPixel: 160)
                    }
                    .accessibilityLabel("\(pin.photo.shotDate.formatted(date: .long, time: .shortened))에 찍은 내 사진")
                }
                .annotationTitles(.hidden)
            }
            ForEach(friendPhotos) { photo in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: photo.lat, longitude: photo.lng), anchor: .bottom) {
                    GuestbookPhotoPin(label: photo.name, hearts: photo.reactions, ringed: true) {
                        selected = .friend(photo)
                    } thumbnail: {
                        GuestbookImage(path: photo.path)
                    }
                    .accessibilityLabel("\(photo.name)님의 사진, \(photo.taken_at.formatted(date: .omitted, time: .shortened))")
                }
                .annotationTitles(.hidden)
            }
            // What friends are doing is about now: only on today's map.
            if isToday && moving == nil {
                ForEach(Array(friendMap.friends.enumerated()), id: \.element.id) { index, friend in
                    Annotation(friend.name, coordinate: friend.coordinate, anchor: .bottom) {
                        AimedFriendPin(friend: friend, in3D: index < FriendPin.limit3D - (me == nil ? 0 : 1), aim: aim) {
                            openMap3D(friend)
                        }
                    }
                    .annotationTitles(.hidden)
                }
                if let me {
                    // Beside a photo taken right here, not on top of it.
                    Annotation(me.name, coordinate: me.coordinate, anchor: standsByPhoto(me) ? UnitPoint(x: 1.2, y: 1) : .bottom) {
                        AimedFriendPin(friend: me, in3D: true, aim: aim) { center(on: me) }
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControls { MapScaleView() }
        // The 3D figures turn and tilt with the map. Only `AimedFriendPin` and `MapAngleButtons` observe `aim`.
        .onMapCameraChange(frequency: .continuous) { context in
            aim.follow(context.camera)
        }
        .overlay {
            if let moving {
                GeometryReader { geometry in
                    let frame = geometry.frame(in: .named(Self.mapSpace))
                    MovingPhotoMarker(url: garden.fileURL(for: moving))
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2 - MovingPhotoMarker.height / 2)
                        .onAppear { moveSpot = CGPoint(x: frame.midX, y: frame.midY) }
                        .onChange(of: geometry.size) { _, _ in moveSpot = CGPoint(x: frame.midX, y: frame.midY) }
                }
                .allowsHitTesting(false)
            }
        }
        // The marker and the map share this space, so the marker's tip converts to the coordinate under it.
        .coordinateSpace(.named(Self.mapSpace))
    }

    /// The date arrows, with the 3D and north buttons on the right.
    private var topBar: some View {
        ZStack(alignment: .top) {
            HStack(spacing: 2) {
                Button { if let previous = previousDay { show(day: previous) } } label: {
                    Image(systemName: "chevron.left").font(.subheadline.weight(.semibold)).frame(width: 40, height: 38)
                }
                .disabled(previousDay == nil || moving != nil)
                .accessibilityLabel("이전 날")
                Text(dayTitle).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
                    .frame(minWidth: 96)
                    .accessibilityAddTraits(.isHeader)
                Button { if let next = nextDay { show(day: next) } } label: {
                    Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).frame(width: 40, height: 38)
                }
                .disabled(nextDay == nil || moving != nil)
                .accessibilityLabel("다음 날")
            }
            .background(Palette.cream, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            MapAngleButtons(aim: aim) { camera in
                withAnimation(.easeInOut(duration: 0.5)) { position = .camera(camera) }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 12)
        }
        .padding(.top, 8)
    }

    // MARK: Me

    /// Looks where I am now and then while today's map is open. Never asks for permission.
    private func followMe() async {
        while !Task.isCancelled {
            locationOff = !locator.isAllowed
            // Not known for a while (back from the background, underground): nobody stands at the old place.
            if locationOff || Date().timeIntervalSince(myFixAt) > 3 * 60 {
                myFix = nil
                updateMe()
            }
            if !locationOff, let fix = await locator.quickFix(maxAge: 15) {
                myFixAt = Date()
                // The pin stays put until I really move.
                if myFix.map({ DistrictLocator.hasMoved(fix.distance(from: $0), accuracy: fix.horizontalAccuracy,
                                                        previous: $0.horizontalAccuracy) }) ?? true { myFix = fix }
            }
            guard !Task.isCancelled else { return }
            updateMe()
            try? await Task.sleep(for: FriendMap.refresh)
        }
    }

    /// Changes with what the watch or I say I am doing.
    private var myState: String { "\(share.mine?.rawValue ?? "")|\(share.mineDetail ?? "")|\(share.mineManual)" }

    private func updateMe() {
        guard let myFix, let hero = MoriHero(Floater.current(companionRaw, babies: BreedStore.shared.breeds)) else { me = nil; return }
        let place = PhotoLocation(latitude: myFix.coordinate.latitude, longitude: myFix.coordinate.longitude)
        let next = FriendMap.Friend.me(hero: hero, at: place, accuracy: myFix.horizontalAccuracy, activity: share.mine, since: share.mineSince, detail: share.mineDetail,
                                       manual: share.mineManual, sentAt: share.mineManual ? share.manualAt : share.watchAt)
        if next != me { me = next }
    }

    private func standsByPhoto(_ me: FriendMap.Friend) -> Bool {
        let here = CLLocation(latitude: me.latitude, longitude: me.longitude)
        return pinned.contains {
            here.distance(from: CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)) < 80
        }
    }

    private func center(on me: FriendMap.Friend) {
        let camera = aim.camera
        withAnimation {
            position = .camera(MapCamera(centerCoordinate: me.coordinate, distance: min(camera?.distance ?? 800, 800),
                                         heading: camera?.heading ?? 0, pitch: camera?.pitch ?? 0))
        }
    }

    // MARK: Days

    private var dayTitle: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "오늘" }
        if calendar.isDateInYesterday(day) { return "어제" }
        return day.formatted(.dateTime.month().day().weekday(.abbreviated))
    }

    /// Days that have something on the map: my photos with a place, and friends' shared photos.
    private var photoDays: Set<String> {
        var days = serverDays
        for photo in garden.snapshot.photos where photo.location != nil { days.insert(Guestbook.dayKey(photo.shotDate)) }
        return days
    }

    private var previousDay: Date? {
        let current = Guestbook.dayKey(day)
        return photoDays.filter { $0 < current }.max().flatMap(Self.date(from:))
    }

    private var nextDay: Date? {
        let today = Calendar.current.startOfDay(for: Date())
        guard day < today else { return nil }
        let current = Guestbook.dayKey(day), todayKey = Guestbook.dayKey(today)
        let next = photoDays.filter { $0 > current && $0 < todayKey }.min().flatMap(Self.date(from:))
        return next ?? today
    }

    private static func date(from key: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: key).map { Calendar.current.startOfDay(for: $0) }
    }

    private func show(day newDay: Date) {
        day = newDay
        followsToday = Calendar.current.isDateInToday(newDay)
        selected = nil
        pinPhotos()
        friendPhotos = []
        myServerPins = [:]
        guestbookProblem = nil
        // Frame that day's photos. Without any, today goes to me; another day leaves the map where it is.
        let points = pinned.map(\.coordinate)
        if !points.isEmpty { withAnimation { position = .region(Self.region(around: points)) } }
        framesFriends = points.isEmpty
        if points.isEmpty, followsToday, let me {
            center(on: me)
            framesFriends = false
        }
        Task { await loadGuestbook() }
    }

    private static func region(around points: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let lats = points.map(\.latitude), lngs = points.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lngs.min()! + lngs.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.006, (lats.max()! - lats.min()!) * 1.6),
                                    longitudeDelta: max(0.006, (lngs.max()! - lngs.min()!) * 1.6))
        return MKCoordinateRegion(center: center, span: span)
    }

    // MARK: Guestbook

    /// First open: which of my photos are still 친구 공개, the days to step through, then today's shared photos.
    private func openGuestbook() async {
        guard await Guestbook.shared.isAvailable() else { return }
        await Guestbook.shared.syncPending()
        let asked = Date()
        if let ids = try? await Guestbook.shared.mySharedIDs() { await garden.reconcileShared(ids, asked: asked) }
        if let days = try? await Guestbook.shared.recentDays(until: Date()) { serverDays = days }
        guard !Task.isCancelled else { return }
        await loadGuestbook()
    }

    /// Friends' shared photos on the day shown, and my shared ones' counts. Without an account the map is mine only.
    private func loadGuestbook() async {
        dayRequest += 1
        let request = dayRequest
        let available = await Guestbook.shared.isAvailable()
        guard request == dayRequest else { return }
        guard available else { friendPhotos = []; myServerPins = [:]; return }
        do {
            let pins = try await Guestbook.shared.day(day)
            // A newer request (another day, or this day again) has the say.
            guard request == dayRequest else { return }
            friendPhotos = pins.filter { !$0.mine }
            myServerPins = Dictionary(pins.filter(\.mine).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            guestbookProblem = nil
            let frames = framesFriends
            framesFriends = false
            if frames, !friendPhotos.isEmpty {
                let points = friendPhotos.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
                withAnimation { position = .region(Self.region(around: points)) }
            }
        } catch {
            guard request == dayRequest else { return }
            guestbookProblem = error.localizedDescription
        }
    }

    private func startMoving(_ photo: PhotoRecord) {
        selected = nil
        moving = photo
        guard let place = photo.location else { return }
        let camera = aim.camera
        withAnimation {
            position = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                                         distance: min(camera?.distance ?? 800, 800), heading: camera?.heading ?? 0, pitch: 0))
        }
    }

    private func movePanel(_ photo: PhotoRecord, proxy: MapProxy) -> some View {
        VStack(spacing: 10) {
            Text("지도를 움직여 사진을 둘 자리에 맞춰 주세요.").font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            if photo.isShared {
                Text("친구에게는 옮긴 자리도 100m 단위로 보여요.").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                Button("취소") { moving = nil }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                Button("여기로 옮기기") {
                    guard let spot = moveSpot, let coordinate = proxy.convert(spot, from: .named(Self.mapSpace)) else { return }
                    moving = nil
                    Task {
                        let place = PhotoLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                        if await !garden.move(photo, to: place) {
                            show(notice: "내 지도에서는 옮겼어요. 친구 지도에는 연결되면 옮길게요.")
                        }
                        await loadGuestbook()
                    }
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(14)
        .background(Palette.cream, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    // MARK: Bottom panel

    private var bottomPanel: some View {
        VStack(spacing: 8) {
            if isToday {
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
            } else {
                Button { show(day: Calendar.current.startOfDay(for: Date())) } label: {
                    Label("오늘로 돌아가기", systemImage: "arrow.uturn.forward").font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let notice {
                Text(notice).font(.caption.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let problem = share.problem ?? friendMap.problem ?? guestbookProblem {
                Text(problem).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            if isToday && locationOff {
                Text("설정에서 위치를 허용하면 내 모리도 지도에 서 있어요.").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(summary).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(Palette.cream.opacity(0.96), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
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
        let mine = pinned.count, friends = friendPhotos.count
        var parts: [String] = []
        if mine == 0 && friends == 0 {
            parts.append(isToday ? "오늘 사진을 찍으면 그 자리에 작은 핀이 남아요. 지도는 매일 새로 시작해요."
                                 : "이날은 지도에 남은 사진이 없어요.")
        } else {
            if mine > 0 { parts.append("\(isToday ? "오늘" : "이날") 다녀간 곳 \(mine)군데") }
            if friends > 0 { parts.append("친구 사진 \(friends)장") }
        }
        if isToday && !friendMap.friends.isEmpty { parts.append("친구 \(friendMap.friends.count)명") }
        return parts.joined(separator: " · ")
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

/// A friend on the map: their Mori in 3D (or, past the first few, its picture with the state's emoji) on a green disc,
/// with what they are doing in a speech bubble.
struct FriendPin: View {
    /// RealityKit views cost memory and GPU time each; past this many friends the rest are pictures.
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
            VStack(spacing: 0) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    SpeechBubble(name: friend.name, line: friend.caption(now: context.date))
                }
                .padding(.bottom, 2)
                ZStack(alignment: .bottom) {
                    // The ground under their feet.
                    Ellipse()
                        .fill(Palette.sage.opacity(0.45))
                        .overlay { Ellipse().stroke(Palette.moss.opacity(0.7), lineWidth: 1.5) }
                        .frame(width: (in3D ? side : 44) * 0.7, height: (in3D ? side : 44) * 0.2)
                    if in3D {
                        FriendAvatar3D(activity: friend.activity, hero: friend.mori, seed: friend.id, heading: heading, pitch: pitch)
                            .frame(width: side, height: side)
                            .animation(.easeOut(duration: 0.25), value: side)
                    } else {
                        MoriPicture(look: MoriLook(friend.mori))
                            .frame(width: 44, height: 44)
                            .overlay(alignment: .bottomTrailing) {
                                Text(friend.activity?.emoji ?? "📍").font(.system(size: 13))
                                    .frame(width: 20, height: 20)
                                    .background(.white, in: Circle())
                                    .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                                    .offset(x: 6)
                            }
                            .padding(.bottom, 4)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(friend.name), \(friend.caption(now: Date()))")
    }
}

/// "테스트친구 / 앉아 있어요" over a friend.
struct SpeechBubble: View {
    let name: String
    let line: String

    var body: some View {
        VStack(spacing: 1) {
            Text(name).font(.caption2.weight(.bold)).foregroundStyle(Palette.moss)
            Text(line).font(.caption2.weight(.medium)).foregroundStyle(Palette.ink)
        }
        .lineLimit(1)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(alignment: .bottom) {
            BubbleTail().fill(.white).frame(width: 12, height: 6).offset(y: 5.5)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
        .padding(.bottom, 6)
    }
}

private struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// A photo on the map guestbook: a round thumbnail (green ring when friends can see it), a heart when it has
/// reactions, and a small label (the time for mine, the name for a friend's).
struct GuestbookPhotoPin<Thumbnail: View>: View {
    let label: String
    let hearts: Int
    let ringed: Bool
    let action: () -> Void
    @ViewBuilder let thumbnail: () -> Thumbnail

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                thumbnail()
                    .frame(width: 48, height: 48)
                    .clipShape(Circle())
                    .overlay { Circle().stroke(ringed ? Palette.moss : .white, lineWidth: 3) }
                    .overlay(alignment: .topTrailing) {
                        if hearts > 0 {
                            HStack(spacing: 1) {
                                Image(systemName: "heart.fill").font(.system(size: 9, weight: .bold))
                                if hearts > 1 { Text("\(hearts)").font(.system(size: 9, weight: .bold)) }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4).frame(minWidth: 18, minHeight: 18)
                            .background(Color(red: 0.93, green: 0.39, blue: 0.45), in: Capsule())
                            .overlay { Capsule().stroke(.white, lineWidth: 1.5) }
                            .offset(x: 6, y: -4)
                        }
                    }
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Palette.cream, in: Capsule())
            }
        }
        .buttonStyle(.plain)
    }
}

/// The marker held at the map's center while a photo's pin is being moved; its tip is the new spot.
struct MovingPhotoMarker: View {
    static let height: CGFloat = 64
    let url: URL

    var body: some View {
        VStack(spacing: 0) {
            PhotoThumbnail(url: url, maxPixel: 160)
                .frame(width: 52, height: 52)
                .clipShape(Circle())
                .overlay { Circle().stroke(Palette.moss, lineWidth: 3) }
            BubbleTail().fill(Palette.moss).frame(width: 14, height: 12)
        }
        .frame(height: Self.height)
        .shadow(color: .black.opacity(0.3), radius: 4, y: 3)
    }
}

/// 3D/2D and 북 (north up), next to the date arrows. They move the map camera from where it is now.
struct MapAngleButtons: View {
    @ObservedObject var aim: MapAim
    let move: (MapCamera) -> Void

    var body: some View {
        VStack(spacing: 8) {
            Button {
                guard let camera = aim.camera else { return }
                move(MapCamera(centerCoordinate: camera.centerCoordinate, distance: camera.distance,
                               heading: camera.heading, pitch: aim.pitch > 5 ? 0 : 60))
            } label: {
                Text(aim.pitch > 5 ? "2D" : "3D").font(.caption.weight(.bold))
                    .frame(width: 40, height: 40)
                    .background(Palette.cream, in: Circle())
            }
            .accessibilityLabel(aim.pitch > 5 ? "위에서 보기" : "비스듬히 보기")
            Button {
                guard let camera = aim.camera else { return }
                move(MapCamera(centerCoordinate: camera.centerCoordinate, distance: camera.distance, heading: 0, pitch: camera.pitch))
            } label: {
                VStack(spacing: 0) {
                    Image(systemName: "location.north.fill").font(.system(size: 9))
                        .foregroundStyle(.red)
                        .rotationEffect(.degrees(-aim.heading))
                    Text("북").font(.caption2.weight(.bold))
                }
                .frame(width: 40, height: 40)
                .background(Palette.cream, in: Circle())
            }
            .accessibilityLabel("북쪽을 위로")
        }
        .foregroundStyle(Palette.ink)
        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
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
