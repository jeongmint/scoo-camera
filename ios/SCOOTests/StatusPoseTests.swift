import XCTest
@testable import SCOO

final class StatusPoseTests: XCTestCase {
    /// Mori never leaves the scene, whatever it does.
    func testStaysInsideTheScene() {
        for activity in FriendActivity.allCases {
            for step in 0..<200 {
                let pose = StatusPose(activity, at: Double(step) * 0.05)
                let turn = abs(pose.degrees) * .pi / 180
                let tall = pose.size * pose.stretch, wide = pose.size * (2 - pose.stretch)
                XCTAssertGreaterThan(pose.lift, 0, "\(activity)")
                XCTAssertLessThanOrEqual(pose.lift + tall * cos(turn) + wide * sin(turn) * 0.1, 1.02, "\(activity)")
            }
        }
    }

    func testProps() {
        XCTAssertEqual(StatusPose(.sitting, at: 0).prop, .cushion)
        XCTAssertEqual(StatusPose(.lying, at: 0).prop, .mat)
        XCTAssertEqual(StatusPose(.cycling, at: 0).prop, .bike)
        XCTAssertEqual(StatusPose(.vehicle, at: 0).prop, .car)
        XCTAssertEqual(StatusPose(.walking, at: 0).prop, StatusPose.Prop.none)
    }
}
