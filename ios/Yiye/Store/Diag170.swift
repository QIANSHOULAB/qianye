import Foundation
import os
import SwiftUI
import YiyeKit

/// 170：说话的功能出错时那一行字写全（错误码放前面，截掉一半也看得到），完整的留在系统日志里（Console 里 lab.qianshou.yiye / ear）
enum EarText {
    static let logger = Logger(subsystem: "lab.qianshou.yiye", category: "ear")

    static func detail(_ error: Error) -> String {
        let ns = error as NSError
        return AudioErrorLine.of(domain: ns.domain, code: ns.code, text: ns.localizedDescription)
    }

    static func log(_ why: String, _ detail: String) {
        logger.error("170 \(why, privacy: .public)：\(detail, privacy: .public)")
    }
}

/// 170：诊断经信箱寄给大管家（look-check 那封，diag=1），存在电脑上 logs/yiye-diag.jsonl。
/// 只有出了什么错、错误码、哪个入口、重开几回、卡了多久、回声消除开没开；不带录音、不带便签内容。同一种一分钟一封、一天最多 30 封
@MainActor
final class EarDiagSender {
    static let shared = EarDiagSender()
    weak var app: AppModel?
    private var gate = DiagGate()

    func send(_ d: EarDiag) {
        guard let app, app.demo == nil else { return }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        guard gate.allow(d.kind, now: ProcessInfo.processInfo.systemUptime, dayNumber: day) else { return }
        app.butler.sendDiag(d)
    }

    /// 287：界面卡住超过 0.5 秒（回来了）：在哪个界面、刚点了什么、卡了多久
    func stall(_ note: HangNote) {
        guard let app else { return }
        let entry: EarDiag.Entry = ShutongTalker.shared.on ? .shutong : app.companion.diagEntry
        send(EarDiag(kind: .stall, entry: entry, line: note.line, stall: note.seconds, killed: note.ended ? nil : true))
    }
}

/// 287：卡住的时候在哪、刚点了什么。主线程写（界面出来、点了那一下），看门狗在后台读（主线程卡着也读得到）
final class HangCrumbs: @unchecked Sendable {
    static let shared = HangCrumbs()
    private let lock = NSLock()
    private var screen = "便签列表"
    private var did = ""
    private var didAt: Double = 0

    func screen(_ s: String) {
        lock.lock(); screen = s; lock.unlock()
    }

    /// 922：盖满的页（听力、简写资料、斗蛐蛐……）关了：回到打开它以前那一页。以前这些页不报，全算成「便签列表」
    func left(_ s: String, to before: String) {
        lock.lock(); if screen == s { screen = before }; lock.unlock()
    }

    var now: String { lock.lock(); defer { lock.unlock() }; return screen }

    func did(_ s: String) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock(); did = s; didAt = now; lock.unlock()
    }

    /// 开始卡的那一刻（startedAt）看：在哪个界面、刚点了什么、点完多久
    func read(startedAt: Double) -> (screen: String, did: String, ago: Double?) {
        lock.lock(); defer { lock.unlock() }
        return (screen, did, did.isEmpty ? nil : max(0, startedAt - didAt))
    }
}

/// 287 看门狗（170 的界面卡顿换成它）：后台每 0.1 秒往主线程丢一下（上一下没跑到就不丢），主线程晚了超过 0.5 秒才跑到 = 卡了这么久，
/// 跑到了就寄一封诊断（走 170 那条 yiye-diag）。还卡着的时候每 0.5 秒在本地写一笔 hang287.json「正卡着、卡了多久、在哪、刚点了什么」：
/// 卡到被系统关掉也留得下，下回打开寄出去（killed=1）；卡完回来了就删掉。只在前台开着；刚回前台的 5 秒不算。
/// 922：过了 0.5 秒就读一回主线程的栈（MainStack），跟着那封诊断寄走：卡在哪个函数里，不用猜。
/// 界面测试里（环境变量 YIYE_STALL922 = 一个文件）门槛降到 0.1 秒，不寄，一回一行写进那个文件
final class StallWatch: @unchecked Sendable {
    static let shared = StallWatch()
    private let q = DispatchQueue(label: "lab.qianshou.yiye.stall", qos: .userInitiated)
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private var waiting = false
    private var posted: Double = 0
    private var since: Double = 0
    private var noted: Double = 0
    private var leftoverChecked = false
    /// 这一回卡顿读到的栈（过线才读，一回只读一次）
    private var caught: String?
    /// 界面测试里多读几回：卡着的时候每 0.1 秒一回，看它一路卡在哪
    private var trail: [String] = []
    private var trailAt: Double = 0

    static let testFile = ProcessInfo.processInfo.environment["YIYE_STALL922"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
    private let limit = StallWatch.testFile == nil ? HangRule.limit : 0.1
    private let every = StallWatch.testFile == nil ? HangRule.every : 0.02

    static var file: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("hang287.json")
    }

    @MainActor func start() {
        MainStack.shared.arm()
        q.async {
            guard self.timer == nil else { return }
            self.lock.lock()
            self.since = ProcessInfo.processInfo.systemUptime
            self.waiting = false
            self.noted = 0
            self.lock.unlock()
            let t = DispatchSource.makeTimerSource(queue: self.q)
            t.schedule(deadline: .now() + self.every, repeating: self.every)
            t.setEventHandler { [weak self] in self?.ping() }
            t.resume()
            self.timer = t
        }
        if StallWatch.testFile == nil { Task { @MainActor in self.sendLeftover() } }
    }

    func stop() {
        q.async {
            self.timer?.cancel()
            self.timer = nil
        }
    }

    /// 上回卡着被关掉了：打开 8 秒后（信箱连上了）寄出去，删掉那一笔
    @MainActor private func sendLeftover() {
        guard !leftoverChecked else { return }
        leftoverChecked = true
        guard let f = StallWatch.file, let d = try? Data(contentsOf: f) else { return }
        try? FileManager.default.removeItem(at: f)
        guard let note = HangNote.decode(d) else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            EarDiagSender.shared.stall(note)
        }
    }

    private func ping() {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        if waiting {
            let p = posted, s = since, last = noted
            let lag = HangRule.stuck(posted: p, now: now, since: s, limit: limit)
            if lag != nil, now - last >= HangRule.noteEvery { noted = now }
            let fresh = lag != nil && caught == nil
            let more = StallWatch.testFile != nil && lag != nil && now - trailAt >= 0.1
            if more { trailAt = now }
            lock.unlock()
            if more {
                let s = HangStack.brief(MainStack.shared.read())
                lock.lock(); if waiting, posted == p, trail.count < 40 { trail.append(s) }; lock.unlock()
            }
            if fresh {
                let at = HangStack.brief(MainStack.shared.read())
                lock.lock(); if waiting, posted == p { caught = at }; lock.unlock()
            }
            if let lag, now - last >= HangRule.noteEvery { note(seconds: lag, startedAt: p, ended: false) }
            return
        }
        waiting = true
        posted = now
        noted = 0
        caught = nil
        trail = []
        let since = self.since
        lock.unlock()
        DispatchQueue.main.async {
            let ran = ProcessInfo.processInfo.systemUptime
            self.lock.lock()
            self.waiting = false
            let wrote = self.noted > 0
            self.noted = 0
            let at = self.caught, trail = self.trail
            self.lock.unlock()
            if wrote, let f = StallWatch.file { try? FileManager.default.removeItem(at: f) }    // 回来了：不是被关掉的
            guard let lag = HangRule.stuck(posted: now, now: ran, since: since, limit: self.limit) else { return }
            let c = HangCrumbs.shared.read(startedAt: now)
            let note = HangNote(seconds: lag, screen: c.screen, did: c.did, didAgo: c.ago, ended: true, app: StallWatch.version, at: at)
            if let f = StallWatch.testFile { self.q.async { self.keep(note, trail, in: f) }; return }
            MainActor.assumeIsolated { EarDiagSender.shared.stall(note) }
        }
    }

    /// 还卡着：在后台写一笔（主线程卡着，只能这儿写）
    private func note(seconds: Double, startedAt: Double, ended: Bool) {
        guard let f = StallWatch.file else { return }
        let c = HangCrumbs.shared.read(startedAt: startedAt)
        lock.lock(); let at = caught; lock.unlock()
        let n = HangNote(seconds: seconds, screen: c.screen, did: c.did, didAgo: c.ago, ended: ended, app: StallWatch.version, at: at)
        if let d = n.encoded() { try? d.write(to: f, options: .atomic) }
    }

    /// 界面测试：一回一行，毫秒打头
    private func keep(_ n: HangNote, _ trail: [String], in f: URL) {
        let line = Data("\(Int(n.seconds * 1000)) \(n.line)\n\(trail.dropFirst().map { "  · \($0)\n" }.joined())".utf8)
        if let h = try? FileHandle(forWritingTo: f) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: f) }
    }

    private static let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? ""
}

/// 922：盖满的页报一声自己是谁（卡顿诊断里写的界面名）。挂在那一页最外层：`.hangScreen("听力")`
private struct HangScreen: ViewModifier {
    let name: String
    @State private var before = "便签列表"

    func body(content: Content) -> some View {
        content
            .onAppear {
                let now = HangCrumbs.shared.now
                if now != name { before = now }
                HangCrumbs.shared.screen(name)
            }
            .onDisappear { HangCrumbs.shared.left(name, to: before) }
    }
}

extension View {
    func hangScreen(_ name: String) -> some View { modifier(HangScreen(name: name)) }
}
