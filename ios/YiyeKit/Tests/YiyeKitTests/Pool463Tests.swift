import Foundation
import XCTest
@testable import YiyeKit

/// 463 认知化粪池：信的字段名一个不差；书架读得懂（id 写成数也认，坏一本不作废整类）；回执、进展、回答、desk-only、老大管家认得出；
/// 一问从寄出到答完怎么走、什么时候补寄、底下那行小字；history 最多 6 轮；删一串要撤回哪些；存成便签的样子
final class Pool463Tests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func iso(_ s: Double) -> String { ISOTime.string(now.addingTimeInterval(s)) }

    private func json(_ env: MailEnvelope) throws -> [String: Any] {
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: try env.encoded()) as? [String: Any])
        return try XCTUnwrap(all["data"] as? [String: Any])
    }

    func testRequestFieldsAreExact() throws {
        let a = PoolAsk.question(id: "i", rid: "r", thread: "t", text: "老板图什么", cat: "power", book: "", history: [PoolQA(q: "q1", a: "a1")],
                                 at: "2026-12-18T15:00:00+08:00", app: "0.7.94")
        let j = try json(.pool(a))
        XCTAssertEqual(j["ask"] as? String, "pool")
        XCTAssertEqual(j["do"] as? String, "ask")
        XCTAssertEqual(j["rid"] as? String, "r")
        XCTAssertEqual(j["thread"] as? String, "t")
        XCTAssertEqual(j["text"] as? String, "老板图什么")
        XCTAssertEqual(j["cat"] as? String, "power")
        XCTAssertNil(j["book"], "空的 book 不寄")
        XCTAssertNil(j["op"])
        let h = try XCTUnwrap(j["history"] as? [[String: String]])
        XCTAssertEqual(h, [["q": "q1", "a": "a1"]])
        XCTAssertEqual(j["v"] as? Int, 1)

        let s = try json(.pool(PoolAsk.shelf(id: "s", rev: "", at: "x", app: "y")))
        XCTAssertEqual(s["do"] as? String, "shelf")
        XCTAssertEqual(s["rev"] as? String, "", "没有存着的书架：rev 寄空串")
        let d = try json(.pool(PoolAsk.drop(id: "d", rid: "r", at: "x", app: "y")))
        XCTAssertEqual(d["do"] as? String, "drop")
        XCTAssertEqual(d["rid"] as? String, "r")
        let ok = try json(.request(ButlerRequest.poolOK(id: "o", of: "letter1", at: "x", app: "y")))
        XCTAssertEqual(ok["ask"] as? String, "pool-ok")
        XCTAssertEqual(ok["note"] as? String, "letter1")

        // 假大管家拆得开（同名的 book 不跟简写资料那块打架）
        let back = try MailEnvelope.decode(try MailEnvelope.pool(a).encoded())
        XCTAssertEqual(back.pool, a)
        XCTAssertNil(back.request)
    }

    let shelfLetter = #"""
    {"v":2,"kind":"result","id":"i","data":{"v":1,"id":"i","re":"i","ok":true,"host":"desk","stage":"pool","note":"",
     "pool":{"do":"shelf","rev":"r9","same":false,"folder":"F:\\songchengmin\\认知化粪池\\书",
      "cats":[{"id":"power","name":"国家与权力","line":"谁在收钱",
               "books":[{"id":"seeing","title":"国家的视角","state":"ok","why":"","map":"done","chapters":10},
                        {"id":"ethics","title":"自由的伦理","state":"bad","why":"读不了 PDF","map":"no","chapters":0},
                        "坏的一本",
                        {"id":"x","title":"怪状态","state":"???","map":"weird"}],
               "tools":[{"id":1,"name":"看得清税","from":["seeing"],"watch":"盯","walk":"走","when":"掏","demo":"示范","checked":false},
                        {"id":"4","name":"人多的一方为什么输","from":["collective"],"watch":"w","walk":"","when":"","demo":"","note":"打折"}]},
              {"id":"loose","name":"还没归类","line":"","books":[{"id":"b","title":"黑天鹅","state":"ok","map":"no","chapters":0}],"tools":[]}],
      "fights":[{"a":4,"b":"1","text":"打起来"}]}}}
    """#

    func testShelfReply() throws {
        guard case .poolReply(let r) = MailAction.decide(try MailEnvelope.decode(Data(shelfLetter.utf8)), waiting: [:], dubbing: [:]) else {
            return XCTFail("书架那封没认出来")
        }
        let s = try XCTUnwrap(r.pool?.shelf)
        XCTAssertEqual(s.rev, "r9")
        XCTAssertEqual(s.folder, #"F:\songchengmin\认知化粪池\书"#)
        XCTAssertEqual(s.cats.count, 2)
        XCTAssertEqual(s.cats[0].books.map(\.id), ["seeing", "ethics", "x"], "读不懂的一本跳过，整类不作废")
        XCTAssertEqual(s.cats[0].books[2].state, "none")
        XCTAssertEqual(s.cats[0].books[2].map, "no")
        XCTAssertEqual(s.cats[0].books[1].shelf, .bad)
        XCTAssertEqual(s.cats[0].tools.map(\.id), ["1", "4"], "id 写成数也认")
        XCTAssertEqual(s.tool("4")?.note, "打折")
        XCTAssertEqual(s.number(of: "4"), 2)
        XCTAssertEqual(s.fights.first?.a, "4")
        XCTAssertEqual(s.fights(of: "1").count, 1)
        XCTAssertTrue(s.cats[1].isLoose)
        XCTAssertEqual(s.catOf(book: "seeing")?.id, "power")
        XCTAssertEqual(s.counts.books, 4)
        XCTAssertEqual(s.counts.ok, 2)
        XCTAssertEqual(s.counts.tools, 2)

        let same = #"{"v":2,"kind":"result","id":"j","data":{"v":1,"id":"j","ok":true,"stage":"pool","pool":{"do":"shelf","rev":"r9","same":true}}}"#
        guard case .poolReply(let r2) = MailAction.decide(try MailEnvelope.decode(Data(same.utf8)), waiting: [:], dubbing: [:]) else {
            return XCTFail()
        }
        XCTAssertNil(r2.pool?.shelf, "没变：手机接着用存着的")
    }

    func testOldButlerAndDeskOnlyAreRecognized() throws {
        // 老大管家不认识 ask=pool：回的信没有 stage，按在等的请求 id 认
        let old = #"{"v":2,"kind":"result","id":"q1","data":{"v":1,"id":"q1","ok":false,"error":"大管家不认识这个 ask：pool"}}"#
        let e = try MailEnvelope.decode(Data(old.utf8))
        guard case .drop = MailAction.decide(e, waiting: [:], dubbing: [:]) else { return XCTFail("没人等就丢") }
        guard case .poolReply = MailAction.decide(e, waiting: [:], dubbing: [:], pools: ["q1"]) else { return XCTFail("在等的请求要认出来") }
    }

    func testTurnLifecycle() {
        var l = PoolLog()
        let tid = l.ask(thread: nil, newThread: "t", rid: "r1", text: "  房东涨租  ", cat: nil, book: nil, at: iso(0))
        XCTAssertEqual(tid, "t")
        XCTAssertEqual(l.thread("t")?.turns.first?.q, "房东涨租")
        // 头一回不管电脑在不在都寄（信箱会转给掌机）
        XCTAssertEqual(l.due(now: now, deskOn: false).map(\.rid), ["r1"])
        XCTAssertEqual(PoolLog.line(l.turn("r1")!, paired: true, deskOn: false), .deskOff)
        XCTAssertEqual(PoolLog.line(l.turn("r1")!, paired: false, deskOn: false), .noPair)
        l.sent("r1", at: iso(0), deskOn: true)
        XCTAssertEqual(PoolLog.line(l.turn("r1")!, paired: true, deskOn: true), .unsent)
        // 2 分钟内不补寄；过了 2 分钟、电脑在线才补寄；电脑不在不补寄
        XCTAssertTrue(l.due(now: now.addingTimeInterval(60), deskOn: true).isEmpty)
        XCTAssertTrue(l.due(now: now.addingTimeInterval(130), deskOn: false).isEmpty)
        XCTAssertEqual(l.due(now: now.addingTimeInterval(130), deskOn: true).map(\.rid), ["r1"])
        l.sent("r1", at: iso(130), deskOn: true)
        XCTAssertEqual(PoolLog.line(l.turn("r1")!, paired: true, deskOn: true), .unsupported, "电脑在线寄了两回都没回执：那头还没装好")
        // 回执来了
        XCTAssertTrue(l.receipt(PoolReply(op: "ask", rid: "r1", thread: "t", state: "queued", ahead: 2)))
        XCTAssertEqual(PoolLog.line(l.turn("r1")!, paired: true, deskOn: true), .queued(2))
        XCTAssertTrue(l.due(now: now.addingTimeInterval(9999), deskOn: true).isEmpty, "收到回执不再补寄")
        // 在翻
        XCTAssertFalse(l.letter(letter("reading", note: "在翻《国家的视角》第三章")))
        XCTAssertEqual(PoolLog.line(l.turn("r1")!, paired: true, deskOn: true), .reading("在翻《国家的视角》第三章"))
        // 回执晚到：不往回改
        XCTAssertFalse(l.receipt(PoolReply(op: "ask", rid: "r1", state: "queued", ahead: 0)))
        // 答完
        var d = letter("done")
        d.text = "第一段\n\n第二段"
        d.title = "涨租这件事"
        d.trail = [PoolTrail(book: "国家的视角", chapter: "一")]
        d.miss = ["主权个人", ""]
        d.at = iso(900)
        XCTAssertTrue(l.letter(d))
        let t = l.turn("r1")!
        XCTAssertEqual(t.phase, .done)
        XCTAssertEqual(t.miss, ["主权个人"])
        XCTAssertEqual(PoolLog.line(t, paired: true, deskOn: true), .done(iso(900)))
        XCTAssertTrue(l.thread("t")!.unread)
        XCTAssertEqual(l.thread("t")?.name, "涨租这件事")
        // 答完以后再来 reading、failed 都不理
        XCTAssertFalse(l.letter(letter("reading", note: "x")))
        XCTAssertFalse(l.letter(letter("failed", note: "x")))
        XCTAssertEqual(l.turn("r1")?.phase, .done)
        l.read("t")
        XCTAssertFalse(l.thread("t")!.unread)
    }

    func testViewingThreadGetsNoDot() {
        var l = PoolLog()
        l.ask(thread: nil, newThread: "t", rid: "r1", text: "q", cat: nil, book: nil, at: iso(0))
        var d = letter("done")
        d.text = "a"
        l.letter(d, viewing: "t")
        XCTAssertFalse(l.thread("t")!.unread)
    }

    func testDeskOnlyWaitsForDesk() {
        var l = PoolLog()
        l.ask(thread: nil, newThread: "t", rid: "r1", text: "q", cat: nil, book: nil, at: iso(0))
        l.sent("r1", at: iso(0), deskOn: false)
        l.deskOnly("r1")
        XCTAssertTrue(l.due(now: now.addingTimeInterval(9999), deskOn: false).isEmpty)
        XCTAssertEqual(l.due(now: now.addingTimeInterval(130), deskOn: true).map(\.rid), ["r1"])
        // 掌机替电脑收着：不再补寄
        l.receipt(PoolReply(op: "ask", rid: "r1", thread: "t", state: "held"))
        XCTAssertEqual(PoolLog.line(l.turn("r1")!, paired: true, deskOn: false), .held)
        XCTAssertTrue(l.due(now: now.addingTimeInterval(9999), deskOn: true).isEmpty)
    }

    func testUnsupportedKeepsQuestion() {
        var l = PoolLog()
        l.ask(thread: nil, newThread: "t", rid: "r1", text: "q", cat: nil, book: nil, at: iso(0))
        l.sent("r1", at: iso(0), deskOn: true)
        l.unsupported("r1")
        XCTAssertEqual(PoolLog.line(l.turn("r1")!, paired: true, deskOn: true), .unsupported)
        XCTAssertEqual(l.due(now: now.addingTimeInterval(130), deskOn: true).map(\.rid), ["r1"], "问题攒着，过一阵照样寄（装好了就收）")
    }

    func testFailedAndRetry() {
        var l = PoolLog()
        l.ask(thread: nil, newThread: "t", rid: "r1", text: "q", cat: "c", book: "b", at: iso(0))
        XCTAssertTrue(l.letter(letter("failed", note: "大脑叫不醒")))
        XCTAssertEqual(PoolLog.line(l.turn("r1")!, paired: true, deskOn: true), .failed("大脑叫不醒"))
        l.retry("r1", newRid: "r2", at: iso(60))
        XCTAssertNil(l.turn("r1"))
        let t = l.turn("r2")!
        XCTAssertEqual(t.phase, .sending)
        XCTAssertEqual(t.q, "q")
        XCTAssertEqual(t.cat, "c")
        XCTAssertEqual(t.book, "b")
        XCTAssertEqual(l.due(now: now, deskOn: true).map(\.rid), ["r2"])
    }

    func testHistoryIsLastSixDoneTurnsOldFirst() {
        var l = PoolLog()
        l.ask(thread: nil, newThread: "t", rid: "r0", text: "q0", cat: nil, book: nil, at: iso(0))
        for k in 0..<8 {
            if k > 0 { l.ask(thread: "t", newThread: "x", rid: "r\(k)", text: "q\(k)", cat: nil, book: nil, at: iso(Double(k))) }
            var d = letter("done", rid: "r\(k)")
            d.text = "a\(k)"
            l.letter(d)
        }
        l.ask(thread: "t", newThread: "x", rid: "r8", text: "q8", cat: nil, book: nil, at: iso(9))
        XCTAssertEqual(l.threads.count, 1, "接着问是同一串")
        let h = l.history(before: "r8")
        XCTAssertEqual(h.map(\.q), ["q2", "q3", "q4", "q5", "q6", "q7"])
        XCTAssertEqual(h.last?.a, "a7")
        XCTAssertTrue(l.history(before: "r0").isEmpty)
    }

    func testNewThreadGoesOnTopAndFollowUpMovesUp() {
        var l = PoolLog()
        l.ask(thread: nil, newThread: "a", rid: "1", text: "q", cat: nil, book: nil, at: iso(0))
        l.ask(thread: nil, newThread: "b", rid: "2", text: "q", cat: nil, book: nil, at: iso(1))
        XCTAssertEqual(l.threads.map(\.id), ["b", "a"])
        l.ask(thread: "a", newThread: "x", rid: "3", text: "q", cat: nil, book: nil, at: iso(2))
        XCTAssertEqual(l.threads.map(\.id), ["a", "b"])
    }

    func testRemoveReturnsOpenTurns() {
        var l = PoolLog()
        l.ask(thread: nil, newThread: "t", rid: "r1", text: "q", cat: nil, book: nil, at: iso(0))
        var d = letter("done")
        d.text = "a"
        l.letter(d)
        l.ask(thread: "t", newThread: "x", rid: "r2", text: "q2", cat: nil, book: nil, at: iso(1))
        XCTAssertEqual(l.remove("t"), ["r2"], "答完的不撤，没答完的寄 drop")
        XCTAssertTrue(l.threads.isEmpty)
        XCTAssertEqual(l.remove("t"), [])
    }

    func testLettersAreRecognizedAndSaved() throws {
        let raw = #"{"v":2,"kind":"delivery","kind2":"pool","id":"L1","data":{"v":1,"id":"L1","kind":"pool","kind2":"pool","rid":"r1","thread":"t","state":"done","note":"","text":"一段\n\n两段","title":"标题","trail":[{"book":"国家的视角","chapter":"第三章"},{"book":"坏"}],"miss":["主权个人"],"bark":true,"at":"2026-12-18T15:40:00+08:00"}}"#
        guard case .poolLetter(let d) = MailAction.decide(try MailEnvelope.decode(Data(raw.utf8)), waiting: [:], dubbing: [:]) else {
            return XCTFail("回答那封没认出来")
        }
        XCTAssertEqual(d.trail?.count, 2)
        XCTAssertEqual(d.trail?.last?.chapter, "")
        XCTAssertEqual(d.bark, true)
        var l = PoolLog()
        l.ask(thread: nil, newThread: "t", rid: "r1", text: "q", cat: nil, book: nil, at: iso(0))
        XCTAssertTrue(l.letter(d))
        l.saved("r1", note: "N")
        let back = PoolLog.load(l.data())
        XCTAssertEqual(back, l, "存手机上再读回来一样")
        XCTAssertEqual(back.turn("r1")?.saved, "N")
    }

    func testNoteMarkdownAndParagraphs() {
        XCTAssertEqual(PoolNote.markdown(title: "涨租", question: " 房东涨三成 ", answer: "一段\n\n两段\n"),
                       "# 涨租\n\n房东涨三成\n\n一段\n\n两段")
        XCTAssertEqual(PoolNote.markdown(title: nil, question: "问", answer: "答"), "# 问\n\n问\n\n答")
        XCTAssertEqual(PoolNote.paragraphs("a\r\nb\n\n\n  \nc\n"), ["a\nb", "c"])
    }

    func testPoolLink() throws {
        XCTAssertEqual(YiyeLink.parse(try XCTUnwrap(URL(string: "yiye://pool?thread=abc"))), .pool(thread: "abc"))
        XCTAssertEqual(YiyeLink.parse(try XCTUnwrap(URL(string: "yiye://pool"))), .pool(thread: nil))
    }

    private func letter(_ state: String, note: String? = nil, rid: String = "r1") -> ButlerDelivery {
        var d = ButlerDelivery(id: UUID().uuidString, kind: Pool.ask, text: "", audio: nil, marks: nil, note: note)
        d.rid = rid
        d.thread = "t"
        d.state = state
        return d
    }
}
