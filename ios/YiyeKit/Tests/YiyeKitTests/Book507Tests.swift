import XCTest
@testable import YiyeKit

/// 507 简写资料：几本书各走各的 —— 开一本书的回信不清书架，勾的章按书各存一份
final class Book507Tests: XCTestCase {
    private func chapter(_ n: Int, parts: Int = 3, sent: Int = 0, state: String = "none", states: [String] = []) -> BookChapter {
        BookChapter(n: n, title: "c\(n)", words: 900, parts: parts, sent: sent, state: state, partStates: states)
    }

    private func book(_ bid: String, title: String = "T", _ chapters: [BookChapter] = []) -> BookInfo {
        BookInfo(bid: bid, title: title, chapters: chapters)
    }

    // ---------------------------------------------------------------- 书架
    func testOpenReplyWithOneBookKeepsTheOthers() {
        let had = [book("a", title: "A"), book("b", title: "B")]
        let now = BookShelf507.books(after: [book("c", title: "C")], had: had, op: "open")
        XCTAssertEqual(now.map(\.bid), ["a", "b", "c"])
    }

    func testOpenReplyUpdatesTheBookItBrings() {
        let had = [book("a", title: "old"), book("b")]
        let now = BookShelf507.books(after: [book("a", title: "new")], had: had, op: "open")
        XCTAssertEqual(now.map(\.bid), ["a", "b"])
        XCTAssertEqual(now[0].title, "new")
    }

    func testOtherRepliesAreTheWholeShelf() {
        for op in ["status", "pick", "next", "redo", "stop", "go", "drop"] {
            XCTAssertEqual(BookShelf507.books(after: [book("b")], had: [book("a"), book("b")], op: op).map(\.bid), ["b"], op)
            XCTAssertTrue(BookShelf507.isWhole(op), op)
        }
        XCTAssertFalse(BookShelf507.isWhole("open"))
    }

    // ---------------------------------------------------------------- 勾
    func testPicksArePerBookAndSurviveSaving() throws {
        var shelf: [String: BookPicks] = [:]
        var a = BookPicks()
        a.toggle(1); a.toggle(2); a.toggle(3)
        var b = BookPicks()
        b.togglePart(chapter(4), 2)
        shelf["a"] = a
        shelf["b"] = b
        let back = try JSONDecoder().decode([String: BookPicks].self, from: JSONEncoder().encode(shelf))
        XCTAssertEqual(back["a"]?.chosen, [1, 2, 3])
        XCTAssertEqual(back["b"]?.chosen, [4])
        XCTAssertEqual(back["b"]?.parts, [4: [2]])
    }

    func testToggleOffClearsTheParts() {
        var p = BookPicks()
        p.togglePart(chapter(1), 2)
        p.toggle(1)
        XCTAssertTrue(p.isEmpty)
    }

    func testFinishedPartGoesToRedoNotChosen() {
        var p = BookPicks()
        let ch = chapter(1, sent: 1, states: ["done", "none", "none"])
        p.togglePart(ch, 1)
        XCTAssertEqual(p.redo, [1: [1]])
        XCTAssertTrue(p.chosen.isEmpty)
        XCTAssertEqual(p.redoPicks([ch]), [1: [1]])
        p.togglePart(ch, 1)
        XCTAssertTrue(p.isEmpty)
    }

    func testSettleDropsWhatIsAlreadyDone() {
        var p = BookPicks(chosen: [1, 2, 3], parts: [2: [1]], redo: [3: [1, 2]])
        p.settle(book("a", [chapter(1, sent: 3, state: "done"),
                            chapter(2, sent: 1, states: ["done", "none", "none"]),
                            chapter(3, sent: 1, states: ["done", "queued", "none"])]))
        XCTAssertEqual(p.chosen, [3])                  // 第 1 章整章做好了；第 2 章挑的那一段做好了
        XCTAssertTrue(p.parts.isEmpty)
        XCTAssertEqual(p.redo, [3: [1]])               // 第 2 段已经不是「做好了」
    }

    func testSelectAll() {
        var p = BookPicks(parts: [1: [1]])
        let b = book("a", [chapter(1), chapter(2), chapter(3, sent: 3, state: "done")])
        p.selectAll(b)
        XCTAssertEqual(p.chosen, [1, 2])
        XCTAssertTrue(p.parts.isEmpty)
        p.selectAll(b)
        XCTAssertTrue(p.chosen.isEmpty)
    }
}
