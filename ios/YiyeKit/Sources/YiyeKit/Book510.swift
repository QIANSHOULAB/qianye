import Foundation

// 510（Song 12-23 15:53）：书按书上真正的章显示，手机里现有的段照大管家给的表换编号；这个月 API 花了多少。
// 不碰界面。接口见 ios/docs/大管家接口.md 的 v3.50。

/// 一处老编号 / 新编号：第几章（大管家清单里的序号）第几段
public struct BookSpot: Codable, Equatable, Hashable, Sendable {
    public var n: Int
    public var k: Int
    public init(n: Int, k: Int) { self.n = n; self.k = k }
}

/// 重新切过的书：这一段从哪挪到哪
public struct BookMove: Codable, Equatable, Sendable {
    public var from: BookSpot
    public var to: BookSpot
    public init(from: BookSpot, to: BookSpot) { self.from = from; self.to = to }
}

public enum BookRenumber {
    /// 这一段的标该换成什么；nil = 不动（已经是新编号、这本没重切、表里没有、要挪去的章大管家没给）。
    /// 只照老编号查表、换过的记 cut 2，所以换两回、换到一半再换，结果都一样；两段互换也不打架
    public static func renumbered(_ tag: BookTag, books: [BookInfo]) -> BookTag? {
        guard tag.version < 2, let book = books.first(where: { $0.bid == tag.id }), book.cut >= 2 else { return nil }
        let from = BookSpot(n: tag.chapter, k: tag.part)
        guard let to = book.moves.first(where: { $0.from == from })?.to,
              let ch = book.chapters.first(where: { $0.n == to.n }) else { return nil }
        var new = tag
        new.cut = 2
        new.chapter = to.n
        new.part = to.k
        new.parts = ch.parts
        new.chapterTitle = ch.title
        new.no = ch.no.isEmpty ? nil : ch.no
        new.group = ch.group.isEmpty ? nil : ch.group
        return new
    }

    /// 一串章里，哪几章上面要写「哪一部」那行小字：这一部的头一章
    public static func groupStarts(_ groups: [String]) -> [Bool] {
        groups.indices.map { i in !groups[i].isEmpty && (i == 0 || groups[i - 1] != groups[i]) }
    }
}

/// `status` 带的 `api`：大管家自己记的这个月用了多少美元
public struct BookMoney: Codable, Equatable, Sendable {
    /// "2026-12"
    public var month: String
    public var usd: Double
    public var cap: Double
    public var since: String?

    public init(month: String, usd: Double, cap: Double, since: String? = nil) {
        self.month = month; self.usd = usd; self.cap = cap; self.since = since
    }

    /// 大管家那头按北京时间记月
    public static func month(of date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600) ?? .current
        let c = cal.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    /// 存着的是上个月的数就不写「这个月」
    public func isThisMonth(now: Date) -> Bool { month == BookMoney.month(of: now) }
    /// 过八成了
    public var near: Bool { cap > 0 && usd > cap * 0.8 }
    public var usedText: String { "$" + String(Int(usd.rounded())) }
    public var capText: String { "$" + String(Int(cap.rounded())) }
    public static let console = "https://platform.claude.com/settings/billing"
}
