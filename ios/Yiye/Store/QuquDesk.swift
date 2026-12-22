import Foundation
import Observation
import SwiftUI
import UIKit
import YiyeKit

/// 503 斗蛐蛐的总管：最后一份牌面存在手机上（没网照样看）、他说的话和划掉的卡攒着寄、收回执和办完那封、记名次升降。
/// 规则（信怎么写、什么时候补寄、升降怎么比）在 YiyeKit Ququ503.swift，有单测；界面在 UI/QuquViews.swift、UI/QuquPages.swift。接口 v3.49。
/// 干活全在电脑上的大管家（502）；这里不带任何蛐蛐的内容，都从它拿。
@MainActor @Observable
final class QuquDesk {
    static let shared = QuquDesk()

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored weak var service: ButlerService?

    /// 页面开着（RootView 里盖满）
    var open = false
    /// 最后一份牌面；nil = 还没拿到过
    private(set) var board: QuquBoard?
    private(set) var log = QuquLog()
    /// 这回进页面问牌面问到哪了
    enum BoardAsk: Equatable { case idle, asking, fresh, unsupported }
    private(set) var boardAsk: BoardAsk = .idle
    /// 页面里的路：空 = 头一屏
    var path: [QuquRoute] = []
    /// 输入条里的字
    var draft = ""

    /// 等回信的请求 id → 是哪件（board / say|rid / card|id）。老大管家不认识 ask=ququ 时回的信没有 stage，靠它认
    @ObservationIgnored private var reqs: [String: String] = [:]
    @ObservationIgnored private var sending: Set<String> = []
    @ObservationIgnored private var loaded = false

    var waitingIDs: Set<String> { Set(reqs.keys) }
    var demo: Bool { app?.demo != nil }
    var t: Lang { app?.lang ?? Lang(forced: "zh-Hans") }
    var paired: Bool { demo || service?.pairing != nil }
    var deskOn: Bool { demo || (service?.deskOn ?? false) }

    // ---------------------------------------------------------------- 存
    private static var dir: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let d = base.appendingPathComponent("ququ503", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func start(_ app: AppModel) {
        self.app = app
        guard !loaded else { return }
        loaded = true
        guard !demo, let dir = Self.dir else { return }
        log = QuquLog.load(try? Data(contentsOf: dir.appendingPathComponent("log.json")))
        if let d = try? Data(contentsOf: dir.appendingPathComponent("board.json")) {
            board = try? JSONDecoder().decode(QuquBoard.self, from: d)
        }
    }

    private func saveLog() {
        guard !demo, let dir = Self.dir else { return }
        try? log.data().write(to: dir.appendingPathComponent("log.json"), options: .atomic)
    }

    private func saveBoard() {
        guard !demo, let dir = Self.dir, let board, let d = try? JSONEncoder().encode(board) else { return }
        try? d.write(to: dir.appendingPathComponent("board.json"), options: .atomic)
    }

    // ---------------------------------------------------------------- 牌面
    func opened() {
        askBoard()
        flush()
    }

    func closed() {
        leave(nil)
        path = []
    }

    /// 进这一页问一次、下拉再问一次；电脑不在线不问，用存着的
    private func askBoard() {
        guard !demo, let service, deskOn, boardAsk != .asking else { return }
        let id = UUID().uuidString
        reqs[id] = "board"
        boardAsk = .asking
        let q = QuquAsk.board(id: id, rev: board?.rev ?? "", at: ISOTime.string(Date()), app: ButlerService.appVersion)
        Task {
            let r = await service.sendQuqu(.ququ(q))
            var ok = false
            if case .sent = r { ok = true }
            if !ok && self.boardAsk == .asking { self.boardAsk = .idle }
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            self.reqs[id] = nil
            // 电脑在线、信也寄到了，一分钟没声音：那头还没装好（手上有存着的就照样看，不提）
            if self.boardAsk == .asking { self.boardAsk = ok && self.board == nil ? .unsupported : .idle }
        }
    }

    /// 下拉：问一次，等到回话（最多 8 秒，后面到了照样换上）
    func refresh() async {
        askBoard()
        flush()
        for _ in 0..<40 {
            guard boardAsk == .asking else { return }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    /// 信箱说电脑刚上线：攒着的寄出去；页面开着、牌面这回还没问到，再问一次
    func deskOnline() {
        flush()
        if open && boardAsk != .fresh { askBoard() }
    }

    private func take(_ new: QuquBoard) {
        log.moves.update(old: board, new: new)
        log.settle(new)
        withAnimation(.snappy(duration: 0.45)) { board = new }
        saveBoard()
        saveLog()
    }

    // ---------------------------------------------------------------- 说一句、划卡
    /// 输入条里的字寄出去，带上他站在哪道题、哪张卡
    func say(at place: QuquRoute?) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        withAnimation(.easeOut(duration: 0.2)) {
            log.say(text, rid: UUID().uuidString, qid: place?.qid, card: place?.card, at: ISOTime.string(Date()))
        }
        saveLog()
        flush()
    }

    func retry(_ rid: String) {
        log.retry(rid, newRid: UUID().uuidString, at: ISOTime.string(Date()))
        saveLog()
        flush()
    }

    /// 离开一处（一道题、一张卡、头一屏）：办完的话算看过了
    func leave(_ place: QuquRoute?) {
        log.seen(qid: place?.qid, card: place?.card)
        saveLog()
    }

    /// 停用 / 放回（账留着，出手带不带它）
    func turn(_ card: String, on: Bool) {
        withAnimation(.easeOut(duration: 0.2)) { log.card(card, on: on) }
        saveLog()
        flush()
    }

    /// 右划拿掉一张卡（5 秒能撤销，过了才寄 gone）
    func trash(_ card: QuquCard) {
        guard let app else { return }
        TrashLater.shared.trash("ququ|\(card.id)", text: t.f("ququ.card.trashed", card.name), app: app) { [weak self] in
            guard let self else { return }
            self.log.card(card.id, on: false, gone: true)
            self.saveLog()
            self.flush()
        }
    }

    func hidden(_ card: String) -> Bool { TrashLater.shared.has("ququ|\(card)") }

    /// 没回执的寄出去（ButlerService 每 5 秒叫一次；电脑刚上线、刚说完也叫）
    func flush() {
        guard loaded, !demo, let service else { return }
        let now = Date(), at = ISOTime.string(now)
        var jobs: [(key: String, letter: MailEnvelope)] = []
        for s in log.dueSays(now: now, deskOn: deskOn) where !sending.contains("say|\(s.rid)") {
            jobs.append(("say|\(s.rid)", .ququ(.say(id: UUID().uuidString, s, at: at, app: ButlerService.appVersion))))
        }
        for o in log.dueOps(now: now, deskOn: deskOn) where !sending.contains("card|\(o.card)") {
            jobs.append(("card|\(o.card)", .ququ(.card(id: UUID().uuidString, o, at: at, app: ButlerService.appVersion))))
        }
        guard !jobs.isEmpty else { return }
        let picked = Set(service.autoPick(jobs.map { "ququ|" + $0.key }, inflight: sending.count))       // 寄不出去就退避
        for job in jobs where picked.contains("ququ|" + job.key) { post(job.key, job.letter, service) }
    }

    private func post(_ key: String, _ letter: MailEnvelope, _ service: ButlerService) {
        sending.insert(key)
        reqs[letter.id] = key
        let hold = UIApplication.shared.beginBackgroundTask(withName: "ququ503")
        Task {
            let r = await service.sendQuqu(letter)
            var ok = false
            if case .sent = r { ok = true }
            service.autoDone("ququ|" + key, ok: ok)
            self.sending.remove(key)
            if ok {
                let at = ISOTime.string(Date())
                if key.hasPrefix("say|") { self.log.sent(say: String(key.dropFirst(4)), at: at) } else { self.log.sent(op: String(key.dropFirst(5)), at: at) }
                self.saveLog()
            }
            if hold != .invalid { UIApplication.shared.endBackgroundTask(hold) }
            try? await Task.sleep(nanoseconds: 600_000_000_000)            // 十分钟还没回信：这个请求 id 不再等
            self.reqs[letter.id] = nil
        }
    }

    // ---------------------------------------------------------------- 收
    /// 回信（stage = ququ；老大管家回的没有 stage，按请求 id 认）
    func answer(_ r: ButlerResult) {
        let key = reqs[r.id] ?? reqs[r.re ?? ""] ?? ""
        let deskOnly = r.why == "desk-only"                        // 掌机接到的：等电脑在线再寄，不算没装好
        if r.ok, let q = r.ququ {
            switch q.op {
            case "board":
                boardAsk = .fresh
                if let b = q.board { take(b) }
            case "say":
                if let rid = q.rid { log.receipt(rid); saveLog() }
            case "card":
                if let id = q.id ?? (key.hasPrefix("card|") ? String(key.dropFirst(5)) : nil) {
                    log.acked(card: id)
                    if let board { log.settle(board) }
                    saveLog()
                    askBoard()
                }
            default:
                break
            }
            return
        }
        guard !r.ok, !key.isEmpty else { return }
        if key == "board" {
            boardAsk = !deskOnly && board == nil ? .unsupported : .idle
        } else if key.hasPrefix("say|"), !deskOnly {
            log.unsupported(String(key.dropFirst(4)))
            saveLog()
        }
    }

    /// 他说的那句办完了：回他的一句挂在那句底下；新卡、改押当场出现，再问一次牌面。每封都回执（重寄的也回）
    func letter(_ d: QuquLetter) {
        let new = log.letter(d)
        saveLog()
        if new, d.state == "done" {
            if var b = board {
                if let c = d.card { b.put(c) }
                if let g = d.bet { b.put(g, at: d.at) }
                withAnimation(.snappy(duration: 0.35)) { board = b }
                saveBoard()
            }
            askBoard()
        }
        guard let service else { return }
        let ok = ButlerRequest.ququOK(id: UUID().uuidString, of: d.id, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        Task { _ = await service.sendQuqu(.request(ok)) }
    }

    // ---------------------------------------------------------------- 截图用
    func demoSeed(_ screen: String) {
        board = nil
        log = QuquLog()
        boardAsk = .fresh
        path = []
        switch screen {
        case "ququ-none": boardAsk = .unsupported
        case "ququ-new": board = QuquDemo.fresh()
        default:
            let b = QuquDemo.months()
            board = b
            log = QuquDemo.log()
            switch screen {
            case "ququ-crowd": path = [.question("iran-mar")]
            case "ququ-wide": path = [.question("bibi")]
            case "ququ-done": path = [.question("shutdown")]
            case "ququ-cards": path = [.cards]
            case "ququ-card": path = [.cards, .card("face-tax")]
            case "ququ-player": path = [.player("dictator")]
            case "ququ-past": path = [.player("megapolitics")]
            case "ququ-you": path = [.player("song")]
            default: break
            }
        }
        open = true
    }
}

/// 页面里的路
enum QuquRoute: Hashable {
    case question(String)
    case player(String)
    case cards
    case card(String)

    var qid: String? { if case .question(let id) = self { return id } else { return nil } }
    var card: String? { if case .card(let id) = self { return id } else { return nil } }
}
