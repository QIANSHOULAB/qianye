import UIKit
import XCTest

/// 518：听力里点词，稿子没带译文：先出系统翻译，问来的一行换上；两条路都不通时词义下面摆整句的系统翻译。
/// Demo：-YiyeScreen listen-gloss（没带译文的稿），-YiyeGloss ok / fail。外观看环境变量 YIYE_SKIN（light / dark）。
final class GlossTests: XCTestCase {
    private var app: XCUIApplication!
    private let sentence = "Politics was now the main thing."

    override func setUpWithError() throws { continueAfterFailure = false }

    private var skin: String { ProcessInfo.processInfo.environment["YIYE_SKIN"] ?? "light" }

    private func launch(_ gloss: String) {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "listen-gloss", "-YiyeGloss", gloss, "-YiyeLang", "zh-Hans",
                             "-YiyeAppearance", skin, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        a.launch()
        app = a
    }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let full = "\(name)-\(Int(app.windows.firstMatch.frame.width))-\(skin)"
        let a = XCTAttachment(screenshot: s)
        a.name = full
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(full).png"))
        }
    }

    private func check(_ ok: Bool, _ name: String, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
        if !ok { shot(name) }
        XCTAssertTrue(ok, "\(name)：\(why)", file: file, line: line)
    }

    private func wait(_ e: XCUIElement, _ format: String, _ timeout: TimeInterval) -> Bool {
        XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: e)], timeout: timeout) == .completed
    }

    /// 第二句里这个词的正中间（按原文页的字号量）
    private func word(_ w: String) -> XCUICoordinate {
        let font: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 18)]
        let before = String(sentence[..<sentence.range(of: w)!.lowerBound])
        let x = 10 + (before as NSString).size(withAttributes: font).width + (w as NSString).size(withAttributes: font).width / 2
        return app.textViews["listen.line.1"].coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: 17))
    }

    private var meaning: XCUIElement { app.staticTexts["listen.card.meaning"] }
    private var mark: XCUIElement { app.staticTexts["listen.card.system"] }

    private func close() {
        app.staticTexts["listen.sheetTitle"].tap()
        check(wait(meaning, "exists == false", 5), "518-收不起", "点卡片外面应该收起")
    }

    func testBrainReplacesSystemWord() {
        launch("ok")
        check(app.textViews["listen.line.1"].waitForExistence(timeout: 15), "518-没有原文", "原文页里找不到第二句")
        word("main").tap()
        check(meaning.waitForExistence(timeout: 8) && app.staticTexts["listen.card.word"].label == "main", "518-点的不是main",
              "应该点中 main")
        check(wait(meaning, "label == '主要的'", 15), "518-没换上", "问来的意思应该原地换上：\(meaning.exists ? meaning.label : "-")")
        check(!mark.exists, "518-还写着系统翻译", "换上以后角上不该写「系统翻译」")
        shot("518-换上")
        close()
        word("Politics").tap()
        check(meaning.waitForExistence(timeout: 3) && meaning.label == "政治", "518-又问了一回",
              "同一句的另一个词应该马上出：\(meaning.exists ? meaning.label : "-")")
        check(!mark.exists, "518-又写系统翻译", "存下来的不该写「系统翻译」")
    }

    func testBothRoadsDownShowsWholeSentence() {
        launch("fail")
        check(app.textViews["listen.line.1"].waitForExistence(timeout: 15), "518-没有原文2", "原文页里找不到第二句")
        word("main").tap()
        check(meaning.waitForExistence(timeout: 8) && mark.exists, "518-先出系统翻译", "先摆系统翻译")
        shot("518-等着")
        let around = app.staticTexts["listen.card.around"]
        check(around.waitForExistence(timeout: 10) && around.label == "译：\(sentence)", "518-没有整句小字",
              "两条路都不通，词义下面应该有整句：\(around.exists ? around.label : "-")")
        check(mark.exists && meaning.label == "译：main", "518-系统翻译没留着", "词义照旧是系统翻译")
        shot("518-整句小字")
    }
}
