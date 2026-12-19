import XCTest

final class Probe495Tests: XCTestCase {
    private var app = XCUIApplication()

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    private func one(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func launch(_ screen: String, _ appearance: String) {
        app.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", screen, "-YiyeLang", "zh-Hans", "-YiyeAppearance", appearance,
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
    }

    func testLike() {
        for ap in ["light", "dark"] {
            app.terminate()
            launch("link-eye", ap)
            let up = one("bots.up.zdemo1")
            XCTAssertTrue(up.waitForExistence(timeout: 30), "thumb up under a line")
            for _ in 0..<3 where !up.isHittable { app.swipeDown() }
            XCTAssertFalse(up.isSelected, "starts off")
            up.tap()
            sleep(2)
            XCTAssertTrue(one("bots.up.zdemo1").isSelected, "lit after tap, still lit after the reply")
            shot("a-\(ap)-liked")
            if ap == "light" {
                one("bots.up.zdemo1").tap()
                sleep(2)
                XCTAssertFalse(one("bots.up.zdemo1").isSelected, "second tap takes it back")
                XCTAssertTrue(one("bots.down.zdemo1").exists, "thumb down still there")
            }
        }
    }

    func testCases() {
        app.launchEnvironment = ["YIYE_PROBE495": "1"]
        launch("bots", "light")
        let row = one("bots.row.bdemo0001")
        XCTAssertTrue(row.waitForExistence(timeout: 30), "partner row")
        row.tap()
        let title = one("bots.title")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "window")
        title.tap()
        let c = app.staticTexts["先吃饭，再算钱。"]
        sleep(2)
        for _ in 0..<6 where !(c.exists && c.isHittable) { app.swipeUp() }
        XCTAssertTrue(c.exists, "case listed")
        XCTAssertFalse(app.staticTexts["撤回过的这条"].exists, "taken-back one hidden")
        shot("b-cases")
    }
}
