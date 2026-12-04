import SwiftUI
import Vision
import CoreImage

/// What kind of clothes the photo looked like. Only for the name tag and the line: any clothes can be worn.
enum OutfitKind: String, Codable, CaseIterable {
    case swim, ballet, sport, clothes

    var title: String {
        switch self {
        case .swim: "수영복"
        case .ballet: "발레복"
        case .sport: "운동복"
        case .clothes: "옷"
        }
    }

    /// What the friend says when it puts it on.
    var line: String {
        switch self {
        case .swim: "수영복이다! 이거 입고 수영 가자"
        case .ballet: "발레복이다! 빙그르르~"
        case .sport: "운동복이다! 같이 운동 가자"
        case .clothes: "새 옷이다! 잘 어울려?"
        }
    }

    /// Words in Vision's labels for each kind. Apple's label list is not documented, so these are guesses and
    /// a miss only means the plain '옷' tag.
    private static let words: [(OutfitKind, [String])] = [
        (.swim, ["swim", "bikini", "bathing", "wetsuit"]),
        (.ballet, ["ballet", "tutu", "leotard", "dance"]),
        (.sport, ["sport", "athletic", "jersey", "gym", "running", "jogging", "tracksuit", "yoga", "legging"]),
    ]

    /// From Vision's labels, best first.
    static func from(labels: [String]) -> OutfitKind {
        for label in labels.map({ $0.lowercased() }) {
            for (kind, words) in words where words.contains(where: label.contains) { return kind }
        }
        return .clothes
    }
}

/// The one outfit the floating friend wears: the cloth pattern taken from the last clothes photo. A new photo
/// replaces it. Kept only on this iPhone.
@MainActor
final class OutfitStore: ObservableObject {
    static let shared = OutfitStore()

    @Published private(set) var pattern: UIImage?
    @Published private(set) var kind: OutfitKind = .clothes
    /// Off = taken off, the pattern stays for later.
    @Published var wearing: Bool {
        didSet { defaults.set(wearing, forKey: "outfitWearing"); WidgetBridge.refresh() }
    }

    private let defaults = UserDefaults.standard
    private var fileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("outfit.png")
    }

    init() {
        wearing = defaults.bool(forKey: "outfitWearing")
        kind = OutfitKind(rawValue: defaults.string(forKey: "outfitKind") ?? "") ?? .clothes
        pattern = fileURL.flatMap { try? Data(contentsOf: $0) }.flatMap(UIImage.init(data:))
    }

    /// The pattern shown on the friend right now, nil when not wearing.
    var worn: UIImage? { wearing ? pattern : nil }

    func put(_ pattern: UIImage, kind: OutfitKind) {
        if let url = fileURL, let data = pattern.pngData() { try? data.write(to: url, options: .atomic) }
        defaults.set(kind.rawValue, forKey: "outfitKind")
        self.pattern = pattern
        self.kind = kind
        wearing = true
    }
}

/// Turns a clothes photo into a square cloth pattern: lifts the clothes off the background (the same as touching
/// and holding a subject in Photos), then takes the middle of it.
enum OutfitMaker {
    static let side: CGFloat = 256

    static func make(from photo: UIImage) async -> (pattern: UIImage, kind: OutfitKind)? {
        guard let cgImage = photo.normalized().cgImage else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> (pattern: UIImage, kind: OutfitKind)? in
            let handler = VNImageRequestHandler(cgImage: cgImage)
            let lift = VNGenerateForegroundInstanceMaskRequest()
            let classify = VNClassifyImageRequest()
            try? handler.perform([lift, classify])
            var source = CIImage(cgImage: cgImage)
            if let observation = lift.results?.first,
               let buffer = try? observation.generateMaskedImage(ofInstances: observation.allInstances, from: handler,
                                                                  croppedToInstancesExtent: true) {
                source = CIImage(cvPixelBuffer: buffer)
            }
            let labels = (classify.results ?? []).filter { $0.confidence > 0.05 }.map(\.identifier)
            guard let pattern = patch(of: source) else { return nil }
            return (pattern: pattern, kind: OutfitKind.from(labels: labels))
        }.value
    }

    /// The middle square of the clothes (half of the shorter side): mostly cloth, little background.
    static func middleSquare(of extent: CGRect, fraction: CGFloat = 0.5) -> CGRect {
        let length = min(extent.width, extent.height) * fraction
        return CGRect(x: extent.midX - length / 2, y: extent.midY - length / 2, width: length, height: length)
    }

    private static func patch(of image: CIImage) -> UIImage? {
        let square = middleSquare(of: image.extent)
        guard square.width >= 8 else { return nil }
        let scale = side / square.width
        let cropped = image.cropped(to: square)
            .transformed(by: CGAffineTransform(translationX: -square.minX, y: -square.minY).scaledBy(x: scale, y: scale))
        let context = CIContext()
        guard let output = context.createCGImage(cropped, from: CGRect(x: 0, y: 0, width: side, height: side)) else { return nil }
        return UIImage(cgImage: output)
    }
}

private extension UIImage {
    /// Camera photos come rotated by EXIF; draw them upright first.
    func normalized() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(in: CGRect(origin: .zero, size: size)) }
    }
}
