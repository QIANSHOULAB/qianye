import XCTest

/// 探针（不进 main）：521 单子「怎么算过」1、3、4、5、8 在模拟器里真点。
/// listen-book-toc 停在第 4 章第 2 段（126 秒，句子开头 0、5、10、15、20 秒）
final class Probe521Tests: XCTestCase {
    private var app = XCUIApplication()
    private var spots = ""

    override func setUpWithError() throws {
        continueAfterFailure = true
        spots = "probe521-\(UUID().uuidString).json"
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    private func launch() {
        app.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "listen-book-toc", "-YiyeLang", "zh-Hans", "-YiyeAppearance", "light",
                               "-YiyeTheme", "blue", "-YiyeSpotFile", spots, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(part(5, 2).waitForExistence(timeout: 30), "停着的那段在")
        sleep(2)
    }

    private func part(_ c: Int, _ p: Int) -> XCUIElement { app.buttons["book.part.\(c).\(p)"].firstMatch }
    private func value(_ e: XCUIElement) -> String { e.exists ? (e.value as? String ?? "") : "(没有)" }
    private func log(_ s: String) { print("PROBE521 \(s)") }

    /// 播放条左边那个时间，秒
    private func pos(_ why: String) -> Int {
        let e = app.staticTexts["listen.position"].firstMatch
        guard e.waitForExistence(timeout: 5) else { XCTFail("\(why)：没有播放条"); return -1 }
        let s = e.label.split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) }
        log("\(why) \(s)s")
        return s
    }

    private func big() -> XCUIElement { app.buttons["listen.bigPlay"].firstMatch }
    private func sentence(_ t: Int) -> Int { min(20, t / 5 * 5) }

    /// 第 2 段放一会儿，停下，交出停在第几秒
    private func hear(_ seconds: UInt32 = 12) -> Int {
        part(5, 2).tap()
        sleep(seconds)
        big().tap()
        sleep(1)
        return pos("停在")
    }

    func test1KillPaused() {
        launch()
        let p = hear()
        XCTAssertGreaterThanOrEqual(p, 10)
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.terminate()
        launch()
        XCTAssertFalse(app.staticTexts["listen.position"].exists, "刚开还没装上哪一段")
        big().tap()
        let q = pos("划掉再开")
        XCTAssertEqual(value(part(5, 2)), "playing")
        XCTAssertTrue(q >= sentence(p) && q <= sentence(p) + 4, "停在 \(p)，接在 \(q)，该从 \(sentence(p)) 起")
        shot("521-1-reopen")
    }

    func test2KillPlaying() {
        launch()
        part(5, 2).tap()
        sleep(19)
        let p = pos("正放着划掉")
        app.terminate()
        launch()
        big().tap()
        let q = pos("划掉再开")
        XCTAssertTrue(q >= sentence(p - 6) && q <= sentence(p + 2) + 4, "放到 \(p)，接在 \(q)")
        XCTAssertGreaterThanOrEqual(q, 10, "不能从头")
    }

    func test3Switch() {
        launch()
        let p = hear()
        part(5, 3).tap()
        sleep(3)
        XCTAssertLessThanOrEqual(pos("第 3 段（没听过）"), 6)
        part(5, 2).tap()
        let q = pos("回到第 2 段")
        XCTAssertTrue(q >= sentence(p) && q <= sentence(p) + 4, "停在 \(p)，接在 \(q)")
        shot("521-3-back")
    }

    func test4Finish() {
        launch()
        app.buttons["1 遍"].firstMatch.tap()
        part(5, 2).tap()
        sleep(12)
        // 进度条上九成三的地方点一下
        let a = app.staticTexts["listen.position"].firstMatch.frame
        let b = app.staticTexts["listen.duration"].firstMatch.frame
        let x0 = a.maxX + 8, x1 = b.minX - 8
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x0 + (x1 - x0) * 0.93, dy: a.midY)).tap()
        XCTAssertGreaterThan(pos("拖到快完"), 105)
        XCTAssertTrue(part(5, 3).waitForExistence(timeout: 5))
        sleep(12)
        XCTAssertEqual(value(part(5, 3)), "playing", "自己接到第 3 段")
        XCTAssertLessThanOrEqual(pos("接到第 3 段"), 9)
        part(5, 2).tap()
        XCTAssertLessThanOrEqual(pos("放完的第 2 段再点"), 4)
    }

    func test5Previous() {
        launch()
        let p = hear()
        part(5, 3).tap()
        sleep(2)
        part(5, 2).tap()
        XCTAssertGreaterThanOrEqual(pos("接着放"), sentence(p))
        app.buttons["上一篇"].firstMatch.tap()
        XCTAssertLessThanOrEqual(pos("按上一篇"), 3)
        XCTAssertEqual(value(part(5, 2)), "playing", "还是这一段")
        part(5, 3).tap()
        sleep(2)
        part(5, 2).tap()
        XCTAssertLessThanOrEqual(pos("回过开头再换回来"), 5)
    }

    func test8PlayFromSentence() {
        launch()
        _ = hear()
        part(5, 3).tap()
        sleep(2)
        let mid = part(5, 2).frame.midY
        let texts = app.buttons.matching(identifier: "看原文").allElementsBoundByIndex
        guard let open = texts.min(by: { abs($0.frame.midY - mid) < abs($1.frame.midY - mid) }) else { XCTFail("没有看原文"); return }
        open.tap()
        let line = app.textViews["listen.line.4"]
        XCTAssertTrue(line.waitForExistence(timeout: 10), "原文页第 5 句")
        line.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 30, dy: 17)).tap()
        let play = app.buttons["listen.card.play"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 8), "卡片上的从这句放")
        shot("521-8-card")
        play.tap()
        sleep(1)
        app.buttons["listen.sheetPlay"].firstMatch.tap()
        sleep(1)
        let title = app.staticTexts["listen.sheetTitle"].firstMatch
        let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 700)))
        sleep(2)
        let q = pos("原文页点第 5 句以后")
        XCTAssertTrue(q >= 20 && q <= 30, "该从第 20 秒那句放，实际 \(q)")
        XCTAssertEqual(value(part(5, 2)), "playing")
    }
}
