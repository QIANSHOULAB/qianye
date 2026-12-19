import XCTest

/// 250 机器人：真点一遍。Demo 里是假大管家（0.5 秒回写好的话；群里一句分两封、故意倒着到）。
/// 1. 只有小书童时点开直接进它 → 右上小人图标进名单 → 建一个 → 聊一句 → 资料页左滑删一条记忆 → 删掉它 → 再点主页按钮又直接进小书童
/// 2. 名单里拉群 → 打 @ 点成员名 → 发一句 → 两条回话按序摆
/// 3. 提醒链接 yiye://group 直接进那个群
/// 4. 252：yiye://bot?id=&msg= 进掌眼的窗、滚到今天第一条（信故意倒着到）→ 图点开全屏、左滑下一张、长按存相册；深色看一眼
/// 5. 258：只剩 👎，设计图点了出「不留了 · 撤回」、几秒淡掉、灵感库里没了 → 资料页定时活开关、左滑删
/// 6. 256：新建页不往上推就点得到「建好」；缺名字、缺人设、重名、太长当场说；回信带 error 字还在；返回先问
/// 7. 258、261：名单页没有灵感库，进寄图机器人的窗、点右上 → 照片墙、种类、搜索 → 全屏（卡片字、左右滑、长按存、原网址）→ 不留、撤回 → 深色
final class BotsTests: XCTestCase {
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

    private func launch(_ screen: String, lang: String = "en", appearance: String = "light") {
        let a = XCUIApplication()
        let locale = lang == "en" ? "en_US" : "zh_CN"
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", screen, "-YiyeLang", lang, "-YiyeAppearance", appearance,
                             "-AppleLanguages", "(\(lang))", "-AppleLocale", locale]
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

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func containing(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// 排在下面的行，没滚到就不存在：往上推几下
    private func reach(_ e: XCUIElement) -> Bool {
        if e.waitForExistence(timeout: 6) { return true }
        for _ in 0..<5 {
            app.swipeUp()
            if e.waitForExistence(timeout: 2) { return true }
        }
        return false
    }

    /// 等它出来再点；被键盘挡着就往上推一下
    private func tap(_ id: String, _ name: String) {
        let e = any(id)
        check(reach(e), name, "找不到「\(id)」")
        for _ in 0..<3 where !e.isHittable {
            app.swipeUp(velocity: .slow)
            if !e.exists { app.swipeDown(velocity: .slow); break }          // 336：页长了，推过头就回来
        }
        e.tap()
    }

    private func type(_ id: String, _ text: String, _ name: String) {
        tap(id, name)
        any(id).typeText(text)
    }

    // ---------------------------------------------------------------- 1. 建、聊、记忆、删
    func testCreateChatForgetDelete() {
        launch("list")
        let open = app.buttons["Scribe"].firstMatch
        check(open.waitForExistence(timeout: 8), "B1-没有书童按钮", "主页顶栏找不到「Scribe」")
        open.tap()
        check(any("shutong.input").waitForExistence(timeout: 6), "B1-没直接进小书童", "只有小书童时点开该直接进它的聊天窗")
        tap("bots.back", "B1-没有返回")                                   // 357：小书童是名单那摞页里的一页，左上返回回名单
        tap("bots.new", "B1-名单没出来")
        type("bots.name", "Pip", "B1-名字框")
        type("bots.persona", "Cheerful. Makes tea.", "B1-人设框")      // 256：说明不填
        tap("bots.create", "B1-建好按钮")
        check(any("bots.input").waitForExistence(timeout: 8), "B1-没进聊天窗", "建好该直接进它的聊天窗")
        type("bots.input", "hello", "B1-输入框")
        tap("bots.send", "B1-发送")
        check(containing("Aye: hello").waitForExistence(timeout: 8), "B1-没回话", "假大管家该回「Aye: hello」")
        shot("B1-聊天")

        tap("bots.title", "B1-点名字")
        let desc = any("bots.desc")
        check(desc.waitForExistence(timeout: 6) && desc.value as? String == "Cheerful", "256-说明没拿第一句",
              "实际 \(String(describing: desc.value))")
        let memo = containing("He likes tea")
        check(reach(memo), "B1-没有记忆", "资料页该列出「He likes tea」")
        shot("B1-资料页")
        for _ in 0..<3 where !memo.isHittable { app.swipeUp() }
        swipeTrash(memo)                                                     // 458：右划扔
        check(memo.waitForNonExistence(timeout: 6), "B1-没删掉", "右划扔掉的记忆还在")

        tap("bots.delete", "B1-删机器人")
        let yes = app.buttons["Fire"].firstMatch
        check(yes.waitForExistence(timeout: 4), "B1-没有确认", "开掉之前该问一下")
        yes.tap()
        check(any("bots.new").waitForExistence(timeout: 8), "B1-没回名单", "删完该回名单")
        check(!containing("Cheerful").exists, "B1-还在名单里", "删掉的机器人还在名单里")
        tap("bots.close", "B1-名单没有关")                                // 330：跟听力一样左上「关」
        check(open.waitForExistence(timeout: 6), "B1-回主页", "关掉名单该回主页")
        open.tap()
        check(any("shutong.input").waitForExistence(timeout: 6), "B1-又是名单", "只剩小书童时点开该直接进它")
    }

    // ---------------------------------------------------------------- 330 整页盖满、左上「关」退出
    func testFullPage() {
        launch("bots", lang: "zh-Hans")
        let close = any("bots.close")
        check(close.waitForExistence(timeout: 10), "330-没有关", "名单左上该有「关」")
        let high = app.windows.firstMatch.frame.height
        check(close.frame.minY < high * 0.15, "330-不是整页", "「关」该在屏幕最上面，实际 y=\(close.frame.minY)")
        let make = any("bots.new")
        check(make.waitForExistence(timeout: 4) && make.frame.maxY > high * 0.8 && make.isHittable, "330-底下按钮没到底", "")
        sleep(1)
        shot("330-名单")
        tap("bots.row.bdemo0001", "330-点第一个")
        check(any("bots.input").waitForExistence(timeout: 8), "330-没进聊天窗", "")
        check(any("bots.back").frame.minY < high * 0.15, "330-聊天窗不是整页", "")
        sleep(1)
        shot("330-聊天")
        tap("bots.back", "330-聊天返回")
        tap("bots.new", "330-新建")
        check(any("bots.name").waitForExistence(timeout: 6), "330-新建页没出来", "")
        sleep(1)
        shot("330-新建合伙人")
        tap("bots.back", "330-新建返回")
        app.swipeDown()                                                       // 整页不该被往下拽掉
        check(close.waitForExistence(timeout: 6), "330-一拽就没了", "整页只能点「关」退")
        close.tap()
        check(close.waitForNonExistence(timeout: 6), "330-关不掉", "")
        check(app.buttons["小书童"].firstMatch.waitForExistence(timeout: 6), "330-没回主页", "关掉该回主页")
    }

    // ---------------------------------------------------------------- 335 聊天页换档位
    func testGearSwitch() {
        launch("bots", lang: "zh-Hans")
        tap("bots.row.bdemo0001", "335-点老厨子")
        let chip = any("bots.gear")
        check(chip.waitForExistence(timeout: 8) && hittable(chip), "335-没有档位钮", "聊天页顶上该有档位")
        chip.tap()
        let top = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Opus 最高")).firstMatch   // 带一行小字，读屏名可能连着
        check(top.waitForExistence(timeout: 4), "335-菜单没出来", "点档位该列 Opus 低到最高")
        check(app.buttons["Opus 低"].exists && !app.buttons["Sonnet 中"].exists, "335-列了别的模型", "只列 Opus")
        sleep(1)
        shot("335-档位菜单")
        top.tap()
        check(containing("换成 Opus 最高").waitForExistence(timeout: 6), "335-没留一行", "换了该在聊天里留「换成 Opus 最高」")
        check(chip.label.contains("Opus 最高"), "335-钮上没变", "实际 \(chip.label)")
        shot("335-换成最高")
    }

    // ---------------------------------------------------------------- 331 合伙人传话：转给小书童，结果回到这个窗
    func testRelayToScribe() {
        launch("bots", lang: "zh-Hans")
        tap("bots.row.bdemo0001", "331-点老厨子")
        type("bots.input", "把 LIMBO 卸了", "331-输入框")
        tap("bots.send", "331-发送")
        check(any("relay.to").waitForExistence(timeout: 8), "331-没有「转给」小条", "回话后面该有「转给 小书童」")
        check(containing("转给 小书童").exists, "331-小条字不对", "")
        check(containing("好，交给掌机卸。").waitForExistence(timeout: 4), "331-没有小书童的话", "小书童那句该接在后面")
        check(any("relay.done").waitForExistence(timeout: 8), "331-没有「办好了」", "掌机卸完那封该回到这个窗")
        check(containing("卸了《LIMBO》").exists, "331-办好了没字", "")
        shot("331-转给小书童")
        tap("bots.back", "331-返回名单")
        tap("bots.row.shutong", "331-点小书童")
        check(containing("老厨子 转来的").waitForExistence(timeout: 8), "331-小书童窗没留记录", "小书童窗该有「老厨子 转来的」")
        shot("331-小书童窗的记录")
    }

    // ---------------------------------------------------------------- 333 群里开会：小条、队长、分工、交差、汇总，掌机装好回到群里
    func testMeeting() {
        launch("bots", lang: "zh-Hans")
        tap("bots.row.gdemo0001", "333-点群")
        type("bots.input", "开会：挑个今晚玩的游戏装上", "333-输入框")
        tap("bots.send", "333-发送")
        check(any("meet.strip.chief").waitForExistence(timeout: 8), "333-没有队长小条", "开会第一条该是「这次 X 当队长」")
        check(any("meet.parts").waitForExistence(timeout: 8), "333-没有分工", "队长分活那句底下该列谁干哪块")
        check(any("meet.lead").exists, "333-名字后没挂队长", "")
        check(containing("满意吗").waitForExistence(timeout: 8), "333-没有汇总", "最后队长该问满不满意")
        check(any("relay.done").waitForExistence(timeout: 8), "333-装好了没回群", "掌机装好那封该进这个群")
        shot("333-开会")
    }

    /// 336：挨了说，聊天里一行「记下了」；资料页「本事」一栏：按类列、划掉的变淡、点开改、左滑删
    func testSkills() {
        launch("bots", lang: "zh-Hans")
        tap("bots.row.bdemo0001", "336-点老厨子")
        type("bots.input", "以后菜谱短一点", "336-输入框")
        tap("bots.send", "336-发送")
        check(containing("记下了：他嫌太啰嗦").waitForExistence(timeout: 8), "336-没有记下了", "挨了说该冒一行「记下了：…」")
        shot("336-记下了")
        tap("bots.title", "336-点名字")
        let first = containing("先问今天几点下班")
        check(reach(first), "336-没有本事", "资料页该列出本事本")
        check(containing("他嫌太啰嗦，下回三句以内").exists, "336-新记的没进资料页", "")
        check(any("bots.skills.foot").exists, "336-没有这行活", "本事一栏底下该写「这行活：…」")
        shot("336-本事")
        for _ in 0..<3 where !first.isHittable { app.swipeUp() }
        first.tap()
        let alert = app.alerts.firstMatch
        check(alert.waitForExistence(timeout: 4), "336-点开没有弹框", "点一条本事该弹框改")
        let area = alert.textFields.firstMatch
        check(area.waitForExistence(timeout: 4), "336-点开没有改的框", "")
        area.typeText("，周末不问")                                    // 弹框里那个框已经有光标（点一下会落在半截）
        shot("336-改一条")
        alert.buttons["保存"].firstMatch.tap()
        check(containing("周末不问").waitForExistence(timeout: 6), "336-没改上", "")
        let lesson = containing("一顿饭三十分钟内做完")
        for _ in 0..<3 where !lesson.isHittable { app.swipeUp() }
        swipeTrash(lesson)                                                   // 458：右划扔
        check(lesson.waitForNonExistence(timeout: 6), "336-没删掉", "")
    }

    // ---------------------------------------------------------------- 347 小书童也是整页
    func testScribeFullPage() {
        launch("list", lang: "zh-Hans")
        let open = app.buttons["小书童"].firstMatch
        check(open.waitForExistence(timeout: 8), "347-没有书童按钮", "主页顶栏找不到「小书童」")
        open.tap()
        let back = any("bots.back")                                           // 357：左上是返回（回名单），整张收掉走右上「好了」
        check(back.waitForExistence(timeout: 8), "347-没有返回", "小书童左上该有返回")
        let high = app.windows.firstMatch.frame.height
        check(back.frame.minY < high * 0.15, "347-不是整页", "返回该在屏幕最上面，实际 y=\(back.frame.minY)")
        let input = any("shutong.input")
        check(input.waitForExistence(timeout: 4) && input.frame.maxY > high * 0.8 && input.isHittable, "347-输入框没到底", "")
        check(any("bots.done").isHittable && any("shutong.talk").isHittable && any("bots.gear").isHittable, "347-顶栏挤没了", "")
        sleep(1)
        shot("347-小书童")
        app.swipeDown()                                                       // 整页不该被往下拽掉
        let done = any("bots.done")
        check(done.waitForExistence(timeout: 4) && done.isHittable, "347-一拽就没了", "整页只能点「好了」退")
        done.tap()
        check(done.waitForNonExistence(timeout: 6), "347-关不掉", "")
        check(open.waitForExistence(timeout: 6) && open.isHittable, "347-没回主页", "关掉该回主页")
    }

    // ---------------------------------------------------------------- 357 小书童是合伙人那摞页里的一页：点它从右边推进来，返回回名单
    func testScribeIsAPageInTheStack() {
        launch("bots", lang: "zh-Hans")
        tap("bots.row.shutong", "357-点小书童")
        check(any("shutong.input").waitForExistence(timeout: 8), "357-没进小书童", "名单里点小书童该进它的聊天页")
        let high = app.windows.firstMatch.frame.height
        let back = any("bots.back")
        check(back.waitForExistence(timeout: 4) && back.frame.minY < high * 0.15, "357-没有返回", "左上该是返回，跟别的合伙人一样")
        shot("357-小书童推进来")
        // 点名字进资料页，再返回：回到小书童的聊天，不是名单
        tap("shutong.title", "357-点名字")
        check(any("bots.style").waitForExistence(timeout: 8), "357-没进资料页", "")
        tap("bots.back", "357-资料页返回")
        check(any("shutong.input").waitForExistence(timeout: 6), "357-资料页返回没回聊天", "小书童的资料页返回该回它的聊天页")
        // 返回 → 名单（同一摞页）
        tap("bots.back", "357-返回名单")
        check(any("bots.row.shutong").waitForExistence(timeout: 6) && any("bots.close").exists, "357-没回名单", "")
        // 再进，从左边缘右滑也能退
        tap("bots.row.shutong", "357-再点小书童")
        check(any("shutong.input").waitForExistence(timeout: 8), "357-再进没进去", "")
        sleep(1)
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: to)
        check(any("bots.row.shutong").waitForExistence(timeout: 6), "357-右滑没退回名单", "")
        // 「好了」整张收掉，回主页
        tap("bots.row.shutong", "357-第三次点小书童")
        check(any("shutong.input").waitForExistence(timeout: 8), "357-第三次没进去", "")
        tap("bots.done", "357-好了")
        check(app.buttons["小书童"].firstMatch.waitForExistence(timeout: 6), "357-没回主页", "点「好了」整张收掉回主页")
    }

    /// 357：只有小书童一个时，主页那颗书童按钮点开直接是它的聊天页；左上返回是只有它一行的名单
    func testScribeOnlyOpensDirectly() {
        launch("list", lang: "zh-Hans")
        let open = app.buttons["小书童"].firstMatch
        check(open.waitForExistence(timeout: 8), "357-没有书童按钮", "")
        open.tap()
        check(any("shutong.input").waitForExistence(timeout: 8), "357-没直接进小书童", "")
        tap("bots.back", "357-返回")
        check(any("bots.row.shutong").waitForExistence(timeout: 6), "357-返回没到名单", "")
        tap("bots.close", "357-名单关")
        check(open.waitForExistence(timeout: 6) && open.isHittable, "357-没回主页", "")
    }

    // ---------------------------------------------------------------- 2. 拉群、@、陆续到的发言按序
    func testGroupMentionAndOrder() {
        launch("bots")
        tap("bots.newGroup", "B2-名单没出来")
        let make = app.buttons["bots.create"].firstMatch
        check(make.waitForExistence(timeout: 6) && hittable(make) && !make.isEnabled, "256-群-建好", "进页就该看得到、还不能点")
        check(containing("a group name, members (2 more)").waitForExistence(timeout: 4), "256-群-没说缺什么", "")
        type("bots.groupName", "Lunch", "B2-群名")
        tap("bots.pick.bdemo0001", "B2-勾第一个")
        tap("bots.pick.bdemo0002", "B2-勾第二个")
        tap("bots.create", "B2-建好")
        check(any("bots.input").waitForExistence(timeout: 8), "B2-没进群", "建好该进群聊窗")
        type("bots.input", "go @", "B2-打@")
        tap("bots.mention.bdemo0002", "B2-没弹出成员名")
        let value = any("bots.input").value as? String ?? ""
        check(value.contains("@Ledger "), "B2-没插进去", "输入框里该有「@Ledger 」，实际「\(value)」")
        tap("bots.send", "B2-发送")
        let first = containing("First: dumplings")
        let second = containing("Second: I’ll do the sums")
        check(first.waitForExistence(timeout: 10), "B2-第一句没到", "")
        check(second.waitForExistence(timeout: 6), "B2-第二句没到", "")
        check(first.frame.minY < second.frame.minY, "B2-顺序反了", "第 2 封先到，也该摆在第 1 封下面")
        shot("B2-群聊")
    }

    // ---------------------------------------------------------------- 6. 256 新建页
    func testNewBotPage() {
        launch("bots")
        tap("bots.new", "256-名单没出来")
        let make = app.buttons["bots.create"].firstMatch
        check(make.waitForExistence(timeout: 6) && hittable(make), "256-建好不在屏上", "不用往上推就该点得到「建好」")
        check(!make.isEnabled, "256-空着就亮了", "什么都没填，「建好」该是灰的")
        check(app.buttons["bots.done"].waitForNonExistence(timeout: 4), "256-还有好了", "新建页不放「好了」")
        check(containing("a name, a persona").waitForExistence(timeout: 4), "256-没说缺什么", "")

        type("bots.name", "Chef", "256-名字框")
        check(containing("already a partner called").waitForExistence(timeout: 4), "256-没说重名", "")
        let delete = XCUIKeyboardKey.delete.rawValue
        any("bots.name").typeText(String(repeating: delete, count: 4) + "Abcdefghijklmnopqrstu")
        check(containing("Name too long: 21").waitForExistence(timeout: 4), "256-没说太长", "")
        any("bots.name").typeText(String(repeating: delete, count: 21) + "Nope")
        check(containing("Still needed: a persona").waitForExistence(timeout: 4), "256-没说缺人设", "")
        check(!make.isEnabled, "256-缺人设就亮了", "")
        type("bots.persona", "Grumpy.", "256-人设框")
        check(make.isEnabled && make.isHittable, "256-填齐了没亮", "")
        shot("256-新建页")

        make.tap()                                                   // 假大管家对「Nope」回 error
        check(containing("12 partners already").waitForExistence(timeout: 8), "256-没亮出错那句", "回信带 error 该原样写在页上")
        check(any("bots.name").value as? String == "Nope", "256-字丢了", "实际 \(String(describing: any("bots.name").value))")
        check(make.waitForExistence(timeout: 4) && make.isEnabled, "256-不能再点", "")
        shot("256-回信带错")

        tap("bots.back", "256-返回")
        let keep = app.buttons["Keep editing"].firstMatch
        check(keep.waitForExistence(timeout: 4), "256-返回没问", "填了字点返回该问一句")
        keep.tap()
        check(any("bots.name").value as? String == "Nope", "256-接着填字没了", "")
        tap("bots.back", "256-返回")
        let drop = app.buttons["Drop it"].firstMatch
        check(drop.waitForExistence(timeout: 4), "256-返回没问", "")
        drop.tap()
        tap("bots.new", "256-没回名单")
        check(containing("a name, a persona").waitForExistence(timeout: 4), "256-不建了还留着字", "")
        tap("bots.back", "256-空着返回")
        check(any("bots.new").waitForExistence(timeout: 6), "256-空着返回也问", "没填字直接走")
    }

    // ---------------------------------------------------------------- 4. 252 掌眼：图、全屏、👍👎、定时活
    func testPicturesReactAndJobs() {
        launch("link-eye", lang: "zh-Hans")
        let first = containing("第一条 刺点")
        check(first.waitForExistence(timeout: 12), "252-没进掌眼的窗", "点提醒链接该直接进它的聊天窗")
        let pic = any("bots.pic.zdemo1.0")
        check(pic.waitForExistence(timeout: 6) && hittable(pic), "252-没滚到第一条", "提醒指的那一句该在屏幕上")
        check(pic.frame.minY < first.frame.minY, "252-图没在字上面", "")
        check(any("bots.pic.zdemo1.1").exists, "252-没有第二张", "这条有两张图")
        sleep(1)
        shot("252-掌眼窗")

        pic.tap()
        let full0 = any("bots.viewer.image.0")
        check(full0.waitForExistence(timeout: 6), "252-没全屏", "点图该全屏看")
        shot("252-全屏")
        full0.swipeLeft()
        let full1 = any("bots.viewer.image.1")
        check(full1.waitForExistence(timeout: 4) && hittable(full1), "252-没翻到下一张", "左滑看这条里的下一张")
        full1.press(forDuration: 1.2)
        check(containing("存进相册了").waitForExistence(timeout: 6), "252-长按没存", "长按该存进相册")
        tap("bots.viewer.close", "252-没有关")
        check(full1.waitForNonExistence(timeout: 6), "252-关不掉", "")

        // 深色里看一眼图
        app.terminate()
        launch("link-eye", lang: "zh-Hans", appearance: "dark")
        check(any("bots.pic.zdemo1.0").waitForExistence(timeout: 12), "252-深色没进窗", "")
        sleep(1)
        shot("252-掌眼窗-深色")
    }

    // ---------------------------------------------------------------- 5. 258 👎、252 定时活
    func testReactAndJobs() {
        launch("link-eye", lang: "zh-Hans")
        check(any("bots.pic.zdemo1.0").waitForExistence(timeout: 12), "252-没进掌眼的窗", "")
        let down = any("bots.down.zdemo1")
        check(reach(down), "252-没有踩", "能评的话底下该有 👎")
        check(any("bots.up.zdemo1").exists, "495-没有赞", "👎 旁边该有 👍")
        for _ in 0..<3 where !down.isHittable { app.swipeUp() }
        down.tap()
        check(selected(down, true), "252-踩不动", "点 👎 该变实")
        let undo = any("bots.undo.zdemo1")
        check(undo.waitForExistence(timeout: 4), "258-没有撤回", "设计图点了 👎，底下该有「不留了 · 撤回」")
        shot("258-不留了")
        undo.tap()
        check(selected(down, false), "258-撤回没撤", "点撤回 👎 该变回空心")
        check(undo.waitForNonExistence(timeout: 6), "258-撤回完还挂着", "")
        down.tap()
        check(selected(down, true), "258-又踩不动", "")
        check(undo.waitForNonExistence(timeout: 15), "258-小字不淡掉", "几秒后该淡掉")
        check(selected(down, true), "258-淡掉就撤了", "小字淡掉，👎 还是实的")
        tap("bots.header.library", "258-窗右上没有灵感库")
        check(any("lib.tile.zdemo2").waitForExistence(timeout: 8), "258-墙没出来", "")
        check(any("lib.tile.zdemo1").waitForNonExistence(timeout: 4), "258-不留的还在墙上", "")
        tap("bots.back", "258-回聊天窗")

        tap("bots.title", "252-点名字")
        let job = app.switches["bots.job.j0000001"].firstMatch
        check(reach(job), "252-没有定时活", "资料页该列出定时活")
        for _ in 0..<3 where !job.isHittable { app.swipeUp() }
        check(job.value as? String == "1", "252-开关不是开的", "实际 \(String(describing: job.value))")
        shot("252-定时活")
        let wide = app.windows.firstMatch.frame.width
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: wide - 50, dy: job.frame.midY)).tap()
        check(valueBecomes(job, "0"), "252-关不掉定时活", "")
        let second = app.switches["bots.job.j0000002"].firstMatch
        check(reach(second), "252-没有第二条", "")
        for _ in 0..<3 where !second.isHittable { app.swipeUp() }
        // 458：贴着屏幕底边（小白条那儿）起手的横拖系统会先扣住：先把它推到屏幕中间再划
        for _ in 0..<2 where second.frame.maxY > app.windows.firstMatch.frame.height - 160 { app.swipeUp() }
        swipeTrash(second)                                                   // 458：右划扔
        check(second.waitForNonExistence(timeout: 6), "252-删不掉定时活", "")
    }

    // ---------------------------------------------------------------- 8. 259 改名、文案风格
    func testStyleAndNewNames() {
        launch("bots", lang: "zh-Hans")
        check(containing("零薪合伙人").waitForExistence(timeout: 10), "259-名单没改名", "")
        check(containing("+ 招白工").exists, "259-按钮没改名", "")
        sleep(1)
        shot("259-名单")
        tap("bots.new", "259-招白工")
        type("bots.name", "说书人", "259-名字框")
        type("bots.persona", "爱讲故事", "259-人设框")
        type("bots.style", "每句话都用武侠腔。\n结尾喊一声好。", "259-风格框")
        let style = any("bots.style")
        check((style.value as? String)?.contains("武侠腔。\n结尾") == true, "259-换行丢了", "实际 \(String(describing: style.value))")
        shot("259-招白工")
        tap("bots.create", "259-建好")
        check(any("bots.input").waitForExistence(timeout: 8), "259-没进聊天窗", "")
        tap("bots.title", "259-点名字")
        check(reach(style) && valueHas(style, "武侠腔"), "259-资料页没带风格", "实际 \(String(describing: style.value))")
        let save = any("bots.save")
        check(reach(save) && !save.isEnabled, "259-没改就能存", "")
        tap("bots.style", "259-改风格")
        style.typeText("！")
        tap("bots.save", "259-保存")
        check(containing("改好了").waitForExistence(timeout: 8), "259-没存上", "")
        shot("259-资料页")
        tap("bots.delete", "259-开掉")
        check(app.buttons["开掉"].firstMatch.waitForExistence(timeout: 4), "259-确认框没改字", "")
        app.buttons["开掉"].firstMatch.tap()

        tap("bots.row.shutong", "259-回名单点小书童")                       // 小书童也有这一栏，别的照旧只看
        check(any("shutong.input").waitForExistence(timeout: 8), "259-没进小书童", "")
        tap("shutong.title", "259-点小书童名字")
        check(any("bots.style").waitForExistence(timeout: 8), "259-小书童没有风格栏", "")
        check(!any("bots.persona").exists && !any("bots.name").exists, "259-小书童的人设能改了", "")
        type("bots.style", "像说书的。", "259-小书童风格")
        tap("bots.save", "259-小书童保存")
        check(containing("改好了").waitForExistence(timeout: 8), "259-小书童没存上", "")
        shot("259-小书童")
    }

    private func valueHas(_ e: XCUIElement, _ part: String) -> Bool {
        for _ in 0..<12 { if (e.value as? String)?.contains(part) == true { return true }; usleep(500_000) }
        return false
    }

    // ---------------------------------------------------------------- 7. 258 灵感库
    func testLibrary() {
        launch("link-eye", lang: "zh-Hans")
        check(any("bots.pic.zdemo1.0").waitForExistence(timeout: 12), "261-没进寄图的窗", "")
        tap("bots.back", "261-回名单")
        let row = any("bots.row.bdemoeye1")
        check(row.waitForExistence(timeout: 8) && any("bots.row.shutong").exists, "261-名单没出来", "")
        check(any("bots.library").waitForNonExistence(timeout: 4), "261-名单还有卡", "261 起名单页不放灵感库")
        check(containing("灵感库").waitForNonExistence(timeout: 4), "261-名单还有灵感库", "名单页上不该找得到「灵感库」")
        sleep(1)
        shot("261-名单")
        row.tap()
        let door = any("bots.header.library")
        check(door.waitForExistence(timeout: 8) && hittable(door), "261-窗右上没有灵感库", "")
        sleep(1)
        shot("261-窗右上")
        door.tap()
        let wire = any("lib.tile.zdemo1")
        let type4 = any("lib.tile.zlib4")
        check(wire.waitForExistence(timeout: 8) && type4.waitForExistence(timeout: 4), "258-墙没出来", "")
        sleep(1)
        shot("258-灵感库")

        tap("lib.kind.字体", "258-没有种类")
        check(wire.waitForNonExistence(timeout: 6) && type4.exists, "258-种类没筛", "选「字体」只该剩字体")
        tap("lib.kind.all", "258-没有全部")
        check(wire.waitForExistence(timeout: 6), "258-回不到全部", "")
        type("lib.search", "铁丝", "258-搜索框")
        check(type4.waitForNonExistence(timeout: 6) && wire.exists, "258-没搜对", "搜「铁丝」只该剩那一张")
        tap("lib.clear", "258-清不掉")
        tap("lib.kind.all", "258-收键盘")
        check(type4.waitForExistence(timeout: 6), "258-清了没回来", "")

        wire.tap()
        let full0 = any("lib.viewer.image.0")
        check(full0.waitForExistence(timeout: 8), "258-原图没取来", "点一张该全屏、取原图")
        check(containing("同类堆卡片").waitForExistence(timeout: 4), "258-没有差别", "")
        for part in ["lib.idea", "lib.gates", "lib.deliberate", "lib.good", "lib.move"] {          // 259：七项
            check(any(part).exists, "259-卡片少一项", part)
        }
        let judged = any("lib.judged")
        check(judged.exists && judged.label.contains("判词") && judged.label.contains("差别"), "259-判词没标",
              "实际「\(judged.exists ? judged.label : "没有")」")
        sleep(1)
        shot("258-全屏")
        full0.swipeLeft()
        let full1 = any("lib.viewer.image.1")
        check(full1.waitForExistence(timeout: 4) && hittable(full1), "258-滑不到整屏", "")
        full1.press(forDuration: 1.2)
        check(containing("存进相册了").waitForExistence(timeout: 6), "258-长按没存", "")
        tap("lib.url", "258-没有原网址")
        check(containing("打开 ritual.engineer").waitForExistence(timeout: 4), "258-网址点了没开", "")

        tap("lib.viewer.drop", "258-没有 👎")
        check(wire.waitForNonExistence(timeout: 8), "258-不留了还在墙上", "")
        let undo = app.buttons["撤回"].firstMatch
        check(undo.waitForExistence(timeout: 4), "258-墙下没有撤回", "")
        undo.tap()
        check(wire.waitForExistence(timeout: 8), "258-撤回没挂回去", "")
        wire.tap()
        tap("lib.viewer.drop", "258-再点 👎")
        check(wire.waitForNonExistence(timeout: 8), "258-第二回没拿掉", "")
        tap("bots.back", "258-回聊天窗")
        check(door.waitForExistence(timeout: 6), "261-没回聊天窗", "")

        app.terminate()
        launch("link-eye", lang: "zh-Hans", appearance: "dark")
        check(any("bots.pic.zdemo1.0").waitForExistence(timeout: 12), "261-深色没进窗", "")
        tap("bots.header.library", "261-深色窗右上没有灵感库")
        check(any("lib.tile.zdemo1").waitForExistence(timeout: 12), "258-深色墙没出来", "")
        sleep(1)
        shot("258-灵感库-深色")
    }

    private func hittable(_ e: XCUIElement) -> Bool {
        for _ in 0..<12 { if e.isHittable { return true }; usleep(500_000) }
        return false
    }

    private func selected(_ e: XCUIElement, _ want: Bool) -> Bool {
        for _ in 0..<10 { if e.isSelected == want { return true }; usleep(300_000) }
        return false
    }

    private func valueBecomes(_ e: XCUIElement, _ want: String) -> Bool {
        for _ in 0..<12 { if e.value as? String == want { return true }; usleep(500_000) }
        return false
    }

    // ---------------------------------------------------------------- 3. 从提醒进群
    func testLinkOpensGroup() {
        launch("link-group")
        check(containing("Dumplings.").waitForExistence(timeout: 10), "B3-没进群", "yiye://group 该直接打开那个群的聊天窗")
        check(containing("Dinner club").exists, "B3-群名不对", "顶上该是群名")
    }
}
