import XCTest
@testable import YiyeKit

/// 487：哪条算回过、哪张卡算了结
final class Reply487Tests: XCTestCase {
    private func card() -> CardBook {
        var b = CardBook()
        b.items["c1"] = CardEntry(card: "c1", title: "题", text: "", options: [CardOption(key: "A", label: "甲")], from: "", at: nil,
                                  picked: "", pickedAt: nil, delivered: false)
        return b
    }

    func testRepliedAndOldData() {
        let note = UUID()
        var b = ReplyBook.load(Data(#"{"items":{}}"#.utf8))
        XCTAssertFalse(b.replied(note))
        b.add(ReplyMsg(rid: "r1", key: note.uuidString, src: "todo", target: "t1", title: "题", text: "好", at: "2026-12-19T10:00:00+08:00"))
        XCTAssertTrue(b.replied(note))
        XCTAssertEqual(b.pendingMsgs.count, 1)
        b.receipt(rid: "r1", at: "2026-12-19T10:00:01+08:00")
        XCTAssertTrue(b.pendingMsgs.isEmpty)
        b.done(target: "t1", rid: "r1", text: "收到", at: nil)
        XCTAssertEqual(b.messages(note.uuidString).first?.done, "收到")
    }

    func testCardCloses() {
        var a = card()
        a.close(card: "c1", key: "A", at: nil)
        XCTAssertTrue(a.open.isEmpty)
        XCTAssertEqual(a.answered.first?.picked, "A")

        var b = card()
        b.close(card: "c1", key: "", at: nil)
        XCTAssertTrue(b.open.isEmpty)
        XCTAssertEqual(b.answered.first?.picked, "")
        XCTAssertTrue(b.pending.isEmpty)
    }
}
