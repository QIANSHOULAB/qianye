import XCTest

/// 287：机器人窗里发消息不卡。照 12-01 Song 卡死的那个窗搭（-YiyeScreen shidu）：御用试毒员，三碗各三张 1080 宽的游戏截图、
/// 一大段字加网址，往下又聊了十几句；别的窗照 265 塞满 200 条（存聊天记录跟真的一样重）。
/// App 自己掐表（SendClock，一行一行写进 YIYE_CLOCK287 那个文件）：点发送 → 第一帧（能接下一下手指）、发送那 0.45 秒最长一帧、
/// 假大管家 0.5 秒回话那一下最长一帧；主线程花在哪（存记录、整窗 / 气泡重算几回、UITextView、量字高）。
/// 1. 从顶滑到底：每 0.5 秒最长一帧，取最大
/// 2. 连发 10 条：每条点完 100 毫秒内能再点、能滑（第一帧 ≤ 100 ms、那 0.45 秒里没有超过 100 ms 的帧）
/// 结果写进 uitest/287-发送时间.txt
final class SendSpeedTests: XCTestCase {
    private var app: XCUIApplication!
    private var clock = ""
    private let bot = "bdemosd01"
    /// 点完到能再点（毫秒）
    private let goal = 100.0

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var shotsDir: String? {
        let d = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"] ?? ""
        return d.isEmpty ? nil : d
    }

    private func launch() {
        let a = XCUIApplication()
        // 英文键盘：中文拼音键盘会把打的字母当拼音吞掉
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "shidu", "-YiyeLang", "en", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        clock = (NSTemporaryDirectory() as NSString).appendingPathComponent("clock287-\(UUID().uuidString).txt")
        a.launchEnvironment["YIYE_CLOCK287"] = clock
        a.launch()
        app = a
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

    private func drag(from a: Double, to b: Double) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: a))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: b)),
                   withVelocity: .fast, thenHoldForDuration: 0)
    }

    func testSendTenInTasterWindow() {
        executionTimeAllowance = 400
        launch()
        let row = any("bots.row.\(bot)")
        if !row.waitForExistence(timeout: 60) { shot("287-名单里没有试毒员") }
        XCTAssertTrue(row.exists, "287-名单里没有试毒员")
        usleep(600_000)
        row.tap()
        let input = any("bots.input")
        if !input.waitForExistence(timeout: 12) { shot("287-没进窗") }
        XCTAssertTrue(input.exists, "287-没进试毒员的窗")
        let title = any("bots.title")                                // 拽着顶上那条把半屏拉满
        if title.waitForExistence(timeout: 4) {
            title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)))
        }
        sleep(2)
        shot("287-试毒员的窗")

        // 1. 先翻到顶（看前面的），再从顶滑到底，量最长一帧。翻到顶再往下拽会把半屏拽下去：没了就重新点进来，这一项记 -1
        for _ in 0..<6 { drag(from: 0.3, to: 0.85); usleep(600_000) }
        sleep(1)
        var scrollFrame = -1.0
        if input.exists {
            let skip = lines().count
            for _ in 0..<8 { drag(from: 0.8, to: 0.25); usleep(500_000) }
            sleep(1)
            scrollFrame = worstFrame(after: skip)
            shot("287-滑到底")
        }
        if !input.exists {
            shot("287-半屏被拽下去了")
            if !row.waitForExistence(timeout: 6) { app.buttons["Scribe"].firstMatch.tap() }
            if row.waitForExistence(timeout: 10) { usleep(600_000); row.tap() }
            XCTAssertTrue(input.waitForExistence(timeout: 12), "287-重新点进试毒员的窗没进去")
        }

        // 2. 连发 10 条
        input.tap()
        let cont = app.buttons["Continue"].firstMatch                // 头一次弹键盘的「滑行输入」介绍
        if cont.waitForExistence(timeout: 2) { cont.tap(); usleep(500_000); input.tap() }
        var sends: [[String: Double]] = []
        var raw: [String] = []
        let send = any("bots.send")
        for i in 1...10 {
            input.typeText("line \(i) ok")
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
                shot("287-第\(i)条没报表")
                XCTFail("287-第 \(i) 条点了发送 8 秒没报表")
                return
            }
            print("287 \(l)")
            raw.append(l)
            sends.append(parse(l))
            usleep(300_000)
            if i == 1 { shot("287-发了第一条") }
        }
        shot("287-发完十条")

        func col(_ k: String) -> [Double] { sends.map { $0[k] ?? -1 } }
        var out = ["# 287 试毒员的窗里连发 10 条（毫秒，CI 模拟器）", "",
                   "first = 点发送到下一帧（能接下一下手指）；frame = 点完 0.45 秒里最长一帧；reply = 假大管家 0.5 秒回话那一下最长一帧；",
                   "save = 存聊天记录；body / bubble = 整窗 / 气泡重算几回；tv / upd / fit = 建 UITextView、更新、量字高（毫秒 / 次数）", ""]
        for k in ["first", "frame", "reply", "save", "saveN", "bodyN", "bubbleN", "picN", "tv", "tvN", "upd", "updN", "fit", "fitN"] {
            let xs = col(k)
            if xs.allSatisfy({ $0 < 0 }) { continue }
            out.append("- \(k)：\(xs.map { String(Int($0)) }.joined(separator: " / "))　中位 \(Int(median(xs)))　最大 \(Int(xs.max() ?? -1))")
        }
        out.append("")
        out.append("## 从顶滑到底")
        out.append("- 最长一帧 \(Int(scrollFrame)) ms")
        out.append("")
        out.append("## App 原始记录")
        out += raw
        let text = out.joined(separator: "\n")
        print(text)
        let a = XCTAttachment(string: text)
        a.name = "287-发送时间"
        a.lifetime = .keepAlways
        add(a)
        if let dir = shotsDir {
            try? text.write(to: URL(fileURLWithPath: dir).appendingPathComponent("287-发送时间.txt"), atomically: true, encoding: .utf8)
        }
        let first = col("first").max() ?? -1, frame = col("frame").max() ?? -1
        XCTAssertTrue(first >= 0 && first <= goal, "287-点完发送 \(Int(first)) ms 才能再点，要 ≤ \(Int(goal))")
        XCTAssertTrue(frame <= goal, "287-发送那一下最长一帧 \(Int(frame)) ms，要 ≤ \(Int(goal))")
    }
}
