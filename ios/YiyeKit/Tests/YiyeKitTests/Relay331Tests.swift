import XCTest
@testable import YiyeKit

/// 331：合伙人之间传话。回信里的 relay 块读得出；原来那个窗接什么、接的那个窗留什么；后来那封办好了放哪儿
final class Relay331Tests: XCTestCase {
    private let botJSON = """
    {"do":"chat","id":"bf12466ce","say":"卸载归小书童管，我让它去。",
     "relay":{"to":"shutong","toName":"小书童","from":"bf12466ce","fromName":"御用试毒员","ask":"卸 LIMBO",
              "say":"好，交给掌机卸。","state":"going"}}
    """

    func testReplyDecodes() throws {
        let r = try JSONDecoder().decode(BotReply.self, from: Data(botJSON.utf8))
        XCTAssertEqual(r.relay?.to, "shutong")
        XCTAssertEqual(r.relay?.doer, "shutong")
        XCTAssertEqual(r.relay?.doerName, "小书童")
        XCTAssertEqual(r.relay?.state, "going")
        XCTAssertFalse(r.relay?.cant ?? true)
        let old = try JSONDecoder().decode(BotReply.self, from: Data(#"{"do":"chat","id":"b1","say":"嗯"}"#.utf8))
        XCTAssertNil(old.relay)
        let s = try JSONDecoder().decode(ShutongReply.self, from: Data(#"{"say":"这个归试毒员","acts":[],"need":[],"relay":{"to":"b1","toName":"御用试毒员","say":"推荐 LIMBO","state":"done"}}"#.utf8))
        XCTAssertEqual(s.relay?.toName, "御用试毒员")
    }

    func testOriginLines() throws {
        let r = try JSONDecoder().decode(BotReply.self, from: Data(botJSON.utf8))
        let lines = Relay331.origin(r.relay!, rid: "R1")
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].who, "")
        XCTAssertEqual(lines[0].relay, "to")
        XCTAssertEqual(lines[0].text, "小书童")
        XCTAssertEqual(lines[1].who, "shutong")
        XCTAssertEqual(lines[1].text, "好，交给掌机卸。")
        XCTAssertLessThan(lines[0].at, lines[1].at)
        let cant = Relay331.origin(BotRelay(to: "b2", toName: "虚空一屁", say: "", state: "cant"), rid: nil)
        XCTAssertEqual(cant.map(\.relay), ["to-cant"])
        XCTAssertTrue(Relay331.origin(BotRelay(to: "", say: "x"), rid: nil).isEmpty)
    }

    func testCopyForTheOneHandedTo() throws {
        let r = try JSONDecoder().decode(BotReply.self, from: Data(botJSON.utf8))
        let lines = Relay331.copy(r.relay!, his: "把 LIMBO 卸了", rid: "R1")
        XCTAssertEqual(lines.map(\.who), ["", "he", "shutong"])
        XCTAssertEqual(lines[0].relay, "from")
        XCTAssertEqual(lines[0].text, "御用试毒员")
        XCTAssertEqual(lines[1].text, "把 LIMBO 卸了")
        XCTAssertEqual(lines[1].state, "answered")
    }

    func testLaterLetter() throws {
        let j = #"{"v":1,"id":"bm-1","kind":"bot","bot":"bf12466ce","msg":"r1","text":"卸了《LIMBO》，腾出 0.1 GB","at":"2026-12-03T16:00:00+08:00","relay":{"by":"shutong","byName":"小书童","from":"bf12466ce","fromName":"御用试毒员","state":"done"}}"#
        let d = try JSONDecoder().decode(ButlerDelivery.self, from: Data(j.utf8))
        let lines = try XCTUnwrap(Relay331.later(d))
        XCTAssertEqual(lines.map(\.who), ["", "shutong"])
        XCTAssertEqual(lines[0].relay, "done")
        XCTAssertEqual(lines[0].text, "小书童")
        XCTAssertEqual(lines[1].msg, "r1")
        XCTAssertEqual(lines[1].text, "卸了《LIMBO》，腾出 0.1 GB")
        let copy = try XCTUnwrap(Relay331.laterCopy(d))
        XCTAssertEqual(copy[0].relay, "back")
        XCTAssertEqual(copy[0].text, "御用试毒员")
        XCTAssertNotEqual(copy[1].msg, "r1")
        let plain = try JSONDecoder().decode(ButlerDelivery.self, from: Data(#"{"v":1,"id":"bm-2","kind":"bot","bot":"b1","msg":"m2","text":"x"}"#.utf8))
        XCTAssertNil(Relay331.later(plain))
    }

    func testLineKeepsStripKind() throws {
        let l = BotLine(who: "", text: "小书童", relay: "to")
        let back = try JSONDecoder().decode(BotLine.self, from: try JSONEncoder().encode(l))
        XCTAssertEqual(back.relay, "to")
        XCTAssertEqual(RelayStrip(rawValue: "to-cant"), .toCant)
        XCTAssertEqual(RelayStrip.done.symbol, "checkmark.circle")
    }
}
