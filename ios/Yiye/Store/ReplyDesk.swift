import Foundation
import Observation
import SwiftUI
import YiyeKit

/// 461 汇报便签下面回话：哪条能回、他离开时寄、没收到回执接着寄、大管家回了什么。接口 v3.42。
/// 487：回话栏（打字点发送就寄、语音条），待办、汇报、答题卡都有，一条一封。接口 v3.46。
/// 规则在 YiyeKit Reply461.swift、Reply487.swift。
/// 谁在用：写字页、汇报页、回话栏和气泡（UI/ReplyViews.swift）、首页汇报那一行的数、TodoDesk / BoardDesk（换字前后）、CardDesk、ButlerService。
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
    /// 回话栏里打了一半的字（便签 UUID / 卡号 → 字）
    var drafts: [String: String] = [:]
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var read = false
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
        readBook()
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

    /// 账只读一回（开机清废纸篓、收答题卡可能比 start 早）
    private func readBook() {
        guard !read, !demo else { return }
        read = true
        book = ReplyBook.load(UserDefaults.standard.data(forKey: Self.bookKey))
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

    /// 这张卡底下回过话
    func cardReplied(_ card: String) -> Bool {
        readBook()
        return !book.messages(card).isEmpty
    }

    static func clock(_ s: String?) -> String {
        guard let d = s.flatMap({ ISOTime.date($0) }) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    /// 461 那条老路大管家办完回的那句（是回答，不是状态；到没到看小点）
    func line(_ n: Note, _ t: Lang) -> String? {
        guard info(n) != nil, case .done(let text, let at) = book.status(n.id) else { return nil }
        return t.f("reply.done", Self.clock(at), text).trimmingCharacters(in: .whitespaces)
    }

    /// 461 那条老路寄过的：汇报页那一行的小点用
    func old(_ note: UUID) -> ReplyBook.Entry? {
        guard let e = book.items[note.uuidString], !e.rid.isEmpty else { return nil }
        return e
    }

    // ---------------------------------------------------------------- 回话栏（487）
    func draft(_ key: String) -> Binding<String> {
        Binding(get: { self.drafts[key] ?? "" }, set: { self.drafts[key] = $0 })
    }

    /// 打字的发送键
    func sendDraft(_ key: String, _ send: (String) -> Void) {
        let text = (drafts[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        drafts[key] = ""
        send(text)
    }

    func say(_ n: Note, text: String = "", voice: VoiceClip485? = nil) {
        guard let i = info(n) else { return }
        post(ReplyMsg(rid: UUID().uuidString, key: n.id.uuidString, src: i.src, target: i.target, title: n.title,
                      text: text, voice: voice, at: ISOTime.string(Date())))
    }

    func say(card e: CardEntry, text: String = "", voice: VoiceClip485? = nil) {
        post(ReplyMsg(rid: UUID().uuidString, key: e.card, src: "card", target: e.card, title: e.title,
                      text: text, voice: voice, at: ISOTime.string(Date())))
    }

    private func post(_ m: ReplyMsg) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        book.add(m)
        save()
        if demo { pretend(m) } else { flush() }
    }

    /// 演示模式：假的大管家过三秒说收到、再回一句
    private func pretend(_ m: ReplyMsg) {
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            self.book.receipt(rid: m.rid, at: ISOTime.string(Date()))
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            let heard = m.voice.map { _ in VoiceHeard485(verbatim: "这个先放一放，明天再说", ears: "gemini") }
            if m.target == "probe-c1" { CardDesk.shared.closed("probe-c1", key: nil, at: nil) }
            self.book.done(target: m.target, rid: m.rid, text: "记下了", at: ISOTime.string(Date()), heard: heard)
        }
    }

    func drop(_ note: UUID) {
        readBook()
        let files = book.drop(key: note.uuidString)
        guard !files.isEmpty || book.items[note.uuidString] != nil else { return }
        VoiceBar.drop(files)
        save()
    }

    /// 点了灰圈：马上再寄一回（同一个 rid）
    func resend(_ rid: String) {
        sentAt[rid] = nil
        flush(force: true)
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
    func flush(force: Bool = false) {
        guard loaded, !demo, let service else { return }
        func due(_ rid: String) -> Bool {
            !sending.contains(rid) && (sentAt[rid].map { Date().timeIntervalSince($0) >= Self.again } ?? true)
        }
        var waiting: [(rid: String, send: @MainActor () async -> Bool)] = []
        for e in book.pending where due(e.rid) { waiting.append((e.rid, { await service.sendReply(e) })) }
        for m in book.pendingMsgs where due(m.rid) { waiting.append((m.rid, { await service.sendReply(m) })) }
        guard !waiting.isEmpty else { return }
        let picked = Set(service.autoPick(waiting.map { "reply|\($0.rid)" }, inflight: sending.count, force: force))   // 寄不出去就退避
        for job in waiting where picked.contains("reply|\(job.rid)") {
            sending.insert(job.rid)
            let hold = UIApplication.shared.beginBackgroundTask(withName: "reply461")      // 刚切走：让它寄完
            Task {
                let ok = await job.send()
                service.autoDone("reply|\(job.rid)", ok: ok)
                self.sending.remove(job.rid)
                if ok { self.sentAt[job.rid] = Date() }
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
        book.done(target: target, rid: rid, text: d.text, at: d.at, heard: d.heard)
        save()
        if d.src == "card", d.closed == true { CardDesk.shared.closed(target, key: d.key, at: d.at) }     // 487
    }
}
