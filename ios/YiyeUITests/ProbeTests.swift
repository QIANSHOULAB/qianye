import XCTest

/// quick388 专用，不进 main：长按选词，老写法（-YiyeOldTap YES）和新写法各按几种时长，看菜单出不出来
final class ProbeTests: XCTestCase {
    private var app: XCUIApplication!

    private func note(_ s: String) {
        print("PROBE \(s)")
        guard let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty else { return }
        let u = URL(fileURLWithPath: dir).appendingPathComponent("probe.txt")
        let old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""
        try? (old + s + "\n").write(to: u, atomically: true, encoding: .utf8)
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"], !dir.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    private func open(_ extra: [String]) -> XCUIElement {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "trans-text", "-YiyeLang", "en", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        a.launch()
        app = a
        XCTAssertTrue(a.textViews["trans.result"].waitForExistence(timeout: 30))
        sleep(1)
        return a.textViews["trans.source"]
    }

    private var menu: XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Add to words")).firstMatch }

    private func hold(_ s: XCUIElement, _ seconds: Double) -> Bool {
        s.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 128, dy: 11)).press(forDuration: seconds)
        return menu.waitForExistence(timeout: 3)
    }

    private func round(_ name: String, _ extra: [String]) {
        var line = name
        for d in [0.6, 0.8, 1.2] {
            let s = open(extra)
            let ok = hold(s, d)
            line += "  \(d)s=\(ok ? "menu" : "NONE")"
            if !ok { line += app.textViews["trans.input"].exists ? "(edit)" : "(stay)" }
        }
        note(line)
    }

    func test1Old() { round("old", ["-YiyeOldTap", "YES"]) }
    func test2New() { round("new", []) }

    /// 提示条（5 秒）没了以后，选中的字和菜单还在不在
    func test3MenuOutlivesToast() {
        let s = open([])
        app.buttons["trans.keep"].tap()
        let ok = hold(s, 1.2)
        let undo = app.buttons["Undo"]
        let seen = undo.exists
        let gone = undo.waitForNonExistence(timeout: 12)
        sleep(1)
        note("toast: menu=\(ok) toast seen=\(seen) gone=\(gone) menu after=\(menu.exists)")
        shot("p-提示没了以后")
    }

    /// 点一下：回去改
    func test4TapEdits() {
        let s = open([])
        s.tap()
        note("tap edits: \(app.textViews["trans.input"].waitForExistence(timeout: 5))")
    }
}
