import Foundation

// 463（Song 12-18「做个界面可视化这些内容，叫认知化粪池……在这个界面直接问问题，全部走书去看原文思考后回答」）：
// ONE 的「认知化粪池」不碰界面的那部分：书架长什么样、信怎么写、回信怎么读、一问从寄出到答完怎么走、每一问底下那行小字说什么。
// 接口 v3.43（ios/docs/大管家接口.md），干活在大管家那头（464）。动手、寄信在 app 的 Store/PoolDesk.swift，界面在 UI/PoolViews.swift。

public enum Pool {
    /// 请求的 ask、回信的 stage、送来的 kind 都是它
    public static let ask = "pool"
    /// 答完那封收到了的回执
    public static let okAsk = "pool-ok"
    /// 同一串最多带最近几轮
    public static let historyTurns = 6
    /// 寄出去没回执、电脑又在线：隔这么久用同一个 rid 再寄
    public static let again: TimeInterval = 120
    /// 电脑在线、寄了这么多回都没回执：多半是大管家那头还没装好
    public static let silentTries = 2
}

// ================================================================ id：大管家那头可能写成字，也可能写成数
struct FlexID: Decodable {
    let value: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s; return }
        if let i = try? c.decode(Int.self) { value = String(i); return }
        if let d = try? c.decode(Double.self) { value = String(Int(d)); return }
        value = ""
    }
}

extension KeyedDecodingContainer {
    func flexID(_ k: Key) -> String { (try? decodeIfPresent(FlexID.self, forKey: k))?.value ?? "" }
    func flexIDs(_ k: Key) -> [String] { ((try? decodeIfPresent([FlexID].self, forKey: k)) ?? nil)?.map(\.value).filter { !$0.isEmpty } ?? [] }
    func str(_ k: Key) -> String { ((try? decodeIfPresent(String.self, forKey: k)) ?? nil) ?? "" }
}

// ================================================================ 书架（do = shelf 的回信，整份存在手机上）
public struct PoolBook: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// ok 原文在、读得了；none 还没放；bad 放了读不了
    public var state: String
    public var why: String
    /// no / doing / done：章节地图画了没
    public var map: String
    public var chapters: Int

    public init(id: String, title: String, state: String = "none", why: String = "", map: String = "no", chapters: Int = 0) {
        self.id = id; self.title = title; self.state = state; self.why = why; self.map = map; self.chapters = chapters
    }

    private enum CodingKeys: String, CodingKey { case id, title, state, why, map, chapters }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexID(.id)
        title = c.str(.title)
        let s = c.str(.state).lowercased()
        state = ["ok", "none", "bad"].contains(s) ? s : "none"
        why = c.str(.why)
        let m = c.str(.map).lowercased()
        map = ["no", "doing", "done"].contains(m) ? m : "no"
        chapters = ((try? c.decodeIfPresent(Int.self, forKey: .chapters)) ?? nil) ?? 0
    }

    public enum Shelf: Equatable, Sendable { case ok, none, bad }
    public var shelf: Shelf { state == "ok" ? .ok : (state == "bad" ? .bad : .none) }
}

public struct PoolTool: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var from: [String]
    public var watch: String
    public var walk: String
    public var when: String
    public var demo: String
    public var note: String
    public var checked: Bool

    public init(id: String, name: String, from: [String] = [], watch: String = "", walk: String = "", when: String = "",
                demo: String = "", note: String = "", checked: Bool = false) {
        self.id = id; self.name = name; self.from = from; self.watch = watch; self.walk = walk; self.when = when
        self.demo = demo; self.note = note; self.checked = checked
    }

    private enum CodingKeys: String, CodingKey { case id, name, from, watch, walk, when, demo, note, checked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexID(.id)
        name = c.str(.name)
        from = c.flexIDs(.from)
        watch = c.str(.watch)
        walk = c.str(.walk)
        when = c.str(.when)
        demo = c.str(.demo)
        note = c.str(.note)
        checked = ((try? c.decodeIfPresent(Bool.self, forKey: .checked)) ?? nil) ?? false
    }
}

public struct PoolCat: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var line: String
    public var books: [PoolBook]
    public var tools: [PoolTool]

    public init(id: String, name: String, line: String = "", books: [PoolBook] = [], tools: [PoolTool] = []) {
        self.id = id; self.name = name; self.line = line; self.books = books; self.tools = tools
    }

    private enum CodingKeys: String, CodingKey { case id, name, line, books, tools }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexID(.id)
        name = c.str(.name)
        line = c.str(.line)
        books = Self.lenient(c, .books)
        tools = Self.lenient(c, .tools)
    }

    /// 一本书、一把工具读不懂就跳过它，整类不作废
    private static func lenient<T: Decodable>(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> [T] {
        guard var arr = try? c.nestedUnkeyedContainer(forKey: k) else { return [] }
        var out: [T] = []
        while !arr.isAtEnd {
            if let x = try? arr.decode(T.self) { out.append(x) } else { _ = try? arr.decode(Skip.self) }
        }
        return out
    }

    /// 这一类是「还没归类」（文件夹里有、书架上对不上的书）
    public var isLoose: Bool { id == "loose" }
}

/// 读不懂的那一项：吞掉，往下读
struct Skip: Decodable {
    init(from decoder: Decoder) throws {}
}

public struct PoolFight: Codable, Equatable, Sendable, Identifiable {
    public var a: String
    public var b: String
    public var text: String
    public var id: String { a + "|" + b }

    public init(a: String, b: String, text: String) { self.a = a; self.b = b; self.text = text }

    private enum CodingKeys: String, CodingKey { case a, b, text }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        a = c.flexID(.a)
        b = c.flexID(.b)
        text = c.str(.text)
    }
}

public struct PoolShelf: Codable, Equatable, Sendable {
    public var rev: String
    public var folder: String
    public var cats: [PoolCat]
    public var fights: [PoolFight]

    public init(rev: String = "", folder: String = "", cats: [PoolCat] = [], fights: [PoolFight] = []) {
        self.rev = rev; self.folder = folder; self.cats = cats; self.fights = fights
    }

    public var isEmpty: Bool { cats.isEmpty }

    public func cat(_ id: String?) -> PoolCat? { id.flatMap { i in cats.first { $0.id == i } } }

    public func book(_ id: String?) -> PoolBook? {
        guard let id else { return nil }
        for c in cats { if let b = c.books.first(where: { $0.id == id }) { return b } }
        return nil
    }

    /// 一本书在哪一类
    public func catOf(book id: String) -> PoolCat? { cats.first { $0.books.contains { $0.id == id } } }

    public func tool(_ id: String) -> PoolTool? {
        for c in cats { if let t = c.tools.first(where: { $0.id == id }) { return t } }
        return nil
    }

    /// 工具从头数第几把（1 起）：底稿里说「第 4 把对第 12 把」，界面照这个编号
    public func number(of tool: String) -> Int? {
        var n = 0
        for c in cats {
            for t in c.tools {
                n += 1
                if t.id == tool { return n }
            }
        }
        return nil
    }

    /// 跟这把打架的那几组
    public func fights(of tool: String) -> [PoolFight] { fights.filter { $0.a == tool || $0.b == tool } }

    /// 出处：这把工具的书名（书架上找得到的）
    public func sources(of t: PoolTool) -> [PoolBook] { t.from.compactMap { book($0) } }

    /// 一共几本、原文在的几本
    public var counts: (books: Int, ok: Int, tools: Int) {
        let all = cats.flatMap(\.books)
        return (all.count, all.filter { $0.state == "ok" }.count, cats.reduce(0) { $0 + $1.tools.count })
    }
}

// ================================================================ 信：手机寄的
/// 同一串前面问过、答过的一轮
public struct PoolQA: Codable, Equatable, Sendable {
    public var q: String
    public var a: String
    public init(q: String, a: String) { self.q = q; self.a = a }
}

/// ask = "pool" 的请求（字段名照接口一个字不改；`do` 是 Swift 的关键字，代码里叫 op）。
/// 没有塞进 ButlerRequest：那里的 `book` 是简写资料的一整块，这里的 `book` 是书架里一本书的 id，同名不同样
public struct PoolAsk: Codable, Equatable, Sendable {
    public var v: Int = 1
    public var id: String
    public var note: String = ""
    public var kind: String = "text"
    public var text: String
    public var ask: String = Pool.ask
    public var at: String
    public var app: String
    public var op: String
    public var rev: String?
    public var rid: String?
    public var thread: String?
    public var cat: String?
    public var book: String?
    public var history: [PoolQA]?
    /// 467：do = recat / rate（PoolTaste467.swift）
    public var insist: Bool?
    public var agree: Bool?
    public var stars: Int?

    private enum CodingKeys: String, CodingKey {
        case v, id, note, kind, text, ask, at, app, rev, rid, thread, cat, book, history, insist, agree, stars
        case op = "do"
    }

    public static func shelf(id: String, rev: String, at: String, app: String) -> PoolAsk {
        PoolAsk(id: id, text: "", at: at, app: app, op: "shelf", rev: rev)
    }

    public static func question(id: String, rid: String, thread: String, text: String, cat: String?, book: String?,
                                history: [PoolQA], at: String, app: String) -> PoolAsk {
        PoolAsk(id: id, text: text, at: at, app: app, op: "ask", rid: rid, thread: thread,
                cat: (cat ?? "").isEmpty ? nil : cat, book: (book ?? "").isEmpty ? nil : book, history: history)
    }

    public static func drop(id: String, rid: String, at: String, app: String) -> PoolAsk {
        PoolAsk(id: id, text: "", at: at, app: app, op: "drop", rid: rid)
    }
}

extension ButlerRequest {
    /// 答完 / 没答成那封收到了：note 是那封信的 id
    public static func poolOK(id: String, of letter: String, at: String, app: String) -> ButlerRequest {
        ButlerRequest(id: id, note: letter, kind: .text, text: "", images: nil, unsure: nil, ask: Pool.okAsk, at: at, app: app)
    }
}

// ================================================================ 信：大管家回的（result 里 pool 那一块）
public struct PoolReply: Codable, Equatable, Sendable {
    public var op: String
    public var rev: String?
    public var same: Bool?
    public var folder: String?
    public var cats: [PoolCat]?
    public var fights: [PoolFight]?
    public var rid: String?
    public var thread: String?
    /// queued / held
    public var state: String?
    public var ahead: Int?
    /// 467：do = shelf 带这个月的归类统计
    public var stats: PoolStats?
    /// 513：do = put 的回执（第几片、是不是 PDF 字那封、不收的原因）
    public var part: Int?
    public var text: Bool?
    public var why: String?

    public init(op: String, rev: String? = nil, same: Bool? = nil, folder: String? = nil, cats: [PoolCat]? = nil, fights: [PoolFight]? = nil,
                rid: String? = nil, thread: String? = nil, state: String? = nil, ahead: Int? = nil) {
        self.op = op; self.rev = rev; self.same = same; self.folder = folder; self.cats = cats; self.fights = fights
        self.rid = rid; self.thread = thread; self.state = state; self.ahead = ahead
    }

    private enum CodingKeys: String, CodingKey {
        case rev, same, folder, cats, fights, rid, thread, state, ahead, stats, part, text, why
        case op = "do"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        op = c.str(.op)
        rev = (try? c.decodeIfPresent(String.self, forKey: .rev)) ?? nil
        same = (try? c.decodeIfPresent(Bool.self, forKey: .same)) ?? nil
        folder = (try? c.decodeIfPresent(String.self, forKey: .folder)) ?? nil
        cats = (try? c.decodeIfPresent([PoolCat].self, forKey: .cats)) ?? nil
        fights = (try? c.decodeIfPresent([PoolFight].self, forKey: .fights)) ?? nil
        rid = (try? c.decodeIfPresent(String.self, forKey: .rid)) ?? nil
        thread = (try? c.decodeIfPresent(String.self, forKey: .thread)) ?? nil
        state = (try? c.decodeIfPresent(String.self, forKey: .state)) ?? nil
        ahead = (try? c.decodeIfPresent(Int.self, forKey: .ahead)) ?? nil
        stats = (try? c.decodeIfPresent(PoolStats.self, forKey: .stats)) ?? nil
        part = (try? c.decodeIfPresent(Int.self, forKey: .part)) ?? nil
        text = (try? c.decodeIfPresent(Bool.self, forKey: .text)) ?? nil
        why = (try? c.decodeIfPresent(String.self, forKey: .why)) ?? nil
    }

    /// 整份新书架（same = true、没给 cats 的：nil，手机接着用存着的）
    public var shelf: PoolShelf? {
        guard op == "shelf", same != true, let cats else { return nil }
        return PoolShelf(rev: rev ?? "", folder: folder ?? "", cats: cats, fights: fights ?? [])
    }
}

/// 送来那封（kind = pool）里翻过的一章
public struct PoolTrail: Codable, Equatable, Sendable {
    public var book: String
    public var chapter: String
    public init(book: String, chapter: String) { self.book = book; self.chapter = chapter }

    private enum CodingKeys: String, CodingKey { case book, chapter }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        book = c.str(.book)
        chapter = c.str(.chapter)
    }
}

// ================================================================ 一问、一串
public struct PoolTurn: Codable, Equatable, Sendable, Identifiable {
    public enum Phase: String, Codable, Sendable {
        /// 还没收到回执
        case sending
        /// 电脑收下了，排着
        case queued
        /// 掌机替电脑收着
        case held
        case reading
        case done
        case failed
        /// 467：光夸 / 光嫌 / 光说归类，没有新问题：记下了，这一问到此为止
        case noted
    }

    public var rid: String
    public var q: String
    public var cat: String?
    public var book: String?
    public var asked: String
    public var phase: Phase
    public var ahead: Int?
    /// reading：在翻哪本哪一章；failed：原因
    public var note: String?
    public var text: String?
    public var title: String?
    public var trail: [PoolTrail]
    public var miss: [String]
    /// 答完 / 没答成的时刻（ISO）
    public var at: String?
    /// 上回寄出去的时刻
    public var sentAt: String?
    /// 电脑在线时寄了几回（还没回执）
    public var tries: Int
    /// 掌机说只有电脑办得了：等电脑上线再寄
    public var deskOnly: Bool
    /// 大管家回「不认识这个 ask」：那头还没装好
    public var unsupported: Bool
    /// 存成的那条便签
    public var saved: String?
    // 467（PoolTaste467.swift 管）：小字、改类别、星、他接着说的话记下了没
    public var catAI: String?
    public var sure: Int?
    public var catWhy: String?
    public var catShown: String?
    public var catHis: String?
    public var catPush: String?
    public var catNote: String?
    public var recat: PoolRecat?
    public var stars: Int?
    public var starsOK: Int?
    public var starsOut: PoolOut?
    public var old: Bool?
    public var ack: String?
    public var ackKind: String?

    public var id: String { rid }

    public init(rid: String, q: String, cat: String?, book: String?, asked: String) {
        self.rid = rid; self.q = q; self.cat = cat; self.book = book; self.asked = asked
        phase = .sending; trail = []; miss = []; tries = 0; deskOnly = false; unsupported = false
    }

    /// 还没到头（没答完、没失败）
    public var open: Bool { phase != .done && phase != .failed && phase != .noted }
}

public struct PoolThread: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var turns: [PoolTurn]
    /// 有答回来还没看的
    public var unread: Bool
    public var created: String

    public init(id: String, created: String) {
        self.id = id; self.created = created; turns = []; unread = false
    }

    /// 列表里那一行的名字：第一个答回来的 title，没有就头一问
    public var name: String {
        if let t = turns.first(where: { !($0.title ?? "").isEmpty })?.title { return t }
        return turns.first?.q ?? ""
    }

    /// 最近动过的时刻（排序用）
    public var touched: String { turns.compactMap { $0.at ?? $0.asked }.max() ?? created }
}

/// 一问底下那行小字说什么（界面照它挑句子）
public enum PoolLine: Equatable, Sendable {
    /// 还没配大管家
    case noPair
    /// 寄了，还没回执
    case unsent
    /// 电脑没开，开了就送
    case deskOff
    /// 大管家那头还没装好
    case unsupported
    /// 掌机替电脑收着
    case held
    /// 排着，前面还有几问
    case queued(Int)
    /// 在翻（note 原样）
    case reading(String)
    /// 答完（ISO 时刻）
    case done(String)
    /// 没答成（原因）
    case failed(String)
    /// 467：记下了（那句确认）
    case noted(String)
}

/// 手机上存着的所有串（新的在上）
public struct PoolLog: Codable, Equatable, Sendable {
    public var threads: [PoolThread] = []

    public init() {}

    public static func load(_ data: Data?) -> PoolLog {
        guard let data, let l = try? JSONDecoder().decode(PoolLog.self, from: data) else { return PoolLog() }
        return l
    }

    public func data() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }

    public func thread(_ id: String) -> PoolThread? { threads.first { $0.id == id } }

    /// 一问在哪一串的哪一格
    private func find(_ rid: String) -> (Int, Int)? {
        for (i, t) in threads.enumerated() {
            if let k = t.turns.firstIndex(where: { $0.rid == rid }) { return (i, k) }
        }
        return nil
    }

    public func turn(_ rid: String) -> PoolTurn? { find(rid).map { threads[$0.0].turns[$0.1] } }

    /// 问一句：thread 是 nil 就开一串新的（放最上面）；接着问的那串也挪到最上面。返回那串的 id
    @discardableResult
    public mutating func ask(thread: String?, newThread: String, rid: String, text: String, cat: String?, book: String?, at: String) -> String {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let turn = PoolTurn(rid: rid, q: q, cat: cat, book: book, asked: at)
        if let thread, let i = threads.firstIndex(where: { $0.id == thread }) {
            var t = threads.remove(at: i)
            t.turns.append(turn)
            threads.insert(t, at: 0)
            return thread
        }
        var t = PoolThread(id: newThread, created: at)
        t.turns = [turn]
        threads.insert(t, at: 0)
        return newThread
    }

    /// 寄这一问时带的 history：同一串里它前面答完的，最近 6 轮，旧的在前
    public func history(before rid: String) -> [PoolQA] {
        guard let (i, k) = find(rid) else { return [] }
        let done = threads[i].turns[..<k].filter { $0.phase == .done && !($0.text ?? "").isEmpty }
        return done.suffix(Pool.historyTurns).map { PoolQA(q: $0.q, a: $0.text ?? "") }
    }

    /// 该寄（或补寄）的：没回执的。头一回不管电脑在不在都寄（电脑不在，信箱转给掌机，掌机可能替电脑收着）；
    /// 补寄要电脑在线、离上回寄 2 分钟；掌机说只有电脑办得了的，等电脑在线
    public func due(now: Date, deskOn: Bool) -> [PoolTurn] {
        threads.flatMap(\.turns).filter { t in
            guard t.phase == .sending else { return false }
            if t.deskOnly && !deskOn { return false }
            guard let s = t.sentAt.flatMap({ ISOTime.date($0) }) else { return true }
            return deskOn && now.timeIntervalSince(s) >= Pool.again
        }
    }

    /// 寄出去了
    public mutating func sent(_ rid: String, at: String, deskOn: Bool) {
        guard let (i, k) = find(rid) else { return }
        threads[i].turns[k].sentAt = at
        if deskOn { threads[i].turns[k].tries += 1 }
    }

    /// 回执（result 里的 pool）：queued / held。返回 true = 有变化
    @discardableResult
    public mutating func receipt(_ p: PoolReply) -> Bool {
        guard p.op == "ask", let rid = p.rid, let (i, k) = find(rid) else { return false }
        var t = threads[i].turns[k]
        guard t.phase == .sending || t.phase == .queued || t.phase == .held else { return false }   // 进展先到了：回执不往回改
        switch p.state {
        case "held":
            t.phase = .held
        default:
            t.phase = .queued
            t.ahead = p.ahead
        }
        t.deskOnly = false
        t.unsupported = false
        threads[i].turns[k] = t
        return true
    }

    /// 掌机回 desk-only：等电脑在线再寄
    public mutating func deskOnly(_ rid: String) {
        guard let (i, k) = find(rid), threads[i].turns[k].phase == .sending else { return }
        threads[i].turns[k].deskOnly = true
    }

    /// 大管家回「不认识这个 ask」：问题攒着，过一阵照样补寄（装好了就收）
    public mutating func unsupported(_ rid: String) {
        guard let (i, k) = find(rid), threads[i].turns[k].phase == .sending else { return }
        threads[i].turns[k].unsupported = true
    }

    /// 送来的进展 / 回答（kind = pool）。同一个 rid 原地换；答完、没答成以后再来的 reading 不理。
    /// viewing：他正看着的那串（不点小点）。返回 true = 这封是这一问的最后一封（答完或没答成）
    @discardableResult
    public mutating func letter(_ d: ButlerDelivery, viewing: String? = nil) -> Bool {
        guard let rid = d.rid, let (i, k) = find(rid) else { return false }
        var t = threads[i].turns[k]
        let state = (d.state ?? "").lowercased()
        switch state {
        case "reading":
            guard t.open else { return false }
            t.phase = .reading
            t.note = d.note
        case "done":
            t.phase = .done
            t.text = d.text
            t.title = d.title
            t.trail = d.trail ?? []
            t.miss = (d.miss ?? []).filter { !$0.isEmpty }
            t.at = d.at
            t.note = nil
            if let c = d.cat, !c.isEmpty { t.catAI = c; t.sure = d.sure; t.catWhy = d.catwhy }
        case "failed":
            guard t.phase != .done else { return false }
            t.phase = .failed
            t.note = d.note
            t.at = d.at
        default:
            return taste(d, i, k)                           // 467：recat / noted（不叫通知）
        }
        t.deskOnly = false
        t.unsupported = false
        threads[i].turns[k] = t
        let last = state == "done" || state == "failed"
        if last && threads[i].id != viewing { threads[i].unread = true }
        return last
    }

    /// 没答成的再问一次：原地换成新的 rid，从头寄
    public mutating func retry(_ rid: String, newRid: String, at: String) {
        guard let (i, k) = find(rid), threads[i].turns[k].phase == .failed else { return }
        let old = threads[i].turns[k]
        threads[i].turns[k] = PoolTurn(rid: newRid, q: old.q, cat: old.cat, book: old.book, asked: at)
    }

    public mutating func read(_ thread: String) {
        guard let i = threads.firstIndex(where: { $0.id == thread }), threads[i].unread else { return }
        threads[i].unread = false
    }

    /// 删一串：返回里面还没答完、要寄 drop 的 rid（还没送到的也寄：信可能已经在路上）
    @discardableResult
    public mutating func remove(_ thread: String) -> [String] {
        guard let i = threads.firstIndex(where: { $0.id == thread }) else { return [] }
        let open = threads[i].turns.filter(\.open).map(\.rid)
        threads.remove(at: i)
        return open
    }

    public mutating func saved(_ rid: String, note: String?) {
        guard let (i, k) = find(rid) else { return }
        threads[i].turns[k].saved = note
    }

    public var unreadCount: Int { threads.filter(\.unread).count }

    /// 一问底下那行小字：paired = 配了大管家，deskOn = 信箱说电脑在线
    public static func line(_ t: PoolTurn, paired: Bool, deskOn: Bool) -> PoolLine {
        switch t.phase {
        case .done: return .done(t.at ?? "")
        case .failed: return .failed(t.note ?? "")
        case .reading: return .reading(t.note ?? "")
        case .queued: return .queued(max(0, t.ahead ?? 0))
        case .held: return .held
        case .noted: return .noted(t.ack ?? "")
        case .sending:
            if !paired { return .noPair }
            if t.unsupported { return .unsupported }
            if !deskOn { return .deskOff }
            if t.tries >= Pool.silentTries { return .unsupported }
            return .unsent
        }
    }
}

// ================================================================ 存成便签
public enum PoolNote {
    /// 「思想排泄物」里那条：标题用 title（没有就拿问题顶），正文是问题一段、空一行、回答全文。翻了哪几章不带
    public static func markdown(title: String?, question: String, answer: String) -> String {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        var head = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if head.isEmpty { head = String(q.prefix(20)) }
        head = head.replacingOccurrences(of: "\n", with: " ")
        let body = [q, a].filter { !$0.isEmpty }.joined(separator: "\n\n")
        return head.isEmpty ? body : "# \(head)\n\n\(body)"
    }

    /// 回答拆成段（空行分段；段里的单个换行留着）
    public static func paragraphs(_ text: String) -> [String] {
        let norm = text.replacingOccurrences(of: "\r\n", with: "\n")
        var out: [String] = []
        var cur: [String] = []
        for line in norm.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !cur.isEmpty { out.append(cur.joined(separator: "\n")); cur = [] }
            } else {
                cur.append(line)
            }
        }
        if !cur.isEmpty { out.append(cur.joined(separator: "\n")) }
        return out
    }
}
