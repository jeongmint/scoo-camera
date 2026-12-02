import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins

/// The film looks. Each keeps the CCD finish (soft glow, slight softness, fine grain in the shadows) and differs in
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
        case .toasty: return "따뜻하고 진한, 그림 같은 색"
        case .mellow: return "포근하고 부드러운 빛"
        case .plush: return "보드라운 빨강, 맑고 차가운 흰빛"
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

    /// Grain, relative to Eternal's.
    private var grain: Double {
        switch self {
        case .eternal: return 1
        case .vibey: return 1.4
        case .airy, .toasty: return 0.7
        case .mellow: return 0.85
        case .plush: return 0.9
        }
    }

    /// Toasty's painted texture: the old camera smoothed fine detail away and then sharpened edges hard, so flat areas
    /// look brushed and outlines look drawn.
    private var painterly: Bool { self == .toasty }

    func apply(to input: CIImage, finishing: Bool) -> CIImage {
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
            if let noise = CIFilter.randomGenerator().outputImage {
                let monoNoise = noise.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.25])
                let amount = CGFloat(grain)
                let grainImage = monoNoise.applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0.012 * amount, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0.012 * amount, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0.014 * amount, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                    "inputBiasVector": CIVector(x: -0.006 * amount, y: -0.006 * amount, z: -0.007 * amount, w: 0)
                ]).cropped(to: input.extent)
                let noisy = grainImage.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: image])
                let shadowMask = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
                    .applyingFilter("CIColorInvert")
                image = noisy.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: shadowMask])
            }
        }
        return image.cropped(to: input.extent)
    }
}
