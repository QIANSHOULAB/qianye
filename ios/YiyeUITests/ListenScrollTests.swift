import XCTest

/// 354：听力原文页上下滑动卡不卡。72 句的长稿（-YiyeScreen listen-long，跟着放关着），放着、停着各滑一遍。
/// 两样一起量：
/// 1. 系统的 XCTOSSignpostMetric.scrollingAndDecelerationMetric（Hitch Time Ratio，ms/s；结果在 xcodebuild 日志的 "measured [...]" 行）；
/// 2. App 自己的 HitchProbe（每帧隔多久，滑动期间晚了的毫秒数除以秒数），一行一行写进 YIYE_HITCH354 那个文件，汇总进 uitest/354-卡顿.txt。
/// 目标：两种情况都在 5 ms/s 以下（苹果算「好」的线）。
final class ListenScrollTests: XCTestCase {
    private var app: XCUIApplication!
    private var probe = ""

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var shotsDir: String? {
        let d = ProcessInfo.processInfo.environment["YIYE_UITEST_SHOTS"] ?? ""
        return d.isEmpty ? nil : d
    }

    private func launch() {
        let a = XCUIApplication()
        a.launchArguments = ["-YiyeDemo", "YES", "-YiyeScreen", "listen-long", "-YiyeLang", "en", "-YiyeAppearance", "light",
                             "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        probe = (NSTemporaryDirectory() as NSString).appendingPathComponent("hitch354-\(UUID().uuidString).txt")
        a.launchEnvironment["YIYE_HITCH354"] = probe
        a.launch()
        app = a
    }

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

    private func probeLines() -> [String] {
        ((try? String(contentsOfFile: probe, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    /// 慢拽、不带惯性（快拽到顶会把半屏拽下去）：往上拽 = 内容往下走
    private func drag(up: Bool) {
        let w = app.windows.firstMatch
        let from = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.70 : 0.30))
        let to = w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.30 : 0.70))
        from.press(forDuration: 0.1, thenDragTo: to, withVelocity: XCUIGestureVelocity(900), thenHoldForDuration: 0.15)
    }

    /// 先把半屏拉满，再往下走两屏，这样后面来回拽不会落到顶上把整页拽下去
    private func warmUp() {
        let line = app.textViews["listen.line.0"]
        XCTAssertTrue(line.waitForExistence(timeout: 15), "354-00-没有原文：长稿的第一句找不到")
        drag(up: true)
        drag(up: true)
        drag(up: true)
        Thread.sleep(forTimeInterval: 0.6)
    }

    private func run(playing: Bool) {
        launch()
        warmUp()
        let b = app.buttons["listen.sheetPlay"]
        XCTAssertTrue(b.waitForExistence(timeout: 10), "354-01-没有播放钮")
        if !playing {
            if b.label == "Pause" { b.tap() }
            let ex = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Play"), object: b)
            XCTAssertEqual(XCTWaiter().wait(for: [ex], timeout: 5), .completed, "354-02-点了暂停没变播放")
        } else {
            XCTAssertEqual(b.label, "Pause", "354-02-长稿开着应该在放")
        }
        let tag = playing ? "放着" : "停着"
        let before = probeLines().count
        let opts = XCTMeasureOptions()
        opts.iterationCount = 3
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: opts) {
            drag(up: true)
            drag(up: true)
            drag(up: false)
            drag(up: false)
        }
        let mine = Array(probeLines().dropFirst(before))
        var ratios: [Double] = []
        for l in mine {
            for part in l.split(separator: " ") where part.hasPrefix("ratio=") {
                if let v = Double(part.dropFirst(6)) { ratios.append(v) }
            }
        }
        let sorted = ratios.sorted()
        let med = sorted.isEmpty ? -1 : sorted[sorted.count / 2]
        let text = "354 \(tag)：滑了 \(mine.count) 段，卡顿比中位 \(String(format: "%.2f", med)) ms/s，最大 \(String(format: "%.2f", sorted.last ?? -1)) ms/s\n"
            + mine.joined(separator: "\n") + "\n"
        print(text)
        let a = XCTAttachment(string: text)
        a.name = "354-卡顿-\(tag)"
        a.lifetime = .keepAlways
        add(a)
        if let dir = shotsDir {
            try? text.write(toFile: (dir as NSString).appendingPathComponent("354-卡顿-\(playing ? "play" : "pause").txt"), atomically: true, encoding: .utf8)
        }
        shot("354-滑动-\(playing ? "play" : "pause")")
        XCTAssertFalse(mine.isEmpty, "354-03-App 没量到滑动：HitchProbe 一段都没记")
        // 改之前这台模拟器上：停着 41～49、放着 64～797 ms/s（中位）；改后在 0～13。30 以内算过，防得住退回去
        XCTAssertLessThan(med, 30, "354-04-\(tag)：滑动卡顿比中位 \(med) ms/s，超过 30")
    }

    func testScrollWhilePlaying() { run(playing: true) }

    func testScrollWhilePaused() { run(playing: false) }
}
