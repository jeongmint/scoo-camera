import SwiftUI
import RealityKit
import MapKit

/// 3D 지도 화면: the 3D scene plus what we know about the friend, the OSM credit, and the demo switches
/// (외곽선만 = wireframe shot, 통계 = fps and draw calls for the profiling shot).
struct Map3DView: View {
    let friend: FriendMap.Friend
    let close: () -> Void
    @StateObject private var scene: Map3DScene
    @State private var lastDrag: CGFloat = 0

    /// `friend` is always the latest from the map's polling; `photoSource` makes cards for a new place when the
    /// friend moves far enough that the scene is rebuilt.
    init(friend: FriendMap.Friend, camera: MapCamera, photos: [Map3DScene.PhotoCard],
         photoSource: Map3DScene.PhotoSource? = nil, close: @escaping () -> Void) {
        self.friend = friend
        self.close = close
        _scene = StateObject(wrappedValue: Map3DScene(
            friend: friend,
            mapCenter: GeoPoint(latitude: camera.centerCoordinate.latitude, longitude: camera.centerCoordinate.longitude),
            mapDistance: camera.distance, mapHeading: camera.heading, mapPitch: camera.pitch, photos: photos,
            photoSource: photoSource))
    }

    private var position: GeoPoint { GeoPoint(latitude: friend.latitude, longitude: friend.longitude) }

    var body: some View {
        Map3DARView(view: scene.view)
            .ignoresSafeArea()
            .gesture(DragGesture()
                .onChanged { value in
                    scene.turn(by: Double(value.translation.width - lastDrag) * 0.35)
                    lastDrag = value.translation.width
                }
                .onEnded { _ in lastDrag = 0 })
            .overlay(alignment: .top) { header }
            .overlay(alignment: .bottom) { footer }
            .onChange(of: friend.activity) { _, activity in scene.show(activity) }
            .onChange(of: friend.mori) { _, mori in scene.become(mori) }
            .onChange(of: position) { _, point in scene.moveFriend(to: point) }
            .onDisappear { scene.stop() }
            .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .top) {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(alignment: .leading, spacing: 2) {
                    Text(friend.name).font(.headline)
                    Text("\(friend.activity?.emoji ?? "📍") \(friend.caption(now: context.date))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark").font(.headline).padding(10).background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("지도로 돌아가기")
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Toggle("외곽선만", isOn: $scene.outlinesOnly).toggleStyle(.button)
                Toggle("통계", isOn: $scene.showsStatistics).toggleStyle(.button)
                Spacer()
                Text(statusLine).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text("위치는 100m 단위라 ‘이 근처’예요 · 건물 © OpenStreetMap contributors")
                .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private var statusLine: String {
        switch scene.status {
        case .loading: "건물 불러오는 중…"
        case .moving: "친구가 멀리 이동했어요 · 새 위치로 옮기는 중…"
        case .offline: "건물을 못 불러왔어요"
        case .ready(let buildings, let tiles, let draws): "건물 \(buildings.formatted()) · 타일 \(tiles) · 도시 드로우콜 \(draws)"
        }
    }
}

private struct Map3DARView: UIViewRepresentable {
    let view: ARView
    func makeUIView(context: Context) -> ARView { view }
    func updateUIView(_ view: ARView, context: Context) {}
}
