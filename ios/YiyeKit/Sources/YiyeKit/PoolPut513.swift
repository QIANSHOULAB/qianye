import CryptoKit
import Foundation

// 513（Song 12-23「我弄它自动上到电脑里」）：认知化粪池里直接传书，自动落进电脑的书文件夹。这里是不碰界面的那部分：
// 几个数、信怎么写、一本从选好到落盘怎么走（分片、回执、断了接着、重来、撤）、文件怎么切片和算 sha256。
// 接口 v3.51（ios/docs/大管家接口.md）。动手、寄信在 app 的 Store/PoolPutDesk.swift，界面在 UI/PoolPutViews.swift；
// 大管家那头是 pc-butler handheld/pool_put.py。能传哪些文件看 BookFormats.extensions（简写资料那张表）。

public enum PoolPut {
    /// 一片多大。7 MB：加密、装信封以后不到 10 MB，信箱（24 MB）和备用信箱（10 MB）都走得了
    public static let partBytes = 7 * 1024 * 1024
    /// 一本最大多大（大管家那头 pool_books.DEFAULTS 的 book_max_mb 也是它）
    public static let maxBytes = 200 * 1024 * 1024
    /// 一片没等到回执、电脑又在线：隔这么久同一片再寄
    public static let again: TimeInterval = 120
    /// 电脑在线、同一片寄了这么多回都没回执：多半是大管家那头还没装好
    public static let silentTries = 2
    /// 等回信的请求在 PoolDesk.reqs 里记成 "put|<rid>"
    public static let key = "put|"

    public static func parts(of size: Int) -> Int { max(1, (size + partBytes - 1) / partBytes) }

    /// 整个文件的 sha256，十六进制小写（一段一段读，200 MB 也不整个进内存）
    public static func sha(of url: URL) throws -> String {
        let f = try FileHandle(forReadingFrom: url)
        defer { try? f.close() }
        var h = SHA256()
        while let d = try f.read(upToCount: 1 << 20), !d.isEmpty { h.update(data: d) }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 第几片（1 起）的字节
    public static func slice(_ url: URL, part: Int, bytes: Int = partBytes) throws -> Data {
        let f = try FileHandle(forReadingFrom: url)
        defer { try? f.close() }
        try f.seek(toOffset: UInt64((part - 1) * bytes))
        return try f.read(upToCount: bytes) ?? Data()
    }

    /// 手机读出来的 PDF 字够不够寄：平均一页不到十个字的当扫描版，不寄（怎么认是 514 的事）
    public static func worthSending(pages: [String]) -> Bool {
        let n = pages.reduce(0) { $0 + $1.filter { !$0.isWhitespace }.count }
        return n >= max(200, pages.count * 10)
    }
}

// ================================================================ 信：手机寄的
/// ask = "pool"、do = "put"。跟 PoolAsk 分开：那里的 text 是他问的话，这里的 text 是 true
public struct PoolPutAsk: Codable, Equatable, Sendable {
    public var v = 1
    public var id: String
    public var note = ""
    public var kind = "text"
    public var ask = Pool.ask
    public var op = "put"
    public var at: String
    public var app: String
    public var rid: String
    public var name: String?
    public var size: Int?
    public var sha: String?
    public var part: Int?
    public var parts: Int?
    public var book: String?
    public var text: Bool?
    public var drop: Bool?

    private enum CodingKeys: String, CodingKey {
        case v, id, note, kind, ask, at, app, rid, name, size, sha, part, parts, book, text, drop
        case op = "do"
    }

    /// 文件的一片（字节放信的 files["book"]）
    public static func part(id: String, _ x: PoolPutItem, at: String, app: String) -> PoolPutAsk {
        var a = PoolPutAsk(id: id, at: at, app: app, rid: x.id)
        a.name = x.name; a.size = x.size; a.sha = x.sha; a.part = x.next; a.parts = x.parts; a.book = x.book
        return a
    }

    /// PDF 每页的字（放信的 files["text"]）
    public static func words(id: String, _ x: PoolPutItem, at: String, app: String) -> PoolPutAsk {
        var a = PoolPutAsk(id: id, at: at, app: app, rid: x.id)
        a.sha = x.sha; a.text = true
        return a
    }

    /// 撤回
    public static func drop(id: String, rid: String, at: String, app: String) -> PoolPutAsk {
        var a = PoolPutAsk(id: id, at: at, app: app, rid: rid)
        a.drop = true
        return a
    }

    init(id: String, at: String, app: String, rid: String) {
        self.id = id; self.at = at; self.app = app; self.rid = rid
    }
}

// ================================================================ 一本从选好到落盘
public struct PoolPutItem: Codable, Equatable, Sendable, Identifiable {
    /// preparing 抄一份、算 sha；sending 一片一片寄；words 文件落盘了，PDF 的字还没寄完；done；bad 电脑不收
    public enum Phase: String, Codable, Sendable { case preparing, sending, words, done, bad }

    /// rid
    public var id: String
    public var name: String
    /// 手机里留的那份叫什么
    public var file: String
    public var size = 0
    public var sha = ""
    public var parts = 1
    public var book: String?
    public var phase: Phase = .preparing
    /// 该寄第几片（1 起）：前面的都有回执了
    public var next = 1
    /// 正躺在信箱里等回执的那一封什么时候寄的；nil = 没有
    public var sentAt: Date?
    /// 这一封寄了几回没回执
    public var tries = 0
    /// 掌机回了 desk-only：等电脑上线马上寄
    public var held = false
    /// 大管家那头还没装好
    public var old = false
    public var why = ""
    /// PDF 的字读好了，等着寄
    public var wordsReady = false
    /// 传完的那行他看过了，不再摆
    public var seen = false

    public init(id: String, name: String, file: String, book: String? = nil) {
        self.id = id; self.name = name; self.file = file; self.book = book
    }

    public var isPDF: Bool { BookFormats.isPDF(name: name) }
    /// 文件已经在电脑上了
    public var landed: Bool { phase == .words || phase == .done }
    /// 0…1，文件传到哪了
    public var progress: Double { landed ? 1 : Double(next - 1) / Double(max(parts, 1)) }
    /// 传着（开始寄了）；没开始的是排着
    public var moving: Bool { phase == .sending && (next > 1 || sentAt != nil) }

    /// 抄好了、sha 算好了：可以寄
    public mutating func prepared(size: Int, sha: String) {
        self.size = size; self.sha = sha
        parts = PoolPut.parts(of: size)
        phase = .sending
    }

    /// 有一封躺在信箱里、还没等够
    public func waiting(now: Date) -> Bool { sentAt.map { now.timeIntervalSince($0) < PoolPut.again } ?? false }

    private var wants: Bool { phase == .sending || (phase == .words && wordsReady) }

    /// 该寄哪一本的下一封。电脑在线才寄；信箱里同时最多躺一封；没寄过的先来，照先后
    public static func pick(_ items: [PoolPutItem], now: Date, deskOn: Bool) -> PoolPutItem? {
        guard deskOn, !items.contains(where: { $0.wants && $0.waiting(now: now) }) else { return nil }
        let ready = items.filter(\.wants)
        return ready.first { $0.sentAt == nil } ?? ready.min { ($0.sentAt ?? now) < ($1.sentAt ?? now) }
    }

    /// 要寄了（寄之前就记：回执可能比「寄出去了」先到）
    public mutating func sending(at now: Date) {
        if tries >= PoolPut.silentTries { old = true }
        tries += 1
        sentAt = now
    }

    /// 没寄出去（没网）：不算一回
    public mutating func notSent() {
        tries = max(0, tries - 1)
        sentAt = nil
    }

    /// 电脑刚上线
    public mutating func deskCame() {
        if held { held = false; sentAt = nil; tries = 0 }
    }

    /// 没办成的回信：掌机的 desk-only，或老大管家不认 put
    public mutating func refused(deskOnly: Bool) {
        if deskOnly { held = true; tries = 0 } else { old = true }
    }

    private mutating func answered() { sentAt = nil; tries = 0; held = false; old = false }

    /// 回执来了。true = 文件这一下落盘了
    @discardableResult
    public mutating func receipt(_ r: PoolReply) -> Bool {
        if r.text == true {
            if phase == .words { answered(); phase = .done }        // 字没存成也算完：文件在电脑上了
            return false
        }
        guard phase == .sending else { return false }               // 晚到的、重复的
        switch r.state {
        case "part":
            guard r.part == next else { return false }
            answered()
            next = next < parts ? next + 1 : 1                      // 齐了还说没齐：从头来
        case "saved", "dup":
            answered()
            phase = isPDF ? .words : .done
            return true
        case "restart":
            answered()
            next = 1
        case "bad":
            answered()
            phase = .bad
            why = r.why ?? ""
        default:
            break
        }
        return false
    }
}
