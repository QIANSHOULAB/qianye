import XCTest

/// 922：听力里点一下，界面不许僵。12-23 他手机一天报了 4 回「便签列表卡了 0.6～1.1 秒」，根在放音：开音频会话（接着蓝牙耳机
/// 要一秒左右）、开文件、起播都在主线程上做。照他手机上的量搭（-YiyeScreen listen-heavy），开会话装成真机那么慢（YIYE_SLOW922=0.9 秒），
/// App 自己的看门狗（StallWatch，测试里门槛 0.1 秒）一回一行写进 YIYE_STALL922 那个文件：毫秒、在哪、刚点了什么、卡在哪个函数。
/// 点播放、暂停、接着放、换下一篇，任何一下 ONE 自己的代码把主线程占过 0.5 秒（他手机上报卡顿的那条线）就算没过。
/// 云端机器自己也会顿（系统打日志、读屏数控件，见过 13 秒）：卡着的时候每 0.1 秒读一回栈，只按栈里有 ONE 自己函数的那几回折算
final class ListenStallTests: XCTestCase {
    private var app: XCUIApplication!
    private var file = ""
    /// 毫秒
    private let cap = 500

    override func setUpWithError() throws { continueAfterFailure = true }

    private func launch(_ screen: String) {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", screen, "-YiyeLang", "en", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        let dir = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"] ?? ""
        file = ((dir.isEmpty ? NSTemporaryDirectory() : dir) as NSString).appendingPathComponent("922-卡顿-\(screen).txt")
        try? FileManager.default.removeItem(atPath: file)
        a.launchEnvironment["YIYE_STALL922"] = file
        a.launchEnvironment["YIYE_SLOW922"] = "0.9"
        a.launch()
        app = a
        sleep(9)                                            // 造那一堆数据；看门狗头 5 秒也不算
    }

    private func lines() -> [String] {
        ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    private func note(_ s: String) {
        let old = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
        try? (old + "== \(s)\n").write(toFile: file, atomically: true, encoding: .utf8)
    }

    /// 点一下、等两秒，这一下里主线程最长卡了多久
    @discardableResult private func step(_ name: String, capped: Bool = true, wait: UInt32 = 2, _ f: () -> Void) -> Int {
        note(name)
        let skip = lines().count
        f()
        sleep(wait)
        let new = Array(lines().dropFirst(skip))
        // 一回卡顿一行（毫秒打头），后面跟着「  · 栈」若干行
        var worst = 0, at = 0
        while at < new.count {
            guard let ms = Int(new[at].split(separator: " ").first ?? "") else { at += 1; continue }
            var stacks = [new[at]]
            at += 1
            while at < new.count, new[at].hasPrefix("  · ") { stacks.append(new[at]); at += 1 }
            worst = max(worst, ms * stacks.filter(ours).count / stacks.count)
        }
        if capped { XCTAssertLessThan(worst, cap, "922 \(name)：ONE 自己占了主线程 \(worst) 毫秒：\(new.prefix(8).joined(separator: " | "))") }
        return worst
    }

    /// 这一回的栈里有没有 ONE 自己的函数（App 的入口谁都有，不算）
    private func ours(_ line: String) -> Bool {
        // 栈一长尾巴会被截掉，入口的名字可能只剩前半截
        line.components(separatedBy: "Yiye $s").dropFirst().contains { !$0.hasPrefix("4Yiye0A3A") && !"4Yiye0A3A".hasPrefix($0) }
    }

    private func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }

    func testNews() {
        launch("listen-heavy")
        XCTAssertTrue(app.buttons["bar.listen"].waitForExistence(timeout: 20))
        step("打开听力") { app.buttons["bar.listen"].tap() }
        let first = app.buttons["listen.row.Heavy 1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        step("点第一篇") { first.tap() }
        XCTAssertEqual(first.value as? String, "playing")
        step("暂停") { button("Pause").tap() }
        step("接着放") { button("Play").tap() }
        step("换下一篇") { button("Next").tap() }
        XCTAssertEqual(app.buttons["listen.row.Heavy 2"].value as? String, "playing")
        step("还没开好就停", wait: 3) { button("Next").tap(); button("Pause").tap() }
        XCTAssertEqual(button("Play").exists, true, "开着的时候点了停，开好以后不该自己放起来")
        step("往下翻") { app.swipeUp(velocity: .slow); app.swipeUp(velocity: .slow) }
    }

    func testBook() {
        launch("listen-heavy-book")
        let part = app.buttons["book.part.2.5"]
        XCTAssertTrue(part.waitForExistence(timeout: 20))
        step("点一段") { part.tap() }
        XCTAssertEqual(part.value as? String, "playing")
        step("换下一段") { button("Next").tap() }
        step("回书架") { app.buttons["listen.shelf"].tap() }
        step("点新闻") { app.buttons["News"].firstMatch.tap() }
    }
}
