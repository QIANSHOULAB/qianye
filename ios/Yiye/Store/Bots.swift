import Foundation
import Observation
import UIKit
import YiyeKit

/// 机器人那张半屏里能进的几页
enum BotRoute: Hashable {
    case chat(String)
    case profile(String)
    case newBot
    case newGroup
    /// 258 灵感库
    case library
}

/// 聊天窗里的一行；card = 群里小书童那一批的回执、要点头的清单（跟小书童窗里一个样子）
struct BotRow: Codable, Identifiable, Equatable {
    var line: BotLine
    var card: ShutongLine?
    var id: UUID { line.id }
}

/// 资料页：人设和它记得的（大管家那边为准，打开时拉）
struct BotProfile: Equatable {
    var persona: String
    /// 259 文案风格
    var style: String = ""
    var memory: [BotMemo]
    /// 336 本事本（老大管家不带 = nil）
    var skills: BotSkills? = nil
    /// 495 案例本（他赞过的话）
    var cases: [BotCase]? = nil
}

/// 252：提醒点进来要看的那一句（信还在路上就等它到，一分钟）
struct BotFocus: Equatable {
    var window: String
    var msg: String
    var at = Date()
    var fresh: Bool { Date().timeIntervalSince(at) < 60 }
}

private struct BotsStore: Codable {
    var bots: [BotCard] = []
    var groups: [BotGroup] = []
    var chats: [String: [BotRow]] = [:]
    /// 335：聊天页上选的档位（窗 id → 「Opus 最高」）；老 bots.json 没有这一栏
    var gears: [String: String]?
}

/// 250 机器人：建很多个小书童那样的机器人（各有名字、人设、记忆），单聊、拉群。大脑、人设、记忆都在大管家那头（pc-butler 249），
/// 手机只存聊天记录（bots.json，每个窗最近 200 条）和上一次拉到的名单。接口 v3.26 / v3.27。
@MainActor @Observable
final class BotsModel {
    static let shared = BotsModel()
    static let scribeName = "小书童"

    @ObservationIgnored weak var app: AppModel?
    /// 名单那张半屏开着
    var open = false
    var path: [BotRoute] = []
    var bots: [BotCard] = []
    var groups: [BotGroup] = []
    var chats: [String: [BotRow]] = [:]
    /// 335：聊天页上选的档位，窗 id → 「Opus 最高」（小书童窗是 "shutong"）；没选 = 照它自己的
    var gears: [String: String] = [:]
    var inputs: [String: String] = [:]
    var profiles: [String: BotProfile] = [:]
    /// 正在办的："list"、"new"、机器人 / 群的 id
    var busy: Set<String> = []
    /// 名单没拉到时的一句
    var listError: String?
    /// 485：Demo 里哪几封是语音条
    @ObservationIgnored private var demoVoice: Set<String> = []
    /// 252：机器人的定时活（资料页打开时拉），拉不到时的一句
    var jobs: [String: [BotJob]] = [:]
    var jobsError: [String: String] = [:]
    var focus: BotFocus?
    /// 258：刚点了「不留」的那几行，底下挂几秒「不留了 · 撤回」
    var justDropped: Set<UUID> = []
    @ObservationIgnored private var droppedAt: [UUID: Int] = [:]
    /// 256：新建页填到一半的字放这儿：右滑返回、整张拉下去都不丢，建好了或点了「不建了」才清
    var newBot = BotDraft()
    var newGroup = BotGroupDraft()
    /// 256：新建页顶上那一句错（大管家回的 error、寄不出去、没等到）
    var newError: [BotRoute: String] = [:]

    /// 256：寄出去的那封新建是照哪份填的字
    fileprivate enum Made {
        case bot(BotDraft)
        case group(BotGroupDraft)
        var page: BotRoute {
            switch self {
            case .bot: return .newBot
            case .group: return .newGroup
            }
        }
    }

    private struct Wait {
        /// list / new / edit / delete / memory / forget / chat / say
        var action: String
        /// 哪个窗（机器人 / 群 id；list、new 是 "list" / "new"）
        var window: String
        /// 说话的那一行
        var line: UUID?
        var round = 1
        var at = Date()
        /// 252 react：哪一句、寄的什么、原来是什么（没办成就放回去）
        var msg: String?
        var react: String?
        var old: String?
        /// 258：这一下对着灵感库里哪一条、第几下
        var item: String?
        var ticket = 0
        /// 256 new：照哪份填的字寄的；信是不是在信箱里排着；等超时了（不转圈了，回信晚到照样认）
        var made: Made?
        var queued = false
        var late = false
        /// 252：👍👎、开关定时活：信放进信箱迟早办，不催、不超时撤回
        var quiet: Bool { action == "react" || action == "praise" || action.hasPrefix("job-") }
    }

    @ObservationIgnored private var waits: [String: Wait] = [:]
    @ObservationIgnored private var listAt: Date?
    /// 287：存聊天记录在后台写
    @ObservationIgnored private let saver = BotsSaver()
    @ObservationIgnored private var loaded = false
    /// 截图、UI 测试用的假大管家记着的记忆
    @ObservationIgnored private var demoMemory: [String: [BotMemo]] = [:]
    @ObservationIgnored private var demoSkills: [String: BotSkills] = [:]
    @ObservationIgnored private var demoJobs: [String: [BotJob]] = [:]

    private var zh: Bool { app?.lang.isZh ?? true }
    private func t(_ k: String) -> String { app?.lang.t(k) ?? k }
    private func f(_ k: String, _ a: String) -> String { app?.lang.f(k, a) ?? a }

    // ---------------------------------------------------------------- 存
    private var file: URL? {
        guard app?.demo == nil, let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("bots.json")
    }

    func load() {
        guard !loaded else { return }
        loaded = true
        BotPictures.demo = app?.demo != nil
        guard let file, let d = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(BotsStore.self, from: d) else { return }
        bots = s.bots
        groups = s.groups
        chats = s.chats
        gears = s.gears ?? [:]
        // app 被杀过：还在等的那几句，回信来了照样认（按请求 id），超时的 tick 里收
        for (w, rows) in chats {
            for r in rows where r.line.who == "he" && r.line.state == "waiting" {
                if let rid = r.line.rid { waits[rid] = Wait(action: BotID.isGroup(w) ? "say" : "chat", window: w, line: r.id, at: r.line.at) }
            }
        }
    }

    /// 287：UI 测试量发送时，Demo 也真写一份（不读回来），跟真机一样重
    private var clockFile: URL? {
        SendClock.on ? FileManager.default.temporaryDirectory.appendingPathComponent("bots-demo287.json") : nil
    }

    private func save() {
        SendClock.shared.measure("save") { saveNow() }
    }

    private func saveNow() {
        for (k, v) in chats where v.count > BotLog.maxLines {
            dropPictures(Array(v.prefix(v.count - BotLog.maxLines)))     // 252：图跟聊天记录一样留最近 200 条
            chats[k] = Array(v.suffix(BotLog.maxLines))
        }
        guard let file = file ?? clockFile else { return }
        // 287：主线程只抄一份（写时复制，抄的时候不花时间），编码、写盘挪到后台。几个窗各 200 条编成 JSON 再原子写盘，
        // 以前每点一下发送在主线程上做两遍
        saver.write(BotsStore(bots: bots, groups: groups, chats: chats, gears: gears.isEmpty ? nil : gears), to: file)
    }

    private func dropPictures(_ rows: [BotRow]) {
        VoiceBar.drop(rows.compactMap { $0.line.voice?.file })          // 485
        BotPictures.remove(rows.flatMap { $0.line.images ?? [] })
    }

    /// 设置里「清空机器人聊天记录」
    func clearChats() {
        load()
        dropPictures(chats.values.flatMap { $0 })
        chats = [:]
        waits = waits.filter { $0.value.action != "chat" && $0.value.action != "say" }
        save()
    }

    var waitingIDs: Set<String> { Set(waits.keys) }

    // ---------------------------------------------------------------- 名单
    /// 除了小书童
    var others: [BotCard] { bots.filter { $0.id != BotID.shutong } }

    /// 只有小书童一个：主页那个按钮点开直接进它，跟以前一样
    var onlyScribe: Bool { others.isEmpty && groups.isEmpty }

    func card(_ id: String) -> BotCard? {
        if let b = bots.first(where: { $0.id == id }) { return b }
        return id == BotID.shutong ? BotCard(id: BotID.shutong, name: BotsModel.scribeName, desc: "", builtin: true) : nil
    }

    func group(_ id: String) -> BotGroup? { groups.first { $0.id == id } }

    /// 显示的名字：小书童跟界面语言走
    func name(_ id: String) -> String {
        if id == BotID.shutong { return t("shutong.name") }
        return card(id)?.name ?? group(id)?.name ?? t("bots.gone")
    }

    /// 小书童那一行的说明跟界面语言走
    func desc(_ b: BotCard) -> String { b.id == BotID.shutong ? t("bots.scribeDesc") : b.desc }

    /// 名单里的机器人，小书童排第一
    var roster: [BotCard] { [card(BotID.shutong)].compactMap { $0 } + others }

    // ---------------------------------------------------------------- 入口
    /// 主页顶栏那个按钮
    func openFromBar() {
        load()
        if onlyScribe { openScribe() } else { showList() }
    }

    /// 357：小书童的聊天页是合伙人这摞页里的一页（.chat("shutong")），不再是单独一张整页盖板。
    /// 从外面直接进它（主页按钮只有它一个时、提醒、纸条）：升起这张整页，里面已经推好小书童；左上返回回名单
    func openScribe() {
        load()
        if path != [.chat(BotID.shutong)] { path = [.chat(BotID.shutong)] }
        if !open { open = true }
    }

    /// 小书童的聊天页正开在这张整页里
    var scribeOpen: Bool { open && path.contains(.chat(BotID.shutong)) }

    func closeScribe() {
        if scribeOpen { open = false }
    }

    /// 打开名单（顺手跟大管家拉一次）
    func showList() {
        load()
        path = []
        open = true
        refresh()
    }

    /// 从小书童窗顶上点名字：它的资料页（357：同一摞里往里推）
    func scribeProfile() {
        openProfile(BotID.shutong)
    }

    /// 名单里点了一个：都在这一摞里往里推，从右边进（357：小书童也一样，不再收了再开）
    func openWindow(_ id: String) {
        load()
        OpenClock.shared.start(id)                                           // 265：截图、UI 测试里掐表
        HangCrumbs.shared.did("点开「\(name(id))」")
        path.append(.chat(id))
    }

    /// 从提醒点进来；252：带 msg 就滚到那一句
    func openFromLink(_ id: String, msg: String? = nil) {
        load()
        focus = msg.map { BotFocus(window: id, msg: $0) }
        path = [.chat(id)]
        open = true
        refresh(quiet: true)
    }

    func openProfile(_ id: String) {
        path.append(.profile(id))
        askProfile(id)
    }

    func askProfile(_ id: String) {
        if BotID.isGroup(id) { refresh(quiet: true); return }
        send(BotAsk("memory", id: id), window: id)
        if id != BotID.shutong { askJobs(id) }
    }

    func refresh(quiet: Bool = false) {
        listError = nil
        guard !waits.values.contains(where: { $0.action == "list" }) else { return }
        listAt = Date()
        send(BotAsk("list"), window: quiet ? "quiet" : "list")
    }

    /// 357：名单回到眼前（比如从小书童返回）：半分钟内拉过就不再拉
    func refreshIfOld() {
        if let t = listAt, Date().timeIntervalSince(t) < 30 { return }
        refresh(quiet: true)
    }

    // ---------------------------------------------------------------- 建、改、删
    /// 256：照新机器人页填的寄；说明没填拿人设第一句
    func create() {
        let d = newBot
        guard !busy.contains("new"), d.ready(taken: roster.map(\.name)) else { return }
        newError[.newBot] = nil
        send(BotAsk("new", name: BotNew.cleanName(d.name), desc: d.sentDesc, persona: d.sentPersona, style: d.sentStyle),
             window: "new", made: .bot(d))
    }

    /// 259：style 只在他改过时带（nil = 不动大管家那边的）
    func edit(_ id: String, name: String, desc: String, persona: String, style: String?) {
        send(BotAsk("edit", id: id, name: name, desc: desc, persona: persona, style: style.map { BotNew.cleanStyle($0) }), window: id)
    }

    /// 259：小书童只能改文案风格
    func editStyle(_ id: String, style: String) {
        send(BotAsk("edit", id: id, style: BotNew.cleanStyle(style)), window: id)
    }

    func delete(_ id: String) {
        send(BotAsk("delete", id: id), window: id)
    }

    func forget(_ id: String, _ memo: BotMemo) {
        // 先从屏上拿掉，大管家回来的名单说了算
        if var p = profiles[id] { p.memory.removeAll { $0 == memo }; profiles[id] = p }
        send(BotAsk("forget", id: id, text: memo.text), window: id)
    }

    /// 336：本事本左滑删一条（先从屏上拿掉，大管家回来的为准）
    func deleteSkill(_ id: String, _ item: BotSkill) {
        if var p = profiles[id], var s = p.skills { s.items.removeAll { $0 == item }; p.skills = s; profiles[id] = p }
        send(BotAsk("skill-delete", id: id, text: item.text), window: id)
    }

    /// 336：本事本点开改一条
    func editSkill(_ id: String, _ item: BotSkill, to text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != item.text else { return }
        if var p = profiles[id], var s = p.skills, let i = s.items.firstIndex(of: item) {
            s.items[i].text = t; s.items[i].struck = nil; p.skills = s; profiles[id] = p
        }
        send(BotAsk("skill-edit", id: id, text: item.text, skill: t), window: id)
    }

    func createGroup() {
        let d = newGroup
        guard !busy.contains("newGroup"), d.ready else { return }
        newError[.newGroup] = nil
        send(BotAsk("new", name: d.sentName, members: d.members, chief: BotID.shutong), window: "newGroup", group: true, made: .group(d))
    }

    func editGroup(_ id: String, name: String, members: [String], chief: String) {
        send(BotAsk("edit", id: id, name: name, members: members, chief: chief), window: id, group: true)
    }

    func deleteGroup(_ id: String) {
        send(BotAsk("delete", id: id), window: id, group: true)
    }

    // ---------------------------------------------------------------- 252 👎（258 起没有 👍 了）、定时活
    /// 这一句对着灵感库里哪一条：信里带着的，或者库里就有这个号的（257 以前寄的，库里那条的号就是那句话的号）
    func libraryItem(_ line: BotLine) -> String? {
        if let i = line.item, !i.isEmpty { return i }
        guard let m = line.msg, LibraryModel.shared.book.has(m) else { return nil }
        return m
    }

    /// 点一下 👎 / 再点撤回。设计图的 👎 = 不留：灵感库里当场拿掉
    func dislike(_ window: String, _ row: UUID) {
        guard let i = chats[window]?.firstIndex(where: { $0.id == row }), let line = chats[window]?[i].line, let msg = line.msg else { return }
        LibraryModel.shared.load()
        let old = line.reaction == "down" ? "down" : nil                          // 以前点的 👍 当没点
        let new: String? = old == nil ? "down" : nil                              // 再点一次撤回
        let item = libraryItem(line)
        chats[window]?[i].line.reaction = new
        var ticket = 0
        if let item {
            ticket = LibraryModel.shared.intend(item, kept: new == nil)
            mark(item, out: new != nil)
            showDropped(row, new != nil)
        }
        save()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        sendQuiet(BotAsk("react", id: line.who, msg: msg, react: new ?? "none"),
             Wait(action: "react", window: window, msg: msg, react: new, old: old, item: item, ticket: ticket))
    }

    // ---------------------------------------------------------------- 495 👍
    /// 合伙人说的话都能赞（小书童不加）；没号的老消息寄整条原话
    func canPraise(_ line: BotLine) -> Bool {
        !line.who.isEmpty && line.who != "he" && line.who != BotID.shutong && (line.msg != nil || !line.text.isEmpty)
    }

    /// 点一下赞，再点撤回。先亮，没办成再放回去
    func praise(_ window: String, _ row: UUID) {
        guard let i = chats[window]?.firstIndex(where: { $0.id == row }), let line = chats[window]?[i].line, canPraise(line) else { return }
        let on = line.praised != true
        setPraised(window, row, on)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let msg = line.msg ?? ""
        var ask = BotAsk("praise", id: line.who, msg: msg)
        ask.text = msg.isEmpty ? line.text : ""                  // 空 = 整条
        if BotID.isGroup(window) { ask.group = window }
        if !on { ask.undo = true }
        sendQuiet(ask, Wait(action: "praise", window: window, line: row, old: on ? nil : "up"))
    }

    private func setPraised(_ window: String, _ row: UUID?, _ on: Bool) {
        guard let i = chats[window]?.firstIndex(where: { $0.id == row }), (chats[window]?[i].line.praised == true) != on else { return }
        chats[window]?[i].line.praised = on ? true : nil
        save()
    }

    private func showDropped(_ row: UUID, _ on: Bool) {
        let n = (droppedAt[row] ?? 0) + 1
        droppedAt[row] = n
        guard on else { justDropped.remove(row); return }
        justDropped.insert(row)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard self.droppedAt[row] == n else { return }
            self.justDropped.remove(row)                           // 淡出在界面那头
        }
    }

    /// 同一条图在各个窗里的 👎 跟着库走（灵感库页里点的也算）
    func mark(_ item: String, out: Bool) {
        load()
        var changed = false
        for (w, rows) in chats {
            for (i, r) in rows.enumerated() where r.line.canReact == true && libraryItem(r.line) == item {
                let want: String? = out ? "down" : nil
                if r.line.reaction != want { chats[w]?[i].line.reaction = want; changed = true }
            }
        }
        if changed { save() }
    }

    func askJobs(_ id: String) {
        jobsError[id] = nil
        sendQuiet(BotAsk("jobs", id: id), Wait(action: "jobs", window: id))
    }

    func setJob(_ id: String, _ job: String, on: Bool) {
        if let i = jobs[id]?.firstIndex(where: { $0.id == job }) { jobs[id]?[i].on = on }
        sendQuiet(BotAsk(on ? "job-on" : "job-off", id: id, job: job), Wait(action: on ? "job-on" : "job-off", window: id))
    }

    func deleteJob(_ id: String, _ job: String) {
        jobs[id]?.removeAll { $0.id == job }
        sendQuiet(BotAsk("job-delete", id: id, job: job), Wait(action: "job-delete", window: id))
    }

    /// 寄一封不挡界面的（不记 busy，别把保存按钮灰掉）
    private func sendQuiet(_ ask: BotAsk, _ wait: Wait) {
        guard let app else { return }
        let rid = UUID().uuidString
        let req = ButlerRequest.bot(id: rid, ask: ask, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        waits[rid] = wait
        if app.demo != nil { fake(req); return }
        Task {
            switch await app.butler.sendBots(req) {
            case .sent(let pc):
                if !pc && wait.quiet { app.show(self.t("shutong.queued")) }
            case .noPair:
                self.opFailed(rid, self.t("shutong.noPair"))
            case .failed(let why):
                self.opFailed(rid, self.f("shutong.sendFailed", why))
            }
        }
    }

    /// 👎 没办成：放回原来的（他中间又点过别的就不动）
    private func undoReact(_ w: Wait) {
        guard let msg = w.msg, let i = chats[w.window]?.firstIndex(where: { $0.line.msg == msg }),
              let row = chats[w.window]?[i].id, chats[w.window]?[i].line.reaction == w.react else { return }
        chats[w.window]?[i].line.reaction = w.old
        if let item = w.item {
            LibraryModel.shared.giveUp(item, ticket: w.ticket)
            mark(item, out: w.old == "down")
            showDropped(row, false)
        }
        save()
    }

    private func opAnswer(_ r: ButlerResult, _ w: Wait) {
        let id = w.window
        if w.action == "praise" {                                // 495
            if !r.ok { app?.show(failure(r)) }
            if let c = r.bot?.cases, let bid = r.bot?.id, profiles[bid] != nil { profiles[bid]?.cases = c }
            guard !waits.values.contains(where: { $0.action == "praise" && $0.line == w.line }) else { return }   // 他又点过了
            setPraised(id, w.line, r.ok ? !(r.bot?.praised ?? []).isEmpty : w.old == "up")
            return
        }
        guard r.ok else {
            switch w.action {
            case "react": undoReact(w); app?.show(failure(r))
            case "jobs": jobsError[id] = failure(r)
            default: app?.show(failure(r)); askJobs(id)
            }
            return
        }
        if w.action == "react", let item = w.item { LibraryModel.shared.settle(item, kept: w.react == nil, ticket: w.ticket) }
        // 还有开关在路上：以最后那封回的名单为准
        if let list = r.bot?.jobs, !waits.values.contains(where: { $0.window == id && $0.action.hasPrefix("job-") }) {
            jobs[id] = list
            jobsError[id] = nil
        }
    }

    // ---------------------------------------------------------------- 252 定时活寄进窗的一句
    func post(_ d: ButlerDelivery, files: [String: Data]) {
        load()
        if let s = Skill336.stripLine(d) { postStrip(s.window, s.line); return }            // 336：「记下了：…」一行小条
        if let g = Meet333.groupLines(d) { postGroup(d, g.window, g.lines); return }      // 333：开会时后来办完的，进群
        if d.relay != nil, let lines = Relay331.later(d) { postRelay(d, lines); return }      // 331：别人替他办完了
        guard let line = BotPost.line(d, images: keepPictures(d.images, files)) else { return }
        let id = line.who
        var rows = chats[id] ?? []
        guard let at = BotPost.slot(line, in: rows.map(\.line)) else { return }     // 同一句寄两回：不重复放
        rows.insert(BotRow(line: line), at: at)
        chats[id] = rows
        save()
        if card(id) == nil { refresh(quiet: true) }                    // 不认识的机器人：名单拉一次就认得了
        if d.bark != true { AutoRead.shared.hear(id: d.id, line.text) }     // 425：后来才到的回话也念（提醒、推送那种不念）
        if let app, app.demo == nil, UIApplication.shared.applicationState != .active, d.bark != true, (d.seq ?? 1) == 1 {
            ButlerNotice.post(title: name(id), body: d.text, id: d.id)
        }
    }

    /// 331：后来才办完的那封：转出的那个窗里「X 办好了」+ X 说的；X 自己窗里留一份「回给 Y」
    private func postRelay(_ d: ButlerDelivery, _ lines: [BotLine]) {
        guard let win = d.bot, let first = lines.last, BotPost.slot(first, in: (chats[win] ?? []).map(\.line)) != nil else { return }
        chats[win, default: []].append(contentsOf: lines.map { BotRow(line: $0) })
        if let copy = Relay331.laterCopy(d), let doer = d.relay?.doer { keepCopy(doer, copy) }
        save()
        if card(win) == nil { refresh(quiet: true) }
        if let app, app.demo == nil, UIApplication.shared.applicationState != .active, d.bark != true {
            ButlerNotice.post(title: d.relay?.doerName ?? name(win), body: d.text, id: d.id)
        }
    }

    /// 333：开会里交出去的事后来办完了（掌机装好）：进那个群，「X 办好了」+ X 说的；X 自己窗里照 331 留一份
    private func postGroup(_ d: ButlerDelivery, _ win: String, _ lines: [BotLine]) {
        guard let last = lines.last, BotPost.slot(last, in: (chats[win] ?? []).map(\.line)) != nil else { return }
        chats[win, default: []].append(contentsOf: lines.map { BotRow(line: $0) })
        if let copy = Relay331.laterCopy(d), let doer = d.relay?.doer { keepCopy(doer, copy) }
        save()
        if group(win) == nil { refresh(quiet: true) }
        if let app, app.demo == nil, UIApplication.shared.applicationState != .active, d.bark != true {
            ButlerNotice.post(title: name(win), body: d.text, id: d.id)
        }
    }

    /// 336：本事本记下一条 / 整理过：它的窗（或那个群）里一行小条；同一封寄两回不重复放
    private func postStrip(_ win: String, _ line: BotLine) {
        let rows = chats[win] ?? []
        if let msg = line.msg, rows.contains(where: { $0.line.msg == msg }) { return }
        chats[win, default: []].append(BotRow(line: line))
        save()
        if card(win) == nil && group(win) == nil { refresh(quiet: true) }
        if profiles[win] != nil, !BotID.isGroup(win) { askProfile(win) }          // 资料页开着：本事本跟着新
    }

    /// 331：接的那个自己窗里的记录（小书童的进小书童窗）
    func keepCopy(_ doer: String, _ lines: [BotLine]) {
        guard !lines.isEmpty else { return }
        if doer == BotID.shutong {
            ShutongModel.shared.relayLines(lines)
            return
        }
        chats[doer, default: []].append(contentsOf: lines.map { BotRow(line: $0) })
        save()
    }

    private func keepPictures(_ paths: [String]?, _ files: [String: Data]) -> [String] {
        var names: [String] = []
        for p in paths ?? [] {
            guard let n = BotPost.fileName(p), let d = files[p], BotPictures.save(d, name: n) else { continue }
            names.append(n)
        }
        return names
    }

    private func send(_ ask: BotAsk, window: String, group: Bool = false, made: Made? = nil) {
        guard let app else { return }
        let rid = UUID().uuidString
        let at = ISOTime.string(Date())
        let req = group ? ButlerRequest.group(id: rid, ask: ask, at: at, app: ButlerService.appVersion)
                        : ButlerRequest.bot(id: rid, ask: ask, at: at, app: ButlerService.appVersion)
        waits[rid] = Wait(action: ask.action, window: window, made: made)
        if window != "quiet" { busy.insert(window) }
        if app.demo != nil { fake(req); return }
        Task {
            switch await app.butler.sendBots(req) {
            case .sent(let pc):
                if !pc { self.waits[rid]?.queued = true }
                if !pc && window != "quiet" { app.show(self.t("shutong.queued")) }
            case .noPair:
                self.opFailed(rid, self.t("shutong.noPair"))
            case .failed(let why):
                self.opFailed(rid, self.f("shutong.sendFailed", why))
            }
        }
    }

    private func opFailed(_ rid: String, _ why: String) {
        guard let w = waits.removeValue(forKey: rid) else { return }
        if w.action == "react" { undoReact(w); app?.show(why); return }
        if w.action == "praise" { setPraised(w.window, w.line, w.old == "up"); app?.show(why); return }
        if w.action == "jobs" { jobsError[w.window] = why; return }
        if w.action.hasPrefix("job-") { app?.show(why); askJobs(w.window); return }
        busy.remove(w.window)
        if w.action == "list" {
            if w.window == "list" { listError = why }
        } else if let made = w.made {
            refused(made.page, why)
        } else {
            app?.show(why)
        }
    }

    /// 256 没建成：那句写在新建页上（字留着）；他已经走开了就底下再弹一行
    private func refused(_ page: BotRoute, _ why: String) {
        newError[page] = why
        if path.last != page { app?.show(why) }
    }

    /// 256 new 的回信：没办成把那句原样亮在新建页上（字留着）；办成了清掉填的字，还在那一页就跳进它的窗
    private func madeAnswer(_ r: ButlerResult, _ made: Made) {
        guard r.ok else {
            refused(made.page, failure(r))
            return
        }
        if let b = r.bot?.bots ?? r.group?.bots { bots = b }
        if let g = r.bot?.groups ?? r.group?.groups { groups = g }
        if let id = r.bot?.id, let b = r.bot?.bot {
            profiles[id] = BotProfile(persona: b.persona ?? "", style: b.style ?? "", memory: r.bot?.memory ?? [], skills: r.bot?.skills, cases: r.bot?.cases)
        }
        newError[made.page] = nil
        switch made {
        case .bot(let d): if newBot.name == d.name { newBot = BotDraft() }
        case .group(let d): if newGroup.name == d.name { newGroup = BotGroupDraft() }
        }
        if let id = r.bot?.id ?? r.group?.id, path.last == made.page { path = [.chat(id)] }
        save()
    }

    // ---------------------------------------------------------------- 说话
    /// 这个窗里有没有在等回话的
    func thinking(_ window: String) -> Bool {
        chats[window]?.contains { $0.line.who == "he" && $0.line.state == "waiting" } ?? false
    }

    /// 335：这个窗现在用的档位：他选过的，不然它自己的（群、小书童：Opus 高）
    func gear(_ window: String) -> String {
        if let g = gears[window] { return g }
        if !BotID.isGroup(window), let g = card(window)?.gear, !g.isEmpty { return g }
        return BotGear.fallback
    }

    /// 335：给人看的写法：中文照写（「Opus 最高」），英文「Opus Max」
    func gearLabel(_ g: String) -> String {
        guard app?.lang.isZh == false else { return g }
        let en = ["低": "Low", "中": "Medium", "高": "High", "超高": "Extra high", "最高": "Max"]
        var out = g
        for (zh, e) in en.sorted(by: { $0.key.count > $1.key.count }) where out.hasSuffix(" " + zh) {
            out = String(out.dropLast(zh.count)) + e
            break
        }
        return out
    }

    /// 335：换档位，聊天里留一小行「换成 Opus 最高」；以后这个窗的每句都带上它
    func setGear(_ window: String, _ effort: String) {
        load()
        let g = BotGear.pick(effort)
        guard g != gear(window) else { return }
        gears[window] = g
        if window == BotID.shutong {
            ShutongModel.shared.noteGear(f("bots.gear.switched", gearLabel(g)))
        } else {
            note(window, f("bots.gear.switched", gearLabel(g)))
        }
        save()
    }

    func say(_ window: String) {
        AutoRead.shared.stop()                                              // 425：他又发了一句，正在念的马上停
        SendClock.shared.tapped(window)                                     // 287：截图、UI 测试里掐表
        HangCrumbs.shared.did("点了发送")                                     // 287：卡住了报得出刚点了什么
        load()
        let text = (inputs[window] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        inputs[window] = ""
        let line = BotLine(who: "he", text: String(text.prefix(2000)), state: "waiting")
        chats[window, default: []].append(BotRow(line: line))
        ask(window, line: line.id, round: 1, to: nil, full: nil)            // 287：ask 里记上请求号再存，这儿不先存一遍
    }

    /// 485：发一条语音条
    func sayVoice(_ window: String, _ clip: VoiceClip485) {
        AutoRead.shared.stop()
        HangCrumbs.shared.did("发了语音条")
        load()
        let line = BotLine(who: "he", text: "", state: "waiting", voice: clip)
        chats[window, default: []].append(BotRow(line: line))
        ask(window, line: line.id, round: 1, to: nil, full: nil)
    }

    var hasDeaf: Bool { chats.values.contains { $0.contains { $0.line.who == "he" && $0.line.state == "deaf" } } }

    func resendDeaf() {
        for (w, rows) in chats {
            for r in rows where r.line.who == "he" && r.line.state == "deaf" { retry(w, r.id) }
        }
    }

    /// 485：语音条那一行收下「听成了什么」
    private func hearBack(_ window: String, _ line: UUID?, _ r: ButlerResult) {
        guard let line, let h = r.heardVoice, let i = chats[window]?.firstIndex(where: { $0.id == line }), chats[window]?[i].line.voice != nil else { return }
        chats[window]?[i].line.voice?.heard = h.verbatim
        chats[window]?[i].line.voice?.ears = h.ears
        Task { VoiceBar.shared.resendDeaf(now: true) }
    }

    /// 485：这一句是语音条、回信说明大管家还不认它：记着补寄
    private func markDeaf(_ window: String, _ line: UUID?, _ r: ButlerResult) -> Bool {
        guard let line, let i = chats[window]?.firstIndex(where: { $0.id == line }), let v = chats[window]?[i].line.voice,
              v.heard == nil, Voice485.deaf(r, okMeansOld: false) else { return false }
        chats[window]?[i].line.state = "deaf"
        save()
        return true
    }

    func retry(_ window: String, _ line: UUID) {
        guard let i = chats[window]?.firstIndex(where: { $0.id == line }), ["failed", "deaf"].contains(chats[window]?[i].line.state ?? "") else { return }
        chats[window]?[i].line.state = "waiting"
        save()
        ask(window, line: line, round: 1, to: nil, full: nil)
    }

    private func ask(_ window: String, line: UUID, round: Int, to: String?, full: [String: String]?) {
        guard let app, let rows = chats[window], let i = rows.firstIndex(where: { $0.id == line }) else { save(); return }
        let text = rows[i].line.text
        let group = BotID.isGroup(window)
        let history = BotLog.history(rows.filter { $0.card == nil }.map(\.line), before: line, group: group)
        let rid = UUID().uuidString
        let at = ISOTime.string(Date())
        var req: ButlerRequest
        if group {
            // 群里有小书童、或者这句叫了它：带上便签目录，它才能收拾
            let scribe = self.group(window)?.members.contains(BotID.shutong) == true || BotMention.atScribe(text) || to == BotID.shutong
            let block = scribe ? ShutongModel.shared.groupAsk(round: round, full: full) : nil
            req = ButlerRequest.group(id: rid, ask: BotAsk("say", id: window, gear: gears[window], text: text, history: history, to: to), shutong: block,
                                      at: at, app: ButlerService.appVersion)
        } else {
            req = ButlerRequest.bot(id: rid, ask: BotAsk("chat", id: window, gear: gears[window], text: text, history: history), at: at,
                                    app: ButlerService.appVersion)
        }
        var files: [String: Data] = [:]
        if let clip = rows[i].line.voice {                                   // 485
            let path = Voice485.path(group ? "group" : "bot", id: rid)
            req = req.voiced(audio: path, secs: clip.secs)
            if app.demo == nil {
                guard let d = VoiceBar.data(clip.file) else {
                    setState(window, line, "failed")
                    app.show(t("voice.gone"))
                    save()
                    return
                }
                files[path] = d
            }
        }
        if round == 1 { chats[window]?[i].line.rid = rid }
        waits[rid] = Wait(action: group ? "say" : "chat", window: window, line: line, round: round)
        save()
        if app.demo != nil { fake(req); return }
        let letter = req
        Task {
            switch await app.butler.sendBots(letter, files: files) {
            case .sent(let pc):
                if !pc { self.note(window, self.t("shutong.queued"), after: line) }
            case .noPair:
                self.sayFailed(rid, self.t("shutong.noPair"))
            case .failed(let why):
                self.sayFailed(rid, self.f("shutong.sendFailed", why))
            }
        }
    }

    private func note(_ window: String, _ text: String, after: UUID? = nil) {
        chats[window, default: []].append(BotRow(line: BotLine(who: "", text: text)))
        save()
    }

    private func setState(_ window: String, _ line: UUID?, _ state: String) {
        guard let line, let i = chats[window]?.firstIndex(where: { $0.id == line }) else { return }
        chats[window]?[i].line.state = state
    }

    private func sayFailed(_ rid: String, _ why: String) {
        guard let w = waits.removeValue(forKey: rid) else { return }
        setState(w.window, w.line, "failed")
        note(w.window, why)
    }

    /// 这一句还有没有别的请求在等（群里小书童要全文的第二轮）
    private func stillWaiting(_ line: UUID?) -> Bool {
        guard let line else { return false }
        return waits.values.contains { $0.line == line }
    }

    // ---------------------------------------------------------------- 回信
    func answer(_ r: ButlerResult, files: [String: Data] = [:]) {
        load()
        if let g = r.group, g.action == "say" { groupAnswer(r, g); return }
        guard let w = waits[r.id] else {
            // 等超时了才到的单聊回话：照样放进去
            if let b = r.bot, b.action == "chat", let id = b.id, let row = chats[id]?.first(where: { $0.line.who == "he" && $0.line.rid == r.id }) {
                chatAnswer(r, Wait(action: "chat", window: id, line: row.id), files: files)
            }
            return
        }
        if w.action == "say" {                                   // 老大管家不认识这个 ask：回的信没有 group
            sayFailed(r.id, failure(r))
            return
        }
        waits.removeValue(forKey: r.id)
        if w.action == "chat" {
            chatAnswer(r, w, files: files)
            return
        }
        if w.action == "jobs" || w.quiet {
            opAnswer(r, w)
            return
        }
        if let made = w.made {
            // 晚到的那封回来时，别把后来那封的转圈停了
            if !waits.values.contains(where: { $0.window == w.window && !$0.late }) { busy.remove(w.window) }
            madeAnswer(r, made)
            return
        }
        busy.remove(w.window)
        guard r.ok else {
            if w.action == "list" {
                if w.window == "list" { listError = failure(r) }
            } else {
                app?.show(failure(r))
                if ["forget", "skill-delete", "skill-edit"].contains(w.action) { askProfile(w.window) }
            }
            return
        }
        let bots = r.bot?.bots ?? r.group?.bots
        let groups = r.bot?.groups ?? r.group?.groups
        if let bots { self.bots = bots }
        if let groups { self.groups = groups }
        if let id = r.bot?.id, let b = r.bot?.bot {
            profiles[id] = BotProfile(persona: b.persona ?? "", style: b.style ?? "", memory: r.bot?.memory ?? [], skills: r.bot?.skills, cases: r.bot?.cases)
        }
        switch w.action {
        case "delete":
            let id = r.bot?.id ?? r.group?.id ?? w.window
            dropPictures(chats[id] ?? [])
            chats[id] = nil
            profiles[id] = nil
            jobs[id] = nil
            path = []
        case "edit":
            app?.show(t("bots.saved"))
        default:
            break
        }
        save()
    }

    private func failure(_ r: ButlerResult) -> String {
        let e = (r.error ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return e.isEmpty ? t("shutong.brainFailed") : e
    }

    private func chatAnswer(_ r: ButlerResult, _ w: Wait, files: [String: Data]) {
        let say = (r.bot?.say ?? r.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if markDeaf(w.window, w.line, r) { return }                          // 485
        hearBack(w.window, w.line, r)
        guard r.ok, !say.isEmpty else {
            setState(w.window, w.line, "failed")
            note(w.window, failure(r))
            return
        }
        setState(w.window, w.line, "answered")
        var rows = chats[w.window] ?? []
        let at = w.line.flatMap { l in rows.firstIndex { $0.id == l } }.map { $0 + 1 } ?? rows.count
        let quota = r.bot?.quota == true
        let pictures = keepPictures(r.bot?.images, files)
        let line = BotLine(who: quota ? "" : w.window, text: say, rid: r.id, msg: r.bot?.msg,
                           images: pictures.isEmpty ? nil : pictures, canReact: !quota && r.bot?.msg != nil)
        rows.insert(BotRow(line: line), at: min(at, rows.count))
        if let rel = r.bot?.relay {                                   // 331：它转给了谁、那边说了什么，接在后面
            let more = Relay331.origin(rel, rid: r.id).map { BotRow(line: $0) }
            rows.insert(contentsOf: more, at: min(at + 1, rows.count))
            let his = w.line.flatMap { l in rows.first { $0.id == l }.map { $0.line.voice?.words ?? $0.line.text } } ?? ""
            keepCopy(rel.doer, Relay331.copy(rel, his: his, rid: r.id))
        }
        chats[w.window] = rows
        save()
        if !quota { heardOutside(w.window, name: name(w.window), say: say, r) }
        if !quota { AutoRead.shared.hear(id: r.id, say) }                // 425：新回来的这条自动念
    }

    private func groupAnswer(_ r: ButlerResult, _ g: GroupReply) {
        // 窗是哪个：在等的请求认得；不认得（app 被杀过、晚到的信）看这封说是哪个群
        let w = waits[r.id]
        guard let window = w?.window ?? g.id, group(window) != nil || chats[window] != nil else { return }
        let his = w?.line ?? chats[window]?.first { $0.line.who == "he" && $0.line.rid == r.id }?.id      // 485
        if markDeaf(window, his, r) { waits.removeValue(forKey: r.id); return }
        hearBack(window, his, r)
        let seq = g.seq ?? 1
        var rows = chats[window] ?? []
        let says = (g.messages ?? []).filter { !$0.text.isEmpty || !($0.acts ?? []).isEmpty || !($0.need ?? []).isEmpty }
        var need: [String] = []
        if !says.isEmpty, let at = BotLog.slot(rid: r.id, seq: seq, in: rows.map(\.line)) {
            var add: [BotRow] = []
            for m in says {
                if !m.text.isEmpty { add.append(BotRow(line: BotLine(who: m.bot, text: m.text, rid: r.id, seq: seq, msg: m.msg, meet: m.meet))) }   // 333
                guard m.bot == BotID.shutong else { continue }
                if let n = m.need, !n.isEmpty, (w?.round ?? 2) < 2 { need = n }
                for card in ShutongModel.shared.groupActs(m.acts ?? []) {
                    add.append(BotRow(line: BotLine(who: BotID.shutong, text: "", rid: r.id, seq: seq), card: card))
                }
            }
            rows.insert(contentsOf: add, at: min(at, rows.count))
            chats[window] = rows
            if let m = says.first(where: { !$0.bot.isEmpty }) { heardOutside(window, name: name(m.bot), say: m.text, r) }
            AutoRead.shared.hear(id: "\(r.id)#\(seq)", says.map(\.text).joined(separator: "\n"))      // 425：群里这一封的话
        }
        if let w, !need.isEmpty {                                  // 小书童要看全文：再寄一轮，只让它回
            ask(window, line: w.line ?? UUID(), round: 2, to: BotID.shutong, full: ShutongModel.shared.fullTexts(need))
        }
        if !r.ok {
            waits.removeValue(forKey: r.id)
            setState(window, w?.line, "failed")
            note(window, failure(r))
            return
        }
        if g.done == true {
            waits.removeValue(forKey: r.id)
            if !stillWaiting(w?.line) { setState(window, w?.line, "answered") }
        } else {
            waits[r.id]?.at = Date()                               // 还有下一封：等着
        }
        save()
    }

    /// 切到后台时来的话、大管家又没发 Bark：手机自己弹一条
    private func heardOutside(_ window: String, name: String, say: String, _ r: ButlerResult) {
        guard let app, app.demo == nil, UIApplication.shared.applicationState != .active, r.bark != true else { return }
        ButlerNotice.post(title: name, body: say, id: r.id)
    }

    // ---------------------------------------------------------------- 群里小书童的卡
    private func changeCard(_ window: String, _ row: UUID, _ change: (inout ShutongLine) -> Void) {
        guard let i = chats[window]?.firstIndex(where: { $0.id == row }), var c = chats[window]?[i].card else { return }
        change(&c)
        chats[window]?[i].card = c
        save()
    }

    func strike(_ window: String, _ row: UUID, _ k: Int) {
        changeCard(window, row) { c in
            guard c.state == "pending" else { return }
            if let j = c.struck.firstIndex(of: k) { c.struck.remove(at: j) } else { c.struck.append(k) }
        }
    }

    func cancel(_ window: String, _ row: UUID) {
        changeCard(window, row) { c in if c.state == "pending" { c.state = "cancelled" } }
    }

    func confirm(_ window: String, _ row: UUID) {
        guard let i = chats[window]?.firstIndex(where: { $0.id == row }), let c = chats[window]?[i].card, c.state == "pending" else { return }
        let done = ShutongModel.shared.groupRun(c)
        chats[window]?[i].card?.state = "done"
        let rows = done.map { BotRow(line: BotLine(who: BotID.shutong, text: ""), card: $0) }
        chats[window]?.insert(contentsOf: rows, at: i + 1)
        save()
    }

    // ---------------------------------------------------------------- 超时（ButlerService.look 每 5 秒叫）
    func tick() {
        guard loaded, !waits.isEmpty else { return }
        let now = Date()
        for (rid, w) in waits {
            if w.quiet || w.late {                                      // 252：信在信箱里，晚了也会办
                if now.timeIntervalSince(w.at) > 86_400 { waits[rid] = nil }
                continue
            }
            let talking = w.action == "chat" || w.action == "say"
            if now.timeIntervalSince(w.at) <= (talking ? 300 : 90) { continue }
            if let made = w.made {                                      // 256：停转圈、字留着；回信晚到照样认
                waits[rid]?.late = true
                busy.remove(w.window)
                newError[made.page] = t(w.queued ? "shutong.queued" : "bots.noAnswer")
                continue
            }
            if talking { sayFailed(rid, t("bots.noAnswer")) } else { opFailed(rid, t("bots.noAnswer")) }
        }
    }

    // ---------------------------------------------------------------- 截图、UI 测试用的假大管家（Demo）
    /// 一个机器人、一个群，里面有几句
    func demoSeed() {
        guard app?.demo != nil else { return }
        loaded = true
        let z = zh
        let cook = BotCard(id: "bdemo0001", name: z ? "老厨子" : "Chef", desc: z ? "管做饭，问吃什么找他" : "Food: what to eat and how", gear: "Sonnet 中")
        let money = BotCard(id: "bdemo0002", name: z ? "账房" : "Ledger", desc: z ? "记账、算钱" : "Sums and budgets", gear: "Sonnet 中")
        bots = [BotCard(id: BotID.shutong, name: BotsModel.scribeName, desc: "", builtin: true), cook, money]
        groups = [BotGroup(id: "gdemo0001", name: z ? "晚饭群" : "Dinner club", members: [cook.id, money.id])]
        demoMemory[cook.id] = [BotMemo(date: "2026-11-28", text: z ? "他不吃香菜" : "No cilantro for him")]
        demoSkills[cook.id] = BotSkills(line: z ? "这行活：给他定晚饭" : "The trade: his dinners", items: [      // 336
            BotSkill(kind: "做法", date: "2026-12-03", text: z ? "先问今天几点下班，再定菜" : "Ask when his shift ends, then pick"),
            BotSkill(kind: "标准", date: "2026-12-03", text: z ? "一顿饭三十分钟内做完" : "Dinner done in thirty minutes"),
            BotSkill(kind: "自查", date: "2026-12-03", text: z ? "菜单里有香菜吗？" : "Any cilantro on the list?"),
            BotSkill(kind: "经验", date: "2026-12-01", text: z ? "他嫌菜名太长" : "Dish names too long for him", struck: true),
            BotSkill(kind: "经验", date: "2026-12-03", text: z ? "他嫌菜谱太长，下回三行以内" : "Recipes too long: three lines next time")])
        chats = ["gdemo0001": [BotRow(line: BotLine(who: "he", text: z ? "周末吃什么" : "Weekend dinner?", state: "answered")),
                               BotRow(line: BotLine(who: cook.id, text: z ? "包饺子。" : "Dumplings."))]]
    }

    /// 252：掌眼窗里的样子：昨天聊过一串，今天定时活寄来四句（故意先到第 2 句），两条定时活。走的是真的收信那条路
    func demoEye() {
        guard app?.demo != nil else { return }
        loaded = true
        BotPictures.demo = true
        let z = zh
        let eye = BotCard(id: "bdemoeye1", name: z ? "掌眼" : "Curator", desc: z ? "每天寄几条好设计" : "A few good designs a day", gear: "Sonnet 中")
        bots = [BotCard(id: BotID.shutong, name: BotsModel.scribeName, desc: "", builtin: true), eye]
        demoMemory[eye.id] = []
        demoJobs[eye.id] = [BotJob(id: "j0000001", when: z ? "每天 20:45" : "Daily 20:45", kind: "设计日课", what: z ? "设计日课" : "Design lesson", on: true),
                            BotJob(id: "j0000002", when: z ? "每天 08:00" : "Daily 08:00", kind: "查资料", what: z ? "查一下新加坡天气" : "Singapore weather", on: true)]
        let old = Date().addingTimeInterval(-86_400)
        chats[eye.id] = (1...10).map { i in
            BotRow(line: BotLine(who: i % 2 == 0 ? eye.id : "he", text: z ? "昨天第 \(i) 句" : "Yesterday \(i)",
                                 at: old.addingTimeInterval(Double(i)), state: "answered"))
        }
        let wire = DemoDesign.pictures()
        let texts = z ? ["第一条 刺点：整屏只有一根烧红的铁丝\n差别：同类堆卡片，它只留一根线\n能偷的招：一个主角，别的全退后",
                         "第二条 少数派\n刺点：灰字符堆成的波团漫过白字列表",
                         "第三条 刺点：酒红漆管直角垂下喇叭罩",
                         "今天就这些。看了 18 个，刷掉 15 个。"]
                      : ["One. The punctum: a single red-hot wire\nBorrow: one hero, everything else steps back",
                         "Two. Minority pick\nThe punctum: a wave of grey glyphs over a white list",
                         "Three. The punctum: a wine-red pipe bends straight down",
                         "That’s all for today. 18 looked at, 15 dropped."]
        for n in [2, 1, 3, 4] {
            let imgs: [String] = n == 4 ? [] : [1, 2].map { "附件/zdemo\(n)-\($0).jpg" }
            var files: [String: Data] = [:]
            for (k, p) in imgs.enumerated() { files[p] = wire[(n - 1) % wire.count][k] }
            let data: [String: Any] = ["v": 1, "id": "bm-demo\(n)", "kind": BotPost.kind, "bot": eye.id, "msg": "zdemo\(n)", "text": texts[n - 1],
                                       "images": imgs, "react": n < 4, "run": "j0000001-demo", "seq": n, "last": n == 4,
                                       "item": n < 4 ? "zdemo\(n)" : "", "at": ISOTime.string(Date().addingTimeInterval(-60))]
            if let j = try? JSONSerialization.data(withJSONObject: data), let d = try? JSONDecoder().decode(ButlerDelivery.self, from: j) {
                post(d, files: files)
            }
        }
    }

    /// 287：照 12-01 Song 发消息卡死那个窗搭的：御用试毒员，前面聊过几句，16:03 端来三碗（每碗三张 1080 宽的游戏截图、一大段字、一个网址），
    /// 再一句收尾；他说了句「以后别皇帝我听着别扭」，往下又聊了十几句。别的窗照 265 的重窗口塞满（存聊天记录跟真的一样重）
    static let shidu = "bdemosd01"

    /// fresh：照 20:57 那一下：三碗、收尾那句就是最后几条（他还没说话），图和网址就在输入框上面
    func demoShidu(fresh: Bool = false) {
        guard app?.demo != nil else { return }
        demoHeavy()
        let z = zh
        let sd = BotCard(id: BotsModel.shidu, name: z ? "御用试毒员" : "Royal taster", desc: z ? "每周端几碗游戏" : "A few games a week", gear: "Opus 高")
        bots.append(sd)
        let base = Date().addingTimeInterval(-3600 * 6)
        var rows: [BotRow] = []
        func add(_ who: String, _ text: String, images: [String]? = nil, msg: String? = nil) {
            let at = base.addingTimeInterval(Double(rows.count) * 120)
            rows.append(BotRow(line: BotLine(who: who, text: text, at: at, state: who == "he" ? "answered" : "",
                                             msg: msg, images: images, canReact: msg != nil)))
        }
        for i in 0..<5 {
            add("he", z ? "这周有什么好玩的 \(i)" : "Anything good this week \(i)")
            add(sd.id, z ? "奴才这就去尝，晚些端上来。" : "Tasting now, will serve later.")
        }
        let games = [(241930, z ? "《中土世界：暗影魔多》" : "Middle-earth: Shadow of Mordor"), (220440, z ? "《DmC：鬼泣》" : "DmC: Devil May Cry"),
                     (257850, z ? "《Hyper Light Drifter》" : "Hyper Light Drifter")]
        var seed = 0
        for (n, g) in games.enumerated() {
            let names: [String] = (1...3).map { k in
                seed += 1
                let name = "shidu-\(g.0)-\(k).jpg"
                BotPictures.save(HeavyDemo.gameShot(seed), name: name)
                return name
            }
            let reason = z
                ? "奴才先报：这碗最合皇上胃口，放心下筷。皇上玩过的那几款都是奇幻大地图、第三人称拿刀砍，这碗手底下更利落，一群怪围上来照样能挨个收拾。新鲜在头目会记仇：被皇上砍跑的、把皇上弄死的，下回带着疤和新本事回来寻仇，仇家是自己一刀一刀养出来的。头一两个小时就能尝出味道。剧情和过场都有配音，路上捡的传说文字多些，陪玩能念给皇上听。"
                : "Your taster reports: this bowl suits you best. Big fantasy map, third person, a blade in hand, crisper than what you played before. The twist: bosses hold grudges and come back with scars and new tricks. You can tell in the first hour or two. Fully voiced."
            let text = (z ? "第\(["一", "二", "三"][n])碗 · \(g.1)\n类型：动作\n" : "Bowl \(n + 1) · \(g.1)\nGenre: action\n") + reason
                + (z ? "\n打 2 折 S$5.80（原价 S$29.00） · 手柄完整支持 · 有英文配音 · Steam 全部语言好评 91%（6.4 万条）"
                     : "\n80% off S$5.80 (was S$29.00) · Full controller support · English voice · 91% positive (64k)")
                + "\nhttps://store.steampowered.com/app/\(g.0)/"
            add(sd.id, text, images: names, msg: "sd\(n + 1)")
        }
        add(sd.id, z ? "臣先尝过了，三碗都没毒。要哪碗，说「第二碗」「要那个砍怪的」；全不合胃口就说「都不要」。免费和有试玩的臣下到掌机上，要钱的只报价。"
                     : "Tasted all three, no poison. Say “bowl two” or “the slashing one”; “none” if nothing fits.")
        if fresh {
            chats[sd.id] = rows
            return
        }
        add("he", z ? "以后别皇帝我听着别扭" : "Stop calling me emperor, it's weird")
        add(sd.id, z ? "得嘞，龙袍收了。以后就叫你老板，有好吃的照样先替你尝。" : "Fine, robe's off. Boss it is.")
        for i in 0..<12 {
            add("he", z ? "第 \(i) 句：第二碗多少钱来着" : "Line \(i): how much was bowl two")
            add(sd.id, z ? "第二碗打 2.5 折，S$9.22，原价 S$36.90，手柄完整支持。" : "Bowl two is 75% off, S$9.22, full controller support.")
        }
        chats[sd.id] = rows
    }

    /// 265：跟真的一样重的窗口：像素走私犯 200 条（一百多张 1100 宽的长图、每条一段长话加网址）、群 200 条、小书童 200 条
    func demoHeavy() {
        guard app?.demo != nil else { return }
        loaded = true
        BotPictures.demo = true
        let z = zh
        let px = BotCard(id: HeavyDemo.bot, name: z ? "像素走私犯" : "Pixel smuggler", desc: z ? "每天寄几条好设计" : "A few good designs a day", gear: "Sonnet 中")
        let cook = BotCard(id: "bdemo0001", name: z ? "老厨子" : "Chef", desc: z ? "管做饭，问吃什么找他" : "Food: what to eat and how", gear: "Sonnet 中")
        bots = [BotCard(id: BotID.shutong, name: BotsModel.scribeName, desc: "", builtin: true), px, cook]
        groups = [BotGroup(id: HeavyDemo.group, name: z ? "设计群" : "Design club", members: [px.id, cook.id])]
        let pics = HeavyDemo.pictures()
        var n = 0
        func put(_ k: Int) -> [String]? {
            guard k > 0 else { return nil }
            return (0..<k).map { _ in
                n += 1
                let name = "heavy-\(n).jpg"
                BotPictures.save(pics[n % pics.count], name: name)
                return name
            }
        }
        let base = Date().addingTimeInterval(-86_400 * 20)
        chats[px.id] = (0..<200).map { i in
            let at = base.addingTimeInterval(Double(i) * 3600)
            if i % 10 == 9 { return BotRow(line: BotLine(who: "he", text: HeavyDemo.ask(i - 1, z), at: at, state: "answered")) }
            let k = i % 7 == 0 ? 3 : (i % 3 == 0 ? 0 : 1)
            return BotRow(line: BotLine(who: px.id, text: HeavyDemo.paragraph(i, z), at: at, msg: "zh\(i)", images: put(k), canReact: true))
        }
        chats[HeavyDemo.group] = (0..<200).map { i in
            let at = base.addingTimeInterval(Double(i) * 1800)
            let who = i % 3 == 0 ? "he" : (i % 3 == 1 ? px.id : cook.id)
            return BotRow(line: BotLine(who: who, text: HeavyDemo.paragraph(i, z), at: at, state: who == "he" ? "answered" : "",
                                        msg: who == "he" ? nil : "zg\(i)", images: who == px.id && i % 8 == 1 ? put(1) : nil))
        }
    }

    private func fakeReply(_ rid: String, stage: String, ok: Bool = true, bot: BotReply? = nil, group: GroupReply? = nil, error: String? = nil) {
        var r = ButlerResult(id: rid, note: "", ok: ok, text: bot?.say, changes: nil, error: error, host: "电脑", stage: stage)
        r.bot = bot
        r.group = group
        if demoVoice.contains(rid) { r.heardVoice = VoiceHeard485(verbatim: zh ? "这批刀下周能到吗" : "Will the tools arrive next week?", ears: "gemini") }
        answer(r)
    }

    private func fake(_ req: ButlerRequest) {
        let z = zh
        if req.audio != nil { demoVoice.insert(req.id) }
        if bots.isEmpty { bots = [BotCard(id: BotID.shutong, name: BotsModel.scribeName, desc: "", builtin: true)] }
        Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if let a = req.group {
                self.fakeGroup(req.id, a, z)
            } else if let a = req.bot {
                self.fakeBot(req.id, a, z)
            }
        }
    }

    private func fakeBot(_ rid: String, _ a: BotAsk, _ z: Bool) {
        let id = a.id ?? ""
        switch a.action {
        case "list":
            fakeReply(rid, stage: "bot", bot: BotReply("list", bots: bots, groups: groups))
        case "new":
            if a.name == "Nope" {                                       // 256 UI 测试：大管家回 error
                fakeReply(rid, stage: "bot", ok: false, error: z ? "合伙人满 12 个了，先开掉一个" : "12 partners already. Fire one first.")
                return
            }
            let nid = "bdemo\(1000 + bots.count)"
            let b = BotCard(id: nid, name: a.name ?? "", desc: a.desc ?? "", gear: "Sonnet 中", persona: a.persona ?? "",
                            style: a.style ?? "")
            demoMemory[nid] = [BotMemo(date: "2026-11-28", text: z ? "他爱喝茶" : "He likes tea"),
                               BotMemo(date: "2026-11-28", text: z ? "周日他值班" : "On shift Sunday")]
            fakeReply(rid, stage: "bot", bot: BotReply("new", id: nid, bot: b, memory: demoMemory[nid], bots: bots + [b], groups: groups))
        case "edit", "forget", "memory", "skill-delete", "skill-edit":
            guard var b = card(id) else { fakeReply(rid, stage: "bot", ok: false, error: "?"); return }
            if a.action == "edit" { b.name = a.name ?? b.name; b.desc = a.desc ?? b.desc; b.persona = a.persona; b.style = a.style }
            if a.action == "forget" { demoMemory[id]?.removeAll { $0.text == a.text } }
            if a.action == "skill-delete" { demoSkills[id]?.items.removeAll { $0.text == a.text } }               // 336
            if a.action == "skill-edit", let i = demoSkills[id]?.items.firstIndex(where: { $0.text == a.text }) {
                demoSkills[id]?.items[i].text = a.skill ?? ""
                demoSkills[id]?.items[i].struck = nil
            }
            b.persona = b.persona ?? profiles[id]?.persona ?? (id == BotID.shutong ? "" : z ? "嘴碎，热心。" : "Chatty and kind.")
            b.style = b.style ?? profiles[id]?.style ?? ""
            let list = bots.map { $0.id == id ? b : $0 }
            fakeReply(rid, stage: "bot", bot: BotReply(a.action, id: id, bot: b, memory: demoMemory[id] ?? [], bots: list, groups: groups,
                                                       skills: id == BotID.shutong ? nil : demoSkills[id] ?? BotSkills(), cases: ProcessInfo.processInfo.environment["YIYE_PROBE495"] == nil ? nil : [BotCase(date: "2026-12-19", text: "先吃饭，再算钱。", why: "不讲道理，先把人稳住", struck: false), BotCase(date: "2026-12-18", text: "撤回过的这条", why: "x", struck: true)]))
        case "delete":
            fakeReply(rid, stage: "bot", bot: BotReply("delete", id: id, bots: bots.filter { $0.id != id }, groups: groups))
        case "chat":
            let text = a.text ?? ""
            if text.contains("卸") || text.lowercased().contains("uninstall") {          // 331：转给小书童
                let rel = BotRelay(to: BotID.shutong, toName: BotsModel.scribeName, from: id, fromName: name(id), ask: text,
                                   say: z ? "好，交给掌机卸。" : "OK, the handheld will uninstall it.", state: "going")
                fakeReply(rid, stage: "bot", bot: BotReply("chat", id: id, say: z ? "卸载归小书童管，我让它去。" : "Uninstalling is the scribe’s job. Passing it on.",
                                                           relay: rel))
                Task {                                                     // 掌机卸完：后来那封
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    let data: [String: Any] = ["v": 1, "id": "bm-relay-\(rid)", "kind": BotPost.kind, "bot": id, "msg": "r\(rid.prefix(8))",
                                               "text": z ? "卸了《LIMBO》，腾出 0.1 GB，C: 现在剩 414 GB（44%），存档没删。"
                                                         : "Uninstalled LIMBO: 0.1 GB freed, 414 GB left on C: (44%). Saves kept.",
                                               "relay": ["by": BotID.shutong, "byName": BotsModel.scribeName, "from": id, "fromName": self.name(id),
                                                         "state": "done"], "at": ISOTime.string(Date())]
                    if let j = try? JSONSerialization.data(withJSONObject: data), let d = try? JSONDecoder().decode(ButlerDelivery.self, from: j) {
                        self.post(d, files: [:])
                    }
                }
                return
            }
            let say = (z ? "好嘞：" : "Aye: ") + text
            fakeReply(rid, stage: "bot", bot: BotReply("chat", id: id, say: say))
            if text.contains("以后") || text.lowercased().contains("from now on") {            // 336：挨了说，记进本事本
                let lesson = z ? "他嫌太啰嗦，下回三句以内" : "Too wordy for him: three sentences next time"
                demoSkills[id, default: BotSkills()].items.append(BotSkill(kind: "经验", date: "2026-12-03", text: lesson))
                Task {
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    let data: [String: Any] = ["v": 1, "id": "bm-skill-\(rid)", "kind": BotPost.kind, "bot": id, "msg": "k\(rid.prefix(8))",
                                               "text": (z ? "记下了：" : "Noted: ") + lesson, "strip": "skill", "at": ISOTime.string(Date())]
                    if let j = try? JSONSerialization.data(withJSONObject: data), let d = try? JSONDecoder().decode(ButlerDelivery.self, from: j) {
                        self.post(d, files: [:])
                    }
                }
            }
        case "praise":
            fakeReply(rid, stage: "bot", bot: BotReply("praise", id: id, praised: a.undo == true ? [] : [BotPraise(text: "", why: "")]))
        case "react":
            fakeReply(rid, stage: "bot", bot: BotReply("react", id: id, msg: a.msg, react: a.react))
        case "jobs", "job-on", "job-off", "job-delete":
            if a.action == "job-delete" { demoJobs[id]?.removeAll { $0.id == a.job } }
            if let i = demoJobs[id]?.firstIndex(where: { $0.id == a.job }) { demoJobs[id]?[i].on = a.action == "job-on" }
            fakeReply(rid, stage: "bot", bot: BotReply(a.action, id: id, jobs: demoJobs[id] ?? []))
        default:
            break
        }
    }

    /// 群里说一句：两个机器人回，分两封，故意倒着到（第 2 封先到、带 done），屏上该按 1、2 摆
    private func fakeGroup(_ rid: String, _ a: BotAsk, _ z: Bool) {
        let id = a.id ?? ""
        switch a.action {
        case "say" where (a.text ?? "").contains("开会") || (a.text ?? "").lowercased().contains("meet"):
            fakeMeeting(rid, id, z)
        case "say":
            let members = group(id)?.members ?? []
            let first = members.first ?? BotID.shutong
            let second = members.dropFirst().first ?? first
            fakeReply(rid, stage: "group", group: GroupReply("say", id: id, seq: 2, done: true,
                      messages: [GroupSay(bot: second, text: z ? "第二句：我来算钱" : "Second: I’ll do the sums")]))
            Task {
                try? await Task.sleep(nanoseconds: 600_000_000)
                self.fakeReply(rid, stage: "group", group: GroupReply("say", id: id, seq: 1, done: false,
                               messages: [GroupSay(bot: first, text: z ? "第一句：包饺子" : "First: dumplings")]))
            }
        case "new":
            let nid = "gdemo\(1000 + groups.count)"
            let g = BotGroup(id: nid, name: a.name ?? "", members: a.members ?? [], chief: a.chief ?? BotID.shutong)
            fakeReply(rid, stage: "group", group: GroupReply("new", id: nid, bots: bots, groups: groups + [g]))
        case "edit":
            let list = groups.map { g -> BotGroup in
                var n = g
                if g.id == id { n.name = a.name ?? g.name; n.members = a.members ?? g.members; n.chief = a.chief ?? g.chief }
                return n
            }
            fakeReply(rid, stage: "group", group: GroupReply("edit", id: id, bots: bots, groups: list))
        case "delete":
            fakeReply(rid, stage: "group", group: GroupReply("delete", id: id, bots: bots, groups: groups.filter { $0.id != id }))
        default:
            fakeReply(rid, stage: "group", group: GroupReply("list", bots: bots, groups: groups))
        }
    }
}

extension BotsModel {
    /// 333：假大管家开一次会：小条、队长先说、别人的看法、分活、两人交差、汇总；掌机装好那句过一会儿进群
    fileprivate func fakeMeeting(_ rid: String, _ id: String, _ z: Bool) {
        let members = group(id)?.members ?? []
        let lead = members.dropFirst().first ?? members.first ?? BotID.shutong
        let other = members.first ?? lead
        let mid = "mdemo\(rid.prefix(4))"
        func meet(_ role: String, icon: String? = nil, what: String? = nil, parts: [MeetPart]? = nil) -> GroupMeet {
            GroupMeet(id: mid, role: role, icon: icon, chief: lead, what: what, parts: parts)
        }
        let pick = z ? "挑一款今晚玩的会员游戏" : "Pick a Game Pass game for tonight"
        let install = z ? "把挑中的那款装到掌机上" : "Install it on the handheld"
        let seqs: [[GroupSay]] = [
            [GroupSay(bot: "", text: z ? "这次\(name(lead))当队长" : "\(name(lead)) leads this one", meet: meet("strip", icon: "chief")),
             GroupSay(bot: lead, text: z ? "这次我当队长。先挑，再装，十分钟内给你结果。" : "I’ll lead. Pick first, install second, ten minutes.",
                      meet: meet("chief"))],
            [GroupSay(bot: other, text: z ? "今晚就二十分钟一局的，别上开放世界。" : "Short runs tonight. No open worlds.", meet: meet("view"))],
            [GroupSay(bot: lead, text: z ? "这么分：\(name(other))挑，小书童装。" : "Here’s the split: \(name(other)) picks, the scribe installs.",
                      meet: meet("plan", parts: [MeetPart(who: other, name: name(other), what: pick),
                                                 MeetPart(who: BotID.shutong, name: BotsModel.scribeName, what: install)]))],
            [GroupSay(bot: other, text: z ? "就它：《Hades》，一局二十分钟，会员里有。" : "Hades. Twenty-minute runs, in Game Pass.",
                      meet: meet("report", what: pick)),
             GroupSay(bot: BotID.shutong, text: z ? "转给掌机装《Hades》，装好在群里说。" : "The handheld is installing Hades. I’ll say when it’s done.",
                      meet: meet("report", what: install))],
            [GroupSay(bot: lead, text: z ? "挑了《Hades》，掌机在装，装好小书童在群里说。满意吗？" : "Hades it is, installing now. Happy with that?",
                      meet: meet("sum", parts: [MeetPart(who: other, name: name(other), what: pick, state: "done"),
                                                MeetPart(who: BotID.shutong, name: BotsModel.scribeName, what: install, state: "going")]))],
        ]
        Task {
            for (n, says) in seqs.enumerated() {
                try? await Task.sleep(nanoseconds: 250_000_000)
                self.fakeReply(rid, stage: "group", group: GroupReply("say", id: id, seq: n + 1, done: n == seqs.count - 1, messages: says))
            }
            try? await Task.sleep(nanoseconds: 900_000_000)
            let data: [String: Any] = ["v": 1, "id": "bm-meet-\(rid)", "kind": BotPost.kind, "bot": BotID.shutong, "group": id,
                                       "msg": "r\(rid.prefix(8))", "text": z ? "《Hades》装好了，掌机上直接玩。" : "Hades is installed. Ready on the handheld.",
                                       "relay": ["by": BotID.shutong, "byName": BotsModel.scribeName, "from": id, "fromName": self.name(id),
                                                 "state": "done"], "at": ISOTime.string(Date())]
            if let j = try? JSONSerialization.data(withJSONObject: data), let d = try? JSONDecoder().decode(ButlerDelivery.self, from: j) {
                self.post(d, files: [:])
            }
        }
    }
}

/// 287：存聊天记录（bots.json）在后台写：一个排队的线程，按先后写；后面又来了一份，前面没轮到的那份就不写了（反正要被盖掉）
private final class BotsSaver: @unchecked Sendable {
    private struct Box: @unchecked Sendable { let store: BotsStore }
    private let q = DispatchQueue(label: "lab.qianshou.yiye.bots-save", qos: .utility)
    private let lock = NSLock()
    private var latest = 0

    func write(_ store: BotsStore, to url: URL) {
        lock.lock()
        latest += 1
        let mine = latest
        lock.unlock()
        let box = Box(store: store)
        q.async {
            self.lock.lock()
            let stale = mine != self.latest
            self.lock.unlock()
            guard !stale else { return }
            if let d = try? JSONEncoder().encode(box.store) { try? d.write(to: url, options: .atomic) }
        }
    }
}
