import XCTest

/// quick388 专用，不进 main：照正式测试那段流程走到「长按一个词」，连着五回，把按下、抬起、选中、主线程卡多久都记下来
final class ProbeTests: XCTestCase {
    private var app: XCUIApplication!
    private var dir: String { ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"] ?? "" }

    private func note(_ s: String) {
        print("PROBE \(s)")
        guard !dir.isEmpty else { return }
        let u = URL(fileURLWithPath: dir).appendingPathComponent("probe.txt")
        let old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""
        try? (old + s + "\n").write(to: u, atomically: true, encoding: .utf8)
    }

    private func shot(_ name: String) {
        guard !dir.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    private var menu: XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Add to words")).firstMatch }

    private func flow(_ n: Int) {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "list", "-YiyeLang", "en", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-YiyeTransClip", "YES"]
        a.launchEnvironment["YIYE_PROBE"] = dir + "/ev-\(n).txt"
        a.launch()
        app = a
        a.buttons["Toolbox"].firstMatch.tap()
        a.buttons["tool.trans"].tap()
        a.buttons["trans.paste"].tap()
        XCTAssertTrue(a.textViews["trans.result"].waitForExistence(timeout: 20))
        a.buttons["trans.keep"].tap()
        XCTAssertTrue(a.staticTexts["Kept"].waitForExistence(timeout: 5))
        var line = "flow \(n):"
        for k in 1...3 {
            a.textViews["trans.source"].coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 128, dy: 11)).press(forDuration: 1.2)
            let ok = menu.waitForExistence(timeout: 4)
            line += " press\(k)=\(ok ? "menu" : "NONE")"
            if ok { break }
            shot("flow\(n)-\(k)")
        }
        note(line)
    }

    func test1() { flow(1) }
    func test2() { flow(2) }
    func test3() { flow(3) }
    func test4() { flow(4) }
    func test5() { flow(5) }
}
