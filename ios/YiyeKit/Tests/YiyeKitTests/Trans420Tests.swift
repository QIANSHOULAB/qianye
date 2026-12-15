import XCTest
@testable import YiyeKit

/// 420：所有机床画面喇叭只念英文行话；中文画面；CNC 常用词自动收进方言库
final class Trans420Tests: XCTestCase {
    private let status = ["4142", "N00090", "EMG", "ILK", "0002", "排序", "保养周期", "已选", "保养项目", "手动给所有轴加润滑脂。"]
    private let terms = [TransTerm(from: "EMG", to: "急停"), TransTerm(from: "ILK", to: "互锁"), TransTerm(from: "Maintenance Cycle", to: "保养周期"),
                         TransTerm(from: "Grease", to: "润滑脂"), TransTerm(from: "Axis", to: "轴")]

    private func screen(page: String? = "screen", terms: [TransTerm]? = nil, blocks: [TransZh] = []) -> TransEntry {
        TransEntry(at: Date(), mode: .photo, target: "en", source: status.joined(separator: "\n"),
                   lines: status.enumerated().map { TransLine(i: $0.offset, text: $0.element, box: [0, 0, 1, 0.1]) },
                   reply: TransReply(text: "x", blocks: blocks, terms: terms ?? self.terms, page: page), by: .api, photo: "a.jpg")
    }

    /// 没有刀卡的机床画面（保养、报警、参数）：喇叭只念英文行话，没有中文、没有编号
    func testServiceScreenSaysEnglishTermsOnly() {
        let talk = screen().shopTalk(DialectBook())
        XCTAssertEqual(talk?.map(\.from), ["EMG", "ILK", "Maintenance Cycle", "Grease", "Axis"])
        let said = TransSay.list(talk ?? [])
        XCTAssertEqual(said.map(\.text), ["EMG", "ILK", "Maintenance Cycle", "Grease", "Axis"])
        XCTAssertFalse(said.contains { $0.chinese || $0.text.contains { $0.isNumber } })
    }

    func testNotAScreenReadsWholePage() {
        XCTAssertNil(screen(page: nil).shopTalk(DialectBook()))
        XCTAssertNil(screen(page: "cnc").shopTalk(DialectBook()))                          // 说明书、标牌：整页念
    }

    func testScreenWithoutTermsIsEmpty() {
        XCTAssertEqual(screen(terms: []).shopTalk(DialectBook()), [])
    }

    /// 大脑把中文写在 from：换成英文在前
    func testEnglishFirst() {
        XCTAssertEqual(TransTerm(from: "急停", to: "EMG").englishFirst, TransTerm(from: "EMG", to: "急停"))
        XCTAssertEqual(TransTerm(from: "EMG", to: "急停").englishFirst, TransTerm(from: "EMG", to: "急停"))
        XCTAssertEqual(TransTerm(from: "T/H", to: "通孔").englishFirst.from, "T/H")
        let talk = screen(terms: [TransTerm(from: "急停", to: "EMG")]).shopTalk(DialectBook())
        XCTAssertEqual(talk, [TransTerm(from: "EMG", to: "急停")])
    }

    /// 以前收过的词：这页是中文画面，按叫法（中文）找；排在这回新的后面
    func testKeptWordsFoundByChineseName() {
        var book = DialectBook()
        book.put("Cycle Start", "循环启动", now: Date())
        book.put("Coolant", "冷却液", now: Date())                                          // 页上没有
        var e = screen(terms: [terms[0]])
        e.source += "\n循环启动"
        XCTAssertEqual(e.shopTalk(book)?.map(\.from), ["EMG", "Cycle Start"])
    }

    func testPageDropsStatusNumbersOnScreens() {
        let lines = status.enumerated().map { TransLine(i: $0.offset, text: $0.element, box: [0, 0, 1, 0.1]) }
        let blocks = [TransZh(i: 5, zh: "Sort", note: ""), TransZh(i: 6, zh: "Maintenance cycle", note: ""), TransZh(i: 9, zh: "Manually grease all axes.", note: "")]
        var r = TransReply(text: "", blocks: blocks, terms: terms, page: "screen")
        XCTAssertEqual(r.page(lines), "Sort\nMaintenance cycle\nManually grease all axes.")
        r.pageType = nil                                                                      // 普通页：没翻的行照原文补回去，跟以前一样
        XCTAssertTrue(r.page(lines).contains("4142"))
        r.pageType = "cnc"
        XCTAssertTrue(r.page(lines).contains("N00090"))
    }

    func testAutoPut() {
        var book = DialectBook()
        book.put("Axis", "坐标轴", note: "他自己的叫法", now: Date())
        book.put("Gone", "没了", now: Date())
        book.remove("Gone", now: Date())
        let n = book.autoPut(terms + [TransTerm(from: "Gone", to: "又来了"), TransTerm(from: "急停", to: "EMG"), TransTerm(from: "", to: "空"), TransTerm(from: "油", to: "雨")], now: Date())
        XCTAssertEqual(n, 4)                                                              // EMG ILK Maintenance Cycle Grease；Axis 他有、Gone 他删过、EMG 重复
        XCTAssertEqual(book.word("Axis")?.to, "坐标轴")                                      // 他的压过自动收的
        XCTAssertNil(book.word("Gone"))
        XCTAssertEqual(book.word("EMG")?.to, "急停")
        XCTAssertEqual(book.word("EMG")?.auto, true)
        XCTAssertNil(book.word("Axis")?.auto)
        book.put("EMG", "紧急停止", now: Date())                                            // 他改了：不再是自动收的
        XCTAssertNil(book.word("EMG")?.auto)
        XCTAssertEqual(book.autoPut(terms, now: Date()), 0)
        XCTAssertEqual(book.word("EMG")?.to, "紧急停止")
    }

    /// 库大了：带给大脑的，这页用得着的在前，同样用得着的他自己的排在自动收的前面
    func testCarriedPrefersHis() {
        var book = DialectBook()
        book.autoPut([TransTerm(from: "Grease", to: "润滑脂")], now: Date())
        book.put("Axis", "轴", now: Date().addingTimeInterval(-3600))
        let got = book.carried(for: "Grease the Axis")
        XCTAssertEqual(got.map(\.from), ["Axis", "Grease"])
    }

    func testReplyCarriesPage() throws {
        XCTAssertEqual(try TransReply.parse(Data(#"{"text":"ok","page":"screen"}"#.utf8)).pageType, "screen")
        XCTAssertEqual(try TransReply.parse(Data(#"{"text":"ok","page":" CNC "}"#.utf8)).pageType, "cnc")
        XCTAssertNil(try TransReply.parse(Data(#"{"text":"ok","page":"manual"}"#.utf8)).pageType)
        XCTAssertNil(try TransReply.parse(Data(#"{"text":"ok"}"#.utf8)).pageType)
        let letter = try JSONDecoder().decode(ButlerResult.self, from: Data(#"{"v":1,"id":"F","note":"","ok":true,"text":"ok","stage":"fanyi","page":"screen"}"#.utf8))
        XCTAssertEqual(try letter.translation().pageType, "screen")
        XCTAssertTrue(try letter.translation().isScreen)
        XCTAssertTrue(TransReply(text: "x", cnc: [TransTool(tool: "T5", what: "w", why: "")]).isScreen)            // 有刀卡的照旧算
        XCTAssertFalse(TransReply(text: "x", page: "cnc").isScreen)
        XCTAssertTrue(TransReply(text: "x", page: "cnc").isCNC)
    }
}
