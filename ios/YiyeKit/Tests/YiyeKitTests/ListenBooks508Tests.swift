import XCTest
@testable import YiyeKit

/// 508：听力「书」两层：排序、插到哪、顶掉旧的、停在哪段、7 天清不清
final class ListenBooks508Tests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
    private func part(_ id: String, _ book: String, _ c: Int, _ p: Int, at s: Double = 0, heard: Double? = nil, redo: Int? = nil, chapter: String = "") -> BookPart<String> {
        BookPart(id: id, at: at(s), tag: BookTag(id: book, title: "Book \(book)", chapter: c, chapterTitle: chapter, part: p, parts: 12, redo: redo), heard: heard.map(at))
    }
    private func resume(_ b: ListenBook<String>, _ p: BookPlace?, inherited: String? = nil) -> String? {
        ListenBooks.resume(b, place: p, inherited: inherited) { $0 }
    }

    // ---------------------------------------------------------------- 书架、一本书
    func testShelfOneRowPerBookAndChaptersInOrder() {
        // 照他手机上的样子：两本各两段，乱着到
        let s = ListenBooks.shelf([part("b7", "being", 3, 7, at: 40), part("e4", "elephant", 4, 1, at: 30), part("b1", "being", 3, 1, at: 10, chapter: "I: LEVEL"),
                                   part("e1", "elephant", 1, 1, at: 20)], places: [:])
        XCTAssertEqual(s.map(\.id), ["being", "elephant"])
        XCTAssertEqual(s[0].ids, ["b1", "b7"])
        XCTAssertEqual(s[0].chapters.count, 1)                       // 章名只写一回
        XCTAssertEqual(s[0].chapters[0].number, 3)
        XCTAssertEqual(s[0].chapters[0].title, "I: LEVEL")
        XCTAssertEqual(s[1].chapters.map(\.number), [1, 4])
        XCTAssertEqual(s[0].key, "book:being")
    }

    func testNewPartGoesToItsOwnPlaceNotTheEnds() {
        var parts = [part("b1", "being", 3, 1), part("b7", "being", 3, 7, at: 5), part("b41", "being", 4, 1, at: 6)]
        parts.append(part("b3", "being", 3, 3, at: 100))             // 最后到的，插在第 1 段和第 7 段中间
        XCTAssertEqual(ListenBooks.shelf(parts, places: [:])[0].ids, ["b1", "b3", "b7", "b41"])
        parts.append(part("b2x", "being", 2, 9, at: 200))            // 前面一章补来的，排在第 3 章前头
        XCTAssertEqual(ListenBooks.shelf(parts, places: [:])[0].ids, ["b2x", "b1", "b3", "b7", "b41"])
        XCTAssertEqual(ListenBooks.shelf(parts, places: [:])[0].chapters.map(\.number), [2, 3, 4])
    }

    func testPartTenComesAfterPartTwo() {
        let s = ListenBooks.shelf([part("p10", "A", 1, 10), part("p2", "A", 1, 2), part("p1", "A", 1, 1)], places: [:])
        XCTAssertEqual(s[0].ids, ["p1", "p2", "p10"])
    }

    func testShelfPutsJustHeardAndJustArrivedFirst() {
        let parts = [part("a", "A", 1, 1, at: 10), part("b", "B", 1, 1, at: 20), part("c", "C", 1, 1, at: 30)]
        XCTAssertEqual(ListenBooks.shelf(parts, places: [:]).map(\.id), ["C", "B", "A"])
        // 刚听了 A
        let heardA = ["A": BookPlace(note: "a", at: at(100))]
        XCTAssertEqual(ListenBooks.shelf(parts, places: heardA).map(\.id), ["A", "C", "B"])
        // 又给 B 来了一段新的
        XCTAssertEqual(ListenBooks.shelf(parts + [part("b2", "B", 1, 2, at: 200)], places: heardA).map(\.id), ["B", "A", "C"])
        // 升级以前听完过的（只有 heardAt）也算听过
        XCTAssertEqual(ListenBooks.shelf([part("a", "A", 1, 1, at: 10, heard: 90), part("b", "B", 1, 1, at: 20)], places: [:]).map(\.id), ["A", "B"])
    }

    // ---------------------------------------------------------------- 停在哪段
    func testResume() {
        let b = ListenBooks.shelf([part("1", "A", 1, 1, heard: 1), part("2", "A", 1, 2), part("3", "A", 2, 1)], places: [:])[0]
        XCTAssertEqual(resume(b, nil), "2")                                                   // 没放过：第一段没听的
        XCTAssertEqual(resume(b, BookPlace(note: "1", at: t0)), "1")                          // 上次停在听过的那段，还是那段
        XCTAssertEqual(resume(b, BookPlace(note: "3", at: t0)), "3")
        XCTAssertEqual(resume(b, BookPlace(note: "扔了", at: t0)), "2")                        // 那段扔了
        XCTAssertEqual(resume(b, nil, inherited: "3"), "3")                                   // 升级以前记的那条正好在这本
        XCTAssertEqual(resume(b, nil, inherited: "别的书的"), "2")
        XCTAssertEqual(resume(b, BookPlace(note: "1", at: t0), inherited: "3"), "1")          // 有新记的就不看老的
        let all = ListenBooks.shelf([part("1", "A", 1, 1, heard: 1), part("2", "A", 1, 2, heard: 2)], places: [:])[0]
        XCTAssertEqual(resume(all, nil), "1")                                                 // 全听过：第一段
    }

    func testResumeMovesOnWhenItEndedAndMoreCame() {
        let old = ListenBooks.shelf([part("1", "A", 1, 1, heard: 1), part("2", "A", 1, 2, heard: 2)], places: [:])[0]
        let done = BookPlace(note: "2", at: t0, ended: true)
        XCTAssertEqual(resume(old, done), "2")                                                // 后头还没有
        let more = ListenBooks.shelf([part("1", "A", 1, 1, heard: 1), part("2", "A", 1, 2, heard: 2), part("3", "A", 1, 3)], places: [:])[0]
        XCTAssertEqual(resume(more, done), "3")                                               // 来了新的，接新的
    }

    func testOpening() {
        let books = ["A", "B"]
        XCTAssertNil(ListenBooks.opening(asked: nil, start: nil, books: books, places: [:]))  // 从没听过：书架
        let places = ["A": BookPlace(note: "a", at: at(5)), "B": BookPlace(note: "b", at: at(1)), "C": BookPlace(note: "c", at: at(9))]
        XCTAssertEqual(ListenBooks.opening(asked: nil, start: nil, books: books, places: places), "A")     // 上次听的那本（C 整本扔了，不算）
        XCTAssertEqual(ListenBooks.opening(asked: "B", start: nil, books: books, places: places), "B")     // 「去听」
        XCTAssertEqual(ListenBooks.opening(asked: nil, start: "B", books: books, places: places), "B")     // 从某一段的小耳机进来
        XCTAssertEqual(ListenBooks.opening(asked: "还没到", start: nil, books: books, places: places), "A")
        XCTAssertNil(ListenBooks.opening(asked: nil, start: nil, books: [], places: places))
    }

    // ---------------------------------------------------------------- 重配的顶掉旧的
    func testRewriteTakesTheSpotAndCountsAsUnheard() {
        let old = BookTag(id: "being", title: "", chapter: 3, part: 1, parts: 12)
        let new = BookTag(id: "being", title: "", chapter: 3, part: 1, parts: 12, redo: 1)
        XCTAssertTrue(ListenBooks.sameSpot(old, new))
        XCTAssertFalse(ListenBooks.sameSpot(old, BookTag(id: "being", title: "", chapter: 3, part: 7, parts: 12)))
        XCTAssertFalse(ListenBooks.sameSpot(old, BookTag(id: "other", title: "", chapter: 3, part: 1, parts: 12)))
        XCTAssertNil(ListenBooks.heard(new: new, old: old, oldHeard: t0))                     // 重写的：当没听过
        XCTAssertEqual(ListenBooks.heard(new: old, old: old, oldHeard: t0), t0)               // 补寄的同一份：听过还是听过
        XCTAssertTrue(BookPart(id: "x", at: t0, tag: new).fresh)
        XCTAssertFalse(BookPart(id: "x", at: t0, tag: new, heard: t0).fresh)                  // 听过小点就没了
        XCTAssertFalse(BookPart(id: "x", at: t0, tag: old).fresh)
    }

    func testPlacesFollowTheReplacement() {
        let places = ["being": BookPlace(note: "旧", at: t0, ended: true), "elephant": BookPlace(note: "e1", at: at(3))]
        let m = ListenBooks.moved(places, from: ["旧", "更旧"], to: "新")
        XCTAssertEqual(m["being"], BookPlace(note: "新", at: t0, ended: true))
        XCTAssertEqual(m["elephant"], places["elephant"])
        XCTAssertEqual(ListenBooks.moved(["book": "旧", "news": "n"], from: ["旧"], to: "新"), ["book": "新", "news": "n"])
    }

    func testQueueLetsTheReplacedPartFinish() {
        // 正在放旧的第 1 段，新的第 1 段到了：旧的占着原位，放完接第 7 段，不把第 1 段再放一回
        let q = ListenBooks.queue(["新1", "7", "9"], playing: "旧1", successor: "新1")
        XCTAssertEqual(q, ["旧1", "7", "9"])
        XCTAssertEqual(ListenLoop().next(after: 0, dayOf: q.map { _ in "book:being" }), 1)
        XCTAssertEqual(ListenBooks.queue(["新1", "7"], playing: "7", successor: nil), ["新1", "7"])
        XCTAssertEqual(ListenBooks.queue(["新1", "7"], playing: "旧1", successor: nil), ["新1", "7"])
    }

    func testLoopRunsTheWholeBookWhateverNewsDaysAreLit() {
        // 🔁 开着、亮的是新闻的今天：队里只有这一本书，整本循环
        let l = ListenLoop(on: true, lit: ["2026-12-23"], litDay: "2026-12-23")
        let days = ["book:being", "book:being", "book:being"]
        XCTAssertEqual(l.next(after: 0, dayOf: days), 1)
        XCTAssertEqual(l.next(after: 2, dayOf: days), 0)
    }

    // ---------------------------------------------------------------- 7 天、存取、老数据
    func testBookPartsNeverCleanThemselves() {
        let tag = BookTag(id: "A", title: "", chapter: 1, part: 1, parts: 1).encoded()
        XCTAssertFalse(ListenRule.shouldClean(kind: "listen", heardAt: t0, book: tag, now: at(365 * 86_400)))
        XCTAssertTrue(ListenRule.shouldClean(kind: "listen", heardAt: t0, book: "", now: at(7 * 86_400)))      // 新闻照旧
    }

    func testPlacesRoundTripAndBadDataIsEmpty() {
        let p = ["A": BookPlace(note: "n", at: t0, ended: true)]
        XCTAssertEqual(ListenBooks.decode(ListenBooks.encode(p)), p)
        XCTAssertEqual(ListenBooks.decode(nil), [:])
        XCTAssertEqual(ListenBooks.decode(Data("坏的".utf8)), [:])
    }

    func testOldTagsStillReadAndRedoComesFromTheButler() throws {
        let old = try XCTUnwrap(BookTag.decode(#"{"chapter":3,"chapter_title":"I: LEVEL","id":"x","part":1,"parts":12,"title":"T"}"#))
        XCTAssertNil(old.redo)
        XCTAssertFalse(old.encoded().contains("redo"))
        let new = try XCTUnwrap(BookTag.decode(#"{"chapter":3,"id":"x","part":1,"parts":12,"title":"T","redo":4}"#))
        XCTAssertEqual(new.redo, 4)
        XCTAssertEqual(BookTag.decode(new.encoded()), new)
    }

    func testShortNames() {
        XCTAssertEqual(BookName.short("Being You : A New Science of Consciousness (9780571337736)"), "Being You")
        XCTAssertEqual(BookName.short("The Elephant in the Brain: Hidden Motives in Everyday Life"), "The Elephant in the Brain")
        XCTAssertEqual(BookName.short("人类简史：从动物到上帝"), "人类简史")
        XCTAssertEqual(BookName.short("Dune"), "Dune")
        XCTAssertEqual(BookName.short(": odd"), ": odd")
        XCTAssertEqual(BookName.shorts(["A: one", "A: two", "B: three"]), ["A: one", "A: two", "B"])
        XCTAssertEqual(BookName.chapter("The Elephant in the Brain: Hidden Motives in Everyday Life", book: "The Elephant in the Brain: Hidden Motives in Everyday Life"), "")
        XCTAssertEqual(BookName.chapter("I: LEVEL", book: "Being You : A New Science"), "I: LEVEL")
    }
}
