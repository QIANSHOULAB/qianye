import Foundation

// 508（Song 12-23 14:16：「按书分类，某本点开就全是这本的，顺序也要对。重配的自动到正确的位置」）：听力「书」拆成两层，
// 先是书架（一本一行），点开一本只有这一本（照章、段从前往后）。这里是不碰界面的规则：书架怎么排、停在哪段、
// 打开听力直接进哪本、重配的段顶掉旧的时哪些东西跟着换、正在放的那本书的队怎么排。界面在 ListenBookViews。

/// 一本书听到哪：上次放的那段、什么时候、那段放完以后队里没有下一段了（ended）。手机上存着，一本一份
public struct BookPlace: Codable, Equatable, Sendable {
    public var note: String
    public var at: Date
    public var ended: Bool

    public init(note: String, at: Date, ended: Bool = false) { self.note = note; self.at = at; self.ended = ended }

    private enum CodingKeys: String, CodingKey { case note, at, ended }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        note = try c.decode(String.self, forKey: .note)
        at = (try? c.decodeIfPresent(Date.self, forKey: .at)) ?? .distantPast
        ended = (try? c.decodeIfPresent(Bool.self, forKey: .ended)) ?? false
    }
}

/// 听力里的一段：哪条笔记、什么时候到的、书的标、第一次听完的时间
public struct BookPart<ID: Hashable>: Equatable {
    public var id: ID
    public var at: Date
    public var tag: BookTag
    public var heard: Date?
    public init(id: ID, at: Date, tag: BookTag, heard: Date? = nil) { self.id = id; self.at = at; self.tag = tag; self.heard = heard }

    /// 重配的、还没听过：前面一个冷色小点
    public var fresh: Bool { heard == nil && (tag.redo ?? 0) > 0 }
}

/// 一章：章号、章名（只写一回，当小标题）、这一章到了的段
public struct ListenChapter<ID: Hashable>: Equatable {
    public var number: Int
    public var title: String
    public var parts: [BookPart<ID>]

    /// 510：小标题照编号最新的那一段写（章号、哪一部、用的哪套编号）
    private var newest: BookTag? { parts.map(\.tag).max { $0.version < $1.version } }
    public var cut: Int { newest?.version ?? 1 }
    public var no: String { newest?.no ?? "" }
    public var group: String { newest?.group ?? "" }
    public var heading: String { (cut >= 2 ? newest?.chapterTitle : title) ?? title }
}

/// 一本书
public struct ListenBook<ID: Hashable>: Equatable {
    public var id: String
    public var title: String
    public var chapters: [ListenChapter<ID>]
    /// 书架上排先后用：最近一次听它、最近来了新段，哪个晚算哪个
    public var latest: Date

    public var key: String { "book:" + id }
    public var parts: [BookPart<ID>] { chapters.flatMap(\.parts) }
    public var ids: [ID] { parts.map(\.id) }
}

public enum ListenBooks {
    /// 书架：一本一份，里面照章、段排；刚听过的、刚来新段的排前面
    public static func shelf<ID: Hashable>(_ parts: [BookPart<ID>], places: [String: BookPlace]) -> [ListenBook<ID>] {
        let byID = Dictionary(parts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // 先后照 427 的老规则（先章后段），这里只按章再分一层
        let groups = BookGroups.split(parts.map { (id: $0.id, at: $0.at, tag: Optional($0.tag)) }).books
        let books = groups.map { g -> ListenBook<ID> in
            var chapters: [ListenChapter<ID>] = []
            for p in g.ids.compactMap({ byID[$0] }) {
                if let last = chapters.last, last.number == p.tag.chapter {
                    chapters[chapters.count - 1].parts.append(p)
                    if last.title.isEmpty { chapters[chapters.count - 1].title = p.tag.chapterTitle }
                } else {
                    chapters.append(ListenChapter(number: p.tag.chapter, title: p.tag.chapterTitle, parts: [p]))
                }
            }
            let heard = chapters.flatMap(\.parts).compactMap(\.heard).max() ?? .distantPast
            return ListenBook(id: g.book, title: g.title, chapters: chapters, latest: max(g.latest, heard, places[g.book]?.at ?? .distantPast))
        }
        return books.enumerated().sorted { a, b in
            a.element.latest != b.element.latest ? a.element.latest > b.element.latest : a.offset < b.offset
        }.map(\.element)
    }

    /// 一本书停在哪段：上次放的那段；放完了、后头又来了新的，停在后头那段；没放过，停在第一段没听的；全听过就是第一段。
    /// inherited：508 以前全部书只记一条，正好在这本里就接着用
    public static func resume<ID: Hashable>(_ book: ListenBook<ID>, place: BookPlace?, inherited: String? = nil, name: (ID) -> String) -> ID? {
        let parts = book.parts
        if let saved = place?.note ?? inherited, let i = parts.firstIndex(where: { name($0.id) == saved }) {
            if place?.ended == true, i + 1 < parts.count { return parts[i + 1].id }
            return parts[i].id
        }
        return (parts.first { $0.heard == nil } ?? parts.first)?.id
    }

    /// 打开听力直接进哪本：指名的那本 > 从某一段进来的，那段所在的书 > 上次听的那本。都没有就是书架（nil）
    public static func opening(asked: String?, start: String?, books: [String], places: [String: BookPlace]) -> String? {
        if let asked, books.contains(asked) { return asked }
        if let start, books.contains(start) { return start }
        return books.filter { places[$0] != nil }.max { places[$0]!.at < places[$1]!.at }
    }

    /// 同一本书的同一段（重写、补寄的都是新编号）。510：两边用的同一套章节编号才算，编号没换完之前不拿「同一章同一段」扔旧稿
    public static func sameSpot(_ a: BookTag, _ b: BookTag) -> Bool { a.id == b.id && a.version == b.version && a.chapter == b.chapter && a.part == b.part }

    /// 同一个位置上两份稿，a 是不是比 b 新（b 该让位）：重写的回数多的新；一样多看哪封寄得晚
    public static func newer(_ a: BookTag, at aAt: Date, than b: BookTag, at bAt: Date) -> Bool {
        (a.redo ?? 0) != (b.redo ?? 0) ? (a.redo ?? 0) > (b.redo ?? 0) : aAt > bAt
    }

    /// 新的一段顶掉旧的：补寄的是同一份稿（重写到第几回一样），听过没听过跟着旧的走；重写的当没听过
    public static func heard(new: BookTag, old: BookTag, oldHeard: Date?) -> Date? {
        (new.redo ?? 0) == (old.redo ?? 0) ? oldHeard : nil
    }

    /// 顶掉以后，「上次停在这段」跟着换成新的那条
    public static func moved(_ places: [String: BookPlace], from old: Set<String>, to new: String) -> [String: BookPlace] {
        places.mapValues { p in
            var q = p
            if old.contains(p.note) { q.note = new }
            return q
        }
    }

    public static func moved(_ last: [String: String], from old: Set<String>, to new: String) -> [String: String] {
        last.mapValues { old.contains($0) ? new : $0 }
    }

    /// 正在放的那本书的队：照章、段；正在放的那段刚被顶掉（successor 是换上来的那条），它先占着那个位置，放完就轮到下一段
    public static func queue<ID: Hashable>(_ ids: [ID], playing: ID, successor: ID?) -> [ID] {
        guard !ids.contains(playing), let successor else { return ids }
        return ids.map { $0 == successor ? playing : $0 }
    }

    /// 存、读「听到哪」
    public static func encode(_ places: [String: BookPlace]) -> Data { (try? JSONEncoder().encode(places)) ?? Data() }
    public static func decode(_ data: Data?) -> [String: BookPlace] {
        data.flatMap { try? JSONDecoder().decode([String: BookPlace].self, from: $0) } ?? [:]
    }
}

extension BookName {
    /// 顶栏、书架上写的短名：冒号前面那截（「The Elephant in the Brain: Hidden Motives…」→「The Elephant in the Brain」）
    public static func short(_ title: String) -> String {
        let s = clean(title)
        guard let r = s.range(of: #"\s*(:\s|：)"#, options: .regularExpression), r.lowerBound > s.startIndex else { return s }
        return String(s[..<r.lowerBound])
    }

    /// 一架书的短名：两本短名撞了，就都写全名
    public static func shorts(_ titles: [String]) -> [String] {
        let s = titles.map(short)
        return s.indices.map { i in s.filter { $0 == s[i] }.count > 1 ? clean(titles[i]) : s[i] }
    }

    /// 章的小标题后面那截：章名跟书名一样（封面、扉页那章）就不写
    public static func chapter(_ name: String, book: String) -> String {
        let n = clean(name)
        return n == clean(book) || n == short(book) ? "" : n
    }
}
