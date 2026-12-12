import XCTest

/// 388：工具箱里的「翻译」。大脑是假的（DemoTrans：回信写死、照片现画），界面、三条路的先后、画回原位都是真的
final class TransTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ screen: String, _ extra: [String] = []) {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", screen, "-YiyeLang", "en", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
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

    /// 等某个控件的字里出现 s
    private func has(_ e: XCUIElement, _ s: String, _ timeout: TimeInterval = 10) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if e.exists, (e.label + " " + (e.value as? String ?? "")).contains(s) { return true }
            usleep(250_000)
        } while Date() < end
        return false
    }

    /// 从工具箱进来：粘一段、收行话、长按一个词加进生词、打一段、按住说一段、方言库里有（能加能删）、翻过的里找得回来
    func testTextDialectHistory() {
        launch("list", ["-YiyeTransClip", "YES"])
        let box = app.buttons["Toolbox"].firstMatch
        check(box.waitForExistence(timeout: 8), "388-x-没有工具箱", "顶栏找不到工具箱")
        box.tap()
        let tool = app.buttons["tool.trans"]
        check(tool.waitForExistence(timeout: 3), "388-x-没有翻译", "工具箱里没有「翻译」")
        shot("388-1-工具箱")
        tool.tap()
        let paste = app.buttons["trans.paste"]
        check(paste.waitForExistence(timeout: 5), "388-x-没有粘贴", "剪贴板里有字，主按钮应该是粘贴")
        shot("388-2-打开")
        paste.tap()
        let result = app.textViews["trans.result"]
        check(has(result, "进给先降 20%"), "388-x-没翻出来", "粘了一段英文，没等到译文")
        check(has(app.staticTexts["trans.by"], "by Claude", 2), "388-x-谁翻的", "应该写 by Claude：\(app.staticTexts["trans.by"].label)")
        shot("388-3-译文")
        let keep = app.buttons["trans.keep"]
        check(keep.waitForExistence(timeout: 2), "388-x-没有收进", "有新行话，没有「收进方言库」")
        keep.tap()
        check(app.staticTexts["Kept"].waitForExistence(timeout: 3), "388-x-没收", "点了收进方言库，没变成收好了")
        // 原文上长按 drill：选中它，菜单第一项是「加进生词」；点一下才是回去改。机器卡的时候手指抬了长按才轮到算，那一下会空：最多按三回
        let drill = app.textViews["trans.source"].coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 128, dy: 11))
        let add = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Add to words")).firstMatch
        for _ in 0..<3 where !add.exists {
            drill.press(forDuration: 1.2)
            _ = add.waitForExistence(timeout: 3)
        }
        check(add.exists, "388-x-没有生词", "长按一个英文词，菜单里没有「加进生词」")
        shot("388-c-长按一个词")
        add.tap()
        check(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "repeats a grade")).firstMatch.waitForExistence(timeout: 5), "388-x-没加进去", "点了「加进生词」没有提示")
        // 点一下原文（选中的先收起，再点一下）：回去改；一个字没改又点翻译，原样摆回来
        let source = app.textViews["trans.source"], input = app.textViews["trans.input"]
        source.tap()
        if !input.waitForExistence(timeout: 2) { source.tap() }
        check(has(input, "run-out before lunch", 4), "388-x-改不了", "点一下原文，没带着原文回到输入框")
        app.buttons["trans.go"].tap()
        check(has(result, "进给先降 20%", 4), "388-x-没摆回来", "没改字又点翻译，没看到刚才的译文")

        app.buttons["trans.next"].tap()
        check(input.waitForExistence(timeout: 3), "388-x-没回到空的", "点「再来一条」没回到输入框")
        input.tap()
        input.typeText("Check run-out before start")
        shot("388-a-打字")
        app.buttons["trans.go"].tap()
        check(has(result, "先打一下跳动"), "388-x-打字没翻", "打的字没翻出来")
        app.buttons["trans.copy"].tap()
        check(app.staticTexts["Copied"].waitForExistence(timeout: 5), "388-x-没拷", "点复制没有提示")
        app.descendants(matching: .any)["trans.mic"].firstMatch.press(forDuration: 1)         // 没有话筒：装作听见一句中文
        check(has(result, "too much run-out"), "388-x-说话没翻", "按住话筒再松开，没翻出英文")

        app.buttons["trans.dialect"].tap()
        check(app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "trans.word", "崩刃")).firstMatch.waitForExistence(timeout: 4),
              "388-x-库里没有", "刚收的行话不在方言库里")
        shot("388-4-方言库")
        app.buttons["trans.word.add"].tap()                                                  // 自己加一条
        let from = app.textFields["trans.word.from"]
        check(from.waitForExistence(timeout: 3), "388-x-加不了", "点加号没弹出来")
        from.tap()
        from.typeText("DWELL")
        app.textFields["trans.word.to"].tap()
        app.textFields["trans.word.to"].typeText("pause")
        shot("388-b-加一条")
        app.buttons["trans.word.save"].tap()
        let added = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "trans.word", "DWELL")).firstMatch
        check(added.waitForExistence(timeout: 4), "388-x-没加上", "加的那条不在库里")
        added.swipeLeft()                                                                    // 左滑删：滑到底直接删，没到底点「Delete」
        let del = app.buttons["Delete"].firstMatch
        if del.waitForExistence(timeout: 1.5) { del.tap() }
        check(added.waitForNonExistence(timeout: 4), "388-x-没删掉", "左滑删了还在")
        app.buttons["trans.back"].firstMatch.tap()

        app.buttons["trans.history"].tap()
        let rows = app.buttons.matching(identifier: "trans.entry")
        check(rows.firstMatch.waitForExistence(timeout: 4), "388-x-没历史", "翻过的是空的")
        check(rows.count >= 7, "388-x-历史少了", "应该有刚翻的三条和原来的四条，只有 \(rows.count) 条")
        shot("388-5-翻过的")
        rows.element(boundBy: 2).tap()
        check(has(result, "进给先降 20%"), "388-x-点不回去", "点开翻过的一条，没回到那次结果")
    }

    /// 拍一张（直连不通，大管家顶上）：中文画回原位，点一行出小卡，每把刀在干嘛点开有原注释，存便签
    func testPhotoInPlace() {
        launch("trans", ["-YiyeTransRoad", "butler"])
        let cam = app.buttons["trans.camera"]
        check(cam.waitForExistence(timeout: 8), "388-x-没有相机", "翻译页没打开，或者没有相机")
        cam.tap()
        let tool = app.buttons["trans.tool.0"]
        check(tool.waitForExistence(timeout: 15), "388-x-照片没翻", "拍了照，没等到「这几把刀在干嘛」")
        check(has(app.staticTexts["trans.by"], "by the butler", 3), "388-x-大管家没顶上", "直连不通，应该写 by the butler：\(app.staticTexts["trans.by"].label)")
        usleep(600_000)
        shot("388-6-照片")
        let line = app.buttons["trans.line.2"]
        check(line.waitForExistence(timeout: 3), "388-x-没有行", "照片上认出的行点不到")
        line.tap()
        let to = app.staticTexts["trans.card.to"]
        check(to.waitForExistence(timeout: 3) && to.label.contains("粗铣外形"), "388-x-没小卡", "点 T5 那行，没弹出带「粗铣外形」的小卡")
        shot("388-7-点一行")
        line.tap()
        app.scrollViews["trans.picture"].firstMatch.press(forDuration: 0.8)                  // 按住看原文：松手还在、没卡死
        check(app.buttons["trans.shootAgain"].exists, "388-x-按住后坏了", "按住照片再松手，底下的按钮没了")
        app.swipeUp()
        tool.tap()
        check(has(tool, "12MM EM ROUGH OD", 3), "388-x-没有原注释", "点开 T5，没看到原来那行注释")
        shot("388-8-刀具")
        app.swipeDown()
        let note = app.buttons["trans.note"]
        note.tap()
        let end = Date().addingTimeInterval(6)
        while !note.isSelected, Date() < end { usleep(250_000) }
        check(note.isSelected, "388-x-没存便签", "点存成便签，没变成存好了")
    }

    /// 直连、大管家都不通 → 系统翻译：自动换，底下小字写谁翻的；全不通也有一句人话和「再翻一次」。大管家顶上的那种在照片那条里看
    func testRoadsFallBack() {
        launch("trans-text", ["-YiyeTransRoad", "system", "-YiyeTransOffline", "YES"])
        check(has(app.staticTexts["trans.by"], "offline", 15), "388-x-系统没顶上", "大管家也不在，应该写 iPhone translation · offline")
        launch("trans-text", ["-YiyeTransRoad", "fail"])
        check(app.staticTexts["trans.trouble"].waitForExistence(timeout: 15), "388-x-没说话", "三条路都不通，应该有一句人话")
        check(app.buttons["trans.retry"].exists, "388-x-没有再翻", "三条路都不通，应该有「再翻一次」")
        shot("388-9-都不通")
    }
}
