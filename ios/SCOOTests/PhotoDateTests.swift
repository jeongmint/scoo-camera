import XCTest
@testable import SCOO

final class PhotoDateTests: XCTestCase {
    func testAnImportedPhotoKeepsItsOwnDateForPrintingAndExport() {
        let added = Date(timeIntervalSince1970: 1_800_000_000)
        let lastYear = added.addingTimeInterval(-365 * 86_400)
        var record = PhotoRecord(id: UUID(), date: added, filename: "x.jpg", filter: "Eternal", isFood: false, mode: .daily,
                                 experience: 12, bonus: 0, classificationNote: "")
        XCTAssertEqual(record.shotDate, added, "찍은 사진은 추가한 때가 곧 찍은 때")
        record.takenAt = lastYear
        XCTAssertEqual(record.shotDate, lastYear, "불러온 사진은 원래 날짜로 내보내요")
        XCTAssertEqual(record.date, added, "앱에 들어온 때는 그대로(오늘의 사진·미션)")
    }

    func testOlderRecordsWithoutTakenAtStillDecode() throws {
        let record = PhotoRecord(id: UUID(), date: Date(timeIntervalSince1970: 0), filename: "x.jpg", filter: "Eternal",
                                 isFood: false, mode: .daily, experience: 12, bonus: 0, classificationNote: "")
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as! [String: Any]
        json.removeValue(forKey: "takenAt")
        let old = try JSONDecoder().decode(PhotoRecord.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.takenAt)
        XCTAssertEqual(old.shotDate, old.date)
    }
}
