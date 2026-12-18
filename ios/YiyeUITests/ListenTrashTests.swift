import XCTest

/// 458：听力的删法换成便签那一套（DeletableList）以后，真划、真长按。446 另写的手势没测，真机上划不出来。
/// Demo「listen」：今天有 Bitcoin、Spain 两篇（都是那天 08:00 前一两秒，挨着），昨天 Google，前天 London、Tokyo。
final class ListenTrashTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch() {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "listen", "-YiyeLang", "en", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        a.launch()
        app = a
    }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func check(_ ok: Bool, _ name: String, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
        if !ok { shot(name) }
        XCTAssertTrue(ok, "\(name)：\(why)", file: file, line: line)
    }

    private func row(_ title: String) -> XCUIElement { app.buttons["listen.row.\(title)"].firstMatch }

    /// 右滑识别器最近一次为什么起 / 不起手（App 里只在 -YiyeDemo 下记）
    private var lastSwipe: String {
        app.staticTexts["swipe.debug"].exists ? app.staticTexts["swipe.debug"].label : "（右滑识别器一次都没碰到）"
    }

    func testSwipeRowTrashesAndUndo() {
        launch()
        let r = row("Spain calls a snap election")
        check(r.waitForExistence(timeout: 10), "458-01-没有那篇", "听力里找不到 Spain")
        // 从行的三成处起手（340：从最左边起手拖不到一半时识别器起不了手），慢慢往右拖过屏幕宽的七成，停一下再松手
        let from = r.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let w = app.windows.firstMatch.frame.width
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: w * 0.7, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        check(r.waitForNonExistence(timeout: 5), "458-02-右滑没扔掉", "右滑过一半松手以后 Spain 还在（右滑：\(lastSwipe)）")
        // 听力页自己放了一条撤销条（446），根上那条被盖满页挡着也在元素树里：点看得见的那个
        let undo = app.buttons.matching(identifier: "Undo")
        check(undo.firstMatch.waitForExistence(timeout: 3), "458-03-没有撤销", "扔了以后底下没出「Undo」（右滑：\(lastSwipe)）")
        let shown = undo.allElementsBoundByIndex.first { $0.isHittable } ?? undo.firstMatch
        shown.tap()
        check(row("Spain calls a snap election").waitForExistence(timeout: 5), "458-04-撤销没拿回来", "点了 Undo，Spain 没回来")
    }

    func testLongPressDragSelectsThenTrashTogether() {
        launch()
        let a = row("Spain calls a snap election")
        let b = row("Bitcoin falls below $62,000")
        check(a.waitForExistence(timeout: 10) && b.exists, "458-05-没有那两篇", "听力里找不到 Spain、Bitcoin")
        a.press(forDuration: 0.8, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.3)
        let two = app.staticTexts["2 selected"]
        if !two.waitForExistence(timeout: 4) {
            let now = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " selected")).firstMatch
            check(false, "458-06-没连选上", "长按 Spain 划到 Bitcoin，顶上该是「2 selected」，实际：\(now.exists ? now.label : "没进批量选")")
        }
        shot("458-批量选了两篇")
        let trash = app.buttons["batch.trash"]
        check(trash.waitForExistence(timeout: 3) && trash.isEnabled, "458-07-没有扔", "批量选底下没有能点的「Trash」")
        trash.tap()
        check(a.waitForNonExistence(timeout: 5) && b.waitForNonExistence(timeout: 2), "458-08-一起扔没扔掉", "点了 Trash，两篇还在")
        check(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 3), "458-09-没有撤销", "一起扔了以后底下没出「Undo」")
        check(app.buttons["Close"].exists, "458-10-没退出批量选", "扔完顶栏该回到「Close」")
    }
}
