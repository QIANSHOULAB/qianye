import Foundation
import XCTest
@testable import YiyeKit

/// 273 深聊任何时候都有声：收到「嗯」、想的时候每 20 秒「嘀」、出错「嘟嘟」+ 原因、断过再回信「连上了」。
/// 手机每秒 tick 一次，这里用假时钟一秒一秒走。
final class Beat273Tests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    /// 一秒一秒走到 to，收集声音和时刻
    private func run(_ b: inout DeepBeat, from: Int, to: Int, quiet: (Int) -> Bool = { _ in false }) -> [(Int, DeepBeat.Sound)] {
        var out: [(Int, DeepBeat.Sound)] = []
        guard from <= to else { return out }
        for s in from...to {
            for x in b.tick(at: at(TimeInterval(s)), quiet: quiet(s)) { out.append((s, x)) }
        }
        return out
    }

    /// 都是随 App 带的晓晓录音；跟大管家（pc-butler handheld/deep.py）写的原因一字不差
    func testLinesAreRecorded() {
        for l in DeepBeat.lines { XCTAssertNotNil(VoiceLines.file(for: l), l) }
        XCTAssertEqual(Deep.saysMm, "嗯")
        XCTAssertEqual(Deep.saysQuota, "大脑额度用完了，晚点再问")
        XCTAssertEqual(Deep.saysNotYou, "没认出是你的声音，再说一遍")
        XCTAssertEqual(Deep.saysThought, "想了 13 分钟没想出来")
        XCTAssertNotNil(VoiceLines.file(for: CompanionTrouble.misheard.words), "没听清，再说一遍")
    }

    /// 问一句：got（不出声）→ ack「嗯」→ 每 20 秒「嘀」→ 回答到了不再嘀
    func testAskMmTicksAnswer() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        XCTAssertEqual(b.reply("q", stage: "got", at: at(1)), [], "got 不出声")
        XCTAssertEqual(b.reply("q", stage: "ack", at: at(4)), [.mm], "判定在问它：马上嗯")
        let ticks = run(&b, from: 5, to: 70)
        XCTAssertEqual(ticks.map(\.0), [24, 44, 64], "嗯了以后每 20 秒一声嘀")
        XCTAssertTrue(ticks.allSatisfy { $0.1 == .tick })
        XCTAssertEqual(b.reply("q", stage: "answer", at: at(71)), [])
        XCTAssertTrue(run(&b, from: 72, to: 200).isEmpty, "回答到了：不嘀")
    }

    /// 他在说话、在放声音（quiet）：不嘀，安静下来马上补一声
    func testNoTickWhileQuiet() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        _ = b.reply("q", stage: "ack", at: at(2))
        let got = run(&b, from: 3, to: 40, quiet: { $0 < 30 })
        XCTAssertEqual(got.map(\.0), [30], "22 秒该嘀时他在说：说完（30 秒）才嘀")
    }

    /// 只有 got、之后一封都没有（284 起大管家每句都回，这是它卡住了）：got 后 12 秒「还在想」，只说一回
    func testGotOnlyStillOnce() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        _ = b.reply("q", stage: "got", at: at(2))
        let all = run(&b, from: 3, to: 900)
        XCTAssertEqual(all.map(\.0), [3, 14], "346：got 后 1 秒先嗯")
        XCTAssertEqual(all.map(\.1), [.mm, .still])
    }

    /// 寄出 10 秒没回执（284 按实测从 15 改 10）：嘟嘟 + 信箱不通；之后大管家回信了：先说「连上了」
    func testMailDownThenBack() {
        var b = DeepBeat()
        b.sent("q1", at: at(0))
        let got = run(&b, from: 1, to: 20)
        XCTAssertEqual(got.count, 1)
        XCTAssertEqual(got.first?.0, 10, "第 10 秒")
        XCTAssertEqual(got.first?.1, .trouble(words: Deep.saysMailDown, id: "q1"))
        XCTAssertTrue(b.broken)
        b.sent("q2", at: at(30))
        let next = run(&b, from: 31, to: 50)
        XCTAssertEqual(next.first?.1, .trouble(words: nil, id: "q2"), "一分钟内又不通：只嘟嘟，不再念一遍")
        b.sent("q3", at: at(100))
        XCTAssertEqual(b.reply("q3", stage: "got", at: at(101)), [.back], "连上了")
        XCTAssertFalse(b.broken)
        XCTAssertEqual(b.reply("q3", stage: "ack", at: at(103)), [.mm], "连上了只说一回")
    }

    /// 寄不出去（信箱 500、大管家不在）：当场嘟嘟 + 原因
    func testLostAtOnce() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        XCTAssertEqual(b.lost("q", words: CompanionTrouble.noMail.words, at: at(1)),
                       [.trouble(words: "信箱连不上", id: "q")])
        XCTAssertTrue(run(&b, from: 2, to: 30).isEmpty, "寄不出去的那句不再等回执")
        XCTAssertEqual(b.reply("x", stage: "got", at: at(40)), [.back])
    }

    /// 「嗯」了 15 分钟没回答：嘟嘟 + 想了 15 分钟没想出来，不再嘀
    func testSlowAnswer() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        _ = b.reply("q", stage: "ack", at: at(3))
        let all = run(&b, from: 4, to: 3 + 15 * 60 + 60)
        let troubles = all.filter { if case .trouble = $0.1 { return true } else { return false } }
        XCTAssertEqual(troubles.count, 1)
        XCTAssertEqual(troubles.first?.0, 3 + 15 * 60)
        XCTAssertEqual(troubles.first?.1, .trouble(words: Deep.saysSlow, id: "q"))
        XCTAssertFalse(all.contains { $0.0 > 3 + 15 * 60 && $0.1 == .tick }, "不等了：不再嘀")
        XCTAssertEqual(all.filter { $0.1 == .tick }.count, 44, "15 分钟里 44 声嘀（第 23 秒起每 20 秒）")
    }

    /// 大管家回 failed（额度、超时、声纹不过、没听清）：嘟嘟（原因是它写的字，跟着那封念），不再嘀
    func testFailedBeeps() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        _ = b.reply("q", stage: "ack", at: at(2))
        XCTAssertEqual(b.reply("q", stage: "failed", at: at(9)), [.trouble(words: nil, id: nil)])
        XCTAssertTrue(run(&b, from: 10, to: 100).isEmpty)
        var c = DeepBeat()
        c.sent("v", at: at(0))
        _ = c.reply("v", stage: "got", at: at(1))
        XCTAssertEqual(c.reply("v", stage: "failed", at: at(3)), [.trouble(words: nil, id: nil)], "没 ack 直接 failed（声纹、没听清）也嘟嘟")
    }

    /// 锁屏通话 20 分钟：开头问一句、答了；隔 12 分钟不说话（门冷不冷都一样）再问一句：嗯、嘀、回答，中间不出错
    func testTwentyMinuteCallWithTwelveMinuteGap() {
        var b = DeepBeat()
        var sounds: [(Int, DeepBeat.Sound)] = []
        b.sent("a", at: at(0))
        _ = b.reply("a", stage: "got", at: at(1))
        sounds.append((4, b.reply("a", stage: "ack", at: at(4)).first!))
        sounds += run(&b, from: 5, to: 60)
        _ = b.reply("a", stage: "answer", at: at(61))
        sounds += run(&b, from: 62, to: 61 + 12 * 60)               // 12 分钟一句没说
        let q2 = 61 + 12 * 60 + 1
        b.sent("b", at: at(TimeInterval(q2)))
        _ = b.reply("b", stage: "got", at: at(TimeInterval(q2 + 2)))   // 大管家那头门一直热着：2 秒回执
        sounds.append((q2 + 5, b.reply("b", stage: "ack", at: at(TimeInterval(q2 + 5))).first!))
        sounds += run(&b, from: q2 + 6, to: q2 + 95)
        _ = b.reply("b", stage: "answer", at: at(TimeInterval(q2 + 96)))
        sounds += run(&b, from: q2 + 97, to: 20 * 60)
        XCTAssertEqual(sounds.filter { $0.1 == .mm }.map(\.0), [4, q2 + 5], "两句都嗯")
        XCTAssertEqual(sounds.filter { $0.1 == .tick }.count, 2 + 4, "第一句想 57 秒嘀 2 声，第二句想 91 秒嘀 4 声")
        XCTAssertFalse(sounds.contains { if case .trouble = $0.1 { return true } else { return false } }, "一声嘟嘟都没有")
        XCTAssertFalse(sounds.contains { $0.0 > 61 && $0.0 <= 61 + 12 * 60 }, "那 12 分钟里一声不出")
    }

    func testClear() {
        var b = DeepBeat()
        b.sent("q", at: at(0))
        _ = b.lost("q", words: "x", at: at(1))
        b.clear()
        XCTAssertEqual(b, DeepBeat())
    }
}
