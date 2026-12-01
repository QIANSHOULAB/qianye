import XCTest
@testable import YiyeKit

/// 287：界面卡住的看门狗：0.5 秒过线、刚回前台不算、寄出去那一行写清在哪、刚点了什么
final class Hang287Tests: XCTestCase {
    func testStuckLine() {
        XCTAssertNil(HangRule.stuck(posted: 10, now: 10.4, since: 0))
        XCTAssertEqual(HangRule.stuck(posted: 10, now: 10.8, since: 0)!, 0.8, accuracy: 1e-9)
        XCTAssertNil(HangRule.stuck(posted: 10, now: 30, since: 6), "刚回前台 5 秒里丢的不算")
        XCTAssertNotNil(HangRule.stuck(posted: 12, now: 30, since: 6))
    }

    func testLine() {
        let a = HangNote(seconds: 1.26, screen: "机器人窗·御用试毒员", did: "点了发送", didAgo: 0.04, ended: true)
        XCTAssertEqual(a.line, "界面卡了 1.3 秒（机器人窗·御用试毒员 · 0.0 秒前点了发送）")
        let b = HangNote(seconds: 9, screen: "", did: "", didAgo: nil, ended: false, app: "0.7.56")
        XCTAssertEqual(b.line, "卡着被关掉了（卡了 9.0 秒以上，不知道哪个界面，0.7.56 版）")
        let c = HangNote(seconds: 0.7, screen: "便签列表", did: "点开机器人", didAgo: 40, ended: true)
        XCTAssertEqual(c.line, "界面卡了 0.7 秒（便签列表 · 之前点开机器人）")
    }

    func testRoundTrip() {
        let a = HangNote(seconds: 3.5, screen: "小书童窗", did: "点了发送", didAgo: 0.1, ended: false, app: "0.7.56")
        XCTAssertEqual(HangNote.decode(a.encoded()!), a)
        XCTAssertNil(HangNote.decode(Data("x".utf8)))
    }

    func testDiagNumbers() {
        let d = EarDiag(kind: .stall, entry: .none, line: "x", stall: 9, killed: true)
        XCTAssertEqual(d.numbers["stall"], 1)
        XCTAssertEqual(d.numbers["stallSec"], 9)
        XCTAssertEqual(d.numbers["killed"], 1)
        XCTAssertNil(EarDiag(kind: .stall, entry: .none, line: "x", stall: 1).numbers["killed"])
    }
}
