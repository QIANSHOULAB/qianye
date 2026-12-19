import Foundation
import YiyeKit

@MainActor
enum Probe487 {
    static func seed(_ app: AppModel) {
        guard ProcessInfo.processInfo.environment["YIYE_PROBE487"] != nil else { return }
        let at = ISOTime.string(Date())
        var todo = ButlerDelivery(id: "probe-l1", kind: Todo.kindNew, title: "换机油", text: "保养单在手套箱里，这周去一趟。", audio: nil, marks: nil, at: at)
        todo.todo = "probe-todo"
        TodoDesk.shared.receive(todo)
        var board = ButlerDelivery(id: "probe-l2", kind: Board.kind, title: "游戏日志", text: "昨晚卸了两个游戏，腾出 40 GB。", audio: nil, marks: nil, folder: "汇报", at: at)
        board.board = "probe-board"
        board.report = true
        BoardDesk.shared.receive(board)
        for (i, title) in [("probe-c1", "周末的备份放哪儿？"), ("probe-c2", "看板要不要改成每天一版？")].enumerated() {
            var card = ButlerDelivery(id: "probe-l\(3 + i)", kind: CardBook.kind, title: title.1, text: "现在每周一版。", audio: nil, marks: nil, at: at)
            card.card = title.0
            card.options = [CardOption(key: "A", label: "照旧"), CardOption(key: "B", label: "换一个", note: "多占一点地方")]
            card.from = "大管家"
            CardDesk.shared.receive(card)
        }
    }
}
