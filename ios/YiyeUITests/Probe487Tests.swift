import XCTest

final class Probe487Tests: XCTestCase {
    private var app = XCUIApplication()
    private let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func launch(_ look: String = "light") {
        app.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "list", "-YiyeLang", "zh-Hans", "-YiyeAppearance", look,
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment = ["YIYE_PROBE487": "1"]
        app.launch()
        let strip = app.buttons["list.report"]
        XCTAssertTrue(strip.waitForExistence(timeout: 40), "report strip")
        print("P487 strip before=\(strip.label)")
        strip.tap()
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    private func all(_ id: String) -> XCUIElementQuery { app.descendants(matching: .any).matching(identifier: id) }
    private func one(_ id: String) -> XCUIElement { all(id).firstMatch }

    private func allow() {
        let b = board.buttons.matching(NSPredicate(format: "label IN {'允许', 'Allow', '好', 'OK'}")).firstMatch
        if b.waitForExistence(timeout: 3) { b.tap() }
    }

    private func type(_ field: String, _ send: String, _ text: String) {
        let f = one(field)
        XCTAssertTrue(f.waitForExistence(timeout: 15), "field \(field)")
        f.tap()
        usleep(600_000)
        f.typeText(text)
        app.buttons[send].firstMatch.tap()
    }

    private func hold(_ mic: XCUIElement) {
        let before = all("voice.bar").count
        for _ in 0..<3 {
            mic.press(forDuration: 2.5)
            allow()
            sleep(1)
            if all("voice.bar").count > before { return }
        }
        XCTFail("no voice bubble")
    }

    private func dots() -> String {
        all("state.dot").allElementsBoundByIndex.map { String(describing: $0.value ?? "") }.joined(separator: ",")
    }

    private func row(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }

    func testCards() {
        launch()
        XCTAssertTrue(one("card.input").waitForExistence(timeout: 15), "card input")
        shot("a-report")
        type("card.input", "card.send", "都不要，放到移动硬盘")
        sleep(1)
        print("P487 card after text dots=\(dots())")
        shot("b-card-grey")
        one("state.dot").tap()
        usleep(500_000)
        print("P487 grey line=\(one("state.line").exists ? one("state.line").label : "-")")
        shot("c-grey-line")
        sleep(6)
        print("P487 card later dots=\(dots())")
        shot("d-card-green")
        app.swipeDown()
        sleep(1)
        let mics = all("talk.mic")
        print("P487 mics=\(mics.count)")
        hold(mics.firstMatch)
        sleep(6)
        shot("e-card-voice")
        // 第二张卡：回一句以后大管家了结它
        let second = all("card.input").element(boundBy: 1)
        for _ in 0..<3 where !(second.exists && second.isHittable) { app.swipeUp() }
        second.tap()
        usleep(600_000)
        second.typeText("放到移动硬盘")
        all("card.send").element(boundBy: 1).tap()
        sleep(8)
        app.swipeDown()
        sleep(1)
        shot("f-cards-after")
        for _ in 0..<2 { app.swipeUp() }
        let answered = app.buttons.matching(NSPredicate(format: "label CONTAINS '答过'")).firstMatch
        if answered.waitForExistence(timeout: 5) {
            answered.tap()
            sleep(1)
            app.swipeUp()
            shot("g-answered")
        } else {
            print("P487 no answered fold")
        }
    }

    private func back() {
        app.buttons.matching(NSPredicate(format: "label == '便签'")).firstMatch.tap()
    }

    private func thread(_ title: String, _ tag: String) {
        let r = row(title)
        for _ in 0..<4 where !(r.exists && r.isHittable) { app.swipeUp() }
        XCTAssertTrue(r.waitForExistence(timeout: 10), "row \(title)")
        r.tap()
        XCTAssertTrue(one("reply.input").waitForExistence(timeout: 15), "reply bar \(title)")
        shot("\(tag)1-open")
        type("reply.input", "reply.send", "好，周六去")
        sleep(1)
        shot("\(tag)2-grey")
        hold(one("talk.mic"))
        sleep(7)
        print("P487 \(tag) dots=\(dots()) answers=\(all("reply.answer").count)")
        shot("\(tag)3-green")
        let bar = all("voice.bar").element(boundBy: 0)
        bar.press(forDuration: 1.0)
        print("P487 \(tag) heard=\(one("voice.heard").waitForExistence(timeout: 5) ? one("voice.heard").label : "-")")
        one("state.dot").tap()
        usleep(500_000)
        print("P487 \(tag) green line=\(one("state.line").exists ? one("state.line").label : "-")")
        shot("\(tag)4-heard")
        back()
        sleep(1)
    }

    func testRows() {
        launch()
        XCTAssertTrue(one("card.input").waitForExistence(timeout: 15))
        app.swipeUp()
        thread("换机油", "h")
        thread("游戏日志", "i")
        shot("j-report-replied")
        back()
        let strip = app.buttons["list.report"]
        XCTAssertTrue(strip.waitForExistence(timeout: 10))
        print("P487 strip after=\(strip.label)")
    }

    func testBodyAndDark() {
        launch("dark")
        XCTAssertTrue(one("card.input").waitForExistence(timeout: 15))
        type("card.input", "card.send", "都不要")
        sleep(1)
        shot("k-dark-grey")
        sleep(6)
        shot("l-dark-green")
        app.swipeUp()
        sleep(1)
        let r = row("游戏日志")
        for _ in 0..<4 where !(r.exists && r.isHittable) { app.swipeUp() }
        r.tap()
        XCTAssertTrue(one("reply.input").waitForExistence(timeout: 15))
        let body = app.textViews.firstMatch
        body.tap()
        sleep(1)
        print("P487 body focused: reply bar=\(one("reply.input").exists)")
        shot("m-body-focused")
        body.typeText("\n正文里写一句")
        back()
        sleep(1)
        print("P487 old road dots=\(dots())")
        shot("n-old-road-row")
        row("换机油").tap()
        type("reply.input", "reply.send", "收到")
        sleep(1)
        shot("o-dark-thread-grey")
        sleep(6)
        shot("p-dark-thread-green")
    }
}
