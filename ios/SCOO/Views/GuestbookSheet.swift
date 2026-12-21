import SwiftUI

/// A photo pin tapped on the map guestbook: one of mine (by id, read live from the album) or a friend's shared photo.
enum GuestbookSelection: Identifiable, Equatable {
    case mine(UUID)
    case friend(Guestbook.Pin)

    var id: UUID {
        switch self {
        case .mine(let id): return id
        case .friend(let pin): return pin.id
        }
    }
}

/// The sheet under a photo pin: who and when, 친구 공개 or 나만 보기 for mine, reactions and one-line comments.
struct GuestbookPhotoSheet: View {
    let selection: GuestbookSelection
    /// Starts moving my photo's pin on the map (the map closes this sheet).
    let onMove: (PhotoRecord) -> Void

    @EnvironmentObject private var garden: GardenStore
    @Environment(\.dismiss) private var dismiss
    @State private var available = true
    @State private var reactions: [Guestbook.Reaction] = []
    @State private var comments: [Guestbook.Comment] = []
    @State private var draft = ""
    @State private var sending = false
    @State private var switching = false
    @State private var problem: String?
    @State private var showsPhoto = false
    @State private var reporting: ReportTarget?
    @FocusState private var typing: Bool

    private struct ReportTarget: Identifiable {
        let comment: Guestbook.Comment?
        var id: Int64 { comment?.id ?? -1 }
        var who: String
    }

    private var mine: PhotoRecord? {
        guard case .mine(let id) = selection else { return nil }
        return garden.snapshot.photos.first { $0.id == id }
    }

    private var friendPin: Guestbook.Pin? {
        if case .friend(let pin) = selection { return pin }
        return nil
    }

    /// Reactions and comments are open on friends' photos and on mine once they are 친구 공개.
    private var isOpen: Bool { friendPin != nil || mine?.isShared == true }
    private var shotDate: Date { mine?.shotDate ?? friendPin?.taken_at ?? Date() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if let mine { visibility(mine) }
                    if isOpen {
                        reactionRow
                        commentList
                    }
                    if let problem {
                        Text(problem).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { if isOpen && available { inputBar } }
            .background(Palette.cream)
            .navigationTitle("\(shotDate.formatted(.dateTime.month().day()))의 사진")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { moreMenu }
                ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } }
            }
            .confirmationDialog(reporting.map { "\($0.who)님의 \($0.comment == nil ? "사진" : "한 줄")을 신고할까요?" } ?? "",
                                isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }),
                                titleVisibility: .visible, presenting: reporting) { target in
                Button("신고하기", role: .destructive) { report(target, block: false) }
                Button("신고하고 차단하기", role: .destructive) { report(target, block: true) }
            } message: { _ in
                Text("운영자가 확인하고 규칙에 어긋나면 내려요. 차단하면 서로의 사진과 한 줄이 보이지 않아요.")
            }
        }
        .tint(Palette.moss)
        .task(id: isOpen) { await load() }
        .onChange(of: garden.snapshot.photos.count) { _, _ in
            // Deleted from the album while this was open.
            if case .mine = selection, mine == nil { dismiss() }
        }
        .sheet(isPresented: $showsPhoto) {
            if let mine {
                PhotoDetail(photo: mine).environmentObject(garden)
            } else if let friendPin {
                GuestbookFullPhoto(pin: friendPin)
            }
        }
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 14) {
            Button { showsPhoto = true } label: {
                Group {
                    if let mine {
                        PhotoThumbnail(url: garden.fileURL(for: mine), maxPixel: 240)
                    } else if let friendPin {
                        GuestbookImage(path: friendPin.path)
                    }
                }
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("사진 크게 보기")
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if let friendPin {
                        GuestFace(species: friendPin.heroSpecies).frame(width: 22, height: 22)
                        Text(friendPin.name).font(.subheadline.weight(.semibold))
                    } else {
                        Text("내 사진").font(.subheadline.weight(.semibold))
                    }
                }
                Text(shotDate.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                Text(isOpen ? "친구 공개" : "나만 보기")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundStyle(isOpen ? Palette.moss : .secondary)
                    .background((isOpen ? Palette.moss : Color.secondary).opacity(0.14), in: Capsule())
            }
            Spacer(minLength: 0)
        }
    }

    private func visibility(_ photo: PhotoRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("공개 범위", selection: Binding(get: { photo.isShared }, set: { setShared(photo, $0) })) {
                Text("나만 보기").tag(false)
                Text("친구 공개").tag(true)
            }
            .pickerStyle(.segmented)
            .disabled(switching || !available)
            Group {
                if switching {
                    Text(photo.isShared ? "지도 방명록에서 내리는 중…" : "친구에게 올리는 중…")
                } else if !available {
                    Text("설정에서 서버에 연결하면 친구 공개로 바꿀 수 있어요.")
                } else {
                    Text("친구 공개는 친구에게만 보여요. 자리는 100m 단위로 흐리게, 사진 속 위치 정보는 지워서 올려요.")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            Button { onMove(photo) } label: { Label("위치 옮기기", systemImage: "hand.draw") }
                .font(.subheadline)
        }
    }

    private var reactionRow: some View {
        let others = reactions.map(\.emoji).filter { !Guestbook.quickEmoji.contains($0) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Guestbook.quickEmoji + others, id: \.self) { emoji in
                    let reaction = reactions.first { $0.emoji == emoji }
                    Button { toggle(emoji) } label: {
                        HStack(spacing: 4) {
                            Text(emoji)
                            if let count = reaction?.count, count > 0 { Text("\(count)").font(.subheadline.weight(.semibold)) }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(reaction?.mine == true ? Palette.moss.opacity(0.2) : Color.white, in: Capsule())
                        .overlay { Capsule().stroke(reaction?.mine == true ? Palette.moss : Color.black.opacity(0.08), lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .disabled(!available)
                    .accessibilityLabel("\(emoji) \(reaction?.count ?? 0)")
                    .accessibilityAddTraits(reaction?.mine == true ? .isSelected : [])
                }
                Menu {
                    ForEach(Guestbook.extraEmoji, id: \.self) { emoji in Button(emoji) { toggle(emoji) } }
                } label: {
                    Image(systemName: "plus").font(.subheadline.weight(.semibold))
                        .frame(width: 36, height: 34)
                        .background(Color.white, in: Capsule())
                        .overlay { Capsule().stroke(Color.black.opacity(0.08), lineWidth: 1) }
                }
                .disabled(!available)
                .accessibilityLabel("다른 반응")
            }
        }
    }

    private var commentList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("댓글 \(comments.count)").font(.subheadline.weight(.semibold))
            if comments.isEmpty {
                Text(friendPin == nil ? "친구가 남긴 한 줄이 여기에 모여요." : "첫 한 줄을 남겨 보세요.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(comments) { comment in
                HStack(alignment: .top, spacing: 10) {
                    GuestFace(species: comment.heroSpecies).frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(comment.mine ? "나" : comment.name).font(.caption.weight(.semibold))
                            Text(comment.created_at, style: .relative).font(.caption2).foregroundStyle(.secondary)
                        }
                        Text(comment.body).font(.subheadline)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .contextMenu {
                    if comment.can_delete {
                        Button(role: .destructive) { delete(comment) } label: { Label("지우기", systemImage: "trash") }
                    }
                    if !comment.mine {
                        Button { reporting = ReportTarget(comment: comment, who: comment.name) } label: {
                            Label("신고하기", systemImage: "exclamationmark.bubble")
                        }
                    }
                }
            }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("방명록에 한 줄 남기기", text: $draft, axis: .vertical)
                .lineLimit(1...3)
                .focused($typing)
                .submitLabel(.send)
                .onSubmit(send)
                .onChange(of: draft) { _, text in if text.count > 200 { draft = String(text.prefix(200)) } }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
            }
            .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("남기기")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Palette.cream)
    }

    @ViewBuilder private var moreMenu: some View {
        Menu {
            Button { showsPhoto = true } label: { Label("사진 크게 보기", systemImage: "photo") }
            if let mine {
                Button { onMove(mine) } label: { Label("위치 옮기기", systemImage: "hand.draw") }
            }
            if let friendPin {
                Button(role: .destructive) { reporting = ReportTarget(comment: nil, who: friendPin.name) } label: {
                    Label("사진 신고하기", systemImage: "exclamationmark.bubble")
                }
            }
        } label: { Image(systemName: "ellipsis.circle") }
        .accessibilityLabel("더 보기")
    }

    // MARK: Actions

    private func load() async {
        available = await Guestbook.shared.isAvailable()
        guard isOpen, available else { reactions = []; comments = []; return }
        do {
            async let loadedReactions = Guestbook.shared.reactions(selection.id)
            async let loadedComments = Guestbook.shared.comments(selection.id)
            reactions = try await loadedReactions
            comments = try await loadedComments
        } catch {
            problem = error.localizedDescription
        }
    }

    private func setShared(_ photo: PhotoRecord, _ shared: Bool) {
        guard shared != photo.isShared else { return }
        switching = true
        problem = nil
        Task {
            defer { switching = false }
            do { try await garden.setShared(photo, shared) }
            catch { problem = error.localizedDescription }
        }
    }

    private func toggle(_ emoji: String) {
        let on = !(reactions.first { $0.emoji == emoji }?.mine ?? false)
        // Shown at once; the server's count replaces it.
        if let index = reactions.firstIndex(where: { $0.emoji == emoji }) {
            let old = reactions[index]
            let count = old.count + (on ? 1 : -1)
            if count > 0 { reactions[index] = .init(emoji: emoji, count: count, mine: on) } else { reactions.remove(at: index) }
        } else if on {
            reactions.append(.init(emoji: emoji, count: 1, mine: true))
        }
        Task {
            do {
                try await Guestbook.shared.react(selection.id, emoji, on: on)
                reactions = try await Guestbook.shared.reactions(selection.id)
            } catch { problem = error.localizedDescription }
        }
    }

    private func send() {
        let line = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !sending else { return }
        sending = true
        problem = nil
        Task {
            defer { sending = false }
            do {
                try await Guestbook.shared.comment(selection.id, line)
                draft = ""
                comments = try await Guestbook.shared.comments(selection.id)
            } catch { problem = error.localizedDescription }
        }
    }

    private func delete(_ comment: Guestbook.Comment) {
        comments.removeAll { $0.id == comment.id }
        Task {
            do { try await Guestbook.shared.deleteComment(comment.id) }
            catch { problem = error.localizedDescription }
            comments = (try? await Guestbook.shared.comments(selection.id)) ?? comments
        }
    }

    private func report(_ target: ReportTarget, block: Bool) {
        Task {
            do {
                try await Guestbook.shared.report(photo: selection.id, comment: target.comment?.id,
                                                  reason: target.comment == nil ? "지도 방명록 사진" : "지도 방명록 한 줄", block: block)
                if block && target.comment == nil { dismiss(); return }
                problem = block ? "신고하고 차단했어요. 운영자가 확인할게요." : "신고했어요. 운영자가 확인할게요."
                comments = (try? await Guestbook.shared.comments(selection.id)) ?? comments
            } catch { problem = error.localizedDescription }
        }
    }
}

/// A friend's character (their hero), or Mori when they have none.
struct GuestFace: View {
    let species: Species?
    var body: some View {
        if let species { SpeciesPortrait(species: species) }
        else { Image("Companion-mori").resizable().scaledToFit() }
    }
}

/// A shared photo from the server (mine or a friend's), loaded once and kept for a while.
struct GuestbookImage: View {
    let path: String
    var fit = false
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image {
                if fit { Image(uiImage: image).resizable().scaledToFit() } else { Image(uiImage: image).resizable().scaledToFill() }
            } else {
                Rectangle().fill(Palette.sage.opacity(0.15)).overlay { ProgressView() }
            }
        }
        .task(id: path) { image = await Guestbook.shared.image(path) }
    }
}

/// A friend's shared photo, big.
struct GuestbookFullPhoto: View {
    let pin: Guestbook.Pin
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            GuestbookImage(path: pin.path, fit: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .navigationTitle(pin.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } } }
        }
    }
}
