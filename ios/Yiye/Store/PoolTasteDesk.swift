import Foundation
import UIKit
import YiyeKit

/// 467 认知化粪池的小字、改类别、星：点了就寄（不确认），没送到的攒着、电脑在线再寄，老大管家不认就恢复原样写一句人话。
/// 规则和状态在 YiyeKit PoolTaste467.swift（有单测），界面在 UI/PoolTaste.swift；PoolDesk.swift 里只接了线（flush、answer、书架的 stats）。
/// 请求 id 记进 PoolDesk.reqs，值是「recat|rid」「rate|rid」，老大管家回的没有 pool 那一块时靠它认。接口 v3.44。
extension PoolDesk {
    static let gradeKey = "pool.sureGrade"

    func setGrade(_ g: PoolGrade) {
        grade = g.rawValue
        UserDefaults.standard.set(g.rawValue, forKey: Self.gradeKey)
    }

    // ---------------------------------------------------------------- 他点的
    /// 点小字挑了一类（none = 哪类都不沾）
    func recat(_ rid: String, to cat: String) {
        guard log.recat(rid, to: cat, req: UUID().uuidString) else { return }
        tapped()
    }

    /// 顶回来以后：「按我的」/「你说得对」
    func settle(_ rid: String, insist: Bool) {
        guard log.settle(rid, insist: insist, req: UUID().uuidString) else { return }
        tapped()
    }

    func rate(_ rid: String, stars: Int) {
        log.rate(rid, stars: stars, req: UUID().uuidString)
        tapped()
    }

    private func tapped() {
        saveLog()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        flush()
    }

    // ---------------------------------------------------------------- 寄
    /// flush() 每回顺手叫：该寄的改类别、星寄出去；电脑在线寄了两回都没回执的，当老大管家
    func flushTaste() {
        guard !demo, let service else { return }
        let on = deskOn
        for (turn, o) in log.tasteDue(now: Date(), deskOn: on) {
            let key = (o == .recat ? "recat|" : "rate|") + turn.rid
            if on && log.tasteSilent(turn, o) {
                log.tasteOld(turn.rid, o)
                saveLog()
                continue
            }
            guard let thread = log.threadID(of: turn.rid) else { continue }
            let now = ISOTime.string(Date())
            let p: PoolAsk
            let id: String
            if o == .recat, let r = turn.recat {
                id = r.out.req
                p = PoolAsk.recat(id: id, rid: turn.rid, thread: thread, cat: r.cat, insist: r.insist, agree: r.agree, at: now, app: ButlerService.appVersion)
            } else if o == .rate, let out = turn.starsOut, let n = turn.stars {
                id = out.req
                p = PoolAsk.rate(id: id, rid: turn.rid, thread: thread, stars: n, at: now, app: ButlerService.appVersion)
            } else {
                continue
            }
            reqs[id] = key
            log.tasteSent(turn.rid, o, at: now, deskOn: on)
            saveLog()
            Task {
                _ = await service.sendPool(p)
                try? await Task.sleep(nanoseconds: 600_000_000_000)
                if self.reqs[id] == key { self.reqs[id] = nil }
            }
        }
    }

    // ---------------------------------------------------------------- 收
    /// 回信里 pool.do = recat / rate
    func tasteAnswer(_ p: PoolReply, ok: Bool, key: String?, deskOnly: Bool) {
        guard let rid = p.rid ?? key?.split(separator: "|").last.map(String.init) else { return }
        let o: PoolLog.Out = p.op == "recat" ? .recat : .rate
        if ok { log.tasteAcked(rid, o) } else if !deskOnly { log.tasteOld(rid, o) }
        saveLog()
    }

    /// 没有 pool 那一块的回信：是改类别 / 星的就在这认（true = 认了）。掌机回 desk-only：等电脑在线再寄
    func tasteKey(_ key: String, deskOnly: Bool) -> Bool {
        let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[0] == "recat" || parts[0] == "rate" else { return false }
        if !deskOnly {
            log.tasteOld(parts[1], parts[0] == "recat" ? .recat : .rate)
            saveLog()
        }
        return true
    }
}
