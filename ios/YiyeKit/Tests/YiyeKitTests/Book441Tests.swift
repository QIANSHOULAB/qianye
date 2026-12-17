import XCTest
@testable import YiyeKit

/// 441 简写资料一段一段做：接着来 / 剩下的都做 / 重写这一段的信；写稿的、挑毛病的模型各选各的（Fable 5.2 调不通就灰着）；
/// 估价两头加起来；一章走到「等他点接着来」；稿子上写「X 写 · Y 查」
final class Book441Tests: XCTestCase {
    private func decode(_ s: String) throws -> ButlerResult {
        let withV = s.hasPrefix("{\"v\"") ? s : "{\"v\":1," + s.dropFirst()
        return try JSONDecoder().decode(ButlerResult.self, from: Data(withV.utf8))
    }

    private func body(_ ask: BookAsk) throws -> [String: Any] {
        let r = ButlerRequest.book(id: "r", ask: ask, at: "2026-12-17T10:00:00Z", app: "0.7.85")
        let d = try JSONEncoder().encode(r)
        let o = try XCTUnwrap(try JSONSerialization.jsonObject(with: d) as? [String: Any])
        return try XCTUnwrap(o["book"] as? [String: Any])
    }

    // ---------------------------------------------------------------- 信
    func testNextCarriesBothModelsAndRest() throws {
        let b = try body(BookAsk(op: "next", bid: "b1", chapters: [3], model: "sonnet", review: "fable", rest: true))
        XCTAssertEqual(b["op"] as? String, "next")
        XCTAssertEqual(b["chapters"] as? [Int], [3])
        XCTAssertEqual(b["model"] as? String, "sonnet")
        XCTAssertEqual(b["review"] as? String, "fable")
        XCTAssertEqual(b["rest"] as? Bool, true)
    }

    func testRedoNamesTheChapterAndThePart() throws {
        let b = try body(BookAsk(op: "redo", bid: "b1", model: "opus", review: "haiku", chapter: 8, part: 2))
        XCTAssertEqual(b["chapter"] as? Int, 8)
        XCTAssertEqual(b["part"] as? Int, 2)
        XCTAssertEqual(b["review"] as? String, "haiku")
    }

    func testPickWithoutReviewSaysNothingAboutIt() throws {
        let b = try body(BookAsk(op: "pick", bid: "b1", chapters: [1], models: ["1": "opus"]))
        XCTAssertNil(b["review"])
        XCTAssertNil(b["rest"])
    }

    // ---------------------------------------------------------------- 回信
    func testWaitingChapterAndSpent() throws {
        let json = """
        {"id":"r1","note":"","ok":true,"stage":"book","re":"r1","book":{"op":"next","bid":"b1","moved":[1],"status":{"default_review":"fable",
         "models":[{"family":"opus","label":"Opus 5.5","in":4.0,"out":20.0,"ok":true},
                   {"family":"fable","label":"Fable 5.2","in":8.0,"out":40.0,"ok":false,"why":"钥匙用不了"}],
         "books":[{"bid":"b1","title":"T","state":"wait","note":"这段好了，听完点「接着来」做下一段","spent":0.42,"chapters":[
           {"n":1,"title":"I","words":4200,"parts":3,"picked":true,"written":1,"voiced":1,"sent":1,"state":"wait","usd":0.9,"model":"opus","review":"fable",
            "usd_by":{"opus":0.5},"review_usd_by":{"opus":0.4,"fable":0.8},"spent":0.42}]}]}}}
        """
        let r = try decode(json)
        XCTAssertEqual(r.book?.moved, [1])
        let st = try XCTUnwrap(r.book?.status)
        XCTAssertEqual(st.defaultReview, "fable")
        XCTAssertFalse(st.models[1].ok)
        XCTAssertEqual(st.models[1].why, "钥匙用不了")
        XCTAssertTrue(st.models[0].ok)
        let book = st.books[0]
        XCTAssertEqual(book.spent, 0.42, accuracy: 0.0001)
        XCTAssertEqual(book.waiting.map(\.n), [1])
        let ch = book.chapters[0]
        XCTAssertEqual(ch.line, .wait(sent: 1, parts: 3))
        XCTAssertEqual(ch.review, "fable")
        XCTAssertEqual(ch.reviewUsdBy["fable"], 0.8)
        XCTAssertEqual(ch.lastPart, 1)
        XCTAssertTrue(ch.waits)
        XCTAssertTrue(ch.pickable)                      // 等着的章还没写完：能再挑
    }

    func testOldButlerHasNoReviewAndNoWait() throws {
        let json = """
        {"id":"r1","note":"","ok":true,"stage":"book","re":"r1","book":{"op":"status","status":{"books":[
          {"bid":"b1","title":"T","state":"idle","chapters":[{"n":1,"title":"I","words":900,"parts":1,"picked":false,"state":"none","usd":0.07}]}]}}}
        """
        let st = try XCTUnwrap(try decode(json).book?.status)
        XCTAssertEqual(st.defaultReview, "opus")
        XCTAssertEqual(st.books[0].spent, 0)
        XCTAssertEqual(st.books[0].chapters[0].review, "")
        XCTAssertTrue(st.books[0].chapters[0].reviewUsdBy.isEmpty)
        XCTAssertNil(st.books[0].chapters[0].lastPart)
    }

    // ---------------------------------------------------------------- 挑毛病的选哪个
    func testReviewDefaultsToFableWhenItWorks() {
        let st = BookStatus(models: [BookModel(family: "opus", label: "Opus 5.5"), BookModel(family: "fable", label: "Fable 5.2")], defaultModel: "opus", defaultReview: "fable")
        XCTAssertEqual(BookModelChoice.resolveReview(saved: nil, status: st), "fable")
        XCTAssertEqual(BookModelChoice.resolveReview(saved: "opus", status: st), "opus")        // 选了就一直用
    }

    func testReviewFallsBackToOpusWhenFableCannotRun() {
        let st = BookStatus(models: [BookModel(family: "opus", label: "Opus 5.5"),
                                     BookModel(family: "fable", label: "Fable 5.2", ok: false, why: "钥匙用不了")], defaultModel: "opus", defaultReview: "fable")
        XCTAssertEqual(BookModelChoice.resolveReview(saved: nil, status: st), "opus")
        XCTAssertEqual(BookModelChoice.resolveReview(saved: "fable", status: st), "opus")       // 存的那个现在调不通：退回 Opus
    }

    func testOldButlerReviewIsOpusNotFable() {
        let st = BookStatus(models: [], defaultModel: "opus")          // 老大管家：不说名单也不说挑毛病的默认
        XCTAssertEqual(BookModelChoice.resolveReview(saved: nil, status: st), "opus")
    }

    // ---------------------------------------------------------------- 估价两头加
    func testCostAddsWriterAndReviewer() {
        let ch = BookChapter(n: 1, title: "a", words: 4200, parts: 3, state: "none", usd: 0, usdBy: ["opus": 0.5, "sonnet": 0.25],
                             review: "", reviewUsdBy: ["opus": 0.4, "fable": 0.8])
        XCTAssertEqual(BookCost.usd(ch, model: "opus", review: "fable") ?? 0, 1.3, accuracy: 0.0001)
        XCTAssertEqual(BookCost.usd(ch, model: "sonnet", review: "opus") ?? 0, 0.65, accuracy: 0.0001)
        XCTAssertNil(BookCost.usd(ch, model: "opus", review: "zeta"))                    // 挑毛病的没价：不编数
        let s = BookCost.sum([ch], model: "opus", review: "fable")
        XCTAssertEqual(s.usd, 1.3, accuracy: 0.0001)
        XCTAssertTrue(s.priced)
        XCTAssertFalse(BookCost.sum([ch], model: "opus", review: "zeta").priced)
        XCTAssertEqual(BookCost.sum([ch], model: "opus").usd, 0.5, accuracy: 0.0001)      // 不说挑毛病的：只算写稿那头（老行为）
        XCTAssertEqual(BookCost.perPart(ch, model: "opus", review: "fable") ?? 0, 1.3 / 3, accuracy: 0.0001)
    }

    func testCostOfOldButlerHasNoReviewerSide() {
        let old = BookChapter(n: 1, title: "a", words: 900, parts: 1, state: "none", usd: 0.1, usdBy: ["opus": 0.1])
        XCTAssertEqual(BookCost.usd(old, model: "opus", review: "fable") ?? 0, 0.1, accuracy: 0.0001)
    }

    // ---------------------------------------------------------------- 稿子上
    func testDeliveryTellsWhoWroteAndWhoChecked() throws {
        let json = ##"{"v":1,"id":"d1","kind":"listen","text":"# T\nHello.","folder":"书","book":{"id":"b1","title":"The Time Machine","chapter":8,"chapter_title":"Explanation","part":2,"parts":3,"by":"Opus 5.5","checked":"Fable 5.2","redo":1}}"##
        let d = try JSONDecoder().decode(ButlerDelivery.self, from: Data(json.utf8))
        let tag = try XCTUnwrap(d.book)
        XCTAssertEqual(tag.by, "Opus 5.5")
        XCTAssertEqual(tag.checked, "Fable 5.2")
        XCTAssertEqual(tag.writers?.checked, "Fable 5.2")
        let back = try XCTUnwrap(BookTag.decode(tag.encoded()))
        XCTAssertEqual(back, tag)
    }

    func testDeliveryWithoutCheckerIsJustWrittenBy() throws {
        let json = ##"{"v":1,"id":"d1","kind":"listen","text":"# T\nHello.","folder":"书","book":{"id":"b1","title":"T","chapter":1,"part":1,"parts":1,"by":"Sonnet 5.5"}}"##
        let tag = try XCTUnwrap(try JSONDecoder().decode(ButlerDelivery.self, from: Data(json.utf8)).book)
        XCTAssertNil(tag.checked)
        XCTAssertEqual(tag.writers?.by, "Sonnet 5.5")
        XCTAssertEqual(tag.writers?.checked, "")
        let old = BookTag(id: "b", title: "T", chapter: 1, part: 1, parts: 1)
        XCTAssertNil(old.writers)                                  // 老稿子：什么都不写
    }
}
