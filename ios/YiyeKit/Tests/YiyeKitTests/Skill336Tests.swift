import XCTest
@testable import YiyeKit

/// 336：本事本。回信里的 skills 读得出、按类排；后来那封 strip=skill 进它的窗或群，画成小条；老回信不带也不坏
final class Skill336Tests: XCTestCase {
    private let replyJSON = """
    {"do":"memory","id":"b1","bot":{"id":"b1","name":"文案审核","desc":"审文案","gear":"Opus 高","builtin":false},"memory":[],
     "skills":{"line":"这行活：审文案","source":"","tidied":"2026-12-03 合并了 4 条","items":[
      {"kind":"经验","date":"2026-12-03","text":"他嫌「您」太客气","struck":true},
      {"kind":"做法","date":"2026-12-03","text":"逐句删字","struck":false},
      {"kind":"自查","date":"","text":"每句都能删一个字吗？","struck":false},
      {"kind":"标准","date":"2026-12-03","text":"按钮照直写","struck":false}]}}
    """

    func testReplyDecodesAndSorts() throws {
        let r = try JSONDecoder().decode(BotReply.self, from: Data(replyJSON.utf8))
        XCTAssertEqual(r.skills?.line, "这行活：审文案")
        XCTAssertEqual(r.skills?.items.count, 4)
        XCTAssertEqual(Skill336.sorted(r.skills).map(\.kind), ["做法", "标准", "自查", "经验"])
        XCTAssertEqual(r.skills?.items.first?.struck, true)
        let old = try JSONDecoder().decode(BotReply.self, from: Data(#"{"do":"memory","id":"b1","memory":[]}"#.utf8))
        XCTAssertNil(old.skills)
        XCTAssertEqual(Skill336.sorted(nil), [])
    }

    func testKindsAndDates() {
        XCTAssertEqual(Skill336.kindKey("做法"), "skill.how")
        XCTAssertEqual(Skill336.kindKey("标准"), "skill.bar")
        XCTAssertEqual(Skill336.kindKey("自查"), "skill.check")
        XCTAssertEqual(Skill336.kindKey("经验"), "skill.lesson")
        XCTAssertEqual(Skill336.shortDate("2026-12-03"), "12-03")
        XCTAssertEqual(Skill336.shortDate(""), "")
    }

    func testAskCarriesTheNewText() throws {
        let a = BotAsk("skill-edit", id: "b1", text: "逐句删字", skill: "逐句删字，形容词先砍")
        let o = try JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as? [String: Any]
        XCTAssertEqual(o?["do"] as? String, "skill-edit")
        XCTAssertEqual(o?["text"] as? String, "逐句删字")
        XCTAssertEqual(o?["skill"] as? String, "逐句删字，形容词先砍")
    }

    private func delivery(_ extra: String) throws -> ButlerDelivery {
        let json = #"{"v":1,"id":"bm-1","kind":"bot","kind2":"bot","bot":"b1","msg":"k1","text":"记下了：他嫌太长","at":"2026-12-03T17:00:00+08:00""# + extra + "}"
        return try JSONDecoder().decode(ButlerDelivery.self, from: Data(json.utf8))
    }

    func testStripGoesToItsWindow() throws {
        let s = try XCTUnwrap(Skill336.stripLine(try delivery(#","strip":"skill""#)))
        XCTAssertEqual(s.window, "b1")
        XCTAssertEqual(s.line.who, "")
        XCTAssertTrue(Meet333.isStrip(s.line.meet))
        XCTAssertEqual(s.line.meet?.icon, "skill")
        XCTAssertEqual(Meet333.symbol("skill"), "book.closed")
        XCTAssertEqual(s.line.msg, "k1")
    }

    func testStripInAGroup() throws {
        let s = try XCTUnwrap(Skill336.stripLine(try delivery(#","strip":"skill","group":"g1234abcd""#)))
        XCTAssertEqual(s.window, "g1234abcd")
    }

    func testOtherLettersAreNotStrips() throws {
        XCTAssertNil(Skill336.stripLine(try delivery("")))
    }
}
