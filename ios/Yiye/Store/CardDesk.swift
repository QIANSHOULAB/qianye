import Foundation
import Observation
import UIKit
import YiyeKit

/// 448 汇报页的账：答题卡（收、点、寄、没送到接着寄）、汇报便签看没看过、带 report: true 的看板。
/// 规则在 YiyeKit 的 Card448.swift、Report448.swift；页面在 UI/ReportViews.swift。
/// 谁在用：ButlerService（收信、每 5 秒 flush）、BoardDesk、首页列表、汇报页、写字页。
@MainActor @Observable
final class CardDesk {
    static let shared = CardDesk()
    private static let bookKey = "yiye.cardBook448"
    private static let seenKey = "yiye.reportSeen448"
    private static let flagKey = "yiye.reportFlag448"
    private static let baseKey = "yiye.reportBase448"
    /// 寄成了但大管家没回话，隔这么久再寄一回
    private static let again: TimeInterval = 120

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored weak var service: ButlerService?
    private(set) var book = CardBook()
    /// 汇报便签 id → 看过的那一版（时间戳）
    private(set) var seen: [String: String] = [:]
    /// 看板信里带 report: true 的便签
    private(set) var flagged: Set<String> = []
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var sending: Set<String> = []
    @ObservationIgnored private var sentAt: [String: Date] = [:]

    private var demo: Bool { app?.demo != nil }

    func start(_ app: AppModel) {
        self.app = app
        load()
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard !demo else { return }
        book = CardBook.load(UserDefaults.standard.data(forKey: Self.bookKey))
        seen = (UserDefaults.standard.dictionary(forKey: Self.seenKey) as? [String: String]) ?? [:]
        flagged = Set(UserDefaults.standard.stringArray(forKey: Self.flagKey) ?? [])
    }

    private func save() {
        guard !demo else { return }
        UserDefaults.standard.set(book.data(), forKey: Self.bookKey)
        UserDefaults.standard.set(seen, forKey: Self.seenKey)
        UserDefaults.standard.set(Array(flagged), forKey: Self.flagKey)
    }

    // ---------------------------------------------------------------- 汇报便签
    /// 这一版的时间：看板用最新那封信的 at，别的用便签建立的时间
    func date(of n: Note) -> Date {
        BoardDesk.shared.at(of: n.id).flatMap { ISOTime.date($0) } ?? n.createdAt
    }

    private func version(of n: Note) -> String { ISOTime.string(date(of: n)) }

    func isUnread(_ n: Note) -> Bool { seen[n.id.uuidString] != version(of: n) }

    /// 他点开了
    func opened(_ id: UUID) {
        guard let n = app?.note(id), isReport(n), isUnread(n) else { return }
        seen[id.uuidString] = version(of: n)
        save()
    }

    func isReport(_ n: Note) -> Bool {
        flagged.contains(n.id.uuidString) || ReportRule.isReportFolder(n.folder?.name)
    }

    /// 不进「全部」的
    func hidden(_ n: Note) -> Bool {
        ReportRule.hidden(folder: n.folder?.name, flagged: flagged.contains(n.id.uuidString))
    }

    func flag(_ id: UUID) {
        load()
        guard !flagged.contains(id.uuidString) else { return }
        flagged.insert(id.uuidString)
        save()
    }

    /// 装上这一版头一回开：手机上已经有的汇报当看过了，不然首页上来就是一串数
    func baseline(_ notes: [Note]) {
        load()
        guard !demo, !UserDefaults.standard.bool(forKey: Self.baseKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.baseKey)
        for n in notes where !n.trashed && isReport(n) { seen[n.id.uuidString] = version(of: n) }
        save()
    }

    // ---------------------------------------------------------------- 收
    /// kind = card / card-done：记账、弹那一句、回执
    func receive(_ d: ButlerDelivery) {
        guard app != nil else { return }
        load()
        let step = book.receive(d, replied: ReplyDesk.shared.cardReplied(d.card ?? ""))
        save()
        if step == .new, let e = book.items[d.card ?? ""] { announce(e, letter: d.id) }
        if !demo { service?.sendCardOK(of: d.id) }
    }

    /// 在前台：底下一行「拍板 +1：标题」，点一下进汇报页；在后台：本地通知
    private func announce(_ e: CardEntry, letter: String) {
        guard let app else { return }
        let text = app.lang.f("report.card.toast", e.title)
        if UIApplication.shared.applicationState == .active {
            app.show(text, action: app.lang.t("report.card.look"), seconds: 8, tapsText: true) { [weak app] in
                app?.toast = nil
                if let u = URL(string: "yiye://report") { app?.openLink(u) }
            }
        } else if BarkNotice.todoNeedsLocal(in: .standard) {
            ButlerNotice.post(title: app.lang.t("report.card.notice"), body: e.title, id: letter)
        }
    }

    // ---------------------------------------------------------------- 他点了
    func answer(_ card: String, key: String) {
        load()
        guard book.pick(card: card, key: key, at: ISOTime.string(Date())) else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        save()
        flush()
    }

    /// 大管家回话了（stage = card）
    func confirmed(_ r: ButlerResult) {
        load()
        let id = r.card ?? r.note
        book.confirmed(card: id, at: ISOTime.string(Date()))
        sentAt[id] = nil
        save()
    }

    /// 487：大管家说这张卡了结了（reply-done 带 closed）
    func closed(_ card: String, key: String?, at: String?) {
        load()
        book.close(card: card, key: key, at: at)
        sentAt[card] = nil
        save()
    }

    /// 点了灰圈：马上再寄一回
    func resend(_ card: String) {
        sentAt[card] = nil
        flush(force: true)
    }

    /// 没送到的寄出去（ButlerService 每 5 秒叫一次）
    func flush(force: Bool = false) {
        load()
        guard !demo, let service else { return }
        let waiting = book.pending.filter { e in
            !sending.contains(e.card) && (sentAt[e.card].map { Date().timeIntervalSince($0) >= Self.again } ?? true)
        }
        guard !waiting.isEmpty else { return }
        let picked = Set(service.autoPick(waiting.map { "card|\($0.card)" }, inflight: sending.count, force: force))   // 寄不出去就退避
        for e in waiting where picked.contains("card|\(e.card)") {
            sending.insert(e.card)
            Task {
                let ok = await service.sendCardAnswer(card: e.card, key: e.picked)
                service.autoDone("card|\(e.card)", ok: ok)
                self.sending.remove(e.card)
                if ok { self.sentAt[e.card] = Date() }
            }
        }
    }
}
