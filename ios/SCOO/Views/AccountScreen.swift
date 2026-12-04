import SwiftUI
import AuthenticationServices

/// The login page: the anonymous account and linking it to Apple·Google·카카오, split out of 작은 설정.
struct AccountScreen: View {
    @State private var accountID: String?
    @State private var anonymous = true
    @State private var email: String?
    @State private var provider: String?
    @State private var connecting = false
    @State private var webLogin: OAuthProvider?
    @State private var loginNote: String?
    @State private var appleNonce = ""
    @State private var nickname = ""
    @State private var note: String?
    @State private var confirmDelete = false
    @State private var confirmLogOut = false
    /// The login already has another account: waiting for the user to confirm leaving this anonymous one.
    @State private var pendingSwitch: (name: String, resume: SupabaseClient.AccountExists.Resume)?
    /// Confirmed once: the next Apple login switches without asking again (if the same token could not be reused).
    @State private var switchConfirmed = false
    @State private var loggingOut = false
    @State private var deleting = false
    @StateObject private var social = SocialStore()

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                header
                if !SupabaseConfig.isConfigured {
                    Text("서버 키가 아직 없어서 유리병은 이 기기 안에서만 시험해요.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if accountID == nil {
                    // After logging out (or before the first account): log back in, or start fresh.
                    loginButtons
                    Button { Task { await connect() } } label: {
                        Text(connecting ? "연결 중…" : "익명으로 새로 시작하기").loginLabel(fill: Palette.sage, text: .white)
                    }
                    .buttonStyle(.plain).disabled(connecting)
                } else if anonymous {
                    loginButtons
                } else {
                    profileCard
                }
                if accountID != nil { manageCard }
                if let loginNote { Text(loginNote).font(.footnote).foregroundStyle(Palette.moss).multilineTextAlignment(.center) }
                if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                Text("계정 정보는 이 iPhone의 키체인에 보관돼요. 사진은 서버로 보내지 않아요.")
                    .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(24)
        }
        .glassSheet()
        .navigationTitle("계정").navigationBarTitleDisplayMode(.inline)
        .task { await refreshAccount() }
        .confirmationDialog("이 \(pendingSwitch?.name ?? "") 계정에는 이미 스쿠 계정이 있어요",
                            isPresented: Binding(get: { pendingSwitch != nil }, set: { if !$0 { pendingSwitch = nil } }),
                            titleVisibility: .visible) {
            Button("그 계정으로 바꾸기", role: .destructive) { Task { await confirmSwitch() } }
            Button("취소", role: .cancel) { pendingSwitch = nil }
        } message: {
            Text("바꾸면 지금 익명 계정에서 받은 유리병·편지와 사람 친구 목록은 더 볼 수 없어요. 이 iPhone의 사진과 키우는 친구들은 그대로예요. 지금 계정을 지키려면 아직 다른 계정이 없는 로그인으로 이어 주세요.")
        }
    }

    private func confirmSwitch() async {
        guard let pending = pendingSwitch else { return }
        pendingSwitch = nil
        switchConfirmed = true
        do {
            _ = try await SupabaseClient.shared.switchAfterConfirming(pending.resume, browser: { try await WebLogin.open($0) })
            loginNote = "이 \(pending.name) 계정에 있던 기존 계정으로 돌아왔어요."
        } catch is WebLogin.Cancelled {
        } catch {
            // An Apple token may not work twice: one more tap on the button finishes it without asking again.
            if case .idToken(let provider, _, _) = pending.resume, provider == "apple" {
                loginNote = "Apple로 계속하기를 한 번 더 눌러 주세요."
            } else {
                loginNote = error.localizedDescription
            }
        }
        await refreshAccount()
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image("Companion-mori").resizable().scaledToFit().frame(width: 96, height: 96)
            Text(anonymous ? "친구들을 잃어버리지 않게" : "계정이 지켜지고 있어요")
                .font(.title3.weight(.semibold))
            Text(accountLabel).font(.footnote).foregroundStyle(.secondary)
            if accountID == nil && SupabaseConfig.isConfigured {
                Text("전에 쓰던 \(loginNames) 계정으로 로그인하면 친구·유리병·편지가 돌아와요.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if anonymous && accountID != nil {
                Text("\(loginNames) 중 하나로 이어 두면 앱을 지우거나 폰을 바꿔도 친구·유리병·편지가 그대로 남아요.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .padding(.top, 12)
    }

    private var loginButtons: some View {
        VStack(spacing: 12) {
            if SupabaseConfig.appleSignInAvailable {
                SignInWithAppleButton(.continue) { request in
                    appleNonce = AppleNonce.make()
                    request.requestedScopes = [.email]
                    request.nonce = AppleNonce.sha256(appleNonce)
                } onCompletion: { result in
                    Task { await finishApple(result) }
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 50).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            ForEach(OAuthProvider.allCases) { option in
                Button { Task { await finishWeb(option) } } label: {
                    Text(webLogin == option ? "\(option.title) 로그인 중…" : "\(option.title)로 계속하기")
                        .loginLabel(fill: option == .kakao ? Color(red: 1, green: 0.898, blue: 0) : .white,
                                    text: Color.black.opacity(option == .kakao ? 0.85 : 1),
                                    stroke: option == .google)
                }
                .buttonStyle(.plain).disabled(webLogin != nil)
            }
        }
    }

    private var profileCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField(social.profile?.nickname ?? "친구에게 보일 이름", text: $nickname).textFieldStyle(.roundedBorder)
                Button("저장") {
                    Task {
                        do { try await social.setNickname(nickname); nickname = ""; note = "이름을 바꿨어요." }
                        catch { note = error.localizedDescription }
                    }
                }
                .disabled(nickname.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let code = social.profile?.friend_code { LabeledContent("내 친구 코드", value: code) }
        }
        .padding(16)
        .background(Glass.row, in: RoundedRectangle(cornerRadius: 16))
    }

    private var manageCard: some View {
        VStack(spacing: 0) {
            NavigationLink { BlockedScreen() } label: {
                HStack { Text("차단한 사람"); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
                    .padding(16)
            }
            Divider().padding(.leading, 16)
            // A linked account comes back by logging in again; an anonymous one is gone for good, so it warns first.
            Button(role: anonymous ? .destructive : nil) { confirmLogOut = true } label: {
                Text(loggingOut ? "로그아웃 중…" : "로그아웃").frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .disabled(loggingOut)
            .confirmationDialog(anonymous ? "익명 계정은 로그아웃하면 사라져요" : "로그아웃할까요?",
                                isPresented: $confirmLogOut, titleVisibility: .visible) {
                if anonymous {
                    Button("계정을 지우고 로그아웃", role: .destructive) { Task { await logOut() } }
                } else {
                    Button("로그아웃") { Task { await logOut() } }
                }
                Button("취소", role: .cancel) { }
            } message: {
                if anonymous {
                    Text("익명 계정은 다시 로그인할 방법이 없어서, 로그아웃하면 유리병·편지·사람 친구 목록이 모두 사라지고 되돌릴 수 없어요. 지키려면 먼저 위에서 \(loginNames) 중 하나로 이어 주세요. 이 iPhone의 사진과 키우는 친구들은 그대로예요.")
                } else {
                    Text("\(providerName)로 다시 로그인하면 유리병·편지·사람 친구 목록이 그대로 돌아와요. 이 iPhone의 사진과 키우는 친구들은 그대로예요.")
                }
            }
            Divider().padding(.leading, 16)
            Button(role: .destructive) { confirmDelete = true } label: {
                Text(deleting ? "지우는 중…" : "계정 삭제").frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .disabled(deleting)
            .confirmationDialog("계정을 지울까요?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("계정과 서버 기록 지우기", role: .destructive) { Task { await deleteAccount() } }
                Button("취소", role: .cancel) { }
            } message: {
                Text("친구·편지·유리병 기록이 서버에서 바로 지워지고 되돌릴 수 없어요. 이미 다른 사람에게 도착한 아기는 그 사람에게 남아요. 이 iPhone의 사진은 그대로예요.")
            }
        }
        .background(Glass.row, in: RoundedRectangle(cornerRadius: 16))
    }

    private func logOut() async {
        loggingOut = true
        defer { loggingOut = false }
        if anonymous {
            // Nobody could ever log back in to it, so its server records go too (as 계정 삭제), not left behind.
            do {
                try await SupabaseClient.shared.deleteAccount()
            } catch {
                loginNote = "서버에 닿지 않아 로그아웃하지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요."
                return
            }
            await LocalNotifier.cancelAll()
            loginNote = "로그아웃하고 익명 계정을 지웠어요. 다시 시작하면 새 계정이 만들어져요."
        } else {
            let name = providerName
            await SupabaseClient.shared.logOut()
            // Bottle and letter reminders belong to the account that logged out.
            await LocalNotifier.cancelAll()
            loginNote = "로그아웃했어요. \(name)로 다시 로그인하면 돌아와요."
        }
        await refreshAccount()
    }

    private var providerName: String {
        ["apple": "Apple", "google": "Google", "kakao": "카카오"][provider ?? ""] ?? "같은 계정"
    }

    private func deleteAccount() async {
        deleting = true
        defer { deleting = false }
        do {
            try await SupabaseClient.shared.deleteAccount()
            await LocalNotifier.cancelAll()
            loginNote = "계정을 지웠어요. 다시 시작하면 새 익명 계정이 만들어져요."
        } catch {
            loginNote = error.localizedDescription
        }
        await refreshAccount()
    }

    private var loginNames: String {
        SupabaseConfig.appleSignInAvailable ? "Apple·Google·카카오" : "Google·카카오"
    }

    private var accountLabel: String {
        guard let id = accountID else { return "아직 연결 안 됨" }
        if anonymous { return "익명 · \(id.prefix(8))" }
        let names = ["apple": "Apple", "google": "Google", "kakao": "카카오"]
        let name = provider.flatMap { names[$0] } ?? "로그인"
        return "\(name) · \(email ?? String(id.prefix(8)))"
    }

    private func connect() async {
        connecting = true
        defer { connecting = false }
        do { _ = try await SupabaseClient.shared.signIn() }
        catch { note = error.localizedDescription }
        await refreshAccount()
    }

    private func refreshAccount() async {
        let client = SupabaseClient.shared
        accountID = await client.currentUserID
        anonymous = await client.isAnonymous
        email = await client.email
        provider = await client.provider
        if accountID != nil { await social.refresh() }
    }

    private func finishWeb(_ option: OAuthProvider) async {
        webLogin = option
        loginNote = nil
        defer { webLogin = nil }
        do {
            switch try await SupabaseClient.shared.signIn(with: option, browser: { try await WebLogin.open($0) }) {
            case .linked: loginNote = "\(option.title) 계정과 이어졌어요. 이제 앱을 지워도 그대로 남아요."
            case .switched: loginNote = "이 \(option.title) 계정에 있던 기존 계정으로 돌아왔어요."
            }
        } catch let exists as SupabaseClient.AccountExists {
            pendingSwitch = (option.title, exists.resume)
        } catch is WebLogin.Cancelled {
        } catch {
            loginNote = error.localizedDescription
        }
        await refreshAccount()
    }

    private func finishApple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled { loginNote = error.localizedDescription }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken, let token = String(data: tokenData, encoding: .utf8) else {
                loginNote = "Apple에서 로그인 정보를 받지 못했어요."
                return
            }
            do {
                switch try await SupabaseClient.shared.signInWithApple(idToken: token, nonce: appleNonce, allowSwitch: switchConfirmed) {
                case .linked: loginNote = "Apple 계정과 이어졌어요. 이제 앱을 지워도 그대로 남아요."
                case .switched: loginNote = "이 Apple 계정에 있던 기존 계정으로 돌아왔어요."
                }
                switchConfirmed = false
            } catch let exists as SupabaseClient.AccountExists {
                pendingSwitch = ("Apple", exists.resume)
            } catch {
                loginNote = error.localizedDescription
            }
            await refreshAccount()
        }
    }
}

private extension Text {
    func loginLabel(fill: Color, text: Color, stroke: Bool = false) -> some View {
        font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(text)
            .background(fill, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.black.opacity(stroke ? 0.2 : 0)))
    }
}

/// Settings sheets float over the live camera as dark glass instead of a cream page.
enum Glass {
    static let row = Color.white.opacity(0.08)
    // Icon tiles in the camera's own earthy tones instead of iOS system colors.
    static let moss = Color(red: 0.36, green: 0.52, blue: 0.36)
    static let sea = Color(red: 0.36, green: 0.52, blue: 0.60)
    static let amber = Color(red: 0.78, green: 0.58, blue: 0.30)
    static let clay = Color(red: 0.72, green: 0.40, blue: 0.34)
    static let stone = Color(white: 0.55)
}

extension View {
    func glassSheet() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.clear)
            .tint(Palette.sage)
            .environment(\.colorScheme, .dark)
    }
}
