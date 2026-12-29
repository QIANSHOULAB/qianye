import XCTest
@testable import YiyeKit

final class Gloss518Tests: XCTestCase {
    private let s = "Politics was now the main thing."

    func testKeysAndPrompt() {
        XCTAssertEqual(Gloss.keys("The main thing, the U.S. thing."), ["the", "main", "thing", "u.s"])
        XCTAssertTrue(Gloss.userPrompt(s).contains("词：politics | was | now | the | main | thing"))
    }

    func testParse() {
        let json = #"{"lines":[{"i":1,"zh":"现在政治才是最主要的东西。","w":{"Main":"主要的","politics":"政治"},"p":[["main thing","要紧事"],{"t":"was now","zh":"现在是"}]}]}"#
        let line = Gloss.parse(Data(json.utf8), sentence: s)
        XCTAssertEqual(line?.s, s)
        XCTAssertEqual(line?.zh, "现在政治才是最主要的东西。")
        XCTAssertEqual(line?.w["main"], "主要的")
        XCTAssertEqual(line?.p.map(\.t), ["main thing", "was now"])
        XCTAssertNil(Gloss.parse(Data(#"{"lines":[{"i":1,"zh":"","w":{"a":"b"}}]}"#.utf8), sentence: s))
        XCTAssertNil(Gloss.parse(Data(#"{"lines":[{"i":1,"zh":"中文","w":{}}]}"#.utf8), sentence: s))
        XCTAssertNil(Gloss.parse(Data("nope".utf8), sentence: s))
    }

    func testRefused() {
        XCTAssertTrue(Gloss.refused(ClaudeRelayError.quota))
        XCTAssertTrue(Gloss.refused(ClaudeRelayError.other("Claude 400 Your credit balance is too low")))
        XCTAssertFalse(Gloss.refused(ClaudeRelayError.other("Claude 529 overloaded")))
        XCTAssertFalse(Gloss.refused(ClaudeRelayError.offline))
        XCTAssertFalse(Gloss.refused(TransError.away))
    }

    func testButlerLineWins() {
        let mine = ListenTrans.Line(s: s, zh: "我问的", w: ["main": "主要的"])
        let t = Gloss.merged(mine, into: nil)
        XCTAssertEqual(t?.lines.count, 1)
        XCTAssertNil(Gloss.merged(.init(s: s, zh: "又问的"), into: t))
        XCTAssertEqual(Gloss.merged(.init(s: "Other.", zh: "别的"), into: t)?.lines.count, 2)
    }

    func testRequestAndReply() throws {
        let r = ButlerRequest.gloss(id: "X", sentence: s, at: "2026-12-29T13:00:00+08:00", app: "0.7.112")
        let j = try JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as? [String: Any]
        XCTAssertEqual(j?["ask"] as? String, "gloss")
        XCTAssertEqual(j?["text"] as? String, s)
        let reply = #"{"v":1,"id":"X","note":"","ok":true,"text":"","stage":"gloss","line":{"s":"Hello.","zh":"你好。","w":{"hello":"你好"},"p":[]}}"#
        let got = try JSONDecoder().decode(ButlerResult.self, from: Data(reply.utf8))
        XCTAssertEqual(got.line?.zh, "你好。")
        XCTAssertNil(try JSONDecoder().decode(ButlerResult.self, from: Data(#"{"v":1,"id":"Y","note":"","ok":true,"text":"hi"}"#.utf8)).line)
    }
}
