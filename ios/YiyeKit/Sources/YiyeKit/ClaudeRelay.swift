import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// 388：直连 Claude 的那根管子：中转站 luruseng-relay 的 /ai（pc-butler 386、387）。
// 点钞机（总舵 tiexie DianChaoAI.swift）先走通的那套搬过来，去掉它自己的模型表和提示词：ONE 里别的功能要用大脑，也走这一份。
// app 里没有 Anthropic 的钥匙，只有一张通行证（cid）：大管家给（信箱 ask=ai），手机存钥匙串。通行证不进日志、不进诊断、不进截图。

public enum ClaudeRelayError: Error, Equatable, Sendable {
    /// 额度用完、站里没钥匙：歇 30 分钟再问
    case quota
    /// 通行证不认（撤了、没登记）：已经扔掉，再问大管家要一张
    case pass
    /// 手机没网
    case offline
    /// 别的：中转站连不上、超时、5xx、429 两回、回的不是要的样子
    case other(String)
}

/// 用哪个模型、想多深（low / medium / high…）
public struct ClaudeModel: Codable, Equatable, Sendable {
    public var model: String
    public var effort: String
    public init(model: String, effort: String) { self.model = model; self.effort = effort }
}

/// 一条消息里的一段：字，或者一张 JPEG
public enum ClaudePart: Equatable, Sendable {
    case text(String)
    case jpeg(Data)
}

/// 通行证、「歇到几点」放在哪儿：手机上是钥匙串 + UserDefaults，单测里放内存
public protocol ClaudePassBox: Sendable {
    func pass() -> String?
    func keep(pass: String?)
    func restUntil() -> Date
    func keep(restUntil: Date)
}

public actor ClaudeRelay {
    public struct Reply: Sendable {
        public var status: Int
        /// 键一律小写
        public var headers: [String: String]
        public var body: Data
        public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
            self.status = status; self.headers = headers; self.body = body
        }
    }

    public typealias Exchange = @Sendable (URLRequest) async throws -> Reply

    public static let restFor: TimeInterval = 30 * 60
    /// 429 最多等这么几秒
    public static let worthWaiting: Double = 8
    public static let confFor: TimeInterval = 600
    public static let maxTokens = 16_000

    private let base: URL
    private let box: any ClaudePassBox
    private let exchange: Exchange
    private let now: @Sendable () -> Date
    private let pause: @Sendable (Double) async -> Void
    private var table: (at: Date, body: Data)?

    public init(base: URL, box: any ClaudePassBox,
                exchange: @escaping Exchange = ClaudeRelay.urlSession,
                now: @escaping @Sendable () -> Date = { Date() },
                pause: @escaping @Sendable (Double) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }) {
        self.base = base; self.box = box; self.exchange = exchange; self.now = now; self.pause = pause
    }

    /// 真的走网络的那一层
    public static let urlSession: Exchange = { req in
        let (d, r) = try await URLSession.shared.data(for: req)
        let h = r as? HTTPURLResponse
        var hs: [String: String] = [:]
        for (k, v) in h?.allHeaderFields ?? [:] { hs[String(describing: k).lowercased()] = String(describing: v) }
        return Reply(status: h?.statusCode ?? 0, headers: hs, body: d)
    }

    // ---------------------------------------------------------------- 现在能不能问
    public nonisolated var hasPass: Bool { box.pass() != nil }

    /// 30 分钟里回过「额度用完」：先不敲它
    public nonisolated var resting: Bool { now() < box.restUntil() }

    /// 大管家给的通行证：收下（顺手把「歇着」清掉：新的一张从头来）
    public nonisolated func adopt(pass: String) {
        box.keep(pass: pass)
        box.keep(restUntil: .distantPast)
    }

    // ---------------------------------------------------------------- 模型表
    /// 中转站的模型表里 section 那一段（/ai/conf 的 conf.<section>，值都是字）。缓存 10 分钟。没钥匙、歇着：quota
    public func conf(_ section: String) async throws -> [String: String] {
        let body: Data
        if let t = table, now().timeIntervalSince(t.at) < ClaudeRelay.confFor {
            body = t.body
        } else {
            let r = try await send("ai/conf", timeout: 20)
            guard r.status == 200, let j = ClaudeRelay.object(r.body), (j["ok"] as? Bool) == true else {
                throw ClaudeRelayError.other("中转站模型表 \(r.status)")
            }
            if (j["key"] as? Bool) != true { throw rested() }
            if let rest = (j["rest"] as? NSNumber)?.doubleValue, rest / 1000 > now().timeIntervalSince1970 { throw rested() }
            table = (now(), r.body)
            body = r.body
        }
        let all = ClaudeRelay.object(body)?["conf"] as? [String: Any]
        return ((all?[section] as? [String: Any]) ?? [:]).compactMapValues { $0 as? String }
    }

    // ---------------------------------------------------------------- 问一遍
    /// 系统提示 + 一条消息 → 回答的字。撞限速（429）几秒就能过的等一回再来，要等更久的不等（后面还有大管家）；额度用完记下，30 分钟不再问
    public func text(_ m: ClaudeModel, system: String, parts: [ClaudePart], timeout: TimeInterval) async throws -> String {
        let body = ClaudeRelay.body(m, system: system, parts: parts)
        var tries = 0
        while true {
            let r = try await send("ai/messages", body: body, timeout: timeout)
            let j = ClaudeRelay.object(r.body)
            let why = (j?["why"] as? String) ?? ""
            if r.status == 503, why == "quota" || why == "nokey" { throw rested() }
            let wait = max(1, Double(r.headers["retry-after"] ?? "") ?? 3)
            if r.status == 429, tries == 0, wait <= ClaudeRelay.worthWaiting {
                tries += 1
                await pause(wait)
                try Task.checkCancellation()
                continue
            }
            guard r.status == 200, let j else {
                let said = ((j?["error"] as? [String: Any])?["message"] as? String) ?? why
                throw ClaudeRelayError.other("Claude \(r.status) \(said.prefix(80))")
            }
            if (j["stop_reason"] as? String) == "max_tokens" { throw ClaudeRelayError.other("Claude 写到上限没写完") }
            return ((j["content"] as? [[String: Any]]) ?? []).filter { ($0["type"] as? String) == "text" }
                .compactMap { $0["text"] as? String }.joined()
        }
    }

    /// 同上，要的是一个 JSON 对象：围栏、前后的话去掉，交出那个对象的原文
    public func json(_ m: ClaudeModel, system: String, parts: [ClaudePart], timeout: TimeInterval) async throws -> Data {
        let said = try await text(m, system: system, parts: parts, timeout: timeout)
        guard let d = ClaudeJSON.object(in: said) else { throw ClaudeRelayError.other("Claude 回的不是 JSON") }
        return d
    }

    /// Claude Messages 的正文：提示当 system（加缓存），字和图照顺序排在一条 user 消息里
    public static func body(_ m: ClaudeModel, system: String, parts: [ClaudePart]) -> Data {
        let content: [[String: Any]] = parts.map { p in
            switch p {
            case .text(let s):
                return ["type": "text", "text": s]
            case .jpeg(let d):
                return ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": d.base64EncodedString()]]
            }
        }
        let sys: [String: Any] = ["type": "text", "text": system, "cache_control": ["type": "ephemeral"]]
        let o: [String: Any] = ["model": m.model, "max_tokens": maxTokens, "output_config": ["effort": m.effort],
                                "system": [sys], "messages": [["role": "user", "content": content]]]
        return (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    // ---------------------------------------------------------------- 里头
    private func send(_ path: String, body: Data? = nil, timeout: TimeInterval) async throws -> Reply {
        guard let pass = box.pass() else { throw ClaudeRelayError.pass }
        var req = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: timeout)
        req.setValue(pass, forHTTPHeaderField: "x-lr-cid")
        if let body {
            req.httpMethod = "POST"
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(String(body.count), forHTTPHeaderField: "Content-Length")
        }
        let r: Reply
        do {
            r = try await exchange(req)
        } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            if ClaudeRelay.isOffline(error) { throw ClaudeRelayError.offline }
            throw ClaudeRelayError.other("中转站连不上：\(error.localizedDescription)")
        }
        if r.status == 403 {
            guard (ClaudeRelay.object(r.body)?["why"] as? String) == "cid" else { throw ClaudeRelayError.other("中转站不让进（403）") }
            box.keep(pass: nil)
            table = nil
            throw ClaudeRelayError.pass
        }
        return r
    }

    private func rested() -> ClaudeRelayError {
        box.keep(restUntil: now().addingTimeInterval(ClaudeRelay.restFor))
        table = nil
        return .quota
    }

    static func object(_ d: Data) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }

    public static func isOffline(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff].contains(code)
    }
}

/// 大脑写的 JSON：外面可能裹着 ``` 围栏、前后带一句话，字符串里还可能有没转义的换行
public enum ClaudeJSON {
    public static func object(in text: String) -> Data? {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b else { return nil }
        let raw = String(text[a...b])
        for s in [raw, escaped(raw)] {
            let d = Data(s.utf8)
            if (try? JSONSerialization.jsonObject(with: d)) is [String: Any] { return d }
        }
        return nil
    }

    /// 字符串里直接敲的换行、制表符补上转义（别的不动）
    static func escaped(_ s: String) -> String {
        var out = ""
        var inside = false, slash = false
        for u in s.unicodeScalars {
            if inside, !slash, u.value < 0x20 {
                switch u {
                case "\n": out += "\\n"
                case "\r": out += "\\r"
                case "\t": out += "\\t"
                default: break
                }
                continue
            }
            if slash { slash = false } else if u == "\\" { slash = inside } else if u == "\"" { inside.toggle() }
            out.unicodeScalars.append(u)
        }
        return out
    }
}

/// 最多等这么久，到点抛 late，手上那件取消
public enum Patience {
    public struct Late: Error, Equatable { public init() {} }

    public static func wait<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
                throw Late()
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw CancellationError() }
            return first
        }
    }
}
