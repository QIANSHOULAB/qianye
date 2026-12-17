import XCTest
@testable import YiyeKit

/// 437 简写资料每章能选模型：信里带哪个模型、名单从大管家来（出新模型自己多一项）、估价跟着模型变、选了一直用、稿子上写谁写的
final class Book437Tests: XCTestCase {
    private func decode(_ s: String) throws -> ButlerResult {
        let withV = s.hasPrefix("{\"v\"") ? s : "{\"v\":1," + s.dropFirst()
        return try JSONDecoder().decode(ButlerResult.self, from: Data(withV.utf8))
    }

    private let list = """
    "models":[{"family":"opus","label":"Opus 5.5","id":"claude-opus-5-5","in":4.0,"out":20.0},
              {"family":"sonnet","label":"Sonnet 5.5","id":"claude-sonnet-5-5","in":2.0,"out":10.0},
              {"family":"haiku","label":"Haiku 5.5","id":"claude-haiku-5-5","in":0.1,"out":0.5},
              {"family":"zeta","label":"Zeta 1.0","id":"claude-zeta-1-0","in":null,"out":null}],"default_model":"opus"
    """

    // ---------------------------------------------------------------- 信
    func testPickCarriesTheModelOfEachChapter() throws {
        let ask = BookAsk(op: "pick", bid: "abc", chapters: [3, 4], models: ["3": "sonnet", "4": "haiku"])
        let r = ButlerRequest.book(id: "r1", ask: ask, at: "2026-12-17T10:00:00Z", app: "0.7.84")
        let d = try JSONEncoder().encode(r)
        let o = try XCTUnwrap(try JSONSerialization.jsonObject(with: d) as? [String: Any])
        let b = try XCTUnwrap(o["book"] as? [String: Any])
        XCTAssertEqual(b["models"] as? [String: String], ["3": "sonnet", "4": "haiku"])
        XCTAssertEqual(b["chapters"] as? [Int], [3, 4])
        // 没带模型的老写法：一个字段都不多
        let plain = try JSONEncoder().encode(ButlerRequest.book(id: "r2", ask: BookAsk(op: "status"), at: "2026-12-17T10:00:00Z", app: "0.7.84"))
        let po = try XCTUnwrap(try JSONSerialization.jsonObject(with: plain) as? [String: Any])
        XCTAssertNil((po["book"] as? [String: Any])?["models"])
    }

    // ---------------------------------------------------------------- 回信：名单、每章的模型、每个模型的价
    func testStatusCarriesTheListAndEachChaptersModel() throws {
        let json = """
        {"id":"r1","note":"","ok":true,"stage":"book","re":"r1","book":{"op":"pick","bid":"b1","kept":[2],"status":{\(list),"books":[
          {"bid":"b1","title":"The Time Machine","state":"working","note":"","skipped":[],"chapters":[
            {"n":1,"title":"I","words":4200,"parts":3,"picked":true,"written":2,"voiced":1,"sent":1,"state":"working","usd":0.25,"model":"sonnet",
             "usd_by":{"opus":0.5,"sonnet":0.25,"haiku":0.01}},
            {"n":2,"title":"II","words":900,"parts":1,"picked":false,"state":"none","usd":0.1,"model":"","usd_by":{"opus":0.1,"sonnet":0.05,"haiku":0.0}}]}]}}}
        """
        let r = try decode(json)
        let st = try XCTUnwrap(r.book?.status)
        XCTAssertEqual(st.models.map(\.family), ["opus", "sonnet", "haiku", "zeta"])
        XCTAssertEqual(st.models[1].label, "Sonnet 5.5")
        XCTAssertEqual(st.models[1].inUSD, 2.0)
        XCTAssertNil(st.models[3].inUSD)                        // 没定价的家族：不写数
        XCTAssertEqual(st.defaultModel, "opus")
        XCTAssertEqual(r.book?.kept, [2])
        let ch = try XCTUnwrap(st.books.first?.chapters)
        XCTAssertEqual(ch[0].model, "sonnet")
        XCTAssertEqual(ch[0].usdBy["haiku"], 0.01)
        XCTAssertEqual(ch[1].model, "")
    }

    func testOldButlerStatusStillReads() throws {
        // 老大管家：没有名单、没有 model、没有 usd_by
        let json = """
        {"id":"r1","note":"","ok":true,"stage":"book","re":"r1","book":{"op":"status","status":{"books":[
          {"bid":"b1","title":"T","state":"idle","chapters":[{"n":1,"title":"I","words":900,"parts":1,"picked":false,"state":"none","usd":0.07}]}]}}}
        """
        let st = try XCTUnwrap(try decode(json).book?.status)
        XCTAssertTrue(st.models.isEmpty)
        XCTAssertEqual(st.defaultModel, "opus")
        XCTAssertEqual(st.books[0].chapters[0].model, "")
        XCTAssertEqual(BookModelChoice.options(st).map(\.family), ["opus"])      // 垫底的只剩 Opus（443：Sonnet、Haiku 去掉了）
    }

    func testBadModelRowDoesNotSpoilTheList() throws {
        let json = """
        {"id":"r1","note":"","ok":true,"stage":"book","re":"r1","book":{"op":"status","status":{"models":[{"family":"opus","label":"Opus 5.5"},{"x":1},
          {"family":"sonnet"}],"books":[]}}}
        """
        let st = try XCTUnwrap(try decode(json).book?.status)
        XCTAssertEqual(st.models.map(\.family), ["opus", "sonnet"])
        XCTAssertEqual(st.models[1].label, "Sonnet")
    }

    func testWhyModel() throws {
        let r = try decode(#"{"id":"r1","note":"","ok":false,"error":"这个模型现在用不了：gpt，换一个","stage":"book","re":"r1","book":{"op":"pick","why":"model"}}"#)
        XCTAssertEqual(r.book?.why, "model")
    }

    // ---------------------------------------------------------------- 选哪个
    func testChoiceKeepsWhatHePickedUntilHeChanges() {
        let st = BookStatus(models: BookModelChoice.fallback + [BookModel(family: "sonnet", label: "Sonnet 5.5"), BookModel(family: "fable", label: "Fable 5.2")], defaultModel: "opus")
        XCTAssertEqual(BookModelChoice.resolve(saved: nil, status: st), "opus")                // 没选过：默认 Opus
        XCTAssertEqual(BookModelChoice.resolve(saved: "sonnet", status: st), "sonnet")         // 选了就一直用
        XCTAssertEqual(BookModelChoice.resolve(saved: "SONNET", status: st), "sonnet")
        XCTAssertEqual(BookModelChoice.resolve(saved: "fable", status: st), "fable")           // 新家族出现了就能选
    }

    func testChoiceFallsBackWhenTheFamilyIsGone() {
        let st = BookStatus(models: [BookModel(family: "sonnet", label: "Sonnet 5.5"), BookModel(family: "haiku", label: "Haiku 5.5")], defaultModel: "opus")
        XCTAssertEqual(BookModelChoice.resolve(saved: "fable", status: st), "sonnet")          // 默认 Opus 也不在了：名单第一个
        let st2 = BookStatus(models: [BookModel(family: "opus", label: "Opus 5.5"), BookModel(family: "haiku", label: "Haiku 5.5")], defaultModel: "opus")
        XCTAssertEqual(BookModelChoice.resolve(saved: "sonnet", status: st2), "opus")          // 存的那个下线了：回默认
        XCTAssertEqual(BookModelChoice.label("haiku", in: st2), "Haiku 5.5")
        XCTAssertEqual(BookModelChoice.label("fable", in: st2), "Fable")
    }

    func testOnlyListedFamiliesAreShown() throws {
        let st = try XCTUnwrap(try decode("{\"id\":\"r\",\"note\":\"\",\"ok\":true,\"stage\":\"book\",\"book\":{\"op\":\"status\",\"status\":{\(list),\"books\":[]}}}").book?.status)
        XCTAssertEqual(BookModelChoice.options(st).map(\.family), ["opus", "sonnet", "haiku", "zeta"])
        XCTAssertFalse(BookModelChoice.options(st).contains { $0.family == "mythos" })
    }

    // ---------------------------------------------------------------- 估价跟着模型变
    func testCostFollowsTheModel() {
        let a = BookChapter(n: 1, title: "a", words: 4200, parts: 3, state: "none", usd: 0.5, usdBy: ["opus": 0.5, "sonnet": 0.25, "haiku": 0.01])
        let b = BookChapter(n: 2, title: "b", words: 900, parts: 1, state: "none", usd: 0.1, usdBy: ["opus": 0.1, "sonnet": 0.05, "haiku": 0.0])
        XCTAssertEqual(BookCost.sum([a, b], model: "opus").usd, 0.6, accuracy: 0.0001)
        XCTAssertEqual(BookCost.sum([a, b], model: "sonnet").usd, 0.3, accuracy: 0.0001)
        XCTAssertEqual(BookCost.sum([a, b], model: "haiku").usd, 0.01, accuracy: 0.0001)
        XCTAssertLessThan(BookCost.sum([a, b], model: "haiku").usd, BookCost.sum([a, b], model: "sonnet").usd)
        XCTAssertLessThan(BookCost.sum([a, b], model: "sonnet").usd, BookCost.sum([a, b], model: "opus").usd)
        XCTAssertTrue(BookCost.sum([a, b], model: "haiku").priced)
    }

    func testCostWithoutTheButlersNumbers() {
        // 老大管家只给 usd（Opus 价）：Opus 用它；别的家族按垫底价自己算；名单给了价就用名单的
        let old = BookChapter(n: 1, title: "a", words: 4200, parts: 3, state: "none", usd: 0.5)
        XCTAssertEqual(BookCost.usd(old, model: "opus"), 0.5)
        XCTAssertEqual(BookCost.usd(old, model: "sonnet") ?? 0, 0.25, accuracy: 0.01)
        XCTAssertEqual(BookCost.usd(old, model: "haiku") ?? 0, 0.0126, accuracy: 0.002)
        XCTAssertNil(BookCost.usd(old, model: "zeta"))                                  // 没人定价的：不编一个数
        let priced = [BookModel(family: "zeta", label: "Zeta 1.0", inUSD: 1.0, outUSD: 5.0)]
        XCTAssertNotNil(BookCost.usd(old, model: "zeta", prices: priced))
        let s = BookCost.sum([old], model: "zeta")
        XCTAssertFalse(s.priced)                                                         // 界面写「价钱还没定」
        XCTAssertEqual(s.parts, 3)
        XCTAssertEqual(s.minutes, 21)
    }

    func testDoneChaptersCostNothing() {
        let done = BookChapter(n: 1, title: "a", words: 900, parts: 1, picked: true, sent: 1, state: "done", usd: 0.9, usdBy: ["opus": 0.9])
        XCTAssertEqual(BookCost.sum([done], model: "opus").chapters, 0)
        XCTAssertEqual(BookCost.sum([done], model: "opus").usd, 0, accuracy: 0.0001)
    }

    // ---------------------------------------------------------------- 稿子上写谁写的
    func testDeliveryTellsWhoWroteIt() throws {
        let json = ##"{"v":1,"id":"d1","kind":"listen","text":"# T\nHello.","folder":"书","book":{"id":"b1","title":"The Time Machine","chapter":8,"chapter_title":"Explanation","part":1,"parts":3,"by":"Sonnet 5.5"}}"##
        let d = try JSONDecoder().decode(ButlerDelivery.self, from: Data(json.utf8))
        let tag = try XCTUnwrap(d.book)
        XCTAssertEqual(tag.by, "Sonnet 5.5")
        let back = try XCTUnwrap(BookTag.decode(tag.encoded()))          // 存进笔记的那份也带着
        XCTAssertEqual(back.by, "Sonnet 5.5")
        XCTAssertEqual(back, tag)
    }

    func testOldScriptsHaveNoWriter() throws {
        let json = ##"{"v":1,"id":"d1","kind":"listen","text":"# T\nHello.","book":{"id":"b1","title":"T","chapter":1,"part":1,"parts":1}}"##
        let tag = try XCTUnwrap(try JSONDecoder().decode(ButlerDelivery.self, from: Data(json.utf8)).book)
        XCTAssertNil(tag.by)
        XCTAssertFalse(tag.encoded().contains("\"by\""))
        let empty = ##"{"v":1,"id":"d1","kind":"listen","text":"x","book":{"id":"b1","title":"T","chapter":1,"part":1,"parts":1,"by":""}}"##
        XCTAssertNil(try XCTUnwrap(try JSONDecoder().decode(ButlerDelivery.self, from: Data(empty.utf8)).book).by)
    }
}
