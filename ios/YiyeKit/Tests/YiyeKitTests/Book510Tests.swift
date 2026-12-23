import XCTest
@testable import YiyeKit

/// 510：按真正的章切过的书，认字段、换编号、顶旧稿、API 花费那一行
final class Book510Tests: XCTestCase {
    private func spot(_ n: Int, _ k: Int) -> BookSpot { BookSpot(n: n, k: k) }
    private func move(_ a: BookSpot, _ b: BookSpot) -> BookMove { BookMove(from: a, to: b) }
    private func chapter(_ n: Int, _ title: String, no: String = "", group: String = "", parts: Int = 3) -> BookChapter {
        BookChapter(n: n, title: title, words: 100, parts: parts, no: no, group: group)
    }
    /// 老清单里「Part I」是第 4 章、有 3 段；新清单第 2、3 章是它切开的
    private var book: BookInfo {
        BookInfo(bid: "e", title: "Elephant",
                 chapters: [chapter(1, "Introduction", parts: 2), chapter(2, "Animal Behavior", no: "1", group: "Part I"),
                            chapter(3, "Competition", no: "2", group: "Part I")],
                 cut: 2, moves: [move(spot(1, 1), spot(1, 1)), move(spot(4, 1), spot(2, 1)), move(spot(4, 2), spot(2, 2)), move(spot(4, 3), spot(3, 1))])
    }
    private func tag(_ c: Int, _ p: Int, cut: Int? = nil, book: String = "e", redo: Int? = nil) -> BookTag {
        BookTag(id: book, title: "Elephant", chapter: c, chapterTitle: "Part I", part: p, parts: 16, by: "Opus 5.5", redo: redo, cut: cut)
    }
    private func move(_ t: BookTag, in books: [BookInfo]? = nil) -> BookTag? { BookRenumber.renumbered(t, books: books ?? [book]) }

    func testAPartMovesIntoAnotherChapterAndTakesItsNames() {
        let new = move(tag(4, 3))!
        XCTAssertEqual([new.chapter, new.part, new.parts], [3, 1, 3])
        XCTAssertEqual(new.cut, 2)
        XCTAssertEqual(new.no, "2")
        XCTAssertEqual(new.group, "Part I")
        XCTAssertEqual(new.chapterTitle, "Competition")
        XCTAssertEqual(new.by, "Opus 5.5")                                  // 别的字段原样
    }

    func testAChapterWithoutANumberKeepsNone() {
        let new = move(tag(1, 1))!
        XCTAssertNil(new.no)
        XCTAssertNil(new.group)
        XCTAssertEqual(new.chapterTitle, "Introduction")
        XCTAssertEqual(new.cut, 2)                                          // 编号没变也记下换过
    }

    func testTwoPartsSwapNumbersAtOnce() {
        var b = book
        b.moves = [move(spot(2, 1), spot(2, 2)), move(spot(2, 2), spot(2, 1))]
        let all = [tag(2, 1), tag(2, 2)].map { move($0, in: [b])! }
        XCTAssertEqual(all.map(\.part), [2, 1])
        XCTAssertTrue(all.allSatisfy { move($0, in: [b]) == nil })          // 再来一回不会换回去
    }

    func testAppKilledHalfwayThroughEndsTheSame() {
        let olds = [tag(4, 1), tag(4, 2), tag(4, 3)]
        let whole = olds.map { move($0)! }
        let half = [whole[0], olds[1], olds[2]]                              // 换了一段就没了，重来
        XCTAssertEqual(half.map { move($0) ?? $0 }, whole)
    }

    func testTheSameStatusTwiceChangesNothingTheSecondTime() {
        let once = [tag(1, 1), tag(4, 1), tag(4, 3)].map { move($0) ?? $0 }
        XCTAssertEqual(once.compactMap { move($0) }, [])
    }

    /// 换完号以后，按老编号寄的那一段才到（没带 cut）：照样换
    func testAnOldNumberedPartArrivingLate() {
        let late = tag(4, 2)
        XCTAssertNil(late.cut)
        XCTAssertEqual(move(late).map { [$0.chapter, $0.part] }, [2, 2])
    }

    func testWhatIsNotInTheTableStays() {
        XCTAssertNil(move(tag(9, 9)))                                        // 表里没有
        XCTAssertNil(move(tag(4, 1, book: "other")))                         // 别的书
        XCTAssertNil(move(tag(4, 1, cut: 2)))                                // 已经是新编号
        var old = book; old.cut = 1
        XCTAssertNil(move(tag(4, 1), in: [old]))                             // 这本没重切
        var bare = book; bare.chapters = []
        XCTAssertNil(move(tag(4, 1), in: [bare]))                            // 要挪去的章大管家没给：等下回
    }

    func testOldAndNewNumbersNeverCountAsTheSameSpot() {
        XCTAssertFalse(ListenBooks.sameSpot(tag(2, 1), tag(2, 1, cut: 2)))
        XCTAssertTrue(ListenBooks.sameSpot(tag(2, 1, cut: 2), tag(2, 1, cut: 2, redo: 1)))
        XCTAssertTrue(ListenBooks.sameSpot(tag(2, 1), tag(2, 1, cut: 1)))    // 没带 = 老编号
    }

    func testTheNewerScriptWinsTheSpot() {
        let a = Date(timeIntervalSince1970: 100), b = Date(timeIntervalSince1970: 200)
        XCTAssertTrue(ListenBooks.newer(tag(2, 1, redo: 1), at: a, than: tag(2, 1), at: b))     // 重写的回数多
        XCTAssertFalse(ListenBooks.newer(tag(2, 1), at: b, than: tag(2, 1, redo: 1), at: a))
        XCTAssertTrue(ListenBooks.newer(tag(2, 1), at: b, than: tag(2, 1), at: a))              // 一样多看寄得晚
        XCTAssertFalse(ListenBooks.newer(tag(2, 1), at: a, than: tag(2, 1), at: a))
    }

    func testPartLineOnlyOnTheFirstChapterOfAPart() {
        XCTAssertEqual(BookRenumber.groupStarts(["", "Part I", "Part I", "Part II", ""]), [false, true, false, true, false])
    }

    func testShelfHeadingTakesTheNewNumbers() {
        let t = BookTag(id: "e", title: "Elephant", chapter: 2, chapterTitle: "Animal Behavior", part: 1, parts: 3, cut: 2, no: "1", group: "Part I")
        let s = ListenBooks.shelf([BookPart(id: "a", at: Date(), tag: t)], places: [:])
        XCTAssertEqual(s[0].chapters[0].no, "1")
        XCTAssertEqual(s[0].chapters[0].group, "Part I")
        XCTAssertEqual(s[0].chapters[0].heading, "Animal Behavior")
        XCTAssertEqual(s[0].chapters[0].cut, 2)
    }

    func testTagRoundTripAndOldTag() {
        let t = BookTag(id: "e", title: "E", chapter: 2, chapterTitle: "Animal Behavior", part: 1, parts: 3, cut: 2, no: "12", group: "Part II")
        XCTAssertEqual(BookTag.decode(t.encoded()), t)
        let old = BookTag.decode(#"{"id":"e","title":"E","chapter":4,"chapter_title":"Part I","part":2,"parts":16}"#)!
        XCTAssertNil(old.cut); XCTAssertNil(old.no); XCTAssertNil(old.group)
        XCTAssertEqual(old.version, 1)
    }

    func testStatusBringsCutMovesNumbersAndMoney() throws {
        let json = #"""
        {"at":"2026-12-23T16:00:00+08:00","api":{"month":"2026-12","usd":20.76,"cap":100,"since":"2026-12-18"},
         "books":[{"bid":"e","title":"Elephant","cut":2,"moves":[{"from":{"n":4,"k":1},"to":{"n":2,"k":1}}],
           "chapters":[{"n":1,"title":"Introduction","words":10,"parts":2},
                       {"n":2,"title":"Animal Behavior","no":"1","group":"Part I Why We Hide Our Motives","words":10,"parts":3}]},
          {"bid":"old","title":"Old","chapters":[{"n":1,"title":"A","words":1,"parts":1}]}]}
        """#
        let st = try JSONDecoder().decode(BookStatus.self, from: Data(json.utf8))
        XCTAssertEqual(st.api, BookMoney(month: "2026-12", usd: 20.76, cap: 100, since: "2026-12-18"))
        XCTAssertEqual(st.books[0].cut, 2)
        XCTAssertEqual(st.books[0].moves, [move(spot(4, 1), spot(2, 1))])
        XCTAssertEqual(st.books[0].chapters[1].no, "1")
        XCTAssertEqual(st.books[0].chapters[0].no, "")
        XCTAssertEqual(st.books[1].cut, 1)
        XCTAssertEqual(st.books[1].moves, [])
        // 存在手机上再读回来一样
        let back = try JSONDecoder().decode(BookStatus.self, from: JSONEncoder().encode(st))
        XCTAssertEqual(back.books, st.books)
        XCTAssertEqual(back.api, st.api)
    }

    func testEveryBookLetterSaysItKnowsTheNewCut() throws {
        for op in ["status", "open", "pick", "redo"] {
            let d = try JSONEncoder().encode(ButlerRequest.book(id: "r", ask: BookAsk(op: op), at: "2026-12-23T16:00:00Z", app: "0.7.107"))
            let o = try XCTUnwrap(JSONSerialization.jsonObject(with: d) as? [String: Any])
            XCTAssertEqual((o["book"] as? [String: Any])?["cut"] as? Int, 2)
        }
    }

    func testMoneyLine() {
        let m = BookMoney(month: "2026-12", usd: 20.76, cap: 100)
        XCTAssertEqual(m.usedText, "$21")
        XCTAssertEqual(m.capText, "$100")
        XCTAssertFalse(m.near)
        XCTAssertFalse(BookMoney(month: "2026-12", usd: 80, cap: 100).near)
        XCTAssertTrue(BookMoney(month: "2026-12", usd: 80.5, cap: 100).near)
        // 北京时间 2026-12-31 23:30 还是 12 月，再过一小时就是 1 月
        let eve = ISO8601DateFormatter().date(from: "2026-12-31T23:30:00+08:00")!
        XCTAssertTrue(m.isThisMonth(now: eve))
        XCTAssertFalse(m.isThisMonth(now: eve.addingTimeInterval(3600)))
    }

    func testLocalVoice() {
        XCTAssertTrue(ListenVoice(engine: "kokoro", name: "a", label: "a").isLocal)
        XCTAssertFalse(ListenVoice(engine: "gemini", name: "a", label: "a").isLocal)
    }
}
