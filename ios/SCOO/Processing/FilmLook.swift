import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins

/// The film looks. Each keeps the CCD finish (soft glow, slight softness) and differs in grain (`grain`) and
/// color: Eternal first, then the other CCD moods (`CCDPalette`). Stored by raw value in photo records.
enum FilmLook: String, CaseIterable, Identifiable, Codable {
    case eternal = "Eternal"
    case vibey = "Vibey"
    case airy = "Airy"
    case toasty = "Toasty"
    case mellow = "Mellow"
    case plush = "Plush"
    var id: String { rawValue }

    /// What it is, in a few words, shown when the look changes.
    var note: String {
        switch self {
        case .eternal: return "차가운 그림자와 따뜻한 빛"
        case .vibey: return "옛날 콤팩트 디카의 밤거리"
        case .airy: return "맑고 산뜻한 낮의 디카"
        case .toasty: return "맑고 청량한 하늘빛"
        case .mellow: return "포근하고 부드러운 빛"
        case .plush: return "노르스름한 옛 디카의 낮"
        }
    }

    /// The next look when the name on the camera is tapped.
    var next: FilmLook {
        let all = FilmLook.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    private var cubeData: Data {
        switch self {
        case .eternal: return EternalPalette.cubeData
        case .vibey: return CCDPalette.vibeyCube
        case .airy: return CCDPalette.airyCube
        case .toasty: return CCDPalette.toastyCube
        case .mellow: return CCDPalette.mellowCube
        case .plush: return CCDPalette.plushCube
        }
    }

    /// Bloom strength; Airy and Mellow glow a little more, Vibey and Toasty less.
    private var glow: Double {
        switch self {
        case .eternal: return 0.045
        case .vibey: return 0.035
        case .airy: return 0.07
        case .toasty: return 0.03
        case .mellow: return 0.065
        case .plush: return 0.05
        }
    }

    /// Each look's own film grain: how strong, how big, how colorful, where in the picture, and its tint.
    struct Grain: Equatable {
        enum Zone { case shadows, midtones, everywhere }
        /// Peak change in brightness (0…1): the grain goes from −amount to +amount.
        var amount: Double
        /// Grain size in pixels of a 1600 px photo (scaled with the photo, so it looks the same at any size).
        var size: Double
        /// 0 gray grain … 1 colored (high ISO compact camera) grain.
        var color: Double
        var zone: Zone
        /// Per-channel strength (red, green, blue): a little blue for cool grain, yellow for Plush.
        var tint: (r: Double, g: Double, b: Double) = (1, 1, 1)

        static func == (a: Grain, b: Grain) -> Bool {
            a.amount == b.amount && a.size == b.size && a.color == b.color && a.zone == b.zone
                && a.tint.r == b.tint.r && a.tint.g == b.tint.g && a.tint.b == b.tint.b
        }
    }

    /// Barely there on every look (a level or two out of 255, like dithering); the looks differ in where, how big and how colorful.
    var grain: Grain {
        switch self {
        // Fine and nearly gray, in the shadows: the reference.
        case .eternal: return Grain(amount: 0.012, size: 1.2, color: 0.15, zone: .shadows, tint: (1, 1, 1.1))
        // Night street compact: a little color in the noise, mostly where it is dark.
        case .vibey: return Grain(amount: 0.014, size: 1.3, color: 0.3, zone: .shadows, tint: (1, 1, 1.15))
        // Clear daylight: finest and faintest.
        case .airy: return Grain(amount: 0.008, size: 1, color: 0.08, zone: .everywhere)
        // Painted and smoothed: almost none.
        case .toasty: return Grain(amount: 0.005, size: 1, color: 0, zone: .shadows)
        // Soft: bigger, gentle grain in the middle tones.
        case .mellow: return Grain(amount: 0.012, size: 2, color: 0.1, zone: .midtones)
        // Old yellowish compact: warm grain in the middle tones.
        case .plush: return Grain(amount: 0.013, size: 1.4, color: 0.2, zone: .midtones, tint: (1.15, 1.05, 0.8))
        }
    }

    /// Toasty's painted texture: the old camera smoothed fine detail away and then sharpened edges hard, so flat areas
    /// look brushed and outlines look drawn.
    private var painterly: Bool { self == .toasty }

    /// Adds `grain` on top of `image`: random noise grown to the grain size, partly gray, tinted, and kept to its zone.
    /// Core Image works in linear light, where the same step is many times bigger in the dark and middle tones than it
    /// looks; so the grain is added to the gamma-encoded picture (how it is seen, as on film) and turned back after.
    static func addGrain(_ grain: Grain, to image: CIImage, pixelScale: CGFloat, extent: CGRect) -> CIImage {
        guard grain.amount > 0, let random = CIFilter.randomGenerator().outputImage else { return image }
        let seen = image.applyingFilter("CILinearToSRGBToneCurve")
        let scale = max(1, CGFloat(grain.size) * pixelScale)
        // Grown noise is blended between samples, which lowers its spread to about 2/3: bring it back.
        let spread: CGFloat = scale > 1.05 ? 1.5 : 1
        let noise = random.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: grain.color])
        // Uniform 0…1 noise to −amount…+amount per channel (times the tint).
        let a = CGFloat(grain.amount) * spread
        let grainImage = noise.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 2 * a * grain.tint.r, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 2 * a * grain.tint.g, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 2 * a * grain.tint.b, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: -a * grain.tint.r, y: -a * grain.tint.g, z: -a * grain.tint.b, w: 0)
        ]).cropped(to: extent)
        let noisy = grainImage.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: seen])
        let curve: [CGFloat]
        switch grain.zone {
        case .everywhere: return noisy.applyingFilter("CISRGBToneCurveToLinear").cropped(to: extent)
        case .shadows: curve = [1, 0.85, 0.5, 0.2, 0.05]
        case .midtones: curve = [0.3, 0.8, 1, 0.8, 0.3]
        }
        // How much grain each brightness (as seen) gets (0, ¼, ½, ¾, 1 → curve).
        let mask = seen.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
            .applyingFilter("CIToneCurve", parameters: [
                "inputPoint0": CIVector(x: 0, y: curve[0]), "inputPoint1": CIVector(x: 0.25, y: curve[1]),
                "inputPoint2": CIVector(x: 0.5, y: curve[2]), "inputPoint3": CIVector(x: 0.75, y: curve[3]),
                "inputPoint4": CIVector(x: 1, y: curve[4]),
            ])
        return noisy.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: seen, kCIInputMaskImageKey: mask])
            .applyingFilter("CISRGBToneCurveToLinear")
            .cropped(to: extent)
    }

    /// `grained`: add the look's film grain when finishing (설정 › 카메라 › 필름 입자).
    func apply(to input: CIImage, finishing: Bool, grained: Bool = true) -> CIImage {
        // Use a defined sRGB LUT space so neutral reference grays don't shift with the device profile.
        var image = input.applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": EternalPalette.dimension,
            "inputCubeData": cubeData,
            "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB)!
        ])
        let pixelScale = max(input.extent.width, input.extent.height) / 1600
        let bloom = CIFilter.bloom()
        bloom.inputImage = image.clampedToExtent()
        bloom.radius = Float(3.2 * pixelScale)
        bloom.intensity = Float(glow)
        image = (bloom.outputImage ?? image).cropped(to: input.extent)

        if finishing {
            // Very slight CCD-like rolloff. Do not turn skin into a smoothed portrait preset.
            // Clean up sensor noise first so the only texture left is the fine grain added below.
            if painterly {
                image = image.clampedToExtent().applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.05, "inputSharpness": 0.2]).cropped(to: input.extent)
                image = image.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: [
                    kCIInputRadiusKey: 2.2 * pixelScale, kCIInputIntensityKey: 0.6
                ]).cropped(to: input.extent)
            } else {
                image = image.clampedToExtent().applyingFilter("CINoiseReduction", parameters: ["inputNoiseLevel": 0.02, "inputSharpness": 0.3]).cropped(to: input.extent)
                image = image.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 0.23 * pixelScale]).cropped(to: input.extent)
            }
            if grained { image = Self.addGrain(grain, to: image, pixelScale: pixelScale, extent: input.extent) }
        }
        return image.cropped(to: input.extent)
    }
}
