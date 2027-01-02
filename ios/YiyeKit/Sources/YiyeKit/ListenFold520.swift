import Foundation

// 520（Song 01-02 10:12「每一章都可以折叠，不然太长了不好找」）：听力「书」点开一本那一页，每一章能折起来。
// 这里是不碰界面的规则：一打开摊开哪章、列表从上到下有哪几行、连选按什么先后、放到哪章摊开哪章。章用章号认。
// 界面在 app 的 UI/ListenBookViews（BookPage）；开着哪几章只活在那一页里，不记。
public enum ListenFold {
    /// 这一段在哪章（不是这本书里的：nil）
    public static func chapter<ID: Hashable>(of id: ID?, in book: ListenBook<ID>) -> Int? {
        guard let id else { return nil }
        return book.chapters.first { $0.parts.contains { $0.id == id } }?.number
    }

    /// 一打开：只摊开停着的那段所在的章
    public static func initial<ID: Hashable>(_ book: ListenBook<ID>, resume: ID?) -> Set<Int> {
        chapter(of: resume, in: book).map { [$0] } ?? []
    }

    /// 点章名：摊开或折起，别的章不动
    public static func toggle(_ chapter: Int, in open: Set<Int>) -> Set<Int> { open.symmetricDifference([chapter]) }

    /// 列表从上到下每一行是谁：章名那行 = nil；折着的章只有章名一行，摊开的后面跟着它的段
    public static func rows<ID: Hashable>(_ book: ListenBook<ID>, open: Set<Int>) -> [ID?] {
        book.chapters.flatMap { c -> [ID?] in [nil] + (open.contains(c.number) ? c.parts.map { Optional($0.id) } : []) }
    }

    /// 长按连选、左边划选按的先后：只有看得见的段（折着的章里的不算）
    public static func order<ID>(_ rows: [ID?]) -> [ID] { rows.compactMap { $0 } }

    /// 放到哪：换到另一章，那章摊开，别的章不动。同一章里换段、没在放这本书（playing = nil）：什么都不动
    /// （他亲手把正在放的章折起来了，别又撑开）。last = 上回放着（还没放过就是停着）的那章
    public static func follow(open: Set<Int>, last: Int?, playing: Int?) -> (open: Set<Int>, last: Int?) {
        guard let playing, playing != last else { return (open, last) }
        return (open.union([playing]), playing)
    }
}
