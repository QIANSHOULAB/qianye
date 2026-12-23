import Foundation
import Observation
import SwiftData
import SwiftUI
import UIKit
import YiyeKit

/// 463 认知化粪池的总管：书架存在手机上（没网照样看）、问出去的一串串、寄信补寄、收回执和回答、存进思想排泄物、Bark 点进来翻到那一串。
/// 规则（信怎么写、一问怎么走、底下那行小字说什么）在 YiyeKit Pool463.swift，有单测；界面在 UI/PoolViews.swift。接口 v3.43。
/// 513 传书在 Store/PoolPutDesk.swift（这里只接线：启动、补寄、回信、关页）。
/// 467 的小字、改类别、星在 Store/PoolTasteDesk.swift（这里只接线：回执、补寄、书架带的统计）。
@MainActor @Observable
final class PoolDesk {
    static let shared = PoolDesk()

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored weak var service: ButlerService?

    /// 页面开着（RootView 里盖满）
    var open = false
    /// 最后一份书架；nil = 还没拿到过
    private(set) var shelf: PoolShelf?
    /// 问过的（467 的 PoolTasteDesk 也改它）
    var log = PoolLog()
    /// 467：这个月的归类统计（书架回信带的）；小字的把握档位（这一页「…」里换）
    var stats: PoolStats?
    var grade: Int = (UserDefaults.standard.object(forKey: PoolDesk.gradeKey) as? Int) ?? PoolGrade.default.rawValue
    /// 这回进页面问书架问到哪了
    enum ShelfAsk: Equatable { case idle, asking, fresh, unsupported }
    private(set) var shelfAsk: ShelfAsk = .idle
    /// 页面里的路：空 = 书架那一页；[thread] = 翻到那一串
    var path: [String] = []
    /// 他站在哪一类、哪本书里（问的时候带上）
    var cat: String?
    var book: String?
    /// 输入条里的字
    var draft = ""
    /// 截图用：进页面就开着这把工具
    @ObservationIgnored var demoTool: String?

    /// 等回信的请求 id → 哪一问（rid）；书架那封记 "shelf"。老大管家不认识 ask=pool 时回的信没有 stage，靠它认
    @ObservationIgnored var reqs: [String: String] = [:]
    @ObservationIgnored private var sending: Set<String> = []
    @ObservationIgnored private var loaded = false

    var waitingIDs: Set<String> { Set(reqs.keys) }
    var demo: Bool { app?.demo != nil }
    var t: Lang { app?.lang ?? Lang(forced: "zh-Hans") }

    // ---------------------------------------------------------------- 存
    private static var dir: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let d = base.appendingPathComponent("pool463", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func start(_ app: AppModel) {
        self.app = app
        guard !loaded else { return }
        loaded = true
        guard !demo, let dir = Self.dir else { return }
        log = PoolLog.load(try? Data(contentsOf: dir.appendingPathComponent("log.json")))
        if let d = try? Data(contentsOf: dir.appendingPathComponent("shelf.json")), let s = try? JSONDecoder().decode(PoolShelf.self, from: d) {
            shelf = s
        }
        PoolPutDesk.shared.start()                          // 513
    }

    func saveLog() {
        guard !demo, let dir = Self.dir else { return }
        try? log.data().write(to: dir.appendingPathComponent("log.json"), options: .atomic)
    }

    private func saveShelf() {
        guard !demo, let dir = Self.dir, let shelf, let d = try? JSONEncoder().encode(shelf) else { return }
        try? d.write(to: dir.appendingPathComponent("shelf.json"), options: .atomic)
    }

    // ---------------------------------------------------------------- 开关
    var paired: Bool { demo || service?.pairing != nil }
    var deskOn: Bool { demo || (service?.deskOn ?? false) }

    func opened() {
        shelfAsk = shelf == nil ? .idle : shelfAsk
        askShelf()
        flush()
        if let v = path.last { log.read(v); saveLog() }
    }

    func closed() {
        path = []
        PoolPutDesk.shared.closed()                         // 513：传完的那几行收掉
    }

    /// 进这一页问一次书架；电脑不在线不问，用存着的
    private func askShelf() {
        guard !demo, let service, deskOn, shelfAsk != .asking else { return }
        let id = UUID().uuidString
        reqs[id] = "shelf"
        shelfAsk = .asking
        let p = PoolAsk.shelf(id: id, rev: shelf?.rev ?? "", at: ISOTime.string(Date()), app: ButlerService.appVersion)
        Task {
            let sent = await service.sendPool(p)
            if case .sent = sent {} else if self.shelfAsk == .asking { self.shelfAsk = .idle }
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            self.reqs[id] = nil
            if self.shelfAsk == .asking { self.shelfAsk = .idle }
        }
    }

    /// 513：刚有一本落进电脑，马上再问一次书架
    func shelfChanged() {
        shelfAsk = .idle
        askShelf()
    }

    /// 信箱说电脑刚上线：攒着的寄出去；页面开着、书架这回还没问到，再问一次
    func deskOnline() {
        PoolPutDesk.shared.deskOnline()
        flush()
        if open && shelfAsk != .fresh { askShelf() }
    }

    // ---------------------------------------------------------------- 问
    /// 输入条里的字寄出去：path 上有一串就接着那串问，没有就开一串新的并翻过去
    func ask() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        let now = ISOTime.string(Date())
        let rid = UUID().uuidString
        let into = path.last
        let tid = log.ask(thread: into, newThread: UUID().uuidString, rid: rid, text: text, cat: cat, book: book, at: now)
        saveLog()
        if into == nil { withAnimation(.easeOut(duration: 0.25)) { path = [tid] } }
        flush()
    }

    /// 没答成的「再问一次」
    func retry(_ rid: String) {
        log.retry(rid, newRid: UUID().uuidString, at: ISOTime.string(Date()))
        saveLog()
        flush()
    }

    /// 没回执的寄出去（ButlerService 每 5 秒叫一次；电脑刚上线、刚问完也叫）
    func flush() {
        guard loaded, !demo, let service else { return }
        flushTaste()                                        // 467：改类别、星
        PoolPutDesk.shared.flush()                          // 513：传书的下一片
        let due = log.due(now: Date(), deskOn: deskOn).filter { !sending.contains($0.rid) }
        guard !due.isEmpty else { return }
        let picked = Set(service.autoPick(due.map { "pool|\($0.rid)" }, inflight: sending.count))   // 寄不出去就退避
        for turn in due where picked.contains("pool|\(turn.rid)") {
            guard let thread = log.threads.first(where: { $0.turns.contains { $0.rid == turn.rid } }) else { continue }
            let id = UUID().uuidString
            let p = PoolAsk.question(id: id, rid: turn.rid, thread: thread.id, text: turn.q, cat: turn.cat, book: turn.book,
                                     history: log.history(before: turn.rid), at: ISOTime.string(Date()), app: ButlerService.appVersion)
            sending.insert(turn.rid)
            reqs[id] = turn.rid
            let on = deskOn
            let hold = UIApplication.shared.beginBackgroundTask(withName: "pool463")
            Task {
                let r = await service.sendPool(p)
                var ok = false
                if case .sent = r { ok = true }
                service.autoDone("pool|\(turn.rid)", ok: ok)
                self.sending.remove(turn.rid)
                if ok { self.log.sent(turn.rid, at: ISOTime.string(Date()), deskOn: on); self.saveLog() }
                if hold != .invalid { UIApplication.shared.endBackgroundTask(hold) }
                try? await Task.sleep(nanoseconds: 600_000_000_000)        // 十分钟还没回信：这个请求 id 不再等
                self.reqs[id] = nil
            }
        }
    }

    // ---------------------------------------------------------------- 收
    /// 回信（stage = pool；老大管家回的没有 stage，按请求 id 认）
    func answer(_ r: ButlerResult) {
        let key = reqs[r.id] ?? reqs[r.re ?? ""]
        let deskOnly = r.why == "desk-only"
        if r.pool?.op == "put" || key?.hasPrefix(PoolPut.key) == true {      // 513：传书的回执
            PoolPutDesk.shared.answer(r.pool, ok: r.ok, key: key, deskOnly: deskOnly)
            return
        }
        if let p = r.pool {
            switch p.op {
            case "shelf":
                if r.ok {
                    if let s = p.shelf { shelf = s; saveShelf() }
                    if let s = p.stats { stats = s }
                    shelfAsk = .fresh
                } else if !deskOnly {
                    shelfAsk = shelf == nil ? .unsupported : .idle
                } else if shelfAsk == .asking {
                    shelfAsk = .idle
                }
            case "ask":
                if r.ok {
                    log.receipt(p)
                } else if let rid = p.rid ?? key {
                    if deskOnly { log.deskOnly(rid) } else { log.unsupported(rid) }
                }
                saveLog()
            case "recat", "rate":
                tasteAnswer(p, ok: r.ok, key: key, deskOnly: deskOnly)
            default:
                break                                       // drop：照样 ok，没什么要改的
            }
            return
        }
        // 没有 pool 那一块：掌机的 desk-only，或者老大管家「不认识这个 ask」
        guard let key, !r.ok else { return }
        if tasteKey(key, deskOnly: deskOnly) { return }    // 467：老大管家不认 recat / rate
        if key == "shelf" {
            if !deskOnly { shelfAsk = shelf == nil ? .unsupported : .idle } else if shelfAsk == .asking { shelfAsk = .idle }
        } else {
            if deskOnly { log.deskOnly(key) } else { log.unsupported(key) }
            saveLog()
        }
    }

    /// 送来的进展、回答（kind = pool）。回执 pool-ok 由 ButlerService 寄
    func letter(_ d: ButlerDelivery) {
        let viewing = open ? path.last : nil
        let last = log.letter(d, viewing: viewing)
        saveLog()
        guard last, let app, !demo, let thread = d.thread, viewing != thread else { return }
        let done = (d.state ?? "") == "done"
        if UIApplication.shared.applicationState != .active {
            if d.bark != true { ButlerNotice.post(title: t.t("pool.title"), body: t.t(done ? "pool.notice.done" : "pool.notice.failed"), id: d.id) }
        } else {
            app.show(t.t(done ? "pool.toast.done" : "pool.notice.failed"), action: t.t("pool.toast.look"), seconds: 5) { [weak self, weak app] in
                app?.toast = nil
                self?.show(thread: thread)
            }
        }
    }

    // ---------------------------------------------------------------- 翻、删
    /// Bark 点进来、底下那行「看看」：打开这一页翻到那一串（那串没了就停在书架）
    func show(thread: String?) {
        if let thread, log.thread(thread) != nil {
            path = [thread]
            log.read(thread)
            saveLog()
        } else {
            path = []
        }
        open = true
    }

    /// 翻到一串（列表里点开）
    func enter(_ thread: String) {
        path = [thread]
        log.read(thread)
        saveLog()
    }

    func read(_ thread: String) {
        log.read(thread)
        saveLog()
    }

    /// 右划扔一串（5 秒能撤销，过了才真删）：里面没答完的寄 drop
    func trash(_ thread: String) {
        guard let app else { return }
        TrashLater.shared.trash("pool|\(thread)", text: t.t("pool.trashed"), app: app) { [weak self] in
            guard let self else { return }
            let open = self.log.remove(thread)
            self.saveLog()
            guard !self.demo, let service = self.service else { return }
            for rid in open {
                let p = PoolAsk.drop(id: UUID().uuidString, rid: rid, at: ISOTime.string(Date()), app: ButlerService.appVersion)
                Task { _ = await service.sendPool(p) }
            }
        }
    }

    func hidden(_ thread: String) -> Bool { TrashLater.shared.has("pool|\(thread)") }

    // ---------------------------------------------------------------- 站在哪
    func stand(cat id: String?) {
        withAnimation(.easeOut(duration: 0.2)) {
            if cat == id && book == nil { cat = nil } else { cat = id; book = nil }
        }
    }

    func stand(book id: String?) {
        withAnimation(.easeOut(duration: 0.2)) {
            book = id
            if let id, let c = shelf?.catOf(book: id) { cat = c.id }
        }
    }

    func leaveStand() {
        withAnimation(.easeOut(duration: 0.2)) { cat = nil; book = nil }
    }

    // ---------------------------------------------------------------- 存进思想排泄物
    /// 存过、那条便签还在（没扔）：它的 id
    func savedNote(_ turn: PoolTurn) -> UUID? {
        guard let s = turn.saved, let id = UUID(uuidString: s), let n = app?.note(id), !n.trashed else { return nil }
        return id
    }

    /// 一点就存：「思想排泄物」文件夹里一条便签（直接插，不走 newNote / intake：那条路会叫小书童来改名、挪窝）
    func save(_ turn: PoolTurn) {
        guard let app, turn.phase == .done, let text = turn.text, savedNote(turn) == nil else { return }
        let n = Note()
        n.markdown = PoolNote.markdown(title: turn.title, question: turn.q, answer: text)
        n.folder = app.folderNamed(KeepPlan.deskFolderName)
        app.context.insert(n)
        app.changed(n)
        log.saved(turn.rid, note: n.id.uuidString)
        saveLog()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// 「已存」再点：收起这一页，打开那条便签
    func openSaved(_ turn: PoolTurn) {
        guard let app, let id = savedNote(turn) else { return }
        open = false
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            app.path.append(.editor(id))
        }
    }

    // ---------------------------------------------------------------- 截图、界面测试
    func demoSeed(_ screen: String, zh: Bool) {
        shelf = PoolDemo.shelf(zh: zh)
        shelfAsk = .fresh
        log = PoolDemo.log(zh: zh, now: Date())
        if screen == "pool-empty" { shelf = nil; shelfAsk = .idle; log = PoolLog() }
        if screen == "pool-new" { log = PoolLog() }
        if screen == "pool-thread" { path = ["t1"] }
        if screen == "pool-cat" { cat = shelf?.cats.first?.id }
        if screen == "pool-book" { log = PoolLog(); book = "anatomy"; cat = "power" }
        if screen == "pool-tool" { demoTool = "1" }
        if screen == "pool-push" { path = ["t1"]; log = PoolDemo.pushed(log, zh: zh) }
        if screen == "pool-unsure" { path = ["t1"]; log = PoolDemo.unsure(log) }
        if screen == "pool-thread" || screen == "pool-push" || screen == "pool" { stats = PoolStats(judged: 32, fixed: 3, pushed: 2, pushedKept: 1) }
        if screen.hasPrefix("pool-put") { PoolPutDesk.shared.demoSeed(screen, zh: zh); log = PoolLog(); book = "anatomy"; cat = "power" }
        open = true
    }
}
