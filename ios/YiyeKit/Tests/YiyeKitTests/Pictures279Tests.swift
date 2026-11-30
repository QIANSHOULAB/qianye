import Foundation
import XCTest
@testable import YiyeKit

/// 279：相册一次选多张：几张认出来的字接成一份、寄给大管家的那份什么时候缩
final class Pictures279Tests: XCTestCase {
    private func part(_ md: String, unsure: [NSRange] = [], original: UInt8) -> Intake {
        Intake(kind: .photo, markdown: md, unsure: unsure, originals: [Data([original])])
    }

    func testJoinedKeepsOrderWithOneBlankLine() {
        let x = PictureBatch.joined([part("\nCHARLIE\n\n\n", original: 3), part("ALPHA\nmore", original: 1), part("BRAVO  \n", original: 2)])
        XCTAssertEqual(x?.markdown, "CHARLIE\n\nALPHA\nmore\n\nBRAVO")
        XCTAssertEqual(x?.originals, [Data([3]), Data([1]), Data([2])])
        XCTAssertEqual(x?.kind, .photo)
    }

    func testUnsureRangesMoveWithTheirPart() {
        let a = part("ab", unsure: [NSRange(location: 0, length: 1)], original: 1)
        let b = part("\ncd", unsure: [NSRange(location: 2, length: 1)], original: 2)          // 前面一个空行会被去掉
        let x = PictureBatch.joined([a, b])!
        XCTAssertEqual(x.markdown, "ab\n\ncd")
        XCTAssertEqual(x.unsure, [NSRange(location: 0, length: 1), NSRange(location: 5, length: 1)])
        XCTAssertEqual((x.markdown as NSString).substring(with: x.unsure[1]), "d")
    }

    func testEmptyPartsAreSkippedWithTheirPhotos() {
        let x = PictureBatch.joined([part("  \n", original: 1), part("only", original: 2)])
        XCTAssertEqual(x?.markdown, "only")
        XCTAssertEqual(x?.originals, [Data([2])])
        XCTAssertNil(PictureBatch.joined([part("", original: 1)]))
        XCTAssertNil(PictureBatch.joined([]))
    }

    func testLetterShrinksOnlyWhenBig() {
        XCTAssertNil(PictureBatch.letterSide(count: 1, bytes: 900_000))
        XCTAssertNil(PictureBatch.letterSide(count: 9, bytes: 6_000_000))
        XCTAssertEqual(PictureBatch.letterSide(count: 9, bytes: 6_000_001), 1600)
        XCTAssertEqual(PictureBatch.letterSide(count: 30, bytes: 18_000_000), 1280)
        XCTAssertEqual(PictureBatch.letterSide(count: 21, bytes: 1_000_000), 1280)
    }

    func testOriginalSide() {
        XCTAssertEqual(PictureBatch.originalSide(count: 1), 2048)
        XCTAssertEqual(PictureBatch.originalSide(count: 20), 2048)
        XCTAssertEqual(PictureBatch.originalSide(count: 21), 2000)
        XCTAssertEqual(PictureBatch.limit, 30)
    }
}
