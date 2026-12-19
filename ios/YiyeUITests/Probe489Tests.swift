import XCTest

final class Probe489Tests: XCTestCase {
    private var app = XCUIApplication()

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    private func one(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func testDots() {
        app.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "book-progress", "-YiyeLang", "zh-Hans",
                               "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment = ["YIYE_PROBE489": "1"]
        app.launch()
        let dots = one("book.state.3")
        XCTAssertTrue(dots.waitForExistence(timeout: 40), "dot row")
        for _ in 0..<3 where !dots.isHittable { app.swipeUp() }
        XCTAssertFalse(one("book.line.3").exists, "words start hidden")
        dots.tap()
        XCTAssertTrue(one("book.line.3").waitForExistence(timeout: 5), "tap shows words")
        shot("a-told")
        dots.tap()
        sleep(1)
        XCTAssertFalse(one("book.line.3").exists, "tap again hides")
        let arrow = one("book.parts.5")
        for _ in 0..<4 where !(arrow.exists && arrow.isHittable) { app.swipeUp() }
        arrow.tap()
        sleep(1)
        XCTAssertTrue(one("book.line.5").exists, "arrow shows words too")
        shot("b-chips")
        // 点章名照旧是挑这一章
        let title = one("book.chapter.6")
        for _ in 0..<4 where !(title.exists && title.isHittable) { app.swipeUp() }
        title.tap()
        sleep(1)
        shot("c-picked")
    }
}
