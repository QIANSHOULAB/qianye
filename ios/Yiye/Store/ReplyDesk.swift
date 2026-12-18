import Foundation
import Observation
import UIKit
import YiyeKit

/// 461 汇报便签下面回话：哪条能回、他离开时寄、没收到回执接着寄、大管家回了什么。接口 v3.42。
/// 规则在 YiyeKit Reply461.swift。
/// 谁在用：写字页（开着的那条、底下那行小字）、汇报页、首页汇报那一行的数、TodoDesk / BoardDesk（换字前后）、ButlerService。
@MainActor @Observable
final class ReplyDesk {
    static let shared = ReplyDesk()
    private static let bookKey = "yiye.replyBook461"
    private static let baseKey = "yiye.replyBase461"
    /// 寄出去了但没回执，隔这么久用同一个 rid 再寄
    private static let again: TimeInterval = 120

    struct Info: Equatable {
        var src: String
        var target: String
        var base: String
    }

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored weak var service: ButlerService?
    private(set) var book = ReplyBook()
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var sending: Set<String> = []
    @ObservationIgnored private var sentAt: [String: Date] = [:]
    /// 开着的写字页：寄、换字之前先叫它把字落盘
    @ObservationIgnored private var editor: (id: UUID, save: () -> Void)?

    private var demo: Bool { app?.demo != nil }

    /// 开 app：装上这一版头一回，把已经写着的字记下（不补寄）；以后每回把上次没来得及寄的寄掉
    func start(_ app: AppModel, notes: [Note]) {
        self.app = app
        guard !loaded else { return }
        loaded = true
        guard !demo else { return }
        book = ReplyBook.load(UserDefaults.standard.data(forKey: Self.bookKey))
        if !UserDefaults.standard.bool(forKey: Self.baseKey) {
            UserDefaults.standard.set(true, forKey: Self.baseKey)
            for n in notes where !n.trashed {
                BoardDesk.shared.fill(note: n.id, text: n.markdown)
                guard let i = info(n) else { continue }
                book.baseline(note: n.id, src: i.src, target: i.target, text: ReplyText.mine(n.markdown, base: i.base).text)
            }
            save()
        } else {
            for n in notes where !n.trashed { send(n) }
        }
    }

    private func save() {
        guard !demo else { return }
        UserDefaults.standard.set(book.data(), forKey: Self.bookKey)
    }

    // ---------------------------------------------------------------- 哪条能回
    /// 汇报页的两组：项目待办里大管家建的、汇报类的看板
    func info(_ n: Note) -> Info? {
        if n.folder?.name == Todo.folder {
            guard let todo = TodoDesk.shared.todo(of: n.id), let base = TodoDesk.shared.base(todo) else { return nil }
            return Info(src: "todo", target: todo, base: base)
        }
        guard CardDesk.shared.isReport(n), let b = BoardDesk.shared.board(of: n.id), let base = b.text else { return nil }
        return Info(src: "board", target: b.id, base: base)
    }

    func replied(_ note: UUID) -> Bool { book.replied(note) }

    /// 写字页底下、汇报页那一行底下的小字；不能回的给空
    func line(_ n: Note, _ t: Lang) -> String? {
        guard info(n) != nil else { return nil }
        func clock(_ s: String?) -> String {
            guard let d = s.flatMap({ ISOTime.date($0) }) else { return "" }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "HH:mm"
            return f.string(from: d)
        }
        switch book.status(n.id) {
        case .unanswered: return t.t("reply.write")
        case .pending: return t.t("reply.pending")
        case .got(let at): return t.f("reply.got", clock(at)).trimmingCharacters(in: .whitespaces)
        case .done(let text, let at): return t.f("reply.done", clock(at), text).trimmingCharacters(in: .whitespaces)
        }
    }

    // ---------------------------------------------------------------- 写字页
    func opened(_ id: UUID, save: @escaping () -> Void) { editor = (id, save) }

    func closed(_ id: UUID) {
        if editor?.id == id { editor = nil }
    }

    /// 要换那条便签的字了：开着的写字页先落盘
    func flushEditor(_ id: UUID) {
        if editor?.id == id { editor?.save() }
    }

    /// 他离开这条便签：他那截跟上回寄的不一样、又不是空的，寄一回
    func left(_ id: UUID) {
        if let n = app?.note(id) { send(n) }
    }

    private func send(_ n: Note) {
        guard !n.trashed, let i = info(n) else { return }
        let id = n.id
        let mine = ReplyText.mine(n.markdown, base: i.base)
        guard book.queue(note: id, src: i.src, target: i.target, title: n.title, text: mine.text, edited: mine.edited,
                         rid: UUID().uuidString) else { return }
        save()
        flush()
    }

    /// App 退到后台
    func background() {
        guard let id = editor?.id else { return }
        editor?.save()
        left(id)
    }

    /// 大管家换了前面那段：他那截没动就别当又写了
    func rebased(_ note: UUID, from old: String, oldBase: String, to new: String, newBase: String) {
        book.rebased(note: note, from: ReplyText.mine(old, base: oldBase).text, to: ReplyText.mine(new, base: newBase).text)
        save()
    }

    // ---------------------------------------------------------------- 寄、收
    /// 没收到回执的寄出去（ButlerService 每 5 秒叫一次）
    func flush() {
        guard loaded, !demo, let service else { return }
        let waiting = book.pending.filter { e in
            !sending.contains(e.rid) && (sentAt[e.rid].map { Date().timeIntervalSince($0) >= Self.again } ?? true)
        }
        guard !waiting.isEmpty else { return }
        let picked = Set(service.autoPick(waiting.map { "reply|\($0.rid)" }, inflight: sending.count))   // 寄不出去就退避
        for e in waiting where picked.contains("reply|\(e.rid)") {
            sending.insert(e.rid)
            let hold = UIApplication.shared.beginBackgroundTask(withName: "reply461")      // 刚切走：让它寄完
            Task {
                let ok = await service.sendReply(e)
                service.autoDone("reply|\(e.rid)", ok: ok)
                self.sending.remove(e.rid)
                if ok { self.sentAt[e.rid] = Date() }
                if hold != .invalid { UIApplication.shared.endBackgroundTask(hold) }
            }
        }
    }

    /// 回执（stage = reply）：这才算送到
    func receipt(_ r: ButlerResult) {
        guard r.ok, let rid = r.rid else { return }
        book.receipt(rid: rid, at: ISOTime.string(Date()))
        save()
    }

    /// 办完了（kind=reply-done）
    func done(_ d: ButlerDelivery) {
        guard let target = d.note, let rid = d.rid else { return }
        book.done(target: target, rid: rid, text: d.text, at: d.at)
        save()
    }
}
