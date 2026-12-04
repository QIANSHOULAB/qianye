import Foundation
import XCTest
@testable import YiyeKit

/// 284 深聊每句都回（Song 12-01 07:53「我跟他搭话……他不搭理我」）：手机这头的两个钟。大管家每句都回一封出声的信（say / ack /
/// failed ……）；寄出 10 秒没回执 = 断了（嘟嘟 + 信箱不通），got 之后 12 秒还没出声 =「还在想」（一句一回）。
/// 「假装」四样：前台慢、深脑子慢、信箱断、认不出字，手机都出声。假时钟一秒一秒走。
final class Beat284Tests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    private func run(_ b: inout DeepBeat, from: Int, to: Int, quiet: (Int) -> Bool = { _ in false }) -> [(Int, DeepBeat.Sound)] {
        var out: [(Int, DeepBeat.Sound)] = []
        guard from <= to else { return out }
        for s in from...to {
            for x in b.tick(at: at(TimeInterval(s)), quiet: quiet(s)) { out.append((s, x)) }
        }
        return out
    }

    func testLines() {
        XCTAssertEqual(Deep.saysStill, "还在想")
        XCTAssertTrue(DeepBeat.lines.contains(Deep.saysStill))
        XCTAssertNotNil(VoiceLines.file(for: Deep.saysStill), "还在想 带晓晓录音")
        XCTAssertEqual(DeepBeat.gotWait, 10)
        XCTAssertEqual(DeepBeat.replyWait, 12)
    }

    /// 平常：got 1 秒、前台的一句（say）4 秒到：什么钟都不响
    func testSayInTimeNothingElse() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        _ = b.reply("q", stage: "got", at: at(1))
        XCTAssertEqual(run(&b, from: 2, to: 3).map(\.1), [.mm], "346：got 后 1 秒还没出声先嗯，只嗯一回")
        XCTAssertEqual(b.reply("q", stage: "say", at: at(4)), [], "say 本身由 App 念，这里不加声")
        XCTAssertTrue(run(&b, from: 5, to: 600).isEmpty, "说完就完，不嘀、不还在想")
    }

    /// 假装前台慢（冷起来 19 秒）：got 后 12 秒「还在想」，之后 say 到了照念，不再响
    func testFrontSlow() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        _ = b.reply("q", stage: "got", at: at(1))
        let s1 = run(&b, from: 2, to: 19)
        XCTAssertEqual(s1.map(\.0), [2, 13])
        XCTAssertEqual(s1.map(\.1), [.mm, .still])
        XCTAssertEqual(b.reply("q", stage: "say", at: at(20)), [])
        XCTAssertTrue(run(&b, from: 21, to: 300).isEmpty)
    }

    /// 假装深脑子慢：应声（ack）之后不再「还在想」，归 273 的嘀管；15 分钟没回答嘟嘟 + 原因
    func testDeepSlow() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        _ = b.reply("q", stage: "got", at: at(1))
        XCTAssertEqual(b.reply("q", stage: "ack", at: at(5)), [.mm])
        let all = run(&b, from: 6, to: 5 + 15 * 60 + 10)
        XCTAssertFalse(all.contains { $0.1 == .still }, "嗯过了不说还在想")
        XCTAssertEqual(all.first?.1, .tick)
        XCTAssertEqual(all.last?.1, .trouble(words: Deep.saysSlow, id: "q"))
    }

    /// 假装信箱断：寄出去 10 秒没回执，嘟嘟 + 信箱不通（不会再说还在想）
    func testMailDown() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        let all = run(&b, from: 1, to: 60)
        XCTAssertEqual(all.map(\.0), [10])
        XCTAssertEqual(all.first?.1, .trouble(words: Deep.saysMailDown, id: "q"))
    }

    /// 假装认不出字：got 之后 failed（「没听清，再说一遍」）：嘟嘟，钟都停
    func testCantHear() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        _ = b.reply("q", stage: "got", at: at(1))
        XCTAssertEqual(b.reply("q", stage: "failed", at: at(3)), [.trouble(words: nil, id: nil)])
        XCTAssertTrue(run(&b, from: 4, to: 120).isEmpty)
    }

    /// 他连说三句，前台一句一句回：哪句没出声就那句「还在想」，别的不响
    func testThreeInARow() {
        var b = DeepBeat()
        for (i, id) in ["a", "b", "c"].enumerated() {
            b.sent(id, at: at(TimeInterval(i * 2)))
            _ = b.reply(id, stage: "got", at: at(TimeInterval(i * 2 + 1)))
        }
        _ = b.reply("a", stage: "say", at: at(5))
        _ = b.reply("c", stage: "say", at: at(9))
        let all = run(&b, from: 6, to: 40)
        XCTAssertEqual(all.map(\.0), [6, 15], "b、c 同时到点只嗯一声；b 在第 3 秒 got，第 15 秒还没出声")
        XCTAssertEqual(all.map(\.1), [.mm, .still])
    }

    /// 挂断（清账）后一切不响
    func testClearStopsClocks() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        _ = b.reply("q", stage: "got", at: at(1))
        b.clear()
        XCTAssertTrue(run(&b, from: 2, to: 60).isEmpty)
    }
}
