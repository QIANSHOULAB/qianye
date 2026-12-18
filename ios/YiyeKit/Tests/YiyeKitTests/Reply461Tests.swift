import Foundation
import XCTest
@testable import YiyeKit

/// 461 汇报便签下面回话：哪一截算他写的；大管家换字时他那截留着；寄一回不重寄；回执、办完两封认得出
final class Reply461Tests: XCTestCase {
    let base = "# 周统计\n\n1. 回「全做」或数字"

    func testWhichPartIsHis() {
        func expect(_ current: String, _ text: String, _ edited: Bool, line: UInt = #line) {
            let m = ReplyText.mine(current, base: base)
            XCTAssertEqual(m.text, text, line: line)
            XCTAssertEqual(m.edited, edited, line: line)
        }
        expect(base, "", false)
        expect(base + "\n\n", "", false)
        expect(base + "\n\n全做\n", "全做", false)
        expect(base + "全做", "全做", false)
        expect("# 周统计\n\n1. 回数字\n\n全做", "# 周统计\n\n1. 回数字\n\n全做", true)
        XCTAssertEqual(ReplyText.padded(base, base: base), base + "\n\n")
        XCTAssertEqual(ReplyText.padded(base + "\n\n全做", base: base), base + "\n\n全做\n")
        XCTAssertTrue(ReplyText.sameButTail(base + "\n\n", base))
        XCTAssertFalse(ReplyText.sameButTail(base + "\n\n好", base))
    }

    func testNewLetterKeepsHisPart() {
        XCTAssertEqual(ReplyText.carry(base, old: base, new: "# 新"), "# 新")
        XCTAssertEqual(ReplyText.carry(base + "\n\n全做", old: base, new: "# 新"), "# 新\n\n全做")
        XCTAssertEqual(ReplyText.carry(base + "全做", old: base, new: "# 新"), "# 新\n\n全做")
        XCTAssertEqual(ReplyText.carry(base + "\n\n全做", old: base, new: base), base + "\n\n全做")
        // 他改过大管家那段：旧段里没有的行接在新段后面
        XCTAssertEqual(ReplyText.carry("# 周统计\n\n我只做 1\n\n快点", old: base, new: "# 新"), "# 新\n\n我只做 1\n快点")
    }

    func testTodoKeepsHisPart() {
        var b = TodoBook()
        let id = Todo.noteID("t")
        _ = b.receive(todo: "t", markdown: "# A\n\n1", now: nil)
        let typed = TodoNow(trashed: false, markdown: "# A\n\n1\n\n好")
        XCTAssertEqual(b.receive(todo: "t", markdown: "# A\n\n1", now: typed), .none("一样"))
        XCTAssertEqual(b.receive(todo: "t", markdown: "# A\n\n2", now: typed), .update(id, "# A\n\n2\n\n好"))
        XCTAssertEqual(b.base("t"), "# A\n\n2")
    }

    func testBoardKeepsOnlyWhenAsked() {
        var b = BoardBook()
        let id = Board.noteID("p")
        XCTAssertEqual(b.receive(board: "p", markdown: "# A", at: nil) { _ in nil }, .create(id, "# A"))
        XCTAssertEqual(b.board(of: id)?.text, "# A")
        let typed: (UUID) -> BoardNow? = { $0 == id ? BoardNow(trashed: false, markdown: "# A\n\n好") : nil }
        XCTAssertEqual(b.receive(board: "p", markdown: "# B", at: nil, keep: { _ in true }, look: typed), .update(id, "# B\n\n好"))
        var c = BoardBook()
        _ = c.receive(board: "p", markdown: "# A", at: nil) { _ in nil }
        XCTAssertEqual(c.receive(board: "p", markdown: "# B", at: nil, look: typed), .update(id, "# B"))
    }

    func testQueueOnceThenReceiptThenDone() {
        var b = ReplyBook()
        let n = UUID()
        XCTAssertFalse(b.queue(note: n, src: "todo", target: "t", title: "周", text: "", edited: false, rid: "r0"))
        XCTAssertEqual(b.status(n), .unanswered)
        XCTAssertTrue(b.queue(note: n, src: "todo", target: "t", title: "周", text: "全做", edited: false, rid: "r1"))
        XCTAssertFalse(b.queue(note: n, src: "todo", target: "t", title: "周", text: "全做", edited: false, rid: "r2"), "没改就不再寄")
        XCTAssertTrue(b.replied(n))
        XCTAssertEqual(b.status(n), .pending)
        XCTAssertEqual(b.pending.map(\.rid), ["r1"])
        b.receipt(rid: "r1", at: "2026-12-18T14:40:00+08:00")
        XCTAssertTrue(b.pending.isEmpty)
        XCTAssertEqual(b.status(n), .got("2026-12-18T14:40:00+08:00"))
        b.done(target: "t", rid: "r1", text: "排了 463", at: "a")
        b.done(target: "t", rid: "r1", text: "排了 464", at: "b")
        XCTAssertEqual(b.status(n), .done("排了 464", "b"))
        // 又写了新的：新的一回；旧那回的回话对不上
        XCTAssertTrue(b.queue(note: n, src: "todo", target: "t", title: "周", text: "全做，快点", edited: false, rid: "r3"))
        b.done(target: "t", rid: "r1", text: "旧的", at: nil)
        XCTAssertEqual(b.status(n), .pending)
        XCTAssertEqual(ReplyBook.load(b.data()), b)
    }

    func testOldWritingIsNotSent() {
        var b = ReplyBook()
        let n = UUID()
        b.baseline(note: n, src: "todo", target: "t", text: "早写的")
        XCTAssertFalse(b.replied(n))
        XCTAssertTrue(b.pending.isEmpty)
        XCTAssertFalse(b.queue(note: n, src: "todo", target: "t", title: "", text: "早写的", edited: false, rid: "r"))
        b.rebased(note: n, from: "早写的", to: "换过前面那段")
        XCTAssertFalse(b.queue(note: n, src: "todo", target: "t", title: "", text: "换过前面那段", edited: false, rid: "r"))
    }

    func testRequestShape() throws {
        let r = ButlerRequest.reply(id: "i", note: "t", src: "todo", title: "周", rid: "r", text: "全做", edited: false, at: "a", app: "0")
        let j = try XCTUnwrap(JSONSerialization.jsonObject(with: Butler.encoder().encode(r)) as? [String: Any])
        XCTAssertEqual(j["ask"] as? String, "reply")
        XCTAssertEqual(j["note"] as? String, "t")
        XCTAssertEqual(j["src"] as? String, "todo")
        XCTAssertEqual(j["title"] as? String, "周")
        XCTAssertEqual(j["rid"] as? String, "r")
        XCTAssertEqual(j["text"] as? String, "全做")
        XCTAssertEqual(j["edited"] as? Bool, false)
    }

    func testReceiptAndDoneLetters() throws {
        let ok = #"{"v":2,"kind":"result","id":"i","data":{"v":1,"id":"i","re":"i","ok":true,"stage":"reply","note":"t","rid":"r","text":"收到"}}"#
        guard case .replyReceipt(let r) = MailAction.decide(try MailEnvelope.decode(Data(ok.utf8)), waiting: [:], dubbing: [:]) else {
            return XCTFail("回执没认出来")
        }
        XCTAssertEqual(r.rid, "r")
        let done = #"{"v":2,"kind":"delivery","kind2":"reply-done","id":"d~1","data":{"v":1,"id":"d~1","kind":"reply-done","kind2":"reply-done","note":"t","src":"todo","rid":"r","text":"排了 463","at":"2026-12-18T14:50:00+08:00"}}"#
        guard case .replyDone(let d) = MailAction.decide(try MailEnvelope.decode(Data(done.utf8)), waiting: [:], dubbing: [:]) else {
            return XCTFail("办完那封没认出来")
        }
        XCTAssertEqual(d.note, "t")
        XCTAssertEqual(d.rid, "r")
        XCTAssertEqual(d.text, "排了 463")
    }
}
