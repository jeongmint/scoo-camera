import XCTest
@testable import SCOO

final class CameraHelpTests: XCTestCase {
    func testFirstOnlyHowToShootThenOneGestureAtATime() {
        XCTAssertEqual(CameraTip.next(photos: 0, moved: false, filmed: false, talked: false), .shoot)
        XCTAssertNil(CameraTip.next(photos: 1, moved: false, filmed: false, talked: false), "첫 사진 뒤엔 잠깐 조용히")
        XCTAssertEqual(CameraTip.next(photos: 3, moved: false, filmed: false, talked: false), .move)
        XCTAssertNil(CameraTip.next(photos: 3, moved: true, filmed: false, talked: false), "옮겨 봤으면 다음 때까지 조용히")
        XCTAssertEqual(CameraTip.next(photos: 6, moved: true, filmed: false, talked: false), .video)
        XCTAssertEqual(CameraTip.next(photos: 10, moved: true, filmed: true, talked: false), .talk)
        XCTAssertNil(CameraTip.next(photos: 50, moved: true, filmed: true, talked: true), "다 해 봤으면 안내 없음")
        XCTAssertEqual(CameraTip.next(photos: 8, moved: true, filmed: true, talked: false, resized: false), .resize)
        XCTAssertEqual(CameraTip.next(photos: 10, moved: true, filmed: true, talked: false, resized: true), .talk)
        XCTAssertEqual(CameraTip.shoot.text(name: "멜로"), "멜로를 눌러 찰칵")
        XCTAssertEqual(CameraTip.talk.text(name: "귤"), "위의 말풍선을 누르면 귤이랑 이야기해요")
    }

    func testMessageAfterAPhoto() {
        let lv1 = GrowthRules.growth(for: 12)
        XCTAssertEqual(ShotMessage.text(name: "멜로", together: true, firstTogether: true, mission: nil, isFood: false,
                                        gain: 12, oldLevel: 1, growth: lv1),
                       "첫 사진 찰칵! 멜로가 +12 EXP 받았어요 · LV.1 12/100")
        XCTAssertTrue(ShotMessage.text(name: "멜로", together: true, firstTogether: false, mission: "하늘", isFood: false,
                                       gain: 27, oldLevel: 1, growth: lv1).hasPrefix("오늘의 미션 성공! 하늘 찰칵"))
        XCTAssertEqual(ShotMessage.text(name: "귤", together: true, firstTogether: false, mission: nil, isFood: true,
                                        gain: 20, oldLevel: 1, growth: lv1),
                       "귤이랑 같이 찰칵! 냠냠, 든든한 한 끼 · +20 EXP")
        XCTAssertEqual(ShotMessage.text(name: "도도", together: true, firstTogether: false, mission: nil, isFood: false,
                                        gain: 20, oldLevel: 2, growth: GrowthRules.growth(for: 205)),
                       "도도가 성장기에 들어섰어! 🌿")
        XCTAssertEqual(ShotMessage.text(name: "모리", together: false, firstTogether: false, mission: nil, isFood: false,
                                        gain: 20, oldLevel: 2, growth: GrowthRules.growth(for: 205)),
                       "모리, LV.3! 또 자랐어 🌱", "기본 모리는 성장 단계가 없어요")
    }

    func testNextChangeToLookForwardTo() {
        XCTAssertEqual(GrowthNote.next(xp: 50, hasStages: true), "성장기까지 50 EXP")
        XCTAssertEqual(GrowthNote.next(xp: 176, hasStages: true), "만개까지 24 EXP")
        XCTAssertEqual(GrowthNote.next(xp: 250, hasStages: true), "다음 레벨까지 50 EXP", "레벨 3이면 만개")
        XCTAssertEqual(GrowthNote.next(xp: 450, hasStages: true), "다음 레벨까지 50 EXP", "만개 뒤엔 다음 레벨")
        XCTAssertEqual(GrowthNote.next(xp: 176, hasStages: false), "다음 레벨까지 24 EXP", "기본 모리는 단계가 없어요")
        XCTAssertEqual(GrowthNote.milestone(together: 1), "함께 찍은 첫 사진!")
        XCTAssertEqual(GrowthNote.milestone(together: 3), "함께 찍은 사진 3장!")
        XCTAssertNil(GrowthNote.milestone(together: 4))
        XCTAssertNil(GrowthNote.milestone(together: nil))
    }
}
