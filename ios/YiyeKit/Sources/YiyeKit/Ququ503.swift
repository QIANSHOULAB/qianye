import Foundation

// 503（Song 12-22「斗蛐蛐吧……来解构这些东西」）：ONE 的「斗蛐蛐」不碰界面的那部分：牌面长什么样、信怎么写、回信怎么读、
// 他说的一句从寄出到办完怎么走、划卡怎么补寄、名次升降怎么算、一条 0–100 的线上几只挤在一起怎么排开。
// 接口 v3.49（ios/docs/大管家接口.md），干活在大管家那头（502）。存、寄在 app 的 Store/QuquDesk.swift，
// 界面在 UI/QuquViews.swift（头一屏、公共零件）和 UI/QuquPages.swift（一道题、一只、卡）。以后单独做成 app，这几个文件整块搬走。

public enum Ququ {
    /// 请求的 ask、回信的 stage、送来的 kind2 都是它
    public static let ask = "ququ"
    /// 办完那封收到了的回执
    public static let okAsk = "ququ-ok"
    /// 没回执、电脑又在线：隔这么久用同一个 rid 再寄；寄过两回还没声音，改成十分钟一回
    public static let again: TimeInterval = 120
    public static let slow: TimeInterval = 600
    /// 电脑在线、寄了这么多回都没回执：多半是大管家那头还没装好
    public static let silentTries = 2
    /// 说过的话最多留这么多句
    public static let keep = 200
}

private extension KeyedDecodingContainer {
    /// 整数：写成小数、写成字也认
    func whole(_ k: Key) -> Int? {
        if let i = try? decodeIfPresent(Int.self, forKey: k) { return i }
        if let d = try? decodeIfPresent(Double.self, forKey: k), d.isFinite, abs(d) < 1e12 { return Int(d.rounded()) }
        if let s = try? decodeIfPresent(String.self, forKey: k), let d = Double(s), d.isFinite, abs(d) < 1e12 { return Int(d.rounded()) }
        return nil
    }
    func flag(_ k: Key) -> Bool? { (try? decodeIfPresent(Bool.self, forKey: k)) ?? nil }
    /// 可没有的字：空串当没有
    func maybe(_ k: Key) -> String? { let s = str(k); return s.isEmpty ? nil : s }
}

// ================================================================ 牌面（do = board 的回信，整份存在手机上）
public struct QuquSide: Codable, Equatable, Sendable {
    public var name: String
    public var win: Int
    public init(name: String, win: Int) { self.name = name; self.win = win }
    private enum CodingKeys: String, CodingKey { case name, win }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.str(.name); win = c.whole(.win) ?? 0
    }
}

public struct QuquDuel: Codable, Equatable, Sendable {
    public var a: QuquSide
    public var b: QuquSide
    public var tie: Int
    public init(a: QuquSide, b: QuquSide, tie: Int = 0) { self.a = a; self.b = b; self.tie = tie }
    private enum CodingKeys: String, CodingKey { case a, b, tie }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        a = (try? c.decode(QuquSide.self, forKey: .a)) ?? QuquSide(name: "", win: 0)
        b = (try? c.decode(QuquSide.self, forKey: .b)) ?? QuquSide(name: "", win: 0)
        tie = c.whole(.tie) ?? 0
    }
}

/// 老书的旧账（504 以后才有）里的一条
public struct QuquPastItem: Codable, Equatable, Sendable {
    public var say: String
    public var year: String
    public var due: String
    /// yes / half / no / void
    public var dir: String
    public var time: String
    public var note: String
    public init(say: String, year: String, due: String, dir: String, time: String, note: String = "") {
        self.say = say; self.year = year; self.due = due; self.dir = dir; self.time = time; self.note = note
    }
    private enum CodingKeys: String, CodingKey { case say, year, due, dir, time, note }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        say = c.str(.say); year = c.flexID(.year); due = c.flexID(.due); dir = c.str(.dir); time = c.str(.time); note = c.str(.note)
    }
}

public struct QuquPast: Codable, Equatable, Sendable {
    public var total: Int
    public var dir: Int
    public var time: Int
    public var void: Int
    public var items: [QuquPastItem]
    public init(total: Int, dir: Int, time: Int, void: Int, items: [QuquPastItem] = []) {
        self.total = total; self.dir = dir; self.time = time; self.void = void; self.items = items
    }
    private enum CodingKeys: String, CodingKey { case total, dir, time, void, items }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = c.whole(.total) ?? 0; dir = c.whole(.dir) ?? 0; time = c.whole(.time) ?? 0; void = c.whole(.void) ?? 0
        items = Loose.list(c, .items)
    }
}

public struct QuquPlayer: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable { case book, you, control }
    public var id: String
    public var name: String
    public var short: String
    public var kind: String
    public var line: String
    public var weak: String?
    public var chips: Int
    public var sure: Int
    public var n: Int
    /// early / up / even / down
    public var eye: String
    public var house: String
    public var best: String?
    public var worst: String?
    public var checked: Bool
    public var past: QuquPast?

    public init(id: String, name: String, short: String, kind: String = "book", line: String = "", weak: String? = nil, chips: Int = 1000, sure: Int = 1000,
                n: Int = 0, eye: String = "early", house: String = "early", best: String? = nil, worst: String? = nil, checked: Bool = false, past: QuquPast? = nil) {
        self.id = id; self.name = name; self.short = short; self.kind = kind; self.line = line; self.weak = weak; self.chips = chips; self.sure = sure
        self.n = n; self.eye = eye; self.house = house; self.best = best; self.worst = worst; self.checked = checked; self.past = past
    }

    private enum CodingKeys: String, CodingKey { case id, name, short, kind, line, weak, chips, sure, n, eye, house, best, worst, checked, past }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexID(.id)
        guard !id.isEmpty else { throw MailError.badLetter("蛐蛐没有 id") }
        name = c.str(.name); kind = c.str(.kind); line = c.str(.line)
        let s = c.str(.short)
        short = s.isEmpty ? String(name.prefix(1)) : String(s.prefix(2))
        weak = c.maybe(.weak); best = c.maybe(.best); worst = c.maybe(.worst)
        chips = c.whole(.chips) ?? 0
        sure = c.whole(.sure) ?? chips
        n = c.whole(.n) ?? 0
        eye = c.str(.eye); house = c.str(.house)
        checked = c.flag(.checked) ?? false
        past = (try? c.decodeIfPresent(QuquPast.self, forKey: .past)) ?? nil
        if let p = past, p.total == 0, p.items.isEmpty { past = nil }
    }

    public var role: Kind { kind == "you" ? .you : (kind == "control" ? .control : .book) }
}

public struct QuquPoint: Codable, Equatable, Sendable {
    public var d: String
    public var v: Int
    public init(d: String, v: Int) { self.d = d; self.v = v }
    private enum CodingKeys: String, CodingKey { case d, v }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        d = c.str(.d)
        guard let x = c.whole(.v) else { throw MailError.badLetter("盘口不是数") }
        v = min(100, max(0, x))
    }
}

/// 桌上坐着的一个人
public struct QuquSeat: Codable, Equatable, Sendable {
    public var who: String
    public var says: String
    public var wants: String
    public var hurts: String
    public var will: String
    public init(who: String, says: String, wants: String, hurts: String = "", will: String = "") {
        self.who = who; self.says = says; self.wants = wants; self.hurts = hurts; self.will = will
    }
    private enum CodingKeys: String, CodingKey { case who, says, wants, hurts, will }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        who = c.str(.who); says = c.str(.says); wants = c.str(.wants); hurts = c.str(.hurts); will = c.str(.will)
    }
}

/// 这一注用上的一张卡，往「是」推了几个点（正数往是）
public struct QuquPush: Codable, Equatable, Sendable {
    public var id: String
    public var push: Int
    public init(id: String, push: Int) { self.id = id; self.push = push }
    private enum CodingKeys: String, CodingKey { case id, push }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexID(.id); push = c.whole(.push) ?? 0
    }
}

public struct QuquBet: Codable, Equatable, Sendable {
    public var p: String
    public var v: Int
    public var why: String
    public var at: String
    public var price: Int
    /// "song" = 他亲自押的
    public var by: String?
    public var cards: [QuquPush]
    public init(p: String, v: Int, why: String = "", at: String, price: Int, by: String? = nil, cards: [QuquPush] = []) {
        self.p = p; self.v = v; self.why = why; self.at = at; self.price = price; self.by = by; self.cards = cards
    }
    private enum CodingKeys: String, CodingKey { case p, v, why, at, price, by, cards }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        p = c.flexID(.p)
        guard !p.isEmpty, let x = c.whole(.v) else { throw MailError.badLetter("一注没有数") }
        v = min(100, max(0, x))
        why = c.str(.why); at = c.str(.at); price = min(100, max(0, c.whole(.price) ?? x)); by = c.maybe(.by)
        cards = Loose.list(c, .cards)
    }
    public var bySong: Bool { by == "song" }
}

public struct QuquQuestion: Codable, Equatable, Sendable, Identifiable {
    public enum Outcome: Equatable, Sendable { case open, yes, no, void }
    public var id: String
    public var title: String
    public var how: String
    public var topic: String
    public var pair: String?
    public var due: String
    public var price: Int
    public var stale: Bool
    public var path: [QuquPoint]
    public var table: [QuquSeat]
    public var bets: [QuquBet]
    public var state: String
    public var done: String?
    public var note: String?

    public init(id: String, title: String, how: String = "", topic: String = "", pair: String? = nil, due: String, price: Int, stale: Bool = false,
                path: [QuquPoint] = [], table: [QuquSeat] = [], bets: [QuquBet] = [], state: String = "open", done: String? = nil, note: String? = nil) {
        self.id = id; self.title = title; self.how = how; self.topic = topic; self.pair = pair; self.due = due; self.price = price; self.stale = stale
        self.path = path; self.table = table; self.bets = bets; self.state = state; self.done = done; self.note = note
    }

    private enum CodingKeys: String, CodingKey { case id, title, how, topic, pair, due, price, stale, path, table, bets, state, done, note }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexID(.id)
        guard !id.isEmpty else { throw MailError.badLetter("题没有 id") }
        title = c.str(.title); how = c.str(.how); topic = c.str(.topic)
        let two = c.flexID(.pair)
        pair = two.isEmpty ? nil : two
        due = c.str(.due)
        price = min(100, max(0, c.whole(.price) ?? 50))
        stale = c.flag(.stale) ?? false
        path = Loose.list(c, .path); table = Loose.list(c, .table); bets = Loose.list(c, .bets)
        state = c.str(.state); done = c.maybe(.done); note = c.maybe(.note)
    }

    public var outcome: Outcome {
        switch state {
        case "yes": return .yes
        case "no": return .no
        case "void": return .void
        default: return .open
        }
    }
    public var isOpen: Bool { outcome == .open }

    /// 每只最新的一注，照 players 的先后（没押的不在里面）。bets 说好了新的在前
    public func latest(_ players: [QuquPlayer]) -> [(player: QuquPlayer, bet: QuquBet)] {
        players.compactMap { p in bets.first { $0.p == p.id }.map { (p, $0) } }
    }

    public func bets(of player: String) -> [QuquBet] { bets.filter { $0.p == player } }

    /// 判完的题上这一注赢没赢：比盘口更靠近答案 = 赢。没判、作废、跟盘口一样 = nil
    public func won(_ b: QuquBet) -> Bool? {
        guard b.v != b.price else { return nil }
        switch outcome {
        case .yes: return b.v > b.price
        case .no: return b.v < b.price
        default: return nil
        }
    }
}

public struct QuquCard: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var say: String
    public var when: String
    public var push: String
    public var wrong: String
    public var from: String
    public var on: Bool
    public var used: Int
    public var net: Int?
    /// wait / up / down
    public var state: String

    public init(id: String, name: String, say: String, when: String = "", push: String = "", wrong: String = "", from: String = "", on: Bool = true,
                used: Int = 0, net: Int? = nil, state: String = "wait") {
        self.id = id; self.name = name; self.say = say; self.when = when; self.push = push; self.wrong = wrong; self.from = from; self.on = on
        self.used = used; self.net = net; self.state = state
    }

    private enum CodingKeys: String, CodingKey { case id, name, say, when, push, wrong, from, on, used, net, state }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexID(.id)
        guard !id.isEmpty else { throw MailError.badLetter("卡没有 id") }
        name = c.str(.name); say = c.str(.say); when = c.str(.when); wrong = c.str(.wrong); from = c.str(.from)
        push = c.flexID(.push)
        on = c.flag(.on) ?? true
        used = c.whole(.used) ?? 0
        net = c.whole(.net)
        state = c.str(.state)
    }
}

public struct QuquBoard: Codable, Equatable, Sendable {
    public var rev: String
    public var at: String
    public var base: Int
    public var settled: Int
    public var open: Int
    public var next: String?
    public var duel: QuquDuel
    public var players: [QuquPlayer]
    public var questions: [QuquQuestion]
    public var cards: [QuquCard]

    public init(rev: String = "", at: String = "", base: Int = 1000, settled: Int = 0, open: Int = 0, next: String? = nil, duel: QuquDuel,
                players: [QuquPlayer] = [], questions: [QuquQuestion] = [], cards: [QuquCard] = []) {
        self.rev = rev; self.at = at; self.base = base; self.settled = settled; self.open = open; self.next = next; self.duel = duel
        self.players = players; self.questions = questions; self.cards = cards
    }

    private enum CodingKeys: String, CodingKey { case rev, at, base, settled, open, next, duel, players, questions, cards }

    /// 坏一只、坏一道不作废整份
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rev = c.flexID(.rev); at = c.str(.at); base = c.whole(.base) ?? 1000
        settled = c.whole(.settled) ?? 0; next = c.maybe(.next)
        duel = (try? c.decode(QuquDuel.self, forKey: .duel)) ?? QuquDuel(a: QuquSide(name: "", win: 0), b: QuquSide(name: "", win: 0))
        players = Loose.list(c, .players); questions = Loose.list(c, .questions); cards = Loose.list(c, .cards)
        open = c.whole(.open) ?? questions.filter(\.isOpen).count
    }

    public func player(_ id: String) -> QuquPlayer? { players.first { $0.id == id } }
    public func question(_ id: String) -> QuquQuestion? { questions.first { $0.id == id } }
    public func card(_ id: String) -> QuquCard? { cards.first { $0.id == id } }
    public var you: QuquPlayer? { players.first { $0.role == .you } }
    public var live: [QuquQuestion] { questions.filter(\.isOpen) }
    public var judged: [QuquQuestion] { questions.filter { !$0.isOpen } }

    /// 还没开打：一道没判，谁离起步的数都不到百分之一（一押下去就先赔掉买卖差价，九只齐刷刷 996，那不叫输赢）
    public var fresh: Bool { settled == 0 && players.allSatisfy { $0.sure == base && abs($0.chips - base) * 100 < base } }

    /// 上场的先后：书、你、对照（还没开打时差的那一两个筹码不算名次）
    public var lineup: [QuquPlayer] {
        let order: [QuquPlayer.Kind] = [.book, .you, .control]
        return order.flatMap { k in players.filter { $0.role == k } }
    }

    /// 每只一根条：离「打平」多远，-1…1，最远的那只顶满（但差得不到 60 个筹码时不顶满，省得芝麻看成西瓜）
    public func bars() -> [String: QuquBar] {
        let far = players.map { max(abs($0.chips - base), abs($0.sure - base)) }.max() ?? 0
        let scale = Double(max(60, far))
        var out: [String: QuquBar] = [:]
        for p in players { out[p.id] = QuquBar(chips: Double(p.chips - base) / scale, sure: Double(p.sure - base) / scale) }
        return out
    }

    /// 办完那封里带回来的新卡：有就换，没有放最前
    public mutating func put(_ card: QuquCard) {
        if let i = cards.firstIndex(where: { $0.id == card.id }) { cards[i] = card } else { cards.insert(card, at: 0) }
    }

    /// 办完那封里带回来的改押：当场落在那道题上（整份牌面随后就到）
    public mutating func put(_ got: QuquGot, at: String) {
        guard let i = questions.firstIndex(where: { $0.id == got.qid }), let me = you else { return }
        questions[i].bets.insert(QuquBet(p: me.id, v: got.v, why: got.why, at: at, price: questions[i].price, by: "song"), at: 0)
    }
}

/// 名次那根条：落袋的（深）和按今天盘口估的（浅）各从哪到哪，都是离中线的 -1…1
public struct QuquBar: Equatable, Sendable {
    public var chips: Double
    public var sure: Double
    public init(chips: Double, sure: Double) { self.chips = chips; self.sure = sure }
    private var same: Bool { chips * sure >= 0 }
    /// 深的那截：从中线到这儿
    public var solid: Double { same ? (abs(sure) <= abs(chips) ? sure : chips) : sure }
    /// 浅的那截。同一边：从深的那头接着走到远的那头（估出来又赚了，或者落袋的正在往回吐）；两边：从中线走到现在
    public var soft: ClosedRange<Double> {
        if same { return min(chips, sure)...max(chips, sure) }
        return min(0, chips)...max(0, chips)
    }
}

// ================================================================ 名次升降
/// 跟「上一天的牌面」比：同一天里来几回新牌面，比的还是昨天那份（不然他说一句话就把箭头冲没了）
public struct QuquMoves: Codable, Equatable, Sendable {
    /// 上一天最后一份牌面里各只排第几
    public var base: [String: Int] = [:]
    public init() {}

    public mutating func update(old: QuquBoard?, new: QuquBoard) {
        guard let old else { return }
        if old.at.prefix(10) != new.at.prefix(10) { base = Self.ranks(old) }
    }

    /// 正数 = 往上爬了几名，0 = 没动
    public func move(_ id: String, in board: QuquBoard) -> Int {
        guard let was = base[id], let now = Self.ranks(board)[id] else { return 0 }
        return was - now
    }

    /// 筹码一样的算并列，不为了排在前面后面画箭头
    static func ranks(_ b: QuquBoard) -> [String: Int] {
        var out: [String: Int] = [:]
        for p in b.players { out[p.id] = b.players.filter { $0.chips > p.chips }.count }
        return out
    }
}

// ================================================================ 一条线上几只挤在一起：排开
public struct QuquSpot: Equatable, Sendable {
    public var x: Double
    /// 第几层：0 在线上，1、-1 上下一层，2、-2 再外面
    public var lane: Int
    public init(x: Double, lane: Int) { self.x = x; self.lane = lane }
}

public enum QuquSwarm {
    static let order = [0, 1, -1, 2, -2, 3, -3]

    /// targets：各只真正的位置；圆心只能落在 lo…hi；同一层里两个圆心至少隔 pitch。
    /// 层数从一层试起，挪开的距离都不超过 slack 就用它；到 lanes 层还挤，就在层里往两边让。返回跟 targets 一一对应
    public static func place(_ targets: [Double], lo: Double, hi: Double, pitch: Double, lanes: Int, slack: Double) -> [QuquSpot] {
        guard !targets.isEmpty else { return [] }
        let most = max(1, min(lanes, order.count))
        var got = attempt(targets, lo: lo, hi: hi, pitch: pitch, k: 1)
        for k in 1...most {
            got = attempt(targets, lo: lo, hi: hi, pitch: pitch, k: k)
            let worst = zip(got, targets).map { abs($0.x - min(hi, max(lo, $1))) }.max() ?? 0
            if worst <= slack { break }
        }
        return got
    }

    private static func attempt(_ targets: [Double], lo: Double, hi: Double, pitch: Double, k: Int) -> [QuquSpot] {
        let ids = targets.indices.sorted { targets[$0] == targets[$1] ? $0 < $1 : targets[$0] < targets[$1] }
        var ends = [Double](repeating: -.infinity, count: k)
        var rows = [[Int]](repeating: [], count: k)
        for i in ids {
            let t = targets[i]
            var lane = -1
            for l in 0..<k where ends[l] + pitch <= t { lane = l; break }
            if lane < 0 {                                    // 哪层都没空位：挑最靠左有空的那层
                lane = 0
                for l in 1..<max(1, k) where ends[l] < ends[lane] { lane = l }
            }
            ends[lane] = max(ends[lane] + pitch, t)
            rows[lane].append(i)
        }
        var out = [QuquSpot](repeating: QuquSpot(x: 0, lane: 0), count: targets.count)
        for (r, row) in rows.enumerated() where !row.isEmpty {
            let xs = relax(row.map { targets[$0] }, lo: lo, hi: hi, pitch: pitch)
            for (j, i) in row.enumerated() { out[i] = QuquSpot(x: xs[j], lane: order[r]) }
        }
        return out
    }

    /// 一层里（已经从小到大）：离各自的位置挪得最少、又隔得开（先合并挤着的，再一起往两边摊开）
    private static func relax(_ ts: [Double], lo: Double, hi: Double, pitch want: Double) -> [Double] {
        let n = ts.count
        let pitch = n > 1 ? min(want, (hi - lo) / Double(n - 1)) : want
        var pools: [(sum: Double, count: Int)] = []
        for (i, t) in ts.enumerated() {
            pools.append((t - Double(i) * pitch, 1))
            while pools.count > 1 {
                let b = pools[pools.count - 1], a = pools[pools.count - 2]
                guard a.sum / Double(a.count) > b.sum / Double(b.count) else { break }
                pools.removeLast(2)
                pools.append((a.sum + b.sum, a.count + b.count))
            }
        }
        var xs: [Double] = []
        for p in pools {
            for _ in 0..<p.count {
                let i = Double(xs.count)
                let x = p.sum / Double(p.count) + i * pitch
                xs.append(min(hi - (Double(n) - 1 - i) * pitch, max(lo + i * pitch, x)))
            }
        }
        return xs
    }
}

// ================================================================ 题目
/// 题目里那截「新加坡时间1月1号下午1点前，」是判卷用的，压在问的那句前头看不清问什么：拆出来另放。没有这截的原样
public struct QuquTitle: Equatable, Sendable {
    public var when: String?
    public var ask: String

    public init(_ title: String) {
        ask = title
        let mark = "新加坡时间"
        if title.hasPrefix(mark), let i = title.firstIndex(where: { $0 == "，" || $0 == "," }) {
            let rest = title[title.index(after: i)...].trimmingCharacters(in: .whitespaces)
            if title[..<i].count <= 26 && rest.count >= 4 {
                when = String(title[..<i])
                ask = rest
            }
        } else if let a = title.range(of: "（" + mark), let b = title.range(of: "）", range: a.upperBound..<title.endIndex) {
            let inside = title[title.index(after: a.lowerBound)..<b.lowerBound]
            if inside.count <= 26 {
                when = String(inside)
                ask = String(title[..<a.lowerBound]) + String(title[b.upperBound...])
            }
        }
    }
}

// ================================================================ 日子
public enum QuquDay {
    /// 「2027-03-31」、带时刻的 ISO 都认，只要那一天；别的写法 nil
    public static func date(_ s: String) -> Date? {
        let head = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard s.count >= 10, head.count == 3, head[0] > 1900, (1...12).contains(head[1]), (1...31).contains(head[2]) else { return nil }
        var c = DateComponents()
        c.year = head[0]; c.month = head[1]; c.day = head[2]; c.hour = 12
        return Calendar(identifier: .gregorian).date(from: c)
    }

    /// 离今天还有几天（今天 = 0，过了 = 负数）
    public static func left(_ s: String, now: Date) -> Int? {
        guard let d = date(s) else { return nil }
        let cal = Calendar(identifier: .gregorian)
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day
    }
}

/// 盘口走势图：日子换成横着的 0…1（日子读不懂就按先后均分）
public struct QuquTrack: Equatable, Sendable {
    public var line: [(x: Double, v: Int)]
    private var first: Date?
    private var span: Double

    public init(_ path: [QuquPoint]) {
        let days = path.map { QuquDay.date($0.d) }
        if let a = days.first ?? nil, let b = days.last ?? nil, b > a, days.allSatisfy({ $0 != nil }) {
            first = a
            span = b.timeIntervalSince(a)
            let s = span
            line = zip(path, days).map { (min(1, max(0, $1!.timeIntervalSince(a) / s)), $0.v) }
        } else {
            first = nil
            span = 0
            let n = Double(max(1, path.count - 1))
            line = path.enumerated().map { (Double($0.offset) / n, $0.element.v) }
        }
    }

    /// 某一天在图上的横着的位置；图上没有日子时算第一天
    public func x(_ day: String) -> Double {
        guard let first, span > 0, let d = QuquDay.date(day) else { return 0 }
        return min(1, max(0, d.timeIntervalSince(first) / span))
    }

    public static func == (l: QuquTrack, r: QuquTrack) -> Bool {
        l.line.count == r.line.count && zip(l.line, r.line).allSatisfy { $0.x == $1.x && $0.v == $1.v }
    }
}

// ================================================================ 信：手机寄的
/// ask = "ququ" 的请求（字段名照接口；`do` 是 Swift 的关键字，代码里叫 op）
public struct QuquAsk: Codable, Equatable, Sendable {
    public var v: Int = 1
    public var id: String
    public var note: String = ""
    public var kind: String = "text"
    public var text: String
    public var ask: String = Ququ.ask
    public var at: String
    public var app: String
    public var op: String
    public var rev: String?
    public var rid: String?
    public var qid: String?
    public var card: String?
    public var on: Bool?
    public var gone: Bool?

    private enum CodingKeys: String, CodingKey {
        case v, id, note, kind, text, ask, at, app, rev, rid, qid, card, on, gone
        case op = "do"
    }

    public static func board(id: String, rev: String, at: String, app: String) -> QuquAsk {
        QuquAsk(id: id, text: "", at: at, app: app, op: "board", rev: rev)
    }

    public static func say(id: String, _ s: QuquSay, at: String, app: String) -> QuquAsk {
        QuquAsk(id: id, text: s.text, at: at, app: app, op: "say", rid: s.rid, qid: s.qid, card: s.card)
    }

    public static func card(id: String, _ o: QuquCardOp, at: String, app: String) -> QuquAsk {
        QuquAsk(id: id, text: "", at: at, app: app, op: "card", card: o.card, on: o.gone ? nil : o.on, gone: o.gone ? true : nil)
    }
}

extension ButlerRequest {
    /// 办完那封收到了：note 是那封信的 id
    public static func ququOK(id: String, of letter: String, at: String, app: String) -> ButlerRequest {
        ButlerRequest(id: id, note: letter, kind: .text, text: "", images: nil, unsure: nil, ask: Ququ.okAsk, at: at, app: app)
    }
}

// ================================================================ 信：大管家回的（result 里 ququ 那一块）、送来的
public struct QuquReply: Codable, Equatable, Sendable {
    public var op: String
    public var rev: String?
    public var same: Bool?
    public var rid: String?
    public var state: String?
    /// do = card：哪张卡
    public var id: String?
    /// 整份新牌面（same = true 时没有，手机接着用存着的）
    public var board: QuquBoard?

    private enum CodingKeys: String, CodingKey {
        case rev, same, rid, state, id, players
        case op = "do"
    }

    public init(op: String, rev: String? = nil, same: Bool? = nil, rid: String? = nil, state: String? = nil, id: String? = nil, board: QuquBoard? = nil) {
        self.op = op; self.rev = rev; self.same = same; self.rid = rid; self.state = state; self.id = id; self.board = board
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        op = c.str(.op)
        rev = c.maybe(.rev)
        same = c.flag(.same)
        rid = c.maybe(.rid)
        state = c.maybe(.state)
        id = c.maybe(.id)
        board = op == "board" && same != true && c.contains(.players) ? try? QuquBoard(from: decoder) : nil
    }

    public func encode(to encoder: Encoder) throws {
        try board?.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(op, forKey: .op)
        try c.encodeIfPresent(rev, forKey: .rev)
        try c.encodeIfPresent(same, forKey: .same)
        try c.encodeIfPresent(rid, forKey: .rid)
        try c.encodeIfPresent(state, forKey: .state)
        try c.encodeIfPresent(id, forKey: .id)
    }
}

/// 办完那封里的改押
public struct QuquGot: Codable, Equatable, Sendable {
    public var qid: String
    public var v: Int
    public var why: String
    public init(qid: String, v: Int, why: String) { self.qid = qid; self.v = v; self.why = why }
    private enum CodingKeys: String, CodingKey { case qid, v, why }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        qid = c.flexID(.qid)
        guard !qid.isEmpty, let x = c.whole(.v) else { throw MailError.badLetter("改押没有数") }
        v = min(100, max(0, x)); why = c.str(.why)
    }
}

/// kind2 = ququ 的送来：他说的那句办完了。没塞进 ButlerDelivery：那里的 `card` 是答题卡的号（一串字），这里是一整张卡
public struct QuquLetter: Decodable, Equatable, Sendable {
    public var id: String
    public var rid: String
    /// done / failed
    public var state: String
    public var note: String
    public var card: QuquCard?
    public var bet: QuquGot?
    public var at: String

    public init(id: String, rid: String, state: String, note: String, card: QuquCard? = nil, bet: QuquGot? = nil, at: String) {
        self.id = id; self.rid = rid; self.state = state; self.note = note; self.card = card; self.bet = bet; self.at = at
    }

    private enum CodingKeys: String, CodingKey { case id, rid, state, note, card, bet, at }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexID(.id); rid = c.flexID(.rid); state = c.str(.state); note = c.str(.note); at = c.str(.at)
        card = (try? c.decodeIfPresent(QuquCard.self, forKey: .card)) ?? nil
        bet = (try? c.decodeIfPresent(QuquGot.self, forKey: .bet)) ?? nil
    }

    /// 拆一封信：是 kind2 = ququ 就给，不是给 nil（MailEnvelope.decode 先问它）
    static func probe(_ data: Data) -> QuquLetter? {
        struct Kind: Decodable { var kind: String?; var kind2: String? }
        struct Wire: Decodable { var kind2: String?; var data: Kind? }
        struct Full: Decodable { var id: String?; var data: QuquLetter }
        let d = JSONDecoder()
        guard let w = try? d.decode(Wire.self, from: data), w.kind2 == Ququ.ask || w.data?.kind2 == Ququ.ask || w.data?.kind == Ququ.ask,
              let f = try? d.decode(Full.self, from: data) else { return nil }
        var got = f.data
        if got.id.isEmpty { got.id = f.id ?? "" }
        return got
    }
}

// ================================================================ 他说的一句、划的一张卡：从寄出到办完
public struct QuquSay: Codable, Equatable, Sendable, Identifiable {
    public enum Phase: String, Codable, Sendable { case sending, queued, done, failed }
    public var rid: String
    public var text: String
    public var qid: String?
    public var card: String?
    public var asked: String
    public var phase: Phase = .sending
    public var sentAt: String?
    public var tries = 0
    public var note = ""
    public var at: String?
    /// 大管家回过「不认识」：还没装好
    public var old = false
    /// 办完以后他看过了（头一屏下回进来就不再挂着）
    public var seen = false
    public var id: String { rid }

    public init(rid: String, text: String, qid: String? = nil, card: String? = nil, asked: String) {
        self.rid = rid; self.text = text; self.qid = qid; self.card = card; self.asked = asked
    }
    public var over: Bool { phase == .done || phase == .failed }
}

/// 停用、放回、拿掉一张卡。电脑认了、牌面也跟上了才删
public struct QuquCardOp: Codable, Equatable, Sendable {
    public var card: String
    public var on: Bool
    public var gone: Bool
    public var sentAt: String?
    public var tries = 0
    public var acked = false
    public init(card: String, on: Bool, gone: Bool) { self.card = card; self.on = on; self.gone = gone }
}

/// 刚说的那句底下那行小字该说什么（没什么好说的 = nil，看小点就够）
public enum QuquLine: Equatable, Sendable { case noPair, deskOff, old, note(String), failed }

public struct QuquLog: Codable, Equatable, Sendable {
    /// 旧的在前
    public var says: [QuquSay] = []
    public var ops: [QuquCardOp] = []
    public var moves = QuquMoves()

    public init() {}

    public static func load(_ data: Data?) -> QuquLog {
        guard let data, let l = try? JSONDecoder().decode(QuquLog.self, from: data) else { return QuquLog() }
        return l
    }
    public func data() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }

    // ------------------------------------------------------------ 说
    public mutating func say(_ text: String, rid: String, qid: String?, card: String?, at: String) {
        says.append(QuquSay(rid: rid, text: text.trimmingCharacters(in: .whitespacesAndNewlines), qid: qid, card: card, asked: at))
        if says.count > Ququ.keep { says.removeFirst(says.count - Ququ.keep) }
    }

    /// 没办成的再说一次：原地换新的 rid，从头寄
    public mutating func retry(_ rid: String, newRid: String, at: String) {
        guard let i = says.firstIndex(where: { $0.rid == rid && $0.phase == .failed }) else { return }
        let s = says[i]
        says[i] = QuquSay(rid: newRid, text: s.text, qid: s.qid, card: s.card, asked: at)
    }

    /// 站在哪儿说的几句（头一屏、卡那一屏都是 nil、nil）
    public func says(qid: String?, card: String?) -> [QuquSay] { says.filter { $0.qid == qid && $0.card == card } }

    /// 输入条上面挂着的那句：这个地方最近的一句；办完又看过了就不挂
    public func hanging(qid: String?, card: String?) -> QuquSay? {
        guard let s = says(qid: qid, card: card).last, !(s.over && s.seen) else { return nil }
        return s
    }

    /// 离开这个地方：办完的都算看过了
    public mutating func seen(qid: String?, card: String?) {
        for i in says.indices where says[i].qid == qid && says[i].card == card && says[i].over { says[i].seen = true }
    }

    private static func due(sentAt: String?, tries: Int, now: Date) -> Bool {
        guard let s = sentAt.flatMap({ ISOTime.date($0) }) else { return true }
        return now.timeIntervalSince(s) >= (tries < Ququ.silentTries ? Ququ.again : Ququ.slow)
    }

    /// 该寄（或补寄）的。只有电脑办得了，电脑不在线就都攒着
    public func dueSays(now: Date, deskOn: Bool) -> [QuquSay] {
        guard deskOn else { return [] }
        return says.filter { $0.phase == .sending && Self.due(sentAt: $0.sentAt, tries: $0.tries, now: now) }
    }

    public func dueOps(now: Date, deskOn: Bool) -> [QuquCardOp] {
        guard deskOn else { return [] }
        return ops.filter { !$0.acked && Self.due(sentAt: $0.sentAt, tries: $0.tries, now: now) }
    }

    public mutating func sent(say rid: String, at: String) {
        guard let i = says.firstIndex(where: { $0.rid == rid }) else { return }
        says[i].sentAt = at
        says[i].tries += 1
    }

    public mutating func sent(op card: String, at: String) {
        guard let i = ops.firstIndex(where: { $0.card == card }) else { return }
        ops[i].sentAt = at
        ops[i].tries += 1
    }

    /// 回执：电脑收到了，大脑在想
    public mutating func receipt(_ rid: String) {
        guard let i = says.firstIndex(where: { $0.rid == rid }), says[i].phase == .sending else { return }
        says[i].phase = .queued
        says[i].old = false
    }

    /// 大管家回「不认识这个 ask」：攒着，过一阵照样补寄
    public mutating func unsupported(_ rid: String) {
        guard let i = says.firstIndex(where: { $0.rid == rid }), says[i].phase == .sending else { return }
        says[i].old = true
    }

    /// 办完那封。返回 true = 头一回收到（重寄的那封不再改牌面）
    @discardableResult
    public mutating func letter(_ d: QuquLetter) -> Bool {
        guard let i = says.firstIndex(where: { $0.rid == d.rid }), says[i].phase != .done else { return false }
        guard d.state == "done" || d.state == "failed" else { return false }
        let first = !says[i].over
        says[i].phase = d.state == "done" ? .done : .failed
        says[i].note = d.note
        says[i].at = d.at
        says[i].old = false
        return first || d.state == "done"
    }

    public static func line(_ s: QuquSay, paired: Bool, deskOn: Bool) -> QuquLine? {
        switch s.phase {
        case .done: return s.note.isEmpty ? nil : .note(s.note)
        case .failed: return s.note.isEmpty ? .failed : .note(s.note)
        case .queued: return nil
        case .sending:
            if !paired { return .noPair }
            if s.old || (deskOn && s.tries >= Ququ.silentTries) { return .old }
            return deskOn ? nil : .deskOff
        }
    }

    // ------------------------------------------------------------ 卡
    /// 停用 / 放回 / 拿掉：同一张卡只留最后一下
    public mutating func card(_ id: String, on: Bool, gone: Bool = false) {
        ops.removeAll { $0.card == id }
        ops.append(QuquCardOp(card: id, on: on, gone: gone))
    }

    public mutating func acked(card id: String) {
        guard let i = ops.firstIndex(where: { $0.card == id }) else { return }
        ops[i].acked = true
    }

    /// 页面上该显示的卡：牌面上的，加上他刚划的（牌面还没跟上也照他划的算）
    public func cards(_ board: QuquBoard) -> [QuquCard] {
        board.cards.compactMap { c in
            guard let o = ops.first(where: { $0.card == c.id }) else { return c }
            if o.gone { return nil }
            var c = c
            c.on = o.on
            return c
        }
    }

    /// 新牌面到了：电脑认过、牌面也跟上了的那几下可以忘了
    public mutating func settle(_ board: QuquBoard) {
        ops.removeAll { o in
            guard o.acked else { return false }
            guard let c = board.card(o.card) else { return true }
            return !o.gone && c.on == o.on
        }
    }
}
