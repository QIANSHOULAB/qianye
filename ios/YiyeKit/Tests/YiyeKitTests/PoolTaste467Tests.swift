import Foundation
import XCTest
@testable import YiyeKit

/// 467 认知化粪池：改类别 / 打星的信字段一个不差；done 带的类别读得懂；小字的问号跟档位走；改 → 顶 → 「你说得对」/「按我的」；
/// 星攒着补寄、回执了就停；老大管家不认就恢复原样；noted 光夸收尾、夸加问不收尾；站在一类时「问过的」只露这一类
final class PoolTaste467Tests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func iso(_ s: Double) -> String { ISOTime.string(now.addingTimeInterval(s)) }

    private func json(_ env: MailEnvelope) throws -> [String: Any] {
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: try env.encoded()) as? [String: Any])
        return try XCTUnwrap(all["data"] as? [String: Any])
    }

    private func letter(_ state: String, rid: String = "r1", _ f: (inout ButlerDelivery) -> Void = { _ in }) -> ButlerDelivery {
        var d = ButlerDelivery(id: UUID().uuidString, kind: Pool.ask, text: "", audio: nil, marks: nil)
        d.rid = rid
        d.thread = "t1"
        d.state = state
        d.at = iso(0)
        f(&d)
        return d
    }

    /// 一串一问，答完，大脑判 power、把握 60
    private func answered(sure: Int = 60) -> PoolLog {
        var log = PoolLog()
        log.ask(thread: nil, newThread: "t1", rid: "r1", text: "物业费", cat: nil, book: nil, at: iso(0))
        log.letter(letter("done") { $0.text = "保护费"; $0.cat = "power"; $0.sure = sure; $0.catwhy = "谁定规矩" })
        return log
    }

    func testRequestFields() throws {
        let r = try json(.pool(PoolAsk.recat(id: "i", rid: "r", thread: "t", cat: "motive", insist: false, agree: false, at: "x", app: "y")))
        XCTAssertEqual(r["ask"] as? String, "pool")
        XCTAssertEqual(r["do"] as? String, "recat")
        XCTAssertEqual(r["rid"] as? String, "r")
        XCTAssertEqual(r["thread"] as? String, "t")
        XCTAssertEqual(r["cat"] as? String, "motive")
        XCTAssertEqual(r["insist"] as? Bool, false)
        XCTAssertEqual(r["agree"] as? Bool, false)
        let s = try json(.pool(PoolAsk.rate(id: "i", rid: "r", thread: "t", stars: 9, at: "x", app: "y")))
        XCTAssertEqual(s["do"] as? String, "rate")
        XCTAssertEqual(s["stars"] as? Int, 5)
        XCTAssertNil(s["insist"])
        let q = try json(.pool(PoolAsk.question(id: "i", rid: "r", thread: "t", text: "x", cat: nil, book: nil, history: [], at: "x", app: "y")))
        XCTAssertNil(q["stars"], "老的请求不多带字段")
    }

    func testDoneCarriesClassAndGradeMakesQuestionMark() throws {
        let log = answered(sure: 60)
        let t = try XCTUnwrap(log.turn("r1"))
        XCTAssertEqual(t.catAI, "power")
        XCTAssertEqual(t.tag(grade: PoolGrade.mid.rawValue)?.unsure, true, "60 < 70：带问号")
        XCTAssertEqual(t.tag(grade: PoolGrade.loose.rawValue)?.unsure, false, "60 ≥ 50：不带")
        XCTAssertEqual(t.tag(grade: 70)?.why, "谁定规矩")
        var old = PoolLog()
        old.ask(thread: nil, newThread: "t1", rid: "r1", text: "x", cat: nil, book: nil, at: iso(0))
        old.letter(letter("done") { $0.text = "y" })
        XCTAssertNil(old.turn("r1")?.tag(grade: 70), "老大管家没带 cat：不出小字")
    }

    func testRecatPushThenAgree() throws {
        var log = answered()
        XCTAssertFalse(log.recat("r1", to: "power", req: "q0"), "挑的就是现在这类：不寄")
        XCTAssertTrue(log.recat("r1", to: "motive", req: "q1"))
        var tag = try XCTUnwrap(log.turn("r1")?.tag(grade: 70))
        XCTAssertEqual(tag.cat, "motive")
        XCTAssertTrue(tag.waiting)
        XCTAssertFalse(tag.unsure, "他碰过就不带问号")
        XCTAssertEqual(log.tasteDue(now: now, deskOn: true).map { $0.1 }, [.recat])
        log.tasteSent("r1", .recat, at: iso(0), deskOn: true)
        XCTAssertTrue(log.tasteDue(now: now.addingTimeInterval(30), deskOn: true).isEmpty)
        XCTAssertEqual(log.tasteDue(now: now.addingTimeInterval(130), deskOn: true).count, 1, "两分钟没回执：补寄")
        log.tasteAcked("r1", .recat)
        XCTAssertTrue(log.tasteDue(now: now.addingTimeInterval(500), deskOn: true).isEmpty, "回执到了：不补寄，等结论")
        log.letter(letter("recat") { $0.verdict = "push"; $0.cat = "power"; $0.note = "卡在谁定规矩" })
        tag = try XCTUnwrap(log.turn("r1")?.tag(grade: 70))
        XCTAssertEqual(tag.cat, "power")
        XCTAssertEqual(tag.push, "卡在谁定规矩")
        XCTAssertFalse(tag.waiting)
        XCTAssertTrue(log.settle("r1", insist: false, req: "q2"))
        let r = try XCTUnwrap(log.turn("r1")?.recat)
        XCTAssertEqual(r.cat, "power", "「你说得对」cat 写回原来那类")
        XCTAssertTrue(r.agree)
        XCTAssertNil(log.turn("r1")?.tag(grade: 70)?.push, "点过就不再露两个按钮")
        log.letter(letter("recat") { $0.verdict = "took"; $0.cat = "power"; $0.note = "好" })
        XCTAssertNil(log.turn("r1")?.recat)
        XCTAssertEqual(log.turn("r1")?.tag(grade: 70)?.cat, "power")
    }

    func testInsistShowsHisAtOnce() throws {
        var log = answered()
        log.recat("r1", to: "motive", req: "q1")
        log.letter(letter("recat") { $0.verdict = "push"; $0.cat = "power"; $0.note = "不服" })
        XCTAssertTrue(log.settle("r1", insist: true, req: "q2"))
        XCTAssertEqual(log.turn("r1")?.tag(grade: 70)?.cat, "motive", "按我的：马上照他的显示")
        XCTAssertEqual(log.turn("r1")?.recat?.insist, true)
    }

    func testStarsWaitAndOldButlerRestores() throws {
        var log = answered()
        log.rate("r1", stars: 4, req: "s1")
        XCTAssertEqual(log.turn("r1")?.starsShown, 4)
        XCTAssertEqual(log.tasteDue(now: now, deskOn: false).map { $0.1 }, [.rate], "头一回不管电脑在不在都寄")
        log.tasteSent("r1", .rate, at: iso(0), deskOn: false)
        XCTAssertTrue(log.tasteDue(now: now.addingTimeInterval(600), deskOn: false).isEmpty, "电脑不在：攒着")
        XCTAssertEqual(log.tasteDue(now: now.addingTimeInterval(600), deskOn: true).count, 1, "电脑在线：补寄")
        log.tasteAcked("r1", .rate)
        XCTAssertEqual(log.turn("r1")?.starsOK, 4)
        log.rate("r1", stars: 2, req: "s2")
        log.tasteOld("r1", .rate)
        XCTAssertEqual(log.turn("r1")?.starsShown, 4, "老大管家不认：恢复成上回送到的")
        XCTAssertEqual(log.turn("r1")?.tag(grade: 70)?.old, true)
        log.recat("r1", to: "risk", req: "q1")
        log.tasteOld("r1", .recat)
        XCTAssertEqual(log.turn("r1")?.tag(grade: 70)?.cat, "power", "小字恢复原样")
    }

    func testNotedClosesOnlyWhenLast() throws {
        var log = answered()
        log.ask(thread: "t1", newThread: "x", rid: "r2", text: "这个比喻绝了", cat: nil, book: nil, at: iso(10))
        XCTAssertFalse(log.letter(letter("noted", rid: "r2") { $0.note = "记下了：保护费"; $0.kind3 = "like"; $0.about = "r1"; $0.last = true }))
        let t2 = try XCTUnwrap(log.turn("r2"))
        XCTAssertEqual(t2.phase, .noted)
        XCTAssertFalse(t2.open)
        XCTAssertEqual(PoolLog.line(t2, paired: true, deskOn: true), .noted("记下了：保护费"))
        XCTAssertEqual(log.history(before: "r2").count, 1)

        log.ask(thread: "t1", newThread: "x", rid: "r3", text: "太绕了，那房东呢", cat: nil, book: nil, at: iso(20))
        log.letter(letter("noted", rid: "r3") { $0.note = "记下了，少绕"; $0.kind3 = "dislike"; $0.last = false })
        XCTAssertEqual(log.turn("r3")?.ack, "记下了，少绕")
        XCTAssertTrue(log.turn("r3")?.open ?? false, "还有问题：接着等回答")
        log.letter(letter("reading", rid: "r3") { $0.note = "在翻" })
        XCTAssertEqual(log.turn("r3")?.phase, .reading)
    }

    func testFilterByShownClass() {
        var log = answered()
        log.ask(thread: nil, newThread: "t2", rid: "r9", text: "骰子", cat: "risk", book: nil, at: iso(30))
        XCTAssertEqual(log.threads(in: "power").map(\.id), ["t1"])
        XCTAssertEqual(log.threads(in: "risk").map(\.id), ["t2"], "还没答完、站在这类问的也露")
        XCTAssertEqual(log.threads(in: nil).count, 2)
    }

    func testShelfStats() throws {
        let raw = #"{"do":"shelf","same":true,"rev":"a","stats":{"judged":32,"fixed":3,"pushed":2,"pushed_kept":1}}"#
        let p = try JSONDecoder().decode(PoolReply.self, from: Data(raw.utf8))
        XCTAssertEqual(p.stats, PoolStats(judged: 32, fixed: 3, pushed: 2, pushedKept: 1))
    }
}
