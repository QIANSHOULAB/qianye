import XCTest
@testable import YiyeKit

/// 425：聊天回字自动念——念哪些字、微软念书服务的口令（对 edge-tts 的 Python 算出来的数）、念不念
final class AutoRead425Tests: XCTestCase {
    // ---------------------------------------------------------------- 口令：Python 的 drm.generate_sec_ms_gec_v2(ts) 算的
    func testTokenMatchesEdgeTTSPython() {
        let want: [(Double, String)] = [
            (1765900000.0, "C7C6AB17E4EF2C2E-1A6BF56C7C9716A05594614506177B78F302373F4C536ADB231860AB3D50D3F1"),
            (1766000123.5, "7D293CB9B3F1B8BC-A3EF9CC5E880CEA3BB39186BE6D4AE65A3C86DE83B735E62879FA7B883EAB252"),
            (1700000000.0, "2CD23A2CA0B2595A-F3C846C370E05F9CC83ACC5F995C5F5D87A4D0F14CE8936A0F902E64099E38A2"),
        ]
        for (ts, token) in want {
            XCTAssertEqual(EdgeTTS.secMSGEC(unix: ts), token, "ts \(ts)")
        }
    }

    func testTokenSameWithinFiveMinutes() {
        XCTAssertEqual(EdgeTTS.secMSGEC(unix: 1765900000), EdgeTTS.secMSGEC(unix: 1765900000 + 100))
        XCTAssertNotEqual(EdgeTTS.secMSGEC(unix: 1765900000), EdgeTTS.secMSGEC(unix: 1765900000 + 400))
    }

    func testRequestsLookRight() {
        let u = EdgeTTS.url(now: Date(timeIntervalSince1970: 1765900000), connection: "abc").absoluteString
        XCTAssertTrue(u.hasPrefix("wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1?TrustedClientToken="))
        XCTAssertTrue(u.contains("&ConnectionId=abc&Sec-MS-GEC=C7C6AB17E4EF2C2E-"))
        XCTAssertTrue(u.hasSuffix("&Sec-MS-GEC-Version=2-143.0.3650.75"))
        let s = EdgeTTS.ssmlMessage(text: "a<b & 好", request: "r1", timestamp: "T")
        XCTAssertTrue(s.contains("Path:ssml\r\n\r\n<speak"))
        XCTAssertTrue(s.contains("voice name='zh-CN-XiaoxiaoNeural'"))
        XCTAssertTrue(s.contains("rate='+5%'"))
        XCTAssertTrue(s.contains("a&lt;b &amp; 好"))
        XCTAssertTrue(EdgeTTS.configMessage(timestamp: "T").contains("Path:speech.config"))
    }

    func testAudioFrame() {
        let head = "X-RequestId:1\r\nContent-Type:audio/mpeg\r\nX-Stream-Id:2\r\nPath:audio"
        var f = Data([UInt8(head.utf8.count >> 8), UInt8(head.utf8.count & 0xFF)])
        f.append(Data(head.utf8)); f.append(Data([1, 2, 3]))
        XCTAssertEqual(EdgeTTS.audio(in: f), Data([1, 2, 3]))
        let meta = "Path:turn.end"
        var g = Data([0, UInt8(meta.utf8.count)]); g.append(Data(meta.utf8))
        XCTAssertNil(EdgeTTS.audio(in: g))
        XCTAssertNil(EdgeTTS.audio(in: Data([0])))
    }

    // ---------------------------------------------------------------- 念哪些字
    func testPlainTextStays() {
        XCTAssertEqual(AutoReadText.clean("今天先把门窗关好，再出门。"), "今天先把门窗关好，再出门。")
        XCTAssertEqual(AutoReadText.clean("好的"), "好的。")
    }

    func testCodeBlocksAndInlineCodeNotRead() {
        let t = "先跑这个：\n```python\nprint('hi')\n```\n然后用 `ls -la` 看一下。"
        let c = AutoReadText.clean(t)
        XCTAssertFalse(c.contains("print"))
        XCTAssertFalse(c.contains("ls -la"))
        XCTAssertTrue(c.contains("先跑这个"))
        XCTAssertTrue(c.contains("然后用"))
        XCTAssertEqual(AutoReadText.clean("```\nonly code\n```"), "")
    }

    func testUnclosedCodeBlockDropsToEnd() {
        XCTAssertEqual(AutoReadText.clean("看这个\n```\nrm -rf"), "看这个。")
    }

    func testLinksAndUrls() {
        let c = AutoReadText.clean("详情看 https://example.com/a?b=1 或者 [官网](https://x.org/p) 都行 www.foo.com")
        XCTAssertFalse(c.contains("http"))
        XCTAssertFalse(c.contains("www"))
        XCTAssertTrue(c.contains("官网"))
        XCTAssertEqual(AutoReadText.clean("https://example.com"), "")
        XCTAssertEqual(AutoReadText.clean("![图](a.png)"), "")
    }

    func testMarkdownSymbolsAndEmoji() {
        let c = AutoReadText.clean("## 标题\n- **重点**一\n- _斜体_二\n> 引用 🎉✅\n1. 第一步")
        XCTAssertFalse(c.contains("#"))
        XCTAssertFalse(c.contains("*"))
        XCTAssertFalse(c.contains("_"))
        XCTAssertFalse(c.contains(">"))
        XCTAssertFalse(c.contains("🎉"))
        XCTAssertFalse(c.contains("✅"))
        XCTAssertTrue(c.contains("重点"))
        XCTAssertTrue(c.contains("第一步"))
    }

    func testMixedEnglishStaysAndSnakeCaseKept() {
        XCTAssertEqual(AutoReadText.clean("打开 Safari 再点 Share"), "打开 Safari 再点 Share。")
        XCTAssertTrue(AutoReadText.clean("变量 snake_case_name 别改").contains("snake_case_name"))
    }

    func testOnlySymbolsIsEmptyAndLongIsCut() {
        XCTAssertEqual(AutoReadText.clean("🎉🎉\n---\n"), "")
        XCTAssertEqual(AutoReadText.clean("   "), "")
        let long = String(repeating: "这是一句话。", count: 400)
        let c = AutoReadText.clean(long)
        XCTAssertLessThanOrEqual(c.count, AutoReadText.maxChars)
        XCTAssertTrue(c.hasSuffix("。"))
    }

    // ---------------------------------------------------------------- 念不念
    func testGateOffNeverSpeaks() {
        var g = AutoReadGate(on: false)
        XCTAssertNil(g.take(id: "a", text: "你好"))
    }

    func testGateSpeaksNewOnlyOnce() {
        var g = AutoReadGate(on: true)
        XCTAssertEqual(g.take(id: "a", text: "你好"), "你好。")
        XCTAssertNil(g.take(id: "a", text: "你好"))                  // 同一条寄两回
        XCTAssertNotNil(g.take(id: "b", text: "再见"))
        XCTAssertNil(g.take(id: "c", text: "```\ncode\n```"))        // 只有代码：不念
    }
}
