import SwiftUI
import PhotosUI

/// 옷 입히기: take a photo of clothes (a swimsuit, a ballet outfit, sportswear, anything) and the floating friend
/// wears its pattern. One outfit; each new photo replaces it.
struct OutfitScreen<Picture: View>: View {
    let name: String
    /// The friend in the given pattern (nil: no outfit).
    @ViewBuilder let picture: (UIImage?) -> Picture
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var outfit = OutfitStore.shared
    @State private var shooting = false
    @State private var picked: PhotosPickerItem?
    @State private var working = false
    @State private var trial: (pattern: UIImage, kind: OutfitKind)?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    picture(trial?.pattern ?? outfit.worn)
                        .frame(width: 180, height: 180)
                        .overlay { if working { ProgressView() } }
                    Text(caption).font(.headline).multilineTextAlignment(.center)
                    if let trial {
                        // Vision only guesses (a swimsuit and a leotard look alike): one tap fixes it.
                        KindChips(selected: trial.kind) { self.trial?.kind = $0 }
                        Button { outfit.put(trial.pattern, kind: trial.kind); dismiss() } label: {
                            Label("\(trial.kind.title) 입히기", systemImage: "checkmark").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    HStack {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { shooting = true } label: { Label("옷 찍기", systemImage: "camera") }
                        }
                        PhotosPicker(selection: $picked, matching: .images) { Label("앨범에서", systemImage: "photo") }
                    }
                    .buttonStyle(.bordered)
                    .disabled(working)
                    if outfit.pattern != nil, trial == nil {
                        KindChips(selected: outfit.kind) { outfit.setKind($0) }
                        Toggle("\(outfit.kind.title) 입고 있기", isOn: $outfit.wearing)
                    }
                    Text("수영복·발레복·운동복, 어떤 옷이든 바닥에 펼쳐 놓고 무늬가 잘 보이게 찍어요. 새로 찍으면 지금 옷이 바뀌어요. 옷 사진은 이 iPhone 안에서만 쓰고 무늬만 남겨요.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
                }
                .padding(24)
            }
            .navigationTitle("옷 입히기").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } } }
            .fullScreenCover(isPresented: $shooting) {
                CameraShot { image in shooting = false; if let image { Task { await tryOn(image) } } }.ignoresSafeArea()
            }
            .onChange(of: picked) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { await tryOn(image) }
                    picked = nil
                }
            }
        }
    }

    private var caption: String {
        if let trial { return trial.kind.line }
        if outfit.worn != nil { return "\(LetterWords.withSubject(name)) \(LetterWords.withObjectParticle(outfit.kind.title)) 입고 있어요" }
        return "옷을 찍으면 \(name)에게 입혀 줄게요"
    }

    private func tryOn(_ image: UIImage) async {
        working = true
        problem = nil
        defer { working = false }
        if let made = await OutfitMaker.make(from: image) { trial = made } else { problem = "옷을 찾지 못했어요. 무늬가 크게 보이게 다시 찍어 볼래요?" }
    }
}

/// 수영복 · 발레복 · 운동복 · 옷: the guess comes picked, a tap changes it.
struct KindChips: View {
    let selected: OutfitKind
    let pick: (OutfitKind) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(OutfitKind.allCases, id: \.self) { kind in
                Button { pick(kind) } label: {
                    Text(kind.title).font(.subheadline.weight(kind == selected ? .semibold : .regular))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(kind == selected ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.1), in: Capsule())
                        .foregroundStyle(kind == selected ? .white : .primary)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(kind == selected ? .isSelected : [])
            }
        }
    }
}

/// The system camera for one still photo.
struct CameraShot: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
