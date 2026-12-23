import Foundation

/// Viewport-independent placement. Insets keep Mori away from camera controls.
struct MoriPlacement: Equatable {
    var x: Double
    var y: Double

    static let initial = MoriPlacement(x: 0.5, y: 0.74)

    func clamped(width: Double, height: Double, top: Double, bottom: Double, radius: Double) -> MoriPlacement {
        guard width > 0, height > 0 else { return .initial }
        let horizontal = min(width / 2, radius + 12)
        let lower = min(height / 2, top + radius + 16)
        let upper = max(lower, height - bottom - radius - 20)
        return MoriPlacement(
            x: min(max(x.isFinite ? x : Self.initial.x, horizontal / width), 1 - horizontal / width),
            y: min(max(y.isFinite ? y : Self.initial.y, lower / height), upper / height)
        )
    }
}

/// How big the floating 모리 is on the camera, and so in the photo: it grows a little with its EXP, times the size the
/// user picked (a pinch on it, or the slider in the camera options).
enum MoriSize {
    /// The picked size; 1 is the standard one.
    static let range: ClosedRange<Double> = 0.8...2.1
    static let standard = 1.0
    /// Never more than this much of the screen's width, so there is still a scene to photograph.
    static let widest = 0.55

    static func clamped(_ scale: Double) -> Double {
        scale.isFinite ? min(max(scale, range.lowerBound), range.upperBound) : standard
    }

    /// While pinching: catches on the standard size, so it is easy to find again.
    static func pinched(from base: Double, by magnification: Double) -> Double {
        let scale = clamped(base * magnification)
        return abs(scale - standard) < 0.04 ? standard : scale
    }

    /// In points.
    static func side(xp: Int, scale: Double, screenWidth: Double) -> Double {
        let grown = min(105, 78 + Double(max(0, xp)).squareRoot() * 0.3) * 1.2
        return min(grown * clamped(scale), max(100, screenWidth * widest))
    }

    /// A pinch is meant for the 모리 when its middle is on it or close by (it is smaller than two fingers).
    static func isPinched(distance: Double, side: Double) -> Bool { distance <= max(80, side * 0.7) }
}
