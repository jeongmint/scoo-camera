import SwiftUI
import UIKit
import PhotosUI
import MetalKit

/// What a pinch on the camera changes, and what it was when the pinch started.
private enum Pinch: Equatable {
    case zoom(CGFloat), mori(Double)

    var isMori: Bool {
        if case .mori = self { return true }
        return false
    }
}

@MainActor
struct CameraScreen: View {
    @EnvironmentObject private var garden: GardenStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var camera = CameraService()
    @AppStorage("dateStamp") private var dateStamp = true
    @AppStorage("filmGrain") private var filmGrain = true
    @AppStorage("autoSave") private var autoSave = true
    @AppStorage("moriX") private var savedMoriX = MoriPlacement.initial.x
    @AppStorage("moriY") private var savedMoriY = MoriPlacement.initial.y
    /// The size the user picked for the floating one (`MoriSize`).
    @AppStorage("moriScale") private var savedMoriScale = MoriSize.standard
    @AppStorage("moriResizeHintSeen") private var resizeHintSeen = false
    @AppStorage("moriMoveHintSeen") private var moveHintSeen = false
    /// Gestures the user has tried, so the camera stops suggesting them (see `CameraTip`).
    @AppStorage("filmedOnce") private var filmedOnce = false
    /// 3×3 guide lines over the preview (never in the photo).
    @AppStorage("showGrid") private var showGrid = false
    @AppStorage("workoutGrowth") private var workoutGrowth = true
    @AppStorage("talkedOnce") private var talkedOnce = false
    @AppStorage("assignedCompanion") private var assignedRaw = ""
    @AppStorage("district") private var districtRaw = ""
    @StateObject private var locator = DistrictLocator()
    /// 날씨 효과: snow or rain beads over the picture when it snows or rains where the user is (Settings).
    @ObservedObject private var weather = WeatherNow.shared
    @AppStorage("weatherEffects") private var weatherEffects = true
    /// Settings' 미리보기: "auto" follows the real weather, "snow"/"rain" show that one to try it.
    @AppStorage("weatherPreview") private var weatherPreview = "auto"
    @AppStorage("companion") private var companionRaw = ""
    @ObservedObject private var outfit = OutfitStore.shared
    @ObservedObject private var friends = FriendStore.shared
    /// Bred babies, which can float too (and then grow by themselves).
    @ObservedObject private var babies = BreedStore.shared
    /// Glass bottles, for the button at the top: how many have come in (or come back) and can be opened.
    @StateObject private var bottleStore = BottleStore.preferred()
    @ObservedObject private var drift = DriftStore.shared
    /// How many were in bloom when the breeding page was last opened from the chip (it hides until another blooms).
    @AppStorage("breedSeenBloomed") private var breedSeen = 0
    @State private var bottleClock = Date()
    /// Whether the floating friend is also drawn into the photo, or only floats on screen.
    @AppStorage("companionInPhoto") private var companionInPhoto = true
    /// Leave each photo's spot on the map guestbook.
    @AppStorage("savePlace") private var savePlace = true
    /// The day (yyyy-MM-dd) the daily mission was last completed.
    @AppStorage("missionDoneDay") private var missionDoneDay = ""
    @State private var mode: CaptureMode = .auto
    @State private var flash = false
    @State private var processing = false
    @State private var shutterFlash = false
    /// The growth bar under the friend for a moment after a photo.
    @State private var growthPop: GrowthPop?
    @State private var growthPopTask: Task<Void, Never>?
    @State private var toast: String?
    /// Mori wet or sweaty after a workout.
    @State private var afterglow: WorkoutAfterglow.Glow?
    /// When the afterglow wears off; the camera drops it right then, even while it stays open.
    @State private var afterglowUntil: Date?
    @State private var toastTask: Task<Void, Never>?
    @State private var focusTask: Task<Void, Never>?
    @State private var focusPoint: CGPoint?
    /// What the current pinch changes; nil while not pinching.
    @State private var pinch: Pinch?
    /// Goes back to false even when iOS cancels the pinch.
    @GestureState private var pinching = false
    /// The size while a pinch goes on; saved when it ends.
    @State private var pinchedScale: Double?
    /// The press on 모리 became a pinch: letting go neither takes a photo nor moves it.
    @State private var pressSpoiled = false
    @State private var sheet: CameraSheet?
    /// The small options panel under the mode button.
    @State private var showOptions = false
    @State private var selectedItem: PhotosPickerItem?
    @State private var importing = false
    @State private var moving = false
    @State private var dragPoint: CGPoint?
    @GestureState private var pressActive = false
    @State private var holdTask: Task<Void, Never>?
    @State private var pipeline = PhotoPipeline()
    /// A friend met on the first photo in a new district (동네 탐험).
    @State private var newFriend: NewFriend?
    /// The first meeting: looking for the 시군구 first, then the 모리 comes. Trouble asks what to do instead of
    /// bringing one from a random place.
    @State private var firstMeeting: FirstMeeting?
    /// Set when the first friend arrives, until the first photo with it is taken (첫 친구와 첫 사진).
    @AppStorage("firstShotPending") private var firstShotPending = false
    @State private var expression: MoriExpression = .normal
    @State private var expressionTask: Task<Void, Never>?
    @State private var lastReaction: MoriExpression?
    /// Voice talk mode (음성 대화, 티키타카).
    @StateObject private var talk = PetTalkSession()
    /// Talk replies from the server (text only); off = built-in lines only.
    @AppStorage("talkOnline") private var talkOnline = true
    /// Asking before talk mode first sends what is said to the outside AI.
    @State private var askingAI = false
    /// 주변 친구: share a rounded position with friends and show theirs on the camera (off by default).
    @AppStorage("friendRadar") private var friendRadarOn = false
    @StateObject private var radar = FriendRadar()
    /// 근처 친구 찾기: people nearby with it on show up with their 모리; one tap asks them to be friends.
    @AppStorage("nearbyMeet") private var nearbyMeetOn = false
    @StateObject private var finder = NearbyFinder()
    @StateObject private var social = SocialStore()
    @State private var askedNearby: Set<String> = []

    private enum CameraSheet: String, Identifiable {
        case album, garden, settings, map, bottles, breed
        var id: String { rawValue }
    }
    /// The film look, remembered between launches (tap its name on the camera for the next one).
    @AppStorage("filmLook") private var lookRaw = FilmLook.eternal.rawValue
    private var look: FilmLook { FilmLook(rawValue: lookRaw) ?? .eternal }
    private var blocked: Bool { processing || camera.isCapturing || !garden.ready }
    /// Under a sheet, or in the background, the 3D Mori rests as its picture: nobody sees it, and it costs GPU and battery.
    private var moriAwake: Bool { sheet == nil && scenePhase != .background }
    private var canCapture: Bool { !blocked && camera.isRunning && scenePhase == .active && sheet == nil }
    /// The friend this user was randomly handed on first launch, and the friends they can shoot with
    /// (that one plus any open event friend such as the snowman).

    /// Who floats: the picked friend or baby, or the first friend. nil only before the first friend has come.
    private var floater: Floater? { Floater.current(companionRaw, babies: babies.breeds) }
    /// The floating friend, when it is a character (not a baby).
    private var companion: Species? { floater?.species }
    /// The floating one's own EXP: the picked friend's or baby's, or (before any friend) the garden's. Everyone grows by themselves.
    private var heroXP: Int {
        switch floater {
        case .friend(let friend): return friend.xp
        case .baby(let baby): return baby.xp(moments: garden.snapshot.moments)
        case nil: return garden.snapshot.experience
        }
    }
    private var heroGrowth: Growth { GrowthRules.growth(for: heroXP) }
    /// Bottles that can be opened now (sent ones answered, others' arrived, ones the sea brought), and when more come.
    private var bottleReadiness: (ready: Int, upcoming: [Date]) {
        let sent = BottleReminders.readiness(bottleStore.bottles, now: bottleClock, fast: UserDefaults.standard.bool(forKey: "bottleFastMode"))
        return (sent.ready + drift.ready(at: bottleClock).count,
                (sent.upcoming + drift.upcoming(at: bottleClock).map(\.arrivesAt)).sorted())
    }
    /// The floating one's name: the name the user gave, or its own.
    private var heroName: String {
        switch floater {
        case .friend(let friend): return friend.name
        case .baby(let baby): return baby.name
        case nil: return "꽃"
        }
    }
    /// The floating one's picture for drawing into the photo, as it looks right now: its kind, stage and outfit.
    private func sticker() -> UIImage? {
        let worn = outfit.worn
        switch floater {
        case .friend(let friend):
            guard let species = friend.character else { return nil }
            guard worn != nil else { return species.photoImage }
            return picture(of: SpeciesPortrait(species: species, large: true, pattern: worn))
        case .baby(let baby):
            return picture(of: BreedPortrait(breed: baby, stage: baby.stage(moments: garden.snapshot.moments), large: true, pattern: worn))
        case nil: return nil
        }
    }
    /// Drawn at the size on screen, only finer, so the sprout and the hem keep their proportions.
    private func picture(of portrait: some View) -> UIImage? {
        let renderer = ImageRenderer(content: portrait.frame(width: moriSize, height: moriSize))
        renderer.scale = 1024 / moriSize
        return renderer.uiImage
    }
    /// Babies from before they grew by floating keep what they grew; then the list is fresh for the menu.
    private func refreshBabies() {
        if garden.ready { babies.freezeLegacy(moments: garden.snapshot.moments) } else { babies.load() }
    }
    private var moriScale: Double { pinchedScale ?? savedMoriScale }
    private var moriSize: CGFloat {
        CGFloat(MoriSize.side(xp: heroXP, scale: moriScale, screenWidth: Double(UIScreen.main.bounds.width)))
    }
    /// Who answers in talk mode: the floating friend, with the personality grown from the photos.
    private var talkPet: TalkPet {
        let personality = Personality.of(garden.snapshot.photos).title
        var pet = floater?.baby.map { TalkPet.of(baby: $0, personality: personality) }
            ?? TalkPet.of(companion, moriName: garden.snapshot.name, personality: personality)
        if floater != nil { pet.name = heroName }
        return pet
    }
    /// While talking, the friend wears the face of what it says.
    private var face: MoriExpression { talk.phase == .speaking ? talk.mood : expression }

    var body: some View {
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            let size = CGSize(width: geometry.size.width, height: geometry.size.height + insets.top + insets.bottom)
            ZStack {
                cameraFeed(size: size)
                LinearGradient(colors: [.black.opacity(0.40), .clear, .clear, .black.opacity(0.48)], startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
                if let focusPoint {
                    RoundedRectangle(cornerRadius: 3).stroke(.yellow.opacity(0.9), lineWidth: 1)
                        .frame(width: 54, height: 54).position(focusPoint).allowsHitTesting(false)
                }
                if talk.isOn { TalkGlow(color: talkPet.color, level: talk.level, phase: talk.phase).transition(.opacity) }
                if radar.isOn { RadarOverlay(blips: radar.blips, heading: radar.heading, size: size, insets: insets) }
                if nearbyMeetOn && !finder.people.isEmpty {
                    VStack {
                        Spacer()
                        NearbyMoriRow(people: finder.people, friends: friendCodes, asked: askedNearby, ask: askNearby)
                            .padding(.bottom, max(insets.bottom, 12) + 74)
                    }
                    .animation(.spring(duration: 0.4), value: finder.people)
                }
                chrome(insets: insets)
                floatingMori(size: size, insets: insets)
                if talk.isOn { talkBubble(size: size, insets: insets) }
                if shutterFlash { Color.white.opacity(0.8).allowsHitTesting(false) }
                if let toast {
                    Text(toast).font(.system(size: 12, weight: .medium)).multilineTextAlignment(.center)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .cameraGlass(in: Capsule(), fallback: 0.65).foregroundStyle(.white)
                        .frame(maxWidth: min(340, size.width - 40))
                        .position(x: size.width / 2, y: geometry.safeAreaInsets.top + 118)
                        .allowsHitTesting(false).transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "cameraViewport")
            .simultaneousGesture(pinchGesture(size: size, insets: insets))
            .onChange(of: pinching) { _, on in if !on { endPinch() } }
            .offset(y: -insets.top)
            .onChange(of: pressActive) { _, active in
                holdTask?.cancel()
                if active {
                    // Holding still for a moment picks Mori up; a quick tap never gets here.
                    holdTask = Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        guard !Task.isCancelled else { return }
                        guard !pressSpoiled else { return }
                        moving = true
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                } else {
                    // Reset even if iOS cancels a drag (e.g. Control Center/background).
                    holdTask = nil
                    moving = false
                    dragPoint = nil
                    if pinch == nil { pressSpoiled = false }
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .tint(.white)
        .task {
            if friendRadarOn { radar.start() }
            camera.setLook(look); camera.start()
            await meetFriend()
            mergeMori()
            welcomeSeasonFriends()
        }
        // Bottles: fresh when the camera shows (again), and the badge turns on by itself when the next one is due.
        .task(id: sheet == nil) {
            guard sheet == nil else { return }
            await bottleStore.load()
            bottleClock = Date()
        }
        .task(id: bottleReadiness.upcoming.first) {
            guard let next = bottleReadiness.upcoming.first else { return }
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow + 1)))
            bottleClock = Date()
        }
        // Steps: when the app comes back, and right when the third photo is saved (no need to leave the app first).
        .task(id: scenePhase == .active && weatherEffects) {
            guard scenePhase == .active else { return }
            await refreshWeather()
        }
        .task(id: scenePhase == .active && garden.ready && garden.snapshot.moments >= 3) {
            guard scenePhase == .active, garden.ready else { return }
            await creditSteps()
            // Wet after a swim, sweaty after anything else, for a few hours (dries up while the app stays open too).
            refreshAfterglow()
        }
        // Workouts: also restarts when 운동하며 자라기 is turned on or off in 설정, without leaving the app.
        .task(id: watchingWorkouts) {
            guard watchingWorkouts else { return }
            await creditWorkouts()
            refreshAfterglow()
            // A watch workout can reach Health a while later: count it (and show it) when it does, while the app is open.
            for await _ in DailyActivity.shared.workoutUpdates() {
                guard watchingWorkouts, !Task.isCancelled else { break }
                await creditWorkouts()
                refreshAfterglow()
            }
        }
        .task(id: afterglowUntil) {
            guard let until = afterglowUntil else { return }
            try? await Task.sleep(for: .seconds(max(1, until.timeIntervalSinceNow + 1)))
            guard !Task.isCancelled else { return }
            refreshAfterglow()
        }
        // 근처 친구 찾기 runs only while the camera is showing (not behind a sheet or in the background).
        .task(id: nearbyKey) { await updateNearby() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { bottleClock = Date(); welcomeSeasonFriends() }
            // A deleted or moved guestbook photo the server has not heard about yet.
            if phase == .active { Task { await Guestbook.shared.syncPending() } }
            // Back from Settings (location allowed) or another try: look for the place again.
            if phase == .active, case .trouble = firstMeeting { Task { await meetFriend() } }
            if phase == .active && sheet == nil && !importing { camera.start() }
            else { camera.stop(); focusTask?.cancel(); talk.stop(); radar.stop() }
            if phase == .active && sheet == nil && friendRadarOn { radar.start() }
        }
        .onChange(of: sheet) { _, value in
            if value != nil { camera.stop(); talk.stop(); radar.stop() }
            else if friendRadarOn && scenePhase == .active { radar.start() }
        }
        .onChange(of: friendRadarOn) { _, on in
            if on {
                radar.start()
                notify("주변 친구 보기를 켰어요. 친구에게만 내 대략 위치(100m 단위)가 보이고, 끄면 바로 지워져요.")
            } else { radar.stop() }
        }
        .onChange(of: nearbyMeetOn) { _, on in
            if on { notify("근처 친구 찾기를 켰어요. 켜 둔 동안 같이 켠 근처 사람에게 내 닉네임과 모리가 보여요.") }
        }
        .onChange(of: radar.problem) { _, problem in if let problem { notify(problem); radar.problem = nil; friendRadarOn = radar.isOn } }
        .onChange(of: importing) { _, value in
            if value { camera.stop() }
            else if scenePhase == .active && sheet == nil { camera.start() }
        }
        .onChange(of: selectedItem) { _, item in
            guard let item else { return }
            guard !processing else { selectedItem = nil; return }
            processing = true
            closeEyes()
            let capturedMode = mode, stamp = dateStamp, together = companionInPhoto ? sticker() : nil
            Task {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw SCOOError.message("사진을 불러오지 못했어요.")
                    }
                    // Imported photos keep their original aspect ratio.
                    // Imported photos keep their own size; use the saved floating spot and the picked size.
                    let spot = CompanionSpot(center: CGPoint(x: savedMoriX, y: savedMoriY), width: min(CGFloat(MoriSize.widest), CompanionSpot.defaultWidth * CGFloat(MoriSize.clamped(savedMoriScale))))
                    // Imported photos land on the map where they were taken, if they carry GPS.
                    let place = savePlace ? PhotoLocation.fromImageData(data) : nil
                    // The photo's own moment and the time zone it was taken in (a trip abroad keeps that place's day).
                    let taken = PhotoMetadata.taken(data)
                    await process(data, mode: capturedMode, stamp: stamp, aspect: nil, sticker: together, spot: spot, place: place,
                                  takenAt: taken?.date ?? Date(), takenZone: taken?.zone ?? .current)
                } catch { processing = false; calmDown(); notify(error.localizedDescription) }
                selectedItem = nil
            }
        }
        .onChange(of: camera.errorMessage) { _, error in if let error { notify(error) } }
        .onChange(of: garden.message) { _, error in if let error { notify(error); garden.message = nil } }
        .onDisappear { camera.stop(); toastTask?.cancel(); focusTask?.cancel(); expressionTask?.cancel(); talk.stop(); radar.stop(); finder.stop() }
        .onChange(of: talk.problem) { _, problem in if let problem { notify(problem); talk.problem = nil } }
        .onChange(of: companionRaw) { _, _ in talk.update(talkPet) }
        // The first talk of the day is rewarded once something was actually heard (not on a refused microphone).
        .onChange(of: talk.turnsHeard) { _, turns in rewardFirstTalk(turns) }
        .onChange(of: lookRaw) { _, _ in camera.setLook(look) }
        .animation(.easeInOut(duration: 0.35), value: talk.isOn)
        .onChange(of: assignedRaw) { _, _ in WidgetBridge.refresh() }
        .onChange(of: companionRaw) { _, _ in WidgetBridge.refresh() }
        .onAppear { refreshBabies() }
        // The widget's buttons: scoo://camera opens the camera, scoo://bottles the glass bottles.
        .onOpenURL { url in
            guard url.scheme == "scoo" else { return }
            switch url.host {
            case "bottles": sheet = .bottles
            case "camera": sheet = nil
            default: break
            }
        }
        .onChange(of: garden.ready) { _, _ in refreshBabies(); mergeMori() }
        .onChange(of: sheet == nil) { _, closed in if closed { refreshBabies() } }
        .sheet(item: $newFriend) { meeting in NewFriendSheet(meeting: meeting) }
        .sheet(isPresented: $askingAI) {
            AIConsentSheet(petName: talkPet.name, agree: {
                AIConsent.agree()
                askingAI = false
                startTalk()
            }, decline: {
                // Talk on with the app's own replies; AI stays off until turned on in 설정 › 대화.
                talkOnline = false
                askingAI = false
                startTalk()
            })
        }
        .sheet(isPresented: Binding(get: { firstMeeting?.trouble != nil }, set: { _ in })) {
            if let failure = firstMeeting?.trouble {
                FirstMeetingTrouble(failure: failure, retry: { Task { await meetFriend() } }, anywhere: meetAnywhere)
                    .presentationDetents([.medium]).interactiveDismissDisabled()
            }
        }
        .overlay(alignment: .top) {
            if firstMeeting == .looking {
                HStack(spacing: 8) {
                    ProgressView().tint(.white).scaleEffect(0.8)
                    Text("어느 동네인지 찾는 중… 그 동네 모리가 와요").font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.black.opacity(0.55), in: Capsule()).foregroundStyle(.white)
                .padding(.top, 70).allowsHitTesting(false).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: firstMeeting)
        .sheet(item: $sheet, onDismiss: {
            if scenePhase == .active && !importing { camera.start() }
        }) { value in
            switch value {
            case .album: AlbumScreen().environmentObject(garden)
            case .garden: GardenScreen().environmentObject(garden).glassPresentation().preferredColorScheme(.dark)
            case .settings: SettingsScreen().glassPresentation().preferredColorScheme(.dark)
            case .map: PlaceMapScreen().environmentObject(garden)
            case .breed:
                NavigationStack {
                    BreedScreen()
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("닫기") { sheet = nil } } }
                }
                .environmentObject(garden)
                .glassPresentation().preferredColorScheme(.dark)
            case .bottles:
                // Opened from the bottle button at the top, or the widget's 유리병 button.
                NavigationStack {
                    BottleScreen()
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("닫기") { sheet = nil } } }
                }
                .environmentObject(garden)
                .glassPresentation().preferredColorScheme(.dark)
            }
        }
        .photosPicker(isPresented: $importing, selection: $selectedItem, matching: .images)
    }

    private func cameraFeed(size: CGSize) -> some View {
        ZStack {
            Color(red: 0.08, green: 0.10, blue: 0.09)
            CameraPreview(renderer: camera.preview)
                .frame(width: size.width, height: size.height)
                .allowsHitTesting(false)
            if camera.isRunning { WeatherOverlay(kind: weatherShown).animation(.easeInOut(duration: 0.8), value: weatherShown) }
            if showGrid && camera.isRunning { CameraGrid().allowsHitTesting(false) }
            if !camera.isRunning {
                VStack(spacing: 17) {
                    Text(look.rawValue).font(.system(size: 38, weight: .regular, design: .serif)).italic()
                    Text(camera.permissionDenied ? "카메라를 허용하고\n모리에게 오늘을 보여 주세요." : "오늘의 순간을 기다리는 중.")
                        .font(.system(size: 13)).multilineTextAlignment(.center)
                    Button(camera.permissionDenied ? "설정에서 카메라 허용" : "카메라 켜기") {
                        if camera.permissionDenied, let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        else { camera.start() }
                    }.font(.caption).padding(.horizontal, 18).padding(.vertical, 11).background(.white.opacity(0.14), in: Capsule())
                    Button("사진 불러와서 체험하기") { importing = true }
                        .font(.caption2).disabled(blocked)
                }.foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: size.width, height: size.height).clipped()
        .contentShape(Rectangle())
        .onTapGesture { point in focus(at: point, viewport: size) }
        .overlay(alignment: .top) {
            if let pinch {
                Text(pinch.isMori ? String(format: "모리 크기 %.1f", moriScale) : String(format: "%.1f×", camera.zoom))
                    .font(.system(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(.top, size.height * 0.3)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: pinch == nil)
    }

    /// Two fingers: on 모리 they resize it, anywhere else they zoom the camera, each from where it was when the pinch
    /// started. It sits on the whole viewport because one finger is often on 모리 and the other beside it.
    private func pinchGesture(size: CGSize, insets: EdgeInsets) -> some Gesture {
        MagnifyGesture()
            .updating($pinching) { _, state, _ in state = true }
            .onChanged { value in
                if pinch == nil {
                    let mori = placement(MoriPlacement(x: savedMoriX, y: savedMoriY), size: size, insets: insets)
                    let away = hypot(value.startLocation.x - mori.x, value.startLocation.y - mori.y)
                    pressSpoiled = true
                    holdTask?.cancel()
                    moving = false
                    dragPoint = nil
                    if MoriSize.isPinched(distance: Double(away), side: Double(moriSize)) {
                        pinch = .mori(savedMoriScale)
                    } else if camera.isRunning, !blocked {
                        pinch = .zoom(camera.zoom)
                    }
                }
                switch pinch {
                case .mori(let base):
                    let scale = MoriSize.pinched(from: base, by: Double(value.magnification))
                    if scale == MoriSize.standard, moriScale != scale { UISelectionFeedbackGenerator().selectionChanged() }
                    pinchedScale = scale
                case .zoom(let base):
                    guard camera.isRunning, !blocked else { return }
                    camera.setZoom(base * value.magnification)
                case nil: break
                }
            }
    }

    private func endPinch() {
        if let pinchedScale {
            savedMoriScale = pinchedScale
            resizeHintSeen = true
        }
        pinchedScale = nil
        pinch = nil
        if !pressActive { pressSpoiled = false }
    }

    /// For the slider in the camera options.
    private var pickedScale: Binding<Double> {
        Binding(get: { savedMoriScale }, set: { savedMoriScale = MoriSize.clamped($0); resizeHintSeen = true })
    }

    private func chrome(insets: EdgeInsets) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Button { switchLook(to: look.next) } label: {
                    Text(look.rawValue).font(.system(size: 25, weight: .regular, design: .serif)).italic()
                        .contentTransition(.opacity)
                }
                .buttonStyle(.plain)
                .disabled(blocked || camera.isRecording)
                .accessibilityLabel("\(look.rawValue) 필터, \(look.note)")
                .accessibilityHint("눌러서 다음 필터로 바꿔요")
                Spacer()
                bottleButton
                Button { toggleTalk() } label: {
                    Image(systemName: talk.isOn ? "waveform.circle.fill" : "bubble.left.and.text.bubble.right")
                        .symbolEffect(.variableColor.iterative, isActive: talk.phase == .listening)
                        .frame(width: 40, height: 44)
                }.disabled(!garden.ready)
                    .accessibilityLabel(talk.isOn ? "대화 끝내기" : "\(talkPet.name)랑 이야기하기")
                Button { flash.toggle() } label: {
                    Image(systemName: flash ? "bolt.fill" : "bolt.slash").frame(width: 40, height: 44)
                }.disabled(blocked || !camera.hasFlash).opacity(camera.hasFlash ? 1 : 0.35)
                    .accessibilityLabel(flash ? "플래시 끄기" : "플래시 켜기")
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    showGrid.toggle()
                } label: {
                    Image(systemName: showGrid ? "grid.circle.fill" : "grid").frame(width: 40, height: 44)
                }
                    .accessibilityLabel(showGrid ? "격자 끄기" : "격자 켜기")
                Button { sheet = .settings } label: { Image(systemName: "slider.horizontal.3").frame(width: 40, height: 44) }
                    .disabled(blocked).accessibilityLabel("설정")
            }.padding(.horizontal, 22)
            HStack(spacing: 8) {
                Button { sheet = .garden } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        if floater == nil {
                            // The daisy only holds the place until the first friend comes: no name, level or EXP.
                            Text("첫 모리를 기다리는 중").font(.system(size: 10, weight: .medium))
                        } else {
                            Text("\(heroName)  ·  LV.\(heroGrowth.level)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                            // The level bar is always in sight, so growth shows from the first photo.
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.25))
                                Capsule().fill(.white).frame(width: 64 * CGFloat(heroGrowth.progress) / 100)
                            }
                            .frame(width: 64, height: 2)
                            .animation(.easeOut(duration: 0.6), value: heroGrowth.progress)
                            if let note = FriendGrowth.bloomNote(xp: heroXP) {
                                Text(note).font(.system(size: 9)).opacity(0.8)
                            }
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .cameraGlass(in: Capsule())
                }.disabled(blocked || floater == nil)
                    .accessibilityLabel(floater == nil ? "첫 모리를 기다리는 중" : "\(heroName) 성장 기록 열기")
                missionChip
                if breedReady { breedChip }
                Spacer()
                Menu {
                    ForEach([1.0, 1.2, 1.5, 2.0, 3.0], id: \.self) { value in
                        Button(String(format: "%.1f×", value)) { camera.setZoom(value) }
                    }
                } label: { Text(String(format: "%.1f×", camera.zoom)).font(.system(size: 12, design: .monospaced)).frame(width: 44, height: 32) }
                    .disabled(!camera.isRunning || blocked).accessibilityLabel("줌")
            }.padding(.horizontal, 22)
            Spacer(minLength: 0)
            if let hint = cameraHint {
                Text(hint)
                    .font(.system(size: 11, weight: .medium)).padding(.bottom, 17)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            HStack {
                Menu {
                    Button("앱 앨범", systemImage: "photo.on.rectangle") { sheet = .album }
                    Button("지도 방명록", systemImage: "map") { sheet = .map }
                    Button("사진 불러오기", systemImage: "photo.badge.plus") { importing = true }
                } label: { Image(systemName: "photo.on.rectangle").font(.system(size: 20)).frame(width: 48, height: 48) }
                    .disabled(blocked).accessibilityLabel("앨범과 사진 불러오기")
                Spacer()
                Button { showOptions = true } label: {
                    HStack(spacing: 5) {
                        Text(floater == nil ? mode.title : "\(mode.title) · \(heroName)")
                        if floater != nil && companionInPhoto {
                            Image(systemName: "camera.fill").font(.system(size: 8))
                        }
                        Image(systemName: "chevron.down").font(.system(size: 8))
                    }
                        .font(.system(size: 11, weight: .medium)).padding(.horizontal, 15).frame(height: 38)
                        .cameraGlass(in: Capsule())
                }.disabled(blocked)
                    .popover(isPresented: $showOptions) {
                        CameraOptionsPanel(
                            mode: $mode, look: look, setLook: switchLook(to:),
                            floaters: floaterChoices,
                            floating: floater?.tag,
                            setFloater: { if !camera.isRecording { companionRaw = $0 } },
                            inPhoto: $companionInPhoto, scale: pickedScale, grid: $showGrid, radar: $friendRadarOn, nearby: $nearbyMeetOn,
                            recording: camera.isRecording)
                        .presentationCompactAdaptation(.popover)
                    }
                    .accessibilityLabel("촬영 모드, \(mode.title), \(heroName), \(companionInPhoto ? "사진에 같이 찍기" : "화면에만")")
                Spacer()
                Button { camera.flip() } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 21)).frame(width: 48, height: 48)
                }.disabled(!camera.isRunning || blocked).accessibilityLabel("앞뒤 카메라 전환")
            }.padding(.horizontal, 22)
        }
        .padding(.top, insets.top + 10)
        .padding(.bottom, max(insets.bottom, 12) + 6)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }

    /// A small chip with today's mission; it turns into a check once done.
    /// One line of help at a time: how to shoot first, then the other gestures as the user keeps shooting.
    private var cameraHint: String? {
        if firstShotPending { return "\(LetterWords.withObjectParticle(heroName)) 눌러 같이 첫 사진을 찍어요" }
        let filmed = filmedOnce || garden.snapshot.photos.contains(where: \.isVideo)
        return CameraTip.next(photos: garden.snapshot.moments, moved: moveHintSeen, filmed: filmed, talked: talkedOnce, resized: resizeHintSeen)?
            .text(name: heroName)
    }

    /// Glass bottles at the top: a badge with how many arrived and can be opened; tap to open the bottles.
    private var bottleButton: some View {
        let ready = bottleReadiness.ready
        return Button { sheet = .bottles } label: {
            Image(systemName: ready > 0 ? "waterbottle.fill" : "waterbottle")
                .frame(width: 40, height: 44)
                .overlay(alignment: .topTrailing) {
                    if ready > 0 {
                        Text("\(ready)").font(.system(size: 10, weight: .bold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Color(red: 0.95, green: 0.45, blue: 0.2), in: Capsule())
                            .offset(x: -2, y: 6)
                    }
                }
                .symbolEffect(.bounce, value: ready)
        }
        .disabled(blocked)
        .accessibilityLabel(ready > 0 ? "유리병 \(ready)개 도착, 열어 보기" : "유리병")
    }

    /// Parents that can breed now: friends in bloom plus babies in bloom.
    private var bloomedParents: Int {
        BreedRules.parents(species: friends.bloomed, breeds: babies.breeds, moments: garden.snapshot.moments).count
    }
    /// Two (or more, since the last look) in bloom: the 교배 chip shows until the breeding page is opened.
    private var breedReady: Bool { bloomedParents >= 2 && bloomedParents > breedSeen }

    private var breedChip: some View {
        Button {
            breedSeen = bloomedParents
            sheet = .breed
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "heart.circle.fill")
                Text("교배할 수 있어요")
            }
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .cameraGlass(in: Capsule())
        }
        .disabled(blocked)
        .accessibilityLabel("만개한 모리가 둘 이상이에요. 교배하러 가기")
    }

    private var missionChip: some View {
        let mission = DailyMission.of(Date())
        let done = missionDoneDay == DailyMission.dayKey(Date())
        return MissionChip(mission: mission, done: done) {
            notify(done ? "오늘의 미션 완료! 내일 또 새 미션이 와요."
                        : "오늘의 미션은 ‘\(mission.title)’! 찍으면 +\(DailyMission.bonus) EXP를 더 받아요.")
        }
        .disabled(blocked)
    }

    private func placement(_ candidate: MoriPlacement, size: CGSize, insets: EdgeInsets) -> CGPoint {
        let bounds = candidate.clamped(width: Double(size.width), height: Double(size.height),
                                       top: Double(insets.top + 80), bottom: Double(insets.bottom + 90),
                                       radius: Double(moriSize / 2))
        return CGPoint(x: CGFloat(bounds.x) * size.width, y: CGFloat(bounds.y) * size.height)
    }

    private func floatingMori(size: CGSize, insets: EdgeInsets) -> some View {
        let resting = placement(MoriPlacement(x: savedMoriX, y: savedMoriY), size: size, insets: insets)
        let current = dragPoint ?? resting
        let viewportAspect = size.width / max(1, size.height)
        // The picked friend is drawn into the photo exactly where and as big as it floats.
        let spot = CompanionSpot(center: CGPoint(x: resting.x / max(1, size.width), y: resting.y / max(1, size.height)),
                                 width: moriSize / max(1, size.width))
        let slop: CGFloat = 18
        // One gesture decides everything: short press = shutter, hold then drag = move.
        let press = DragGesture(minimumDistance: 0, coordinateSpace: .named("cameraViewport"))
            .updating($pressActive) { _, state, _ in state = true }
            .onChanged { value in
                if pressSpoiled { return }
                if moving {
                    // Use translation from the resting center, not the finger location: no jump on pickup.
                    let candidate = MoriPlacement(x: Double((resting.x + value.translation.width) / max(1, size.width)),
                                                  y: Double((resting.y + value.translation.height) / max(1, size.height)))
                    dragPoint = placement(candidate, size: size, insets: insets)
                } else if hypot(value.translation.width, value.translation.height) > slop {
                    holdTask?.cancel()   // a swipe, not a hold
                }
            }
            .onEnded { value in
                holdTask?.cancel()
                if pressSpoiled { return }
                if moving {
                    let candidate = MoriPlacement(x: Double((resting.x + value.translation.width) / max(1, size.width)),
                                                  y: Double((resting.y + value.translation.height) / max(1, size.height)))
                    let end = placement(candidate, size: size, insets: insets)
                    savedMoriX = Double(end.x / max(1, size.width))
                    savedMoriY = Double(end.y / max(1, size.height))
                    moveHintSeen = true
                    UISelectionFeedbackGenerator().selectionChanged()
                } else if hypot(value.translation.width, value.translation.height) <= slop {
                    // a tap: take a photo, or stop the video that is running
                    if camera.isRecording { camera.stopRecording() } else { takePhoto(aspect: viewportAspect, spot: spot) }
                } else if abs(value.translation.height) > abs(value.translation.width) {
                    // a quick vertical swipe: down starts a video, up stops it
                    if value.translation.height > 50, !camera.isRecording { startVideo() }
                    else if value.translation.height < -50, camera.isRecording { camera.stopRecording() }
                }
                moving = false
                dragPoint = nil
            }
        return ZStack {
            Group {
                if let companion {
                    FloatingFriend(size: moriSize, expression: face, floats: !moving) {
                        SpeciesPortrait(species: companion, live: moriAwake, pattern: outfit.worn, expression: face)
                            .afterglow(afterglow)
                    }
                } else if let baby = floater?.baby {
                    FloatingFriend(size: moriSize, expression: face, floats: !moving) {
                        BreedPortrait(breed: baby, stage: baby.stage(moments: garden.snapshot.moments), live: moriAwake,
                                      pattern: outfit.worn, expression: face)
                            .afterglow(afterglow)
                    }
                } else {
                    // Only until the first friend arrives (bottles never take the last one): the bloom daisy.
                    FloatingFriend(size: moriSize * 0.8, expression: face, floats: !moving) {
                        Image("Daisy").resizable().scaledToFit()
                    }
                }
            }
            // A live 3D view casts no SwiftUI shadow: a soft dark spot behind it does.
            .background {
                Circle().fill(.black.opacity(0.3)).blur(radius: 11).scaleEffect(0.82).offset(y: 9)
            }
            if processing || camera.isCapturing { ProgressView().tint(.white).scaleEffect(0.75) }
            if let pop = growthPop, !moving {
                GrowthPopView(pop: pop).id(pop.id)
                    .offset(y: moriSize / 2 + 34)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
            if camera.isRecording, let started = camera.recordingStarted {
                Circle().stroke(.red.opacity(0.9), lineWidth: 3).frame(width: moriSize + 10, height: moriSize + 10)
                    .allowsHitTesting(false)
                HStack(spacing: 4) {
                    Circle().fill(.red).frame(width: 6, height: 6)
                    Text(timerInterval: started...started.addingTimeInterval(ClipWriter.maxSeconds), countsDown: false)
                        .monospacedDigit()
                }
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.black.opacity(0.55), in: Capsule()).foregroundStyle(.white)
                .offset(y: -moriSize / 2 - 16).allowsHitTesting(false)
            }
            if moving {
                Text("여기에 둘까?").font(.system(size: 9, weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.black.opacity(0.5), in: Capsule()).foregroundStyle(.white)
                    .offset(y: -moriSize / 2 - 12).allowsHitTesting(false)
            }
        }
        .frame(width: moriSize, height: moriSize)
        .contentShape(Circle())
        .scaleEffect(moving ? 1.10 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: moving)
        .gesture(press)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(heroName), 사진 촬영")
        .accessibilityValue("레벨 \(heroGrowth.level)")
        .accessibilityHint("두 번 탭하면 촬영합니다. 화면에서 꾹 누르고 끌면 이동하고, 두 손가락으로 벌리면 커집니다.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { takePhoto(aspect: viewportAspect, spot: spot) }
        .accessibilityAction(named: camera.isRecording ? "동영상 멈추기" : "동영상 찍기") {
            if camera.isRecording { camera.stopRecording() } else { startVideo() }
        }
        .accessibilityAction(named: "크게") { savedMoriScale = MoriSize.clamped(savedMoriScale + 0.2) }
        .accessibilityAction(named: "작게") { savedMoriScale = MoriSize.clamped(savedMoriScale - 0.2) }
        .accessibilityAction(named: "중앙 아래로 이동") {
            savedMoriX = MoriPlacement.initial.x
            savedMoriY = MoriPlacement.initial.y
        }
        .position(current)
    }

    private func takePhoto(aspect: CGFloat, spot: CompanionSpot) {
        guard canCapture else {
            if !camera.isRunning { notify("카메라를 켜면 모리를 눌러 촬영할 수 있어요.") }
            else if !garden.ready { notify("카메라가 아직 준비 중이에요. 잠시 후 다시 눌러 주세요.") }
            else if processing || camera.isCapturing {
                // a quick second tap: say why nothing happened instead of staying silent
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.5)
                notify("방금 사진을 저장하는 중이에요")
            }
            return
        }
        processing = true
        closeEyes()
        // The shutter answers the moment the friend is tapped, not after the photo is processed.
        flashShutter()
        let capturedMode = mode, stamp = dateStamp, together = companionInPhoto ? sticker() : nil
        // Look up where we are while the shutter works, so the photo does not wait for GPS.
        let placeLookup: Task<PhotoLocation?, Never>? = savePlace ? Task { await locator.quickLocation() } : nil
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        camera.capture(flash: flash) { result in
            switch result {
            case .success(let data): Task {
                let place = await placeLookup?.value
                await process(data, mode: capturedMode, stamp: stamp, aspect: aspect, sticker: together, spot: spot, place: place)
            }
            case .failure(let error): processing = false; calmDown(); notify(error.localizedDescription)
            }
        }
    }

    /// First launch: one of the 5 characters of the 시군구 the user is in, at random. The place comes first: the 모리
    /// waits until the 시군구 is found. Without it (permission, no signal, outside Korea) the user chooses: allow
    /// location, try again, or a 모리 from anywhere.
    private func meetFriend() async {
        // Once per install: sending the first friend away later does not start the first meeting again.
        guard !friends.hasMetStarter, firstMeeting != .looking else { return }
        firstMeeting = .looking
        switch await locator.currentRegion() {
        case .success(let region):
            firstMeeting = nil
            guard !friends.hasMetStarter else { return }
            var generator = SystemRandomNumberGenerator()
            let friend = region.drawStarter(using: &generator)
            start(with: friend, region: region)
            newFriend = NewFriend(species: friend, region: region, kind: .starter)
        case .failure(let failure):
            firstMeeting = .trouble(failure)
        }
    }

    /// The user chose a 모리 from anywhere instead of waiting for the place.
    private func meetAnywhere() {
        firstMeeting = nil
        guard !friends.hasMetStarter else { return }
        var generator = SystemRandomNumberGenerator()
        let friend = Regions.randomStarter(using: &generator)
        start(with: friend, region: nil)
        // After the question sheet has gone (one sheet at a time).
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            newFriend = NewFriend(species: friend, region: nil, kind: .starter, note: "동네를 몰라서 아무 동네에서 한 모리가 왔어요.")
        }
    }

    /// 기본 모리 is gone: whatever EXP it had grown joins the first friend, once.
    private func mergeMori() {
        guard garden.ready, !UserDefaults.standard.bool(forKey: "moriMerged"), let first = friends.starter else { return }
        friends.absorb(garden.snapshot.experience, id: first.id)
        UserDefaults.standard.set(true, forKey: "moriMerged")
        if companionRaw.isEmpty { companionRaw = Floater.tag(first) }
        WidgetBridge.refresh()
    }

    private func start(with friend: Species, region: Region?) {
        districtRaw = region?.id ?? ""
        assignedRaw = friend.id
        companionInPhoto = true
        firstShotPending = true
        friends.setStarter(friend, origin: region?.title)
        // The new friend sits on the shutter right away, so the very first photo is taken together.
        companionRaw = friends.starter.map(Floater.tag) ?? friend.id
        friends.addSeasonFriends()
    }

    /// A new season's friend comes to everyone who already has a first friend, once (봄이면 보미, …).
    private func welcomeSeasonFriends() {
        guard friends.hasMetStarter, newFriend == nil else { return }
        let came = friends.addSeasonFriends()
        if let first = came.first { notify("계절 모리 \(LetterWords.withSubject(first.name)) 찾아왔어요! 모리 상자에서 만나 봐요.") }
    }

    /// The first talk of the day, once something was heard.
    private func rewardFirstTalk(_ turns: Int) {
        guard turns > 0 else { return }
        let exp = DailyActivity.shared.giveTalk(garden: garden, floating: companionRaw)
        guard exp > 0 else { return }
        let name = talkPet.name
        Task {
            try? await Task.sleep(for: .seconds(4))
            notify("오늘 처음 이야기했어요 · \(name) +\(exp) EXP")
        }
    }

    // MARK: Nearby (근처 친구 찾기)

    /// Changes whenever finding should start, stop or tell a different 모리.
    private var nearbyKey: String {
        guard nearbyMeetOn, scenePhase == .active, sheet == nil else { return "off" }
        return "\(floater?.tag ?? "")|\(heroName)|\(heroGrowth.level)"
    }

    /// The kind of the floating 모리 (a baby shows as the kind it takes its shape from).
    private var moriKind: String? {
        switch floater {
        case .friend(let friend): return friend.species
        case .baby(let baby): return baby.mother?.id ?? baby.parentA
        case nil: return nil
        }
    }

    private var friendCodes: Set<String> {
        Set(social.friends.filter { $0.status == "friend" }.compactMap(\.friend_code))
            .union(social.friends.filter { $0.status == "sent" }.compactMap(\.friend_code))
    }

    private func updateNearby() async {
        guard nearbyKey != "off" else { finder.stop(); return }
        if social.profile == nil { await social.refresh() }
        guard let code = social.profile?.friend_code else {
            notify("서버에 연결하면 근처 친구를 찾을 수 있어요.")
            nearbyMeetOn = false
            return
        }
        finder.start(name: social.profile?.nickname ?? "스쿠 친구", code: code, mori: moriKind,
                     moriName: floater == nil ? nil : heroName, level: floater == nil ? nil : heroGrowth.level)
    }

    private func askNearby(_ person: NearbyFinder.Person) {
        askedNearby.insert(person.code)
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        Task { notify(await social.add(code: person.code)) }
    }

    // MARK: Weather (날씨 효과)

    private var weatherShown: WeatherKind {
        guard weatherEffects else { return .clear }
        return WeatherKind(rawValue: weatherPreview) ?? weather.kind
    }

    /// The weather where the user is, at most every half hour, only while the effect is on.
    private func refreshWeather() async {
        guard weatherEffects, weatherPreview == "auto", let place = await locator.quickLocation() else { return }
        await weather.refresh(at: place)
    }

    // MARK: Walking (걸어서 자라기)

    /// Steps walked today together → EXP for the floating friend (1,000 steps +5, up to +30 a day). Asked only
    /// after a few photos, so the first launch is not a wall of permission prompts.
    private func creditSteps() async {
        guard floater != nil, let credit = await DailyActivity.shared.creditSteps(garden: garden, floating: companionRaw) else { return }
        try? await Task.sleep(for: .seconds(1.5))
        notify("오늘 \(credit.steps.formatted())걸음 같이 걸었어요 · \(heroName) +\(credit.exp) EXP")
    }

    // MARK: Workouts (운동하며 자라기)

    /// How Mori looks after a workout now, and when that wears off.
    private func refreshAfterglow() {
        let glow = WorkoutAfterglow()
        afterglow = glow.current()
        afterglowUntil = afterglow == nil ? nil : glow.ends()
    }

    /// Health's workouts are read (and watched) while the app is open, a few photos in, with 운동하며 자라기 on.
    private var watchingWorkouts: Bool {
        workoutGrowth && scenePhase == .active && garden.ready && garden.snapshot.moments >= 3
    }

    /// Today's workouts from Health → EXP for the floating friend (10 minutes +5, up to +30 a day, apart from steps).
    private func creditWorkouts() async {
        guard floater != nil, let credit = await DailyActivity.shared.creditWorkouts(garden: garden, floating: companionRaw) else { return }
        try? await Task.sleep(for: .seconds(3))
        notify("\(credit.summary.phrase) 같이 했어요 · \(heroName) +\(credit.exp) EXP")
    }

    // MARK: Talk (음성 대화)

    private func toggleTalk() {
        if talk.isOn {
            talk.stop()
            return
        }
        // Nothing said goes to the outside AI before the user agrees (once; iPhones with on-device AI never ask).
        if AIConsent.needsAsking(aiOn: talkOnline, onDevice: OnDeviceReplies.isAvailable) {
            askingAI = true
            return
        }
        startTalk()
    }

    private func startTalk() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        talkedOnce = true
        talk.useAI = talkOnline
        talk.useServer = AIConsent.mayUseServer(aiOn: talkOnline)
        let pet = talkPet
        notify("\(LetterWords.withAnd(pet.name)) 이야기 중 · 말풍선을 다시 누르면 끝나요")
        Task { await talk.start(pet) }
    }

    /// The bubble sits above the friend, kept on screen; when the friend floats near the top it goes below.
    private func talkBubble(size: CGSize, insets: EdgeInsets) -> some View {
        let spot = placement(MoriPlacement(x: savedMoriX, y: savedMoriY), size: size, insets: insets)
        let above = spot.y - moriSize / 2 - 56 > insets.top + 110
        return TalkBubble(name: talkPet.name, phase: talk.phase, heard: talk.heard, reply: talk.reply, color: talkPet.color)
            .frame(width: min(260, size.width - 32))
            .position(x: min(max(spot.x, 146), size.width - 146),
                      y: above ? spot.y - moriSize / 2 - 50 : spot.y + moriSize / 2 + 50)
            .allowsHitTesting(false)
    }

    // MARK: Video

    /// Swipe down on the floating friend: a short silent video with the Eternal look, up to 15 seconds.
    private func startVideo() {
        guard canCapture else {
            if !camera.isRunning { notify("카메라를 켜면 아래로 쓸어서 동영상을 찍을 수 있어요.") }
            return
        }
        // The look and the floating 모리 are fixed when recording starts: the clip, its poster, the album and the EXP
        // all use these (the controls are locked until it ends).
        let capturedMode = mode, capturedLook = look, capturedFriend = floater?.tag
        let placeLookup: Task<PhotoLocation?, Never>? = savePlace ? Task { await locator.quickLocation() } : nil
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        camera.startRecording(look: capturedLook) { result in
            switch result {
            case .success(let clip):
                Task {
                    let place = await placeLookup?.value
                    await keepClip(clip, mode: capturedMode, look: capturedLook, friend: capturedFriend, place: place)
                }
            case .failure(let error):
                notify(error.localizedDescription)
            }
        }
    }

    private func keepClip(_ clip: ClipWriter.Clip, mode: CaptureMode, look: FilmLook, friend: String?, place: PhotoLocation?) async {
        processing = true
        defer { processing = false }
        let moment = ProcessedPhoto(jpeg: clip.poster, isFood: false, bonus: 0,
                                    classificationNote: "동영상 \(max(1, Int(clip.seconds.rounded())))초")
        do {
            let gain = try await garden.add(moment, filter: look, mode: mode, location: place, video: clip.url, friend: friend)
            filmedOnce = true
            babies.load()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            react(.smile)
            notify("움직이는 순간도 냠! · +\(gain) EXP")
            if autoSave, let stored = garden.snapshot.photos.first, let url = garden.videoURL(for: stored) {
                do { try await PhotoLibraryWriter.saveVideo(url) }
                catch is PhotoLibraryWriter.NotAllowed { photosNotAllowed() }
                catch { notify("앱에는 저장했어요. \(error.localizedDescription)") }
            }
        } catch {
            try? FileManager.default.removeItem(at: clip.url)
            notify("동영상을 저장하지 못했어요. \(error.localizedDescription)")
        }
    }

    // MARK: Expressions — 평소 미소 → 찰칵(눈감기) → 사진에 맞는 반응 → 평소 미소

    /// The bar filling up under the friend, with the next change and any photo-count milestone, for a moment.
    private func showGrowth(from oldXP: Int, hasStages: Bool) {
        let before = GrowthRules.growth(for: oldXP), after = heroGrowth
        let together: Int?
        switch floater {
        case .friend(let friend): together = friend.photos
        case .baby(let baby): together = baby.together
        case nil: together = nil
        }
        let pop = GrowthPop(from: after.level > before.level ? 0 : Double(before.progress) / 100,
                            to: Double(after.progress) / 100,
                            note: GrowthNote.next(xp: heroXP, hasStages: hasStages),
                            milestone: GrowthNote.milestone(together: together))
        growthPopTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { growthPop = pop }
        growthPopTask = Task {
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.3)) { growthPop = nil }
        }
    }

    /// Changes the film look; the preview follows (`onChange(of: lookRaw)`) and the next photos use it.
    /// Everyone who can float on the camera, each by its own tag (two of the same kind are two choices).
    private var floaterChoices: [CameraOptionsPanel.Choice] {
        let mori = friends.friends.map { CameraOptionsPanel.Choice(id: Floater.tag($0), name: $0.name) }
        let babyChoices = babies.breeds.map { CameraOptionsPanel.Choice(id: Floater.tag($0), name: "아기 \($0.name)") }
        return mori + babyChoices
    }

    private func switchLook(to next: FilmLook) {
        guard next != look, !camera.isRecording else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        lookRaw = next.rawValue
        notify("\(next.rawValue) · \(next.note)")
    }

    /// A short white flash over the preview, like a shutter.
    private func flashShutter() {
        withAnimation(.easeOut(duration: 0.08)) { shutterFlash = true }
        Task { try? await Task.sleep(for: .milliseconds(140)); withAnimation(.easeIn(duration: 0.2)) { shutterFlash = false } }
    }

    private func closeEyes() {
        expressionTask?.cancel()
        expression = .shutter
    }

    private func calmDown() {
        expressionTask?.cancel()
        expression = .normal
    }

    private func react(_ face: MoriExpression) {
        expressionTask?.cancel()
        lastReaction = face
        expression = face
        expressionTask = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            expression = .normal
        }
    }

    private func focus(at point: CGPoint, viewport: CGSize) {
        guard camera.isRunning, !moving else { return }
        focusTask?.cancel()
        focusPoint = point
        let source = CGSize(width: 3, height: 4)   // portrait photo-preset feed
        let scale = max(viewport.width / source.width, viewport.height / source.height)
        let x = (point.x + (source.width * scale - viewport.width) / 2) / (source.width * scale)
        let y = (point.y + (source.height * scale - viewport.height) / 2) / (source.height * scale)
        camera.focus(at: CGPoint(x: min(1, max(0, y)), y: min(1, max(0, 1 - x))))
        focusTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            focusPoint = nil
        }
    }

    private func process(_ data: Data, mode: CaptureMode, stamp: Bool, aspect: CGFloat?, sticker: UIImage?, spot: CompanionSpot,
                         place: PhotoLocation?, takenAt: Date = Date(), takenZone: TimeZone = .current) async {
        defer { processing = false }
        do {
            // The floating friend grows (even when it is not drawn into the photo).
            let floating = self.floater
            let oldLevel = heroGrowth.level
            let oldXP = heroXP
            let result = try await pipeline.process(data: data, look: look, mode: mode, dateStamp: stamp, grain: filmGrain, aspectRatio: aspect, sticker: sticker, spot: spot,
                                                    takenAt: takenAt, takenZone: takenZone)
            let mission = DailyMission.of(Date())
            let missionHit = missionDoneDay != DailyMission.dayKey(Date()) && mission.matches(result.labels)
            let gain = try await garden.add(result, filter: look, mode: mode, location: place, extra: missionHit ? DailyMission.bonus : 0,
                                            friend: floating?.tag, takenAt: takenAt)
            babies.load()
            let newLevel = heroGrowth.level
            if missionHit { missionDoneDay = DailyMission.dayKey(Date()) }
            // Babies this user adopted write home about what they saw: only the subject word leaves the phone.
            let subjects = LetterWords.subjects(labels: result.labels, isFood: result.isFood)
            if !subjects.isEmpty { Task { await LetterWords.share(subjects) } }
            react(MoriExpression.reaction(isFood: result.isFood, bonus: result.bonus, leveledUp: newLevel > oldLevel,
                                          previous: lastReaction, roll: .random(in: 0..<1)))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if floating == nil {
                // No friend yet (only the daisy): nobody grows, so no EXP or level messages.
                notify("사진을 담았어요")
            } else {
                showGrowth(from: oldXP, hasStages: true)
                let firstTogether = firstShotPending
                if firstTogether { firstShotPending = false }
                notify(ShotMessage.text(name: heroName, together: true, firstTogether: firstTogether,
                                        mission: missionHit ? mission.title : nil, isFood: result.isFood,
                                        gain: gain, oldLevel: oldLevel, growth: heroGrowth))
                // Just came into bloom: say so, and whether breeding is open now (the 교배 chip shows then).
                if FriendGrowth.stage(level: GrowthRules.growth(for: oldXP).level) != .bloom, heroGrowth.level >= FriendGrowth.bloomLevel {
                    let name = heroName, canBreed = breedReady
                    Task {
                        try? await Task.sleep(for: .seconds(3.5))
                        notify(canBreed ? "🌼 \(name) 만개! 이제 교배할 수 있어요. 위쪽 ‘교배할 수 있어요’를 눌러 봐요."
                                        : "🌼 \(name) 만개! 만개한 모리가 하나 더 있으면 교배할 수 있어요.")
                    }
                }
                // Now and then the sea brings a bottle with a friend not met yet (the first after a few photos).
                if drift.photoTaken(friends: friends) != nil {
                    bottleClock = Date()
                    Task {
                        try? await Task.sleep(for: .seconds(7))
                        notify(friends.friends.count <= 2 ? "유리병 하나가 떠밀려 왔어요! 위쪽 유리병을 눌러 열어 봐요."
                                                         : "유리병 하나가 떠밀려 왔어요!")
                    }
                }
            }
            if autoSave {
                do { try await PhotoLibraryWriter.save(result.jpeg, date: takenAt, location: savePlace ? place : nil) }
                catch is PhotoLibraryWriter.NotAllowed { photosNotAllowed() }
                catch { notify("앱에는 저장했어요. \(error.localizedDescription)") }
            }
            if let place { await explore(place) }
        } catch { calmDown(); notify("저장하지 못했어요. \(error.localizedDescription)") }
    }

    /// Saving to Photos is on by default; if the user says no, say so once and turn it off instead of every photo.
    private func photosNotAllowed() {
        autoSave = false
        notify("사진 앱 저장 권한이 없어서 자동 저장을 껐어요. 앱 앨범에는 그대로 있어요. 설정에서 다시 켤 수 있어요.")
    }

    /// 동네 탐험: the first photo in a 시군구 not visited yet stamps it in the collection.
    /// New characters come only from glass bottles (adopted, or brought by the sea).
    private func explore(_ place: PhotoLocation) async {
        guard let region = await locator.region(at: place), Exploration.record(region) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        if drift.visited(region, home: districtRaw.isEmpty ? nil : districtRaw, friends: friends) != nil {
            notify("\(region.title) 첫 방문 도장! 내일 이 동네 모리가 유리병을 타고 와요.")
            // A good moment to ask: the user now waits for something to arrive. Then schedule its notification.
            await LocalNotifier.askIfNeeded()
            await LocalNotifier.rescheduleDrift(drift.bottles)
        } else {
            notify("\(region.title) 첫 방문 도장! 도감에 찍혔어요. (\(Exploration.load().visited.count)/\(Regions.all.count))")
        }
    }

    private func notify(_ message: String) {
        toastTask?.cancel()
        withAnimation { toast = message }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation { toast = nil }
        }
    }
}
