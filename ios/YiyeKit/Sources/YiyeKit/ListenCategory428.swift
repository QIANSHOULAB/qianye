import Foundation

// 428：听力分类（Song 12-16 15:04：「听力多个分类新闻，和书。点出不会出现新闻」）。
// 听力顶上一排分类：新闻（每天的简讯、114 分享进来的文章简写，按天分组）、书（简写资料，一本一组）。以后加类往 `all` 里加一行。
// 连播、自动下一条只在同一类里走：听书放完一段接这本书的下一段，到这本书写好的最后一段就停，不跳去别的书、不跳去新闻；
// 听新闻不进书。记住上次停在哪一类、哪一条，下次打开回到那里。规则都在这儿（纯算，能单测），界面在 ListenViews。
// 432：第三类「陪聊」：大管家在掌机上用英语陪他打游戏，关了游戏把这局聊过的整理成两三分钟的听力送来（文件夹「陪聊」），按天分组，不混进新闻。

public struct ListenCategory: Hashable, Sendable, Identifiable {
    public let id: String
    public let titleKey: String       // Localizable 的钥匙
    public let emptyKey: String       // 这类里一条都没有时的话

    public static let news = ListenCategory(id: "news", titleKey: "listen.cat.news", emptyKey: "listen.empty.news")
    public static let book = ListenCategory(id: "book", titleKey: "listen.cat.book", emptyKey: "listen.empty.book")
    /// 432：游戏陪聊的整理（大管家送来时 folder 是「陪聊」）
    public static let chat = ListenCategory(id: "chat", titleKey: "listen.cat.chat", emptyKey: "listen.empty.chat")
    /// 432：陪聊整理送来时的文件夹名（大管家 handheld/peiliao.py 的 FOLDER）
    public static let chatFolder = "陪聊"
    /// 顶上那一排，从左到右
    public static let all: [ListenCategory] = [.news, .book, .chat]

    /// 一条听力稿属于哪一类：带书的标（Note.book）是书，别的都是新闻
    public static func of(bookTag: String) -> ListenCategory { of(bookTag: bookTag, folder: nil) }

    /// 432：带书的标是书；放在「陪聊」文件夹里的是陪聊；别的都是新闻
    public static func of(bookTag: String, folder: String?) -> ListenCategory {
        if !bookTag.isEmpty { return .book }
        if let f = folder?.trimmingCharacters(in: .whitespaces), f == chatFolder { return .chat }
        return .news
    }

    /// 存下来的名字 -> 类（不认识的 = nil，比如以后删了一类）
    public static func named(_ raw: String?) -> ListenCategory? { all.first { $0.id == raw } }
}

public enum ListenCategories {
    /// 打开听力停在哪一类：从某一篇进来的（写字页的小耳机）停在那一篇的类；
    /// 否则上次停的那类（里面还有东西）；再不然第一个有东西的类；全空也给第一类
    public static func opening(start: ListenCategory?, saved: String?, counts: [String: Int]) -> ListenCategory {
        if let start { return start }
        if let s = ListenCategory.named(saved), (counts[s.id] ?? 0) > 0 { return s }
        return ListenCategory.all.first { (counts[$0.id] ?? 0) > 0 } ?? ListenCategory.all[0]
    }

    /// 回到上次停的那一条：它还在这一类的列表里才算（听完进废纸篓、被删了就不回了）
    public static func resume(saved: String?, in ids: [String]) -> String? {
        guard let saved, !saved.isEmpty, ids.contains(saved) else { return nil }
        return saved
    }

    /// 每一类各记一条：把 category 这类上次停的那条换成 note，别的类的不动
    public static func remember(_ note: String, in category: ListenCategory, into memory: [String: String]) -> [String: String] {
        var m = memory
        m[category.id] = note
        return m
    }
}

public enum ListenScope {
    /// 从第 i 篇开始放，队里是哪几篇（dayOf 是列表里每篇所在的组：一天，或者一本书）：
    /// bookOnly（听书、🔁 关着）= 只这一本书的各段，放到最后一段就停；别的（新闻，或者听书开着 🔁）= 整个列表，🔁 自己挑亮着的组
    public static func indices(dayOf: [String], from i: Int, bookOnly: Bool) -> [Int] {
        guard dayOf.indices.contains(i) else { return [] }
        guard bookOnly else { return Array(dayOf.indices) }
        return dayOf.indices.filter { dayOf[$0] == dayOf[i] }
    }
}
