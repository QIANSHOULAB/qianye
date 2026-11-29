import Foundation

/// 265：聊天窗（机器人、群、小书童）只画最后一截：一打开只造最后 30 条，往上翻到顶再往前补 40 条。
/// 记的是「从哪一行画起」那一行的 id（不是行号）：新话接在末尾、老的从前面掉出去都不会让看着的那几条换位置。
enum ChatSpan {
    static let first = 30
    static let step = 40

    /// 从第几行画起：记着的那一行；没记、或者它已经掉出 200 条了，就画最后 30 行
    static func start<T: Identifiable>(_ rows: [T], from id: T.ID?) -> Int {
        if let id, let i = rows.firstIndex(where: { $0.id == id }) { return i }
        return max(0, rows.count - first)
    }

    /// 刚打开时从哪一行画起：最后 30 行；提醒指着更早的一行，就从它前面两行起
    static func opening<T: Identifiable>(_ rows: [T], focus: Int?) -> T.ID? {
        guard !rows.isEmpty else { return nil }
        var i = max(0, rows.count - first)
        if let f = focus { i = min(i, max(0, f - 2)) }
        return rows[i].id
    }

    /// 往上翻到顶：再往前补一截，回新的起点那一行的 id；已经到第一行了回 nil
    static func older<T: Identifiable>(_ rows: [T], from start: Int) -> T.ID? {
        guard start > 0, start <= rows.count else { return nil }
        return rows[max(0, start - step)].id
    }

    /// 要滚到第 i 行：在画的那截外面，起点挪到它前面两行
    static func reach<T: Identifiable>(_ rows: [T], _ i: Int, from start: Int) -> T.ID? {
        guard i < start, i >= 0, i < rows.count else { return nil }
        return rows[max(0, i - 2)].id
    }
}

import SwiftUI

/// 265：翻到离顶 400 点以内就往前补一截；补完按多出来的高度把位置往下挪同样多，正看着的那条一动不动
struct ChatOlder: ViewModifier {
    /// 前面还有没画的
    let more: Bool
    /// 往前补（把起点往前挪）
    let add: () -> Void
    @State private var place = ScrollPosition()
    /// 补之前那一刻：滚到哪（y）、总高（h）
    @State private var before: (y: CGFloat, h: CGFloat)?

    func body(content: Content) -> some View {
        content
            .scrollPosition($place)
            .onScrollGeometryChange(for: [CGFloat].self) { g in
                [g.contentOffset.y, g.contentSize.height, g.contentInsets.top]
            } action: { _, now in
                if let b = before {
                    if abs(now[1] - b.h) > 1 {
                        before = nil
                        place.scrollTo(y: b.y + (now[1] - b.h) + now[2])
                    }
                    return
                }
                guard more, now[0] + now[2] < 400, now[1] > 0 else { return }
                before = (now[0], now[1])
                OpenClock.shared.olderAdded()
                add()
            }
    }
}

extension View {
    /// 265：一打开停在最底下（第一帧就是最新那几条，不靠 onAppear 里再滚）；翻到顶往前补
    func chatSpan(more: Bool, add: @escaping () -> Void) -> some View {
        defaultScrollAnchor(.bottom, for: .initialOffset)
            .modifier(ChatOlder(more: more, add: add))
    }
}
