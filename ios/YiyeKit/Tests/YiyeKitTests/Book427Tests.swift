import XCTest
@testable import YiyeKit

/// 427 简写资料：信怎么写、回信怎么读（坏的一章不连累整本）、一章走到哪了、挑章时的价钱、听力里一本一组、文件认不认
final class Book427Tests: XCTestCase {
    private func decode(_ s: String) throws -> ButlerResult {
        // 真回信都带 v；测试里省一个字
        let withV = s.hasPrefix("{\"v\"") ? s : "{\"v\":1," + s.dropFirst()
        return try JSONDecoder().decode(ButlerResult.self, from: Data(withV.utf8))
    }

    // ---------------------------------------------------------------- 文件
    func testFormats() {
        for n in ["a.pdf", "A.EPUB", "x.mobi", "x.azw3", "x.docx", "x.txt", "x.rtf", "x.md", "x.html", "x.htm"] {
            XCTAssertTrue(BookFormats.accepted(name: n), n)
        }
        for n in ["a.doc.exe", "a.zip", "a.jpg", "a"] { XCTAssertFalse(BookFormats.accepted(name: n), n) }
        XCTAssertTrue(BookFormats.isPDF(name: "x.PDF"))
        XCTAssertFalse(BookFormats.isPDF(name: "x.epub"))
        XCTAssertFalse(BookFormats.tooBig(16 * 1024 * 1024))
        XCTAssertTrue(BookFormats.tooBig(16 * 1024 * 1024 + 1))
        XCTAssertEqual(BookFormats.title(fromFile: "/a/b/The_Time_Machine.epub"), "The Time Machine")
    }

    // ---------------------------------------------------------------- 信
    func testRequestCarriesTheBookAsk() throws {
        let r = ButlerRequest.book(id: "r1", ask: BookAsk(op: "pick", bid: "abc", chapters: [3, 4]), at: "2026-12-16T10:00:00Z", app: "0.7.81")
        XCTAssertEqual(r.ask, "book")
        let d = try JSONEncoder().encode(r)
        let o = try XCTUnwrap(try JSONSerialization.jsonObject(with: d) as? [String: Any])
        let b = try XCTUnwrap(o["book"] as? [String: Any])
        XCTAssertEqual(b["op"] as? String, "pick")
        XCTAssertEqual(b["bid"] as? String, "abc")
        XCTAssertEqual(b["chapters"] as? [Int], [3, 4])
        XCTAssertNil(b["name"])
        XCTAssertEqual(o["ask"] as? String, "book")
        // 老大管家不认 ask=book 时：别的字段一个不多（不带文字、图）
        XCTAssertNil(o["images"])
    }

    // ---------------------------------------------------------------- 回信
    func testStatusReply() throws {
        let json = """
        {"id":"r1","note":"","ok":true,"stage":"book","re":"r1","book":{"op":"open","bid":"b1","status":{"books":[
          {"bid":"b1","title":"The Time Machine","state":"working","note":"","skipped":["Contents"],"chapters":[
            {"n":1,"title":"I","words":900,"parts":1,"picked":true,"written":1,"voiced":1,"sent":1,"state":"done","usd":0.07},
            {"n":2,"title":"II","words":4200,"parts":3,"picked":true,"written":2,"voiced":1,"sent":0,"state":"working","usd":0.2},
            {"n":3,"title":"III","words":800,"parts":1,"picked":false,"written":0,"voiced":0,"sent":0,"state":"none","usd":0.05}]}]}}}
        """
        let r = try decode(json)
        XCTAssertEqual(r.stage, "book")
        let st = try XCTUnwrap(r.book?.status)
        let b = try XCTUnwrap(st.books.first)
        XCTAssertEqual(b.title, "The Time Machine")
        XCTAssertEqual(b.chapters.count, 3)
        XCTAssertEqual(b.chapters[1].line, .working(written: 2, voiced: 1, sent: 0, parts: 3))
        XCTAssertEqual(b.chapters[0].line, .done(parts: 1))
        XCTAssertEqual(b.chapters[2].line, .none)
        XCTAssertEqual(b.progress.sent, 1)
        XCTAssertEqual(b.progress.parts, 4)             // 只算挑了的章
        XCTAssertTrue(b.hasPicked)
        XCTAssertFalse(b.allDone)
        XCTAssertEqual(b.skipped, ["Contents"])
    }

    func testBadChapterDoesNotSpoilTheBook() throws {
        // 一章缺 n、一章的 title 是数字：缺字段的当没有，坏的一章跳过，整本目录还在
        let json = """
        {"id":"r1","note":"","ok":true,"stage":"book","book":{"op":"status","status":{"books":[
          {"bid":"b1","title":"T","chapters":[{"title":"no number"},{"n":2,"title":"fine","parts":0},{"n":"x"}]},
          {"title":"no id"},
          {"bid":"b2","title":"Second","chapters":[]}]}}}
        """
        let st = try XCTUnwrap(try decode(json).book?.status)
        XCTAssertEqual(st.books.map(\.bid), ["b1", "b2"])
        XCTAssertEqual(st.books[0].chapters.map(\.n), [2])
        XCTAssertEqual(st.books[0].chapters[0].parts, 1)       // 0 段也当 1 段
        XCTAssertEqual(st.books[0].state, "idle")
    }

    func testFailureReplyAndLocked() throws {
        let r = try decode(#"{"id":"r2","note":"","ok":false,"error":"这本加了锁，打不开","stage":"book","book":{"op":"open","why":"locked"}}"#)
        XCTAssertFalse(r.ok)
        XCTAssertEqual(r.book?.why, "locked")
        XCTAssertNil(r.book?.status)
        var up = BookUpload(id: "r2", name: "x.epub", file: "f", step: .waiting)
        up.apply(ok: r.ok, reply: r.book, error: r.error)
        XCTAssertEqual(up.step, .failed)
        XCTAssertTrue(up.locked)
        XCTAssertEqual(up.error, "这本加了锁，打不开")
    }

    func testOpenedUpload() throws {
        let r = try decode(#"{"id":"r3","note":"","ok":true,"stage":"book","book":{"op":"open","bid":"b9"}}"#)
        var up = BookUpload(id: "r3", name: "x.epub", file: "f", step: .waiting)
        up.apply(ok: r.ok, reply: r.book, error: r.error)
        XCTAssertEqual(up.step, .opened)
        XCTAssertEqual(up.bid, "b9")
        XCTAssertNil(up.error)
    }

    func testUploadQuiet() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let up = BookUpload(id: "a", name: "n", file: "f", step: .waiting, at: t0)
        XCTAssertFalse(up.isQuiet(now: t0.addingTimeInterval(60)))
        XCTAssertTrue(up.isQuiet(now: t0.addingTimeInterval(BookUpload.quiet + 1)))
        var reading = up; reading.step = .reading
        XCTAssertFalse(reading.isQuiet(now: t0.addingTimeInterval(9999)))
    }

    func testMailRoutesBookReplies() throws {
        let r = try decode(#"{"id":"","note":"","ok":true,"stage":"book","book":{"op":"status","status":{"books":[]}}}"#)
        // 大管家自己推来的进度（没有请求 id）也认出来
        XCTAssertEqual(MailAction.decide(.result(r), waiting: [:], dubbing: [:]), .book(r))
        // 请求 id 在等的，没有 stage 也认（老大管家不认识 ask=book 时回的信）
        let plain = try decode(#"{"id":"R7","note":"","ok":false,"error":"x"}"#)
        XCTAssertEqual(MailAction.decide(.result(plain), waiting: [:], dubbing: [:], books: ["R7"]), .book(plain))
    }

    // ---------------------------------------------------------------- 一章走到哪
    func testChapterLines() {
        func ch(_ state: String, picked: Bool = true) -> BookChapter { BookChapter(n: 1, title: "t", words: 100, parts: 2, picked: picked, state: state) }
        XCTAssertEqual(ch("none", picked: false).line, .none)
        XCTAssertEqual(ch("queued").line, .queued(parts: 2))
        XCTAssertEqual(ch("stuck").line, .stuck)
        XCTAssertEqual(ch("paused").line, .paused)
        XCTAssertEqual(ch("done").line, .done(parts: 2))
        XCTAssertFalse(ch("done").pickable)               // 写完的章再挑不重写
        XCTAssertTrue(ch("none", picked: false).pickable)
        XCTAssertTrue(ch("stuck").pickable)
    }

    // ---------------------------------------------------------------- 价钱
    func testCost() {
        let a = BookChapter(n: 1, title: "a", words: 4200, parts: 3, state: "none", usd: 0)
        let b = BookChapter(n: 2, title: "b", words: 900, parts: 1, state: "none", usd: 0.5)        // 大管家给的价钱优先
        let done = BookChapter(n: 3, title: "c", words: 900, parts: 1, picked: true, sent: 1, state: "done", usd: 0.9)
        let s = BookCost.sum([a, b, done])
        XCTAssertEqual(s.chapters, 2)                       // 写完的不算钱
        XCTAssertEqual(s.parts, 4)
        XCTAssertEqual(s.minutes, 28)
        XCTAssertEqual(s.usd, BookCost.estimate(words: 4200, parts: 3) + 0.5, accuracy: 0.0001)
        XCTAssertGreaterThan(BookCost.estimate(words: 4200, parts: 3), BookCost.estimate(words: 900, parts: 1))
        XCTAssertEqual(BookCost.dollars(0.0003), "0.01")
        XCTAssertEqual(BookCost.dollars(0.2), "0.20")
        XCTAssertEqual(BookCost.dollars(12.4), "12")
    }

    // ---------------------------------------------------------------- 听力里一本书一个组
    func testTagRoundTrip() throws {
        let tag = BookTag(id: "b1", title: "The Time Machine", chapter: 8, chapterTitle: "Explanation", part: 2, parts: 3)
        let back = try XCTUnwrap(BookTag.decode(tag.encoded()))
        XCTAssertEqual(back, tag)
        XCTAssertEqual(back.groupKey, "book:b1")
        XCTAssertNil(BookTag.decode(""))
        XCTAssertNil(BookTag.decode("not json"))
    }

    func testDeliveryCarriesTheTag() throws {
        let json = ##"{"v":1,"id":"d1","kind":"listen","text":"# T\nHello.","folder":"书","book":{"id":"b1","title":"The Time Machine","chapter":8,"chapter_title":"Explanation","part":1,"parts":3}}"##
        let d = try JSONDecoder().decode(ButlerDelivery.self, from: Data(json.utf8))
        XCTAssertEqual(d.book?.chapter, 8)
        XCTAssertEqual(d.book?.chapterTitle, "Explanation")
        XCTAssertEqual(d.folder, "书")
    }

    /// 大管家（pc-butler `books.Library.delivery`）真造出来的一封，一个字没改：手机认得出书的标、音频路径、每句表、嗓子
    func testDeliveryAsTheButlerBuildsIt() throws {
        let json = ##"{"v": 1, "id": "EEE6104D-4521-5F05-B8FE-D51DF5CF0D30", "kind": "listen", "title": "Workshop · Chapter 2 · Part 1（微软 Ava）", "text": "# Workshop · Chapter 2 · Part 1\n\nHello there.\n\n## 中文\n\n你好。", "folder": "书", "at": "2026-12-16T15:46:23+08:00", "audio": "附件/EEE6104D-听-1.mp3", "marks": [{"t": 0.0, "s": "Hello there."}, {"t": 1.5, "s": "你好。"}], "book": {"id": "f0b307b689e6", "title": "The Workshop Book", "chapter": 2, "chapter_title": "Chapter 2: The Harbour", "part": 1, "parts": 1}, "voice": {"engine": "edge", "name": "en-US-AvaMultilingualNeural", "label": "微软 Ava"}}"##
        let d = try JSONDecoder().decode(ButlerDelivery.self, from: Data(json.utf8))
        XCTAssertEqual(d.kind, "listen")
        XCTAssertEqual(d.folder, "书")
        XCTAssertEqual(d.audio, "附件/EEE6104D-听-1.mp3")
        XCTAssertEqual(d.marks?.count, 2)
        XCTAssertNotNil(UUID(uuidString: d.id))
        let tag = try XCTUnwrap(d.book)
        XCTAssertEqual(tag.groupKey, "book:f0b307b689e6")
        XCTAssertEqual(tag.chapter, 2)
        XCTAssertEqual(tag.part, 1)
        XCTAssertEqual(tag.chapterTitle, "Chapter 2: The Harbour")
        XCTAssertNotNil(ISOTime.date(try XCTUnwrap(d.at)))
    }

    func testGroupsAreOneBookEachInChapterAndPartOrder() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func tag(_ id: String, _ c: Int, _ p: Int) -> BookTag { BookTag(id: id, title: "Book \(id)", chapter: c, part: p, parts: 3) }
        // 故意乱着到：书 A 先到第 2 章第 1 段，再到第 1 章第 2 段、第 1 章第 1 段；书 B 一段；还有一条普通的
        let items: [(id: Int, at: Date, tag: BookTag?)] = [
            (1, t0, tag("A", 2, 1)), (2, t0.addingTimeInterval(10), tag("A", 1, 2)), (3, t0.addingTimeInterval(20), tag("A", 1, 1)),
            (4, t0.addingTimeInterval(30), tag("B", 1, 1)), (5, t0.addingTimeInterval(40), nil),
        ]
        let g = BookGroups.split(items)
        XCTAssertEqual(g.plain.map(\.id), [5])
        XCTAssertEqual(g.books.count, 2)
        XCTAssertEqual(g.books[0].book, "B")                     // 最新到的那本在上
        XCTAssertEqual(g.books[0].ids, [4])
        XCTAssertEqual(g.books[1].ids, [3, 2, 1])                // 第 1 章第 1 段、第 1 章第 2 段、第 2 章第 1 段
        XCTAssertEqual(g.books[1].title, "Book A")
        XCTAssertEqual(g.books[1].key, "book:A")
    }
}
