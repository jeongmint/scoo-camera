import SwiftUI
import UIKit
import CoreImage

/// Shows a baby or an adult: parent A's 3D shape in parent B's main color, with the daisy in bloom.
struct BreedPortrait: View {
    let breed: Breed
    var adult = false
    /// 성장 3단계: smaller while young, a sprout while growing, the daisy in bloom. Nil = `adult` alone decides.
    var stage: GrowthStage? = nil
    /// From the big picture, for drawing into a photo.
    var large = false
    /// The living 3D model instead of its picture: for the one big Mori of a screen.
    var live = false
    /// Its outfit.
    var pattern: UIImage? = nil
    /// With `live`: the face it makes.
    var expression: MoriExpression = .normal

    var body: some View {
        portrait
            .scaleEffect(stage?.scale ?? 1)
            .overlay(alignment: .top) {
                if stage == .growing {
                    Image(systemName: "leaf.fill").font(.system(size: 12)).foregroundStyle(Palette.sage)
                        .rotationEffect(.degrees(-20)).offset(y: 2).accessibilityHidden(true)
                }
            }
            .accessibilityLabel(stage.map { "\(breed.title), \($0.title)" } ?? breed.title)
    }

    @ViewBuilder
    private var portrait: some View {
        if let mother = breed.mother {
            let look = MoriLook(species: mother, color: breed.father, daisy: adult || stage == .bloom)
            if live {
                LiveMori(look: look, pattern: pattern, expression: expression) { DressedPicture(look: look, pattern: pattern) }
            } else {
                DressedPicture(look: look, pattern: pattern, large: large)
            }
        } else {
            Image(systemName: "questionmark.circle").resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }
}

/// A plain species portrait.
struct SpeciesPortrait: View {
    let species: Species
    /// From the big picture, for drawing into a photo.
    var large = false
    /// The living 3D model instead of its picture: for the one big Mori of a screen.
    var live = false
    /// Its outfit.
    var pattern: UIImage? = nil
    /// With `live`: the face it makes.
    var expression: MoriExpression = .normal

    var body: some View {
        let look = MoriLook(species: species)
        if live {
            LiveMori(look: look, pattern: pattern, expression: expression) { DressedPicture(look: look, pattern: pattern) }
        } else {
            DressedPicture(look: look, pattern: pattern, large: large)
        }
    }
}

/// The picture in an outfit: what stands in for the live model while it loads, or rests under a sheet.
private struct DressedPicture: View {
    let look: MoriLook
    let pattern: UIImage?
    var large = false

    var body: some View {
        if let pattern {
            Dressed(pattern: pattern, fit: .of(asset: look.species.assetName)) { MoriPicture(look: look, large: large) }
        } else {
            MoriPicture(look: look, large: large)
        }
    }
}

/// The picture of a look: a render of the 3D model (tools/mori3d), in a baby's color and with the daisy when it has them.
struct MoriPicture: View {
    let look: MoriLook
    var large = false

    var body: some View {
        if let image = large ? look.species.photoImage : UIImage(named: look.species.assetName) {
            DaisyFrame(image: image, key: look.species.assetName, spot: look.species.daisy, adult: look.daisy) {
                if let color = look.color {
                    TintedMori(shape: image, color: BodyColor.of(color.assetName) ?? .white)
                } else {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            }
        } else {
            Image(systemName: "questionmark.circle").resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }
}

extension Species {
    /// The big picture (1024 px) for photos: the lists' 512 px would be soft when a large 모리 is drawn into one.
    var photoImage: UIImage? {
        Bundle.main.url(forResource: "MoriBig-\(id)", withExtension: "webp").flatMap { UIImage(contentsOfFile: $0.path) }
            ?? UIImage(named: assetName)
    }
}

/// Wraps a square character image and pins the daisy on adults.
private struct DaisyFrame<Content: View>: View {
    let image: UIImage
    /// Asset name, used to remember the computed spot.
    let key: String
    let spot: DaisySpot
    let adult: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if adult, let cg = image.cgImage, let place = DaisyCache.place(cg, key: key, spot: spot) {
                    GeometryReader { proxy in
                        Image("Daisy").resizable().scaledToFit()
                            .frame(width: proxy.size.width * place.width)
                            .rotationEffect(.degrees(-DaisyPlacement.tilt))
                            .position(x: proxy.size.width * place.center.x, y: proxy.size.height * place.center.y)
                    }
                    .allowsHitTesting(false)
                }
            }
    }
}

/// Parent A's silhouette and shading in parent B's color (`MoriModel.paint` does the same to the model).
private struct TintedMori: View {
    let shape: UIImage
    let color: Color
    var body: some View {
        Image(uiImage: shape).resizable().scaledToFit()
            .grayscale(1)
            .brightness(0.12)
            .colorMultiply(color)
    }
}

/// Small caches so lists of babies do not repeat the pixel work.
@MainActor
private enum DaisyCache {
    static var results: [String: DaisyPlacement.Result] = [:]
    static func place(_ image: CGImage, key name: String, spot: DaisySpot) -> DaisyPlacement.Result? {
        let key = "\(name)-\(spot.x)-\(spot.belowEars)-\(spot.drop)"
        if let hit = results[key] { return hit }
        let result = DaisyPlacement.place(on: image, spot: spot)
        results[key] = result
        return result
    }
}

/// The average color of a character's visible pixels, used as its "main color".
@MainActor
enum BodyColor {
    private static var cache: [String: Color] = [:]
    private static let context = CIContext(options: [.workingColorSpace: NSNull()])

    static func of(_ assetName: String) -> Color? {
        if let hit = cache[assetName] { return hit }
        guard let image = UIImage(named: assetName), let input = CIImage(image: image),
              let filter = CIFilter(name: "CIAreaAverage",
                                    parameters: [kCIInputImageKey: input, kCIInputExtentKey: CIVector(cgRect: input.extent)]),
              let output = filter.outputImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(output, toBitmap: &pixel, rowBytes: 4, bounds: output.extent, format: .RGBA8, colorSpace: nil)
        let alpha = Double(pixel[3]) / 255
        guard alpha > 0.01 else { return nil }
        // the average includes transparent pixels (premultiplied); divide them back out
        let color = Color(red: min(1, Double(pixel[0]) / 255 / alpha),
                          green: min(1, Double(pixel[1]) / 255 / alpha),
                          blue: min(1, Double(pixel[2]) / 255 / alpha))
        cache[assetName] = color
        return color
    }
}
