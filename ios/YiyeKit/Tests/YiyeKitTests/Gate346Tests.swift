import Foundation
import XCTest
@testable import YiyeKit

/// 346 深聊半天不反应（Song 12-04 07:55）：他说完「听我说话都想半天」，周围吵起来（-25 dB 上下，开口前底噪 -45），
/// 旧切法一直当他还在说，录满 60 秒才寄。说话时底噪也跟着走（followMs）以后，背景一直响就判说完；真说话不切断。
final class Gate346Tests: XCTestCase {
    private let ms: Double = 50

    private func deepGate(follow: Bool) -> VoiceGate {
        var g = VoiceGate()
        g.endSilenceMs = Deep.endSilenceMs
        g.maxMs = Deep.maxSeconds * 1000
        g.followMs = follow ? Deep.followMs : 0
        return g
    }

    /// 喂一串分贝，返回 (开口在第几秒, 说完在第几秒)
    private func feed(_ g: inout VoiceGate, _ dbs: [Double]) -> (start: Double?, end: Double?, capped: Bool) {
        var start: Double?
        for (i, db) in dbs.enumerated() {
            let t = Double(i + 1) * ms / 1000
            switch g.feed(db: db, ms: ms) {
            case .start?: start = t
            case .end(let s)?: return (start, t, s * 1000 >= g.maxMs - ms)
            case .tooShort?: return (start, t, false)
            case nil: break
            }
        }
        return (start, nil, false)
    }

    private func chunks(_ seconds: Double, _ db: (Int) -> Double) -> [Double] {
        (0..<Int(seconds * 1000 / ms)).map(db)
    }

    /// 字和字缝：说话 -14、字缝掉到 -30（250 毫秒一字、一字一缝）
    private func talk(_ seconds: Double, loud: Double = -14, gap: Double = -30) -> [Double] {
        chunks(seconds) { ($0 / 5) % 2 == 0 ? loud : gap }
    }

    /// 今早那样：底噪 -45，说 4 秒，背景吵起来 -25 一直响
    private var thisMorning: [Double] {
        chunks(3) { _ in -45 } + talk(4) + chunks(70) { -25 + Double(($0 * 7) % 5) - 2 }
    }

    func testOldGateHoldsTillSixty() {
        var g = deepGate(follow: false)
        let r = feed(&g, thisMorning)
        XCTAssertNotNil(r.start)
        XCTAssertEqual(r.end ?? 0, 3.15 + 60, accuracy: 0.2, "旧切法录满 60 秒")
    }

    func testFollowCutsInNoise() {
        var g = deepGate(follow: true)
        let r = feed(&g, thisMorning)
        XCTAssertNotNil(r.end)
        XCTAssertLessThan(r.end!, 3 + 4 + 5 + 1.5 + 0.5, "开口 5 秒后跟上背景，再静 1.5 秒算说完")
        XCTAssertFalse(r.capped)
    }

    /// 长问题：说 40 秒（字缝掉到背景），背景 -30 在他开口 1 秒后响起：一句不断
    func testLongTalkInNoiseNotCut() {
        var g = deepGate(follow: true)
        let dbs = chunks(2) { _ in -45 } + talk(1) + talk(40, loud: -18, gap: -29) + chunks(5) { _ in -30 }
        let r = feed(&g, dbs)
        XCTAssertNotNil(r.end)
        XCTAssertGreaterThan(r.end!, 2 + 41, "说完以后才切")
    }

    /// 安静屋里照旧：说完停 1.5 秒就切，跟以前一样
    func testQuietRoomSameAsBefore() {
        let dbs = chunks(2) { _ in -50 } + talk(12, gap: -48) + chunks(3) { _ in -50 }
        var a = deepGate(follow: false)
        var b = deepGate(follow: true)
        XCTAssertEqual(feed(&a, dbs).end, feed(&b, dbs).end)
    }

    /// 陪玩不跟（followMs 默认 0）
    func testCompanionUnchanged() {
        XCTAssertEqual(VoiceGate().followMs, 0)
        XCTAssertEqual(Deep.followMs, 5_000)
    }

    /// 346：got 之后 0.3 秒还没出声，先嗯一声；回答先到的不嗯
    func testMmAfterGot() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var b = DeepBeat()
        b.sent("q", at: t0)
        _ = b.reply("q", stage: "got", at: t0.addingTimeInterval(0.8))
        XCTAssertEqual(DeepBeat.mmWait, 0.3)
        XCTAssertEqual(b.tick(at: t0.addingTimeInterval(0.9), quiet: false), [])
        XCTAssertEqual(b.tick(at: t0.addingTimeInterval(1.15), quiet: false), [.mm])
        XCTAssertEqual(b.tick(at: t0.addingTimeInterval(2.9), quiet: false), [], "一句只嗯一回")

        var c = DeepBeat()
        c.sent("q", at: t0)
        _ = c.reply("q", stage: "got", at: t0.addingTimeInterval(0.8))
        _ = c.reply("q", stage: "say", at: t0.addingTimeInterval(1.0))
        XCTAssertEqual(c.tick(at: t0.addingTimeInterval(1.15), quiet: false), [], "回答先到了：不嗯")

        var d = DeepBeat()
        d.sent("q", at: t0)
        _ = d.reply("q", stage: "got", at: t0.addingTimeInterval(0.8))
        XCTAssertEqual(d.tick(at: t0.addingTimeInterval(1.15), quiet: true), [], "他又开口了：不嗯")
        XCTAssertEqual(d.tick(at: t0.addingTimeInterval(2.85), quiet: false), [], "过了点就不补")
    }
}
