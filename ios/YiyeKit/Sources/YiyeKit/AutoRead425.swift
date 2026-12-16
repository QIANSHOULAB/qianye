import Foundation

// 425：聊天里回了字就用晓晓自动念。这里是能在 Mac 上单测的几块：
// 1. 念哪些字（代码块、网址、Markdown 符号、表情不念）
// 2. 微软念书服务的连接口令（Sec-MS-GEC，照 edge-tts 7.x 的算法逐行抄过来，单测拿 Python 算的数对）
// 3. 发给念书服务的几封信（speech.config、ssml）

// ================================================================ 1. 念哪些字
public enum AutoReadText {
    /// 一次最多念多少字（念书服务一封信 ≤ 4096 字节，汉字 3 字节）
    public static let maxChars = 1000

    /// 回答的正文念出来的样子：空的回 ""（不念）
    public static func clean(_ raw: String) -> String {
        var s = raw
        s = s.replacingOccurrences(of: "\r\n", with: "\n")
        // 代码块：```…```（没收口的算到结尾）
        s = drop(s, open: "```", close: "```")
        // 行内代码：`…`
        s = drop(s, open: "`", close: "`", keepInside: false)
        // 图片 ![x](u) 整个丢；链接 [字](u) 留字
        s = regex(s, #"!\[[^\]]*\]\([^)]*\)"#, "")
        s = regex(s, #"\[([^\]]*)\]\([^)]*\)"#, "$1")
        // 网址
        s = regex(s, #"(?i)\b(?:https?|ftp)://\S+"#, "")
        s = regex(s, #"(?i)\bwww\.\S+"#, "")
        // 行首的 Markdown：# 标题、> 引用、- * + 列表、1. 编号、表格线
        s = regex(s, #"(?m)^\s{0,3}#{1,6}\s*"#, "")
        s = regex(s, #"(?m)^\s*>+\s?"#, "")
        s = regex(s, #"(?m)^\s*[-*+•]\s+"#, "")
        s = regex(s, #"(?m)^\s*\d{1,2}[.)、]\s+"#, "")
        s = regex(s, #"(?m)^\s*\|?[\s:\-|]{3,}\|?\s*$"#, "")
        s = s.replacingOccurrences(of: "|", with: " ")
        // 加粗、斜体、删除线、下划线的符号
        s = regex(s, #"(\*\*|__|~~)"#, "")
        s = s.replacingOccurrences(of: "*", with: "")
        s = regex(s, #"(?<![A-Za-z0-9])_|_(?![A-Za-z0-9])"#, "")
        // 表情
        s = String(String.UnicodeScalarView(s.unicodeScalars.filter { !isEmoji($0) }))
        // 空白收拢：换行变停顿（句号），多个空格变一个
        s = regex(s, #"[ \t\u{3000}]+"#, " ")
        s = regex(s, #"\n{2,}"#, "\n")
        let lines = s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { hasSpeakable($0) }
        s = lines.map { l in
            if let last = l.last, "。！？!?；;，,：:…".contains(last) { return l }
            return l + "。"
        }.joined(separator: "\n")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hasSpeakable(s) else { return "" }
        return cut(s)
    }

    /// 超长的在句子边上截断
    static func cut(_ s: String) -> String {
        guard s.count > maxChars else { return s }
        let head = String(s.prefix(maxChars))
        if let i = head.lastIndex(where: { "。！？!?\n".contains($0) }), head.distance(from: head.startIndex, to: i) > maxChars / 3 {
            return String(head[...i])
        }
        return head
    }

    /// 至少有一个字或数能念
    static func hasSpeakable(_ s: String) -> Bool { s.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) } }

    static func isEmoji(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x200D, 0xFE0F, 0xFE0E, 0x20E3: return true                      // 连接符、变体选择、方框数字
        case 0x1F000...0x1FAFF, 0x2600...0x27BF, 0x2B00...0x2BFF, 0x1F1E6...0x1F1FF: return true
        case 0x2300...0x23FF: return true
        default: return false
        }
    }

    private static func regex(_ s: String, _ pattern: String, _ with: String) -> String {
        guard let r = try? NSRegularExpression(pattern: pattern) else { return s }
        return r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: with)
    }

    private static func drop(_ s: String, open: String, close: String, keepInside: Bool = false) -> String {
        var out = ""
        var rest = Substring(s)
        while let a = rest.range(of: open) {
            out += rest[..<a.lowerBound]
            let after = rest[a.upperBound...]
            if let b = after.range(of: close) { rest = after[b.upperBound...] } else { rest = ""; break }
        }
        return out + rest
    }
}

// ================================================================ 2. 微软念书服务的口令
public enum EdgeTTS {
    public static let host = "speech.platform.bing.com"
    public static let trustedToken = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    public static let chromium = "143.0.3650.75"
    public static let voice = "zh-CN-XiaoxiaoNeural"
    public static let rate = "+5%"          // 跟随 App 带的固定录音一个嗓子

    public static func url(now: Date = Date(), connection: String = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()) -> URL {
        let gec = secMSGEC(unix: now.timeIntervalSince1970)
        let s = "wss://\(host)/consumer/speech/synthesize/readaloud/edge/v1?TrustedClientToken=\(trustedToken)"
            + "&ConnectionId=\(connection)&Sec-MS-GEC=\(gec)&Sec-MS-GEC-Version=2-\(chromium)"
        return URL(string: s)!
    }

    public static var headers: [String: String] {
        let major = chromium.split(separator: ".").first.map(String.init) ?? "143"
        return [
            "Pragma": "no-cache", "Cache-Control": "no-cache",
            "Origin": "chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold",
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/\(major).0.0.0 Safari/537.36 Edg/\(major).0.0.0",
            "Accept-Language": "en-US,en;q=0.9",
            "Cookie": "muid=\(muid());",
        ]
    }

    static func muid() -> String { (0..<16).map { _ in String(format: "%02X", UInt8.random(in: 0...255)) }.joined() }

    /// 口令：Windows 文件时间（秒）取 5 分钟整，转成 100 纳秒，接上固定令牌，再过那套哈希
    public static func secMSGEC(unix: Double) -> String {
        var ticks = unix + 11_644_473_600
        ticks -= ticks.truncatingRemainder(dividingBy: 300)
        let n = UInt64(ticks) * 10_000_000
        let (cs, sha) = tokenHash(Array("\(n)\(trustedToken)".utf8))
        return "\(cs)-\(sha)"
    }

    public static func configMessage(timestamp: String) -> String {
        "X-Timestamp:\(timestamp)\r\nContent-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n"
            + #"{"context":{"synthesis":{"audio":{"metadataoptions":{"sentenceBoundaryEnabled":"false","wordBoundaryEnabled":"false"},"outputFormat":"audio-24khz-48kbitrate-mono-mp3"}}}}"# + "\r\n"
    }

    public static func ssmlMessage(text: String, request: String = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(), timestamp: String) -> String {
        "X-RequestId:\(request)\r\nContent-Type:application/ssml+xml\r\nX-Timestamp:\(timestamp)Z\r\nPath:ssml\r\n\r\n" + ssml(text)
    }

    public static func ssml(_ text: String) -> String {
        "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='en-US'><voice name='\(voice)'>"
            + "<prosody pitch='+0Hz' rate='\(rate)' volume='+0%'>\(escape(text))</prosody></voice></speak>"
    }

    static func escape(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            switch u {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "'": out += "&apos;"
            case "\"": out += "&quot;"
            default:
                // 控制字符（换行除外）念书服务会拒
                if u.value < 32 && u != "\n" { out += " " } else { out.unicodeScalars.append(u) }
            }
        }
        return out
    }

    public static func timestamp(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "EEE MMM dd yyyy HH:mm:ss"
        return f.string(from: now) + " GMT+0000 (Coordinated Universal Time)"
    }

    /// 回来的二进制信：前 2 字节（大端）是头的长度，后面是声音；头里 Path:audio 才是声音。回 nil = 不是声音
    public static func audio(in frame: Data) -> Data? {
        guard frame.count >= 2 else { return nil }
        let n = Int(frame[frame.startIndex]) << 8 | Int(frame[frame.startIndex + 1])
        guard n + 2 <= frame.count else { return nil }
        let head = String(decoding: frame[(frame.startIndex + 2)..<(frame.startIndex + 2 + n)], as: UTF8.self)
        guard head.contains("Path:audio") else { return nil }
        return Data(frame[(frame.startIndex + 2 + n)...])
    }

    // ------------------------------------------------ 哈希（edge-tts drm.py 的逐行抄）
    private static let initial: [UInt32] = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]
    private static let state0: [UInt32] = [0xFD9FBEA2, 0x91243CE7, 0xBE499094, 0xCD2E1E0A, 0x6C006F49, 0x04BD35AB, 0xFEB0A7E4, 0x03EFFBD2]
    private static let schedule: [UInt32] = [0xEB24BF9E, 0x1558691F, 0xA0C09EE2, 0x0CFA32BA, 0xA622EE8C, 0xD1DD9491, 0xC0DD25A0,
                                             0xF9E70AB6, 0xF0C31573, 0x7058CE4E, 0x7188E606, 0x00E5AB33, 0xD258B060, 0x72766564]
    private static let k: [UInt32] = [
        0x428A2F98, 0x71374491, 0xB5C0FBCF, 0xE9B5DBA5, 0x3956C25B, 0x59F111F1, 0x923F82A4, 0xAB1C5ED5,
        0xD807AA98, 0x12835B01, 0x243185BE, 0x550C7DC3, 0x72BE5D74, 0x80DEB1FE, 0x9BDC06A7, 0xC19BF174,
        0xE49B69C1, 0xEFBE4786, 0x0FC19DC6, 0x240CA1CC, 0x2DE92C6F, 0x4A7484AA, 0x5CB0A9DC, 0x76F988DA,
        0x983E5152, 0xA831C66D, 0xB00327C8, 0xBF597FC7, 0xC6E00BF3, 0xD5A79147, 0x06CA6351, 0x14292967,
        0x27B70A85, 0x2E1B2138, 0x4D2C6DFC, 0x53380D13, 0x650A7354, 0x766A0ABB, 0x81C2C92E, 0x92722C85,
        0xA2BFE8A1, 0xA81A664B, 0xC24B8B70, 0xC76C51A3, 0xD192E819, 0xD6990624, 0xF40E3585, 0x106AA070,
        0x19A4C116, 0x1E376C08, 0x2748774C, 0x34B0BCB5, 0x391C0CB3, 0x4ED8AA4A, 0x5B9CCA4F, 0x682E6FF3,
        0x748F82EE, 0x78A5636F, 0x84C87814, 0x8CC70208, 0x90BEFFFA, 0xA4506CEB, 0xBEF9A3F7, 0xC67178F2,
    ]
    private static let adjustment: UInt32 = 0xC9DC06A7
    private static let sigma0Adj: UInt32 = 0x059C0B80
    private static let sigma1Adj: UInt32 = 0x000B92C0
    private static let cs64Coef: [(UInt32, UInt32)] = [
        (0xE82E91B1, 0xB32700D0), (0x44DE24C6, 0x88DFF51D), (0x3BEB65BC, 0x29514038), (0xC89C5933, 0xB328CBDF),
        (0x8D1EC211, 0xD405B4D5), (0x314EF5D5, 0x26E55F3C), (0xE92491B1, 0x607801C6), (0xF0A5B9D5, 0x82B2C1FB),
        (0x06064CF3, 0xFA51A3DA), (0xDA79FA60, 0x207CC464), (0xBED20560, 0x3C3C74F3), (0x89F9C9F8, 0xD2D14B61),
        (0x35FA38C6, 0xBB04A2C1), (0xCB49E3C6, 0xC5626167),
    ]
    private static let cs64Factor: UInt32 = 0x82893933
    private static let cs64Adj0: UInt32 = 0xF2F90B1A
    private static let cs64Adj1: UInt32 = 0x0B1A0000

    @inline(__always) private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
    @inline(__always) private static func rol16(_ x: UInt32) -> UInt32 { (x << 16) | (x >> 16) }
    private static func sigma0(_ x: UInt32) -> UInt32 { rotr(x, 7) ^ rotr(x, 18) ^ (x >> 3) }
    private static func sigma1(_ x: UInt32) -> UInt32 { rotr(x, 17) ^ rotr(x, 19) ^ (x >> 10) }

    private static func rounds(_ st: [UInt32], _ w: [UInt32], from first: Int) -> [UInt32] {
        var (a, b, c, d, e, f, g, h) = (st[0], st[1], st[2], st[3], st[4], st[5], st[6], st[7])
        for i in first..<64 {
            var kk = k[i]
            if first == 14 && i == 14 { kk = adjustment }
            let t1 = h &+ (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) &+ (g ^ (e & (f ^ g))) &+ kk &+ w[i]
            let t2 = (rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) &+ ((a & b) | (c & (a | b)))
            h = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
        }
        return [a, b, c, d, e, f, g, h]
    }

    private static func expand(_ w: inout [UInt32], from first: Int) {
        for i in first..<64 { w.append(sigma1(w[i - 2]) &+ w[i - 7] &+ sigma0(w[i - 15]) &+ w[i - 16]) }
    }

    private static func be(_ b: ArraySlice<UInt8>) -> UInt32 { b.reduce(0) { $0 << 8 | UInt32($1) } }

    private static func shaInit(_ d7: [UInt8]) -> [UInt32] {
        var w = [UInt32](repeating: 0, count: 14)
        w.append(be(d7[0..<3]))
        w.append(be(d7[3..<7]))
        for i in 16..<30 {
            var v = schedule[i - 16]
            if i - 2 >= 14 { v = v &+ (i == 16 ? sigma1(w[i - 2]) ^ sigma1Adj : sigma1(w[i - 2])) }
            if i - 7 >= 14 { v = v &+ w[i - 7] }
            if i - 15 >= 14 { v = v &+ (i == 29 ? sigma0(w[i - 15]) ^ sigma0Adj : sigma0(w[i - 15])) }
            w.append(v)
        }
        w.append(sigma1(w[28]) &+ w[23] &+ sigma0(w[15]) &+ w[14] &+ adjustment &- k[14])
        expand(&w, from: 31)
        let working = rounds(state0, w, from: 14)
        return zip(initial, working).map { $0 &+ $1 }
    }

    private static func shaDigest(_ data: [UInt8]) -> [UInt8] {
        let length = 57 + data.count
        var padded = Array(data[7...]) + [0x80]
        padded += [UInt8](repeating: 0, count: ((55 - length) % 64 + 64) % 64)
        let bits = UInt64(length) * 8
        padded += (0..<8).map { UInt8((bits >> UInt64(56 - 8 * $0)) & 0xFF) }
        var st = shaInit(Array(data[0..<7]))
        for off in stride(from: 0, to: padded.count, by: 64) {
            var w = (0..<16).map { be(padded[(off + 4 * $0)..<(off + 4 * $0 + 4)]) }
            expand(&w, from: 16)
            st = zip(st, rounds(st, w, from: 0)).map { $0 &+ $1 }
        }
        return st.flatMap { v in (0..<4).map { UInt8((v >> UInt32(24 - 8 * $0)) & 0xFF) } }
    }

    private static func cs64(_ data: [UInt8], _ digest: [UInt8]) -> (UInt32, UInt32) {
        func le(_ b: ArraySlice<UInt8>) -> UInt32 { b.reversed().reduce(0) { $0 << 8 | UInt32($1) } }
        let keyA = le(digest[0..<4]) | 1
        let keyB = le(digest[4..<8]) | 1
        let factors = [keyA &* cs64Factor, keyB &* cs64Factor]
        var terms = cs64Coef.enumerated().map { $0.element.0 &* factors[$0.offset % 2] }
        var offsets = cs64Coef.map { $0.1 }
        var bytes = [UInt8(0)] + data
        while bytes.count % 4 != 0 { bytes.append(0) }
        var words = stride(from: 0, to: bytes.count, by: 4).map { le(bytes[$0..<($0 + 4)]) }
        if words.count % 2 == 1 { words.append(0) }
        for (i, word) in words.enumerated() {
            var term = word &* (i % 2 == 0 ? keyA : keyB)
            var offset = rol16(word) &* (i % 2 == 0 ? 0xEF0569FB : 0xC31713DB)
            if i == 0 {
                term = term &+ cs64Adj0 &* factors[0]
                offset = offset &+ cs64Adj1
            }
            terms.append(term)
            offsets.append(offset)
        }
        var swapAcc: UInt32 = 0, swapLast: UInt32 = 0, state: UInt32 = 0, acc: UInt32 = 0
        for i in stride(from: 0, to: terms.count, by: 2) {
            let x = terms[i], y = terms[i + 1]
            var t = rol16(offsets[i] &+ x)
            var q = t &* 0x76F50F34
            swapAcc = swapAcc &+ (rol16(q) &* 0xC3EFEA97 &+ q)
            t = rol16(offsets[i + 1] &+ y)
            q = t &* 0x1881CE3C
            swapLast = rol16(q) &* 0x35BD1EC9 &+ q
            swapAcc = swapAcc &+ swapLast

            state = state &* keyA &+ x
            state = rol16(state) &* 0xCF98B111
            state = rol16(state) &* 0x87085B9F
            state = rol16(state) &* 0x12CEB96D
            state = rol16(state) &* 0x257E1D83
            acc = acc &+ state
            t = state &* keyB &+ y
            t = rol16(t) &* 0xA27416F5
            t = rol16(t) &* 0xD38396FF
            state = rol16(rol16(t) &* 0x7C932B89) &* 0xBFA49F69
            acc = acc &+ state
        }
        return (swapLast ^ state, swapAcc ^ acc)
    }

    /// (CS64 十六进制大写, 摘要十六进制大写)
    public static func tokenHash(_ data: [UInt8]) -> (String, String) {
        let digest = shaDigest(data)
        let (x, y) = cs64(data, digest)
        func leHex(_ v: UInt32) -> String { (0..<4).map { String(format: "%02X", (v >> UInt32(8 * $0)) & 0xFF) }.joined() }
        return (leHex(x) + leHex(y), digest.map { String(format: "%02X", $0) }.joined())
    }
}

// ================================================================ 3. 念不念
/// 开关和「新回来的才念」的规矩（单测用）
public struct AutoReadGate: Sendable, Equatable {
    public var on: Bool
    /// 念过的回答编号，同一条寄两回不念第二次
    public private(set) var spoken: [String] = []
    public init(on: Bool = true) { self.on = on }

    /// 这条回答要不要念：开着、有字能念、没念过。念的话回要念的字
    public mutating func take(id: String?, text: String) -> String? {
        guard on else { return nil }
        if let id {
            guard !spoken.contains(id) else { return nil }
            spoken.append(id)
            if spoken.count > 60 { spoken.removeFirst(spoken.count - 60) }
        }
        let t = AutoReadText.clean(text)
        return t.isEmpty ? nil : t
    }
}
