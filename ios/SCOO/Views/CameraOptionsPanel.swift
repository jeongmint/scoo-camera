import SwiftUI

/// The camera's options (촬영 모드, 필터, 떠 있는 모리, switches) as small buttons in a popover. A system menu
/// cannot be made smaller, so this replaces it.
struct CameraOptionsPanel: View {
    struct Choice: Identifiable {
        let id: String
        let name: String
    }

    @Binding var mode: CaptureMode
    let look: FilmLook
    let setLook: (FilmLook) -> Void
    /// The ones that can float, by `Floater` tag.
    let floaters: [Choice]
    let floating: String?
    let setFloater: (String) -> Void
    @Binding var inPhoto: Bool
    /// The floating one's size (`MoriSize`).
    @Binding var scale: Double
    @Binding var grid: Bool
    @Binding var radar: Bool
    @Binding var nearby: Bool
    let recording: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            group("촬영") {
                HStack(spacing: 6) {
                    ForEach(CaptureMode.allCases) { value in
                        chip(value.title, on: mode == value) { mode = value }
                    }
                }
            }
            group("필터") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(FilmLook.allCases) { value in
                            chip(value.rawValue, on: look == value) { setLook(value) }
                        }
                    }
                }
                .disabled(recording)
            }
            if !floaters.isEmpty {
                group("떠 있는 모리") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(floaters) { choice in
                                chip(choice.name, on: floating == choice.id) { setFloater(choice.id) }
                            }
                        }
                    }
                    .disabled(recording)
                }
            }
            if floating != nil {
                group(String(format: "모리 크기 %.1f", scale)) {
                    HStack(spacing: 10) {
                        Image(systemName: "minus").font(.caption2).foregroundStyle(.secondary).accessibilityHidden(true)
                        Slider(value: $scale, in: MoriSize.range, step: 0.1).accessibilityLabel("모리 크기")
                        Image(systemName: "plus").font(.caption2).foregroundStyle(.secondary).accessibilityHidden(true)
                        chip("기본", on: abs(scale - MoriSize.standard) < 0.01) { scale = MoriSize.standard }
                    }
                }
            }
            HStack(spacing: 6) {
                if floating != nil {
                    tile("같이 찍기", icon: "person.crop.square", on: $inPhoto)
                }
                tile("격자", icon: "square.grid.3x3", on: $grid)
                tile("주변 친구", icon: "location", on: $radar)
                    .accessibilityHint("켜면 친구에게만 내 대략 위치가 보여요")
                tile("근처 찾기", icon: "dot.radiowaves.left.and.right", on: $nearby)
                    .accessibilityHint("켜 둔 동안 같이 켠 근처 사람에게 내 닉네임과 모리가 보여요")
            }
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
        .tint(Palette.sage)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.caption.weight(on ? .semibold : .regular)).lineLimit(1)
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(on ? Palette.sage.opacity(0.5) : Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tile(_ title: String, icon: String, on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 14))
                Text(title).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(on.wrappedValue ? Palette.sage.opacity(0.5) : Color.primary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(on.wrappedValue ? "켬" : "끔")
    }
}
