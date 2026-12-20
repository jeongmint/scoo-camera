import SwiftUI

/// A friend's or a baby's name with a pencil: tap it to rename in place. Rude or strange names are refused as
/// you type (`NameFilter`); an empty name goes back to the default one.
struct NameEditor: View {
    /// The name used when none is given (the character's own name, or the baby's made-up name).
    let fallback: String
    /// The name given before, if any.
    var current: String? = nil
    var font: Font = .headline
    /// Saves the name (nil = back to the default). Throws with a message the user can read.
    let save: (String?) throws -> Void
    @State private var text = ""
    /// The name shown now (nil = the default), so a rename shows at once.
    @State private var shown: String?
    @State private var loaded = false
    @State private var editing = false
    @State private var failure: String?
    @FocusState private var focused: Bool

    private var problem: NameFilter.Problem? {
        NameFilter.clean(text).isEmpty ? nil : NameFilter.problem(text)
    }

    var body: some View {
        VStack(spacing: 4) {
            if editing {
                HStack(spacing: 6) {
                    TextField(fallback, text: $text)
                        .font(font)
                        .multilineTextAlignment(.center)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(commit)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.white.opacity(0.12), in: Capsule())
                        .frame(maxWidth: 220)
                        .accessibilityLabel("이름, 비워 두면 \(fallback)")
                        .onAppear { DispatchQueue.main.async { focused = true } }
                    Button(action: commit) {
                        Image(systemName: "checkmark.circle.fill").font(.title3)
                    }
                    .foregroundStyle(problem == nil ? Palette.sage : .secondary)
                    .disabled(problem != nil)
                    .accessibilityLabel("이름 저장")
                }
            } else {
                Button {
                    text = shown ?? ""
                    failure = nil
                    editing = true
                } label: {
                    HStack(spacing: 5) {
                        Text(shown ?? fallback).font(font)
                        Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(shown ?? fallback), 이름 바꾸기")
            }
            if let message = problem?.message ?? failure {
                Text(message).font(.caption2).foregroundStyle(.red)
            }
        }
        .onAppear {
            guard !loaded else { return }
            shown = current
            loaded = true
        }
        // Typed a name and then closed the sheet (반가워!, swipe down, back) without the check mark: keep it anyway.
        .onDisappear(perform: keepTyped)
    }

    private func keepTyped() {
        guard editing else { return }
        let clean = NameFilter.clean(text)
        guard !clean.isEmpty, problem == nil, clean != (shown ?? "") else { return }
        guard (try? save(clean)) != nil else { return }
        shown = clean
        editing = false
        WidgetBridge.refresh()
    }

    private func commit() {
        guard problem == nil else { return }
        let clean = NameFilter.clean(text)
        do {
            try save(clean.isEmpty ? nil : clean)
            shown = clean.isEmpty ? nil : clean
            failure = nil
            editing = false
            focused = false
            // The widget and the watch show the name too.
            WidgetBridge.refresh()
        } catch {
            failure = error.localizedDescription
        }
    }
}
