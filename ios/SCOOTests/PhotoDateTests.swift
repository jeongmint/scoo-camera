import XCTest
import UIKit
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

    func testATokyoPhotoKeepsItsMomentAndItsDay() throws {
        // 00:30 on 1 January in Tokyo is still 31 December in UTC (and in most places west of Japan).
        let taken = try XCTUnwrap(PhotoMetadata.parse("2026:01:01 00:30:00", offset: "+09:00"))
        XCTAssertEqual(taken.date, Date(timeIntervalSince1970: 1_767_195_000), "원본의 절대 시각")
        let tokyo = try XCTUnwrap(taken.zone)
        XCTAssertEqual(DateStamp.text(taken.date, zone: tokyo), "2026 . 01 . 01", "도쿄 날짜로 인쇄")
        XCTAssertEqual(DateStamp.text(taken.date, zone: TimeZone(identifier: "America/Los_Angeles")!), "2025 . 12 . 31")

        // Written into our own JPEG for Tokyo and read back: the same moment and offset.
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8), format: format).image { context in
            UIColor.gray.setFill(); context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let jpeg = try XCTUnwrap(PhotoMetadata.jpeg(image, takenAt: taken.date, zone: tokyo))
        let back = try XCTUnwrap(PhotoMetadata.taken(jpeg))
        XCTAssertEqual(back.date, taken.date)
        XCTAssertEqual(back.zone?.secondsFromGMT(), 9 * 3600)
    }

    func testOffsetsAreReadOrRefused() {
        XCTAssertEqual(PhotoMetadata.zone(fromOffset: "-03:30")?.secondsFromGMT(), -(3 * 3600 + 30 * 60))
        XCTAssertEqual(PhotoMetadata.zone(fromOffset: "+00:00")?.secondsFromGMT(), 0)
        XCTAssertNil(PhotoMetadata.zone(fromOffset: "09:00"))
        XCTAssertNil(PhotoMetadata.zone(fromOffset: "+9"))
        // No offset: read as this iPhone's own time, with no zone.
        XCTAssertNil(PhotoMetadata.parse("2026:01:01 00:30:00", offset: nil)?.zone)
    }
}
