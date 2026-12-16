import XCTest
@testable import YiyeKit

/// 426：点一下说话——什么时候算说完、字怎么挑
final class TapTalk426Tests: XCTestCase {
    /// 一秒一秒喂：文字表 [(第几秒, 那时的全部字)]，回第一次不是 keep 的是第几秒、什么
    private func run(_ script: [(Double, String)], until: Double = 100) -> (Double, TapTalkClock.Verdict)? {
        var c = TapTalkClock(at: 0)
        var text = ""
        var i = 0
        var t = 0.0
        while t <= until {
            while i < script.count, script[i].0 <= t { text = script[i].1; i += 1 }
            let v = c.tick(text: text, now: t)
            if v != .keep { return (t, v) }
            t += 0.25
        }
        return nil
    }

    func testStopsThreeSecondsAfterLastWord() {
        let r = run([(1, "你"), (2, "你好"), (3.5, "你好帮我")])
        XCTAssertEqual(r?.1, .spoke)
        XCTAssertEqual(r?.0 ?? 0, 6.5, accuracy: 0.3)            // 3.5 + 3
    }

    func testShortPauseDoesNotStop() {
        // 停 2.5 秒又说：不停
        let r = run([(1, "我想"), (3.5, "我想问一下"), (5, "我想问一下今天")])
        XCTAssertEqual(r?.0 ?? 0, 8, accuracy: 0.3)              // 5 + 3，不是 4 那里停的
    }

    func testNoiseWithoutWordsStillStopsAfterSpeech() {
        // 背景一直响但字不再冒：音量不管，3 秒照停
        let r = run([(1, "好了"), (1.5, "好了就这样")])
        XCTAssertEqual(r?.1, .spoke)
        XCTAssertEqual(r?.0 ?? 0, 4.5, accuracy: 0.3)
    }

    func testNothingSaidGivesUpAtEightSeconds() {
        let r = run([])
        XCTAssertEqual(r?.1, .nothing)
        XCTAssertEqual(r?.0 ?? 0, 8, accuracy: 0.3)
    }

    func testSpacesOnlyIsNothing() {
        let r = run([(1, "  ")])
        XCTAssertEqual(r?.1, .nothing)
    }

    func testSixtySecondsCap() {
        // 一直有新字：到 60 秒收
        var script: [(Double, String)] = []
        var s = ""
        for k in 1...70 { s += "字"; script.append((Double(k), s)) }
        let r = run(script)
        XCTAssertEqual(r?.1, .tooLong)
        XCTAssertEqual(r?.0 ?? 0, 60, accuracy: 0.3)
    }

    func testWordsRevisedCountAsNewWords() {
        // 认字改口（「你号」→「你好」）也算还在说
        let r = run([(1, "你号"), (3.5, "你好")])
        XCTAssertEqual(r?.0 ?? 0, 6.5, accuracy: 0.3)
    }

    func testPickPrefersButlerThenPhone() {
        XCTAssertEqual(TapTalkText.pick(butler: "大管家认的", phone: "手机认的"), "大管家认的")
        XCTAssertEqual(TapTalkText.pick(butler: nil, phone: "手机认的"), "手机认的")      // 大管家不在线
        XCTAssertEqual(TapTalkText.pick(butler: "  ", phone: "手机认的"), "手机认的")     // 它没认出来
        XCTAssertNil(TapTalkText.pick(butler: nil, phone: " "))                           // 两边都没字：不发
        XCTAssertNil(TapTalkText.pick(butler: "", phone: ""))
    }

    func testJoinKeepsWhatWasAlreadyTyped() {
        XCTAssertEqual(TapTalkText.joined("", "你好"), "你好")
        XCTAssertEqual(TapTalkText.joined("先看这个", "再看那个"), "先看这个 再看那个")
    }
}
