import Foundation

// 507：几本书各走各的（不碰界面，有单测）。
// 回信两种：开一本书的回信（op = "open"）只认它带的那几本 —— 老大管家只带新传的这一本 —— 更新这几本，别的书原样留着，
// 也不拿它去清手机上留的原文件；别的回信带的是整架书，照整架换。
// 勾的章、段、要重做的段按书各存一份（bid → BookPicks），进出别的书不清，关掉 app 再开也在；点了「开写」、扔掉那本才清。

public enum BookShelf507 {
    /// 一台大管家回了信：它的书架变成什么样
    public static func books(after incoming: [BookInfo], had: [BookInfo], op: String) -> [BookInfo] {
        guard !isWhole(op) else { return incoming }
        var out = had
        for b in incoming {
            if let i = out.firstIndex(where: { $0.bid == b.bid }) { out[i] = b } else { out.append(b) }
        }
        return out
    }

    /// 这封回信带的是不是整架书（不是的话不能拿它清手机上的东西）
    public static func isWhole(_ op: String) -> Bool { op != "open" }
}

extension BookChapter {
    /// 第 k 段是不是做好了（老大管家没给每段状态：前 sent 段算做好）
    public func partDone(_ k: Int) -> Bool {
        partStates.indices.contains(k - 1) ? partStates[k - 1] == "done" : k <= sent
    }
}

/// 一本书里勾着、还没点「开写」的东西
public struct BookPicks: Codable, Equatable, Sendable {
    /// 勾的章
    public var chosen: Set<Int>
    /// 444：章里挑了做哪几段（章号 → 段号）；没挑某几段的章不在里面
    public var parts: [Int: Set<Int>]
    /// 476：摘了 ✓ 的做好的段（章号 → 段号）：走「开写」，只重做这几段
    public var redo: [Int: Set<Int>]

    public init(chosen: Set<Int> = [], parts: [Int: Set<Int>] = [:], redo: [Int: Set<Int>] = [:]) {
        self.chosen = chosen; self.parts = parts; self.redo = redo
    }

    public var isEmpty: Bool { chosen.isEmpty && parts.isEmpty && redo.isEmpty }

    public mutating func toggle(_ n: Int) {
        if chosen.contains(n) { chosen.remove(n); parts[n] = nil } else { chosen.insert(n) }
    }

    /// 444：点一章里的某一段：这一章跟着勾上。476：做好的段另记一份（摘 ✓ = 要重做），不勾章
    public mutating func togglePart(_ ch: BookChapter, _ k: Int) {
        guard k >= 1, k <= ch.parts else { return }
        if ch.partDone(k) {
            var set = redo[ch.n] ?? []
            if set.contains(k) { set.remove(k) } else { set.insert(k) }
            redo[ch.n] = set.isEmpty ? nil : set
            return
        }
        var set = parts[ch.n] ?? []
        if set.contains(k) { set.remove(k) } else { set.insert(k) }
        parts[ch.n] = set.isEmpty ? nil : set
        if !set.isEmpty { chosen.insert(ch.n) }
    }

    /// 全选还没写完的；已经全选了就全不选
    public mutating func selectAll(_ book: BookInfo) {
        let todo = book.chapters.filter { $0.pickable }.map(\.n)
        chosen = chosen.count == todo.count ? [] : Set(todo)
        parts = [:]
    }

    /// 476：摘了 ✓、现在还是「做好了」的段
    public func redoPicks(_ chapters: [BookChapter]) -> [Int: Set<Int>] {
        var out: [Int: Set<Int>] = [:]
        for ch in chapters {
            let set = (redo[ch.n] ?? []).filter { ch.partDone($0) }
            if !set.isEmpty { out[ch.n] = set }
        }
        return out
    }

    /// 大管家说了这本书的实情以后：整章做好了的从勾里拿掉，挑的段里做好了的拿掉，已经不是「做好了」的从摘掉的里拿掉
    public mutating func settle(_ book: BookInfo) {
        for ch in book.chapters {
            if ch.isDone { chosen.remove(ch.n); parts[ch.n] = nil }
            if let set = parts[ch.n] {
                let left = set.filter { !ch.partDone($0) }
                parts[ch.n] = left.isEmpty ? nil : left
                if left.isEmpty { chosen.remove(ch.n) }          // 挑的段都做好了：这一章不用再勾着（不然成了整章都做）
            }
        }
        if !book.chapters.isEmpty { redo = redoPicks(book.chapters) }
    }
}
