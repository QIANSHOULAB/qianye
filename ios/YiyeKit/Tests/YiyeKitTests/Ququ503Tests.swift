import Foundation
import XCTest
@testable import YiyeKit

/// 503 斗蛐蛐：信的字段名一个不差；牌面读得懂（坏一道不作废整份）；办完那封里的 card 是一整张卡、不跟答题卡撞；
/// 他说的一句从寄出到办完怎么走、什么时候补寄；划卡等牌面跟上才忘；名次只跟上一天比；几只挤在一起排得开
final class Ququ503Tests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func iso(_ s: Double) -> String { ISOTime.string(now.addingTimeInterval(s)) }

    private func json(_ env: MailEnvelope) throws -> [String: Any] {
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: try env.encoded()) as? [String: Any])
        return try XCTUnwrap(all["data"] as? [String: Any])
    }

    func testRequestFieldsAreExact() throws {
        let b = try json(.ququ(.board(id: "i", rev: "", at: "x", app: "y")))
        XCTAssertEqual(b["ask"] as? String, "ququ")
        XCTAssertEqual(b["do"] as? String, "board")
        XCTAssertEqual(b["rev"] as? String, "")
        XCTAssertNil(b["op"])
        let s = try json(.ququ(.say(id: "i", QuquSay(rid: "r", text: "面子", qid: "q1", asked: "x"), at: "x", app: "y")))
        XCTAssertEqual(s["do"] as? String, "say")
        XCTAssertEqual(s["rid"] as? String, "r")
        XCTAssertEqual(s["text"] as? String, "面子")
        XCTAssertEqual(s["qid"] as? String, "q1")
        XCTAssertNil(s["card"])
        let c = try json(.ququ(.card(id: "i", QuquCardOp(card: "face", on: false, gone: false), at: "x", app: "y")))
        XCTAssertEqual(c["id"] as? String, "i", "id 是请求号，卡的 id 在 card 里")
        XCTAssertEqual(c["card"] as? String, "face")
        XCTAssertEqual(c["on"] as? Bool, false)
        XCTAssertNil(c["gone"])
        let g = try json(.ququ(.card(id: "i", QuquCardOp(card: "face", on: false, gone: true), at: "x", app: "y")))
        XCTAssertEqual(g["gone"] as? Bool, true)
        XCTAssertNil(g["on"])
        let ok = try json(.request(.ququOK(id: "o", of: "letter1", at: "x", app: "y")))
        XCTAssertEqual(ok["ask"] as? String, "ququ-ok")
        XCTAssertEqual(ok["note"] as? String, "letter1")
        let ask = QuquAsk.board(id: "i", rev: "r", at: "x", app: "y")
        XCTAssertEqual(try MailEnvelope.decode(try MailEnvelope.ququ(ask).encoded()).ququ, ask)
    }

    let boardLetter = #"""
    {"v":2,"kind":"result","id":"i","data":{"v":1,"id":"i","re":"i","ok":true,"host":"desk","stage":"ququ","note":"",
     "ququ":{"do":"board","rev":"r9","same":false,"at":"2026-12-24T08:00:00+08:00","base":1000,"settled":3,"open":1,"next":"2027-01-05",
      "duel":{"a":{"name":"看好处的","win":2},"b":{"name":"信大词的","win":1},"tie":0},
      "players":[{"id":"dictator","name":"独裁者手册","short":"独","kind":"book","line":"椅子","weak":"栽","chips":1140,"sure":1085.4,"n":3,"eye":"up","house":"early","checked":false},
                 "坏的一只",
                 {"id":"song","name":"你","short":"你","kind":"you","line":"l","chips":980,"sure":1000,"n":0,"eye":"early","house":"early","checked":false,
                  "past":{"total":2,"dir":1,"time":0,"void":0,"items":[{"say":"萧条","year":1991,"due":"2000","dir":"no","time":"no","note":""}]}}],
      "questions":[{"id":"q1","title":"解除封锁？","how":"发文","topic":"美伊","due":"2027-03-31","price":64.4,"stale":false,
                    "path":[{"d":"2026-12-20","v":41},{"d":"2026-12-24","v":64}],
                    "table":[{"who":"特朗普","says":"彻底了结","wants":"油价","hurts":"h","will":"w"}],
                    "bets":[{"p":"song","v":30,"why":"新","at":"2026-12-24","price":64,"by":"song","cards":[{"id":"face","push":-8}]},
                            {"p":"song","v":36,"why":"旧","at":"2026-12-20","price":41},
                            {"p":"dictator","v":28,"why":"饷","at":"2026-12-20","price":41}],
                    "state":"open"},
                   {"title":"没有 id"},
                   {"id":"q0","title":"关门？","how":"h","topic":"美国","due":"2026-12-20","price":12,"stale":false,"path":[],"table":[],
                    "bets":[{"p":"dictator","v":15,"why":"w","at":"2026-11-20","price":38},{"p":"song","v":38,"why":"w","at":"2026-11-20","price":38}],"state":"no","done":"2026-12-20","note":"签了"}],
      "cards":[{"id":"face","name":"面子税","say":"拖","when":"w","push":"p","wrong":"x","from":"10-28","on":true,"used":2,"net":null,"state":"wait"},
               {"id":"tin","name":"空罐子","say":"响","when":"w","push":"p","wrong":"x","from":"10-29","on":true,"used":6,"net":-18,"state":"down"}]}}}
    """#

    private func board() throws -> QuquBoard {
        let env = try MailEnvelope.decode(Data(boardLetter.utf8))
        guard case .ququReply(let r) = MailAction.decide(env, waiting: [:], dubbing: [:]) else { XCTFail("没认出来"); throw MailError.gone }
        return try XCTUnwrap(r.ququ?.board)
    }

    func testBoardReads() throws {
        let b = try board()
        XCTAssertEqual(b.rev, "r9")
        XCTAssertEqual(b.players.map(\.id), ["dictator", "song"])
        XCTAssertEqual(b.players[0].sure, 1085)
        XCTAssertEqual(b.you?.id, "song")
        XCTAssertEqual(b.you?.past?.items.first?.year, "1991")
        XCTAssertEqual(b.live.map(\.id), ["q1"])
        XCTAssertEqual(b.judged.map(\.id), ["q0"])
        XCTAssertEqual(b.live[0].price, 64)
        XCTAssertEqual(b.live[0].latest(b.players).map(\.bet.v), [28, 30], "最新一注，照名次的先后")
        XCTAssertTrue(b.live[0].bets[0].bySong)
        let q0 = b.judged[0]
        XCTAssertEqual(q0.won(q0.bets[0]), true)
        XCTAssertNil(q0.won(q0.bets[1]), "跟盘口一样：不算赢也不算输")
        XCTAssertNil(b.cards[0].net)
        XCTAssertEqual(b.cards[1].net, -18)
        XCTAssertFalse(b.fresh)
        // 存在手机上再读回来，一模一样
        XCTAssertEqual(try JSONDecoder().decode(QuquBoard.self, from: try JSONEncoder().encode(b)), b)
    }

    func testSameAndOldButler() throws {
        let same = #"{"v":2,"kind":"result","id":"i","data":{"v":1,"id":"i","ok":true,"stage":"ququ","ququ":{"do":"board","rev":"r9","same":true}}}"#
        guard case .ququReply(let r) = MailAction.decide(try MailEnvelope.decode(Data(same.utf8)), waiting: [:], dubbing: [:]) else { return XCTFail() }
        XCTAssertNil(r.ququ?.board)
        XCTAssertEqual(r.ququ?.same, true)
        let old = #"{"v":2,"kind":"result","id":"i9","data":{"v":1,"id":"i9","ok":false,"error":"不认识这个 ask"}}"#
        guard case .ququReply = MailAction.decide(try MailEnvelope.decode(Data(old.utf8)), waiting: [:], dubbing: [:], ququs: ["i9"]) else { return XCTFail() }
    }

    func testDoneLetter() throws {
        let raw = #"""
        {"v":2,"kind":"delivery","kind2":"ququ","id":"d1","data":{"v":1,"id":"d1","kind":"ququ","kind2":"ququ","rid":"r","state":"done","note":"写成卡了",
         "card":{"id":"new","name":"新卡","say":"s","when":"w","push":"p","wrong":"x","from":"12-24","on":true,"used":0,"net":null,"state":"wait"},
         "bet":{"qid":"q1","v":22,"why":"改了"},"at":"2026-12-24T09:00:00+08:00"}}
        """#
        guard case .ququLetter(let d) = MailAction.decide(try MailEnvelope.decode(Data(raw.utf8)), waiting: [:], dubbing: [:]) else { return XCTFail() }
        XCTAssertEqual(d.card?.name, "新卡")
        var b = try board()
        b.put(try XCTUnwrap(d.card))
        b.put(try XCTUnwrap(d.bet), at: d.at)
        XCTAssertEqual(b.cards.first?.id, "new")
        XCTAssertEqual(b.live[0].bets(of: "song").map(\.v), [22, 30, 36])

        var l = QuquLog()
        l.say(" 面子 ", rid: "r", qid: nil, card: nil, at: iso(0))
        XCTAssertTrue(l.letter(d))
        XCTAssertFalse(l.letter(d), "重寄的那封不再改牌面")
        XCTAssertEqual(QuquLog.line(l.says[0], paired: true, deskOn: true), .note("写成卡了"))
        XCTAssertEqual(l.hanging(qid: nil, card: nil)?.rid, "r")
        l.seen(qid: nil, card: nil)
        XCTAssertNil(l.hanging(qid: nil, card: nil))
    }

    func testSayFlow() {
        var l = QuquLog()
        l.say("一条道理", rid: "r", qid: "q1", card: nil, at: iso(0))
        XCTAssertTrue(l.dueSays(now: now, deskOn: false).isEmpty, "只有电脑办得了：不在线就攒着")
        XCTAssertEqual(QuquLog.line(l.says[0], paired: true, deskOn: false), .deskOff)
        XCTAssertEqual(l.dueSays(now: now, deskOn: true).map(\.rid), ["r"])
        l.sent(say: "r", at: iso(0))
        XCTAssertTrue(l.dueSays(now: now.addingTimeInterval(100), deskOn: true).isEmpty)
        XCTAssertEqual(l.dueSays(now: now.addingTimeInterval(121), deskOn: true).count, 1)
        l.sent(say: "r", at: iso(121))
        XCTAssertEqual(QuquLog.line(l.says[0], paired: true, deskOn: true), .old, "寄了两回没声音：那头还没装好")
        XCTAssertTrue(l.dueSays(now: now.addingTimeInterval(400), deskOn: true).isEmpty, "之后十分钟一回")
        XCTAssertEqual(l.dueSays(now: now.addingTimeInterval(730), deskOn: true).count, 1)
        l.receipt("r")
        XCTAssertTrue(l.dueSays(now: now.addingTimeInterval(9999), deskOn: true).isEmpty)
        XCTAssertNil(QuquLog.line(l.says[0], paired: true, deskOn: true))
        l.letter(QuquLetter(id: "d", rid: "r", state: "failed", note: "", at: iso(500)))
        XCTAssertEqual(QuquLog.line(l.says[0], paired: true, deskOn: true), .failed)
        l.retry("r", newRid: "r2", at: iso(600))
        XCTAssertEqual(l.dueSays(now: now, deskOn: true).map(\.rid), ["r2"])
        XCTAssertEqual(QuquLog.load(l.data()), l)
    }

    func testCardOps() throws {
        var b = try board()
        var l = QuquLog()
        l.card("tin", on: false, gone: true)
        l.card("face", on: false)
        XCTAssertEqual(l.cards(b).map(\.id), ["face"])
        XCTAssertEqual(l.cards(b).first?.on, false, "牌面还没跟上也照他划的算")
        l.settle(b)
        XCTAssertEqual(l.ops.count, 2, "电脑没认之前不忘")
        l.acked(card: "tin"); l.acked(card: "face")
        l.settle(b)
        XCTAssertEqual(l.ops.count, 2, "认了，牌面还是旧的：接着照他划的算")
        b.cards.removeAll { $0.id == "tin" }
        b.cards[0].on = false
        l.settle(b)
        XCTAssertTrue(l.ops.isEmpty)
    }

    func testMovesCompareWithYesterday() {
        func make(_ day: String, _ chips: [String: Int]) -> QuquBoard {
            QuquBoard(at: day, duel: QuquDuel(a: QuquSide(name: "", win: 0), b: QuquSide(name: "", win: 0)),
                      players: chips.sorted { $0.value > $1.value }.map { QuquPlayer(id: $0.key, name: $0.key, short: "x", chips: $0.value) })
        }
        let d1 = make("2026-12-23T08:00", ["a": 1100, "b": 1000, "c": 900])
        let d2 = make("2026-12-24T08:00", ["a": 990, "b": 1000, "c": 900])
        let d2b = make("2026-12-24T20:00", ["a": 990, "b": 1000, "c": 995])
        var m = QuquMoves()
        m.update(old: nil, new: d1)
        XCTAssertEqual(m.move("a", in: d1), 0)
        m.update(old: d1, new: d2)
        XCTAssertEqual(m.move("b", in: d2), 1)
        XCTAssertEqual(m.move("a", in: d2), -1)
        m.update(old: d2, new: d2b)
        XCTAssertEqual(m.move("c", in: d2b), 1, "同一天第二份：还是跟昨天比")
    }

    func testBarSegments() {
        let up = QuquBar(chips: 1, sure: 0.6)
        XCTAssertEqual(up.solid, 0.6); XCTAssertEqual(up.soft, 0.6...1)
        let back = QuquBar(chips: 0.4, sure: 0.6)
        XCTAssertEqual(back.solid, 0.4); XCTAssertEqual(back.soft, 0.4...0.6)
        let cross = QuquBar(chips: -0.3, sure: 0.2)
        XCTAssertEqual(cross.solid, 0.2); XCTAssertEqual(cross.soft, -0.3...0)
    }

    func testSwarmNeverOverlaps() {
        let sets: [[Double]] = [[36, 28, 26, 33, 35, 22, 74, 38, 10], [50, 50, 50, 50, 50, 50, 50, 50, 50], [0, 0, 1, 2, 100, 100, 99], [5, 20, 35, 50, 65, 80, 95]]
        for vs in sets {
            let ts = vs.map { 26 + 341 * $0 / 100 }
            let s = QuquSwarm.place(ts, lo: 22, hi: 371, pitch: 44, lanes: 5, slack: 14)
            XCTAssertEqual(s.count, vs.count)
            for i in s.indices {
                XCTAssertTrue((21.99...371.01).contains(s[i].x))
                for j in s.indices where j < i && s[i].lane == s[j].lane { XCTAssertGreaterThanOrEqual(abs(s[i].x - s[j].x), 43.99) }
            }
        }
        let wide = QuquSwarm.place([50, 150, 250], lo: 0, hi: 300, pitch: 44, lanes: 5, slack: 14)
        XCTAssertEqual(wide, [QuquSpot(x: 50, lane: 0), QuquSpot(x: 150, lane: 0), QuquSpot(x: 250, lane: 0)], "分得开就都坐在线上，一点不挪")
        XCTAssertTrue(QuquSwarm.place([], lo: 0, hi: 1, pitch: 1, lanes: 1, slack: 0).isEmpty)
    }

    /// 真牌面（502 开场那份）：刚押完，差价先赔掉几个，还算没开打
    func testFreshSurvivesTheSpread() {
        func make(_ settled: Int, _ all: [(String, String, Int, Int)]) -> QuquBoard {
            QuquBoard(settled: settled, duel: QuquDuel(a: QuquSide(name: "", win: 0), b: QuquSide(name: "", win: 0)),
                      players: all.map { QuquPlayer(id: $0.0, name: $0.0, short: "x", kind: $0.1, chips: $0.2, sure: $0.3) })
        }
        let b = make(0, [("word", "control", 997, 1000), ("dictator", "book", 996, 1000), ("song", "you", 996, 1000), ("mises", "book", 996, 1000)])
        XCTAssertTrue(b.fresh)
        XCTAssertEqual(b.lineup.map(\.id), ["dictator", "mises", "song", "word"])
        XCTAssertFalse(make(0, [("a", "book", 1030, 1000)]).fresh, "盘口走开了：该排名次了")
        XCTAssertFalse(make(1, [("a", "book", 1000, 1000)]).fresh)
    }

    func testTitleSplitsTheClockOff() {
        let a = QuquTitle("新加坡时间1月1号下午1点前，俄罗斯和乌克兰的高级官员会不会直接或间接谈上一次？")
        XCTAssertEqual(a.when, "新加坡时间1月1号下午1点前")
        XCTAssertEqual(a.ask, "俄罗斯和乌克兰的高级官员会不会直接或间接谈上一次？")
        let b = QuquTitle("美联储1月会议（新加坡时间1月28号凌晨出结果）会不会维持利率不变？")
        XCTAssertEqual(b.when, "新加坡时间1月28号凌晨出结果")
        XCTAssertEqual(b.ask, "美联储1月会议会不会维持利率不变？")
        let c = QuquTitle("以色列和伊朗的停火，能不能一直守到新加坡时间1月1号凌晨4点半？")
        XCTAssertNil(c.when)
        XCTAssertEqual(c.ask, "以色列和伊朗的停火，能不能一直守到新加坡时间1月1号凌晨4点半？")
        XCTAssertEqual(QuquTitle("").ask, "")
    }

    func testDaysAndTrack() {
        XCTAssertNil(QuquDay.date("12-24"))
        let noon = QuquDay.date("2026-12-24")!
        XCTAssertEqual(QuquDay.left("2026-12-27", now: noon), 3)
        XCTAssertEqual(QuquDay.left("2026-12-24T23:59:00+08:00", now: noon), 0)
        let t = QuquTrack([QuquPoint(d: "2026-12-01", v: 40), QuquPoint(d: "2026-12-11", v: 60)])
        XCTAssertEqual(t.x("2026-12-06"), 0.5, accuracy: 0.02)
        XCTAssertEqual(t.x("2026-11-01"), 0)
        XCTAssertEqual(QuquTrack([QuquPoint(d: "", v: 40)]).line.count, 1)
    }
}
