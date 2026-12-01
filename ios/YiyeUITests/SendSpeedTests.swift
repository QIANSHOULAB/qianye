import XCTest

/// 287：机器人窗里发消息不卡。照 12-01 Song 卡死的那个窗搭（-YiyeScreen shidu）：御用试毒员，三碗各三张 1080 宽的游戏截图、
/// 一大段字加网址，往下又聊了十几句；别的窗照 265 塞满 200 条（存聊天记录跟真的一样重）。
/// App 自己掐表（SendClock，一行一行写进 YIYE_CLOCK287 那个文件）：点发送 → 第一帧（能接下一下手指）、发送那 0.45 秒最长一帧、
/// 假大管家 0.5 秒回话那一下最长一帧；主线程花在哪（存记录、整窗 / 气泡重算几回、UITextView、量字高）。
/// 1. 从顶滑到底：每 0.5 秒最长一帧，取最大
/// 2. 连发 10 条：每条点完 100 毫秒内能再点、能滑（点完到下一帧 ≤ 100 ms）；那 0.45 秒里最长一帧、来回翻最长一帧量出来写进报告，
///    只拦退步（发送那一下 > 250 ms、翻的时候 > 500 ms 算没过：12-01 卡死那种是好几秒、一直不回来）
/// 结果写进 uitest/287-发送时间-刚端上来.txt；「聊了一阵」那条整轮 CI 里跳过（快测设 YIYE_FULL287=1 才跑），省时间
final class SendSpeedTests: XCTestCase {
    private var app: XCUIApplication!
    private var clock = ""
    private let bot = "bdemosd01"
    /// 点完到能再点（毫秒）
    private let goal = 100.0
    /// 只拦退步：发送那一下最长一帧、来回翻最长一帧（毫秒）
    private let sendCap = 250.0
    private let scrollCap = 500.0

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var shotsDir: String? {
        let d = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"] ?? ""
        return d.isEmpty ? nil : d
    }

    private func launch(_ screen: String = "shidu") {
        let a = XCUIApplication()
        // 英文键盘：中文拼音键盘会把打的字母当拼音吞掉
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", screen, "-YiyeLang", "en", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        clock = (NSTemporaryDirectory() as NSString).appendingPathComponent("clock287-\(UUID().uuidString).txt")
        a.launchEnvironment["YIYE_CLOCK287"] = clock
        a.launchEnvironment["YIYE_CLOCK265"] = clock                 // 265 那套也开着：点开时停没停在最底下（open … visible=）
        if let d = shotsDir { a.launchEnvironment["YIYE_HANG287"] = (d as NSString).appendingPathComponent("287-卡死栈-\(screen).txt") }
        a.launch()
        app = a
        sleep(12)              // Demo 在主线程上现画一百多张图、写盘：冷启动的模拟器上画完之前别去查界面（查了会超时）
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = shotsDir {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    private func lines() -> [String] {
        ((try? String(contentsOfFile: clock, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    private func parse(_ s: String) -> [String: Double] {
        var out: [String: Double] = [:]
        for part in s.split(separator: " ") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2, let v = Double(kv[1]) { out[String(kv[0])] = v }
        }
        return out
    }

    private func median(_ xs: [Double]) -> Double {
        let s = xs.sorted()
        guard !s.isEmpty else { return -1 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// 这几行 frames 里最长的一帧
    private func worstFrame(after skip: Int) -> Double {
        let ls = lines()
        guard ls.count > skip else { return -1 }
        return ls[skip...].filter { $0.hasPrefix("frames ") }.compactMap { parse($0)["max"] }.max() ?? -1
    }

    /// 慢慢拽、松手前停一下（不带惯性，不会一下冲到顶把半屏拽下去）
    private func drag(from a: Double, to b: Double) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: a))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: b)),
                   withVelocity: 900, thenHoldForDuration: 0.15)
    }

    /// 先往下翻到底（一打开不一定停在最底下），再往上翻 3 下（带图、带网址的那几碗现排出来）、翻回底 → 这一路最长一帧、那 0.5 秒主线程花在哪
    private func scrollAround(_ input: XCUIElement, _ tag: String) -> (Double, String) {
        let skip = lines().count
        for _ in 0..<6 { drag(from: 0.8, to: 0.3); usleep(400_000) }
        shot("287-\(tag)-翻到底")
        for _ in 0..<3 { drag(from: 0.35, to: 0.8); usleep(400_000) }
        shot("287-\(tag)-往上翻")
        for _ in 0..<5 { drag(from: 0.8, to: 0.3); usleep(400_000) }
        sleep(1)
        let ls = lines()
        let frames = ls.count > skip ? Array(ls[skip...].filter { $0.hasPrefix("frames ") }) : []
        let worst = frames.max { (parse($0)["max"] ?? 0) < (parse($1)["max"] ?? 0) } ?? ""
        if !input.exists { shot("287-\(tag)-半屏被拽下去了") }
        XCTAssertTrue(input.exists, "287-\(tag)翻的时候半屏被拽下去了")
        return (parse(worst)["max"] ?? -1, worst)
    }

    /// 点开试毒员的窗、把半屏拉满 → 输入框
    private func openTaster(_ tag: String) -> XCUIElement {
        let row = any("bots.row.\(bot)")
        if !row.waitForExistence(timeout: 60) { shot("287-\(tag)-名单里没有试毒员") }
        XCTAssertTrue(row.exists, "287-名单里没有试毒员")
        usleep(600_000)
        row.tap()
        let input = any("bots.input")
        if !input.waitForExistence(timeout: 12) { shot("287-\(tag)-没进窗") }
        XCTAssertTrue(input.exists, "287-没进试毒员的窗")
        let title = any("bots.title")                                // 拽着顶上那条把半屏拉满
        if title.waitForExistence(timeout: 4) {
            title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)))
        }
        sleep(2)
        shot("287-\(tag)-试毒员的窗")
        return input
    }

    /// 连发 10 条，每条等 App 报表 → 每条一行
    private func sendTen(_ input: XCUIElement, _ tag: String, first: String) -> [String] {
        input.tap()
        let cont = app.buttons["Continue"].firstMatch                // 头一次弹键盘的「滑行输入」介绍
        if cont.waitForExistence(timeout: 2) { cont.tap(); usleep(500_000); input.tap() }
        var raw: [String] = []
        let send = any("bots.send")
        for i in 1...10 {
            input.typeText(i == 1 ? first : "line \(i) ok")
            let before = lines().count
            send.tap()
            let end = Date().addingTimeInterval(8)
            var got: String?
            repeat {
                usleep(200_000)
                let ls = lines()
                if ls.count > before, let l = ls[before...].first(where: { $0.hasPrefix("send ") }) { got = l }
            } while got == nil && Date() < end
            guard let l = got else {
                shot("287-\(tag)-第\(i)条没报表")
                XCTFail("287-\(tag)第 \(i) 条点了发送 8 秒没报表")
                return raw
            }
            print("287 \(tag) \(l)")
            raw.append(l)
            usleep(300_000)
            if i == 1 { shot("287-\(tag)-发了第一条") }
        }
        shot("287-\(tag)-发完十条")
        return raw
    }

    private func table(_ raw: [String]) -> [String] {
        let sends = raw.map(parse)
        var out: [String] = []
        for k in ["first", "frame", "reply", "save", "saveN", "bodyN", "bubbleN", "picN", "tv", "tvN", "upd", "updN", "fit", "fitN"] {
            let xs = sends.map { $0[k] ?? -1 }
            if xs.allSatisfy({ $0 < 0 }) { continue }
            out.append("- \(k)：\(xs.map { String(Int($0)) }.joined(separator: " / "))　中位 \(Int(median(xs)))　最大 \(Int(xs.max() ?? -1))")
        }
        return out
    }

    private func keep(_ name: String, _ text: String) {
        print(text)
        let a = XCTAttachment(string: text)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = shotsDir {
            try? text.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
        }
    }

    private static let legend = ["first = 点发送到下一帧（能接下一下手指）；frame = 点完 0.45 秒里最长一帧；reply = 假大管家 0.5 秒回话那一下最长一帧；",
                                 "save = 存聊天记录；body / bubble = 整窗 / 气泡重算几回；tv / upd / fit = 建 UITextView、更新、量字高（毫秒 / 次数）", ""]

    private func judge(_ raw: [String], _ tag: String) {
        let sends = raw.map(parse)
        let first = sends.map { $0["first"] ?? -1 }.max() ?? -1, frame = sends.map { $0["frame"] ?? -1 }.max() ?? -1
        XCTAssertEqual(sends.count, 10, "287-\(tag)只量到 \(sends.count) 条")
        XCTAssertTrue(first >= 0 && first <= goal, "287-\(tag)点完发送 \(Int(first)) ms 才能再点，要 ≤ \(Int(goal))")
        XCTAssertTrue(frame <= sendCap, "287-\(tag)发送那一下最长一帧 \(Int(frame)) ms，要 ≤ \(Int(sendCap))")
    }

    // ---------------------------------------------------------------- 1. 照 20:57 那一下：三碗刚端上来，图和网址就在输入框上面
    func testSendRightAfterBowls() {
        executionTimeAllowance = 300
        launch("shidu-fresh")
        let input = openTaster("刚端上来")
        let (scroll, worst) = scrollAround(input, "刚端上来")
        let raw = sendTen(input, "刚端上来", first: "Stop calling me emperor")
        keep("287-发送时间-刚端上来", (["# 287 三碗刚端上来就发（照 20:57 那一下），连发 10 条（毫秒，CI 模拟器）", ""] + Self.legend + table(raw)
                                      + ["", "## 点开", "- " + (lines().first { $0.hasPrefix("open ") } ?? "没报")]
                                      + ["", "## 翻带图的那几碗", "- 最长一帧 \(Int(scroll)) ms", "- 那 0.5 秒：\(worst)", "", "## App 原始记录"] + raw)
            .joined(separator: "\n"))
        judge(raw, "刚端上来")
        XCTAssertTrue(scroll >= 0 && scroll <= scrollCap, "287-翻带图的那几碗最长一帧 \(Int(scroll)) ms")
    }

    // ---------------------------------------------------------------- 2. 往下又聊了十几句：来回翻，再连发 10 条
    func testSendTenInTasterWindow() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["YIYE_FULL287"] == "1", "287：整轮 CI 里省时间，快测才跑")
        executionTimeAllowance = 400
        launch()
        let input = openTaster("聊了一阵")
        let (scrollFrame, worst) = scrollAround(input, "聊了一阵")
        let raw = sendTen(input, "聊了一阵", first: "line 1 ok")
        keep("287-发送时间", (["# 287 试毒员的窗里聊了一阵以后连发 10 条（毫秒，CI 模拟器）", ""] + Self.legend + table(raw)
                            + ["", "## 点开", "- " + (lines().first { $0.hasPrefix("open ") } ?? "没报")]
                            + ["", "## 往上翻、再翻回底", "- 最长一帧 \(Int(scrollFrame)) ms", "- 那 0.5 秒：\(worst)", "", "## App 原始记录"] + raw)
            .joined(separator: "\n"))
        judge(raw, "聊了一阵")
        XCTAssertTrue(scrollFrame >= 0 && scrollFrame <= scrollCap, "287-来回翻最长一帧 \(Int(scrollFrame)) ms")
    }
}
