import SwiftUI
import UIKit

struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("dateStamp") private var dateStamp = true
    @AppStorage("filmGrain") private var filmGrain = true
    @AppStorage("showGrid") private var showGrid = false
    @AppStorage("stepGrowth") private var stepGrowth = true
    @AppStorage("workoutGrowth") private var workoutGrowth = true
    @AppStorage("weatherEffects") private var weatherEffects = true
    @AppStorage("weatherPreview") private var weatherPreview = "auto"
    @AppStorage("autoSave") private var autoSave = true
    @AppStorage("assignedCompanion") private var assignedRaw = ""
    @ObservedObject private var friends = FriendStore.shared
    @ObservedObject private var babies = BreedStore.shared
    /// Who floats on the camera (`Floater` tag); the account card shows that one.
    @AppStorage("companion") private var companionRaw = ""
    @AppStorage("district") private var districtRaw = ""
    @AppStorage("unlockAllFriends") private var unlockAll = false
    @AppStorage("savePlace") private var savePlace = true
    @AppStorage("bottleFastMode") private var bottleFast = false
    @AppStorage(OperatorMode.key) private var operatorOn = false
    @AppStorage("talkOnline") private var talkOnline = true
    @State private var askingAI = false
    @AppStorage("localAlerts") private var localAlerts = true
    @AppStorage("shareMoments") private var shareMoments = true
    @State private var accountID: String?
    @State private var anonymous = true
    @State private var email: String?
    @State private var provider: String?
    @StateObject private var locator = DistrictLocator()
    @State private var finding = false
    @State private var note: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { AccountScreen() } label: {
                        HStack(spacing: 14) {
                            Group {
                                if let baby = floater?.baby {
                                    BreedPortrait(breed: baby, adult: true).padding(4)
                                } else {
                                    Image(floater?.species?.assetName ?? "Companion-mori").resizable().scaledToFit()
                                }
                            }
                            .frame(width: 52, height: 52)
                            .background(Glass.row, in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(anonymous ? "계정 이어 두기" : "내 계정").font(.headline)
                                Text(accountLabel).font(.footnote).foregroundStyle(.secondary)
                                Text(friendsLabel).font(.caption).foregroundStyle(Palette.sage)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }.listRowBackground(Glass.row)
                .task { await refreshAccount() }
                Section {
                    row("카메라", icon: "camera.fill", color: Glass.moss, value: dateStamp ? "날짜 인쇄" : "") { cameraPage }
                    if SupabaseConfig.isConfigured {
                        row("유리병 · 편지", icon: "envelope.fill", color: Glass.sea, value: shareMoments ? "사진 주제 보냄" : "") { bottlePage }
                    }
                    row("대화", icon: "bubble.left.fill", color: Glass.amber, value: replyLabel) { talkPage }
                    row("알림", icon: "bell.fill", color: Glass.clay, value: localAlerts ? "켬" : "끔") { alertsPage }
                }.listRowBackground(Glass.row)
                Section {
                    row("SCOO 안내", icon: "book.fill", color: Glass.stone) { guide }
                    row("개인정보 처리방침", icon: "lock.fill", color: Glass.stone) { PrivacyScreen() }
                    Button("iPhone 설정 열기") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                }.listRowBackground(Glass.row)
                if operatorOn {
                    Section {
                        row("운영자 모드", icon: "testtube.2", color: Glass.stone.opacity(0.6)) { testTools }
                    }.listRowBackground(Glass.row)
                }
                Section { HStack { Text("SCOO").font(.headline); Spacer(); Text("0.3 · CCD").font(.caption2).foregroundStyle(.secondary) } }.listRowBackground(Color.clear)
            }.glassSheet()
                .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("완료") { dismiss() } } }
        }
    }

    private func row<Destination: View>(_ title: String, icon: String, color: Color, value: String = "",
                                        @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink { destination() } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(color, in: RoundedRectangle(cornerRadius: 8))
                Text(title)
                Spacer()
                Text(value).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var replyLabel: String {
        !talkOnline ? "앱 안 대답" : (OnDeviceReplies.isAvailable ? "기기 안 AI" : "서버 AI")
    }

    private func page<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        Form { content() }
            .glassSheet()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }

    private var cameraPage: some View {
        page("카메라") {
            Section {
                Toggle("걸어서 자라기", isOn: $stepGrowth)
            } footer: { Text("iPhone이 센 오늘 걸음 수만큼 떠 있는 모리가 자라요(1,000걸음마다 +5, 하루 최대 +30 EXP). 걸음 수는 이 iPhone 안에서만 읽고 어디에도 보내지 않아요. 하루 처음 이야기하면 +10, 모리 화면에서 처음 쓰다듬으면 +5도 받아요.") }.listRowBackground(Glass.row)
            Section {
                Toggle("운동하며 자라기", isOn: $workoutGrowth)
            } footer: { Text("Apple Watch 운동 앱 등으로 건강 앱에 남은 오늘의 운동(수영·달리기·자전거·요가…)만큼 떠 있는 모리가 자라요(10분마다 +5, 하루 최대 +30 EXP, 걸음 수와 별도). 운동 기록은 이 iPhone 안에서만 읽고 어디에도 보내지 않아요. 켜 두면 모리 화면 메뉴에 '모리랑 운동한 날' 달력도 나와요.") }.listRowBackground(Glass.row)
            Section {
                Toggle("날씨 효과", isOn: $weatherEffects)
                if weatherEffects {
                    Picker("미리보기", selection: $weatherPreview) {
                        Text("지금 날씨").tag("auto")
                        Text("눈").tag("snow")
                        Text("비").tag("rain")
                    }
                }
            } footer: { Text("지금 있는 곳에 눈이 오면 카메라 위로 눈이 내리고, 비가 오면 렌즈에 빗방울이 맺혀요. 사진에는 찍히지 않아요. 날씨를 알려고 대략 위치(약 10km 단위)를 Open-Meteo에 보내고, 30분에 한 번만 물어봐요. ‘눈’·‘비’를 고르면 날씨와 상관없이 그 효과를 미리 볼 수 있어요.") }.listRowBackground(Glass.row)
            Section {
                Toggle("격자 보기", isOn: $showGrid)
            } footer: { Text("화면을 3×3으로 나누는 선을 보여 줘요. 사진에는 찍히지 않아요. 촬영 모드 메뉴에서도 켜고 끌 수 있어요.") }.listRowBackground(Glass.row)
            Section {
                Toggle("날짜 인쇄", isOn: $dateStamp)
            } footer: { Text("사진 오른쪽 아래에 찍은 날짜를 새겨요.") }.listRowBackground(Glass.row)
            Section {
                Toggle("필름 입자(그레인)", isOn: $filmGrain)
            } footer: { Text("필터마다 다른 아주 고운 필름 입자를 사진에 얹어요. 끄면 색감과 부드러움은 그대로고 입자만 빠져요. 찍을 때 적용돼서 화면 미리보기에는 보이지 않아요.") }.listRowBackground(Glass.row)
            Section {
                Toggle("사진 앱에도 자동 저장", isOn: $autoSave)
            } footer: { Text("앱 앨범에는 항상 저장해요. 기본으로 켜져 있고, 처음 저장할 때 사진 추가 권한을 한 번 물어봐요.") }.listRowBackground(Glass.row)
            Section {
                Toggle("찍은 자리를 지도에 남기기", isOn: $savePlace)
            } footer: { Text("위치는 이 iPhone 안에만 저장돼 지도 방명록에 보여요.") }.listRowBackground(Glass.row)
        }
    }

    private var bottlePage: some View {
        page("유리병 · 편지") {
            Section {
                Toggle("아기 편지에 사진 주제 넣기", isOn: $shareMoments)
            } footer: { Text("입양한 아기가 처음 편지를 쓸 때 ‘하늘·고양이·꽃’ 같은 정해진 단어만 들어가요. 사진은 보내지 않아요.") }.listRowBackground(Glass.row)
        }
    }

    private var talkPage: some View {
        page("대화") {
            Section {
                LabeledContent("이 iPhone의 대답", value: talkOnline && OnDeviceReplies.isAvailable ? "기기 안 AI (무료)" : replyLabel)
                Toggle("AI로 대답하기", isOn: Binding(get: { talkOnline }, set: setTalkOnline))
                if !OnDeviceReplies.isAvailable, let agreed = AIConsent.date() {
                    LabeledContent("바깥 AI 사용 동의", value: agreed.formatted(date: .abbreviated, time: .omitted))
                }
            } footer: {
                Text("카메라 위 말풍선을 누르면 떠 있는 모리와 목소리로 이야기해요. 녹음은 남기지 않아요. 기기 안 AI가 있는 iPhone은 대답이 iPhone 안에서 만들어져요. 그 밖의 iPhone은 처음 켤 때 동의를 받은 뒤에만 말한 글자를 스쿠 서버를 거쳐 OpenAI로 보내고, 대화 내용은 저장하지 않아요. 끄면 동의도 거둬지고 앱 안의 간단한 대답만 해요.")
            }.listRowBackground(Glass.row)
        }
        .sheet(isPresented: $askingAI) {
            AIConsentSheet(petName: "모리", agree: {
                AIConsent.agree()
                talkOnline = true
                askingAI = false
            }, decline: {
                askingAI = false
            })
        }
    }

    /// Turning AI replies on asks first (when the reply would leave the iPhone); turning them off takes the agreement back.
    private func setTalkOnline(_ on: Bool) {
        if on {
            if AIConsent.needsAsking(aiOn: true, onDevice: OnDeviceReplies.isAvailable) { askingAI = true } else { talkOnline = true }
        } else {
            talkOnline = false
            AIConsent.withdraw()
        }
    }

    private var alertsPage: some View {
        page("알림") {
            Section {
                Toggle("유리병·편지 알림", isOn: $localAlerts)
                    .onChange(of: localAlerts) { _, on in Task { await updateAlerts(on) } }
            } footer: { Text("유리병이 도착할 때와 보낸 아기가 편지를 쓸 때 알려 줘요. 이 iPhone이 스스로 맞춰 두는 알림이에요.") }.listRowBackground(Glass.row)
        }
    }

    private var guide: some View {
        Form {
                Section("대화 모드") {
                    Text("카메라 위쪽 말풍선을 누르면 떠 있는 모리와 목소리로 이야기해요. 목소리는 iPhone에서 글자로 바뀌고, 녹음은 남기지 않아요. ‘AI로 대화하기’를 켜면 Apple Intelligence가 되는 iPhone은 기기 안 AI가 대답해서 아무것도 밖으로 나가지 않아요. 그 밖의 iPhone에서는 처음 한 번 동의를 받은 뒤에만 그 글자를 스쿠 서버를 거쳐 OpenAI로 보내 대답을 만들고, 대화 내용은 저장하지 않아요. 끄면 앱 안의 간단한 대답만 해요.")
                    Text("유리병·편지 알림은 이 iPhone이 스스로 맞춰 두는 알림이라 서버를 거치지 않아요.")
                    Text("유리병은 모르는 사람끼리 이름 없이 오가요. 입양한 아기가 처음 가족에게 편지를 쓸 때, 내가 찍은 사진의 주제 단어(하늘·고양이·꽃 같은 정해진 단어)만 들어가요.")
                }.listRowBackground(Glass.row).font(.footnote)
                Section("필터") {
                    Text("옛날 콤팩트 디카(CCD) 느낌의 필터 여섯 가지예요. 카메라 왼쪽 위 이름을 누르거나 촬영 모드 메뉴에서 바꿔요.").font(.footnote)
                    ForEach(FilmLook.allCases) { look in
                        HStack { Text(look.rawValue).italic(); Spacer(); Text(look.note).foregroundStyle(.secondary) }.font(.footnote)
                    }
                    Text("사진에는 찍은 날짜가 함께 저장돼요. 사진 앱에도 그날 날짜(장소를 켰다면 장소도)로 들어가요.").font(.footnote)
                }.listRowBackground(Glass.row)
                Section("작은 모리") {
                    Text("카메라 위에 떠 있는 모리를 짧게 누르면 촬영해요. 0.35초 동안 꾹 누른 뒤 끌면 위치를 옮길 수 있어요. 화면 왼쪽 위 이름을 누르면 성장 기록이 열려요.")
                    Text("전국 시군구마다 다섯 모리가 살아요. 처음 켤 때 있는 곳의 다섯 모리 중 한 마리가 찾아오고, 위치를 쓸 수 없으면 랜덤이에요. 다른 모리는 하루 한 번 유리병 입양으로 만나요.")
                    Text("처음엔 첫 모리가 카메라에 떠 있어요. 촬영 모드 메뉴의 ‘떠 있는 모리’에서 다른 모리나 아기로 바꿀 수 있어요. ‘사진에 같이 찍기’를 켜면 떠 있던 자리 그대로 사진에도 함께 찍히고, 끄면 화면에만 떠 있어요.")
                    Text("찍는 순간 모리는 눈을 감고, 사진이 저장되면 표정으로 반응해요. 음식은 냠냠, 빛과 디테일이 좋으면 감탄, 레벨이 오르면 방긋, 그 밖에는 방긋이나 깜짝이에요.")
                    Text("자동 모드는 Apple Vision을 이용해 기기 안에서 음식 여부를 추정해요. 잘못 분류되면 촬영 전 음식 또는 일상 모드를 직접 골라 주세요.")
                    Text("사진 보너스는 빛과 픽셀의 변화를 계산해요. 미적 감동이나 사진의 예술성을 평가하는 AI는 아직 연결하지 않았어요.")
                }.listRowBackground(Glass.row).font(.footnote)
                Section("내 사진, 내 기기에") {
                    Text("사진과 마리모 기록은 이 iPhone의 앱 보관함에 저장돼요. 사진은 서버로 보내지 않고, 광고·분석 SDK가 없어요. 서버에는 유리병·친구·편지, 입양한 아기 편지용 사진 주제 단어, 대화 모드의 글자(켰을 때)만 오가요. 동네 친구를 찾을 때 구 이름은 Apple 지도 서비스에서 받아와요. ‘찍은 자리를 지도에 남기기’를 켜면 사진마다 찍은 위치가 이 iPhone 안에만 저장돼 지도 방명록에 보여요. 앱을 삭제하면 보관함도 사라져요. 중요한 사진은 사진 앱에 저장해 주세요.").font(.footnote)
                    Button("iPhone 설정 열기") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                }.listRowBackground(Glass.row)
        }
        .glassSheet()
        .navigationTitle("SCOO 안내").navigationBarTitleDisplayMode(.inline)
    }

    private var testTools: some View {
        Form {
                Section {
                    NavigationLink { OperatorReportsScreen() } label: {
                        Label("신고 처리", systemImage: "exclamationmark.bubble")
                    }
                } footer: {
                    Text("신고된 편지를 보고, 그대로 두거나 지우거나 보낸 사람을 7일 동안 멈출 수 있어요.")
                }.listRowBackground(Glass.row)
                Section {
                    LabeledContent("지금 동네", value: Regions.resolve(districtRaw)?.title ?? (districtRaw.isEmpty ? "정해지지 않음" : districtRaw))
                    LabeledContent("첫 모리", value: friends.starter?.name ?? (friends.hasMetStarter ? "떠나보냄" : "아직 없음"))
                    LabeledContent("가진 모리", value: "\(friends.friends.count)마리")
                    Button(finding ? "위치 확인 중…" : "내 위치로 다시 찾기") { Task { await findByLocation() } }.disabled(finding)
                    Menu("동네를 직접 골라서 받기") {
                        ForEach(Province.allCases) { province in
                            Menu(province.rawValue) {
                                ForEach(Regions.of(province)) { region in
                                    Button("\(region.name) · \(region.candidateSpecies.map(\.name).joined(separator: "·"))") { receive(in: region) }
                                }
                            }
                        }
                    }
                    Button("랜덤으로 다시 받기") { receiveRandom() }
                    Toggle("모든 모리 열기 (교배 테스트)", isOn: $unlockAll)
                    Toggle("유리병 빠르게 (1분 배송 테스트)", isOn: $bottleFast)
                    if let note { Text(note).font(.footnote) }
                } header: { Text("동네 모리") } footer: {
                    Text("처음엔 지금 있는 시군구의 다섯 모리 중 한 마리만 와요. 더 많은 모리는 하루 한 번 유리병 입양으로 만나요. 다시 받으면 첫 모리만 바뀌고 사진과 성장 기록, 다른 모리는 그대로예요. ‘모든 모리 열기’를 켜면 교배 화면에서 \(Species.all.count)종을 모두 고를 수 있어요. 운영자 계정에만 보이고, 1분 배송과 하루 여러 번 띄우기는 서버도 운영자에게만 허락해요.")
                }.listRowBackground(Glass.row)
        }
        .glassSheet()
        .navigationTitle("운영자 모드").navigationBarTitleDisplayMode(.inline)
    }

    private func updateAlerts(_ on: Bool) async {
        guard on else { await LocalNotifier.cancelAll(); return }
        await LocalNotifier.askIfNeeded()
        await LocalNotifier.rescheduleDrift(DriftStore.shared.bottles)
        let bottles = BottleStore.preferred()
        if !bottles.isOnline || accountID != nil { await bottles.load() }
    }

    private func refreshAccount() async {
        let client = SupabaseClient.shared
        accountID = await client.currentUserID
        anonymous = await client.isAnonymous
        email = await client.email
        provider = await client.provider
        await OperatorMode.refresh()
    }

    /// The Mori on the camera now: the picked one, else the first friend, the oldest one or a baby. Not only the
    /// first friend: after that one leaves in a bottle the others are still here.
    private var floater: Floater? { Floater.current(companionRaw, babies: babies.breeds) }

    private var friendsLabel: String {
        guard let name = floater?.name else { return "아직 모리가 없어요" }
        let count = friends.friends.count + babies.breeds.count
        if count > 1 { return "\(name) 외 \(count - 1)마리와 함께" }
        return "\(name)\(Self.withParticle(name)) 함께"
    }

    /// 와 after a vowel, 과 after a final consonant (쿠르와, 포실과).
    static func withParticle(_ word: String) -> String {
        guard let last = word.unicodeScalars.last?.value, (0xAC00...0xD7A3).contains(last) else { return "와" }
        return (last - 0xAC00) % 28 == 0 ? "와" : "과"
    }

    private var accountLabel: String {
        guard let id = accountID else { return "아직 연결 안 됨" }
        if anonymous { return "익명 · \(id.prefix(8))" }
        let names = ["apple": "Apple", "google": "Google", "kakao": "카카오"]
        let name = provider.flatMap { names[$0] } ?? "로그인"
        return "\(name) · \(email ?? String(id.prefix(8)))"
    }

    /// Testing: draw the first friend again from a place's 5 (other friends stay).
    private func receive(in region: Region) {
        var generator = SystemRandomNumberGenerator()
        let friend = region.drawStarter(using: &generator)
        districtRaw = region.id
        assignedRaw = friend.id
        friends.setStarter(friend, origin: region.title)
        note = "\(region.title)의 다섯 모리 중 \(friend.name)"
    }

    private func receiveRandom() {
        var generator = SystemRandomNumberGenerator()
        let friend = Regions.randomStarter(using: &generator)
        districtRaw = ""
        assignedRaw = friend.id
        friends.setStarter(friend, origin: nil)
        note = "랜덤 · \(friend.name)"
    }

    private func findByLocation() async {
        finding = true
        defer { finding = false }
        switch await locator.currentRegion() {
        case .success(let region): receive(in: region)
        case .failure(let failure): note = failure.reason
        }
    }
}
