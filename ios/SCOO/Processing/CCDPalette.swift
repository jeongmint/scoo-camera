import Foundation

/// The other CCD looks, built like Eternal (`EternalPalette`): a tone curve, a saturation change, and small color
/// pushes into the shadows and the light. Mood approximations of mid-2000s compact cameras, not camera profiles.
enum CCDPalette {
    typealias RGB = EternalPalette.RGB

    struct Recipe {
        /// Output of the tone curve at x = 0, .025, .09, .22, .50, .78, .93, 1 (Eternal's points).
        let curve: [Double]
        let saturation: Double
        /// Added in the shadows, in the light, and everywhere (r, g, b).
        let shadow: (Double, Double, Double)
        let light: (Double, Double, Double)
        let overall: (Double, Double, Double)
        /// Extra push on reds (signs, brick, maple leaves), 0 = none.
        var red: Double = 0
        /// Turns greens toward teal (positive) or toward yellow (negative), 0 = none.
        var teal: Double = 0
        /// Extra push on blues and cyans (sky, glass, signs), 0 = none.
        var sky: Double = 0
    }

    static let curveX = [0.0, 0.025, 0.09, 0.22, 0.50, 0.78, 0.93, 1.0]

    /// Vibey: an old compact CCD at night and in the street. Warm brown shadows (measured on neutral grays in the
    /// reference photos: shadows r +0.015, b -0.012), punchy mids, highlights pushed bright like a built-in flash,
    /// and reds that stand out.
    static let vibey = Recipe(curve: [0, 0.018, 0.07, 0.2, 0.5, 0.82, 0.97, 1.0], saturation: 1.08,
                              shadow: (0.016, -0.002, -0.014), light: (0.004, 0.004, -0.004), overall: (0.004, 0.003, -0.006),
                              red: 0.05)
    /// Airy: a bright, clear compact CCD in daylight. Lifted blacks, bright mids, a faint green cast on neutrals and
    /// cool-cyan highlights (measured: neutrals g +0.011…0.014, highlights r -0.012), and teal-leaning greens
    /// (blue/red in greens 1.07 against 0.94 for Vibey).
    static let airy = Recipe(curve: [0.03, 0.045, 0.11, 0.25, 0.56, 0.84, 0.95, 0.99], saturation: 0.98,
                             shadow: (0, 0.009, -0.004), light: (-0.01, 0.006, 0.004), overall: (-0.003, 0.006, -0.002),
                             teal: 0.05)
    /// Toasty: a clear, fresh compact CCD in vivid mode. Deep blacks, bright clean whites, strong sky blues and
    /// cyans, reds that still stand out, and clean slightly cool grays (no yellow cast). The painted texture comes
    /// from `FilmLook` (smoothing, then sharpening), not from the colors. The first version followed the measured warm
    /// shadows of the reference photos and read as too yellow.
    static let toasty = Recipe(curve: [0, 0.012, 0.065, 0.2, 0.52, 0.84, 0.97, 1.0], saturation: 1.15,
                                shadow: (-0.004, 0.002, 0.008), light: (-0.008, 0.002, 0.008), overall: (-0.004, 0.002, 0.006),
                                red: 0.04, sky: 0.08)
    /// Mellow: a soft, low-contrast compact CCD. Lifted blacks and gentle whites, quiet colors, warm mids and light
    /// over cool shadows, and greens that lean yellow (measured: neutral mids r +0.019, b -0.014; blue/red in greens
    /// 0.74 against 1.07 for Airy).
    static let mellow = Recipe(curve: [0.035, 0.05, 0.11, 0.24, 0.5, 0.75, 0.88, 0.95], saturation: 0.9,
                               shadow: (-0.01, 0.002, 0.012), light: (0.012, -0.004, -0.006), overall: (0.006, -0.003, -0.006),
                               teal: -0.04)

    /// Plush: a late-2000s compact camera's warm daylight. Soft, deep reds, a creamy yellow-green cast on grays and
    /// whites, yellow-leaning greens, gently rolled-off highlights. Started from the Ricoh references (soft reds,
    /// flash look), then warmed toward a 2008 reference photo (measured on neutrals: g +0.021, b -0.028; greens
    /// blue/red 0.63); about 70% of that cast is applied so skin doesn't turn green.
    static let plush = Recipe(curve: [0.012, 0.025, 0.075, 0.2, 0.48, 0.78, 0.91, 0.97], saturation: 1.0,
                              shadow: (0.002, 0.006, -0.008), light: (0.008, 0.004, -0.014), overall: (0.006, 0.010, -0.016),
                              red: 0.05, teal: -0.04)

    static func curve(_ value: Double, _ y: [Double]) -> Double {
        let v = min(1, max(0, value))
        for i in 1..<curveX.count where v <= curveX[i] {
            let t = (v - curveX[i - 1]) / (curveX[i] - curveX[i - 1])
            return y[i - 1] + (y[i] - y[i - 1]) * t
        }
        return y.last!
    }

    static func map(_ input: RGB, _ recipe: Recipe) -> RGB {
        let luma = input.r * 0.2126 + input.g * 0.7152 + input.b * 0.0722
        var r = curve(luma + (input.r - luma) * recipe.saturation, recipe.curve)
        var g = curve(luma + (input.g - luma) * recipe.saturation, recipe.curve)
        var b = curve(luma + (input.b - luma) * recipe.saturation, recipe.curve)
        let shadow = (1 - EternalPalette.smoothstep(0.12, 0.55, luma)) * EternalPalette.smoothstep(0, 0.06, luma)
        let light = EternalPalette.smoothstep(0.42, 0.93, luma)
        if recipe.red > 0 {
            let redness = EternalPalette.smoothstep(0.05, 0.3, input.r - max(input.g, input.b))
            r += redness * recipe.red
            g -= redness * recipe.red * 0.3
        }
        if recipe.teal != 0 {
            let greenness = EternalPalette.smoothstep(0.03, 0.2, input.g - max(input.r, input.b))
            b += greenness * recipe.teal
            r -= greenness * recipe.teal * 0.5
        }
        if recipe.sky > 0 {
            let blueness = EternalPalette.smoothstep(0.03, 0.25, input.b - input.r)
            b += blueness * recipe.sky
            g += blueness * recipe.sky * 0.15
            r -= blueness * recipe.sky * 0.6
        }
        r += recipe.shadow.0 * shadow + recipe.light.0 * light + recipe.overall.0
        g += recipe.shadow.1 * shadow + recipe.light.1 * light + recipe.overall.1
        b += recipe.shadow.2 * shadow + recipe.light.2 * light + recipe.overall.2
        return RGB(r: min(1, max(0, r)), g: min(1, max(0, g)), b: min(1, max(0, b)))
    }

    /// CIColorCube data (premultiplied float RGBA, red fastest), like `EternalPalette.cubeData`.
    static func cubeData(_ recipe: Recipe) -> Data {
        let dimension = EternalPalette.dimension
        var values = [Float]()
        values.reserveCapacity(dimension * dimension * dimension * 4)
        let divisor = Double(dimension - 1)
        for blue in 0..<dimension {
            for green in 0..<dimension {
                for red in 0..<dimension {
                    let color = map(RGB(r: Double(red) / divisor, g: Double(green) / divisor, b: Double(blue) / divisor), recipe)
                    values.append(contentsOf: [Float(color.r), Float(color.g), Float(color.b), 1])
                }
            }
        }
        return values.withUnsafeBytes { Data($0) }
    }

    static let vibeyCube = cubeData(vibey)
    static let airyCube = cubeData(airy)
    static let toastyCube = cubeData(toasty)
    static let mellowCube = cubeData(mellow)
    static let plushCube = cubeData(plush)
}
