import XCTest
@testable import YiyeKit

/// 428 听力分「新闻」「书」：哪条算哪类、打开停在哪一类、回到上次那一条、连播只在这一类（这一本书）里走
final class ListenCategory428Tests: XCTestCase {
    func testWhichCategory() {
        XCTAssertEqual(ListenCategory.of(bookTag: ""), .news)                 // 每天的简讯、114 的文章简写
        XCTAssertEqual(ListenCategory.of(bookTag: "{\"id\":\"b1\"}"), .book)
        XCTAssertEqual(ListenCategory.all, [.news, .book])                 // 442：432 的陪聊拿掉了
        XCTAssertEqual(ListenCategory.named("book"), .book)
        XCTAssertNil(ListenCategory.named("music"))                            // 不认识的（以后删了一类）
        XCTAssertNil(ListenCategory.named(nil))
    }

    func testOpeningCategory() {
        let both = ["news": 4, "book": 3]
        // 从哪篇进来的就停在那一篇的类
        XCTAssertEqual(ListenCategories.opening(start: .book, saved: "news", counts: both), .book)
        XCTAssertEqual(ListenCategories.opening(start: .news, saved: "book", counts: both), .news)
        // 上次停在哪类就回哪类
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "book", counts: both), .book)
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "news", counts: both), .news)
        // 上次那类空了：第一个有东西的类
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "book", counts: ["news": 2]), .news)
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "news", counts: ["book": 1]), .book)
        // 第一次打开、没存过：新闻有就新闻，没有就书，全空也给新闻
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: nil, counts: both), .news)
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "", counts: ["book": 2]), .book)
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "", counts: [:]), .news)
    }

    func testResumeLastNote() {
        let ids = ["a", "b", "c"]
        XCTAssertEqual(ListenCategories.resume(saved: "b", in: ids), "b")
        XCTAssertNil(ListenCategories.resume(saved: "z", in: ids))              // 听完进了废纸篓
        XCTAssertNil(ListenCategories.resume(saved: "", in: ids))
        XCTAssertNil(ListenCategories.resume(saved: nil, in: ids))
        // 每类各记一条，互不盖
        var m = ListenCategories.remember("n1", in: .news, into: [:])
        m = ListenCategories.remember("b7", in: .book, into: m)
        XCTAssertEqual(m, ["news": "n1", "book": "b7"])
        m = ListenCategories.remember("n2", in: .news, into: m)
        XCTAssertEqual(m, ["news": "n2", "book": "b7"])
    }

    func testBooksAndNewsNeverMix() {
        // 听力里的笔记：两天的简讯、两本书（书 A 三段、书 B 一段）
        let d = Date(timeIntervalSince1970: 1_800_000_000)
        func tag(_ id: String, _ ch: Int, _ part: Int) -> String {
            BookTag(id: id, title: "T" + id, chapter: ch, chapterTitle: "C", part: part, parts: 2).encoded()
        }
        let items: [(id: String, at: Date, book: String)] = [
            ("n1", d, ""), ("n2", d.addingTimeInterval(-86_400), ""),
            ("a1", d, tag("A", 1, 1)), ("a2", d, tag("A", 1, 2)), ("a3", d, tag("A", 2, 1)), ("b1", d.addingTimeInterval(-60), tag("B", 1, 1)),
        ]
        let news = items.filter { ListenCategory.of(bookTag: $0.book) == .news }.map(\.id)
        let books = items.filter { ListenCategory.of(bookTag: $0.book) == .book }.map(\.id)
        XCTAssertEqual(news, ["n1", "n2"])
        XCTAssertEqual(books, ["a1", "a2", "a3", "b1"])
        let g = BookGroups.split(items.map { (id: $0.id, at: $0.at, tag: BookTag.decode($0.book)) })
        XCTAssertEqual(g.plain.map(\.id), news)                                  // 新闻那边一本书的段都不会有
        XCTAssertEqual(g.books.flatMap(\.ids), books)                            // 书那边一条新闻都没有
    }

    func testBookQueueStopsAtTheBooksLastPart() {
        // 书的列表：书 A 三段、书 B 两段（组的钥匙是 book:<id>）
        let dayOf = ["book:A", "book:A", "book:A", "book:B", "book:B"]
        // 听书、🔁 关着：从 A 的第 2 段起，队只有 A 的三段，放到第 3 段就停
        let q = ListenScope.indices(dayOf: dayOf, from: 1, bookOnly: true)
        XCTAssertEqual(q, [0, 1, 2])
        let loop = ListenLoop(on: false)
        let local = q.map { dayOf[$0] }
        XCTAssertEqual(loop.next(after: 0, dayOf: local), 1)
        XCTAssertEqual(loop.next(after: 1, dayOf: local), 2)
        XCTAssertNil(loop.next(after: 2, dayOf: local))                           // 最后一段：停，不跳去书 B
        // 从 B 起：只有 B
        XCTAssertEqual(ListenScope.indices(dayOf: dayOf, from: 4, bookOnly: true), [3, 4])
        // 🔁 开着（bookOnly 关）：整个列表，🔁 自己挑亮着的书
        XCTAssertEqual(ListenScope.indices(dayOf: dayOf, from: 1, bookOnly: false), [0, 1, 2, 3, 4])
        // 新闻：整个列表，一天放完接着前一天
        let news = ["2026-12-16", "2026-12-16", "2026-12-15"]
        XCTAssertEqual(ListenScope.indices(dayOf: news, from: 0, bookOnly: false), [0, 1, 2])
        XCTAssertEqual(ListenLoop(on: false).next(after: 1, dayOf: news), 2)
        // 越界不崩
        XCTAssertEqual(ListenScope.indices(dayOf: dayOf, from: 9, bookOnly: true), [])
        XCTAssertEqual(ListenScope.indices(dayOf: [], from: 0, bookOnly: true), [])
    }

    func testLoopOnABookStaysInThatBook() {
        // 🔁 开着、只亮书 A：A 放完回 A 的第一段，不进 B
        let dayOf = ["book:A", "book:A", "book:B"]
        let loop = ListenLoop(on: true, lit: ["book:A"], litDay: "2026-12-16")
        XCTAssertEqual(loop.next(after: 1, dayOf: dayOf), 0)
        XCTAssertEqual(loop.next(after: 0, dayOf: dayOf), 1)
    }
}
