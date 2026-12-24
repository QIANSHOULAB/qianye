import Foundation

// 427：工具箱「简写资料」。他传一本书（电子书、PDF、文档），大管家拆章，他挑哪几章，大管家一段一段简写成英文听力稿、
// 配上音，写好一段送一段，进听力里「一本书一个组」。这里是不碰界面的那部分：信怎么写、回信怎么读、挑章时的价钱、
// 一章走到哪了、听力里怎么把一本书的段排成一组。干活在大管家那头（pc-butler handheld/books.py），手机这头只摆、只点。

// ================================================================ 能传哪些文件
public enum BookFormats {
    /// 能吃的格式（看后缀名；大管家那头再按文件真身认一遍）
    public static let extensions = ["pdf", "epub", "mobi", "azw3", "azw", "docx", "txt", "text", "rtf", "md", "markdown", "html", "htm", "xhtml"]
    /// 一封信最大 24 MB（加密、装信封以后）：原文件超过这个数就传不上去，直说
    public static let maxBytes = 16 * 1024 * 1024

    public static func accepted(name: String) -> Bool {
        extensions.contains((name as NSString).pathExtension.lowercased())
    }

    public static func isPDF(name: String) -> Bool { (name as NSString).pathExtension.lowercased() == "pdf" }

    public static func tooBig(_ bytes: Int) -> Bool { bytes > maxBytes }

    /// 书名：文件名去掉后缀和下划线
    public static func title(fromFile name: String) -> String {
        let base = ((name as NSString).lastPathComponent as NSString).deletingPathExtension
        return base.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
    }
}

// ================================================================ 信：手机问什么
/// 请求里 `book` 那一块（ask = "book"）
public struct BookAsk: Codable, Equatable, Sendable {
    /// open（文件在信的 files["book"] 里）/ pick（挑章）/ status / stop / go / drop
    public var op: String
    public var name: String?
    public var bid: String?
    public var chapters: [Int]?
    /// 437：挑章时每一章用哪个模型家族（{"3": "sonnet"}）；没带 = 大管家照默认（Opus）
    public var models: [String: String]?
    /// 441：所有章共用的写稿模型家族（接着来时带上他现在选的）
    public var model: String?
    /// 441：挑毛病的模型家族；没带 = 大管家照默认（Fable 5.2）
    public var review: String?
    /// 441：next（接着来）时 true = 「剩下的都做」
    public var rest: Bool?
    /// 441：redo（重写这一段）是哪一章哪一段
    public var chapter: Int?
    public var part: Int?
    /// 443：写稿用哪一档（high / xhigh / max）；没带 = 大管家当高（老版 ONE 就是这样）
    public var effort: String?
    /// 443：挑毛病用哪一档
    public var reviewEffort: String?
    /// 444：挑某几段做：{"2": [3, 5]} = 第 2 章只做第 3、5 段；没带 = 照 441 从第一段没做的起
    public var parts: [String: [Int]]?
    /// 477：status 时带上：大管家说送了、这台手机从没收到过的那几封信的编号（它补寄一次）
    public var missing: [String]?
    /// 510：我认得重新切章（大管家没见过这个标记就不动手机上现有的书）
    public var cut: Int?
    /// 516：谁来写（"api" / "crew"）和他什么时候拨的：pick / next / redo / go / status 都带，op = "pay" 就是拨开关
    public var pay: String?
    public var payAt: Double?

    public mutating func set(pay p: BookPay?) { pay = p?.side.rawValue; payAt = p?.at }

    public init(op: String, name: String? = nil, bid: String? = nil, chapters: [Int]? = nil, models: [String: String]? = nil,
                model: String? = nil, review: String? = nil, rest: Bool? = nil, chapter: Int? = nil, part: Int? = nil,
                effort: String? = nil, reviewEffort: String? = nil, parts: [String: [Int]]? = nil, missing: [String]? = nil) {
        self.missing = missing
        self.cut = 2
        self.op = op; self.name = name; self.bid = bid; self.chapters = chapters; self.models = models
        self.model = model; self.review = review; self.rest = rest; self.chapter = chapter; self.part = part
        self.effort = effort; self.reviewEffort = reviewEffort; self.parts = parts
    }

    private enum CodingKeys: String, CodingKey {
        case op, name, bid, chapters, models, model, review, rest, chapter, part, effort, parts, missing, cut, pay
        case payAt = "pay_at"
        case reviewEffort = "review_effort"
    }
}

extension ButlerRequest {
    public static func book(id: String, ask: BookAsk, at: String, app: String) -> ButlerRequest {
        var r = ButlerRequest(id: id, note: "", kind: .text, text: "", images: nil, unsure: nil, ask: "book", at: at, app: app)
        r.book = ask
        return r
    }
}

// ================================================================ 信：大管家回什么
public struct BookChapter: Codable, Equatable, Sendable, Identifiable {
    public var n: Int
    public var title: String
    public var words: Int
    public var parts: Int
    public var picked: Bool
    public var written: Int
    public var voiced: Int
    public var sent: Int
    /// none / queued / working / stuck / paused / wait（441：这段好了，下一段等他点「接着来」）/ done
    public var state: String
    /// 大管家估的这一章要花多少美元（API 额度）：这一章用的模型（没选 = 默认）的价
    public var usd: Double
    /// 437：这一章挑的模型家族（"sonnet"）；空 = 没挑过 / 老大管家，照默认
    public var model: String
    /// 437：这一章换成每个家族各要多少美元（{"opus": 0.5, "sonnet": 0.25}），没定价的家族没有
    public var usdBy: [String: Double]
    /// 441：这一章挑的挑毛病的模型家族；空 = 没挑过，照默认
    public var review: String
    /// 441：挑毛病那一头换成每个家族各要多少美元（写稿的钱在 usdBy 里，两头加起来才是这一章的价）
    public var reviewUsdBy: [String: Double]
    /// 441：这一章已经花了约多少美元（写稿、复查、重写都算）
    public var spent: Double
    /// 443：这一章写稿、挑毛病各用哪一档（"high" / "xhigh" / "max"）；空 = 老大管家没说，当高
    public var effort: String
    public var reviewEffort: String
    /// 443：这一章换成「某家族 × 某一档」写稿要多少美元（{"opus": {"high": 0.5, "max": 0.9}}）；老大管家没有
    public var usdByEffort: [String: [String: Double]]
    public var reviewUsdByEffort: [String: [String: Double]]
    /// 444：每一段现在的样子（done 在听力里 / working 在做 / stuck 停着 / queued 排着 / none 没做），一段一个字；老大管家没给 = 空
    public var partStates: [String]
    /// 444：他挑了做的那几段（1 起）；空 = 没挑某几段
    public var only: [Int]
    /// 473：卡在哪、为什么（一句话）；空 = 没事 / 老大管家
    public var why: String
    /// 477：每一段送进听力的那封信的编号（没送的是空串）；老大管家没给 = 空
    public var ids: [String]
    /// 512：书上自己的章号（"1"、"12"；引言、尾声没有）和它属于哪一部（没有是空）。老切法的书两样都空
    public var no: String
    public var group: String

    public var id: Int { n }

    public init(n: Int, title: String, words: Int, parts: Int, picked: Bool = false, written: Int = 0, voiced: Int = 0, sent: Int = 0,
                state: String = "none", usd: Double = 0, model: String = "", usdBy: [String: Double] = [:],
                review: String = "", reviewUsdBy: [String: Double] = [:], spent: Double = 0,
                effort: String = "", reviewEffort: String = "",
                usdByEffort: [String: [String: Double]] = [:], reviewUsdByEffort: [String: [String: Double]] = [:],
                partStates: [String] = [], only: [Int] = [], why: String = "", ids: [String] = [], no: String = "", group: String = "") {
        self.ids = ids
        self.no = no; self.group = group
        self.n = n; self.title = title; self.words = words; self.parts = parts; self.picked = picked
        self.written = written; self.voiced = voiced; self.sent = sent; self.state = state; self.usd = usd
        self.model = model; self.usdBy = usdBy; self.review = review; self.reviewUsdBy = reviewUsdBy; self.spent = spent
        self.effort = effort; self.reviewEffort = reviewEffort; self.usdByEffort = usdByEffort; self.reviewUsdByEffort = reviewUsdByEffort
        self.partStates = partStates; self.only = only; self.why = why
    }

    private enum CodingKeys: String, CodingKey {
        case n, title, words, parts, picked, written, voiced, sent, state, usd, model, review, spent, effort
        case usdBy = "usd_by"
        case reviewUsdBy = "review_usd_by"
        case reviewEffort = "review_effort"
        case usdByEffort = "usd_by_effort"
        case reviewUsdByEffort = "review_usd_by_effort"
        case partStates = "part_states"
        case only, why, ids, no, group
    }

    /// 缺字段当没有：回信少一个字段，整本书的目录不能作废
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        n = try c.decode(Int.self, forKey: .n)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        words = (try? c.decodeIfPresent(Int.self, forKey: .words)) ?? 0
        parts = max(1, (try? c.decodeIfPresent(Int.self, forKey: .parts)) ?? 1)
        picked = (try? c.decodeIfPresent(Bool.self, forKey: .picked)) ?? false
        written = (try? c.decodeIfPresent(Int.self, forKey: .written)) ?? 0
        voiced = (try? c.decodeIfPresent(Int.self, forKey: .voiced)) ?? 0
        sent = (try? c.decodeIfPresent(Int.self, forKey: .sent)) ?? 0
        state = (try? c.decodeIfPresent(String.self, forKey: .state)) ?? "none"
        usd = (try? c.decodeIfPresent(Double.self, forKey: .usd)) ?? 0
        model = ((try? c.decodeIfPresent(String.self, forKey: .model)) ?? "").lowercased()
        usdBy = (try? c.decodeIfPresent([String: Double].self, forKey: .usdBy)) ?? [:]
        review = ((try? c.decodeIfPresent(String.self, forKey: .review)) ?? "").lowercased()
        reviewUsdBy = (try? c.decodeIfPresent([String: Double].self, forKey: .reviewUsdBy)) ?? [:]
        spent = (try? c.decodeIfPresent(Double.self, forKey: .spent)) ?? 0
        effort = ((try? c.decodeIfPresent(String.self, forKey: .effort)) ?? "").lowercased()
        reviewEffort = ((try? c.decodeIfPresent(String.self, forKey: .reviewEffort)) ?? "").lowercased()
        usdByEffort = (try? c.decodeIfPresent([String: [String: Double]].self, forKey: .usdByEffort)) ?? [:]
        reviewUsdByEffort = (try? c.decodeIfPresent([String: [String: Double]].self, forKey: .reviewUsdByEffort)) ?? [:]
        partStates = (try? c.decodeIfPresent([String].self, forKey: .partStates)) ?? []
        only = (try? c.decodeIfPresent([Int].self, forKey: .only)) ?? []
        why = (try? c.decodeIfPresent(String.self, forKey: .why)) ?? ""
        ids = (try? c.decodeIfPresent([String].self, forKey: .ids)) ?? []
        no = (try? c.decodeIfPresent(String.self, forKey: .no)) ?? (try? c.decodeIfPresent(Int.self, forKey: .no)).map { String($0) } ?? ""
        group = (try? c.decodeIfPresent(String.self, forKey: .group)) ?? ""
    }

    /// 一章走到哪了（界面照它说话）
    public enum Line: Equatable, Sendable {
        /// 没挑
        case none
        /// 挑了，还没轮到
        case queued(parts: Int)
        /// 在做：写了几段、配了几段、送了几段，一共几段
        case working(written: Int, voiced: Int, sent: Int, parts: Int)
        case stuck
        case paused
        /// 441：送了几段、共几段；下一段等他点「接着来」
        case wait(sent: Int, parts: Int)
        case done(parts: Int)
    }

    public var line: Line {
        switch state {
        case "done": return .done(parts: parts)
        case "queued": return .queued(parts: parts)
        case "working": return .working(written: written, voiced: voiced, sent: sent, parts: parts)
        case "stuck": return .stuck
        case "paused": return .paused
        case "wait": return .wait(sent: sent, parts: parts)
        default: return picked ? .queued(parts: parts) : .none
        }
    }

    /// 能再挑：没写完的（写过的章再挑不重写）
    public var pickable: Bool { state != "done" }
    public var isDone: Bool { state == "done" }
    /// 441：下一段等他点「接着来」
    public var waits: Bool { state == "wait" }
    /// 441：最近送进听力的那一段（「重写这一段」要重写的）；一段都没送 = nil
    public var lastPart: Int? {
        if let k = partStates.lastIndex(of: "done") { return k + 1 }          // 444：挑着做的，做好的不一定是开头那几段
        return sent > 0 ? min(sent, parts) : nil
    }
}

public struct BookInfo: Codable, Equatable, Sendable, Identifiable {
    public var bid: String
    public var title: String
    /// idle / working / paused / stuck
    public var state: String
    /// 一句人话：在写第几章第几段 / 卡在哪
    public var note: String
    public var chapters: [BookChapter]
    public var skipped: [String]
    /// 441：这本已经花了约多少美元
    public var spent: Double
    /// 443：这本书平均一段多少个原文词；一段的价钱（写稿、挑毛病各一份，家族 × 档位）：一章都没勾时格子底下写「一段约 X 美元」
    public var partWords: Int
    public var partUsdByEffort: [String: [String: Double]]
    public var partReviewUsdByEffort: [String: [String: Double]]
    /// 512：1 = 老切法，2 = 按书上真正的章切的；重切过的带「老编号 → 新编号」（只列已经送过手机的段）
    public var cut: Int
    public var moves: [BookMove]

    public var id: String { bid }

    public init(bid: String, title: String, state: String = "idle", note: String = "", chapters: [BookChapter] = [], skipped: [String] = [],
                spent: Double = 0, partWords: Int = 0, partUsdByEffort: [String: [String: Double]] = [:],
                partReviewUsdByEffort: [String: [String: Double]] = [:], cut: Int = 1, moves: [BookMove] = []) {
        self.cut = cut; self.moves = moves
        self.bid = bid; self.title = title; self.state = state; self.note = note; self.chapters = chapters; self.skipped = skipped
        self.spent = spent; self.partWords = partWords; self.partUsdByEffort = partUsdByEffort; self.partReviewUsdByEffort = partReviewUsdByEffort
    }

    private enum CodingKeys: String, CodingKey {
        case bid, title, state, note, chapters, skipped, spent, cut, moves
        case partWords = "part_words"
        case partUsdByEffort = "part_usd_by_effort"
        case partReviewUsdByEffort = "part_review_usd_by_effort"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bid = try c.decode(String.self, forKey: .bid)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        state = (try? c.decodeIfPresent(String.self, forKey: .state)) ?? "idle"
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        skipped = (try? c.decodeIfPresent([String].self, forKey: .skipped)) ?? []
        spent = (try? c.decodeIfPresent(Double.self, forKey: .spent)) ?? 0
        partWords = (try? c.decodeIfPresent(Int.self, forKey: .partWords)) ?? 0
        partUsdByEffort = (try? c.decodeIfPresent([String: [String: Double]].self, forKey: .partUsdByEffort)) ?? [:]
        partReviewUsdByEffort = (try? c.decodeIfPresent([String: [String: Double]].self, forKey: .partReviewUsdByEffort)) ?? [:]
        chapters = c.contains(.chapters) ? Loose.list(c, .chapters) : []        // 坏的一章跳过，不连累整本
        cut = (try? c.decodeIfPresent(Int.self, forKey: .cut)) ?? 1
        moves = c.contains(.moves) ? Loose.list(c, .moves) : []
    }

    /// 挑了的章里：已经送完的段数 / 一共几段
    public var progress: (sent: Int, parts: Int) {
        let mine = chapters.filter { $0.picked }
        return (mine.reduce(0) { $0 + $1.sent }, mine.reduce(0) { $0 + $1.parts })
    }

    public var hasPicked: Bool { chapters.contains { $0.picked } }
    /// 441：有几章等着他点「接着来」
    public var waiting: [BookChapter] { chapters.filter { $0.waits } }
    public var allDone: Bool { hasPicked && chapters.filter { $0.picked }.allSatisfy { $0.isDone } }
}

/// 437：能选的一个模型：家族、现在是哪一版（「Sonnet 5.5」）、每百万词元进 / 出的美元（没定价是 nil）
public struct BookModel: Codable, Equatable, Sendable, Identifiable {
    public var family: String
    public var label: String
    public var inUSD: Double?
    public var outUSD: Double?
    /// 441：大管家用他的钥匙真调过一次，调得通 = true；调不通灰着，why 写原因（「钥匙用不了」）
    public var ok: Bool
    public var why: String

    public var id: String { family }

    public init(family: String, label: String, inUSD: Double? = nil, outUSD: Double? = nil, ok: Bool = true, why: String = "") {
        self.family = family; self.label = label; self.inUSD = inUSD; self.outUSD = outUSD; self.ok = ok; self.why = why
    }

    private enum CodingKeys: String, CodingKey {
        case family, label, ok, why
        case inUSD = "in", outUSD = "out"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fam = try c.decode(String.self, forKey: .family).lowercased()
        family = fam
        label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? fam.capitalized
        inUSD = try? c.decodeIfPresent(Double.self, forKey: .inUSD)
        outUSD = try? c.decodeIfPresent(Double.self, forKey: .outUSD)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        why = (try? c.decodeIfPresent(String.self, forKey: .why)) ?? ""
    }

    /// 选项上的大字：「Sonnet」
    public var name: String { family.capitalized }
}

/// 443：能选的一档：id 是 Claude Code 的 --effort（high / xhigh / max），label 是大管家起的中文名（「高」「超高」「最高」）
public struct BookEffort: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var label: String

    public init(id: String, label: String = "") {
        self.id = id.lowercased(); self.label = label
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id).lowercased()
        label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? ""
    }

    private enum CodingKeys: String, CodingKey { case id, label }
}

public struct BookStatus: Codable, Equatable, Sendable {
    public var books: [BookInfo]
    public var at: String?
    /// 437：现在能选的模型（大管家每天问一次 Anthropic 的模型列表，出新模型自己多一项）；没说 = 老大管家
    public var models: [BookModel]
    /// 437：没选过时用哪个家族（大管家说，现在是 opus）
    public var defaultModel: String
    /// 441：挑毛病的默认家族（大管家说，现在是 fable）
    public var defaultReview: String
    /// 443：能选的档位（大管家说了算，没说 = 老大管家，手机用垫底的三档）和两头的默认（高）
    public var efforts: [BookEffort]
    public var defaultEffort: String
    public var defaultReviewEffort: String
    /// 511：这个月 API 花了约多少（大管家自己记的）；没说 = nil，书架上就不写那一行
    public var api: BookMoney?
    /// 516：谁来写的开关（大管家存着的）；没说 = 老大管家，不显示开关
    public var pay: BookPay?

    public init(books: [BookInfo] = [], at: String? = nil, models: [BookModel] = [], defaultModel: String = "opus", defaultReview: String = "opus",
                efforts: [BookEffort] = [], defaultEffort: String = "high", defaultReviewEffort: String = "high", api: BookMoney? = nil,
                pay: BookPay? = nil) {
        self.api = api; self.pay = pay
        self.books = books; self.at = at; self.models = models; self.defaultModel = defaultModel; self.defaultReview = defaultReview
        self.efforts = efforts; self.defaultEffort = defaultEffort; self.defaultReviewEffort = defaultReviewEffort
    }

    private enum CodingKeys: String, CodingKey {
        case books, at, models, efforts, api, pay
        case payAt = "pay_at"
        case defaultModel = "default_model"
        case defaultReview = "default_review"
        case defaultEffort = "default_effort"
        case defaultReviewEffort = "default_review_effort"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        at = try? c.decodeIfPresent(String.self, forKey: .at)
        api = try? c.decodeIfPresent(BookMoney.self, forKey: .api)
        if let side = try? c.decodeIfPresent(BookPay.Side.self, forKey: .pay) {
            pay = BookPay(side: side, at: (try? c.decodeIfPresent(Double.self, forKey: .payAt)) ?? 0)
        }
        books = c.contains(.books) ? Loose.list(c, .books) : []
        models = c.contains(.models) ? Loose.list(c, .models) : []
        defaultModel = ((try? c.decodeIfPresent(String.self, forKey: .defaultModel)) ?? "opus").lowercased()
        // 老大管家没说有挑毛病这一头：默认 opus（它那头也不会复查），不显示 fable
        defaultReview = ((try? c.decodeIfPresent(String.self, forKey: .defaultReview)) ?? "opus").lowercased()
        efforts = c.contains(.efforts) ? Loose.list(c, .efforts) : []
        defaultEffort = ((try? c.decodeIfPresent(String.self, forKey: .defaultEffort)) ?? "high").lowercased()
        defaultReviewEffort = ((try? c.decodeIfPresent(String.self, forKey: .defaultReviewEffort)) ?? "high").lowercased()
    }

    /// 516：pay 和 pay_at 是平着的两个字段，存回手机也写成一样
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(books, forKey: .books)
        try c.encodeIfPresent(at, forKey: .at)
        try c.encode(models, forKey: .models)
        try c.encode(efforts, forKey: .efforts)
        try c.encodeIfPresent(api, forKey: .api)
        try c.encodeIfPresent(pay?.side, forKey: .pay)
        try c.encodeIfPresent(pay?.at, forKey: .payAt)
        try c.encode(defaultModel, forKey: .defaultModel)
        try c.encode(defaultReview, forKey: .defaultReview)
        try c.encode(defaultEffort, forKey: .defaultEffort)
        try c.encode(defaultReviewEffort, forKey: .defaultReviewEffort)
    }
}

/// 437：选模型这一格的规矩（不碰界面）
public enum BookModelChoice {
    /// 大管家还没说名单（老版本、还没连上）垫底：只有名字没有版本
    /// 443：Song 把 Sonnet 和 Haiku 去掉了（12-17），垫底只剩 Opus
    public static let fallback: [BookModel] = [BookModel(family: "opus", label: "Opus")]

    public static func options(_ st: BookStatus) -> [BookModel] { st.models.isEmpty ? fallback : st.models }

    /// 现在选的是哪个：存着的那个还在名单里就用它（选了就一直用，直到他再换）；不在了（那个家族下线了）用大管家说的默认，再不行第一个
    public static func resolve(saved: String?, status: BookStatus) -> String {
        let list = options(status)
        if let s = saved?.lowercased(), list.contains(where: { $0.family == s }) { return s }
        let d = status.defaultModel.lowercased()
        if list.contains(where: { $0.family == d }) { return d }
        return list.first?.family ?? "opus"
    }

    /// 441：挑毛病的现在选的是哪个：存着的那个在名单里、又用得通就用它；否则大管家说的默认（用得通的话），再不行 opus
    public static func resolveReview(saved: String?, status: BookStatus) -> String {
        let list = options(status).filter { $0.ok }
        if let s = saved?.lowercased(), list.contains(where: { $0.family == s }) { return s }
        let d = status.defaultReview.lowercased()
        if list.contains(where: { $0.family == d }) { return d }
        return list.contains(where: { $0.family == "opus" }) ? "opus" : (list.first?.family ?? "opus")
    }

    /// 「Sonnet 5.5」；名单里没有的家族写家族名
    public static func label(_ family: String, in st: BookStatus) -> String {
        options(st).first { $0.family == family.lowercased() }?.label ?? family.capitalized
    }
}

/// 443：选档位（高 / 超高 / 最高）的规矩（不碰界面）
public enum BookEffortChoice {
    /// 大管家没说能选哪几档（老版本、还没连上）垫底：三档
    public static let fallback: [BookEffort] = [BookEffort(id: "high", label: "高"), BookEffort(id: "xhigh", label: "超高"), BookEffort(id: "max", label: "最高")]

    public static func options(_ st: BookStatus) -> [BookEffort] { st.efforts.isEmpty ? fallback : st.efforts }

    /// 现在选的写稿档位：存着的那档还在名单里就用它（选了就一直用，直到他再换）；不在了用大管家说的默认，再不行第一档
    public static func resolve(saved: String?, status: BookStatus) -> String {
        pick(saved, status.defaultEffort, options(status))
    }

    /// 挑毛病的档位，规矩一样
    public static func resolveReview(saved: String?, status: BookStatus) -> String {
        pick(saved, status.defaultReviewEffort, options(status))
    }

    private static func pick(_ saved: String?, _ dflt: String, _ list: [BookEffort]) -> String {
        if let s = saved?.lowercased(), list.contains(where: { $0.id == s }) { return s }
        let d = dflt.lowercased()
        if list.contains(where: { $0.id == d }) { return d }
        return list.first(where: { $0.id == "high" })?.id ?? list.first?.id ?? "high"
    }

    /// 档位的中文名（大管家给的名优先；不认识的档写它自己的 id）
    public static func zhName(_ id: String, in st: BookStatus) -> String {
        if let l = options(st).first(where: { $0.id == id.lowercased() })?.label, !l.isEmpty { return l }
        return fallback.first(where: { $0.id == id.lowercased() })?.label ?? id
    }

    /// 稿子上的署名大管家是写中文括号给的（「Opus 5.5（最高）」）；手机是英文时改成「Opus 5.5 (Max)」
    public static func localize(_ name: String, zh: Bool) -> String {
        if zh { return name }
        var out = name
        for (a, b) in [("（超高）", " (X-High)"), ("（最高）", " (Max)"), ("（高）", " (High)")] { out = out.replacingOccurrences(of: a, with: b) }
        return out
    }
}

/// 回信里 `book` 那一块（stage = "book"）
public struct BookReply: Codable, Equatable, Sendable {
    public var op: String
    public var bid: String?
    /// 办不成的原因：locked（加了锁）/ unreadable（读不出来）/ unknown（大管家那头没有这本书了）/ model（挑的模型现在用不了）/ failed
    public var why: String?
    /// 441：接着来动了哪几章
    public var moved: [Int]?
    public var queued: [Int]?
    public var already: [Int]?
    /// 437：已经在写的章换不了模型（写到一半不换），这几章还用原来的
    public var kept: [Int]?
    public var status: BookStatus?

    public init(op: String, bid: String? = nil, why: String? = nil, queued: [Int]? = nil, already: [Int]? = nil, kept: [Int]? = nil,
                status: BookStatus? = nil, moved: [Int]? = nil) {
        self.op = op; self.bid = bid; self.why = why; self.queued = queued; self.already = already; self.kept = kept; self.status = status
        self.moved = moved
    }
}

// ================================================================ 听力里一本书一个组：每一段信上带的标
public struct BookTag: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var chapter: Int
    public var chapterTitle: String
    public var part: Int
    public var parts: Int
    /// 437：这一段是哪个模型写的（「Sonnet 5.5」）；老稿子没有
    public var by: String?
    /// 441：这一段是哪个模型查过的（「Fable 5.2」）；没查（老稿子、复查关着、查不通）没有
    public var checked: String?
    /// 508：重写到第几回（大管家在信里带的）；头一稿没有
    public var redo: Int?
    /// 512：这一段用的是哪套编号（2 = 按真正的章；没有 = 老的），和书上自己的章号、哪一部
    public var cut: Int?
    public var no: String?
    public var group: String?

    public var version: Int { cut ?? 1 }

    /// 稿子上那一小行：「Opus 5.5 写 · Fable 5.2 查」；只有写的人就是「Sonnet 5.5 写的」（文字由界面按语言拼，这里只给两个名字）
    public var writers: (by: String, checked: String)? {
        guard let by, !by.isEmpty else { return nil }
        return (by, checked ?? "")
    }

    public init(id: String, title: String, chapter: Int, chapterTitle: String = "", part: Int, parts: Int, by: String? = nil, checked: String? = nil,
                redo: Int? = nil, cut: Int? = nil, no: String? = nil, group: String? = nil) {
        self.cut = cut; self.no = no; self.group = group
        self.id = id; self.title = title; self.chapter = chapter; self.chapterTitle = chapterTitle; self.part = part; self.parts = parts
        self.by = by; self.checked = checked; self.redo = redo
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, chapter, part, parts, by, checked, redo, cut, no, group
        case chapterTitle = "chapter_title"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        chapter = (try? c.decodeIfPresent(Int.self, forKey: .chapter)) ?? 0
        chapterTitle = (try? c.decodeIfPresent(String.self, forKey: .chapterTitle)) ?? ""
        part = (try? c.decodeIfPresent(Int.self, forKey: .part)) ?? 1
        parts = (try? c.decodeIfPresent(Int.self, forKey: .parts)) ?? 1
        let b = (try? c.decodeIfPresent(String.self, forKey: .by)) ?? ""
        by = b.isEmpty ? nil : b
        let k = (try? c.decodeIfPresent(String.self, forKey: .checked)) ?? ""
        checked = k.isEmpty ? nil : k
        redo = try? c.decodeIfPresent(Int.self, forKey: .redo)
        cut = try? c.decodeIfPresent(Int.self, forKey: .cut)
        let num = (try? c.decodeIfPresent(String.self, forKey: .no)) ?? (try? c.decodeIfPresent(Int.self, forKey: .no)).map { String($0) } ?? ""
        no = num.isEmpty ? nil : num
        let g = (try? c.decodeIfPresent(String.self, forKey: .group)) ?? ""
        group = g.isEmpty ? nil : g
    }

    /// 听力里这本书当「一天」用的钥匙（循环亮不亮、放完接着放谁都按它）
    public var groupKey: String { "book:" + id }

    public func encoded() -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return (try? String(data: e.encode(self), encoding: .utf8)) ?? ""
    }

    public static func decode(_ s: String) -> BookTag? {
        guard !s.isEmpty else { return nil }
        memoLock.lock()
        defer { memoLock.unlock() }
        if let t = memo[s] { return t }
        let t = s.data(using: .utf8).flatMap { try? JSONDecoder().decode(BookTag.self, from: $0) }
        if memo.count >= 2000 { memo.removeAll() }
        memo[s] = .some(t)
        return t
    }

    /// 922：解过的记着。听力页画一回，每一段的标要解好几遍
    nonisolated(unsafe) private static var memo: [String: BookTag?] = [:]
    private static let memoLock = NSLock()
}

/// 一本书在听力里的一组：书名，段（照章、段的顺序）
public struct BookShelfGroup<ID: Hashable>: Equatable {
    public var book: String
    public var title: String
    public var ids: [ID]
    /// 这组里最新一段到的时间：组按它排，新的在上面
    public var latest: Date
    public var key: String { "book:" + book }
}

public enum BookGroups {
    /// 听力里的笔记分成两样：不是书的（照旧按天分），书的（一本一组）。items 是（id，到的时间，书的标）
    public static func split<ID: Hashable>(_ items: [(id: ID, at: Date, tag: BookTag?)]) -> (plain: [(id: ID, at: Date)], books: [BookShelfGroup<ID>]) {
        var plain: [(id: ID, at: Date)] = []
        var order: [String] = []
        var by: [String: [(id: ID, at: Date, tag: BookTag)]] = [:]
        for it in items {
            if let t = it.tag {
                if by[t.id] == nil { order.append(t.id) }
                by[t.id, default: []].append((it.id, it.at, t))
            } else {
                plain.append((it.id, it.at))
            }
        }
        var groups: [BookShelfGroup<ID>] = []
        for key in order {
            let rows = by[key] ?? []
            let sorted = rows.enumerated().sorted { a, b in
                let x = a.element.tag, y = b.element.tag
                if x.chapter != y.chapter { return x.chapter < y.chapter }
                if x.part != y.part { return x.part < y.part }
                return a.offset < b.offset
            }.map { $0.element }
            groups.append(BookShelfGroup(book: key, title: sorted.first?.tag.title ?? "", ids: sorted.map { $0.id },
                                         latest: rows.map { $0.at }.max() ?? Date.distantPast))
        }
        groups.sort { $0.latest > $1.latest }
        return (plain, groups)
    }
}

// ================================================================ 挑章时顺带写一句要花多少
public enum BookCost {
    /// 大管家那头算价钱的口径（428 起 Opus：一百万词元进 4 美元、出 20 美元，思考的词元也按出算；437 起各家族各一组价，
    /// 大管家在名单里给）。每段：写法词表加指令约 6400 词元进，约 2700 词元出，思考约 4000 词元。
    /// 平时用大管家给的价，这个只在它没给时垫底
    public static func estimate(words: Int, parts: Int) -> Double {
        estimate(words: words, parts: parts, priceIn: 4.0, priceOut: 20.0)
    }

    static func estimate(words: Int, parts: Int, priceIn: Double, priceOut: Double) -> Double {
        let tin = Double(words) * 1.4 + Double(parts) * 6400
        let tout = Double(parts) * (2700 + 4000)
        return (tin * priceIn + tout * priceOut) / 1_000_000
    }

    /// 垫底的家族价（每百万词元进 / 出）：照 Anthropic 价格页（437）。名单里没有的家族没有价 = nil
    static let rates: [String: (Double, Double)] = ["opus": (4.0, 20.0), "sonnet": (2.0, 10.0), "haiku": (0.10, 0.50)]

    /// 441：这一章换成「这个写稿的 + 这个挑毛病的」一共要多少：写稿那头 + 挑毛病那头；老大管家没有挑毛病这一头（reviewUsdBy 空）= 只算写稿；
    /// 挑毛病的没价（新家族还没定价）= nil
    public static func usd(_ ch: BookChapter, model: String, review: String, prices: [BookModel] = []) -> Double? {
        guard let w = usd(ch, model: model, prices: prices) else { return nil }
        if ch.reviewUsdBy.isEmpty { return w }
        guard let r = ch.reviewUsdBy[review.lowercased()] else { return nil }
        return w + r
    }

    /// 这一章换成这个家族要多少（只算写稿那头）：大管家给的 usdBy 优先；老大管家只给 usd（Opus 价）；再不行按垫底价算；没价就是 nil
    public static func usd(_ ch: BookChapter, model: String, prices: [BookModel] = []) -> Double? {
        let m = model.lowercased()
        if let v = ch.usdBy[m] { return v }
        if m == "opus", ch.usd > 0, ch.usdBy.isEmpty { return ch.usd }
        var r: (Double, Double)? = rates[m]
        if let p = prices.first(where: { $0.family == m }), let i = p.inUSD, let o = p.outUSD { r = (i, o) }
        guard let rr = r else { return nil }
        return estimate(words: ch.words, parts: ch.parts, priceIn: rr.0, priceOut: rr.1)
    }

    /// 443：这一章换成「这个家族 × 这一档」写稿要多少：大管家给的 usdByEffort 优先；没有（老大管家）就是原来的价（不分档）
    public static func usd(_ ch: BookChapter, model: String, effort: String, prices: [BookModel] = []) -> Double? {
        if let v = ch.usdByEffort[model.lowercased()]?[effort.lowercased()] { return v }
        return usd(ch, model: model, prices: prices)
    }

    /// 443：写稿 + 挑毛病，各自的家族和档位
    public static func usd(_ ch: BookChapter, model: String, effort: String, review: String, reviewEffort: String, prices: [BookModel] = []) -> Double? {
        guard let w = usd(ch, model: model, effort: effort, prices: prices) else { return nil }
        if ch.reviewUsdBy.isEmpty && ch.reviewUsdByEffort.isEmpty { return w }
        if let r = ch.reviewUsdByEffort[review.lowercased()]?[reviewEffort.lowercased()] { return w + r }
        guard let r = ch.reviewUsdBy[review.lowercased()] else { return nil }
        return w + r
    }

    /// 443：一章都没勾时格子底下写的：这本书一段的平均价（写稿 + 挑毛病）。大管家没给（老版本、书太短算不出）= nil，界面写「—」
    public static func partUSD(_ book: BookInfo, model: String, effort: String, review: String, reviewEffort: String) -> Double? {
        guard let w = book.partUsdByEffort[model.lowercased()]?[effort.lowercased()] else { return nil }
        if book.partReviewUsdByEffort.isEmpty { return w }
        guard let r = book.partReviewUsdByEffort[review.lowercased()]?[reviewEffort.lowercased()] else { return nil }
        return w + r
    }

    public struct Sum: Equatable, Sendable {
        public var chapters: Int
        public var parts: Int
        public var usd: Double
        /// 听完大约几分钟（一段 6 到 8 分钟，取 7）
        public var minutes: Int
        /// 437：每一章都有价；挑的模型没定价就是 false，界面不写数
        public var priced: Bool = true
    }

    /// 挑的这几章用这个模型写、这个模型挑毛病：还没写完的才算钱（441：review 空 = 只算写稿那头，老行为）
    public static func sum(_ chosen: [BookChapter], model: String = "opus", review: String = "", prices: [BookModel] = [],
                           effort: String = "", reviewEffort: String = "", partPicks: [Int: Set<Int>] = [:]) -> Sum {
        let todo = chosen.filter { $0.pickable }
        /// 444：这一章只挑了某几段就只算那几段（476：一段 = 整章价 ÷ 这一章的段数）
        func count(_ ch: BookChapter) -> Int {
            if let p = partPicks[ch.n], !p.isEmpty { return p.count }
            return max(0, ch.parts - ch.sent)
        }
        let parts = todo.reduce(0) { $0 + count($1) }
        var usd = 0.0
        var priced = true
        for ch in todo {
            let v: Double?
            if effort.isEmpty {
                v = review.isEmpty ? Self.usd(ch, model: model, prices: prices) : Self.usd(ch, model: model, review: review, prices: prices)
            } else if review.isEmpty {
                v = Self.usd(ch, model: model, effort: effort, prices: prices)
            } else {
                v = Self.usd(ch, model: model, effort: effort, review: review, reviewEffort: reviewEffort.isEmpty ? effort : reviewEffort, prices: prices)
            }
            if let v {
                let all = max(1, ch.parts)
                usd += partPicks[ch.n].map { $0.isEmpty ? v : v * Double($0.count) / Double(all) } ?? v
            } else { priced = false }
        }
        return Sum(chapters: todo.count, parts: parts, usd: usd, minutes: parts * 7, priced: priced)
    }

    /// 476：摘了 ✓ 要重做的段也算进「开写」：一段 = 整章价 ÷ 段数
    public static func adding(redo: [Int: Set<Int>], to sum: Sum, chapters: [BookChapter], chosen: Set<Int>, model: String, review: String,
                              prices: [BookModel] = [], effort: String, reviewEffort: String) -> Sum {
        var out = sum
        for ch in chapters {
            guard let set = redo[ch.n], !set.isEmpty else { continue }
            if !(chosen.contains(ch.n) && ch.pickable) { out.chapters += 1 }
            out.parts += set.count
            if let v = usd(ch, model: model, effort: effort, review: review, reviewEffort: reviewEffort, prices: prices) {
                out.usd += v * Double(set.count) / Double(max(1, ch.parts))
            } else { out.priced = false }
        }
        out.minutes = out.parts * 7
        return out
    }

    /// 441：一段（写稿 + 复查）大约多少美元：整章的价除以段数
    public static func perPart(_ ch: BookChapter, model: String, review: String, prices: [BookModel] = []) -> Double? {
        guard let v = usd(ch, model: model, review: review, prices: prices) else { return nil }
        return v / Double(max(1, ch.parts))
    }

    /// 「约 0.35 美元」：不到一分钱写「不到 0.01」；一位小数不够就两位
    public static func dollars(_ usd: Double) -> String {
        if usd < 0.005 { return "0.01" }
        if usd >= 10 { return String(format: "%.0f", usd) }
        return String(format: "%.2f", usd)
    }
}

// ================================================================ 手机这头：一次上传走到哪了
public struct BookUpload: Codable, Equatable, Sendable, Identifiable {
    public enum Step: String, Codable, Sendable { case reading, sending, waiting, opened, failed }

    /// 寄出去那封 open 信的 id
    public var id: String
    public var name: String
    /// 手机里留的那份（Application Support/Books/ 下的文件名）：大管家那头把书清掉了，不用他再选一遍文件
    public var file: String
    public var step: Step
    public var bid: String?
    public var error: String?
    public var locked: Bool
    public var at: Date
    /// PDF 读到第几页 / 共几页（认字也算）
    public var page: Int
    public var pages: Int

    public init(id: String, name: String, file: String, step: Step = .reading, bid: String? = nil, error: String? = nil, locked: Bool = false,
                at: Date = Date(), page: Int = 0, pages: Int = 0) {
        self.id = id; self.name = name; self.file = file; self.step = step; self.bid = bid; self.error = error; self.locked = locked
        self.at = at; self.page = page; self.pages = pages
    }

    /// 回信来了：开成了记下 bid；开不成记原因
    public mutating func apply(ok: Bool, reply: BookReply?, error: String?) {
        if ok, let bid = reply?.bid {
            self.bid = bid
            step = .opened
            self.error = nil
        } else {
            step = .failed
            locked = reply?.why == "locked"
            self.error = (error ?? "").isEmpty ? "大管家没读出这个文件" : error
        }
    }

    /// 信在信箱里等了这么久还没回话：当没回（它可能关着机，信不会丢，开机就办），界面写「大管家不在线」
    public static let quiet: TimeInterval = 120

    public func isQuiet(now: Date) -> Bool { step == .waiting && now.timeIntervalSince(at) > BookUpload.quiet }
}
