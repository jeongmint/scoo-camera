import XCTest
@testable import SCOO

final class AvatarPoseTests: XCTestCase {
    private func assertClose(_ a: AvatarPose, _ b: AvatarPose, accuracy: Float = 1e-4, file: StaticString = #filePath, line: UInt = #line) {
        let pairs: [(Float, Float)] = [(a.lift, b.lift), (a.lean, b.lean), (a.tilt, b.tilt), (a.squash, b.squash), (a.eyes, b.eyes),
                                       (a.offsetX, b.offsetX), (a.offsetZ, b.offsetZ)]
        for (x, y) in pairs { XCTAssertEqual(x, y, accuracy: accuracy, file: file, line: line) }
    }

    func testEveryStateHasItsOwnLook() {
        XCTAssertEqual(AvatarClip.state(.sitting).pose(at: 0).prop, .cushion)
        XCTAssertEqual(AvatarClip.state(.sitting).pose(at: 0).lift, AvatarClip.cushionTop)
        // Asleep on its side, eyes shut.
        XCTAssertGreaterThan(AvatarClip.state(.lying).pose(at: 0).tilt, 1.2)
        XCTAssertLessThan(AvatarClip.state(.lying).pose(at: 0).eyes, 0.2)
        XCTAssertEqual(AvatarClip.state(.cycling).pose(at: 0).prop, .bike)
        XCTAssertEqual(AvatarClip.state(.vehicle).pose(at: 0).prop, .car)
        // 운동 중: jumping in place, long in the air, flat on the ground, facing the viewer.
        XCTAssertEqual(AvatarClip.state(.exercising).pose(at: 0).yaw, .pi)
        XCTAssertGreaterThan(AvatarClip.state(.exercising).pose(at: 0.2).lift, 0.2)
        XCTAssertLessThan(AvatarClip.state(.exercising).pose(at: 0.2).squash, 0)
        XCTAssertGreaterThan(AvatarClip.state(.exercising).pose(at: 0.6).squash, 0.2)
        XCTAssertEqual(AvatarAnimator.route(from: .state(.exercising), to: .state(.sitting)), [AvatarClip.crouch, .state(.sitting)])
        XCTAssertEqual(AvatarClip.state(.standing).pose(at: 0).lift, 0)
        // In place, the figure turns to the pin camera (+Z), asleep too.
        for state in [FriendActivity.standing, .sitting, .lying] {
            XCTAssertEqual(AvatarClip.state(state).pose(at: 0).yaw, .pi, accuracy: 1e-6)
        }
        XCTAssertEqual(AvatarClip.crouch.pose(at: 0).yaw, .pi)
        // No state (position only) and "가만히" stand like standing.
        assertClose(AvatarClip.state(nil).pose(at: 3), AvatarClip.state(.standing).pose(at: 3))
        assertClose(AvatarClip.state(.unknown).pose(at: 3), AvatarClip.state(.standing).pose(at: 3))
    }

    func testWalkingWaddlesAndLoops() {
        let walk = AvatarClip.state(.walking)
        let a = walk.pose(at: 1.1 / 4), b = walk.pose(at: 1.1 * 3 / 4)
        // To one side, then to the other, off the ground both times.
        XCTAssertGreaterThan(a.tilt, 0.1)
        XCTAssertEqual(a.tilt, -b.tilt, accuracy: 1e-5)
        XCTAssertGreaterThan(a.lift, 0.04)
        XCTAssertGreaterThan(b.lift, 0.04)
        // On the ground between steps, a little flat.
        XCTAssertEqual(walk.pose(at: 0).lift, 0, accuracy: 1e-5)
        XCTAssertGreaterThan(walk.pose(at: 0).squash, 0)
        // Stays on its little loop and faces along it.
        for t in stride(from: 0.0, to: 12, by: 0.7) {
            let pose = walk.pose(at: t)
            XCTAssertEqual((pose.offsetX * pose.offsetX + pose.offsetZ * pose.offsetZ).squareRoot(), 0.24, accuracy: 1e-4)
            let next = walk.pose(at: t + 0.01)
            let dx = next.offsetX - pose.offsetX, dz = next.offsetZ - pose.offsetZ
            let length = (dx * dx + dz * dz).squareRoot()
            XCTAssertEqual(dx / length, -sin(pose.yaw), accuracy: 0.01)
            XCTAssertEqual(dz / length, -cos(pose.yaw), accuracy: 0.01)
        }
        // Running hops higher and leans further.
        XCTAssertGreaterThan(AvatarClip.state(.running).pose(at: 0.155).lift, a.lift)
        XCTAssertGreaterThan(AvatarClip.state(.running).pose(at: 0).lean, a.lean)
    }

    func testTheBodyRestsOnTheGround() {
        let half = SIMD3<Float>(0.3, 0.4, 0.25)
        var pose = AvatarPose()
        XCTAssertEqual(pose.centerHeight(half: half), 0.4, accuracy: 1e-6)
        pose.squash = 0.25
        XCTAssertEqual(pose.centerHeight(half: half), 0.3, accuracy: 1e-6)
        pose.squash = 0
        pose.tilt = .pi / 2
        XCTAssertEqual(pose.centerHeight(half: half), 0.3, accuracy: 1e-6, "옆으로 누우면 옆구리로 닿아요")
        pose.lift = 0.1
        XCTAssertEqual(pose.centerHeight(half: half), 0.4, accuracy: 1e-6)
    }

    func testBlendIsFourTenthsOfASecond() {
        var animator = AvatarAnimator(.walking, at: 0)
        assertClose(animator.pose(at: 1), AvatarClip.state(.walking).pose(at: 1))
        animator.set(.running, at: 10)
        // Starts where walking was, ends at running, eased in between.
        assertClose(animator.pose(at: 10), AvatarClip.state(.walking).pose(at: 10))
        assertClose(animator.pose(at: 10.4), AvatarClip.state(.running).pose(at: 10.4))
        let middle = animator.pose(at: 10.2)
        let half = AvatarPose.mix(AvatarClip.state(.walking).pose(at: 10.2), AvatarClip.state(.running).pose(at: 10.2), 0.5)
        assertClose(middle, half)
        // Setting the same state again changes nothing.
        animator.set(.running, at: 11)
        assertClose(animator.pose(at: 11), AvatarClip.state(.running).pose(at: 11))
    }

    func testSittingDownGoesThroughACrouch() {
        XCTAssertEqual(AvatarAnimator.route(from: .state(.standing), to: .state(.sitting)), [.crouch, .state(.sitting)])
        XCTAssertEqual(AvatarAnimator.route(from: .state(.sitting), to: .state(.walking)), [.crouch, .state(.walking)])
        XCTAssertEqual(AvatarAnimator.route(from: .state(.walking), to: .state(.lying)), [.crouch, .state(.sitting), .state(.lying)])
        XCTAssertEqual(AvatarAnimator.route(from: .state(.lying), to: .state(.standing)), [.state(.sitting), .crouch, .state(.standing)])
        XCTAssertEqual(AvatarAnimator.route(from: .state(.walking), to: .state(.running)), [.state(.running)])
        XCTAssertEqual(AvatarAnimator.route(from: .state(.sitting), to: .state(.lying)), [.state(.lying)])

        var animator = AvatarAnimator(.standing, at: 0)
        animator.set(.sitting, at: 5)
        XCTAssertEqual(animator.current, .crouch)
        animator.advance(to: 5.3)
        XCTAssertEqual(animator.current, .crouch, "웅크리기를 다 하기 전엔 넘어가지 않아요")
        animator.advance(to: 5.5)
        XCTAssertEqual(animator.current, .state(.sitting))
        XCTAssertTrue(animator.queue.isEmpty)
        // The handover happened at 5.45, so by 5.85 the blend is done.
        assertClose(animator.pose(at: 5.85), AvatarClip.state(.sitting).pose(at: 5.85))
    }

    func testAnInterruptedBlendDoesNotJump() {
        var animator = AvatarAnimator(.walking, at: 0)
        animator.set(.running, at: 10)
        let before = animator.pose(at: 10.2)
        animator.set(.cycling, at: 10.2)
        assertClose(animator.pose(at: 10.2), before)
    }

    func testMixTakesTheShortWayRound() {
        var a = AvatarPose(), b = AvatarPose()
        a.yaw = 0.1
        b.yaw = 2 * .pi - 0.1
        XCTAssertEqual(AvatarPose.mix(a, b, 0.5).yaw, 0, accuracy: 1e-5)
        a.prop = .cushion; a.propWeight = 1
        XCTAssertEqual(AvatarPose.mix(a, b, 0.25).prop, .cushion)
        XCTAssertEqual(AvatarPose.mix(a, b, 0.25).propWeight, 0.5, accuracy: 1e-6)
        XCTAssertEqual(AvatarPose.mix(a, b, 0.75).prop, .none)
    }

    func testFramingGrowsWithZoomAndKeepsLoopsInside() {
        XCTAssertEqual(AvatarFraming.pinSide(mapDistance: 5_000), 84)
        XCTAssertEqual(AvatarFraming.pinSide(mapDistance: 1_200), 84, accuracy: 1e-9)
        XCTAssertEqual(AvatarFraming.pinSide(mapDistance: 300), 168, accuracy: 1e-9)
        XCTAssertEqual(AvatarFraming.pinSide(mapDistance: 50), 200)
        XCTAssertEqual(AvatarFraming.pinSide(mapDistance: 0), 84)
        XCTAssertEqual(AvatarFraming.elevation(mapPitch: 0), 45)
        XCTAssertEqual(AvatarFraming.elevation(mapPitch: 80), 22)
        // Every moving clip stays within the half width the camera sees at the figure (fov 34°), with a margin.
        let halfWidth = AvatarFraming.cameraDistance * tan(17 * .pi / 180)
        for state in [FriendActivity.walking, .running, .cycling, .vehicle] {
            for t in stride(from: 0.0, to: 12, by: 0.25) {
                let pose = AvatarClip.state(state).pose(at: t)
                XCTAssertLessThan((pose.offsetX * pose.offsetX + pose.offsetZ * pose.offsetZ).squareRoot() + AvatarFraming.moriSize / 2, halfWidth, "\(state)")
            }
        }
    }
}
