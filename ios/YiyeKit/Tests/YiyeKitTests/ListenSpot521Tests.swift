import XCTest
@testable import YiyeKit

final class ListenSpot521Tests: XCTestCase {
    private let marks = [ListenMark(t: 0, s: "a"), ListenMark(t: 8, s: "b"), ListenMark(t: 20, s: "c")]
    private func start(_ t: Double, path: String = "附件/a-听-1.mp3", marks m: [ListenMark]) -> Double {
        ListenSpotRule.start(ListenSpot(path: "附件/a-听-1.mp3", t: t), path: path, marks: m)
    }

    func testBackToSentenceStart() {
        XCTAssertEqual(start(27.5, marks: marks), 20)
        XCTAssertEqual(start(19.9, marks: marks), 8)
        XCTAssertEqual(start(20, marks: marks), 20)
        XCTAssertEqual(start(12, marks: [ListenMark(t: 15, s: "z")]), 12)          // 第一句还没开始：别往后跳
    }

    func testNoMarksBackThreeSeconds() {
        XCTAssertEqual(start(100, marks: []), 97)
        XCTAssertEqual(ListenSpotRule.start(nil, path: "p", marks: []), 0)
    }

    func testRecordingChanged() {
        XCTAssertEqual(start(100, path: "附件/a-听-1.m4a", marks: marks), 0)
    }

    func testTooEarlyAndNearlyDone() {
        XCTAssertNil(ListenSpotRule.spot(path: "p", at: 9.9, duration: 300))
        XCTAssertEqual(ListenSpotRule.spot(path: "p", at: 10, duration: 300), ListenSpot(path: "p", t: 10))
        XCTAssertNil(ListenSpotRule.spot(path: "p", at: 296, duration: 300))
        XCTAssertNotNil(ListenSpotRule.spot(path: "p", at: 294, duration: 300))
        XCTAssertNotNil(ListenSpotRule.spot(path: "p", at: 50, duration: 0))         // 还不知道多长：先记着
        XCTAssertTrue(ListenSpotRule.finished(296, duration: 300))
        XCTAssertFalse(ListenSpotRule.finished(296, duration: 0))
    }
}
