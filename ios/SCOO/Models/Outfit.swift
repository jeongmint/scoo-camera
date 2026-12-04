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

    /// The user's own answer to what the clothes are.
    func setKind(_ kind: OutfitKind) {
        defaults.set(kind.rawValue, forKey: "outfitKind")
        self.kind = kind
    }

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
            // Several things in the photo (a swimsuit with a cap and goggles): the biggest one is the clothes.
            if let observation = lift.results?.first,
               let biggest = largestInstance(observation.instanceMask, among: observation.allInstances),
               let buffer = try? observation.generateMaskedImage(ofInstances: IndexSet(integer: biggest), from: handler,
                                                                  croppedToInstancesExtent: true) {
                source = CIImage(cvPixelBuffer: buffer)
            }
            #if DEBUG
            print("[Outfit] lifted things: \(lift.results?.first?.allInstances.count ?? 0), labels: \((classify.results ?? []).prefix(5).map { "\($0.identifier) \(String(format: "%.2f", $0.confidence))" })")
            #endif
            let labels = (classify.results ?? []).filter { $0.confidence > 0.05 }.map(\.identifier)
            guard let pattern = patch(of: source) else { return nil }
            return (pattern: pattern, kind: OutfitKind.from(labels: labels))
        }.value
    }

    /// The instance with the most pixels in Vision's instance mask (one label byte per pixel, 0 = background).
    static func largestInstance(_ mask: CVPixelBuffer, among instances: IndexSet) -> Int? {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return instances.first }
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
        let row = CVPixelBufferGetBytesPerRow(mask)
        var counts = [Int](repeating: 0, count: 256)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height { for x in 0..<width { counts[Int(bytes[y * row + x])] += 1 } }
        return instances.max { counts[$0] < counts[$1] }
    }

    /// The middle square of the clothes (half of the shorter side): the fallback when no spot is found.
    static func middleSquare(of extent: CGRect, fraction: CGFloat = 0.5) -> CGRect {
        let length = min(extent.width, extent.height) * fraction
        return CGRect(x: extent.midX - length / 2, y: extent.midY - length / 2, width: length, height: length)
    }

    /// In a coverage grid (row 0 on top, 0…1 each cell), the `width`×`height` cells most filled with cloth: the
    /// same area that is cut out. Returns its cell origin; ties keep the one nearest the middle, away from the edges.
    static func fullestSquare(_ coverage: [[Double]], width: Int, height: Int) -> (x: Int, y: Int)? {
        let rows = coverage.count, cols = coverage.first?.count ?? 0
        guard width > 0, height > 0, rows >= height, cols >= width else { return nil }
        var best: (x: Int, y: Int)?, bestScore = -1.0, bestDistance = Double.infinity
        for y in 0...(rows - height) {
            for x in 0...(cols - width) {
                var score = 0.0
                for row in y..<(y + height) { for col in x..<(x + width) { score += coverage[row][col] } }
                let distance = abs(Double(x) - Double(cols - width) / 2) + abs(Double(y) - Double(rows - height) / 2)
                if score > bestScore + 1e-9 || (abs(score - bestScore) <= 1e-9 && distance < bestDistance) {
                    best = (x, y); bestScore = score; bestDistance = distance
                }
            }
        }
        return best
    }

    private static let grid = 24

    /// Moves `rect` to the origin first, then scales it to `width`×`height`. (`translation.scaledBy` would scale
    /// first and push the cut out of the picture.)
    static func fitTransform(_ rect: CGRect, width: CGFloat, height: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: -rect.minX, y: -rect.minY)
            .concatenating(CGAffineTransform(scaleX: width / rect.width, y: height / rect.height))
    }

    /// A square of half the shorter side, placed where the cloth fills it most (not the cut-off background).
    private static func patch(of image: CIImage) -> UIImage? {
        let extent = image.extent
        let context = CIContext()
        var square = middleSquare(of: extent)
        guard square.width >= 8 else { return nil }
        // The lifted image's alpha, small, to find the fullest spot.
        let small = image.transformed(by: fitTransform(extent, width: CGFloat(grid), height: CGFloat(grid)))
        // Through a CGImage drawn into a bitmap context: there, row 0 is the top of the picture.
        var pixels = [UInt8](repeating: 0, count: grid * grid * 4)
        if let alphaImage = context.createCGImage(small, from: CGRect(x: 0, y: 0, width: grid, height: grid)) {
            pixels.withUnsafeMutableBytes { buffer in
                CGContext(data: buffer.baseAddress, width: grid, height: grid, bitsPerComponent: 8, bytesPerRow: grid * 4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                    .draw(alphaImage, in: CGRect(x: 0, y: 0, width: grid, height: grid))
            }
        }
        let coverage = (0..<grid).map { row in (0..<grid).map { col in Double(pixels[(row * grid + col) * 4 + 3]) / 255 } }
        // The cut square, in cells (the grid stretches with the picture, so it is wider or taller in cells).
        let cellsWide = min(grid, max(1, Int((square.width / extent.width * CGFloat(grid)).rounded(.up))))
        let cellsHigh = min(grid, max(1, Int((square.height / extent.height * CGFloat(grid)).rounded(.up))))
        if let spot = fullestSquare(coverage, width: cellsWide, height: cellsHigh) {
            let cellW = extent.width / CGFloat(grid), cellH = extent.height / CGFloat(grid)
            // Back to CIImage coordinates (y up).
            let topY = extent.maxY - CGFloat(spot.y) * cellH
            square.origin = CGPoint(x: min(extent.maxX - square.width, extent.minX + CGFloat(spot.x) * cellW),
                                    y: max(extent.minY, topY - square.height))
        }
        let cropped = image.cropped(to: square).transformed(by: fitTransform(square, width: side, height: side))
        guard let output = context.createCGImage(cropped, from: CGRect(x: 0, y: 0, width: side, height: side)) else {
            #if DEBUG
            print("[Outfit] could not draw the pattern: extent \(extent), square \(square)")
            #endif
            return nil
        }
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
