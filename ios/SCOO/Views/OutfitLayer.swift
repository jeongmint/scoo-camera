import SwiftUI

/// Where a friend's body is in its square picture (0…1), and how bright it is where the outfit goes.
/// Measured once per picture from its outline, so the outfit sits on the lower body and leaves the face alone.
struct BodyFit: Equatable {
    var body: CGRect
    /// Mean brightness (0…1) of the body inside the band, to keep the friend's own shading on the cloth.
    var meanLuma: CGFloat

    static let whole = BodyFit(body: CGRect(x: 0, y: 0, width: 1, height: 1), meanLuma: 0.5)
    /// The band covers the lower third of the body.
    static let bandTop: CGFloat = 0.68

    /// From RGBA pixels (row 0 on top): the outline is where alpha > 128.
    static func measure(rgba: [UInt8], width: Int, height: Int) -> BodyFit {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where rgba[(y * width + x) * 4 + 3] > 128 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return .whole }
        let body = CGRect(x: CGFloat(minX) / CGFloat(width), y: CGFloat(minY) / CGFloat(height),
                          width: CGFloat(maxX - minX + 1) / CGFloat(width), height: CGFloat(maxY - minY + 1) / CGFloat(height))
        let bandY = minY + Int(CGFloat(maxY - minY + 1) * bandTop)
        var total = 0.0, count = 0.0
        for y in max(0, bandY)...maxY {
            for x in minX...maxX {
                let i = (y * width + x) * 4
                guard rgba[i + 3] > 128 else { continue }
                total += (0.299 * Double(rgba[i]) + 0.587 * Double(rgba[i + 1]) + 0.114 * Double(rgba[i + 2])) / 255
                count += 1
            }
        }
        return BodyFit(body: body, meanLuma: count > 0 ? max(0.05, CGFloat(total / count)) : 0.5)
    }

    private static var cache: [String: BodyFit] = [:]
    private static let side = 64

    /// For a friend's asset picture.
    static func of(asset name: String) -> BodyFit {
        if let hit = cache[name] { return hit }
        let fit = UIImage(named: name)?.cgImage.map(measure) ?? .whole
        cache[name] = fit
        return fit
    }

    /// For a drawn picture (a baby's portrait), remembered under `key`.
    @MainActor static func of<Content: View>(view: Content, key: String) -> BodyFit {
        if let hit = cache[key] { return hit }
        let renderer = ImageRenderer(content: view.frame(width: CGFloat(side), height: CGFloat(side)))
        renderer.scale = 1
        let fit = renderer.cgImage.map(measure) ?? .whole
        cache[key] = fit
        return fit
    }

    /// Draws the picture aspect-fit into a small square and measures it.
    private static func measure(_ image: CGImage) -> BodyFit {
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let scale = min(CGFloat(side) / CGFloat(image.width), CGFloat(side) / CGFloat(image.height))
            let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
            context.draw(image, in: CGRect(x: (CGFloat(side) - w) / 2, y: (CGFloat(side) - h) / 2, width: w, height: h))
            return true
        }
        guard drawn else { return .whole }
        // Premultiplied: undo it for the brightness.
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 0 && pixels[i + 3] < 255 {
            let a = Double(pixels[i + 3]) / 255
            for c in 0..<3 { pixels[i + c] = UInt8(min(255, Double(pixels[i + c]) / a)) }
        }
        return measure(rgba: pixels, width: side, height: side)
    }
}

/// The outfit's shape: the lower third of the body with a soft curve on top, like cloth around a round body.
struct OutfitBand: Shape {
    /// The body's box in the picture (0…1).
    var area: CGRect = BodyFit.whole.body
    /// Only the top edge (for the hem line).
    var hemOnly = false

    func path(in rect: CGRect) -> Path {
        let box = CGRect(x: rect.minX + area.minX * rect.width, y: rect.minY + area.minY * rect.height,
                         width: area.width * rect.width, height: area.height * rect.height)
        let top = box.minY + box.height * BodyFit.bandTop
        let edge = top + box.height * 0.03
        var path = Path()
        path.move(to: CGPoint(x: box.minX, y: edge))
        path.addQuadCurve(to: CGPoint(x: box.maxX, y: edge), control: CGPoint(x: box.midX, y: top - box.height * 0.04))
        guard !hemOnly else { return path }
        path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
        path.closeSubpath()
        return path
    }
}

/// Puts the worn outfit on a friend picture: the cloth pattern on the lower body, cut by the picture's outline,
/// taking the picture's own light and fur (cloth × (0.62 + 0.38 × brightness / mean)), with a light hem.
struct Dressed<Content: View>: View {
    var pattern: UIImage?
    var fit: BodyFit = .whole
    @ViewBuilder let content: () -> Content

    /// contrast(c) then brightness(d) turns v into c·v + 0.5(1 − c) + d; this makes it 0.62 + 0.38·v/mean.
    private var shadeContrast: Double { 0.38 / Double(fit.meanLuma) }
    private var shadeBrightness: Double { 0.62 - 0.5 * (1 - shadeContrast) }

    var body: some View {
        if let pattern {
            content().overlay {
                GeometryReader { proxy in
                    ZStack {
                        Image(uiImage: pattern).resizable().scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height).clipped()
                        content()
                            .saturation(0).contrast(shadeContrast).brightness(shadeBrightness)
                            .blendMode(.multiply).opacity(0.75)
                    }
                    .compositingGroup()
                    .clipShape(OutfitBand(area: fit.body))
                    .overlay {
                        OutfitBand(area: fit.body, hemOnly: true)
                            .stroke(.white.opacity(0.27), lineWidth: max(1, proxy.size.width / 120))
                    }
                }
                .mask(content())
            }
        } else {
            content()
        }
    }
}

extension View {
    /// The floating friend in its outfit (nothing changes when it wears none). `fit` places it on the body.
    @MainActor func dressed(_ store: OutfitStore? = nil, fit: BodyFit = .whole) -> some View {
        Dressed(pattern: (store ?? .shared).worn, fit: fit) { self }
    }
}

/// A baby's portrait changes with its stage, so its fit is measured per baby and stage.
@MainActor func babyFit(_ baby: Breed, moments: Int) -> BodyFit {
    let stage = baby.stage(moments: moments)
    return .of(view: BreedPortrait(breed: baby, stage: stage), key: "baby-\(baby.id)-\(stage.rawValue)")
}
