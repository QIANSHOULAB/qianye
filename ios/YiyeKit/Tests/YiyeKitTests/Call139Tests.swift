import Foundation
import XCTest
@testable import YiyeKit

/// 139 打电话式：挂断词表、挂了放掉会话、60 秒没话自己挂（陪玩里不挂）。271：挂不挂听大管家的，连不上才用词表
final class Call139Tests: XCTestCase {
    // ---------------------------------------------------------------- 271 挂不挂听大脑的
    /// 连得上时说「好，挂了」：不在手机上挂，等大管家回 end 才挂
    func testReachableWaitsForEnd() {
        var judge = CallJudge()
        var line = CallLine(idleOn: false)
        line.connect(now: Date(), companion: false)
        XCTAssertFalse(judge.phoneFirst(seconds: 0.9), "默认照寄，手机不先认")
        judge.sent("q1", seconds: 0.9)                        // 他说「好，挂了」
        XCTAssertTrue(line.on, "寄出去了，还没挂")
        judge.reached("q1")                                   // 大管家取走了信
        XCTAssertFalse(judge.slow("q1"), "取走了：到点也不叫手机认")
        XCTAssertNil(judge.unsent("q1"))
        XCTAssertFalse(judge.reply("q1", stage: "ack"), "别的回信不挂")
        XCTAssertTrue(line.on)
        XCTAssertTrue(judge.reply("q1", stage: "end"), "回 end 才挂")
        let port = Port()
        line.hangUp(.butler, port: port)
        XCTAssertFalse(line.on)
        XCTAssertEqual(line.hungBy, .butler)
    }

    /// 信箱不通时：手机本地认挂断词挂，念那一句
    func testUnreachableHangsLocallyAndSaysSo() {
        var judge = CallJudge()
        judge.sent("q1", seconds: 0.9)
        XCTAssertEqual(judge.unsent("q1"), true, "短句：手机认一下")
        XCTAssertTrue(CallJudge.localHang("好，挂了"))
        XCTAssertTrue(CallJudge.localHang("不聊了"))
        XCTAssertFalse(CallJudge.localHang("把那个会话挂掉"))
        XCTAssertFalse(CallJudge.localHang(nil), "认不出来不挂")
        XCTAssertTrue(judge.tell(), "第一回念")
        XCTAssertFalse(judge.tell(), "同一回断线不念第二遍")
        XCTAssertEqual(Deep.saysLocal, "大管家连不上，先按老办法听")
        XCTAssertNotNil(VoiceLines.file(for: Deep.saysLocal), "这一句是晓晓录音")
        judge.sent("q2", seconds: 1)                          // 大脑回来了就切回去
        judge.reached("q2")
        XCTAssertTrue(judge.tell(), "再断一回重新念")
    }

    /// 寄出去了大管家一直没动静：短句才叫手机认；长句接着等
    func testSlowButlerOnlyShortSentences() {
        var judge = CallJudge()
        judge.sent("short", seconds: HangUp.maxSeconds)
        judge.sent("long", seconds: HangUp.maxSeconds + 1)
        XCTAssertTrue(judge.slow("short"))
        XCTAssertFalse(judge.slow("long"))
        XCTAssertTrue(judge.waiting("long"))
        XCTAssertFalse(judge.slow("没寄过"))
        XCTAssertEqual(judge.unsent("long"), false, "寄不出去的长句：不用认，只报")
    }

    /// 设置里关掉：回到老办法，短句先在手机上认
    func testSwitchBackToPhoneFirst() {
        var judge = CallJudge(brain: false)
        XCTAssertTrue(judge.phoneFirst(seconds: 1))
        XCTAssertFalse(judge.phoneFirst(seconds: HangUp.maxSeconds + 1))
        judge.sent("q1", seconds: 1)
        XCTAssertFalse(judge.waiting("q1"), "老办法不记账")
    }

    // ---------------------------------------------------------------- 139
    /// 20 句全挂（pc-butler handheld/selftest/deep139_test.py 同一张单子）
    let hang = ["挂掉", "挂了", "挂吧", "挂断", "拜拜", "再见", "bye", "Bye bye", "嗯挂了", "好拜拜", "那先挂了", "好，挂了", "行，挂吧",
                "嗯，再见", "先挂了啊", "那就这样，挂了", "好的拜拜", "OK bye", "那我先挂了", "嗯嗯，拜拜"]
    /// 带「挂」的别的话：10 句一句不挂
    let notHang = ["把那个会话挂掉", "挂个后台", "电脑挂了吗", "游戏又挂了", "他挂了我电话", "挂号怎么挂", "把衣服挂起来",
                   "挂掉的那个程序重启一下", "再见到他跟他说一声", "拜拜是什么意思"]

    func testHangWords() {
        for s in hang { XCTAssertTrue(HangUp.isHangUp(s), s) }
    }

    func testNotHangWords() {
        for s in notHang { XCTAssertFalse(HangUp.isHangUp(s), s) }
        for s in notHang { XCTAssertFalse(HangUp.endsCall(s), s) }
    }

    func testEndWordsHangUpInACall() {
        for s in ["不聊了", "结束", "退出", "好，不聊了", "那就这样", "嗯，结束吧"] { XCTAssertTrue(HangUp.endsCall(s), s) }
        for s in ["结束了吗", "怎么退出微信", "这个游戏不聊了吗"] { XCTAssertFalse(HangUp.endsCall(s), s) }
        XCTAssertFalse(HangUp.isHangUp("不聊了"))              // 陪玩深聊里「不聊了」不是挂断词（只退深聊）
    }

    final class Port: CallPort {
        var steps: [String] = []
        func beep(_ times: Int) { steps.append("beep\(times)") }
        func stopMic() { steps.append("mic") }
        func stopPlaying() { steps.append("play") }
        func releaseSession(notifyOthers: Bool) { steps.append(notifyOthers ? "release+notify" : "release") }
    }

    func testHangUpReleasesSession() {
        let port = Port()
        var line = CallLine(idleOn: true)
        let t0 = Date()
        line.connect(now: t0, companion: false)
        line.asked("q1")
        let left = line.hangUp(.words, port: port)
        XCTAssertEqual(port.steps, ["beep2", "mic", "play", "release+notify"])   // 嘟嘟两声、停话筒、停放、放掉会话叫别家接着放
        XCTAssertFalse(line.on)
        XCTAssertEqual(line.hungBy, .words)
        XCTAssertEqual(left, ["q1"])                         // 还在等的回答不扔
        XCTAssertTrue(line.hangUp(.words, port: port).isEmpty)   // 挂过了再挂：什么都不做
        XCTAssertEqual(port.steps.count, 4)
    }

    func testIdleHangsUpAfter60s() {
        var line = CallLine(idleOn: true)
        let t0 = Date()
        line.connect(now: t0, companion: false)
        line.answered(now: t0.addingTimeInterval(10))
        XCTAssertFalse(line.idleDue(now: t0.addingTimeInterval(69), busy: false))
        XCTAssertTrue(line.idleDue(now: t0.addingTimeInterval(70), busy: false))
        XCTAssertFalse(line.idleDue(now: t0.addingTimeInterval(200), busy: true))   // 在说、在放：不挂
        line.heard(now: t0.addingTimeInterval(65))
        XCTAssertFalse(line.idleDue(now: t0.addingTimeInterval(100), busy: false))   // 他又说话了：从头数
        XCTAssertTrue(line.idleDue(now: t0.addingTimeInterval(125), busy: false))
    }

    func testNoIdleInCompanionOrWhenOff() {
        var line = CallLine(idleOn: true)
        let t0 = Date()
        line.connect(now: t0, companion: true)
        XCTAssertFalse(line.idleDue(now: t0.addingTimeInterval(600), busy: false))  // 陪玩（打游戏）里不自动挂
        var off = CallLine(idleOn: false)
        off.connect(now: t0, companion: false)
        XCTAssertFalse(off.idleDue(now: t0.addingTimeInterval(600), busy: false))   // 锁屏喊不回来：自动挂先关着
    }

    func testCarryLine() {
        XCTAssertNil(CallLine.carryLine(titles: [], zh: true))
        XCTAssertEqual(CallLine.carryLine(titles: ["比特币为什么跌"], zh: true), "上回挂了以后答好了：「比特币为什么跌」，存在深聊里")
    }
}

final class Call139WavTests: XCTestCase {
    func testWavRoundTrip() {
        let s: [Float] = [0, 0.5, -0.5, 1, -1, 0.25]
        let back = Wav.decode(Wav.encode(s))
        XCTAssertEqual(back.count, s.count)
        for (a, b) in zip(s, back) { XCTAssertEqual(a, b, accuracy: 0.001) }
        XCTAssertTrue(Wav.decode(Data([1, 2, 3])).isEmpty)
    }
}
