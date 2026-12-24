import Foundation
import Observation
import SwiftUI
import UIKit
import YiyeKit

// 427 简写资料：工具箱里那一格的总管。他传一本书（电子书、PDF、文档），大管家拆章；他挑章，大管家一段一段写、配音、送进听力。
// 手机这头只管：把文件寄过去（PDF 先在手机上读出字）、挑章、摆进度、停 / 接着来 / 扔。长活都在电脑上，手机关了也不停。
// 信的格式、回信怎么读、价钱怎么估都在 YiyeKit（Book427.swift，有单测）。

@MainActor @Observable
final class BookDesk {
    static let shared = BookDesk()
    weak var app: AppModel?

    /// 页面开着（RootView 里盖满）
    var open = false
    /// 大管家最后一次说的书和各章走到哪了（存在手机上，没连上也看得到）
    private(set) var status = BookStatus()
    /// 传上去的书：读字中、寄出中、等回话、没读出来
    private(set) var uploads: [BookUpload] = []
    /// 正看着哪一本的章节表
    var shown: String?
    /// 507：勾的章、段、要重做的段按书各存一份（bid → BookPicks，存在手机上），进出别的书不清
    private(set) var picks: [String: BookPicks] = [:]
    private var shownPicks: BookPicks { picks[shown ?? ""] ?? BookPicks() }
    /// 章节表里勾的章（正看着的这一本）
    var chosen: Set<Int> { shownPicks.chosen }
    /// 444：章里挑了做哪几段（章号 → 段号）；没挑某几段的章不在里面
    var chosenParts: [Int: Set<Int>] { shownPicks.parts }
    /// 476：摘了 ✓ 的做好的段（章号 → 段号）：走底下「开写」，只重做这几段
    var redoParts: [Int: Set<Int>] { shownPicks.redo }
    var refreshing = false
    var lastAsk: Date?
    /// 437：他上次点的模型家族（存在手机上，选了就一直用，直到他再换）；名单里没有了就回大管家说的默认
    private var savedModel: String? = UserDefaults.standard.string(forKey: "book437.model")
    /// 现在选的模型家族
    var model: String { BookModelChoice.resolve(saved: savedModel, status: status) }
    /// 能选的几个（大管家每天问一次 Anthropic，出新模型自己多一项）
    var modelOptions: [BookModel] { BookModelChoice.options(status) }

    func choose(_ family: String) {
        savedModel = family
        UserDefaults.standard.set(family, forKey: "book437.model")
    }

    /// 441：挑毛病的模型家族（存在手机上，选了就一直用，直到他再换；大管家默认 Fable 5.2，调不通的灰着、退回 Opus）
    private var savedReview: String? = UserDefaults.standard.string(forKey: "book441.review")
    var review: String { BookModelChoice.resolveReview(saved: savedReview, status: status) }

    func chooseReview(_ family: String) {
        savedReview = family
        UserDefaults.standard.set(family, forKey: "book441.review")
    }

    /// 443：写稿、挑毛病各选哪一档（高 / 超高 / 最高）：存在手机上，选了就一直用，直到他再换；名单里没有了就回大管家说的默认（高）
    private var savedEffort: String? = UserDefaults.standard.string(forKey: "book443.effort")
    private var savedReviewEffort: String? = UserDefaults.standard.string(forKey: "book443.reviewEffort")
    var effort: String { BookEffortChoice.resolve(saved: savedEffort, status: status) }
    var reviewEffort: String { BookEffortChoice.resolveReview(saved: savedReviewEffort, status: status) }
    /// 能选的几档（大管家说了算）
    var effortOptions: [BookEffort] { BookEffortChoice.options(status) }

    func chooseEffort(_ id: String) {
        savedEffort = id
        UserDefaults.standard.set(id, forKey: "book443.effort")
    }

    func chooseReviewEffort(_ id: String) {
        savedReviewEffort = id
        UserDefaults.standard.set(id, forKey: "book443.reviewEffort")
    }

    /// 516：谁来写，API 还是施工队（整个书架一个，存在手机上）。大管家没说过这回事（老版本）= nil，不显示开关
    private var minePay: BookPay? = UserDefaults.standard.data(forKey: "book516.pay").flatMap { try? JSONDecoder().decode(BookPay.self, from: $0) }
    var pay: BookPay? { BookPay.current(mine: minePay, said: status.pay) }
    /// 施工队在写：不花 API 的钱，价钱都不摆
    var free: Bool { pay?.side == .crew }

    /// 点下去马上变，信随后寄；信还没到、别的信先到，都以最后一次拨的为准（pay_at）
    func choosePay(_ side: BookPay.Side) {
        guard let now = pay, now.side != side else { return }
        let p = BookPay.tapped(side, now: Date().timeIntervalSince1970, after: now)
        minePay = p
        if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: "book516.pay") }
        post(BookAsk(op: "pay"))
    }

    /// 516：每封信都带上他眼前看到的那一边
    private func paid(_ ask: BookAsk) -> BookAsk {
        guard ["pay", "pick", "next", "redo", "go", "status"].contains(ask.op) else { return ask }
        var a = ask
        a.set(pay: pay)
        return a
    }

    /// 等回话的信（ButlerService 认回信用）：传书的 + 手机没问就推来的也认 stage
    var waitingIDs: Set<String> { Set(uploads.filter { $0.step == .waiting || $0.step == .sending }.map(\.id)).union(asked) }
    @ObservationIgnored private var asked: Set<String> = []
    /// 大管家说「没有这本书」时，重传完要接着挑的章
    @ObservationIgnored private var redo: [String: [Int]] = [:]
    /// ……和那几章各自用的模型
    @ObservationIgnored private var redoModels: [String: [String: String]] = [:]
    @ObservationIgnored private var loop: Task<Void, Never>?

    /// 电脑不在线时信箱会把信转给掌机（20 秒后）。两台各记各的书，回信带 host；手机把各台说的并在一起摆，哪台说了算哪台那几本
    @ObservationIgnored private var byHost: [String: [BookInfo]] = [:]

    private let statusKey = "book427.status", uploadsKey = "book427.uploads", hostsKey = "book427.hosts", picksKey = "book507.picks"

    private init() {
        if let d = UserDefaults.standard.data(forKey: picksKey), let p = try? JSONDecoder().decode([String: BookPicks].self, from: d) { picks = p }
        if let d = UserDefaults.standard.data(forKey: statusKey), let s = try? JSONDecoder().decode(BookStatus.self, from: d) { status = s }
        if let d = UserDefaults.standard.data(forKey: uploadsKey), let u = try? JSONDecoder().decode([BookUpload].self, from: d) { uploads = u }
        if let d = UserDefaults.standard.data(forKey: hostsKey), let h = try? JSONDecoder().decode([String: [BookInfo]].self, from: d) { byHost = h }
        else { byHost = ["": status.books] }
        // 上次读到一半 / 寄到一半关掉的：没有半截的活可续，标成没传成，他点一下重传
        for i in uploads.indices where uploads[i].step == .reading || uploads[i].step == .sending {
            uploads[i].step = .failed
            uploads[i].error = "没传完，再点一下"
        }
    }

    private var demo: Bool { app?.demo != nil }
    private func t(_ k: String) -> String { app?.lang.t(k) ?? k }
    private func say(_ s: String) { app?.show(s, seconds: 5) }

    // ---------------------------------------------------------------- 开关
    func opened() {
        if let n = shown, !status.books.contains(where: { $0.bid == n }) { shown = nil }
        refresh()
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, self.open else { return }
                if self.status.books.contains(where: { $0.state == "working" }) || self.uploads.contains(where: { $0.step == .waiting }) { self.refresh() }
            }
        }
    }

    func closed() { loop?.cancel(); loop = nil }

    /// 477：「去听」：收掉这一页，开听力的「书」那一栏，停在这本书上（两张整页不能叠着开，等这张收完再开）
    @ObservationIgnored private var thenListen: String?

    func listen(_ book: BookInfo) {
        thenListen = book.bid
        open = false
    }

    func dismissed() {
        guard let bid = thenListen else { return }
        thenListen = nil
        app?.listening = ListenOpen(book: bid)
    }

    /// 问大管家现在各本书走到哪了
    func refresh() {
        guard !demo, let app else { return }
        let id = UUID().uuidString
        asked.insert(id)
        refreshing = true
        lastAsk = Date()
        // 477：大管家说送了、这台手机从没收到过的，问进度时顺带说一声，它补寄
        let got = Set(app.settings.deliveredIDs)
        let missing = status.books.flatMap(\.chapters).flatMap(\.ids).filter { !$0.isEmpty && !got.contains($0) }
        Task {
            _ = await app.butler.sendBook(req(id, paid(BookAsk(op: "status", missing: missing.isEmpty ? nil : missing))))
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            asked.remove(id)
            refreshing = false
        }
    }

    private func req(_ id: String, _ ask: BookAsk) -> ButlerRequest {
        ButlerRequest.book(id: id, ask: ask, at: ISOTime.string(Date()), app: ButlerService.appVersion)
    }

    // ---------------------------------------------------------------- 传书
    /// 文件选好了（文件选择器、从别的 App「用 ONE 打开」都走这里）
    func add(_ url: URL) {
        let name = url.lastPathComponent
        guard BookFormats.accepted(name: name) else { say(t("book.badKind")); return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0 else { say(t("book.empty")); return }
        if BookFormats.tooBig(size) { say(t("book.tooBig")); return }
        // 手机留一份：大管家那头把书清掉了，不用他再选一遍
        let id = UUID().uuidString
        let keep = String(id.prefix(8)) + "-" + name
        guard let dest = Self.folder()?.appendingPathComponent(keep), (try? FileManager.default.copyItem(at: url, to: dest)) != nil else {
            say(t("book.empty"))
            return
        }
        let up = BookUpload(id: id, name: name, file: keep, step: .reading)
        uploads.insert(up, at: 0)
        save()
        send(id)
    }

    /// 别的 App 里「用 ONE 打开」来的：直接进「简写资料」页并传上去
    func addShared(_ url: URL) {
        open = true
        add(url)
    }

    /// 重传一份（点了「再试」，或大管家说没有这本书）
    func retry(_ id: String) {
        guard let i = uploads.firstIndex(where: { $0.id == id }) else { return }
        uploads[i].step = .reading
        uploads[i].error = nil
        uploads[i].locked = false
        uploads[i].at = Date()
        save()
        send(id)
    }

    func discard(_ id: String) {
        guard let i = uploads.firstIndex(where: { $0.id == id }) else { return }
        remove(file: uploads[i].file)
        uploads.remove(at: i)
        save()
    }

    private func send(_ id: String) {
        guard let app, let i = uploads.firstIndex(where: { $0.id == id }) else { return }
        let up = uploads[i]
        guard let url = Self.folder()?.appendingPathComponent(up.file) else { return }
        Task {
            var bytes: Data
            var name = up.name
            if BookFormats.isPDF(name: up.name) {
                do {
                    bytes = try await BookPDF.read(url) { page, pages in
                        self.edit(id) { $0.page = page; $0.pages = pages }
                    }
                } catch let e as BookPDF.Fail {
                    self.edit(id) { $0.step = .failed; $0.locked = e.locked; $0.error = e.locked ? self.t("book.locked") : e.words }
                    return
                } catch {
                    self.edit(id) { $0.step = .failed; $0.error = error.localizedDescription }
                    return
                }
                name += ".json"
            } else {
                guard let d = try? Data(contentsOf: url) else { self.edit(id) { $0.step = .failed; $0.error = self.t("book.empty") }; return }
                bytes = d
            }
            if BookFormats.tooBig(bytes.count) { self.edit(id) { $0.step = .failed; $0.error = self.t("book.tooBig") }; return }
            self.edit(id) { $0.step = .sending }
            let ask = BookAsk(op: "open", name: name)
            switch await app.butler.sendBook(self.req(id, ask), files: ["book": bytes]) {
            case .sent(let here):
                self.edit(id) { $0.step = .waiting; $0.at = Date() }
                if !here { self.say(self.t("book.away")) }
            case .noPair:
                self.edit(id) { $0.step = .failed; $0.error = self.t("book.noPair") }
            case .failed(let why):
                self.edit(id) { $0.step = .failed; $0.error = why }
            }
        }
    }

    private func edit(_ id: String, _ f: (inout BookUpload) -> Void) {
        guard let i = uploads.firstIndex(where: { $0.id == id }) else { return }
        f(&uploads[i])
        save()
    }

    // ---------------------------------------------------------------- 挑章
    /// 改一本书的勾，改完就存；清空了的那本不占地方
    private func editPicks(_ bid: String?, _ f: (inout BookPicks) -> Void) {
        guard let bid else { return }
        var p = picks[bid] ?? BookPicks()
        f(&p)
        picks[bid] = p.isEmpty ? nil : p
        if let d = try? JSONEncoder().encode(picks) { UserDefaults.standard.set(d, forKey: picksKey) }
    }

    func toggle(_ n: Int) { editPicks(shown) { $0.toggle(n) } }

    /// 444：点一章里的某一段。476：做好的段摘 ✓ = 要重做，不勾章、不寄信
    func togglePart(_ ch: BookChapter, _ k: Int) { editPicks(shown) { $0.togglePart(ch, k) } }

    /// 476：这本书里摘了 ✓、现在还是「做好了」的段（章号 → 段号）
    func redoPicks(_ book: BookInfo) -> [Int: Set<Int>] { picks[book.bid]?.redoPicks(book.chapters) ?? [:] }

    func chosenSum(_ book: BookInfo) -> BookCost.Sum {
        chosenSum(book, model: model, review: review)
    }

    /// 437：挑的这几章换成某个模型写要多少（选模型那一排每一格底下写的）。441：加上现在选的挑毛病那一头
    func chosenSum(_ book: BookInfo, model: String) -> BookCost.Sum {
        chosenSum(book, model: model, review: review)
    }

    /// 441：挑毛病那一排每一格底下写的：写稿的按现在选的、挑毛病的换成这个。443：两头各按现在选的档位算
    func chosenSum(_ book: BookInfo, model: String, review: String) -> BookCost.Sum {
        let mine = picks[book.bid] ?? BookPicks()
        let sum = BookCost.sum(book.chapters.filter { mine.chosen.contains($0.n) }, model: model, review: review, prices: status.models,
                               effort: effort, reviewEffort: reviewEffort, partPicks: mine.parts)
        return BookCost.adding(redo: redoPicks(book), to: sum, chapters: book.chapters, chosen: mine.chosen, model: model, review: review,
                               prices: status.models, effort: effort, reviewEffort: reviewEffort)
    }

    /// 443：一章都没勾时格子底下写的：这本书一段平均多少钱（写稿用这个模型、挑毛病用这个，档位按现在选的）；算不出 = nil
    func partCost(_ book: BookInfo, model: String, review: String) -> Double? {
        BookCost.partUSD(book, model: model, effort: effort, review: review, reviewEffort: reviewEffort)
    }

    /// 全选还没写完的
    func selectAll(_ book: BookInfo) { editPicks(book.bid) { $0.selectAll(book) } }

    /// 476：「开写」：挑上的没做的段寄 pick，摘了 ✓ 的段一段一封 redo。
    /// pick 要先到：大管家收 pick 会把这一章「只做哪几段」整个换掉，后到的 redo 才往里添，反过来重做那段就丢了
    func start(_ book: BookInfo) {
        let redos = redoPicks(book)
        let new = pickLetter(book)
        var letters = new.map { [$0] } ?? []
        for (n, set) in redos.sorted(by: { $0.key < $1.key }) { letters += redoLetters(book, chapter: n, parts: set.sorted()) }
        editPicks(book.bid) { $0 = BookPicks() }          // 507：只清这一本的
        guard !letters.isEmpty else { return }
        post(letters)
        say(t(new == nil ? "book.redo.said" : "book.picked"))
    }

    private func pickLetter(_ book: BookInfo) -> BookAsk? {
        let mine = self.picks[book.bid] ?? BookPicks()
        let list = mine.chosen.sorted()
        guard !list.isEmpty else { return nil }
        let picks = mine.parts.filter { list.contains($0.key) }
        let m = model, rv = review, ef = effort, ref = reviewEffort
        // 先在手机上画出「排上了」，回信再校正（441：每一段开工用他当时选的模型，所以这回选的马上算数）
        editBook(book.bid) { b in
            for i in b.chapters.indices where list.contains(b.chapters[i].n) && b.chapters[i].pickable {
                b.chapters[i].picked = true
                b.chapters[i].model = m
                b.chapters[i].review = rv
                b.chapters[i].effort = ef
                b.chapters[i].reviewEffort = ref
                if let p = picks[b.chapters[i].n] { b.chapters[i].only = p.sorted() }
                if b.chapters[i].state == "none" { b.chapters[i].state = "queued" }
            }
            if b.state == "idle" { b.state = "working" }
        }
        // 437：每一章带着挑的模型走（每章可以不一样：今天挑这几章用 Sonnet，明天挑那几章用 Haiku）。441：挑毛病的跟着一起说
        var models: [String: String] = [:]
        for n in list { models[String(n)] = m }
        var parts: [String: [Int]] = [:]
        for (n, set) in picks { parts[String(n)] = set.sorted() }
        return BookAsk(op: "pick", bid: book.bid, chapters: list, models: models, review: rv, effort: ef, reviewEffort: ref, parts: parts.isEmpty ? nil : parts)
    }

    /// 441：「接着来」：等着的章（chapter 不给 = 所有等着的）各再做一段；rest = 「剩下的都做」。带上他现在选的两个模型
    func next(_ book: BookInfo, chapter: Int? = nil, rest: Bool = false) {
        let list = book.waiting.map(\.n).filter { chapter == nil || $0 == chapter }
        guard !list.isEmpty else { return }
        let m = model, rv = review, ef = effort, ref = reviewEffort
        editBook(book.bid) { b in
            for i in b.chapters.indices where list.contains(b.chapters[i].n) {
                b.chapters[i].state = "queued"
                b.chapters[i].model = m
                b.chapters[i].review = rv
                b.chapters[i].effort = ef
                b.chapters[i].reviewEffort = ref
            }
            b.state = "working"
        }
        post(BookAsk(op: "next", bid: book.bid, chapters: list, model: m, review: rv, rest: rest, effort: ef, reviewEffort: ref))
        say(t("book.next.said"))
    }

    /// 441：章底下的「重写第 N 段」（一段都没摘 ✓ 时）：最近送进听力的那段
    func redo(_ book: BookInfo, chapter: BookChapter) {
        guard let k = chapter.lastPart else { return }
        post(redoLetters(book, chapter: chapter.n, parts: [k]))
        say(t("book.redo.said"))
    }

    /// 重做这几段：照现在选的两个模型从头再走一遍，新的换掉旧的；回信来以前手机上先画成「排着队」
    private func redoLetters(_ book: BookInfo, chapter n: Int, parts: [Int]) -> [BookAsk] {
        let m = model, rv = review, ef = effort, ref = reviewEffort
        editBook(book.bid) { b in
            guard let i = b.chapters.firstIndex(where: { $0.n == n }) else { return }
            var ch = b.chapters[i]
            if ch.partStates.isEmpty { ch.partStates = (1...max(1, ch.parts)).map { $0 <= ch.sent ? "done" : "none" } }
            for k in parts where ch.partStates.indices.contains(k - 1) { ch.partStates[k - 1] = "queued" }
            if ch.state != "working" { ch.state = "queued" }
            ch.model = m
            ch.review = rv
            ch.effort = ef
            ch.reviewEffort = ref
            b.chapters[i] = ch
            b.state = "working"
        }
        return parts.map { BookAsk(op: "redo", bid: book.bid, model: m, review: rv, chapter: n, part: $0, effort: ef, reviewEffort: ref) }
    }

    func control(_ book: BookInfo, _ op: String) {
        editBook(book.bid) { $0.state = op == "stop" ? "paused" : "working" }
        post(BookAsk(op: op, bid: book.bid, effort: op == "go" ? effort : nil, reviewEffort: op == "go" ? reviewEffort : nil))   // 443：停下的书点「接着来」带上现在选的档位（想太久停下的，换低一档再来）
    }

    func drop(_ book: BookInfo) {
        status.books.removeAll { $0.bid == book.bid }
        for k in byHost.keys { byHost[k]?.removeAll { $0.bid == book.bid } }
        shown = nil
        editPicks(book.bid) { $0 = BookPicks() }
        if let u = uploads.first(where: { $0.bid == book.bid }) { discard(u.id) }
        persistStatus()
        post(BookAsk(op: "drop", bid: book.bid))
    }

    /// 界面测试用：演示模式里寄不出信，带了 -YiyeBookProbe YES 就把「本来要寄的那封信」的 book 块写在这儿（页上有个看不见的小字读它）
    private(set) var letterProbe = ""

    private func post(_ ask: BookAsk) { post([ask]) }

    /// 一封寄完才寄下一封（顺序要紧，见 start）
    private func post(_ list: [BookAsk]) {
        let asks = list.map(paid)
        if demo {
            if UserDefaults.standard.bool(forKey: "YiyeBookProbe") {
                let e = JSONEncoder()
                e.outputFormatting = [.sortedKeys]
                letterProbe = asks.compactMap { try? String(data: e.encode($0), encoding: .utf8) }.joined(separator: "\n")
            }
            return
        }
        guard let app else { return }
        let letters = asks.map { (UUID().uuidString, $0) }
        for (id, _) in letters { asked.insert(id) }
        Task {
            var away = false
            for (id, ask) in letters {
                if case .sent(false) = await app.butler.sendBook(req(id, ask)) { away = true }
            }
            if away { say(t("book.away")) }
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            for (id, _) in letters { asked.remove(id) }
        }
    }

    private func editBook(_ bid: String, _ f: (inout BookInfo) -> Void) {
        guard let i = status.books.firstIndex(where: { $0.bid == bid }) else { return }
        f(&status.books[i])
        persistStatus()
    }

    // ---------------------------------------------------------------- 回信
    func answer(_ r: ButlerResult) {
        let key = r.re ?? r.id
        let mine = uploads.first(where: { $0.id == key || $0.id == r.id })
        guard let b = r.book else {
            if let mine { edit(mine.id) { $0.apply(ok: r.ok, reply: nil, error: r.error) } }
            return
        }
        if !r.ok, b.why == "unknown", let bid = b.bid ?? mine?.bid ?? shown,
           let up = uploads.first(where: { $0.bid == bid }) {
            // 大管家那头没有这本书了（清了、换了电脑）：用手机留的那份再传，传完接着挑
            let mineChapters = status.books.first { $0.bid == bid }?.chapters.filter { $0.picked && $0.pickable } ?? []
            redo[bid] = mineChapters.map(\.n)
            var again: [String: String] = [:]
            for ch in mineChapters where !ch.model.isEmpty { again[String(ch.n)] = ch.model }
            redoModels[bid] = again
            retry(up.id)
            return
        }
        if let st = b.status { merge(st, host: r.host, op: b.op) }
        if b.op == "pick", !r.ok, b.why == "model" { say(t("book.model.gone")) }
        if b.op == "pick", r.ok, !(b.kept ?? []).isEmpty { say(t("book.kept")) }
        if b.op == "open", let mine {
            edit(mine.id) { $0.apply(ok: r.ok, reply: b, error: r.error) }
            if r.ok, let bid = b.bid {
                if let pending = redo.removeValue(forKey: bid) {
                    post(BookAsk(op: "pick", bid: bid, chapters: pending, models: redoModels.removeValue(forKey: bid), effort: effort, reviewEffort: reviewEffort))
                }
            } else if b.why == "locked" {
                edit(mine.id) { $0.locked = true; $0.error = self.t("book.locked") }
            }
        }
        if b.status != nil && BookShelf507.isWhole(b.op) { purge() }          // 507：只有整架书的回信才能拿来清手机上的原文件
    }

    // ---------------------------------------------------------------- 放在手机上的
    static func folder() -> URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        let dir = base.appendingPathComponent("Books", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var u = dir
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? u.setResourceValues(rv)
        return dir
    }

    private func remove(file: String) {
        guard let url = Self.folder()?.appendingPathComponent(file) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func save() {
        if let d = try? JSONEncoder().encode(uploads) { UserDefaults.standard.set(d, forKey: uploadsKey) }
    }

    /// 大管家说了各本书的实情：已经开成的、书却不在名单里的（它清了，或他在别处扔了），手机那份也清掉
    private func purge() {
        let alive = Set(status.books.map(\.bid))
        for u in uploads where u.step == .opened {
            if let bid = u.bid, !alive.contains(bid) { remove(file: u.file); uploads.removeAll { $0.id == u.id } }
        }
        save()
    }

    private func persistStatus() {
        if let d = try? JSONEncoder().encode(status) { UserDefaults.standard.set(d, forKey: statusKey) }
        if let d = try? JSONEncoder().encode(byHost) { UserDefaults.standard.set(d, forKey: hostsKey) }
    }

    /// 一台大管家说了它那几本书：换掉它上一回说的（507：开书的回信只更新它带的那几本），别的台说的留着；
    /// 摆出来是各台的并起来（同一本两台都有，排前面的台说了算）
    private func merge(_ st: BookStatus, host: String?, op: String) {
        byHost[host ?? ""] = BookShelf507.books(after: st.books, had: byHost[host ?? ""] ?? [], op: op)
        var out: [BookInfo] = []
        var seen = Set<String>()
        for key in byHost.keys.sorted() {
            for b in byHost[key] ?? [] where seen.insert(b.bid).inserted { out.append(b) }
        }
        // 441：名单、默认模型一并留着（437 这里漏了：每回合并以后版本号和默认就丢回垫底的三个）
        // 443：档位名单和默认也一并留着
        // 510：刚按真正的章重切的书，勾着的章号指的是老清单：清掉
        let old = Set(status.books.filter { $0.cut < 2 }.map(\.bid))
        status = BookStatus(books: out, at: st.at, models: st.models, defaultModel: st.defaultModel, defaultReview: st.defaultReview,
                            efforts: st.efforts, defaultEffort: st.defaultEffort, defaultReviewEffort: st.defaultReviewEffort,
                            api: st.api ?? status.api, pay: BookPay.newer(st.pay, status.pay))
        for book in status.books where book.cut >= 2 && old.contains(book.bid) { editPicks(book.bid) { $0 = BookPicks() } }
        // 476/507：做好了的章从勾里拿掉，已经不是「做好了」的段从摘掉的里拿出来
        for book in status.books where picks[book.bid] != nil { editPicks(book.bid) { $0.settle(book) } }
        persistStatus()
        app?.renumberBooks(status.books)          // 510：手机里现有的段换成新编号
    }

    /// 传书栏里摆的：还没开成的
    var pending: [BookUpload] { uploads.filter { $0.step != .opened } }

    // ---------------------------------------------------------------- 截图 / UI 测试
    func demoSeed(_ screen: String) {
        status = screen == "book-cut" || screen == "book-cut-chapters" ? BookDemo.cutStatus : BookDemo.status
        status.api = BookMoney(month: BookMoney.month(of: Date()), usd: screen == "book-cut" ? 20.76 : 84.3, cap: 100, since: "2026-12-18")
        status.pay = BookPay(side: .api, at: 0)
        minePay = screen.hasPrefix("book-crew") ? BookPay(side: .crew, at: 1) : nil
        byHost = ["demo": status.books]
        uploads = screen == "book-upload" ? [BookDemo.upload] : []
        if screen == "book-chapters" || screen == "book-progress" || screen == "book-cut-chapters" || screen == "book-crew-chapters" { shown = status.books.first?.bid }
        picks = [:]
        if screen == "book-chapters" || screen == "book-crew-chapters" { editPicks(shown) { $0.chosen = [5, 6] } }
        persistStatus()
    }
}

/// 截图用的样板：一本公版书，几章在写、几章写完
enum BookDemo {
    /// 437：大管家名单里的（价照 Anthropic 价格页）。443：Sonnet 和 Haiku 去掉了，只剩 Opus 和 Fable
    static let models: [BookModel] = [BookModel(family: "opus", label: "Opus 5.5", inUSD: 4, outUSD: 20),
                                      BookModel(family: "fable", label: "Fable 5.2", inUSD: 8, outUSD: 40)]
    /// 443：能选的三档；档位越高想得越久（演示数：一段思考的词元高 7000、超高 14000、最高 24000，跟大管家量出来的同一个量级）
    static let efforts: [BookEffort] = [BookEffort(id: "high", label: "高"), BookEffort(id: "xhigh", label: "超高"), BookEffort(id: "max", label: "最高")]
    private static let think: [String: Double] = ["high": 7000, "xhigh": 14000, "max": 24000]

    /// 443：一次调用的价：words 个原文词、parts 段、这个家族这一档，写稿（review = false）或挑毛病
    private static func price(_ m: BookModel, _ e: String, words: Int, parts: Int, review: Bool) -> Double {
        let r = (m.inUSD ?? 0, m.outUSD ?? 0), k = think[e] ?? 7000
        let tin = Double(words) * 1.4 + Double(parts) * (review ? 5000 : 7300)
        let tout = Double(parts) * ((review ? 500 : 2700) + k)
        return 1.5 * (tin * r.0 + tout * r.1) / 1_000_000
    }

    /// 一章，价钱按每个家族算好
    private static func chapter(_ n: Int, _ title: String, words: Int, parts: Int, picked: Bool = false, written: Int = 0, voiced: Int = 0,
                                sent: Int = 0, state: String = "none", model: String = "") -> BookChapter {
        var c = BookChapter(n: n, title: title, words: words, parts: parts, picked: picked, written: written, voiced: voiced, sent: sent, state: state, model: model)
        let base = c
        for m in models {
            c.usdBy[m.family] = BookCost.usd(base, model: m.family, prices: models)
            // 441：挑毛病那头每个家族各一价（一次读稿子 + 一句话的回答，一段半次）：照大管家那头的口径粗算
            let r = (m.inUSD ?? 0, m.outUSD ?? 0)
            let tin = Double(words) * 1.4 + Double(parts) * 5000, tout = Double(parts) * 4500
            c.reviewUsdBy[m.family] = 1.5 * (tin * r.0 + tout * r.1) / 1_000_000
            // 443：每一档各一价
            c.usdByEffort[m.family] = Dictionary(uniqueKeysWithValues: efforts.map { ($0.id, price(m, $0.id, words: words, parts: parts, review: false)) })
            c.reviewUsdByEffort[m.family] = Dictionary(uniqueKeysWithValues: efforts.map { ($0.id, price(m, $0.id, words: words, parts: parts, review: true)) })
        }
        c.effort = "high"; c.reviewEffort = "high"
        c.usd = (c.usdBy[model.isEmpty ? "opus" : model] ?? 0) + (c.reviewUsdBy["fable"] ?? 0)
        c.spent = Double(sent) * 0.4
        return c
    }

    static var status: BookStatus {
        let ch: [BookChapter] = [
            chapter(1, "I. Introduction", words: 1200, parts: 1, picked: true, written: 1, voiced: 1, sent: 1, state: "done", model: "opus"),
            chapter(2, "II. The Machine", words: 2100, parts: 1, picked: true, written: 1, voiced: 1, sent: 1, state: "done", model: "opus"),
            chapter(3, "VIII. Explanation", words: 4200, parts: 3, picked: true, written: 1, voiced: 1, sent: 1, state: "wait", model: "opus"),
            chapter(4, "IX. The Morlocks", words: 3300, parts: 2, picked: true, written: 0, voiced: 0, sent: 0, state: "queued", model: "fable"),
            chapter(5, "X. When Night Came", words: 2800, parts: 2),
            chapter(6, "XI. The Palace of Green Porcelain", words: 900, parts: 1),
        ]
        let totalWords = ch.reduce(0) { $0 + $1.words }, totalParts = ch.reduce(0) { $0 + $1.parts }
        let pw = totalWords / max(1, totalParts)
        var pu: [String: [String: Double]] = [:], pr: [String: [String: Double]] = [:]
        for m in models {
            pu[m.family] = Dictionary(uniqueKeysWithValues: efforts.map { ($0.id, price(m, $0.id, words: pw, parts: 1, review: false)) })
            pr[m.family] = Dictionary(uniqueKeysWithValues: efforts.map { ($0.id, price(m, $0.id, words: pw, parts: 1, review: true)) })
        }
        return BookStatus(books: [BookInfo(bid: "demo-timemachine", title: "The Time Machine", state: "working", note: "", chapters: ch,
                                           skipped: ["Contents", "License"], spent: ch.reduce(0) { $0 + $1.spent },
                                           partWords: pw, partUsdByEffort: pu, partReviewUsdByEffort: pr)],
                          at: nil, models: models, defaultModel: "opus", defaultReview: "fable",
                          efforts: efforts, defaultEffort: "high", defaultReviewEffort: "high")
    }

    /// 510：按真正的章切过的一本：引言没有章号，章挂在两部底下
    static var cutStatus: BookStatus {
        func ch(_ n: Int, _ title: String, no: String = "", group: String = "", parts: Int, sent: Int = 0, state: String = "none") -> BookChapter {
            var c = chapter(n, title, words: parts * 1400, parts: parts, picked: sent > 0, written: sent, voiced: sent, sent: sent, state: state, model: sent > 0 ? "opus" : "")
            c.no = no; c.group = group
            return c
        }
        let one = "Part I Why We Hide Our Motives", two = "Part II Hidden Motives in Everyday Life"
        let list = [ch(1, "Introduction", parts: 2, sent: 2, state: "done"),
                    ch(2, "Animal Behavior", no: "1", group: one, parts: 3, sent: 1, state: "wait"),
                    ch(3, "Competition", no: "2", group: one, parts: 3),
                    ch(4, "Norms", no: "3", group: one, parts: 2),
                    ch(5, "Body Language", no: "7", group: two, parts: 2)]
        return BookStatus(books: [BookInfo(bid: "demo-elephant", title: "The Elephant in the Brain: Hidden Motives in Everyday Life", state: "wait",
                                           chapters: list, spent: 1.2, cut: 2)],
                          at: nil, models: models, defaultModel: "opus", defaultReview: "fable",
                          efforts: efforts, defaultEffort: "high", defaultReviewEffort: "high")
    }

    static var upload: BookUpload { BookUpload(id: "demo-up", name: "Dracula.pdf", file: "demo", step: .reading, page: 112, pages: 410) }
}
