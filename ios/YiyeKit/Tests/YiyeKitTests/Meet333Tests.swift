import XCTest
@testable import YiyeKit

/// 333：群里开会。群里那句的 meet 读得出；名字后面挂什么；分工哪几句画；后来那封装好了进群
final class Meet333Tests: XCTestCase {
    private let sayJSON = """
    {"do":"say","id":"g1234abcd","seq":3,"done":false,"messages":[
     {"bot":"","text":"这次虚空一屁当队长","meet":{"id":"m1","role":"strip","icon":"chief"}},
     {"bot":"b1","text":"这么分","meet":{"id":"m1","role":"plan","chief":"b1",
      "parts":[{"who":"b2","name":"御用试毒员","what":"挑一款","state":"todo"},{"who":"shutong","name":"小书童","what":"装上","state":"todo"}]}},
     {"bot":"b2","text":"就它：Hades","meet":{"id":"m1","role":"report","chief":"b1","what":"挑一款","state":"done"}},
     {"bot":"b3","text":"随便聊"}]}
    """

    func testSayDecodes() throws {
        let g = try JSONDecoder().decode(GroupReply.self, from: Data(sayJSON.utf8))
        let ms = g.messages ?? []
        XCTAssertEqual(ms.count, 4)
        XCTAssertTrue(Meet333.isStrip(ms[0].meet))
        XCTAssertEqual(ms[0].meet?.icon, "chief")
        XCTAssertEqual(ms[1].meet?.parts?.map(\.who), ["b2", "shutong"])
        XCTAssertNil(ms[3].meet)
        let old = try JSONDecoder().decode(GroupSay.self, from: Data(#"{"bot":"b1","text":"嗯"}"#.utf8))
        XCTAssertNil(old.meet)
    }

    func testTags() throws {
        let ms = try JSONDecoder().decode(GroupReply.self, from: Data(sayJSON.utf8)).messages ?? []
        XCTAssertNil(Meet333.tag(ms[0].meet, who: ""))
        XCTAssertEqual(Meet333.tag(ms[1].meet, who: "b1"), .lead)
        XCTAssertEqual(Meet333.tag(ms[2].meet, who: "b2"), .part("挑一款"))
        XCTAssertNil(Meet333.tag(ms[3].meet, who: "b3"))
        XCTAssertNil(Meet333.tag(GroupMeet(id: "m", role: "view", chief: "b1"), who: "b2"))
        XCTAssertEqual(Meet333.tag(GroupMeet(id: "m", role: "view", chief: "b1"), who: "b1"), .lead)
        XCTAssertNil(Meet333.tag(GroupMeet(id: "m", role: "report", what: "  "), who: "b2"))
    }

    func testPartsOnlyUnderPlanAndSum() throws {
        let ms = try JSONDecoder().decode(GroupReply.self, from: Data(sayJSON.utf8)).messages ?? []
        XCTAssertEqual(Meet333.parts(ms[1].meet).count, 2)
        XCTAssertTrue(Meet333.parts(ms[2].meet).isEmpty)
        let sum = GroupMeet(id: "m", role: "sum", parts: [MeetPart(who: "b2", name: "试毒员", what: "挑", state: "done"),
                                                         MeetPart(who: "", name: "", what: "没人"), MeetPart(who: "b3", name: "x", what: " ")])
        XCTAssertEqual(Meet333.parts(sum).map(\.who), ["b2"])
        XCTAssertEqual(Meet333.stateSymbol("done"), "checkmark.circle.fill")
        XCTAssertEqual(Meet333.stateSymbol("going"), "clock")
        XCTAssertEqual(Meet333.stateSymbol("cant"), "xmark.circle")
        XCTAssertNil(Meet333.stateSymbol("todo"))
        XCTAssertNotEqual(Meet333.symbol("stop"), Meet333.symbol("chief"))
    }

    func testLineKeepsMeet() throws {
        let m = GroupMeet(id: "m1", role: "report", what: "挑一款")
        let line = BotLine(who: "b2", text: "Hades", meet: m)
        let back = try JSONDecoder().decode(BotLine.self, from: JSONEncoder().encode(line))
        XCTAssertEqual(back.meet, m)
        XCTAssertNotEqual(line, BotLine(id: line.id, who: "b2", text: "Hades", at: line.at))
    }

    func testLaterLetterGoesToTheGroup() throws {
        let j = """
        {"v":1,"id":"bm-1","kind":"bot","bot":"shutong","group":"g1234abcd","msg":"r1","text":"《Hades》装好了",
         "relay":{"by":"shutong","byName":"小书童","from":"g1234abcd","fromName":"开会群","state":"done"},"at":"2026-12-03T16:00:00+08:00"}
        """
        let d = try JSONDecoder().decode(ButlerDelivery.self, from: Data(j.utf8))
        let g = try XCTUnwrap(Meet333.groupLines(d))
        XCTAssertEqual(g.window, "g1234abcd")
        XCTAssertEqual(g.lines.map(\.who), ["", "shutong"])
        XCTAssertEqual(g.lines[0].relay, "done")
        XCTAssertEqual(g.lines[1].text, "《Hades》装好了")
        var plain = d
        plain.relay = nil
        XCTAssertEqual(Meet333.groupLines(plain)?.lines.map(\.who), ["shutong"])
        var noGroup = d
        noGroup.group = nil
        XCTAssertNil(Meet333.groupLines(noGroup))
        var notGroup = d
        notGroup.group = "b1234abcd"
        XCTAssertNil(Meet333.groupLines(notGroup))
    }
}
