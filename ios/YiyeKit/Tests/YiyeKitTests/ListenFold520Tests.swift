import XCTest
@testable import YiyeKit

/// 520：听力「书」章能折起来：一打开摊开哪章、折着时有哪些行、连选按什么先后、放到哪章摊开哪章
final class ListenFold520Tests: XCTestCase {
    private func part(_ id: String, _ c: Int, _ p: Int) -> BookPart<String> {
        BookPart(id: id, at: Date(timeIntervalSince1970: 1_800_000_000), tag: BookTag(id: "A", title: "A", chapter: c, chapterTitle: "", part: p, parts: 3))
    }

    private var book: ListenBook<String> {
        ListenBooks.shelf([part("a", 1, 1), part("b", 1, 2), part("c", 2, 1), part("d", 3, 1), part("e", 3, 2)], places: [:])[0]
    }

    func testOpensOnlyTheResumeChapter() {
        XCTAssertEqual(ListenFold.initial(book, resume: "c"), [2])
        XCTAssertEqual(ListenFold.initial(book, resume: "e"), [3])
        XCTAssertEqual(ListenFold.initial(book, resume: nil), [])
        XCTAssertEqual(ListenFold.initial(book, resume: "zz"), [])
    }

    func testFoldedChaptersAreOneRow() {
        XCTAssertEqual(ListenFold.rows(book, open: []), [nil, nil, nil])
        XCTAssertEqual(ListenFold.rows(book, open: [2]), [nil, nil, "c", nil])
        XCTAssertEqual(ListenFold.rows(book, open: [1, 3]), [nil, "a", "b", nil, nil, "d", "e"])
    }

    func testDragSelectSkipsFoldedChapters() {
        XCTAssertEqual(ListenFold.order(ListenFold.rows(book, open: [1, 3])), ["a", "b", "d", "e"])
        // 长按第 1 章第 1 段划到第 3 章第 1 段：中间折着的第 2 章不算
        let ids = (0..<5).map { _ in UUID() }
        let shown = ListenBooks.shelf(zip(ids, [(1, 1), (1, 2), (2, 1), (3, 1), (3, 2)]).map { id, at in
            BookPart(id: id, at: Date(timeIntervalSince1970: 1_800_000_000), tag: BookTag(id: "A", title: "A", chapter: at.0, chapterTitle: "", part: at.1, parts: 3))
        }, places: [:])[0]
        let order = ListenFold.order(ListenFold.rows(shown, open: [1, 3]))
        XCTAssertEqual(BatchSelect.span(order, from: 0, to: 2), [ids[0], ids[1], ids[3]])
    }

    func testToggle() {
        XCTAssertEqual(ListenFold.toggle(3, in: [2]), [2, 3])
        XCTAssertEqual(ListenFold.toggle(2, in: [2, 3]), [3])
    }

    func testFollowOpensTheNewChapterOnly() {
        // 放到另一章：那章摊开，别的不动
        var r = ListenFold.follow(open: [2], last: 2, playing: 3)
        XCTAssertEqual(r.open, [2, 3])
        XCTAssertEqual(r.last, 3)
        // 他把正在放的章折起来了，同一章里换段：不撑开
        r = ListenFold.follow(open: [2], last: 3, playing: 3)
        XCTAssertEqual(r.open, [2])
        // 没在放这本书：什么都不动
        r = ListenFold.follow(open: [2], last: 3, playing: nil)
        XCTAssertEqual(r.open, [2])
        XCTAssertEqual(r.last, 3)
        XCTAssertEqual(ListenFold.chapter(of: "d", in: book), 3)
    }
}
