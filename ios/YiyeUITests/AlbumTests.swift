import XCTest

/// 279：相册一次选多张，点图只打勾，点「添加」才进。真点系统相册。
/// 模拟器相册里先放了 5 张图（tools/make_album.swift，shots.sh 跑测试前放）：第 n 张宽 900+10n、写着一个词、拍摄日期 2031 年 n 月。
/// 演示画面 album 在写字页带一个看不见的 demo.images：「body=正文里各图的宽 orig=各原图的宽」。
final class AlbumTests: XCTestCase {
    private var app: XCUIApplication!
    private let months = ["January", "February", "March", "April", "May"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        executionTimeAllowance = 360
    }

    private func launch() {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "album", "-YiyeLang", "en", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        a.launch()
        app = a
    }

    // ---------------------------------------------------------------- 小工具
    private var shotsDir: URL? {
        guard let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty else { return nil }
        return URL(fileURLWithPath: dir)
    }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let d = shotsDir { try? s.pngRepresentation.write(to: d.appendingPathComponent("\(name).png")) }
    }

    /// 不对就截图、记下画面上都有啥
    private func check(_ ok: Bool, _ name: String, _ why: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line) {
        if ok { return }
        shot(name)
        if let d = shotsDir { try? app.debugDescription.write(to: d.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8) }
        XCTFail("\(name)：\(why())", file: file, line: line)
    }

    private func openNote(_ title: String) {
        let b = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        check(b.waitForExistence(timeout: 10), "279-找不到纸条", "列表里找不到「\(title)」")
        b.tap()
        check(app.textViews.firstMatch.waitForExistence(timeout: 8), "279-没进写字页", "点了没进写字页")
    }

    private func tapButton(_ label: String) {
        let b = app.buttons[label].firstMatch
        check(b.waitForExistence(timeout: 10), "279-找不到按钮", "找不到按钮「\(label)」")
        b.tap()
    }

    /// 系统相册里的第 n 张（读屏标签里带拍摄日期）
    private func photo(_ n: Int) -> XCUIElement {
        app.images.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS '2031'", months[n - 1])).firstMatch
    }

    /// 相册右上的「添加」
    private var addButton: XCUIElement { app.buttons.matching(NSPredicate(format: "label == 'Add' OR label == 'Done'")).firstMatch }

    /// 照这个先后一张张点。每点一张，相册都还得开着
    private func pick(_ order: [Int]) {
        for n in order {
            let p = photo(n)
            check(p.waitForExistence(timeout: 20), "279-相册里找不到图", "相册里找不到第 \(n) 张")
            if p.isHittable { p.tap() } else { p.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        check(addButton.waitForExistence(timeout: 5), "279-没有添加按钮", "点完图右上没有「添加」")
        check(photo(order[0]).exists, "279-选着选着相册关了", "还没点「添加」相册就关了")
    }

    private func add() {
        addButton.tap()
    }

    private func waitImages(_ want: String, _ timeout: TimeInterval = 40) {
        let hit = app.staticTexts.matching(NSPredicate(format: "identifier == 'demo.images' AND label == %@", want)).firstMatch
        if hit.waitForExistence(timeout: timeout) { return }
        let now = app.staticTexts["demo.images"]
        check(false, "279-图不对", "要「\(want)」，实际「\(now.exists ? now.label : "没有")」")
    }

    /// 写字页的字里要有这几段，并且就是这个先后
    private func waitText(inOrder parts: [String], _ timeout: TimeInterval = 120) {
        let tv = app.textViews.firstMatch
        check(tv.waitForExistence(timeout: timeout), "279-没进写字页", "认完没进写字页")
        let last = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let v = (tv.value as? String ?? "").uppercased()
            return parts.allSatisfy { v.contains($0.uppercased()) }
        }, object: nil)
        _ = XCTWaiter.wait(for: [last], timeout: timeout)
        let v = (tv.value as? String ?? "").uppercased()
        let at = parts.map { v.range(of: $0.uppercased())?.lowerBound }
        check(!at.contains(nil), "279-字没认全", "要有 \(parts)，实际：\(v)")
        let found = at.compactMap { $0 }
        check(found == found.sorted(), "279-先后不对", "要按 \(parts)，实际：\(v)")
    }

    // ---------------------------------------------------------------- 写字页插图
    func testInsertPhotosInTapOrder() {
        launch()
        openNote("Weekend groceries")
        tapButton("Insert photo")
        pick([3, 1, 2])
        sleep(1)
        shot("279-1-多选打勾")
        add()
        waitImages("body=930,910,920 orig=")
        sleep(1)
        shot("279-2-插完3张")
        // 只要一张：点一张、点添加
        tapButton("Insert photo")
        pick([4])
        add()
        waitImages("body=930,910,920,940 orig=")
    }

    // ---------------------------------------------------------------- 主页相册认字
    func testScanPhotosIntoOneNewNote() {
        launch()
        tapButton("Scan page")
        tapButton("Choose from Photos")
        pick([2, 5, 1])
        add()
        waitText(inOrder: ["BRAVO", "ECHO", "ALPHA"])
        waitImages("body= orig=920,950,910")
        sleep(2)
        shot("279-3-认完3张")
        // 原图 3 张，左右滑
        tapButton("Original photo")
        let dots = app.pageIndicators.firstMatch
        check(dots.waitForExistence(timeout: 8), "279-原图没分页", "看原图里没有页码点")
        for k in 1...3 {
            let want = "page \(k) of 3"
            let there = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", want), object: dots)
            check(XCTWaiter.wait(for: [there], timeout: 8) == .completed, "279-原图滑不动", "该是 \(want)，实际 \(dots.value as? String ?? "?")")
            if k < 3 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.3))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.3)))
            }
        }
        // 回列表：只多了一条。284：列表按时间排、样张标着上午 9 点多，CI 在模拟器凌晨跑时新的这条排在最底下、
        // 没滚到就不在元素树里（12-01 两轮都数出 0）：找不到就往下滑着找
        tapButton("Notes")
        let echo = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'ECHO'"))
        for _ in 0..<8 where echo.count == 0 { app.swipeUp() }
        check(echo.count == 1, "279-不是一条", "三张该合成一条便签")
    }

    // ---------------------------------------------------------------- 写字页相册认字
    func testScanPhotosAtCaret() {
        launch()
        openNote("Weekend groceries")
        // 光标放到第一行末尾：先点一下叫出键盘（头一回会弹「滑行输入」的介绍，点掉），再点一下第一行右边，打个 7 认位置
        let firstLine = app.textViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0)).withOffset(CGVector(dx: 0, dy: 22))
        firstLine.tap()
        sleep(2)
        let intro = app.buttons["Continue"]
        if intro.exists { intro.tap(); sleep(1) }
        firstLine.tap()
        sleep(1)
        app.textViews.firstMatch.typeText("7")
        waitText(inOrder: ["Weekend groceries7", "Milk"], 10)
        tapButton("More")
        tapButton("Scan a photo")
        pick([4, 3])
        add()
        waitText(inOrder: ["Weekend groceries7", "DELTA", "CHARLIE", "Milk"])
        waitImages("body= orig=940,930")
        // 离开再进来，字还在（以前认完一离开页面就被旧字盖回去）
        tapButton("Notes")
        openNote("Weekend groceries")
        waitText(inOrder: ["Weekend groceries7", "DELTA", "CHARLIE", "Milk"], 10)
    }
}
