import XCTest

/// 388：工具箱里的「翻译」。大脑是假的（DemoTrans：回信写死、照片现画），界面、三条路的先后、画回原位都是真的
final class TransTests: XCTestCase {
    private var app: XCUIApplication!

    /// 458：ONE 删东西统一是右划扔：从三成处起手，慢慢往右拖屏幕宽的六成，停一下松手
    private func swipeTrash(_ e: XCUIElement) {
        let from = e.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let w = app.windows.firstMatch.frame.width
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: w * 0.6, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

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
        check(!app.staticTexts["trans.autoCopied"].exists, "403-x-中文也拷了", "翻成中文的不该自动进剪贴板")
        app.buttons["trans.copy"].tap()
        check(app.staticTexts["Copied"].waitForExistence(timeout: 5), "388-x-没拷", "点复制没有提示")
        app.descendants(matching: .any)["trans.mic"].firstMatch.press(forDuration: 1)         // 没有话筒：装作听见一句中文
        check(has(result, "too much run-out"), "388-x-说话没翻", "按住话筒再松开，没翻出英文")
        check(app.staticTexts["trans.autoCopied"].waitForExistence(timeout: 3), "403-x-没自动拷", "翻成英文，底下没写已复制")
        check(!app.buttons["trans.mic.lang"].exists, "403-x-还有中EN", "话筒旁边的中/EN 该拿掉")
        shot("403-1-自动拷")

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
        swipeTrash(added)                                                                    // 458：右划扔
        check(added.waitForNonExistence(timeout: 4), "388-x-没删掉", "右划扔了还在")
        app.buttons["trans.back"].firstMatch.tap()

        app.buttons["trans.history"].tap()
        let rows = app.buttons.matching(identifier: "trans.entry")
        check(rows.firstMatch.waitForExistence(timeout: 4), "388-x-没历史", "翻过的是空的")
        check(rows.count >= 7, "388-x-历史少了", "应该有刚翻的三条和原来的四条，只有 \(rows.count) 条")
        shot("388-5-翻过的")
        rows.element(boundBy: 2).tap()
        check(has(result, "进给先降 20%"), "388-x-点不回去", "点开翻过的一条，没回到那次结果")
    }

    /// 拍一张通知（直连不通，大管家顶上）：中文画回原位，点一行出小卡，存便签
    func testPhotoInPlace() {
        launch("trans", ["-YiyeTransRoad", "butler"])
        let cam = app.buttons["trans.camera"]
        check(cam.waitForExistence(timeout: 8), "388-x-没有相机", "翻译页没打开，或者没有相机")
        cam.tap()
        check(has(app.staticTexts["trans.by"], "by the butler", 15), "388-x-大管家没顶上", "直连不通，应该写 by the butler：\(app.staticTexts["trans.by"].label)")
        usleep(600_000)
        shot("388-6-照片")
        let line = app.buttons["trans.line.4"]
        check(line.waitForExistence(timeout: 3), "388-x-没有行", "照片上认出的行点不到")
        line.tap()
        let to = app.staticTexts["trans.card.to"]
        check(to.waitForExistence(timeout: 3) && to.label.contains("主轴上别留刀"), "388-x-没小卡", "点那一行，没弹出带译文的小卡")
        shot("388-7-点一行")
        line.tap()
        app.scrollViews["trans.picture"].firstMatch.press(forDuration: 0.8)                  // 按住看原文：松手还在、没卡死
        check(app.buttons["trans.shootAgain"].exists, "388-x-按住后坏了", "按住照片再松手，底下的按钮没了")
        app.swipeUp()
        check(has(app.textViews["trans.result"], "FM-204", 3), "403-x-整页不全", "整页译文里，不用翻的那行也得在")
        app.swipeDown()
        let note = app.buttons["trans.note"]
        note.tap()
        let end = Date().addingTimeInterval(6)
        while !note.isSelected, Date() < end { usleep(250_000) }
        check(note.isSelected, "388-x-没存便签", "点存成便签，没变成存好了")
    }

    /// 403 拍机床程序：只有每把刀一张卡，照片上换刀那行旁边一个小标签，点了出那把刀；坐标、机床自己的字不翻、点了没反应
    func testProgramOnlyTools() {
        launch("trans", ["-YiyeTransPage", "screen"])
        let cam = app.buttons["trans.camera"]
        check(cam.waitForExistence(timeout: 8), "403-x-没有相机", "翻译页没打开，或者没有相机")
        cam.tap()
        let tag = app.buttons["trans.tag.2"]
        check(tag.waitForExistence(timeout: 15), "403-x-没标签", "换刀那行旁边没有小标签")
        check(tag.label == "端铣刀·外形", "403-x-标签不对", tag.label)
        for i in [0, 1, 3, 4, 6, 8, 10, 11] { check(!app.buttons["trans.tag.\(i)"].exists, "403-x-多了标签", "第 \(i) 行不是换刀，不该有标签") }
        check(!app.textViews["trans.result"].exists, "403-x-有整页译文", "程序照片不该有整页译文")
        shot("403-2-机床程序")
        let what = app.staticTexts["trans.card.what"]
        app.buttons["trans.line.3"].tap()                                                    // 坐标那行：没反应
        check(!what.waitForExistence(timeout: 1.5), "403-x-坐标有卡", "点坐标那行不该出卡")
        tag.tap()
        check(what.waitForExistence(timeout: 3) && what.label.contains("粗铣外形"), "403-x-没刀卡", "点小标签，没弹出那把刀")
        shot("403-3-点标签")
        tag.tap()
        app.swipeUp()
        let first = app.descendants(matching: .any)["trans.tool.0"].firstMatch
        check(first.waitForExistence(timeout: 3) && first.label.contains("T5"), "403-x-没有刀", "底下没有每把刀一张卡")
        check(app.descendants(matching: .any)["trans.tool.3"].firstMatch.exists && !app.descendants(matching: .any)["trans.tool.4"].firstMatch.exists, "403-x-刀数不对", "四把刀就四张卡")
        for s in ["FANUC", "G54", "HNDL", "坐标", "主轴转速"] {
            let hit = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch
            check(!hit.exists, "403-x-讲了别的", "底下不该出现「\(s)」")
        }
        shot("403-4-刀卡")
        check(app.staticTexts["FACE MILL"].waitForExistence(timeout: 3), "416-x-没行话", "程序这页底下没有行话")     // 416 喇叭念的就是这几条（念什么归单测）
        shot("416-程序页行话")
    }

    /// 420 中文的机床画面：翻成英文，状态栏的编号不进译文，这页的 CNC 词自己收进了方言库（打着勾）
    func testChineseMachineScreen() {
        launch("trans", ["-YiyeTransPage", "service"])
        let cam = app.buttons["trans.camera"]
        check(cam.waitForExistence(timeout: 8), "420-x-没有相机", "翻译页没打开，或者没有相机")
        cam.tap()
        let out = app.textViews["trans.result"]
        check(has(out, "Maintenance cycle", 20), "420-x-没译成英文", "中文画面该翻成英文")
        check(!has(out, "4142", 1) && !has(out, "N00090", 1), "420-x-编号进了译文", "状态栏的编号不该在整页译文里")
        app.swipeUp()
        check(app.staticTexts["Grease"].waitForExistence(timeout: 3), "420-x-没有行话", "这页的行话没列出来")
        check(!app.buttons["trans.keep"].exists, "420-x-还要点收", "自己收进库了，不该还有「收进方言库」")
        shot("420-中文机床画面")
    }

    /// 403 连拍四张：小图四个、记号对；点第 2 张大图换；排着队的长按能删
    func testQueue() {
        launch("trans", ["-YiyeTransPace", "6"])
        let cam = app.buttons["trans.camera"], more = app.buttons["trans.shootAgain"]
        check(cam.waitForExistence(timeout: 8), "403-x-没有相机", "翻译页没打开，或者没有相机")
        cam.tap()
        for n in 2...4 {
            check(more.waitForExistence(timeout: 5), "403-x-不能接着拍", "拍完第 \(n - 1) 张，没有「再拍一张」")
            more.tap()
        }
        let thumbs = (0..<4).map { app.buttons["trans.thumb.\($0)"] }
        check(thumbs[3].waitForExistence(timeout: 5), "403-x-小图不够", "拍了四张，小图没有四个")
        check(thumbs[3].isSelected, "403-x-没摆最新的", "大图应该是刚拍的那张")
        check(thumbs[3].label.contains("in line"), "403-x-没排队", "第四张该在排队：\(thumbs[3].label)")
        check(app.descendants(matching: .any)["trans.queued"].firstMatch.exists, "403-x-没写排第几", "排着队的，大图底下要写排第几")
        shot("403-5-连拍")
        check(has(thumbs[0], "done", 20), "403-x-第一张没好", "第一张一直没翻好：\(thumbs[0].label)")
        thumbs[1].tap()                                                                      // 第二张是机床程序
        check(thumbs[1].isSelected && !thumbs[3].isSelected, "403-x-没换", "点第二张，选中的没换过去")
        check(app.buttons["trans.tag.2"].waitForExistence(timeout: 20), "403-x-大图没换", "点第二张，大图没换成机床程序")
        shot("403-6-点第二张")
        check(has(thumbs[3], "done", 40), "403-x-没翻完", "第四张一直没翻好：\(thumbs[3].label)")
        thumbs[3].press(forDuration: 1.2)
        let del = app.buttons["Delete"].firstMatch
        check(del.waitForExistence(timeout: 4), "403-x-长按没菜单", "长按小图没有「删掉」")
        shot("403-7-长按小图")
        del.tap()
        check(thumbs[3].waitForNonExistence(timeout: 4), "403-x-没删掉", "删了还有四张")
        check(thumbs[1].isSelected, "403-x-删别的也换了", "删的不是大图那张，大图不该动")
        app.buttons["trans.close"].firstMatch.tap()
        let box = app.buttons["Toolbox"].firstMatch                                          // 关了再开：停在最后看的那张
        check(box.waitForExistence(timeout: 5), "403-x-没关掉", "关了翻译页，没回到便签列表")
        box.tap()
        app.buttons["tool.trans"].tap()
        check(thumbs[1].waitForExistence(timeout: 5) && thumbs[1].isSelected, "403-x-没停在那张", "重新打开，没停在最后看的那张")
    }

    /// 403 相机上的目标语言：默认自动，选了日语，拍出来上头写着，按钮记得住；说一句带「翻成印尼语」的，译文上头写着
    func testTongue() {
        launch("trans", ["-YiyeTransCamera", "YES"])
        let cam = app.buttons["trans.camera"]
        check(cam.waitForExistence(timeout: 8), "403-x-没有相机", "翻译页没打开，或者没有相机")
        cam.tap()
        let lang = app.buttons["trans.tongue.pick"]
        check(lang.waitForExistence(timeout: 5), "403-x-没有语言钮", "相机上没有目标语言按钮")
        check(lang.label.contains("Auto"), "403-x-不是自动", "默认该是自动：\(lang.label)")
        lang.tap()
        let ja = app.buttons["Japanese"].firstMatch
        check(ja.waitForExistence(timeout: 4), "403-x-没菜单", "点开没有日语")
        shot("403-8-选语言")
        ja.tap()
        check(has(lang, "Japanese", 4), "403-x-没选上", "选了日语，按钮没变：\(lang.label)")
        app.buttons["Shoot"].firstMatch.tap()
        check(has(app.staticTexts["trans.tongue"], "Japanese", 20), "403-x-没拍成日语", "相机上选了日语，拍出来上头没写")
        launch("trans-speak")
        check(has(app.staticTexts["trans.tongue"], "Indonesian", 15), "403-x-没写印尼语", "说了翻成印尼语，译文上头没写")
        check(!has(app.textViews["trans.result"], "翻成", 1), "403-x-指令进了译文", "那句指令不该在译文里")
        check(app.staticTexts["trans.autoCopied"].exists, "403-x-印尼语没拷", "翻成印尼语也该自动拷")
        shot("403-9-翻成印尼语")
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
