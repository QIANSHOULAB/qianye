import XCTest

/// 359 便签第一次点进去，光标要落在点的那个字旁边（以前落在最后一行末尾）。
/// 画面 caret-note：一条有标题、折行的长段、清单的便签，没弹键盘。App 在屏幕角上写两行（Demo 才有）：
/// caret.map「名字:Markdown 位置:x,y」（没弹键盘、记号全藏着时，那个字左边三成处在屏幕上的位置），
/// caret.pos 光标现在在 Markdown 里第几个位置。点一下，等一会儿，对 caret.pos。
final class CaretTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch() {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "caret-note", "-YiyeLang", "en", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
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

    private func tag(_ id: String) -> String {
        let t = app.staticTexts[id].firstMatch
        return t.exists ? t.label : ""
    }

    private func waitTag(_ id: String, timeout: TimeInterval = 12) -> String {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            let t = tag(id)
            if !t.isEmpty { return t }
            usleep(200_000)
        }
        return tag(id)
    }

    private struct Probe { var offset: Int; var x: CGFloat; var y: CGFloat }

    /// 开 caret-note，读 caret.map
    private func openAndMap() -> [String: Probe] {
        launch()
        let raw = waitTag("caret.map")
        var map: [String: Probe] = [:]
        for part in raw.split(separator: ";") {
            let f = part.split(separator: ":")
            guard f.count == 3, let off = Int(f[1]) else { continue }
            let xy = f[2].split(separator: ",")
            guard xy.count == 2, let x = Double(xy[0]), let y = Double(xy[1]) else { continue }
            map[String(f[0])] = Probe(offset: off, x: CGFloat(x), y: CGFloat(y))
        }
        check(map.count == 5, "C0-没有位置", "App 没报出要点的位置（caret.map「\(raw)」）")
        return map
    }

    private func tap(_ p: Probe) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y)).tap()
    }

    /// 点完等 1.5 秒（系统晚放的光标、重染都收完了），读光标位置
    private func caretAfterTap(_ p: Probe) -> Int {
        tap(p)
        sleep(2)
        return Int(tag("caret.pos")) ?? -1
    }

    /// 点的是字：光标在这个字前面或后面都算「旁边」
    private func assertNear(_ got: Int, _ p: Probe, _ name: String) {
        check(got == p.offset || got == p.offset + 1, name, "点的字在第 \(p.offset) 位，光标却在第 \(got) 位")
    }

    // 点第 2 段（折了行的长段）中间某个字
    func testTapMiddleOfSecondParagraph() {
        let m = openAndMap()
        let p = m["para"]!
        assertNear(caretAfterTap(p), p, "C1-段中间")
        shot("C1-点第二段")
        // 已经在编辑时：点清单那行，照旧跟手（键盘起来后排版动过，位置按点之前量的、差几个字都算在那一行）
        let b = m["bullet"]!
        let got = caretAfterTap(b)
        check(abs(got - b.offset) <= 10, "C1b-编辑中点清单", "编辑中点清单那行（第 \(b.offset) 位），光标却在第 \(got) 位")
    }

    // 点标题（带 # 记号）
    func testTapHeading() {
        let m = openAndMap()
        let p = m["head"]!
        assertNear(caretAfterTap(p), p, "C2-标题")
        shot("C2-点标题")
    }

    // 点清单行（带 - 记号）：露出记号以后光标还在那个字旁边
    func testTapBullet() {
        let m = openAndMap()
        let p = m["bullet"]!
        assertNear(caretAfterTap(p), p, "C3-清单")
        shot("C3-点清单")
    }

    // 点最后一行：光标在那一行的头上，不是末尾
    func testTapLastLineStart() {
        let m = openAndMap()
        let p = m["last"]!
        let tail = m["tail"]!
        let got = caretAfterTap(p)
        assertNear(got, p, "C4-最后一行头")
        check(got < tail.offset - 5, "C4-落到末尾", "点最后一行第一个字，光标却在第 \(got) 位（全文 \(tail.offset)）")
    }

    // 点最后一行下面的空白：落在末尾
    func testTapBlankBelowLastLine() {
        let m = openAndMap()
        let t = m["tail"]!
        let got = caretAfterTap(t)
        check(got == t.offset, "C5-空白", "点最后一行下面的空白，光标该在末尾（第 \(t.offset) 位），实际第 \(got) 位")
        shot("C5-点空白")
    }
}
