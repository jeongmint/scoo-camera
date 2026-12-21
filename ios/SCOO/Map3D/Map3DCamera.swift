import Foundation

/// 3D 지도 카메라: picks up exactly where the MapKit camera was (center, distance, heading, pitch), so the switch
/// from the map to the 3D scene does not jump, then settles behind and above the friend (45°) the way a car's
/// navigation follows the car. Scene axes as in `LocalFrame`: x east, y up, z south.
struct CameraPose: Equatable, Sendable {
    var eye: SIMD3<Double>
    var target: SIMD3<Double>
    /// Vertical field of view, degrees.
    var fieldOfView: Double
}

enum Map3DCamera {
    /// MapKit does not publish its lens; about 30° vertical matches its 3D map on iPhone (tune on a device).
    static let mapKitFieldOfView = 30.0
    /// Follow camera: 45° above, this far from the friend, looking at a point a little above the ground.
    static let followElevation = 45.0
    static let followDistance = 90.0
    static let followFieldOfView = 40.0
    static let lookHeight = 2.0
    static let transition: TimeInterval = 1.8

    /// The horizontal direction a camera with this heading looks toward (heading: degrees clockwise from north).
    static func forward(heading: Double) -> SIMD3<Double> {
        let h = heading * .pi / 180
        return SIMD3(sin(h), 0, -cos(h))
    }

    /// The MapKit camera in scene coordinates. `center` is the map center relative to the friend (`LocalFrame`),
    /// `distance` the eye-to-center distance MapKit reports, `pitch` degrees from looking straight down.
    static func fromMap(center: SIMD2<Double>, distance: Double, heading: Double, pitch: Double) -> CameraPose {
        let target = SIMD3(center.x, 0, center.y)
        let p = min(max(pitch, 0), 89) * .pi / 180
        // Straight down still needs a direction for "up" on screen; keep it a hair off vertical.
        let tilt = max(p, 0.001)
        let back = -forward(heading: heading)
        let eye = target + back * (distance * sin(tilt)) + SIMD3(0, distance * cos(tilt), 0)
        return CameraPose(eye: eye, target: target, fieldOfView: mapKitFieldOfView)
    }

    /// Behind the friend (the map's heading kept, so north stays where it was), 45° above.
    static func follow(heading: Double, around point: SIMD3<Double> = .zero) -> CameraPose {
        let e = followElevation * .pi / 180
        let target = point + SIMD3(0, lookHeight, 0)
        let eye = target - forward(heading: heading) * (followDistance * cos(e)) + SIMD3(0, followDistance * sin(e), 0)
        return CameraPose(eye: eye, target: target, fieldOfView: followFieldOfView)
    }

    /// Eased flight from `a` to `b` at `t` (0…1). The eye moves on a sphere around the moving target (distance,
    /// direction and elevation each interpolated), so it swings down and round instead of cutting through buildings.
    static func blend(_ a: CameraPose, _ b: CameraPose, _ t: Double) -> CameraPose {
        let w = smoothstep(min(max(t, 0), 1))
        // Exactly the end poses at the ends (the round trip through spherical coordinates is not exact).
        if w <= 0 { return a }
        if w >= 1 { return b }
        let target = a.target + (b.target - a.target) * w
        let sa = spherical(a.eye - a.target), sb = spherical(b.eye - b.target)
        var turn = (sb.azimuth - sa.azimuth).truncatingRemainder(dividingBy: 2 * .pi)
        if turn > .pi { turn -= 2 * .pi } else if turn < -.pi { turn += 2 * .pi }
        // Distance in log space: a 3 km map camera landing at 90 m should not spend the whole flight far away.
        let radius = exp(log(max(sa.radius, 1e-3)) + (log(max(sb.radius, 1e-3)) - log(max(sa.radius, 1e-3))) * w)
        let azimuth = sa.azimuth + turn * w
        let elevation = sa.elevation + (sb.elevation - sa.elevation) * w
        let eye = target + SIMD3(cos(elevation) * sin(azimuth), sin(elevation), cos(elevation) * cos(azimuth)) * radius
        return CameraPose(eye: eye, target: target, fieldOfView: a.fieldOfView + (b.fieldOfView - a.fieldOfView) * w)
    }

    static func smoothstep(_ x: Double) -> Double { x * x * (3 - 2 * x) }

    /// Radius, azimuth (from +z toward +x) and elevation (from the ground) of an offset.
    static func spherical(_ v: SIMD3<Double>) -> (radius: Double, azimuth: Double, elevation: Double) {
        let radius = (v * v).sum().squareRoot()
        guard radius > 1e-9 else { return (0, 0, .pi / 2) }
        return (radius, atan2(v.x, v.z), asin(max(-1, min(1, v.y / radius))))
    }
}

extension Map3DCamera {
    /// The same view seen from a scene whose origin moved by `offset` (old-scene coordinates of the new origin).
    static func shifted(_ pose: CameraPose, by offset: SIMD3<Double>) -> CameraPose {
        CameraPose(eye: pose.eye - offset, target: pose.target - offset, fieldOfView: pose.fieldOfView)
    }
}

/// What the 3D 지도 does when the friend's shared position changes while it is open.
enum Map3DMove: Equatable {
    /// Moved less than a few meters (the position is rounded to about 100 m anyway).
    case stay
    /// Still inside the loaded city: the figure walks there (scene coordinates, x east, y south).
    case walk(SIMD2<Double>)
    /// Too far from the loaded buildings: rebuild the city and the photo cards around the new position.
    case recenter

    /// Beyond this distance from the scene's origin the city is rebuilt (the loaded radius is `CityTiles.radius`,
    /// and the follow camera looks about 100 m around the friend).
    static let recenterDistance = 150.0

    static func plan(origin: GeoPoint, current: SIMD2<Double>, to point: GeoPoint) -> Map3DMove {
        let p = LocalFrame.project(point, origin: origin)
        let fromOrigin = (p.x * p.x + p.y * p.y).squareRoot()
        if fromOrigin > recenterDistance { return .recenter }
        let d = p - current
        return (d.x * d.x + d.y * d.y).squareRoot() < 3 ? .stay : .walk(p)
    }
}
