import Foundation

/// 265：聊天窗（机器人、群、小书童）只画最后一截：一打开只造最后 30 条，往上翻到顶再往前补 40 条。
/// 记的是「从哪一行画起」那一行的 id（不是行号）：新话接在末尾、老的从前面掉出去都不会让看着的那几条换位置。
enum ChatSpan {
    static let first = 30
    static let step = 40

    /// 287：从 end 往前数，凑够 budget（每行按 weight 算多重，至少一行）→ 从第几行画起。weight 都是 1 时就是数行数
    static func back<T>(_ rows: [T], before end: Int, budget: Int, weight: (T) -> Int) -> Int {
        var i = min(end, rows.count)
        var used = 0
        while i > 0 {
            let w = max(1, weight(rows[i - 1]))
            if used > 0 && used + w > budget { break }
            used += w
            i -= 1
        }
        return i
    }

    /// 从第几行画起：记着的那一行；没记、或者它已经掉出 200 条了，就画最后一截（默认 30 行）
    static func start<T: Identifiable>(_ rows: [T], from id: T.ID?, budget: Int = first, weight: (T) -> Int = { _ in 1 }) -> Int {
        if let id, let i = rows.firstIndex(where: { $0.id == id }) { return i }
        return back(rows, before: rows.count, budget: budget, weight: weight)
    }

    /// 刚打开时从哪一行画起：最后一截；提醒指着更早的一行，就从它前面两行起
    static func opening<T: Identifiable>(_ rows: [T], focus: Int?, budget: Int = first, weight: (T) -> Int = { _ in 1 }) -> T.ID? {
        guard !rows.isEmpty else { return nil }
        var i = back(rows, before: rows.count, budget: budget, weight: weight)
        if let f = focus { i = min(i, max(0, f - 2)) }
        return rows[i].id
    }

    /// 往上翻到顶：再往前补一截（默认 40 行），回新的起点那一行的 id；已经到第一行了回 nil
    static func older<T: Identifiable>(_ rows: [T], from start: Int, budget: Int = step, weight: (T) -> Int = { _ in 1 }) -> T.ID? {
        guard start > 0, start <= rows.count else { return nil }
        return rows[back(rows, before: start, budget: budget, weight: weight)].id
    }

    /// 要滚到第 i 行：在画的那截外面，起点挪到它前面两行
    static func reach<T: Identifiable>(_ rows: [T], _ i: Int, from start: Int) -> T.ID? {
        guard i < start, i >= 0, i < rows.count else { return nil }
        return rows[max(0, i - 2)].id
    }
}

import SwiftUI

/// 265：往上翻到离顶 400 点以内就往前补一截；补完 0.6 秒里总高每变一回，就把位置往下挪同样多，正看着的那条一动不动
/// （懒造的那截先按估的高排，真造出来再改，高度会变好几回）
struct ChatOlder: ViewModifier {
    /// 前面还有没画的
    let more: Bool
    /// 往前补（把起点往前挪）
    let add: () -> Void
    @State private var place = ScrollPosition()
    /// 补完以后跟到几点；上一回的总高；已经叫它挪去的位置（还没挪到）
    @State private var until: Date?
    @State private var lastH: CGFloat = 0
    @State private var target: CGFloat?
    /// 上一回滚到哪：只有往上翻（越来越靠顶）时才补，停着不动、从提醒滚过来都不补
    @State private var lastY: CGFloat = .greatestFiniteMagnitude

    func body(content: Content) -> some View {
        content
            .scrollPosition($place)
            .onScrollGeometryChange(for: [CGFloat].self) { g in
                [g.contentOffset.y + g.contentInsets.top, g.contentSize.height]
            } action: { _, now in
                let (y, h) = (now[0], now[1])
                if let t = target, abs(y - t) < 2 { target = nil }
                if let u = until {
                    if Date() < u {
                        if abs(h - lastH) > 1 {
                            let to = (target ?? y) + (h - lastH)
                            target = to
                            place.scrollTo(y: to)
                        }
                        lastH = h
                        return
                    }
                    until = nil
                    target = nil
                }
                lastH = h
                let up = y < lastY - 0.5
                lastY = y
                guard more, up, y < 400, h > 0 else { return }
                until = Date().addingTimeInterval(0.6)
                OpenClock.shared.olderAdded()
                add()
            }
    }
}

extension View {
    /// 265：一打开停在最底下（第一帧就是最新那几条，不靠 onAppear 里再滚）；从提醒点进来的从那截顶上排起，再滚到那一句；翻到顶往前补
    func chatSpan(bottom: Bool, more: Bool, add: @escaping () -> Void) -> some View {
        defaultScrollAnchor(bottom ? .bottom : .top, for: .initialOffset)
            .modifier(ChatOlder(more: more, add: add))
    }
}
