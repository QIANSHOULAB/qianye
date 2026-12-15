import XCTest
@testable import YiyeKit

/// 416：拍机床程序，喇叭只念行话；417：只念英文那半
final class Trans416Tests: XCTestCase {
    private let program = ["G0 G90 G54 X-235.684 Y-218.121 ;", "G43 H5 Z50. S5500 M3 ;",
                           "(D32.0 INSERT ENDMILL TOOL-T5 DIA.OFF.-D5 LEN.-H5)", "(D40 INSERT ENDMILL**ROUGH POCKET**)", "G1 Z.2 F2000. ;"]
    private let tool = [TransTool(tool: "T5 镶片立铣刀", what: "粗铣内腔", why: "INSERT ENDMILL")]
    private let terms = [TransTerm(from: "INSERT ENDMILL", to: "镶片立铣刀"), TransTerm(from: "ROUGH POCKET", to: "粗铣内腔")]

    private func entry(_ lines: [String], cnc: [TransTool], terms: [TransTerm]) -> TransEntry {
        TransEntry(at: Date(), mode: cnc.isEmpty ? .photo : .cnc, target: "zh-Hans", source: lines.joined(separator: "\n"),
                   lines: lines.enumerated().map { TransLine(i: $0.offset, text: $0.element, box: [0, 0, 1, 0.1]) },
                   reply: TransReply(text: "整页译文", cnc: cnc, terms: terms), by: .api, photo: "a.jpg")
    }

    func testProgramReadsOnlyShopTalk() {
        let talk = entry(program, cnc: tool, terms: terms).shopTalk(DialectBook())
        XCTAssertEqual(talk, terms)
        let said = TransSay.list(talk ?? [])
        XCTAssertEqual(said.map(\.text), ["insert endmill", "rough pocket"])
        XCTAssertFalse(said.contains { $0.chinese })
        XCTAssertFalse(said.contains { $0.text.contains { $0.isNumber } })
    }

    /// 原文本身是中文的不念；一条英文都不剩就当这页没有行话
    func testChineseIsNeverSaid() {
        XCTAssertEqual(TransSay.list([TransTerm(from: "开粗", to: "rough"), terms[1]]).map(\.text), ["rough pocket"])
        XCTAssertEqual(TransSay.list([TransTerm(from: "开粗", to: "rough")]), [])
    }

    /// 以前收过的：大脑这回没再提，页上有就照样念，排在新的后面；收没收进库，念的顺序不变
    func testKeptWordsComeAfterNewOnes() {
        var book = DialectBook()
        book.put("ROUGH POCKET", "开粗内腔", now: Date())
        book.put("INSERT ENDMILL", "镶片立铣刀", now: Date())
        book.put("BORING BAR", "镗刀杆", now: Date())                                    // 页上没有
        let e = entry(program, cnc: tool, terms: [terms[1]])
        XCTAssertEqual(e.shopTalk(book), [TransTerm(from: "ROUGH POCKET", to: "开粗内腔"), TransTerm(from: "INSERT ENDMILL", to: "镶片立铣刀")])
    }

    func testManualReadsWholePage() {
        XCTAssertNil(entry(["CHECK THE COOLANT LEVEL", "BEFORE STARTING THE SPINDLE"], cnc: [], terms: terms).shopTalk(DialectBook()))
    }

    func testTypedTextReadsWholeText() {
        let e = TransEntry(at: Date(), mode: .cnc, target: "zh-Hans", source: program.joined(separator: "\n"),
                           reply: TransReply(text: "x", cnc: tool, terms: terms), by: .api)
        XCTAssertNil(e.shopTalk(DialectBook()))
    }

    func testProgramWithoutShopTalk() {
        XCTAssertEqual(entry(program, cnc: tool, terms: []).shopTalk(DialectBook()), [])
    }

    func testShortCodesStayLetters() {
        XCTAssertEqual(TransSay("OD ROUGH CNC TAP").text, "OD rough CNC TAP")
        XCTAssertEqual(TransSay("Run-out").text, "Run-out")
    }
}
