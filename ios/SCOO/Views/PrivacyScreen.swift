import SwiftUI

/// 개인정보 처리방침, inside the app (also needed for the App Store listing).
struct PrivacyScreen: View {
    private struct Part: Identifiable {
        let title: String
        let lines: [String]
        var id: String { title }
    }

    private let parts: [Part] = [
        Part(title: "이 iPhone에만 남는 것", lines: [
            "찍은 사진·동영상과 성장 기록, 지도 방명록의 사진 위치는 이 iPhone의 앱 보관함에만 저장돼요. 서버로 보내지 않아요.",
            "사진이 음식인지, 하늘·고양이 같은 무엇이 찍혔는지는 iPhone 안에서 판단해요.",
            "대화 모드의 목소리는 녹음하지 않고 iPhone에서 글자로 바꿔요.",
            "운동하며 자라기(켰을 때만): 건강 앱의 오늘 운동(종류·시간·거리·칼로리)과 걸음 수를 이 iPhone 안에서만 읽어 모리를 키워요. 어디에도 보내지 않아요.",
            "옷 입히기: 찍은 옷 사진에서 iPhone 안에서 옷만 떼어 무늬만 남기고, 원본 사진은 남기지 않아요.",
            "위젯과 Apple Watch에는 떠 있는 모리의 그림·이름·레벨만 이 iPhone에서 직접 건네요.",
            "Apple Watch 앱은 같이 한 운동을 건강 앱에 운동으로 저장해요. 밖에서 달리기·걷기·자전거를 할 때 거리를 재려고 GPS를 쓰지만 경로는 저장하지 않아요.",
        ]),
        Part(title: "서버에 저장하는 것", lines: [
            "계정: 익명 계정 번호, 이어 붙인 로그인(Google·카카오·Apple)과 그 이메일, 닉네임, 친구 코드, 친구에게 보일 캐릭터.",
            "유리병: 보낸 아기의 부모 캐릭터와 출신 구, 보낸 시각과 도착 시각. 상대가 누군지는 서로 보이지 않아요.",
            "입양한 아기 편지: 새 가족이 찍은 사진의 주제 단어(하늘·고양이 등 정해진 11개)만. 사진은 보내지 않아요.",
            "친구와 편지: 친구 관계, 친구에게 보낸 글·스티커·사진, 신고와 차단 기록.",
            "신고된 편지는 운영자가 글·스티커·사진을 확인해 그대로 두거나 지우고, 필요하면 보낸 사람이 한동안 편지와 친구 요청을 보내지 못하게 해요. 신고 기록에는 편지의 글이 남아요.",
            "하루 사용 횟수(교배 그림, 대화 모드 대답). 대화 내용 자체는 저장하지 않아요.",
            "알림을 켰을 때: 이 iPhone에 알림을 보내기 위한 기기 토큰.",
            "주변 친구 보기(켰을 때만): 100m 단위로 줄인 대략 위치를 친구에게만 보여 주고, 끄거나 30분이 지나면 지워져요.",
            "근처에서 친구 추가·카메라의 근처 친구 찾기: 그 화면을 열었거나 켠 동안에만 근처 iPhone에 닉네임, 친구 코드, 키우는 모리(종류·이름·레벨)를 보여 줘요. 서버를 거치지 않아요.",
        ]),
        Part(title: "밖으로 보내는 곳", lines: [
            "서버는 Supabase(인도 뭄바이 지역)에서 운영해요. 위 '서버에 저장하는 것'이 그곳에 저장돼요.",
            "교배 그림은 부모 캐릭터 그림만 OpenAI(미국)에 보내 새로 그려요. 내 사진이나 정보는 들어가지 않아요.",
            "날씨 효과(켰을 때만): 약 10km 단위로 줄인 대략 위치를 Open-Meteo에 보내 지금 날씨를 받아요. 30분에 한 번만 묻고, 저장하지 않아요.",
            "대화 모드: 기기 안 AI(Apple Intelligence)가 없는 iPhone에서, 처음 한 번 동의한 경우에만 말한 글자와 최근 대화 6번, 모리의 이름·종류·성격을 스쿠 서버를 거쳐 OpenAI(미국)에 보내 대답을 받아요. 서버에 저장하지 않고, OpenAI는 학습에 쓰지 않으며 악용 감시를 위해 최대 30일 보관해요. 설정 › 대화에서 끄면 동의도 거둬져요.",
            "로그인을 이어 붙일 때 Apple·Google·카카오에서 계정 확인과 이메일을 받아요. 알림은 Apple 푸시 알림 서비스로 보내요.",
            "동네 모리를 찾을 때 구 이름은 Apple 지도 서비스에서 받아요. 음성 인식은 가능하면 iPhone 안에서, 아니면 Apple의 음성 인식을 써요.",
            "광고나 분석 도구는 넣지 않았어요.",
        ]),
        Part(title: "지우기", lines: [
            "설정 → 계정 · 서버 → 계정 삭제를 누르면 서버의 계정과 친구·편지·유리병 기록이 바로 지워져요. 이미 다른 사람에게 도착한 유리병의 아기는 그 사람에게 남아요.",
            "앱을 지우면 이 iPhone의 앱 보관함도 함께 지워져요. 남기고 싶은 사진은 먼저 사진 앱에 저장해 주세요.",
        ]),
        Part(title: "권한", lines: [
            "카메라: 사진과 동영상 촬영. 위치: 동네 모리, 지도 방명록, 주변 친구 보기(끌 수 있음). 근처 기기: 근처에서 친구 추가. 사진 추가: 사진 앱 저장. 마이크·음성 인식: 대화 모드. 동작 및 피트니스: 오늘 걸음 수로 친구 키우기(이 iPhone 안에서만 쓰고 보내지 않음, 설정에서 끌 수 있음). 알림: 유리병 도착과 아기 편지.",
        ]),
        Part(title: "문의", lines: [
            "운영자·개인정보 보호책임자: 최정민 (dotbundle@gmail.com). 열람·정정·삭제·처리정지 요청은 이메일로 보내 주시면 10일 안에 답해 드려요.",
        ]),
    ]

    var body: some View {
        List {
            Section {
                Text("스쿠카메라가 어떤 정보를 어디에 두는지 적어 두었어요.").font(.footnote)
            }.listRowBackground(Glass.row)
            ForEach(parts) { part in
                Section(part.title) {
                    ForEach(part.lines, id: \.self) { Text($0).font(.footnote) }
                }.listRowBackground(Glass.row)
            }
            Section {
                Text("2026년 12월 17일 기준").font(.caption2).foregroundStyle(.secondary)
            }.listRowBackground(Glass.row)
        }
        .glassSheet()
        .navigationTitle("개인정보 처리방침").navigationBarTitleDisplayMode(.inline)
    }
}
