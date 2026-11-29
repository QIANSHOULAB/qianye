import XCTest

/// 265：机器人窗口一点开就有字。
/// 重窗口（-YiyeScreen heavy）：像素走私犯 200 条、一百多张 1100 宽的长图、每条一段长话加网址；群 200 条；小书童 200 条。
/// App 自己掐表（OpenClock，一行一行写进 YIYE_CLOCK265 那个文件）：点名字 → 最新那条看得见、推进 / 升起的动画收完。
/// 1. 冷启动 5 回：先点一个空窗（老厨子，没聊过）当对照，再依次点像素走私犯、群、小书童，取中位，写进 uitest/265-打开时间.txt；
///    另起一回往上翻到顶：最长一帧、往前补时正看着的那块挪没挪
/// 2. 另起一回连拍三张：点下去、推进一半、停稳（App 自己画，存进 uitest/）
/// 3. 提醒指着老的一条（第 20 条，在最后几十条外面）：点进来就落在它上
final class OpenSpeedTests: XCTestCase {
    private var app: XCUIApplication!
    private var clock = ""
    private let bot = "bdemopx01"
    private let group = "gdemoheavy"
    private let empty = "bdemo0001"
    /// 要做到（中位，毫秒）：最新那条 0.3 秒内排上；看得见、动画收完，比点一个空窗只多 0.15 秒以内。
    /// CI 那台模拟器光推进动画就要 0.65～0.75 秒（空窗对照），「含动画 ≤ 0.5 秒」在它上面量不出来，按跟空窗比
    private let goalVisible = 300.0
    private let goalOver = 150.0

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var shotsDir: String? {
        let d = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"] ?? ""
        return d.isEmpty ? nil : d
    }

    private func launch(_ screen: String = "heavy", photos: Bool = false) {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", screen, "-YiyeLang", "zh-Hans", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        clock = (NSTemporaryDirectory() as NSString).appendingPathComponent("clock265-\(UUID().uuidString).txt")
        a.launchEnvironment["YIYE_CLOCK265"] = clock
        if photos, let d = shotsDir { a.launchEnvironment["YIYE_SHOTS265"] = d }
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

    /// "w=x visible=1 settled=2 …" → [visible: 1, settled: 2, …]
    private func parse(_ s: String) -> [String: Double] {
        var out: [String: Double] = [:]
        for part in s.split(separator: " ") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2, let v = Double(kv[1]) { out[String(kv[0])] = v }
        }
        return out
    }

    /// App 写的那个文件里，这个窗最后一行 open / scroll；skip = 前面已经看过的行数
    private func lines() -> [String] {
        ((try? String(contentsOfFile: clock, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    private func read(_ kind: String, _ w: String, after skip: Int, timeout: Double = 12) -> (String, [String: Double])? {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            let ls = lines()
            if ls.count > skip, let l = ls[skip...].last(where: { $0.hasPrefix("\(kind) w=\(w) ") }) { return (l, parse(l)) }
            usleep(200_000)
        } while Date() < end
        return nil
    }

    /// 名单里点一行，等 App 报表
    private func open(_ w: String) -> [String: Double] {
        let row = any("bots.row.\(w)")
        XCTAssertTrue(row.waitForExistence(timeout: 40), "265-名单里没有 \(w)")
        sleep(1)                                                     // 名单那张半屏升完、图存完再点
        let skip = lines().count
        print("265 \(Date()) 点 \(w)")
        row.tap()
        guard let got = read("open", w, after: skip) else {
            shot("265-没报表-\(w)")
            XCTFail("265-\(w) 点开 12 秒没报表")
            return [:]
        }
        print("265 \(got.0)")
        return got.1
    }

    private func backToList() {
        let back = any("bots.back")
        if !back.waitForExistence(timeout: 6) { shot("265-没有返回") }
        XCTAssertTrue(back.exists, "265-没有返回")
        back.tap()
    }

    private func median(_ xs: [Double]) -> Double {
        let s = xs.sorted()
        guard !s.isEmpty else { return -1 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    // ---------------------------------------------------------------- 1、2
    func testHeavyWindowsOpenFast() {
        var table: [String: [[String: Double]]] = [empty: [], bot: [], group: [], "shutong": []]
        var raw: [String] = []

        // 连拍那一回：App 画图要时间，这回的数不算
        launch(photos: true)
        _ = open(empty)
        backToList()
        _ = open(bot)
        sleep(1)
        app.terminate()

        for _ in 1...5 {
            launch()
            table[empty]?.append(open(empty))
            backToList()
            table[bot]?.append(open(bot))
            backToList()
            table[group]?.append(open(group))
            backToList()
            table["shutong"]?.append(open("shutong"))
            raw += lines()
            app.terminate()
        }

        // 往上翻到顶：掉帧、补的时候跳没跳（单起一回：翻到顶再往下拽会把半屏拽下去）
        launch()
        _ = open(empty)
        backToList()
        _ = open(bot)
        let title = any("bots.title")                                // 拽着顶上那条把半屏拉满
        if title.waitForExistence(timeout: 4) {
            title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)))
        }
        sleep(1)
        var tops = 0
        var scroll: [String: Double] = [:]
        for _ in 0..<24 {                                            // 在聊天里往下拽（看前面的），不碰半屏的边
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: .fast, thenHoldForDuration: 0)
            usleep(1_200_000)
            guard let s = read("scroll", bot, after: 0, timeout: 1) else { continue }
            scroll = s.1
            if s.1["top"] == 1 { tops += 1 } else { tops = 0 }
            if s.1["top"] == 1, (s.1["rows"] ?? 0) >= 200 || tops >= 2 { break }
        }
        sleep(1)
        if let s = read("scroll", bot, after: 0, timeout: 2) { scroll = s.1 }
        shot("265-翻到顶")
        raw += lines()
        app.terminate()

        func col(_ w: String, _ k: String) -> [Double] { (table[w] ?? []).map { $0[k] ?? -1 } }
        var out = ["# 265 点名字 → 最新那条看得见（毫秒，CI 模拟器，冷启动 5 回）", "",
                   "settled = 看得见且推进 / 升起的动画收完；visible = 最新那条第一次排在屏幕上；pushed = 推进 / 升起的动画收完；",
                   "frame = 打开这一下最长的一帧；first = 第一次排出来离底多远（点）；tv / fit / pic = 主线程建 UITextView、量字高、读图头花的毫秒", ""]
        for (w, name) in [(empty, "空窗对照（老厨子）"), (bot, "像素走私犯"), (group, "群"), ("shutong", "小书童")] {
            out.append("## \(name)（\(w)）")
            for k in ["settled", "visible", "pushed", "handoff", "frame", "first", "rows", "tv", "tvN", "fit", "fitN", "pic", "picN"] {
                let xs = col(w, k)
                if xs.allSatisfy({ $0 < 0 }) { continue }
                out.append("- \(k)：\(xs.map { String(Int($0)) }.joined(separator: " / "))　中位 \(Int(median(xs)))")
            }
            out.append("")
        }
        out.append("## 往上翻到顶（像素走私犯）")
        out.append("- 最长一帧 \(Int(scroll["frame"] ?? -1)) ms；往前补了 \(Int(scroll["adds"] ?? -1)) 回，正看着的那块最多挪了 \(Int(scroll["jump"] ?? -1)) 点；排着 \(Int(scroll["rows"] ?? -1)) 条")
        out.append("")
        out.append("## App 原始记录")
        out += raw.filter { $0.hasPrefix("open ") } + raw.filter { $0.hasPrefix("scroll ") }.suffix(6)
        let text = out.joined(separator: "\n")
        print(text)
        let a = XCTAttachment(string: text)
        a.name = "265-打开时间"
        a.lifetime = .keepAlways
        add(a)
        if let dir = shotsDir {
            try? text.write(to: URL(fileURLWithPath: dir).appendingPathComponent("265-打开时间.txt"), atomically: true, encoding: .utf8)
        }
        let v = median(col(bot, "visible")), over = median(col(bot, "settled")) - median(col(empty, "settled"))
        XCTAssertTrue(v >= 0 && v <= goalVisible, "265-像素走私犯最新那条 \(Int(v)) ms 才排上，要 ≤ \(Int(goalVisible))")
        XCTAssertTrue(over <= goalOver, "265-像素走私犯比空窗多 \(Int(over)) ms，要 ≤ \(Int(goalOver))")
        XCTAssertTrue((scroll["jump"] ?? 0) <= 40, "265-往前补的时候看着的那块挪了 \(Int(scroll["jump"] ?? -1)) 点")
    }

    // ---------------------------------------------------------------- 3
    func testLinkToOldLineInHeavyWindow() {
        launch("heavy-link")
        let pic = any("bots.pic.zh20.0")
        if !pic.waitForExistence(timeout: 40) { shot("265-第20条没排出来") }
        XCTAssertTrue(pic.exists, "265-提醒指的第 20 条没排出来")
        var ok = false
        for _ in 0..<12 { if pic.isHittable { ok = true; break }; usleep(500_000) }
        if !ok { shot("265-没落在第20条") }
        XCTAssertTrue(ok, "265-提醒指的第 20 条不在屏幕上")
    }
}
