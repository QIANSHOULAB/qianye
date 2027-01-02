import XCTest

/// 探针（不进 main）：520 单子「怎么算过」1～7 在模拟器里真点真划
final class Probe520Tests: XCTestCase {
    private var app = XCUIApplication()

    override func setUpWithError() throws { continueAfterFailure = true }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    private func launch(_ screen: String, _ appearance: String = "light") {
        app.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", screen, "-YiyeLang", "zh-Hans", "-YiyeAppearance", appearance,
                               "-YiyeTheme", "blue", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
    }

    private func ch(_ n: Int) -> XCUIElement { app.buttons["book.chapter.\(n)"].firstMatch }
    private func part(_ c: Int, _ p: Int) -> XCUIElement { app.buttons["book.part.\(c).\(p)"].firstMatch }
    private func value(_ e: XCUIElement) -> String { e.exists ? (e.value as? String ?? "") : "(没有)" }

    private func log(_ s: String) { print("PROBE520 \(s)") }

    private func ready() {
        XCTAssertTrue(part(5, 2).waitForExistence(timeout: 30), "停着的那段在")
        sleep(2)
    }

    /// 慢慢拖，让 e 的顶到 y
    private func bring(_ e: XCUIElement, toY y: CGFloat) {
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 220, dy: 420))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: y - e.frame.minY)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
    }

    private func tapStays(_ n: Int, _ label: String) {
        let c = ch(n)
        let was = value(c)
        let y0 = c.frame.minY
        c.tap()
        sleep(1)
        let y1 = ch(n).frame.minY
        log("\(label) chapter \(n) \(was)->\(value(ch(n))) y \(y0)->\(y1)")
        XCTAssertNotEqual(value(ch(n)), was, "\(label)：开合没变")
        XCTAssertLessThan(abs(y1 - y0), 2, "\(label)：章名跑了 \(y0)->\(y1)")
    }

    func test1Open() {
        for ap in ["light", "dark"] {
            app.terminate()
            launch("listen-book-toc", ap)
            ready()
            XCTAssertEqual(value(ch(5)), "open")
            for n in [2, 3, 4, 6] { XCTAssertEqual(value(ch(n)), "closed", "章 \(n) 该折着") }
            XCTAssertFalse(part(4, 1).exists)
            XCTAssertFalse(part(6, 1).exists)
            XCTAssertTrue(part(5, 2).isHittable, "停着的那段在屏幕里")
            XCTAssertEqual(ch(5).frame.height, 44, accuracy: 1)
            shot("520-\(ap)-1-open")
            tapStays(4, "\(ap) 再摊开第 3 章")
            XCTAssertTrue(part(4, 1).exists && part(5, 1).exists, "两章一起开着")
            shot("520-\(ap)-2-two")
        }
    }

    func test2StaysPut() {
        launch("listen-book-toc")
        ready()
        tapStays(4, "停着那章上面的")
        tapStays(4, "收回上面的")
        for _ in 0..<8 where !(ch(8).exists && ch(8).isHittable && ch(8).frame.minY < 420) { app.swipeUp(velocity: .slow) }
        sleep(2)
        tapStays(8, "第 7 章摊开")
        XCTAssertTrue(part(8, 1).exists, "第 7 章的段出来了")
        XCTAssertGreaterThan(part(8, 1).frame.minY, ch(8).frame.minY, "段在章名底下")
        shot("520-3-ch7")
        tapStays(8, "第 7 章收回")
        XCTAssertFalse(part(8, 1).exists)
    }

    func test3FoldStopped() {
        launch("listen-book-toc")
        ready()
        tapStays(5, "折停着的那章")
        XCTAssertFalse(part(5, 2).exists)
        shot("520-4-folded-stopped")
    }

    /// 最坏的情形：滚到最底下折最后一章；折完再摊开别的章
    func test8FoldAtBottom() {
        launch("listen-book-toc")
        ready()
        for _ in 0..<5 { app.swipeUp() }
        sleep(2)
        tapStays(13, "底下摊开最后一章")
        for _ in 0..<3 { app.swipeUp() }
        sleep(2)
        shot("520-a-bottom-open")
        tapStays(13, "底下折最后一章")
        shot("520-b-bottom-folded")
        tapStays(12, "接着摊开上一章")
        tapStays(12, "再收回")
        tapStays(13, "再摊开最后一章")
        app.swipeDown()
        app.swipeDown()
        sleep(1)
        shot("520-c-after")
    }

    func test9StoppedFoldThenOpen() {
        launch("listen-book-toc")
        ready()
        tapStays(5, "折停着的")
        tapStays(5, "再摊开停着的")
        tapStays(5, "再折")
        tapStays(4, "折着以后摊开上一章")
        let y = ch(4).frame.minY
        sleep(2)
        XCTAssertLessThan(abs(ch(4).frame.minY - y), 2, "收垫子以后不许动")
        app.swipeDown()
        sleep(2)
        shot("520-d-scrolled-up")
        XCTAssertTrue(ch(1).isHittable, "往回翻得到头")
    }

    func test4Next() {
        launch("listen-book-toc")
        ready()
        part(5, 1).tap()
        sleep(2)
        XCTAssertEqual(value(part(5, 1)), "playing")
        ch(5).tap()
        sleep(1)
        app.buttons["下一篇"].firstMatch.tap()
        sleep(2)
        XCTAssertEqual(value(ch(5)), "closed", "同一章里换段，别又撑开")
        ch(5).tap()
        sleep(1)
        XCTAssertEqual(value(part(5, 2)), "playing")
        app.buttons["下一篇"].firstMatch.tap()
        sleep(2)
        XCTAssertEqual(value(part(5, 3)), "playing")
        XCTAssertEqual(value(ch(6)), "closed")
        app.buttons["下一篇"].firstMatch.tap()
        sleep(3)
        XCTAssertEqual(value(ch(6)), "open", "第 5 章自己摊开")
        XCTAssertEqual(value(part(6, 1)), "playing")
        XCTAssertEqual(value(ch(5)), "open", "第 4 章还摊着")
        shot("520-5-next")
    }

    func test5SwipeFolded() {
        launch("listen-book-toc")
        ready()
        let c = ch(3)
        XCTAssertTrue(c.isHittable, "第 2 章在屏幕里")
        XCTAssertEqual(value(c), "closed")
        let from = c.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let w = app.windows.firstMatch.frame.width
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: w * 0.65, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(ch(3).waitForNonExistence(timeout: 5), "右划过一半该整章扔了")
        let undo = app.buttons.matching(identifier: "撤销")
        XCTAssertTrue(undo.firstMatch.waitForExistence(timeout: 3), "底下出撤销")
        (undo.allElementsBoundByIndex.first { $0.isHittable } ?? undo.firstMatch).tap()
        XCTAssertTrue(ch(3).waitForExistence(timeout: 5), "撤销回来")
        XCTAssertEqual(value(ch(3)), "closed")
    }

    func test6DragSelect() {
        launch("listen-book-toc")
        ready()
        ch(5).tap()
        sleep(1)
        ch(4).tap()
        sleep(1)
        ch(6).tap()
        sleep(1)
        XCTAssertEqual(value(ch(4)), "open")
        XCTAssertEqual(value(ch(5)), "closed")
        XCTAssertEqual(value(ch(6)), "open")
        bring(ch(4), toY: 104)
        log("ch4 \(ch(4).frame) 4.1 \(part(4, 1).frame) 6.1 \(part(6, 1).frame) window \(app.windows.firstMatch.frame)")
        part(4, 1).press(forDuration: 0.8, thenDragTo: part(6, 1), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        let got = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "选了")).firstMatch
        log("selected: \(got.exists ? got.label : "(没进批量选)")")
        XCTAssertTrue(app.staticTexts["选了 4 条"].exists, "第 4 章的不算：实际 \(got.exists ? got.label : "没进批量选")")
        shot("520-7-selected")
    }

    func test7Arrive() {
        launch("listen-book-live")
        XCTAssertTrue(ch(3).waitForExistence(timeout: 30))
        sleep(1)
        XCTAssertEqual(value(ch(3)), "open")
        ch(3).tap()
        sleep(1)
        XCTAssertEqual(value(ch(3)), "closed")
        let on = [1, 2, 3, 4, 5].filter { ch($0).exists && ch($0).isHittable }
        XCTAssertGreaterThanOrEqual(on.count, 3)
        let before = on.map { ch($0).frame.minY }
        shot("520-8-before")
        sleep(24)
        let after = on.map { ch($0).frame.minY }
        log("arrive \(on) \(before) -> \(after)")
        for (a, b) in zip(before, after) { XCTAssertLessThan(abs(a - b), 2, "页面跳了") }
        XCTAssertEqual(value(ch(3)), "closed")
        shot("520-9-after")
    }
}
