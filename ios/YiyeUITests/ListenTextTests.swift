import XCTest

/// 222：听力原文页。点一下一个词出卡片、点两下整句、点卡片外收起、「跟着放」开关、翻不了说为什么。
/// Demo 里翻译是假的（模拟器里系统翻译不能用）：Bitcoin → 比特币。
final class ListenTextTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "listen-text", "-YiyeLang", "en", "-YiyeAppearance", "light",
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

    private func waitValue(_ e: XCUIElement, _ v: String, _ timeout: TimeInterval) -> Bool {
        let ex = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", v), object: e)
        return XCTWaiter().wait(for: [ex], timeout: timeout) == .completed
    }

    private func waitLabel(_ e: XCUIElement, _ v: String, _ timeout: TimeInterval) -> Bool {
        let ex = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", v), object: e)
        return XCTWaiter().wait(for: [ex], timeout: timeout) == .completed
    }

    private func waitGone(_ e: XCUIElement, _ timeout: TimeInterval) -> Bool {
        let ex = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: e)
        return XCTWaiter().wait(for: [ex], timeout: timeout) == .completed
    }

    /// 第二句「Bitcoin fell below 62,000 dollars on Monday.」开头那个词上的一点
    private func firstWord() -> XCUICoordinate {
        let line = app.textViews["listen.line.1"]
        check(line.waitForExistence(timeout: 10), "222-00-没有原文", "原文页里找不到第二句")
        return line.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 36, dy: 17))
    }

    private var word: XCUIElement { app.staticTexts["listen.card.word"] }
    private var meaning: XCUIElement { app.staticTexts["listen.card.meaning"] }
    private var play: XCUIElement { app.buttons["listen.card.play"] }

    func testTapWordThenClose() {
        launch()
        firstWord().tap()
        check(word.waitForExistence(timeout: 5), "222-01-点词没卡片", "点一下词应该弹卡片")
        check(word.label == "Bitcoin", "222-02-词不对", "点开头应该选中 Bitcoin：\(word.label)")
        check(meaning.waitForExistence(timeout: 5) && meaning.label == "比特币", "222-03-没意思", "卡片上应该有中文意思")
        let hard = app.buttons["listen.card.hard"], known = app.buttons["listen.card.known"]
        check(hard.exists && known.exists && play.exists, "222-04-按钮不齐", "卡片上要有难词、已掌握、从这句放")
        check(!app.buttons["listen.card.loop"].exists, "222-05-词卡多了循环", "单句循环只在整句的卡片上")
        shot("222-词卡")
        known.tap()
        check(waitValue(known, "on", 5), "222-06-点了没记", "点「已掌握」应该打勾")
        // 点卡片外面（标题）：收起
        app.staticTexts["listen.sheetTitle"].tap()
        check(waitGone(word, 5), "222-07-收不起", "点卡片外面应该收起")
        // 点词不跳句，「从这句放」才跳；点了卡片收起
        firstWord().tap()
        check(play.waitForExistence(timeout: 5), "222-08-再点没卡片", "再点词应该又弹卡片")
        play.tap()
        check(waitGone(word, 5), "222-09-放了没收", "点「从这句放」卡片应该收起")
    }

    func testDoubleTapSentence() {
        launch()
        firstWord().doubleTap()
        let loop = app.buttons["listen.card.loop"]
        check(loop.waitForExistence(timeout: 5), "222-11-点两下没句卡", "点两下应该弹整句的卡片")
        check(!word.exists, "222-12-还是词卡", "整句的卡片上不该只有一个词")
        check(meaning.waitForExistence(timeout: 5) && meaning.label.hasPrefix("周一"), "222-13-没整句意思", "应该给整句的中文意思：\(meaning.exists ? meaning.label : "-")")
        check(play.exists, "222-14-没有从这句放", "整句的卡片要有「从这句放」")
        check(!app.menuItems["Hard word"].exists, "222-15-系统菜单冒出来", "点两下不该弹系统选词菜单")
        shot("222-句卡")
        loop.tap()
        check(waitValue(loop, "on", 5), "222-16-循环没开", "点「单句循环」应该亮着")
        loop.tap()
        check(waitValue(loop, "off", 5), "222-17-循环关不掉", "再点一下应该解开")
        play.tap()
        check(waitGone(loop, 5), "222-18-放了没收", "点「从这句放」卡片应该收起")
    }

    func testFollowSwitch() {
        launch()
        let follow = app.buttons["listen.follow"]
        check(follow.waitForExistence(timeout: 10), "222-21-没有开关", "底下那排没有「跟着放」")
        check(follow.value as? String == "on", "222-22-默认没开", "「跟着放」默认开着")
        follow.tap()
        check(waitValue(follow, "off", 5), "222-23-关不掉", "点一下应该关掉")
        shot("222-跟着放关了")
        follow.tap()
        check(waitValue(follow, "on", 5), "222-24-开不回来", "再点一下应该开回来")
    }

    func testNoLanguagePack() {
        launch(["-YiyeNoTranslate", "YES"])
        firstWord().tap()
        let note = app.staticTexts["listen.card.note"]
        check(note.waitForExistence(timeout: 5), "222-31-没说为什么", "翻不了应该在卡片里说为什么")
        check(note.label.contains("language pack"), "222-32-原因不对", "应该说语言包没下：\(note.label)")
        check(app.buttons["listen.card.retry"].exists, "222-33-没有再翻一次", "应该给「再翻一次」")
        check(app.buttons["listen.card.known"].exists, "222-34-按钮没了", "翻不了也能标词")
        shot("222-翻不了")
    }

    /// 353：原文页底下的播放/暂停：放着显示暂停，点一下停、再点接着放；两边（播放页）状态一样
    func testSheetPlayPause() {
        launch()
        let b = app.buttons["listen.sheetPlay"]
        check(b.waitForExistence(timeout: 10), "353-01-没有播放钮", "底下那排没有播放/暂停")
        // 382：一打开就是全屏（标题贴着屏幕上头）
        let title = app.staticTexts["listen.sheetTitle"]
        let screen = app.windows.firstMatch.frame.height
        check(title.waitForExistence(timeout: 5) && title.frame.minY < screen * 0.25, "382-01-不是全屏", "原文页一打开应该是全屏：标题在 \(title.frame.minY) / \(screen)")
        check(b.label == "Pause", "353-02-放着没显示暂停", "在放的这篇应该显示暂停：\(b.label)")
        shot("353-原文页底栏")
        b.tap()
        check(waitLabel(b, "Play", 5), "353-03-点暂停没变播放", "暂停后应该显示播放：\(b.label)")
        b.tap()
        check(waitLabel(b, "Pause", 5), "353-04-点播放没变暂停", "再点应该接着放：\(b.label)")
        let loop = app.buttons["listen.loopOne"]
        check(loop.exists, "353-05-单句循环没了", "底下那排还要有单句循环")
        loop.tap()
        check(waitValue(loop, "on", 5), "353-06-循环没开", "点单句循环应该亮")
        b.tap()
        b.tap()
        check(loop.value as? String == "on", "353-07-暂停后循环没了", "暂停再播放，单句循环还应锁着")
        // 382：往下拉还能停在半屏
        let grab = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grab.press(forDuration: 0.05, thenDragTo: grab.withOffset(CGVector(dx: 0, dy: screen * 0.4)), withVelocity: .slow, thenHoldForDuration: 0.3)
        sleep(1)
        shot("382-拉成半屏")
        check(title.exists && title.frame.minY > screen * 0.35, "382-02-拉不成半屏", "往下拉应该停在半屏：标题在 \(title.frame.minY) / \(screen)")
    }

    /// 卡片会盖住它下面的句子：挑一句没被卡片盖住的（不是 avoid 那句），回它开头那个词上的一点
    private func clearWord(avoid: Int) -> XCUICoordinate? {
        var card = word.frame.union(meaning.frame).union(play.frame)
        card = card.insetBy(dx: -30, dy: -30)
        for i in 0...4 where i != avoid {
            let tv = app.textViews["listen.line.\(i)"]
            if tv.exists, tv.isHittable, !tv.frame.intersects(card) {
                return tv.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 28, dy: 17))
            }
        }
        return nil
    }

    /// 356：卡片开着，点框外（别句的词、点两下、长按）只收卡片；再点一下才照常出新卡片；底下按钮一下就生效
    func testCardOpenTapOutsideOnlyCloses() {
        launch()
        let loopCard = app.buttons["listen.card.loop"]

        // 点别句的词：只收
        firstWord().tap()
        check(word.waitForExistence(timeout: 5), "356-01-没出卡片", "点词应该出卡片")
        guard let other = clearWord(avoid: 1) else { return check(false, "356-00-没有没被盖住的句", "找不到卡片外的句子") }
        other.tap()
        check(waitGone(word, 5), "356-02-没收", "卡片开着点别句的词应该收卡片")
        sleep(1)
        check(!word.exists && !loopCard.exists, "356-03-冒出新卡片", "收卡片的这一下不该弹新卡片")
        other.tap()
        check(word.waitForExistence(timeout: 5), "356-04-再点没卡片", "下一下才照常弹那个词的卡片")

        // 开着点两下别句：只收
        let third = clearWord(avoid: -1) ?? other
        third.doubleTap()
        check(waitGone(word, 5), "356-06-点两下没收", "卡片开着点两下别处应该收卡片")
        sleep(1)
        check(!word.exists && !loopCard.exists, "356-07-点两下冒出新卡片", "点两下收卡片后不该再出卡片")

        // 开着长按别句：只收，没有选中
        firstWord().tap()
        check(word.waitForExistence(timeout: 5), "356-08-没出卡片", "点词应该出卡片")
        guard let far = clearWord(avoid: 1) else { return check(false, "356-08b-没有句", "找不到卡片外的句子") }
        far.press(forDuration: 1.2)
        check(waitGone(word, 5), "356-09-长按没收", "卡片开着长按别句应该收卡片")
        sleep(1)
        check(!word.exists && !loopCard.exists, "356-10-长按冒出新卡片", "长按收卡片后不该出卡片")
        check(!app.menuItems["Copy"].exists, "356-11-冒出系统菜单", "长按收卡片时不该选中、弹菜单")

        // 卡片没开：点词照旧；底下按钮一下就生效、顺手收卡片
        firstWord().tap()
        check(word.waitForExistence(timeout: 5), "356-12-没开时点词没卡片", "卡片没开时点词照旧")
        check(play.exists, "356-13-没有从这句放", "卡片里要有「从这句放」")
        let loop = app.buttons["listen.loopOne"]
        loop.tap()
        check(waitGone(word, 5), "356-14-底栏没收卡片", "点底下按钮应该顺手收卡片")
        check(waitValue(loop, "on", 5), "356-15-底栏一下没生效", "卡片开着点底下单句循环，一下就该生效")
    }
}
