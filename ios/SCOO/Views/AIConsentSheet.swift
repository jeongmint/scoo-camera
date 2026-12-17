import SwiftUI

/// Asked once before talk mode sends anything to an outside AI: what goes, where, what is kept, and that it can be
/// turned off. Declining keeps talking with the app's own simple replies.
struct AIConsentSheet: View {
    let petName: String
    let agree: () -> Void
    let decline: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                        .font(.system(size: 34)).foregroundStyle(Palette.moss)
                    Text("\(LetterWords.withAnd(petName)) AI로 대화할까요?").font(.title3.weight(.semibold))
                    Text("이 iPhone에는 기기 안 AI가 없어서, 모리의 대답을 만들려면 말한 내용을 바깥 AI에 보내야 해요.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)

                item("paperplane", "보내는 것",
                     "내가 말한 내용(글자로 바뀐 것), 최근 대화 6번, 모리의 이름·종류·성격. 목소리 녹음, 사진, 위치, 계정 정보는 보내지 않아요.")
                item("building.2", "받는 곳",
                     "스쿠 서버(Supabase, 인도 뭄바이)를 거쳐 OpenAI(미국)가 대답을 만들어요. 말할 때마다 그때 보내요.")
                item("tray", "남는 것",
                     "스쿠 서버에는 대화 내용을 저장하지 않고 하루 대답 횟수만 세요. OpenAI는 이 내용을 AI 학습에 쓰지 않고, 악용 감시를 위해 최대 30일 보관한 뒤 지워요.")
                item("switch.2", "언제든 끄기",
                     "설정 › 대화 › ‘AI로 대답하기’를 끄면 바로 보내지 않고 동의도 거둬져요. 동의하지 않아도 앱 안의 간단한 대답으로 계속 대화할 수 있어요.")

                VStack(spacing: 10) {
                    Button(action: agree) {
                        Text("동의하고 AI로 대화하기").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).tint(Palette.moss)
                    Button(action: decline) {
                        Text("AI 없이 대화하기").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 4)
            }
            .padding(24)
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled()
    }

    private func item(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.body).foregroundStyle(Palette.moss).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
