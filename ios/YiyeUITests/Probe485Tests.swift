import XCTest

final class Probe485Tests: XCTestCase {
    private var app = XCUIApplication()
    private let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func launch(old: Bool = false) {
        app.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "bots", "-YiyeLang", "zh-Hans", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment = old ? ["YIYE_PROBE485": "old"] : [:]
        app.launch()
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    private func allow() {
        let b = board.buttons.matching(NSPredicate(format: "label IN {'允许', 'Allow', '好', 'OK'}")).firstMatch
        if b.waitForExistence(timeout: 3) { b.tap() }
    }

    private var bars: XCUIElementQuery { app.descendants(matching: .any).matching(identifier: "voice.bar") }
    private var mic: XCUIElement { app.descendants(matching: .any).matching(identifier: "talk.mic").firstMatch }
    private func open(_ id: String) {
        let row = app.buttons["bots.row.\(id)"]
        XCTAssertTrue(row.waitForExistence(timeout: 30), "row \(id)")
        row.tap()
        XCTAssertTrue(mic.waitForExistence(timeout: 15), "mic \(id)")
    }

    private func hold(_ seconds: Double) {
        let before = bars.count
        for _ in 0..<3 {
            mic.press(forDuration: seconds)
            allow()
            sleep(2)
            if bars.count > before { return }
        }
        XCTFail("no bubble after hold")
    }

    private func look(_ name: String) {
        let bar = bars.element(boundBy: bars.count - 1)
        bar.press(forDuration: 1.0)
        let heard = app.descendants(matching: .any).matching(identifier: "voice.heard").firstMatch
        XCTAssertTrue(heard.waitForExistence(timeout: 10), "heard \(name)")
        bar.tap()
        usleep(400_000)
        NSLog("P485 %@ bar=%@ value=%@ heard=%@", name, bar.label, String(describing: bar.value), heard.label)
        print("P485 \(name) bar=\(bar.label) playing=\(String(describing: bar.value)) heard=\(heard.label)")
        shot(name)
    }

    func testThreeWindows() {
        launch()
        open("shutong")
        hold(3)
        sleep(2)
        look("a-shutong")
        // 上滑取消
        let n = bars.count
        let from = mic.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 1.5, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -200)))
        sleep(2)
        XCTAssertEqual(bars.count, n, "slide up should drop")
        shot("b-cancel")
        app.buttons["bots.back"].firstMatch.tap()
        open("bdemo0001")
        hold(2)
        sleep(2)
        look("c-partner")
        app.buttons["bots.back"].firstMatch.tap()
        open("gdemo0001")
        hold(2)
        sleep(3)
        look("d-group")
    }

    func testTapMode() {
        app.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "bots", "-YiyeLang", "zh-Hans", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment = ["YIYE_PROBE485": "tap"]
        app.launch()
        open("shutong")
        mic.tap()
        allow()
        sleep(3)
        shot("e-listening")
        print("P485 tap listening=\(String(describing: mic.value))")
        mic.tap()
        XCTAssertTrue(bars.element(boundBy: 0).waitForExistence(timeout: 15), "second tap sends")
        sleep(3)
        shot("f-tap-sent")
        let n = bars.count
        mic.tap()                                        // 不点第二下：到点自己发
        XCTAssertTrue(bars.element(boundBy: n).waitForExistence(timeout: 40), "sends by itself")
        sleep(3)
        shot("i-tap-auto")
        print("P485 tap bars \(n) -> \(bars.count) last=\(bars.element(boundBy: bars.count - 1).label)")
    }

    func testOldButler() {
        launch(old: true)
        open("shutong")
        hold(2)
        sleep(3)
        shot("g-old-shutong")
        XCTAssertTrue(app.staticTexts["大管家还不会听语音条，装好以后补寄"].waitForExistence(timeout: 10), "deaf shutong")
        app.buttons["bots.back"].firstMatch.tap()
        open("bdemo0001")
        hold(2)
        sleep(3)
        shot("h-old-partner")
        XCTAssertTrue(app.staticTexts["大管家还不会听语音条，装好以后补寄"].waitForExistence(timeout: 10), "deaf partner")
    }
}
