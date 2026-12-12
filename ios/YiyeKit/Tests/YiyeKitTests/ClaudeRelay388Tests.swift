import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import YiyeKit

/// 内存里的通行证盒子
final class FakePassBox: ClaudePassBox, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    private var rest = Date.distantPast
    init(_ pass: String? = "PASS-0001") { value = pass }
    func pass() -> String? { lock.lock(); defer { lock.unlock() }; return value }
    func keep(pass: String?) { lock.lock(); value = pass; lock.unlock() }
    func restUntil() -> Date { lock.lock(); defer { lock.unlock() }; return rest }
    func keep(restUntil: Date) { lock.lock(); rest = restUntil; lock.unlock() }
}

/// 假的中转站：一条一条照写好的回，记下收到过什么
final class FakeClaude: @unchecked Sendable {
    enum Turn {
        case reply(Int, [String: String], String)
        case fail(Error)
        static func ok(_ s: String) -> Turn { .reply(200, [:], s) }
    }
    private let lock = NSLock()
    private var turns: [Turn]
    private(set) var seen: [URLRequest] = []
    private(set) var waited: [Double] = []
    var time = Date(timeIntervalSince1970: 1_790_000_000)

    init(_ turns: [Turn]) { self.turns = turns }

    func take(_ r: URLRequest) throws -> ClaudeRelay.Reply {
        lock.lock(); defer { lock.unlock() }
        seen.append(r)
        guard !turns.isEmpty else { throw URLError(.badServerResponse) }
        switch turns.removeFirst() {
        case .reply(let st, let h, let b): return ClaudeRelay.Reply(status: st, headers: h, body: Data(b.utf8))
        case .fail(let e): throw e
        }
    }

    func wait(_ s: Double) { lock.lock(); waited.append(s); lock.unlock() }

    func relay(_ box: FakePassBox) -> ClaudeRelay {
        ClaudeRelay(base: URL(string: "https://relay.example")!, box: box, exchange: { try self.take($0) }, now: { self.time }, pause: { self.wait($0) })
    }

    /// Claude 回一段字的样子
    static func said(_ text: String, stop: String = "end_turn") -> Turn {
        let o: [String: Any] = ["type": "message", "stop_reason": stop, "content": [["type": "thinking", "thinking": "…"], ["type": "text", "text": text]]]
        return .ok(String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self))
    }
}

/// 388：直连 Claude 那根管子：通行证、额度、限速、超时、模型表、回的不是 JSON，各走哪条路
final class ClaudeRelay388Tests: XCTestCase {
    private let sonnet = ClaudeModel(model: "claude-sonnet-5-5", effort: "low")

    private func ask(_ f: FakeClaude, _ box: FakePassBox) async -> Result<Data, Error> {
        do { return .success(try await f.relay(box).json(sonnet, system: "S", parts: [.text("hi")], timeout: 60)) } catch { return .failure(error) }
    }

    private func why(_ r: Result<Data, Error>) -> ClaudeRelayError? {
        if case .failure(let e) = r { return e as? ClaudeRelayError }
        return nil
    }

    func testRequestLooksRight() async throws {
        let f = FakeClaude([FakeClaude.said("{\"text\":\"你好\"}")])
        let d = try await f.relay(FakePassBox()).json(ClaudeModel(model: "claude-opus-5-5", effort: "medium"), system: "提示",
                                                      parts: [.text("照片 1："), .jpeg(Data([1, 2, 3])), .text("请求")], timeout: 150)
        XCTAssertEqual(String(decoding: d, as: UTF8.self), "{\"text\":\"你好\"}")
        let r = try XCTUnwrap(f.seen.first)
        XCTAssertEqual(r.url?.absoluteString, "https://relay.example/ai/messages")
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.timeoutInterval, 150)
        XCTAssertEqual(r.value(forHTTPHeaderField: "x-lr-cid"), "PASS-0001")
        XCTAssertNil(r.value(forHTTPHeaderField: "x-api-key"))                      // app 里没有钥匙
        let body = try XCTUnwrap(r.httpBody)
        XCTAssertEqual(r.value(forHTTPHeaderField: "Content-Length"), String(body.count))
        let o = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(o["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual((o["output_config"] as? [String: Any])?["effort"] as? String, "medium")
        XCTAssertNil(o["stream"])
        let sys = try XCTUnwrap((o["system"] as? [[String: Any]])?.first)
        XCTAssertEqual(sys["text"] as? String, "提示")
        XCTAssertEqual((sys["cache_control"] as? [String: Any])?["type"] as? String, "ephemeral")
        let content = try XCTUnwrap((o["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]])
        XCTAssertEqual(content.map { $0["type"] as? String }, ["text", "image", "text"])
        let src = try XCTUnwrap(content[1]["source"] as? [String: Any])
        XCTAssertEqual(src["media_type"] as? String, "image/jpeg")
        XCTAssertEqual(src["data"] as? String, Data([1, 2, 3]).base64EncodedString())
    }

    func testNoPassNeverKnocks() async {
        let f = FakeClaude([])
        let box = FakePassBox(nil)
        XCTAssertFalse(f.relay(box).hasPass)
        let r = await ask(f, box)
        XCTAssertEqual(why(r), .pass)
        XCTAssertTrue(f.seen.isEmpty)
    }

    /// 403 why=cid：通行证扔掉；别的 403 留着
    func testPassRefused() async {
        let f = FakeClaude([.reply(403, [:], "{\"ok\":false,\"why\":\"cid\"}")])
        let box = FakePassBox()
        let r = await ask(f, box)
        XCTAssertEqual(why(r), .pass)
        XCTAssertNil(box.pass())

        let g = FakeClaude([.reply(403, [:], "{\"ok\":false,\"why\":\"path\"}")])
        let box2 = FakePassBox()
        let r2 = await ask(g, box2)
        XCTAssertEqual(why(r2), .other("中转站不让进（403）"))
        XCTAssertEqual(box2.pass(), "PASS-0001")
    }

    /// 503 quota / nokey：歇 30 分钟；过了就能再问；给了新通行证也清掉
    func testQuotaRests() async {
        for w in ["quota", "nokey"] {
            let f = FakeClaude([.reply(503, [:], "{\"ok\":false,\"why\":\"\(w)\"}")])
            let box = FakePassBox()
            let relay = f.relay(box)
            XCTAssertFalse(relay.resting)
            let r = await ask(f, box)
            XCTAssertEqual(why(r), .quota)
            XCTAssertTrue(relay.resting)
            f.time = f.time.addingTimeInterval(29 * 60)
            XCTAssertTrue(relay.resting)
            f.time = f.time.addingTimeInterval(2 * 60)
            XCTAssertFalse(relay.resting)
        }
        let f = FakeClaude([.reply(503, [:], "{\"why\":\"quota\"}")])
        let box = FakePassBox()
        _ = await ask(f, box)
        f.relay(box).adopt(pass: "PASS-0002")
        XCTAssertFalse(f.relay(box).resting)
        XCTAssertEqual(box.pass(), "PASS-0002")
    }

    /// 429：照 retry-after 等一回再来；再撞就算了，没写等 3 秒。要等很久的（一天的次数用完、别人在试额度）不等，马上换下一条路
    func testRateLimitWaitsOnce() async {
        let f = FakeClaude([.reply(429, ["retry-after": "7"], "{}"), FakeClaude.said("{\"a\":1}")])
        let r = await ask(f, FakePassBox())
        XCTAssertNil(why(r))
        XCTAssertEqual(f.waited, [7])
        XCTAssertEqual(f.seen.count, 2)

        let g = FakeClaude([.reply(429, ["retry-after": "30"], "{\"why\":\"probing\"}")])
        let r2 = await ask(g, FakePassBox())
        XCTAssertEqual(why(r2), .other("Claude 429 probing"))
        XCTAssertEqual(g.waited, [])
        XCTAssertEqual(g.seen.count, 1)

        let twice = FakeClaude([.reply(429, ["retry-after": "0"], "{}"), .reply(429, [:], "{\"why\":\"day\"}")])
        let r3 = await ask(twice, FakePassBox())
        XCTAssertEqual(why(r3), .other("Claude 429 day"))
        XCTAssertEqual(twice.waited, [1])

        let h = FakeClaude([.reply(429, [:], "{}"), FakeClaude.said("{}")])
        _ = await ask(h, FakePassBox())
        XCTAssertEqual(h.waited, [3])
    }

    func testTimeoutAndOffline() async {
        let slow = FakeClaude([.fail(URLError(.timedOut))])
        guard case .other = why(await ask(slow, FakePassBox())) else { return XCTFail("超时该算 other") }
        for code in [URLError.Code.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed] {
            let f = FakeClaude([.fail(URLError(code))])
            let r = await ask(f, FakePassBox())
            XCTAssertEqual(why(r), .offline)
        }
        let f = FakeClaude([.fail(CancellationError())])
        if case .failure(let e) = await ask(f, FakePassBox()) { XCTAssertTrue(e is CancellationError) } else { XCTFail("取消了不该有结果") }
    }

    func testBadAnswers() async {
        let boom = await ask(FakeClaude([.reply(529, [:], "{\"error\":{\"message\":\"Overloaded\"}}")]), FakePassBox())
        XCTAssertEqual(why(boom), .other("Claude 529 Overloaded"))
        let html = await ask(FakeClaude([.reply(502, [:], "<html>")]), FakePassBox())
        XCTAssertEqual(why(html), .other("Claude 502 "))
        let cut = await ask(FakeClaude([FakeClaude.said("{\"text\":\"…", stop: "max_tokens")]), FakePassBox())
        XCTAssertEqual(why(cut), .other("Claude 写到上限没写完"))
        let chat = await ask(FakeClaude([FakeClaude.said("翻好了，意思是你好。")]), FakePassBox())
        XCTAssertEqual(why(chat), .other("Claude 回的不是 JSON"))
    }

    /// 模型表：只取要的那一段，缓存 10 分钟；没钥匙、歇着 = quota；坏了 = other
    func testConf() async throws {
        let good = #"{"ok":true,"key":true,"rest":null,"conf":{"v":1,"luru":{"model":"x"},"fanyi":{"text_model":"claude-sonnet-5-5","text_effort":"low","photo_model":"claude-opus-5-5","photo_effort":"high"}}}"#
        let f = FakeClaude([.ok(good), .ok(good)])
        let relay = f.relay(FakePassBox())
        let c = try await relay.conf("fanyi")
        XCTAssertEqual(TransModels(c).of(.photo), ClaudeModel(model: "claude-opus-5-5", effort: "high"))
        XCTAssertEqual(f.seen.first?.url?.path, "/ai/conf")
        XCTAssertEqual(f.seen.first?.httpMethod, "GET")
        let other = try await relay.conf("没有这一段")
        XCTAssertEqual(other, [:])
        XCTAssertEqual(f.seen.count, 1)
        f.time = f.time.addingTimeInterval(601)
        _ = try await relay.conf("fanyi")
        XCTAssertEqual(f.seen.count, 2)

        for s in [#"{"ok":true,"key":false,"conf":{}}"#, #"{"ok":true,"key":true,"rest":1790000600000,"conf":{}}"#] {
            let g = FakeClaude([.ok(s)])
            let box = FakePassBox()
            let r = g.relay(box)
            do { _ = try await r.conf("fanyi"); XCTFail("该歇着") } catch { XCTAssertEqual(error as? ClaudeRelayError, .quota) }
            XCTAssertTrue(r.resting)
        }
        let past = FakeClaude([.ok(#"{"ok":true,"key":true,"rest":1780000000000,"conf":{"fanyi":{}}}"#)])
        let empty = try await past.relay(FakePassBox()).conf("fanyi")
        XCTAssertEqual(TransModels(empty), TransModels())                           // 没写的用默认
        do { _ = try await FakeClaude([.reply(500, [:], "")]).relay(FakePassBox()).conf("fanyi"); XCTFail("500 该抛") } catch {
            XCTAssertEqual(error as? ClaudeRelayError, .other("中转站模型表 500"))
        }
    }

    func testDefaultModels() {
        let m = TransModels()
        XCTAssertEqual(m.of(.text), ClaudeModel(model: "claude-sonnet-5-5", effort: "low"))
        XCTAssertEqual(m.of(.photo), ClaudeModel(model: "claude-opus-5-5", effort: "medium"))
        XCTAssertEqual(m.of(.cnc), m.of(.photo))
        XCTAssertEqual(TransModels(["text_model": " ", "text_effort": "high"]).text, ClaudeModel(model: "claude-sonnet-5-5", effort: "high"))
    }

    /// 大脑多嘴、带围栏、字符串里直接敲了换行：照样拿得到那个对象
    func testJSONInTalk() throws {
        func pick(_ s: String) throws -> [String: Any]? { try ClaudeJSON.object(in: s).flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
        XCTAssertEqual(try pick("好的：\n```json\n{\"text\":\"a {b} c\"}\n```\n完")?["text"] as? String, "a {b} c")
        XCTAssertEqual(try pick("{\"text\":\"第一行\n第二行\t\\\"引号\\\"\"}")?["text"] as? String, "第一行\n第二行\t\"引号\"")
        XCTAssertNil(try pick("没有花括号"))
        XCTAssertNil(try pick("{坏的}"))
        XCTAssertNil(try pick("} {"))
    }

    func testPatience() async {
        let quick = try? await Patience.wait(5) { 7 }
        XCTAssertEqual(quick, 7)
        do {
            _ = try await Patience.wait(0.05) { try await Task.sleep(nanoseconds: 3_000_000_000); return 1 }
            XCTFail("该到点")
        } catch { XCTAssertTrue(error is Patience.Late) }
        do {
            _ = try await Patience.wait(5) { () async throws -> Int in throw ClaudeRelayError.quota }
            XCTFail("该原样抛")
        } catch { XCTAssertEqual(error as? ClaudeRelayError, .quota) }
    }
}
