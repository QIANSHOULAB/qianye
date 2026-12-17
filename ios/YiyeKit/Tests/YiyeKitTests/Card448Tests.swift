import XCTest
@testable import YiyeKit

/// 448 汇报页的纯逻辑：答题卡的解码和状态、哪些便签算汇报
final class Card448Tests: XCTestCase {
    private func letter(_ json: String) throws -> ButlerDelivery {
        try JSONDecoder().decode(ButlerDelivery.self, from: Data(json.utf8))
    }

    private func card(at: String = "2026-12-17T19:44:00+08:00", title: String = "发哪个？") throws -> ButlerDelivery {
        try letter("""
        {"v":1,"id":"L-\(at)","kind":"card","kind2":"card","card":"1220-01","title":"\(title)","text":"背景",
         "options":[{"key":"A","label":"先发","note":"快"},{"key":"B","label":"后发"}],"from":"周评 12-20","at":"\(at)"}
        """)
    }

    private func done(key: String, at: String) throws -> ButlerDelivery {
        try letter("""
        {"v":1,"id":"D-\(at)","kind":"card-done","kind2":"card-done","card":"1220-01","key":"\(key)","at":"\(at)"}
        """)
    }

    func testArrivesUpdatesAndAnswers() throws {
        var book = CardBook()
        XCTAssertEqual(book.receive(try card()), .new)
        XCTAssertEqual(book.receive(try card(at: "2026-12-17T20:00:00+08:00", title: "改了字")), .updated)
        XCTAssertEqual(book.open.map(\.title), ["改了字"])
        XCTAssertFalse(book.pick(card: "1220-01", key: "C", at: "x"))
        XCTAssertTrue(book.pick(card: "1220-01", key: "B", at: "2026-12-17T20:01:00+08:00"))
        XCTAssertFalse(book.pick(card: "1220-01", key: "A", at: "x"), "寄出去以后不能改")
        XCTAssertEqual(book.pending.map(\.card), ["1220-01"])
        XCTAssertEqual(book.receive(try card(at: "2026-12-17T21:00:00+08:00")), .ignored, "答过的不动")
        book.confirmed(card: "1220-01")
        XCTAssertTrue(book.pending.isEmpty)
        XCTAssertEqual(book.answered.first?.pickedLabel, "后发")
        XCTAssertEqual(CardBook.load(book.data()), book)
    }

    func testWithdrawn() throws {
        var book = CardBook()
        _ = book.receive(try card())
        XCTAssertEqual(book.receive(try done(key: "", at: "2026-12-17T20:00:00+08:00")), .removed)
        XCTAssertEqual(book.receive(try card()), .ignored, "撤了以后才到的旧信不复活")
        XCTAssertTrue(book.open.isEmpty)

        var other = CardBook()
        _ = other.receive(try card())
        XCTAssertEqual(other.receive(try done(key: "A", at: "2026-12-17T20:00:00+08:00")), .updated)
        XCTAssertEqual(other.answered.map(\.picked), ["A"])
        XCTAssertTrue(other.pending.isEmpty)
    }

    func testMailAndRequests() throws {
        let env = MailEnvelope.delivery(try card())
        guard case .card = MailAction.decide(env, waiting: [:], dubbing: [:]) else { return XCTFail("卡没认出来") }
        let reply = try JSONDecoder().decode(ButlerResult.self, from: Data("""
        {"v":1,"id":"r1","re":"r1","note":"1220-01","ok":true,"stage":"card","card":"1220-01","key":"A","text":"记下了：A"}
        """.utf8))
        guard case .cardReply(let r) = MailAction.decide(.result(reply), waiting: [:], dubbing: [:]) else { return XCTFail("回话没认出来") }
        XCTAssertEqual(r.card, "1220-01")
        let q = ButlerRequest.cardAnswer(id: "q", card: "1220-01", key: "A", at: "now", app: "0.7.90")
        XCTAssertEqual(q.ask, "card-answer")
        XCTAssertEqual(q.note, "1220-01")
        XCTAssertEqual(q.text, "A")
    }

    func testWhatCountsAsReport() {
        XCTAssertTrue(ReportRule.hidden(folder: "进展", flagged: false))
        XCTAssertTrue(ReportRule.hidden(folder: "流程周评", flagged: false))
        XCTAssertTrue(ReportRule.hidden(folder: Todo.folder, flagged: false))
        XCTAssertTrue(ReportRule.hidden(folder: "游戏", flagged: true))
        XCTAssertFalse(ReportRule.hidden(folder: "游戏", flagged: false))
        XCTAssertFalse(ReportRule.hidden(folder: nil, flagged: false))
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(ReportRule.isOlder(now.addingTimeInterval(-6 * 86_400), now: now))
        XCTAssertTrue(ReportRule.isOlder(now.addingTimeInterval(-8 * 86_400), now: now))
        XCTAssertEqual(ReportRule.stamp(Date(timeIntervalSince1970: 0), timeZone: TimeZone(identifier: "UTC")!), "01-01 00:00")
    }
}
