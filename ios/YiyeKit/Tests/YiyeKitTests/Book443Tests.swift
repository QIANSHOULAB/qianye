import XCTest
@testable import YiyeKit

/// 443 简写资料：去掉 Sonnet 和 Haiku、写稿和挑毛病各选一档（高 / 超高 / 最高）；信里带 effort / review_effort；
/// 一章的价、一段的价都跟着档位变；老大管家（没有档位）照旧
final class Book443Tests: XCTestCase {
    private func decode(_ s: String) throws -> ButlerResult {
        let withV = s.hasPrefix("{\"v\"") ? s : "{\"v\":1," + s.dropFirst()
        return try JSONDecoder().decode(ButlerResult.self, from: Data(withV.utf8))
    }

    private func body(_ ask: BookAsk) throws -> [String: Any] {
        let r = ButlerRequest.book(id: "r", ask: ask, at: "2026-12-17T10:00:00Z", app: "0.7.87")
        let d = try JSONEncoder().encode(r)
        let o = try XCTUnwrap(try JSONSerialization.jsonObject(with: d) as? [String: Any])
        return try XCTUnwrap(o["book"] as? [String: Any])
    }

    // ---------------------------------------------------------------- 信
    func testLetterCarriesBothEfforts() throws {
        for op in ["pick", "next", "redo"] {
            let b = try body(BookAsk(op: op, bid: "b1", chapters: [3], model: "opus", review: "fable", effort: "max", reviewEffort: "high"))
            XCTAssertEqual(b["effort"] as? String, "max", op)
            XCTAssertEqual(b["review_effort"] as? String, "high", op)
        }
    }

    func testOldLetterHasNoEffortKeys() throws {
        let b = try body(BookAsk(op: "next", bid: "b1", chapters: [3], model: "opus", review: "fable"))
        XCTAssertNil(b["effort"])
        XCTAssertNil(b["review_effort"])
    }

    // ---------------------------------------------------------------- 大管家说的
    private let statusJSON = """
    {"id":"r1","note":"","ok":true,"stage":"book","re":"r1","book":{"op":"status","status":{
      "models":[{"family":"opus","label":"Opus 5.5","in":4,"out":20},{"family":"fable","label":"Fable 5.2","in":8,"out":40}],
      "default_model":"opus","default_review":"fable",
      "efforts":[{"id":"high","label":"高"},{"id":"xhigh","label":"超高"},{"id":"max","label":"最高"}],
      "default_effort":"high","default_review_effort":"high",
      "books":[{"bid":"b1","title":"T","state":"idle","part_words":1700,
        "part_usd_by_effort":{"opus":{"high":0.25,"xhigh":0.45,"max":0.8},"fable":{"high":0.5,"xhigh":0.9,"max":1.6}},
        "part_review_usd_by_effort":{"opus":{"high":0.2,"xhigh":0.3,"max":0.5},"fable":{"high":0.35,"xhigh":0.6,"max":1.0}},
        "chapters":[{"n":1,"title":"I","words":1700,"parts":2,"picked":true,"state":"wait","effort":"max","review_effort":"high",
          "usd":2.0,"usd_by":{"opus":0.5,"fable":1.0},"review_usd_by":{"opus":0.3,"fable":0.7},
          "usd_by_effort":{"opus":{"high":0.5,"xhigh":0.9,"max":1.6}},
          "review_usd_by_effort":{"fable":{"high":0.7,"xhigh":1.2,"max":2.0}}}]}]}}}
    """

    func testStatusReadsEfforts() throws {
        let st = try XCTUnwrap(try decode(statusJSON).book?.status)
        XCTAssertEqual(st.efforts.map(\.id), ["high", "xhigh", "max"])
        XCTAssertEqual(st.efforts.map(\.label), ["高", "超高", "最高"])
        XCTAssertEqual(st.defaultEffort, "high")
        XCTAssertEqual(st.defaultReviewEffort, "high")
        let b = st.books[0]
        XCTAssertEqual(b.partWords, 1700)
        XCTAssertEqual(b.partUsdByEffort["opus"]?["max"], 0.8)
        XCTAssertEqual(b.chapters[0].effort, "max")
        XCTAssertEqual(b.chapters[0].reviewEffort, "high")
        XCTAssertEqual(b.chapters[0].usdByEffort["opus"]?["xhigh"], 0.9)
    }

    func testOldButlerHasNoEfforts() throws {
        let json = """
        {"id":"r1","note":"","ok":true,"stage":"book","re":"r1","book":{"op":"status","status":{"books":[
          {"bid":"b1","title":"T","state":"idle","chapters":[{"n":1,"title":"I","words":900,"parts":1,"picked":false,"state":"none","usd":0.07}]}]}}}
        """
        let st = try XCTUnwrap(try decode(json).book?.status)
        XCTAssertTrue(st.efforts.isEmpty)
        XCTAssertEqual(BookEffortChoice.options(st).map(\.id), ["high", "xhigh", "max"])    // 垫底三档
        XCTAssertEqual(st.books[0].chapters[0].effort, "")
        XCTAssertEqual(st.books[0].partWords, 0)
        XCTAssertEqual(BookModelChoice.options(st).map(\.family), ["opus"])                  // 垫底只剩 Opus
    }

    // ---------------------------------------------------------------- 选哪一档
    func testEffortChoiceKeepsWhatHePicked() throws {
        let st = try XCTUnwrap(try decode(statusJSON).book?.status)
        XCTAssertEqual(BookEffortChoice.resolve(saved: nil, status: st), "high")              // 没选过：高
        XCTAssertEqual(BookEffortChoice.resolve(saved: "max", status: st), "max")             // 选了就一直用
        XCTAssertEqual(BookEffortChoice.resolve(saved: "MAX", status: st), "max")
        XCTAssertEqual(BookEffortChoice.resolve(saved: "turbo", status: st), "high")          // 名单里没有的：回默认
        XCTAssertEqual(BookEffortChoice.resolveReview(saved: "xhigh", status: st), "xhigh")
        XCTAssertEqual(BookEffortChoice.resolveReview(saved: nil, status: st), "high")
    }

    func testEffortNamesAndEnglishSignature() throws {
        let st = try XCTUnwrap(try decode(statusJSON).book?.status)
        XCTAssertEqual(BookEffortChoice.zhName("xhigh", in: st), "超高")
        XCTAssertEqual(BookEffortChoice.zhName("ultra", in: st), "ultra")
        XCTAssertEqual(BookEffortChoice.localize("Opus 5.5（最高）", zh: true), "Opus 5.5（最高）")
        XCTAssertEqual(BookEffortChoice.localize("Opus 5.5（最高）", zh: false), "Opus 5.5 (Max)")
        XCTAssertEqual(BookEffortChoice.localize("Fable 5.2（超高）", zh: false), "Fable 5.2 (X-High)")
        XCTAssertEqual(BookEffortChoice.localize("Fable 5.2（高）", zh: false), "Fable 5.2 (High)")
        XCTAssertEqual(BookEffortChoice.localize("Fable 5.2", zh: false), "Fable 5.2")        // 老稿子没档位：原样
    }

    // ---------------------------------------------------------------- 价钱跟着档位变
    func testChapterCostFollowsTheEffort() throws {
        let st = try XCTUnwrap(try decode(statusJSON).book?.status)
        let ch = st.books[0].chapters[0]
        let hi = try XCTUnwrap(BookCost.usd(ch, model: "opus", effort: "high", review: "fable", reviewEffort: "high"))
        let mx = try XCTUnwrap(BookCost.usd(ch, model: "opus", effort: "max", review: "fable", reviewEffort: "max"))
        XCTAssertEqual(hi, 0.5 + 0.7, accuracy: 1e-9)
        XCTAssertEqual(mx, 1.6 + 2.0, accuracy: 1e-9)
        XCTAssertGreaterThan(mx, hi)
        // 这一档大管家没给价（只给了 opus 的写稿）：退回不分档的价，不是 nil
        XCTAssertEqual(try XCTUnwrap(BookCost.usd(ch, model: "fable", effort: "max", prices: [])), 1.0, accuracy: 1e-9)
    }

    func testSumUsesEfforts() throws {
        let st = try XCTUnwrap(try decode(statusJSON).book?.status)
        let ch = st.books[0].chapters[0]
        var one = ch
        one.sent = 0
        one.state = "none"
        let a = BookCost.sum([one], model: "opus", review: "fable", prices: [], effort: "high", reviewEffort: "high")
        let b = BookCost.sum([one], model: "opus", review: "fable", prices: [], effort: "max", reviewEffort: "max")
        XCTAssertTrue(a.priced && b.priced)
        XCTAssertGreaterThan(b.usd, a.usd)
        // 档位没传（老调用）= 原来的价
        let old = BookCost.sum([one], model: "opus", review: "fable", prices: [])
        XCTAssertEqual(old.usd, 0.5 + 0.7, accuracy: 1e-9)
    }

    func testPartCostWhenNothingIsTicked() throws {
        let st = try XCTUnwrap(try decode(statusJSON).book?.status)
        let b = st.books[0]
        XCTAssertEqual(try XCTUnwrap(BookCost.partUSD(b, model: "opus", effort: "high", review: "fable", reviewEffort: "high")), 0.25 + 0.35, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(BookCost.partUSD(b, model: "opus", effort: "max", review: "fable", reviewEffort: "xhigh")), 0.8 + 0.6, accuracy: 1e-9)
        XCTAssertNil(BookCost.partUSD(b, model: "zeta", effort: "high", review: "fable", reviewEffort: "high"))     // 没价的家族：不写数
        XCTAssertNil(BookCost.partUSD(BookInfo(bid: "x", title: "x"), model: "opus", effort: "high", review: "fable", reviewEffort: "high"))  // 老大管家：不写数
    }

    // ---------------------------------------------------------------- 手机存下来的状态读得回来
    func testStatusSurvivesEncodeDecode() throws {
        let st = try XCTUnwrap(try decode(statusJSON).book?.status)
        let d = try JSONEncoder().encode(st)
        let back = try JSONDecoder().decode(BookStatus.self, from: d)
        XCTAssertEqual(back, st)
    }
}
