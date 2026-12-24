import XCTest
@testable import YiyeKit

/// 516：API / 施工队开关：谁最后拨的算谁的，信里带着，老大管家没有
final class Book516Tests: XCTestCase {
    func testTheLastTapWins() {
        let said = BookPay(side: .api, at: 100)
        XCTAssertEqual(BookPay.current(mine: BookPay(side: .crew, at: 200), said: said)?.side, .crew)      // 电脑还没收到信
        XCTAssertEqual(BookPay.current(mine: BookPay(side: .crew, at: 50), said: said)?.side, .api)        // 他后来用嘴换回来了
        XCTAssertEqual(BookPay.current(mine: nil, said: said), said)
        XCTAssertNil(BookPay.current(mine: BookPay(side: .crew, at: 200), said: nil))                       // 老大管家：没有开关
        XCTAssertEqual(BookPay.newer(said, BookPay(side: .crew, at: 0)), said)                              // 掌机从没拨过，不顶电脑说的
    }

    func testATapIsAlwaysLaterThanTheLastOneEvenWithASlowClock() {
        let p = BookPay.tapped(.crew, now: 90, after: BookPay(side: .api, at: 100))
        XCTAssertGreaterThan(p.at, 100)
        XCTAssertEqual(BookPay.tapped(.api, now: 500.12345, after: nil).at, 500.123)
    }

    func testStatusCarriesTheSwitch() throws {
        let st = try JSONDecoder().decode(BookStatus.self, from: Data(#"{"books":[],"pay":"crew","pay_at":12.5,"pay_now":"crew"}"#.utf8))
        XCTAssertEqual(st.pay, BookPay(side: .crew, at: 12.5))
        XCTAssertEqual(try JSONDecoder().decode(BookStatus.self, from: JSONEncoder().encode(st)).pay, st.pay)      // 存在手机上再读回来
        XCTAssertNil(try JSONDecoder().decode(BookStatus.self, from: Data(#"{"books":[]}"#.utf8)).pay)
        XCTAssertNil(try JSONDecoder().decode(BookStatus.self, from: Data(#"{"books":[],"pay":"gold"}"#.utf8)).pay)
    }

    func testTheLetterCarriesWhatHeSaw() throws {
        var ask = BookAsk(op: "pick", bid: "b", chapters: [1])
        ask.set(pay: BookPay(side: .crew, at: 7))
        let j = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ask)) as? [String: Any]
        XCTAssertEqual(j?["pay"] as? String, "crew")
        XCTAssertEqual(j?["pay_at"] as? Double, 7)
        ask.set(pay: nil)
        let k = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ask)) as? [String: Any]
        XCTAssertNil(k?["pay"])
    }
}
