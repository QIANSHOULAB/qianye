import Foundation
import XCTest
@testable import YiyeKit

/// 160：右滑扔——划过一半松手就扔（340）；线内弹回；过线、回线各轻震一下；垃圾桶过线后跟着纸条走
final class Swipe160Tests: XCTestCase {
    let w = 370.0

    func testReleaseAroundHalf() {
        let s = SwipeTrash(width: w)
        XCTAssertTrue(s.release(w * 0.8))           // 拖到 80% 松手：扔
        XCTAssertFalse(s.release(w * 0.45))         // 45%：弹回
        XCTAssertTrue(s.release(w * 0.5))           // 正好一半：扔
    }

    func testOutThenBackStays() {
        var s = SwipeTrash(width: w)
        XCTAssertEqual(s.move(w * 0.3), .none)
        XCTAssertEqual(s.move(w * 0.49), .none)     // 不到一半：不震
        XCTAssertEqual(s.move(w * 0.8), .crossed)   // 过线：震
        XCTAssertEqual(s.move(w * 0.85), .none)     // 还在线外：不再震
        XCTAssertEqual(s.move(w * 0.4), .back)      // 拖回线内：再震一下
        XCTAssertFalse(s.release(w * 0.4))          // 拖到 80% 再拖回 40% 松手：还在
        XCTAssertFalse(s.past)
    }

    func testHalfwayTrashesShortOfHalfSnapsBack() {
        var s = SwipeTrash(width: w)
        XCTAssertEqual(s.move(w * 0.5), .crossed)   // 拖到一半：震
        XCTAssertTrue(s.release(w * 0.5))           // 松手就扔
        let short = SwipeTrash(width: w)
        XCTAssertFalse(short.release(w * 0.5 - 1))  // 不到一半：弹回
    }

    func testBegins() {
        XCTAssertTrue(SwipeTrash.begins(dx: 12, dy: 3, selecting: false, swipeOpen: false))
        XCTAssertFalse(SwipeTrash.begins(dx: 30, dy: 200, selecting: false, swipeOpen: false))   // 斜着往下：滚列表
        XCTAssertFalse(SwipeTrash.begins(dx: -20, dy: 0, selecting: false, swipeOpen: false))    // 往左：系统的左滑
        XCTAssertTrue(SwipeTrash.begins(dx: 3, dy: 0, selecting: false, swipeOpen: false))       // 走 3 点系统就来问了：要认
        XCTAssertFalse(SwipeTrash.begins(dx: 1, dy: 0, selecting: false, swipeOpen: false))      // 还没走够
        XCTAssertFalse(SwipeTrash.begins(dx: 3, dy: 3, selecting: false, swipeOpen: false))      // 横竖一样：不算横
        XCTAssertFalse(SwipeTrash.begins(dx: 40, dy: 0, selecting: true, swipeOpen: false))      // 批量选里不扔
        XCTAssertFalse(SwipeTrash.begins(dx: 40, dy: 0, selecting: false, swipeOpen: true))      // 左滑开着：是收回去
    }

    func testIconFollowsAfterLine() {
        let s = SwipeTrash(width: w)
        XCTAssertEqual(s.iconX(w * 0.4, iconWidth: 60), 18)                    // 线内：停在最左边
        XCTAssertEqual(s.iconX(w * 0.8, iconWidth: 60), w * 0.8 - 60 - 18)     // 线外：跟着纸条左边走
    }
}
