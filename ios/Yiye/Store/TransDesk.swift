import Foundation
import NaturalLanguage
import Observation
import SwiftUI
import Translation
import UIKit
import YiyeKit
import YiyeOCR

// 388 翻译：工具箱里那一格的总管。三条路（直连 Claude → 大管家 → 手机系统翻译）、照片、翻过的、车间方言库。
// 问什么、回了什么、三条路的先后、方言库怎么改，都在 YiyeKit（Trans388.swift，有单测）；这儿只管寄、存、摆给界面。

enum TransRoute: Hashable { case photo, history, dialect }

/// 没翻成：一句给他看的，一句小字写哪条路为什么没通
struct TransTrouble: Equatable {
    var words: String
    var detail = ""
    /// 再翻一次也是这样（照片上没有要翻的）：不给「再翻一次」
    var settled = false
}

/// 拍的一张：排队 → 认字 → 等大脑 → 画回去。
/// 大图（两千五百多万个像素点、二十兆一张）只留着正看的、刚看过的，别的放盘上，点回来再读
@MainActor @Observable
final class TransShot: Identifiable {
    enum Step: Equatable { case waiting, reading, asking, done, failed(TransTrouble) }

    let id: UUID
    /// 拍下那一刻相机上选的语言（auto = 自己看）
    let tongue: String
    var picture: UIImage?
    var small: UIImage?
    var lines: [TransLine] = []
    var step: Step = .waiting
    var road: TransRoad?
    var entry: TransEntry?
    var painted: UIImage?
    /// 程序照片上的小标签在哪儿（painted 那张的像素）
    var tags: [TransTag] = []
    /// 寄给大脑的那份（小一号，传得快）
    @ObservationIgnored var jpeg: Data?
    /// 大图在盘上了
    @ObservationIgnored var kept = false
    @ObservationIgnored var prep: Task<Bool, Never>?
    @ObservationIgnored var work: Task<Void, Error>?
    /// 翻着的时候他切出去过：线多半断了，回来接着翻
    @ObservationIgnored var cut = false

    init(id: UUID = UUID(), picture: UIImage, tongue: String = TransTongue.auto) { self.id = id; self.picture = picture; self.tongue = tongue }

    var face: UIImage { picture ?? small ?? UIImage() }
    var busy: Bool { step == .waiting || step == .reading || step == .asking }
    var trouble: TransTrouble? { if case .failed(let t) = step { return t } else { return nil } }
}

@MainActor @Observable
final class TransDesk {
    static let shared = TransDesk()
    @ObservationIgnored weak var app: AppModel?

    /// 整页开着（RootView 里盖满）
    var open = false
    var path: [TransRoute] = []

    // 文字那一页
    var draft = ""
    private(set) var shown: TransEntry?
    private(set) var trouble: TransTrouble?
    /// 正在走哪条路；nil = 没在翻
    private(set) var road: TransRoad?
    /// 剪贴板里有没翻过的字（不看内容，不弹「允许粘贴」）
    private(set) var clip = false

    /// 译文自动拷进剪贴板的是哪一次：底下那行「已复制」
    private(set) var copied: UUID?

    // 照片那一页
    /// 大图摆的是哪张
    private(set) var shot: TransShot?
    /// 这一轮拍的，先拍的在前；排队、同时只翻一张都在 queue 里
    private(set) var roll: [TransShot] = []
    private(set) var queue = TransQueue()
    /// 相机上选的语言：选了一直用，直到改回自动
    var tongue: String = UserDefaults.standard.string(forKey: "yiye.transTongue") ?? TransTongue.auto {
        didSet { if !demo { UserDefaults.standard.set(tongue, forKey: "yiye.transTongue") } }
    }

    private(set) var book = TransBook()
    private(set) var dialect = DialectBook()

    enum Pack { case unknown, missing, fetching, ready }
    /// 离线语言包下了没有（没网时靠它）
    private(set) var pack = Pack.unknown
    /// 交给 .translationTask 的：有值就下包
    private(set) var packConfig: TranslationSession.Configuration?

    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var ticket = UUID()
    /// 关的时候摆着的是看过的结果：下回打开从头来（没翻的字、正在翻的、没看过的都留着）
    @ObservationIgnored private var stale = false
    /// 从底下那条「翻好了 · 看」进来的：别动摆着的东西
    @ObservationIgnored private var summoned = false
    /// 这一页开着（相机盖上来又收起时，别当成重新打开）
    @ObservationIgnored private var inside = false
    /// 上一次翻好的、当时带着哪些行话：点回去没改字又点「翻译」，直接摆回来，不再问一遍
    @ObservationIgnored private var last: (entry: TransEntry, dialect: [TransTerm])?

    /// 翻好那会儿他在别的 app 里，剪贴板写不进去：记着，回来补（那期间他自己拷了东西就算了）
    @ObservationIgnored private var owed: (entry: TransEntry, count: Int)?
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var lastPrep: Task<Bool, Never>?
    /// 最近看过的几张，大图留在手上
    @ObservationIgnored private var viewed: [UUID] = []
    @ObservationIgnored private var lastSnap = Date.distantPast
    /// 一轮最多几张；隔这么久没拍、都翻完了：算下一轮
    private static let rollCap = 30, rollGap: TimeInterval = 1800

    private struct Wait { var got = false; var result: ButlerResult? }
    /// 寄给大管家、等着回信的那几封
    @ObservationIgnored private var waits: [String: Wait] = [:]

    private enum Shelf { case cold, loading, ready }
    @ObservationIgnored private var shelf = Shelf.cold
    @ObservationIgnored private var mirrored = false
    /// 存过便签的：哪一次 → 哪条便签
    private var notes: [UUID: UUID] = [:]
    @ObservationIgnored private let io = DispatchQueue(label: "lab.qianshou.yiye.trans", qos: .utility)
    @ObservationIgnored private let cache = NSCache<NSString, UIImage>()
    @ObservationIgnored private var prompts: [TransMode: String] = [:]

    /// 等着的信（ButlerService 认回信用）：翻译的、要通行证的
    var waitingIDs: Set<String> { Set(waits.keys).union(ClaudeLine.shared.waitingIDs) }
    var busy: Bool { road != nil }
    /// 正摆着列表（翻过的、方言库）：底下没有那排按钮
    var listing: Bool { path.last == .history || path.last == .dialect }

    private init() {
        let c = NotificationCenter.default
        c.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { TransDesk.shared.away() }
        }
        c.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { TransDesk.shared.back() }
        }
    }

    private var demo: Bool { app?.demo != nil }
    private func t(_ k: String) -> String { app?.lang.t(k) ?? k }

    // ---------------------------------------------------------------- 开、关
    func opened() {
        guard !inside else { lookAtClip(); return }
        inside = true
        HangCrumbs.shared.screen("翻译")
        if demo { NetSense.shared.pretend(!UserDefaults.standard.bool(forKey: "YiyeTransOffline")) } else { NetSense.shared.start() }
        load()
        if !summoned {
            if stale { fresh() }
            if listing { path.removeLast() }
            if path.last == .photo, queue.idle, Date().timeIntervalSince(lastSnap) > TransDesk.rollGap { path = [] }      // 不然停在最后看的那张
        }
        stale = false
        summoned = false
        lookAtClip()
        guard !demo else { return }
        ClaudeLine.shared.warm("fanyi")
        checkPack()
    }

    func closed() {
        inside = false
        TransVoice.shared.stop()
        TransMic.shared.drop()
        stale = shown != nil
        HangCrumbs.shared.screen("便签列表")
    }

    /// 再来一条：都清掉
    func fresh() {
        cancel()
        draft = ""
        shown = nil
        trouble = nil
        copied = nil
    }

    /// 点原文：回去改
    func edit() {
        cancel()
        shown = nil
        trouble = nil
    }

    // ---------------------------------------------------------------- 剪贴板
    private static let clipKey = "yiye.transClip"

    func lookAtClip() {
        if demo { clip = UserDefaults.standard.bool(forKey: "YiyeTransClip"); return }
        let p = UIPasteboard.general
        clip = p.hasStrings && p.changeCount != UserDefaults.standard.integer(forKey: TransDesk.clipKey)
    }

    private func clipSeen() {
        if !demo { UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: TransDesk.clipKey) }
        clip = false
    }

    /// 点了粘贴：粘上就翻，不用再点一下
    func paste(_ s: String) {
        clipSeen()
        heard(s)
    }

    /// 说完松开：听到的字直接翻
    func heard(_ s: String) {
        guard !s.trimmed.isEmpty else { return }
        draft = s
        go()
    }

    func copy(_ s: String) {
        UIPasteboard.general.string = s
        clipSeen()                                           // 自己拷的不算「剪贴板里有新的」
        app?.show(t("trans.copied"), seconds: demo ? 10 : 2)              // UI 测试里多挂几秒：慢机器上两秒的等它看过来早没了
    }

    /// 翻成了外文：多半要发给别人，直接进剪贴板，松开话筒就能去粘
    private func hand(_ e: TransEntry) {
        guard e.mode == .text, !TransTongue.same(e.target, "zh") else { return }
        guard demo || UIApplication.shared.applicationState == .active else { owed = (e, UIPasteboard.general.changeCount); return }
        UIPasteboard.general.string = e.reply.text
        clipSeen()
        copied = e.id
    }

    // ---------------------------------------------------------------- 翻一段字
    func go() {
        let s = draft.trimmed
        guard !s.isEmpty else { return }
        cancel()
        draft = s
        shown = nil
        trouble = nil
        copied = nil
        owed = nil
        if let l = last, l.entry.source == s, l.entry.by != .system, Set(l.dialect) == Set(dialect.carried(for: s)) {
            shown = l.entry
            hand(l.entry)
            return
        }
        road = .api
        let mine = ticket
        work = Task {
            let hold = BackgroundHold("trans")
            defer { hold.end() }
            do {
                try await self.ready()
                // 贴的是程序单、刀具表：用机床那份提示词、那个模型。拿不准的照文字翻，大脑自己也认得出
                let mode: TransMode = TransText.looksCNC(s.components(separatedBy: "\n")) ? .cnc : .text
                // 翻成什么由大脑自己看：中文翻英文，别的翻中文；话里带一句「翻成日文」就照那句，那句不进译文
                let ask = TransAsk(mode: mode, target: TransTongue.auto, text: String(s.prefix(TransAsk.maxText)), dialect: self.dialect.carried(for: s))
                let got = try await self.translate(ask, photo: nil) { if self.ticket == mine { self.road = $0 } }
                guard self.ticket == mine else { return }
                let e = TransEntry(at: Date(), mode: mode, target: got.reply.target ?? TransText.target(for: s), source: s, reply: got.reply, by: got.road, offline: self.offline(got.road))
                self.keep(e)
                self.shown = e
                self.hand(e)
                self.last = (e, ask.dialect)
                self.rang("trans.textDone")
            } catch {
                guard self.ticket == mine else { return }
                if !(error is CancellationError) { self.trouble = self.words(error) }
            }
            self.road = nil
        }
    }

    func cancel() {
        ticket = UUID()
        work?.cancel()
        work = nil
        road = nil
    }

    /// 翻好了：轻轻震一下；这一页关着的，底下提一句，点「看」回来
    private func rang(_ key: String, _ look: (() -> Void)? = nil) {
        buzz()
        let photo = look != nil
        guard !open || (photo && path.last != .photo) else { return }
        stale = false
        app?.show(t(key), action: t("trans.look"), seconds: 6) { [weak self] in
            look?()
            self?.summoned = self?.open == false
            self?.open = true
            self?.app?.toast = nil
        }
    }

    private func buzz() { UINotificationFeedbackGenerator().notificationOccurred(.success) }

    private func offline(_ r: TransRoad) -> Bool? { r == .system ? !NetSense.shared.online : nil }

    // ---------------------------------------------------------------- 照片：拍一张排一张
    func start(_ img: UIImage, lines: [TransLine] = []) {
        if queue.idle, Date().timeIntervalSince(lastSnap) > TransDesk.rollGap { for s in roll { forget(s) } }
        while roll.count >= TransDesk.rollCap, let old = roll.first(where: { !$0.busy }) { forget(old) }          // 「翻过的」里都还在
        lastSnap = Date()
        let s = TransShot(picture: img, tongue: tongue)
        s.lines = lines
        join(s)
        show(s)
        if path.last != .photo { path.append(.photo) }
    }

    /// 排进这一轮：图先备好（缩小、认字），轮到了再问大脑
    private func join(_ s: TransShot) {
        roll.append(s)
        queue.add(s.id)
        s.step = .waiting
        prepare(s)
        pump()
    }

    /// 再翻一次
    func retry(_ s: TransShot) {
        guard !s.busy else { return }
        guard queue.mark(s.id) != nil else { join(s); return }
        queue.again(s.id)
        s.step = .waiting
        pump()
    }

    /// 点小图：大图换成它
    func show(_ s: TransShot) {
        shot = s
        viewed.removeAll { $0 == s.id }
        viewed.append(s.id)
        trim()
        dress(s)
    }

    /// 从这一轮里拿掉：排着队的就不翻了。翻好的在「翻过的」里还有
    func drop(_ s: TransShot) {
        guard let k = roll.firstIndex(where: { $0 === s }) else { return }
        let unfinished = s.entry == nil
        forget(s)
        if unfinished { book.remove(s.id); saveBook() }
        guard shot === s else { return }
        if let next = roll.indices.contains(k) ? roll[k] : roll.last { show(next) } else { shot = nil; path.removeAll { $0 == .photo } }
    }

    private func forget(_ s: TransShot) {
        roll.removeAll { $0 === s }
        queue.remove(s.id)
        viewed.removeAll { $0 == s.id }
        s.work?.cancel()
    }

    /// 排第几（正翻的算第 1）
    func place(_ s: TransShot) -> Int { (queue.ahead(s.id) ?? 0) + 1 }

    /// 大图只留正翻的和最近看过的三张，别的从盘上再读
    private func trim() {
        let near = Set(viewed.suffix(3))
        for s in roll where s.kept && !near.contains(s.id) && s !== shot && s.step != .reading && s.step != .asking && s.picture != nil {
            s.picture = nil
            s.painted = nil
        }
    }

    /// 点回来的：大图读回来，中文再画上去
    private func dress(_ s: TransShot) {
        guard s.picture == nil || (s.painted == nil && s.step == .done) else { return }
        Task {
            guard let cg = await self.big(s) else { return }
            if s.picture == nil { s.picture = UIImage(cgImage: cg) }
            guard s.painted == nil, s.step == .done, let e = s.entry else { return }
            let p = await self.paint(cg, e.lines, e.reply)
            guard s.painted == nil, s.step == .done else { return }
            s.tags = p.tags
            s.painted = p.image
            self.trim()
        }
    }

    private func big(_ s: TransShot) async -> CGImage? {
        if s.kept || s.entry != nil, let p = s.picture?.cgImage { return p }
        guard let u = pictures?.appendingPathComponent(photoName(s.id)) else { return s.picture?.cgImage }
        return await TransCook.load(u) ?? s.picture?.cgImage
    }

    private func paint(_ cg: CGImage, _ lines: [TransLine], _ reply: TransReply) async -> TransCook.Painted {
        await TransCook.paint(cg, lines, reply, tint: UIColor(TransMainStyle.deep).cgColor)
    }

    /// 备图：扶正缩小、写盘、认字。一张接一张来，不跟别的抢内存；不等大脑，排着队的时候就做完了
    private func prepare(_ s: TransShot) {
        let before = lastPrep
        let job = Task { () -> Bool in
            _ = await before?.value
            try? await self.ready()
            guard self.queue.mark(s.id) != nil else { return false }
            if s.jpeg == nil {
                guard let raw = s.picture, let c = await TransCook.photo(raw) else { return false }
                s.jpeg = c.post
                s.small = c.thumb.flatMap { UIImage(data: $0) }
                s.picture = UIImage(cgImage: c.cg)
                s.kept = await self.shelve(s.id, c)
            }
            if s.lines.isEmpty, let cg = await self.big(s) { s.lines = await TransCook.lines(cg) }
            self.trim()
            return true
        }
        s.prep = job
        lastPrep = job
    }

    /// 一张翻完接下一张。关了这一页、切到别的 app 都接着跑（系统给多久跑多久，不够的回来接着）
    private func pump() {
        guard runner == nil else { return }
        runner = Task {
            let hold = BackgroundHold("trans-photo")
            defer { hold.end() }
            while let id = self.queue.start() {
                guard let s = self.roll.first(where: { $0.id == id }) else { self.queue.remove(id); continue }
                await self.turn(s)
            }
            self.runner = nil
        }
    }

    private func turn(_ s: TransShot) async {
        s.cut = UIApplication.shared.applicationState == .background
        s.step = s.lines.isEmpty ? .reading : .asking
        s.road = .api
        let job = Task { try await self.translate(s) }
        s.work = job
        let r = await job.result
        s.work = nil
        s.road = nil
        switch queue.mark(s.id) {
        case .waiting?: s.step = .waiting; return                    // 切出去断了的：接着排，轮到再翻
        case .running?: break
        default: return                                              // 删掉了
        }
        switch r {
        case .success:
            queue.finish(s.id, ok: true)
            s.step = .done
        case .failure(let e):
            if s.cut, queue.resume(s.id) { s.step = .waiting; return }
            queue.finish(s.id, ok: false)
            let why = words(e)
            if s.entry != nil {                                      // 系统翻译顶的那份重问没成：旧的留着，提一句
                s.step = .done
                app?.show(why.words)
            } else {
                s.step = .failed(why)
                if !why.settled { shelveUndone(s) }
            }
        }
        trim()
        guard s.step == .done else { return }
        if queue.idle { rang("trans.photoDone") { [weak self] in self?.bring() } } else { buzz() }
    }

    private func translate(_ s: TransShot) async throws {
        try await ready()
        guard await s.prep?.value ?? true, let jpeg = s.jpeg else { throw TransError.said(t("trans.badPhoto")) }
        try Task.checkCancellation()
        s.step = .asking
        let words = s.lines.map(\.text), all = words.joined(separator: "\n")
        let ask = TransAsk(mode: TransText.looksCNC(words) ? .cnc : .photo, target: s.tongue, lines: s.lines, dialect: dialect.carried(for: all))
        var got = try await translate(ask, photo: jpeg) { s.road = $0 }
        try Task.checkCancellation()
        // 切出去那会儿线断了、系统翻译顶上的：不算数，回来再问一次大脑
        if got.road == .system, s.cut, NetSense.shared.online, queue.resume(s.id) { return }
        got.reply.text = got.reply.page(s.lines)
        guard let cg = await big(s) else { throw TransError.said(t("trans.badPhoto")) }
        let p = await paint(cg, s.lines, got.reply)
        try Task.checkCancellation()
        let e = TransEntry(id: s.id, at: Date(), mode: got.reply.cnc.isEmpty ? .photo : .cnc, target: got.reply.target ?? TransText.target(lines: words), source: all,
                           lines: s.lines, reply: got.reply, by: got.road, offline: offline(got.road), photo: photoName(s.id), thumb: thumbName(s.id))
        keep(e)
        s.entry = e
        s.tags = p.tags
        if s.picture == nil { s.picture = UIImage(cgImage: cg) }
        s.painted = p.image
    }

    /// 从提示条点回来：还是最后看的那张
    private func bring() { if shot != nil, path.last != .photo { path.append(.photo) } }

    /// 切出去了：正翻的记一笔「断过」；没翻完的先记进「翻过的」，app 被系统收走了也找得回来
    private func away() {
        for s in roll where s.busy {
            s.cut = true
            shelveUndone(s)
        }
    }

    private func back() {
        pump()
        if let o = owed {
            owed = nil
            if UIPasteboard.general.changeCount == o.count { hand(o.entry) }
        }
    }

    /// 没翻成的照片也留一条在「翻过的」里：有网了点开接着翻，不用重拍
    private func shelveUndone(_ s: TransShot) {
        guard s.kept, book.entry(s.id) == nil else { return }
        keep(TransEntry(id: s.id, at: Date(), mode: .photo, target: s.tongue, source: s.lines.map(\.text).joined(separator: "\n"), lines: s.lines,
                        reply: TransReply(text: ""), by: .system, photo: photoName(s.id), thumb: thumbName(s.id)))
    }

    // ---------------------------------------------------------------- 三条路
    private func translate(_ ask: TransAsk, photo: Data?, step: (TransRoad) -> Void) async throws -> (reply: TransReply, road: TransRoad) {
        if demo { return try await DemoTrans.translate(ask, step: step) }
        return try await TransRoad.run(step: step) { road in
            switch road {
            case .api: return try await self.viaClaude(ask, photo)
            case .butler: return try await self.viaButler(ask, photo)
            case .system: return try await self.viaPhone(ask)
            }
        }
    }

    /// 一、直连：中转站 /ai/messages
    private func viaClaude(_ ask: TransAsk, _ photo: Data?) async throws -> TransReply {
        let system = try prompt(ask.mode), parts = ask.parts(photo: photo), mode = ask.mode, wait = TransRoad.apiWait(ask.mode)
        let bare = mode != .text && ask.lines.isEmpty       // 手机一行都没认出来，大脑看了也说没有：那就是没有
        let line = ClaudeLine.shared
        return try await Patience.wait(wait) {
            try await line.run { relay in
                var conf: [String: String] = [:]
                do { conf = try await relay.conf("fanyi") } catch ClaudeRelayError.other(_) {}         // 模型表读不到：用默认的
                let json = try await relay.json(TransModels(conf).of(mode), system: system, parts: parts, timeout: wait)
                do { return try TransReply.parse(json, photo: photo != nil) } catch TransError.empty where bare { throw TransError.blank } catch TransError.plain where bare { throw TransError.blank }
            }
        }
    }

    /// 二、大管家：同一份请求寄信箱（ask=fanyi），先等一声「收到」，再等译文
    private func viaButler(_ ask: TransAsk, _ photo: Data?) async throws -> TransReply {
        guard let app else { throw TransError.away }
        let id = UUID().uuidString
        let req = ButlerRequest.trans(id: id, ask: ask, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        waits[id] = Wait()
        defer { waits[id] = nil }
        var files: [String: Data] = [:]
        if ask.mode != .text, let photo { files["\(MirrorFolder.attachName)/\(id.prefix(8)).jpg"] = photo }
        switch await app.butler.sendTrans(req, files: files) {
        case .sent(true): break
        case .sent(false), .noPair: throw TransError.away
        case .failed(let why): throw TransError.said(why)
        }
        let t0 = Date()
        while true {
            try await Task.sleep(nanoseconds: 150_000_000)
            let w = waits[id] ?? Wait()
            if let r = w.result { return try r.translation() }
            let s = Date().timeIntervalSince(t0)
            if !w.got && s > TransRoad.butlerGot { throw TransError.away }
            if s > TransRoad.butlerWait(ask.mode) { throw TransError.late }
        }
    }

    /// 信箱来的：要通行证的归 ClaudeLine，「收到」记一笔，译文交给等着的那位。等的人走了的（取消、超时）不管
    func answer(_ r: ButlerResult) {
        ClaudeLine.shared.answer(r)
        guard waits[r.id] != nil else { return }
        if r.stage == "got" { waits[r.id]?.got = true } else { waits[r.id]?.result = r }
    }

    /// 三、手机自己的系统翻译：一行一行翻，画得回照片
    private func viaPhone(_ ask: TransAsk) async throws -> TransReply {
        let photo = ask.mode != .text && !ask.lines.isEmpty
        let rows = photo ? ask.lines.map(\.text) : ask.text.components(separatedBy: "\n")
        let work = rows.enumerated().filter { TransText.worth($0.element) }
        guard !work.isEmpty else { throw TransError.empty }
        // 没指定语言的：大脑不在，手机自己看一眼翻成什么
        let target = ask.target != TransTongue.auto ? ask.target : photo ? TransText.target(lines: rows) : TransText.target(for: ask.text)
        let from = TransDesk.source(rows.joined(separator: "\n"), target: target), to = Locale.Language(identifier: target)
        switch await LanguageAvailability().status(from: from, to: to) {
        case .installed: break
        case .supported: throw TransError.noPack
        default: throw TransError.said(t("word.noPair"))
        }
        let session = TranslationSession(installedSource: from, target: to)
        let got = try await session.translations(from: work.map { .init(sourceText: $0.element, clientIdentifier: String($0.offset)) })
        var out = rows
        for r in got { if let k = r.clientIdentifier.flatMap(Int.init), out.indices.contains(k) { out[k] = r.targetText } }
        guard photo else { return try TransReply(text: out.joined(separator: "\n"), target: target).checked() }
        let blocks = zip(ask.lines, out).map { TransZh(i: $0.i, zh: $1) }
        return try TransReply(text: out.joined(separator: "\n"), blocks: blocks, target: target).checked()
    }

    /// 系统翻译要知道原文是什么话：翻成英文的当中文，别的让系统认一下，认不出当英文
    private static func source(_ s: String, target: String) -> Locale.Language {
        if TransTongue.same(target, "en") { return Locale.Language(identifier: "zh-Hans") }
        let seen = NLLanguageRecognizer.dominantLanguage(for: String(s.prefix(2000)))?.rawValue ?? "en"
        return Locale.Language(identifier: seen.hasPrefix("zh") && TransTongue.same(target, "zh") ? "en" : seen)
    }

    /// 提示词：跟大管家那头 prompts/fanyi_*.md 是同一份，开头那行说明去掉
    private func prompt(_ m: TransMode) throws -> String {
        if let p = prompts[m] { return p }
        let b = Bundle.main
        guard let u = b.url(forResource: m.rawValue, withExtension: "md", subdirectory: "fanyi") ?? b.url(forResource: m.rawValue, withExtension: "md"),
              let s = try? String(contentsOf: u, encoding: .utf8) else { throw TransError.said("提示词 \(m.rawValue) 没打进包里") }
        let p = TransAsk.prompt(s)
        prompts[m] = p
        return p
    }

    // ---------------------------------------------------------------- 没翻成
    private func words(_ e: Error) -> TransTrouble {
        guard case TransError.blocked(let why) = e else {
            if case TransError.blank = e { return TransTrouble(words: t("trans.noText"), settled: true) }
            if case TransError.plain = e { return TransTrouble(words: t("trans.plain"), settled: true) }
            if case TransError.said(let s) = e { return TransTrouble(words: s) }
            return TransTrouble(words: t("trans.down.all"), detail: e.localizedDescription)
        }
        let blank = why[.api] == "empty" && (why[.butler] == "empty" || why[.system] == "empty")
        if blank { return TransTrouble(words: t("trans.noText"), settled: true) }
        let key = NetSense.shared.online ? "trans.down.all" : (why[.system] == "nopack" ? "trans.down.noPack" : "trans.down.noNet")
        let colon = app?.lang.isZh == true ? "：" : ": "
        let detail = [("Claude", why[.api]), (t("trans.butler"), why[.butler])].compactMap { who, w in w.map { who + colon + reason($0) } }
        return TransTrouble(words: t(key), detail: NetSense.shared.online ? detail.joined(separator: " · ") : "")
    }

    private func reason(_ w: String) -> String {
        ["quota", "pass", "offline", "late", "empty", "away"].contains(w) ? t("trans.why." + w) : String(w.prefix(60))
    }

    // ---------------------------------------------------------------- 离线包
    private static let english = Locale.Language(identifier: "en"), chinese = Locale.Language(identifier: "zh-Hans")

    func checkPack() {
        Task {
            let s = await LanguageAvailability().status(from: TransDesk.english, to: TransDesk.chinese)
            self.pack = s == .supported ? .missing : .ready          // 这台机器压根不支持的也不提
        }
    }

    func fetchPack() {
        guard pack == .missing else { return }
        pack = .fetching
        packConfig = TranslationSession.Configuration(source: TransDesk.english, target: TransDesk.chinese)
    }

    func packRun(_ session: TranslationSession) async {
        try? await session.prepareTranslation()              // 系统弹它自己的下载提示
        packConfig = nil
        checkPack()
    }

    // ---------------------------------------------------------------- 存
    private var home: URL? {
        let fm = FileManager.default
        let base = demo ? fm.temporaryDirectory : fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let d = base?.appendingPathComponent(demo ? "trans-demo" : "翻译", isDirectory: true) else { return nil }
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 照片和小图：只在这台手机上，不进 iCloud 备份
    private var pictures: URL? {
        guard var d = home?.appendingPathComponent("图", isDirectory: true) else { return nil }
        if !FileManager.default.fileExists(atPath: d.path) {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            var v = URLResourceValues()
            v.isExcludedFromBackup = true
            try? d.setResourceValues(v)
        }
        return d
    }

    private func photoName(_ id: UUID) -> String { id.uuidString + ".jpg" }
    private func thumbName(_ id: UUID) -> String { id.uuidString + "-s.jpg" }

    private func load() {
        guard shelf == .cold else { return }
        guard !demo else {
            shelf = .ready
            DemoTrans.seed(&book, &dialect, pictures)
            return
        }
        shelf = .loading
        let b = home?.appendingPathComponent(TransDesk.bookName), d = home?.appendingPathComponent(DialectBook.fileName)
        io.async {
            let book = TransDesk.read(b) { j, x in try? j.decode(TransBook.self, from: x) }
            let words = TransDesk.read(d) { _, x in DialectBook.decode(x) }
            Task { @MainActor in self.loaded(book, words) }
        }
    }

    private static let bookName = "翻过的.json"

    /// 读一份；读得到、解不开的挪到旁边留着，别让新的盖掉
    nonisolated private static func read<T>(_ u: URL?, _ open: (JSONDecoder, Data) -> T?) -> T? {
        guard let u, let x = try? Data(contentsOf: u) else { return nil }
        let j = JSONDecoder()
        j.dateDecodingStrategy = .iso8601
        if let v = open(j, x) { return v }
        let aside = u.deletingPathExtension().appendingPathExtension("坏的.json")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: u, to: aside)
        return nil
    }

    private func loaded(_ old: TransBook?, _ words: DialectBook?) {
        if var b = old {
            for e in book.entries.reversed() { b.add(e) }
            book = b
        }
        if let w = words { dialect.merge(w) }
        shelf = .ready
        sweep()
        mirrorDialect()
    }

    /// 存的东西读完了没有（刚打开那几十毫秒）
    private func ready() async throws {
        load()
        while shelf != .ready { try await Task.sleep(nanoseconds: 20_000_000) }
    }

    private func saveBook() {
        guard !demo, shelf == .ready, let f = home?.appendingPathComponent(TransDesk.bookName) else { return }
        let b = book
        io.async {
            let e = JSONEncoder()
            e.dateEncodingStrategy = .iso8601
            if let d = try? e.encode(b) { try? d.write(to: f, options: .atomic) }
        }
    }

    /// 没有哪一条还用着的图：删掉（刚删的条目能撤销，所以等下回打开再扫）
    private func sweep() {
        guard !demo, let dir = pictures else { return }
        let used = book.files
        io.async {
            for n in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where !used.contains(n) {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(n))
            }
        }
    }

    /// 大图、小图写盘；写成了才敢把内存里那份放掉
    private func shelve(_ id: UUID, _ c: TransCook.Photo) async -> Bool {
        guard let dir = pictures else { return false }
        cache.removeObject(forKey: thumbName(id) as NSString)
        let big = dir.appendingPathComponent(photoName(id)), small = dir.appendingPathComponent(thumbName(id)), io = self.io
        return await withCheckedContinuation { k in
            io.async {
                let fm = FileManager.default
                if let d = c.thumb, !fm.fileExists(atPath: small.path) { try? d.write(to: small, options: .atomic) }
                if !fm.fileExists(atPath: big.path) { try? c.full.write(to: big, options: .atomic) }
                k.resume(returning: fm.fileExists(atPath: big.path))
            }
        }
    }

    private func keep(_ e: TransEntry) {
        book.add(e)
        saveBook()
        guard !e.reply.text.isEmpty else { return }
        var d = dialect
        d.touch(e.source, now: Date())
        let added = e.reply.isCNC ? d.autoPut(e.reply.terms, now: Date()) : 0     // 420 跟 CNC 有关的常用词自己收进库
        if d != dialect { dialect = d; saveDialect(mirror: added > 0) }          // 只是记一笔「刚用过」不往 iCloud 抄；收了新词要抄
    }

    func thumb(_ e: TransEntry) -> UIImage? {
        guard let n = e.thumb else { return nil }
        if let i = cache.object(forKey: n as NSString) { return i }
        guard let u = pictures?.appendingPathComponent(n), let i = UIImage(contentsOfFile: u.path) else { return nil }
        cache.setObject(i, forKey: n as NSString)
        return i
    }

    // ---------------------------------------------------------------- 翻过的
    /// 点开一条：文字回到那次结果，照片再摆一遍；没翻成的照片接着翻
    func look(_ e: TransEntry) {
        guard let n = e.photo else {
            fresh()
            draft = e.source
            shown = e
            path = []
            return
        }
        if let s = roll.first(where: { $0.id == e.id }) {              // 就是这一轮里的
            show(s)
            path.append(.photo)
            return
        }
        guard let u = pictures?.appendingPathComponent(n), let img = UIImage(contentsOfFile: u.path), img.cgImage != nil else {
            app?.show(t("trans.photoGone"))
            return
        }
        let s = TransShot(id: e.id, picture: img, tongue: e.reply.text.isEmpty ? e.target : TransTongue.auto)
        s.lines = e.lines
        s.kept = true
        s.small = thumb(e)
        if e.reply.text.isEmpty { join(s) } else { s.entry = e; s.step = .done }
        show(s)
        path.append(.photo)
    }

    func remove(_ e: TransEntry) {
        book.remove(e.id)
        saveBook()
        app?.show(t("trans.deleted"), action: t("toast.undo"), seconds: 5) { [weak self] in
            self?.book.putBack(e)
            self?.saveBook()
            self?.app?.toast = nil
        }
    }

    /// 存成便签：只存字（译文、每把刀、原文），进「翻译」夹子。照片不跟着进：便签会抄到 iCloud，照片只留在这一页
    func note(_ e: TransEntry) {
        guard let app else { return }
        if let id = notes[e.id], let n = app.note(id), !n.trashed { app.show(t("trans.savedAlready"), seconds: 2); return }
        let n = Note()
        n.markdown = e.markdown(tools: t("trans.tools"), original: t("trans.original"))
        n.folder = app.folderNamed("翻译")
        app.context.insert(n)
        try? app.context.save()
        app.mirror.saveSoon(n, attachments: app.attachments)
        notes[e.id] = n.id
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        app.show(t("trans.savedNote"), seconds: 3)
    }

    func noted(_ e: TransEntry) -> Bool { notes[e.id] != nil }

    /// 译好的那张存相册
    func album(_ s: TransShot) {
        guard let app, let d = (s.painted ?? s.face).jpegData(compressionQuality: 0.92) else { return }
        BotPictures.keep(data: d, demo: demo, app: app)
    }

    /// 长按一个英文词 →「加进生词」：走听力那条「不会」
    func word(_ w: String) {
        app?.markWord(w, .learning, note: shown?.id ?? shot?.id ?? UUID())
        if demo, let app { app.show(app.lang.f("word.learning", w), seconds: 10) }
    }

    // ---------------------------------------------------------------- 车间方言库
    private func changeDialect(_ say: String, _ edit: (inout DialectBook) -> Void) {
        let before = dialect
        edit(&dialect)
        saveDialect()
        app?.show(say, action: t("toast.undo"), seconds: 5) { [weak self] in
            self?.dialect = before
            self?.saveDialect()
            self?.app?.toast = nil
        }
    }

    /// 结果底下点「收进方言库」
    func learn(_ terms: [TransTerm]) {
        guard let app, let first = terms.first else { return }
        let say = terms.count == 1 ? app.lang.f("trans.learned", first.from) : app.lang.f("trans.learnedMany", terms.count)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        changeDialect(say) { d in for x in terms { d.put(x.from, x.to, note: x.note ?? "", now: Date()) } }
    }

    func saveWord(_ old: DialectWord?, _ from: String, _ to: String, _ note: String) {
        if let old { dialect.edit(old.from, from, to, note: note, now: Date()) } else { dialect.put(from, to, note: note, now: Date()) }
        saveDialect()
    }

    func removeWord(_ w: DialectWord) {
        guard let app else { return }
        changeDialect(app.lang.f("trans.dialect.removed", w.from)) { $0.remove(w.from, now: Date()) }
    }

    private func saveDialect(mirror: Bool = true) {
        if mirror { mirrored = false; mirrorDialect() }
        guard !demo, shelf == .ready, let f = home?.appendingPathComponent(DialectBook.fileName) else { return }
        let d = dialect
        io.async { try? d.encoded().write(to: f, options: .atomic) }
    }

    /// 跟着 ONE 原有的备份走：镜像文件夹（iCloud 云盘「一叶笺/」）里放一份 车间方言库.json，设置里「从文件夹导入」会读回来
    private func mirrorDialect() {
        guard !mirrored, let app, let folder = app.mirror.folder, !dialect.words.isEmpty || !dialect.gone.isEmpty else { return }
        mirrored = true
        let d = dialect
        app.mirror.queue.async { try? folder.fs.write(d.encoded(), to: folder.url(DialectBook.fileName)) }
    }

    /// 从文件夹导入时读回来的那份
    func adopt(_ d: DialectBook) {
        load()
        dialect.merge(d)
        saveDialect()
    }
}

/// 不占主线程的几件：扶正缩小、认字、画回去
enum TransCook {
    /// full 存盘的、post 寄给大脑的（小一号）
    struct Photo: @unchecked Sendable { let cg: CGImage; let full: Data; let post: Data; let thumb: Data? }
    struct Painted: @unchecked Sendable { let image: UIImage?; let tags: [TransTag] }
    private struct Plate: @unchecked Sendable { let cg: CGImage }
    private struct Tint: @unchecked Sendable { let color: CGColor }
    private struct Dish: @unchecked Sendable { let image: UIImage? }

    /// 寄给大脑的长边、压多狠：403 拿 20 张照片比过，2576（1.2 MB）和 1200（0.1 MB）认字、译文分不出高低，回得快一截
    static let post = (edge: CGFloat(1200), quality: CGFloat(0.7))

    /// 扶正、缩到长边 2576 存着（画中文、放大看用）；寄给大脑的另压一份小的；顺手出一张小图
    static func photo(_ img: UIImage) async -> Photo? {
        await Task.detached(priority: .userInitiated) { () -> Photo? in
            let (w, h) = BrainImage.resizedSize(Int((img.size.width * img.scale).rounded()), Int((img.size.height * img.scale).rounded()))
            guard w > 0, h > 0 else { return nil }
            let big = draw(img, CGSize(width: w, height: h))
            func shrink(_ k: CGFloat) -> UIImage { draw(big, CGSize(width: (CGFloat(w) * k).rounded(), height: (CGFloat(h) * k).rounded())) }
            guard let cg = big.cgImage, let full = big.jpegData(compressionQuality: 0.85),
                  let sent = shrink(min(1, post.edge / CGFloat(max(w, h)))).jpegData(compressionQuality: post.quality) else { return nil }
            return Photo(cg: cg, full: full, post: sent, thumb: shrink(180 / CGFloat(min(w, h))).jpegData(compressionQuality: 0.8))
        }.value
    }

    /// 存着的大图读回来（当场解开，别拖到主线程上画的时候）
    static func load(_ u: URL) async -> CGImage? {
        await Task.detached(priority: .userInitiated) { () -> Plate? in
            guard let i = UIImage(contentsOfFile: u.path), let cg = (i.preparingForDisplay() ?? i).cgImage else { return nil }
            return Plate(cg: cg)
        }.value?.cg
    }

    /// 相册里挑的：按大脑看图的尺寸直接解出来（几千万像素的不整张摊开），顺手扶正
    static func open(_ data: Data) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { () -> Dish in
            guard let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                                                        kCGImageSourceShouldCacheImmediately: true,
                                                                        kCGImageSourceThumbnailMaxPixelSize: BrainImage.edge * 2] as CFDictionary)
            else { return Dish(image: nil) }
            return Dish(image: UIImage(cgImage: cg))
        }.value.image
    }

    private static func draw(_ img: UIImage, _ size: CGSize) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        f.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
    }

    static func lines(_ cg: CGImage) async -> [TransLine] {
        let p = Plate(cg: cg)
        return await Task.detached(priority: .userInitiated) { (try? await VisionOCR.lines(p.cg)) ?? [] }.value
    }

    static func paint(_ cg: CGImage, _ lines: [TransLine], _ reply: TransReply, tint: CGColor) async -> Painted {
        let p = Plate(cg: cg), ink = Tint(color: tint)
        return await Task.detached(priority: .userInitiated) {
            let r = TransPainter.paint(p.cg, lines: lines, reply: reply, tint: ink.color)
            return Painted(image: r.map { UIImage(cgImage: $0.image) }, tags: r?.tags ?? [])
        }.value
    }
}
