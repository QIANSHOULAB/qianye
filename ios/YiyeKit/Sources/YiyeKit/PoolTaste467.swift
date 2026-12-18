import Foundation

// 467（Song 12-18「我不想自己去选一个类型……让它自我进化」「我夸他一句，他就会去记录」）：认知化粪池的小字、改类别、星，不碰界面的那部分。
// 大脑答的时候顺手判这一问归书架哪类（cat / sure / catwhy）；他点小字改，电脑复核：服（took）或拿证据顶回来（push），
// 顶回来以后他点「按我的」（insist）或「你说得对」（agree）。星点了就寄，没送到的攒着。他接着说的话电脑判出是夸 / 嫌，回一封 noted。
// 接口 v3.44（ios/docs/大管家接口.md），电脑那头是 pc-butler handheld/pool_taste.py。寄信在 app 的 Store/PoolTasteDesk.swift，
// 界面在 UI/PoolTaste.swift。以后要改：判法、记法在电脑那头的提示词；这里只管信和状态。

/// 小字的把握档位：把握低于它的，小字带问号、淡一点（他在这一页「…」里点一下换）
public enum PoolGrade: Int, CaseIterable, Sendable {
    case loose = 50
    case mid = 70
    case strict = 85
    public static let `default` = PoolGrade.mid
}

/// 这个月的归类统计（do = shelf 回信里的 stats）
public struct PoolStats: Codable, Equatable, Sendable {
    public var judged: Int
    public var fixed: Int
    public var pushed: Int
    public var pushedKept: Int

    public init(judged: Int = 0, fixed: Int = 0, pushed: Int = 0, pushedKept: Int = 0) {
        self.judged = judged; self.fixed = fixed; self.pushed = pushed; self.pushedKept = pushedKept
    }

    private enum CodingKeys: String, CodingKey {
        case judged, fixed, pushed
        case pushedKept = "pushed_kept"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func n(_ k: CodingKeys) -> Int { ((try? c.decodeIfPresent(Int.self, forKey: k)) ?? nil) ?? 0 }
        judged = n(.judged); fixed = n(.fixed); pushed = n(.pushed); pushedKept = n(.pushedKept)
    }
}

/// 寄出去还没收下的一封（改类别 / 打星）：同一个请求 id 补寄，电脑那头认得是同一封
public struct PoolOut: Codable, Equatable, Sendable {
    public var req: String
    public var sentAt: String?
    public var tries: Int
    /// 电脑回执到了（改类别还要等结论那封）
    public var acked: Bool

    public init(req: String) { self.req = req; tries = 0; acked = false }
}

/// 改类别那封
public struct PoolRecat: Codable, Equatable, Sendable {
    public var cat: String
    public var insist: Bool
    public var agree: Bool
    public var out: PoolOut

    public init(cat: String, insist: Bool, agree: Bool, req: String) {
        self.cat = cat; self.insist = insist; self.agree = agree; out = PoolOut(req: req)
    }
}

/// 回答上方那行小字长什么样
public struct PoolTag: Equatable, Sendable {
    /// 类别 id，或 none
    public var cat: String
    /// 把握低于档位、他也没碰过：带问号、淡一点
    public var unsure: Bool
    /// 他刚改，电脑在复核
    public var waiting: Bool
    /// 电脑顶回来的那句（他还没表态：底下两个小按钮）
    public var push: String?
    /// 最后一句人话（服了 / 按你的 / 好）
    public var note: String?
    /// 大脑当时的理由（点开小字时看）
    public var why: String?
    /// 大管家那头还没装好
    public var old: Bool
}

extension PoolAsk {
    /// 改类别：insist = 「按我的」，agree = 「你说得对」（cat 写回原来那类）
    public static func recat(id: String, rid: String, thread: String, cat: String, insist: Bool, agree: Bool, at: String, app: String) -> PoolAsk {
        var p = PoolAsk(id: id, text: "", at: at, app: app, op: "recat", rid: rid, thread: thread, cat: cat)
        p.insist = insist
        p.agree = agree
        return p
    }

    public static func rate(id: String, rid: String, thread: String, stars: Int, at: String, app: String) -> PoolAsk {
        var p = PoolAsk(id: id, text: "", at: at, app: app, op: "rate", rid: rid, thread: thread)
        p.stars = max(1, min(5, stars))
        return p
    }
}

extension PoolTurn {
    /// 此刻该显示的类别（他改过、电脑认了的优先；没有就是大脑判的）
    public var shownCat: String? { catShown ?? catAI }

    /// 小字：只在答完的回答上；大管家是老的（没带 cat）就没有
    public func tag(grade: Int) -> PoolTag? {
        guard phase == .done else { return nil }
        let waiting = recat != nil && !(recat?.insist ?? false) && !(recat?.agree ?? false)
        guard let cat = waiting ? recat?.cat : shownCat, !cat.isEmpty else { return nil }
        let touched = catShown != nil || recat != nil
        return PoolTag(cat: cat, unsure: !touched && (sure ?? 100) < grade, waiting: waiting,
                       push: recat == nil ? catPush : nil, note: catPush == nil ? catNote : nil, why: catWhy, old: old ?? false)
    }

    /// 星：有没送到的也照点的显示
    public var starsShown: Int { stars ?? 0 }
}

extension PoolLog {
    private func at(_ rid: String) -> (Int, Int)? {
        for (i, t) in threads.enumerated() {
            if let k = t.turns.firstIndex(where: { $0.rid == rid }) { return (i, k) }
        }
        return nil
    }

    private mutating func edit(_ rid: String, _ f: (inout PoolTurn) -> Void) {
        guard let (i, k) = at(rid) else { return }
        f(&threads[i].turns[k])
    }

    public func threadID(of rid: String) -> String? { at(rid).map { threads[$0.0].id } }

    // ------------------------------------------------------------ 改类别
    /// 他点小字挑了一类：寄去复核。挑的就是此刻显示的那类：不寄。返回 true = 要寄
    @discardableResult
    public mutating func recat(_ rid: String, to cat: String, req: String) -> Bool {
        guard let t = turn(rid), t.phase == .done, t.recat == nil, cat != t.shownCat else { return false }
        edit(rid) { t in
            t.catHis = cat
            t.catPush = nil
            t.old = nil
            t.recat = PoolRecat(cat: cat, insist: false, agree: false, req: req)
        }
        return true
    }

    /// 顶回来以后：「按我的」（insist）或「你说得对」（agree）
    @discardableResult
    public mutating func settle(_ rid: String, insist: Bool, req: String) -> Bool {
        guard let t = turn(rid), t.catPush != nil, t.recat == nil else { return false }
        let cat = insist ? (t.catHis ?? "") : (t.shownCat ?? "")
        guard !cat.isEmpty else { return false }
        edit(rid) { t in
            t.recat = PoolRecat(cat: cat, insist: insist, agree: !insist, req: req)
            if insist { t.catShown = cat }                   // 照他的改，不等
            t.catPush = nil
        }
        return true
    }

    // ------------------------------------------------------------ 星
    /// 点星：点了就寄，再点改分
    public mutating func rate(_ rid: String, stars: Int, req: String) {
        guard let t = turn(rid), t.phase == .done else { return }
        let n = max(1, min(5, stars))
        guard n != t.stars || t.starsOut != nil else { return }
        edit(rid) { t in
            t.stars = n
            t.old = nil
            t.starsOut = PoolOut(req: req)
        }
    }

    // ------------------------------------------------------------ 寄
    public enum Out: Equatable, Sendable { case recat, rate }

    /// 该寄的改类别、星：头一回不管电脑在不在都寄；补寄要电脑在线、离上回 2 分钟
    public func tasteDue(now: Date, deskOn: Bool) -> [(PoolTurn, Out)] {
        func due(_ o: PoolOut?) -> Bool {
            guard let o, !o.acked else { return false }
            guard let s = o.sentAt.flatMap({ ISOTime.date($0) }) else { return true }
            return deskOn && now.timeIntervalSince(s) >= Pool.again
        }
        var out: [(PoolTurn, Out)] = []
        for t in threads.flatMap(\.turns) {
            if due(t.recat?.out) { out.append((t, .recat)) }
            if due(t.starsOut) { out.append((t, .rate)) }
        }
        return out
    }

    /// 寄了这么多回电脑在线也没回执：当成大管家那头还没装好
    public func tasteSilent(_ t: PoolTurn, _ o: Out) -> Bool {
        ((o == .recat ? t.recat?.out : t.starsOut)?.tries ?? 0) >= Pool.silentTries
    }

    public mutating func tasteSent(_ rid: String, _ o: Out, at: String, deskOn: Bool) {
        edit(rid) { t in
            if o == .recat { t.recat?.out.sentAt = at; if deskOn { t.recat?.out.tries += 1 } }
            else { t.starsOut?.sentAt = at; if deskOn { t.starsOut?.tries += 1 } }
        }
    }

    /// 回执：星到这就完了；改类别还等结论。insist / agree 电脑只记账，回执到了也就完了（结论照样来，来了再对一遍）
    public mutating func tasteAcked(_ rid: String, _ o: Out) {
        edit(rid) { t in
            if o == .rate { t.starsOK = t.stars; t.starsOut = nil }
            else { t.recat?.out.acked = true }
        }
    }

    /// 老大管家不认：那行小字恢复原样，写一句「大管家那头还没装好」
    public mutating func tasteOld(_ rid: String, _ o: Out) {
        edit(rid) { t in
            if o == .rate { t.stars = t.starsOK; t.starsOut = nil }
            else {
                if t.recat?.insist == true { t.catShown = nil }
                t.recat = nil
                t.catHis = nil
            }
            t.old = true
        }
    }

    // ------------------------------------------------------------ 收（kind = pool 的 recat / noted）
    /// Pool463 letter() 认不出的 state 走这里。返回 false：这两种都不叫通知
    mutating func taste(_ d: ButlerDelivery, _ i: Int, _ k: Int) -> Bool {
        switch (d.state ?? "").lowercased() {
        case "recat":
            var t = threads[i].turns[k]
            if let c = d.cat, !c.isEmpty { t.catShown = c }
            if d.verdict == "push" {
                t.catPush = d.note ?? ""
            } else {
                t.catPush = nil
            }
            t.catNote = d.note
            t.recat = nil
            t.old = nil
            threads[i].turns[k] = t
        case "noted":
            var t = threads[i].turns[k]
            t.ack = d.note
            t.ackKind = d.kind3
            if d.last == true && t.open {
                t.phase = .noted
                t.at = d.at
                t.deskOnly = false
                t.unsupported = false
            }
            threads[i].turns[k] = t
        default:
            break
        }
        return false
    }

    // ------------------------------------------------------------ 筛
    /// 站在一类时「问过的」只露归到这一类的串（按此刻显示的类别算；还没答完、问的时候站在这类的也露）
    public func threads(in cat: String?) -> [PoolThread] {
        guard let cat, !cat.isEmpty else { return threads }
        return threads.filter { th in
            th.turns.contains { $0.shownCat == cat || ($0.open && $0.cat == cat) }
        }
    }
}
