import XCTest
@testable import YiyeKit

/// 403 翻译页第二轮：翻成哪种话、连拍排队、程序照片的小标签、中英两路听写
final class Trans403Tests: XCTestCase {
    private func measure(_ s: String, _ size: Double) -> Double { s.reduce(0) { $0 + ($1.isASCII ? 0.55 : 1) } * size }

    // ---------------------------------------------------------------- 翻成哪种话
    func testTongue() {
        XCTAssertEqual(TransTongue.name("id", zh: true), "印尼语")
        XCTAssertEqual(TransTongue.name("in", zh: true), "印尼语")
        XCTAssertEqual(TransTongue.name("ja-JP", zh: false), "Japanese")
        XCTAssertFalse(TransTongue.name("fr", zh: true).isEmpty)                     // 不在单子上的：系统的叫法
        XCTAssertEqual(Set(TransTongue.choices.map { TransTongue.name($0, zh: true) }).count, TransTongue.choices.count)
        XCTAssertTrue(TransTongue.same("zh-CN", "zh-Hans"))
        XCTAssertFalse(TransTongue.same("en", "id"))
        XCTAssertNil(TransTongue.code("auto"))
        XCTAssertNil(TransTongue.code(""))
        XCTAssertNil(TransTongue.code("翻成日文"))
        XCTAssertNil(TransTongue.code("Japanese"))
        XCTAssertEqual(TransTongue.code(" ja "), "ja")
        XCTAssertEqual(TransTongue.code("zh"), "zh-Hans")
        XCTAssertEqual(TransTongue.code("en-US"), "en-US")
    }

    /// 没指定语言、大脑又够不着，系统翻译照这个走：通篇中文才翻英文，中英混的翻中文
    func testPhotoDirection() {
        XCTAssertEqual(TransText.target(lines: ["三号机换刀了", "先做首件再量产", "5 号机"]), "en")
        XCTAssertEqual(TransText.target(lines: ["安全须知", "Wear safety glasses at all times", "漏油马上说"]), "zh-Hans")
        XCTAssertEqual(TransText.target(lines: ["DILARANG MEROKOK DI SINI"]), "zh-Hans")
        XCTAssertEqual(TransText.target(lines: ["123", "T5"]), "zh-Hans")
        XCTAssertEqual(TransText.target(lines: []), "zh-Hans")
    }

    func testAnswerCarriesTarget() throws {
        let r = try TransReply.parse(Data(#"{"text":"Pahatnya sudah diganti.","target":"id"}"#.utf8))
        XCTAssertEqual(r.target, "id")
        XCTAssertNil(try TransReply.parse(Data(#"{"text":"ok"}"#.utf8)).target)
        XCTAssertNil(try TransReply.parse(Data(#"{"text":"ok","target":"auto"}"#.utf8)).target)
        XCTAssertNil(try TransReply.parse(Data(#"{"text":"ok","target":7}"#.utf8)).target)
        let letter = try JSONDecoder().decode(ButlerResult.self, from: Data(#"{"v":1,"id":"F","note":"","ok":true,"text":"ok","stage":"fanyi","target":"ja"}"#.utf8))
        XCTAssertEqual(try letter.translation().target, "ja")
        let old = try JSONDecoder().decode(ButlerResult.self, from: Data(#"{"v":1,"id":"F","note":"","ok":true,"text":"ok","stage":"fanyi"}"#.utf8))
        XCTAssertNil(try old.translation().target)
    }

    /// 「→ 印尼语」只在跟平时不一样的时候写
    func testOnlyUnusualTongueIsShown() {
        func e(_ source: String, _ target: String) -> TransEntry {
            TransEntry(at: Date(), mode: .text, target: target, source: source, reply: TransReply(text: "x"), by: .api)
        }
        XCTAssertEqual(e("三号机的刀换好了，翻成印尼语", "id").tongue, "id")
        XCTAssertNil(e("三号机的刀换好了", "en").tongue)
        XCTAssertNil(e("Please check the coolant level", "zh-Hans").tongue)
        XCTAssertEqual(e("Please check the coolant level 翻成日文", "ja").tongue, "ja")
        XCTAssertNil(e("三号机的刀换好了", "auto").tongue)
    }

    // ---------------------------------------------------------------- 照片的回信
    func testCncAnswerNeedsNoText() throws {
        let r = try TransReply.parse(Data(#"{"cnc":[{"tool":"T5 端铣刀 12mm","what":"粗铣外形","why":"12MM EM ROUGH OD"},{"tool":"T8 钻头 8.5mm","what":"钻孔"}],"blocks":[{"i":3,"zh":"端铣刀·外形"},{"i":9,"zh":"钻头·孔"}]}"#.utf8), photo: true)
        XCTAssertEqual(r.text, "T5 端铣刀 12mm：粗铣外形\nT8 钻头 8.5mm：钻孔")
        XCTAssertTrue(r.tagged)
        XCTAssertEqual(r.tool(line: 9, text: "随便")?.what, "钻孔")                     // 标签跟刀一个顺序
        XCTAssertEqual(r.tool(line: 5, text: "T0505 (RGH OD)")?.what, "粗铣外形")         // 没标签的行按刀号找
        XCTAssertNil(r.tool(line: 6, text: "G1 X20. F200"))
        // 0.7.74 翻的：一行不落都有，照原样整行盖
        let old = TransReply(text: "x", blocks: (0..<9).map { TransZh(i: $0, zh: "行\($0)") }, cnc: [TransTool(tool: "T5", what: "粗铣外形")])
        XCTAssertFalse(old.tagged)
        XCTAssertFalse(TransReply(text: "x", blocks: [TransZh(i: 0, zh: "急停")]).tagged)
    }

    /// 没有要翻的：照片上看过了说「没有」，跟「回了句空话」分开
    func testNothingToTranslate() {
        let s = Data(#"{"target":"zh-Hans","blocks":[],"terms":[]}"#.utf8)
        XCTAssertThrowsError(try TransReply.parse(s, photo: true)) { XCTAssertEqual($0 as? TransError, .plain) }
        XCTAssertThrowsError(try TransReply.parse(s)) { XCTAssertEqual($0 as? TransError, .empty) }
        XCTAssertThrowsError(try TransReply.parse(Data("{}".utf8), photo: true)) { XCTAssertEqual($0 as? TransError, .empty) }
    }

    @MainActor func testPlainStopsTheRoads() async {
        var steps: [TransRoad] = []
        do {
            _ = try await TransRoad.run(step: { steps.append($0) }) { _ in throw TransError.plain }
            XCTFail("该抛")
        } catch { XCTAssertEqual(error as? TransError, .plain) }
        XCTAssertEqual(steps, [.api])
    }

    /// 整页译文：大脑只回要翻的行，别的照原文补进去，顺序不乱
    func testWholePage() {
        let lines = [TransLine(i: 0, text: "IP Address", box: [0, 0, 1, 0.1]), TransLine(i: 1, text: "192.168.1.37", box: [0, 0.2, 1, 0.1]), TransLine(i: 2, text: "Router", box: [0, 0.4, 1, 0.1])]
        let r = TransReply(text: "IP 地址\n路由器", blocks: [TransZh(i: 2, zh: "路由器"), TransZh(i: 0, zh: "IP 地址")])
        XCTAssertEqual(r.page(lines), "IP 地址\n192.168.1.37\n路由器")
        XCTAssertEqual(TransReply(text: "就这一段").page(lines), "就这一段")
        XCTAssertEqual(r.page([]), "IP 地址\n路由器")
    }

    // ---------------------------------------------------------------- 排队
    private func line(_ n: Int) -> (q: TransQueue, ids: [UUID]) {
        var q = TransQueue()
        let ids = (0..<n).map { _ in UUID() }
        for i in ids { q.add(i) }
        return (q, ids)
    }

    /// 先拍的先翻，同时只有一张在翻
    func testQueueOrder() {
        var (q, ids) = line(3)
        XCTAssertEqual(ids.map { q.ahead($0) }, [0, 1, 2])
        XCTAssertEqual(q.start(), ids[0])
        XCTAssertNil(q.start())                                           // 手上有一张：不开第二张
        XCTAssertNil(q.ahead(ids[0]))
        XCTAssertEqual(q.ahead(ids[2]), 2)
        let late = UUID()
        q.add(late)                                                       // 翻着的时候又拍一张：排最后
        q.add(late)
        XCTAssertEqual(q.items.count, 4)
        XCTAssertEqual(q.ahead(late), 3)
        q.finish(ids[0], ok: true)
        XCTAssertEqual(q.start(), ids[1])
        q.finish(ids[1], ok: false)
        XCTAssertEqual(q.start(), ids[2])
        q.finish(ids[2], ok: true)
        XCTAssertFalse(q.idle)
        XCTAssertEqual(q.start(), late)
        q.finish(late, ok: true)
        XCTAssertTrue(q.idle)
        XCTAssertNil(q.start())
        XCTAssertEqual(q.items.map(\.mark), [.done, .failed, .done, .done])
    }

    /// 排着的删了就不翻；正翻着的删了，下一张接上
    func testQueueRemove() {
        var (q, ids) = line(3)
        _ = q.start()
        q.remove(ids[1])
        XCTAssertNil(q.mark(ids[1]))
        XCTAssertEqual(q.ahead(ids[2]), 1)
        q.remove(ids[0])
        XCTAssertNil(q.running)
        q.finish(ids[0], ok: true)                                        // 删掉的那张后到的结果：不算
        XCTAssertEqual(q.start(), ids[2])
        XCTAssertEqual(q.items.map(\.id), [ids[2]])
    }

    /// 没翻成的点「再翻一次」：照拍的先后排回去
    func testQueueAgain() {
        var (q, ids) = line(3)
        _ = q.start()
        q.finish(ids[0], ok: false)
        XCTAssertEqual(q.start(), ids[1])
        q.again(ids[1])                                                   // 正翻着的点不动
        XCTAssertEqual(q.mark(ids[1]), .running)
        q.again(ids[0])
        XCTAssertEqual(q.mark(ids[0]), .waiting)
        q.finish(ids[1], ok: true)
        XCTAssertEqual(q.start(), ids[0])
        q.finish(ids[0], ok: true)
        XCTAssertEqual(q.mark(ids[0]), .done)
    }

    /// 切到别的 app 太久、线断了：回来自己接着翻；老是断就算没翻成
    func testQueueResume() {
        var (q, ids) = line(2)
        for _ in 0..<TransQueue.patience {
            XCTAssertEqual(q.start(), ids[0])
            XCTAssertTrue(q.resume(ids[0]))
            XCTAssertEqual(q.mark(ids[0]), .waiting)
        }
        XCTAssertEqual(q.start(), ids[0])
        XCTAssertFalse(q.resume(ids[0]))
        XCTAssertFalse(q.resume(ids[1]))                                  // 没在翻的不用接
        q.finish(ids[0], ok: false)
        XCTAssertEqual(q.start(), ids[1])
        q.again(ids[0])                                                   // 他自己点的，重新有耐心
        q.finish(ids[1], ok: true)
        _ = q.start()
        XCTAssertTrue(q.resume(ids[0]))
    }

    // ---------------------------------------------------------------- 小标签
    /// 一张 1000×600 的屏幕：换刀行、右边一截注释、底下是坐标
    private let screen = [TransLine(i: 0, text: "T5 M6", box: [0.1, 0.1, 0.1, 0.05]), TransLine(i: 1, text: "(12MM EM ROUGH OD)", box: [0.25, 0.1, 0.3, 0.05]),
                          TransLine(i: 2, text: "G0 X10.", box: [0.1, 0.17, 0.2, 0.05]), TransLine(i: 3, text: "T8 M6 (8.5 DRILL)", box: [0.1, 0.5, 0.85, 0.05])]
    private let two = TransReply(text: "x", blocks: [TransZh(i: 0, zh: "端铣刀·外形"), TransZh(i: 3, zh: "钻头·孔")],
                                 cnc: [TransTool(tool: "T5", what: "a"), TransTool(tool: "T8", what: "b")])

    func testTagsSitBesideTheirLine() throws {
        let tags = TransTag.place(width: 1000, height: 600, lines: screen, reply: two, measure: measure)
        XCTAssertEqual(tags.map(\.i), [0, 3])
        let a = tags[0].spot, b = tags[1].spot
        XCTAssertGreaterThan(a.x, 550)                                    // 排到这一排最右边（注释的后头），不压字
        XCTAssertEqual(a.y + a.h / 2, 75, accuracy: 1)
        for s in [a, b] {
            XCTAssertLessThanOrEqual(s.x + s.w, 1000)
            XCTAssertLessThanOrEqual(s.y + s.h, 600)
            XCTAssertGreaterThanOrEqual(s.h, 30)                          // 手机上看得清
        }
        XCTAssertGreaterThanOrEqual(b.y, 330)                             // 右边没地方：放到底下
        XCTAssertGreaterThanOrEqual(a.w, measure("端铣刀·外形", tags[0].size))
        XCTAssertEqual(TransTag.hit((a.x + 5) / 1000, (a.y + 5) / 600, tags: tags, width: 1000, height: 600), 0)
        XCTAssertNil(TransTag.hit(0.05, 0.9, tags: tags, width: 1000, height: 600))
    }

    /// 底下也是换刀行的（刀具单）：不盖下一把刀
    func testTagsInATightList() {
        let rows = (0..<4).map { TransLine(i: $0, text: "T\($0 + 1)  12MM END MILL LONG NAME HERE", box: [0.02, 0.1 + Double($0) * 0.08, 0.96, 0.05]) }
        let r = TransReply(text: "x", blocks: (0..<4).map { TransZh(i: $0, zh: "端铣刀·外形") }, cnc: (0..<4).map { TransTool(tool: "T\($0 + 1)", what: "a") })
        let tags = TransTag.place(width: 1000, height: 600, lines: rows, reply: r, measure: measure)
        XCTAssertEqual(tags.count, 4)
        for k in 0..<3 {
            XCTAssertLessThanOrEqual(tags[k].spot.y + tags[k].spot.h, tags[k + 1].spot.y + 1)
            XCTAssertLessThanOrEqual(tags[k].spot.x + tags[k].spot.w, 1000)
        }
    }

    /// 拍歪的：标签跟着歪，还在那一行后头
    func testTagsTilt() {
        let l = [TransLine(i: 0, text: "T5 M6", box: [0.1, 0.2, 0.2, 0.08], tilt: 0.1, tall: 0.05)]
        let r = TransReply(text: "x", blocks: [TransZh(i: 0, zh: "钻头·孔")], cnc: [TransTool(tool: "T5", what: "a")])
        let t = TransTag.place(width: 1000, height: 600, lines: l, reply: r, measure: measure)
        XCTAssertEqual(t.first?.spot.tilt, 0.1)
        XCTAssertGreaterThan(t.first?.spot.x ?? 0, 280)
    }

    // ---------------------------------------------------------------- 两路听写
    func testPickTheSurerEar() {
        func h(_ zh: (String, Double?), _ en: (String, Double?)) -> String? {
            TransHeard.pick([TransHeard(lang: "zh-CN", text: zh.0, sure: zh.1), TransHeard(lang: "en-US", text: en.0, sure: en.1)])?.lang
        }
        XCTAssertEqual(h(("三号机的刀换好了", 0.92), ("sun how gee", 0.4)), "zh-CN")
        XCTAssertEqual(h(("普利斯", 0.35), ("Please clean the chips", 0.93)), "en-US")
        XCTAssertEqual(h(("We are show of to people", 0.276), ("We are short of two people", 0.879)), "en-US")
        XCTAssertEqual(h(("QC说surface finish不行，要换insert", 0.488), ("Kishore surface finish pushing", 0.675)), "zh-CN")      // 夹着说的：英文那路高一点也不算
        XCTAssertEqual(h(("那个program有问题", 0.478), ("Like a program you went", 0.537)), "zh-CN")
        XCTAssertEqual(h(("普利斯", nil), ("Please clean the chips", 0.93)), "en-US")
        XCTAssertEqual(h(("", nil), ("Please", 0.9)), "en-US")
        XCTAssertEqual(h(("你好", nil), ("knee how", nil)), "zh-CN")
        XCTAssertNil(h(("", nil), (" ", nil)))
    }
}
