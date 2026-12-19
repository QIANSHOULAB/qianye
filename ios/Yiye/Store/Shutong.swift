import Foundation
import Observation
import SwiftUI
import SwiftData
import UIKit
import AVFoundation
import YiyeKit

/// 聊天窗里的一行（136 书童）
struct ShutongLine: Codable, Identifiable, Equatable {
    var id = UUID()
    /// he 他说的 / say 书童说的 / receipt 一批的回执 / confirm 要他点头的 / note 一行小字（没动的、出错的）/ butler 大管家找他（158）
    var who: String
    var text: String
    var at = Date()
    /// he：在等的请求 id；confirm：哪种（chat / sweep）
    var rid: String?
    var mode: String = "chat"
    /// receipt：哪一批（能撤销）
    var batch: String?
    var undone = false
    /// receipt：新便签自动收拾的
    var auto = false
    /// confirm：要动手的（扔、合并……），struck 是他划掉的那几条的下标
    var acts: [ShutongAct]?
    var struck: [Int] = []
    /// he：waiting / answered / failed；confirm：pending / done / cancelled
    var state = ""
    /// guide：197 带路的卡（图存在 guides/<号>.jpg）
    var guide: GuideCard?
    /// ask203：要他点头的卡
    var ask203: ConfirmCard?
    /// 331：relay 传话的小条（RelayStrip，text 是名字）；bot 别的合伙人说的（by 是它的 id）
    var relay: String?
    var by: String?
    /// 485：他发的语音条（text 是空的）。state 多一个 deaf：大管家还不认，等着补寄
    var voice: VoiceClip485?

    /// 带给大脑、传话用的那句话
    var said: String { voice?.words ?? text }
}

/// 存在手机里的：聊天记录（最近 200 条）、最近 40 批的快照、这周的清理建议
private struct ShutongStore: Codable {
    var lines: [ShutongLine] = []
    /// 158：大管家的话还没看的（484：小书桌上点个冷色的点，不再自己弹出来）
    var unread: Bool? = nil
    var batches: [ShutongBatch] = []
    var slip: ShutongLine?
    var sweepRid: String?
}

/// 136 书童：住在一叶笺里的小帮手。大管家当大脑，这里当手：
/// - 新便签一存下就收拾（语音的去口水、起标题、进文件夹；打字的、拍照的只起标题、进文件夹）；
/// - 聊天窗里他说一句（打字或者按住说），大脑回一串动作，查过再做；扔东西、合并的先列出来，他点「照办」才做；
/// - 每周日一次清理建议：主页顶上一张纸条，他过目、划掉不扔的、点「照扔」才扔。
/// 每一批一个快照，回执上「撤销这一批」一点全回去。
@MainActor @Observable
final class ShutongModel {
    static let shared = ShutongModel()
    static let maxLines = 200
    static let maxBatches = 40
    static let catalogMax = 400

    @ObservationIgnored weak var app: AppModel?
    /// 聊天窗开着。357 起小书童的聊天页是合伙人那摞页里的一页，开关、读都转给 BotsModel（别处照旧 open = true / false）
    var open: Bool {
        get { BotsModel.shared.scribeOpen }
        set { if newValue { BotsModel.shared.openScribe() } else { BotsModel.shared.closeScribe() } }
    }
    var lines: [ShutongLine] = []
    var input = ""
    /// 按住说话：在录 / 录完在等大管家认字
    var recording = false
    var hearing = false
    /// 每周日的清理建议（主页顶上那张纸条）
    var slip: ShutongLine?
    /// 158：大管家的话还没看
    var unread = false

    @ObservationIgnored private var batches: [ShutongBatch] = []
    /// 250：撤销一批以后，别的窗（机器人群）里的回执也跟着重画
    private var batchRevision = 0
    /// 250：机器人聊天窗借这里按住说话：认出来的字交给它，不进小书童的输入框
    @ObservationIgnored private var hearSink: ((String) -> Void)?
    @ObservationIgnored private var sweepRid: String?
    @ObservationIgnored private var chatWait: [String: (line: UUID, round: Int, at: Date)] = [:]
    @ObservationIgnored private var hearWait: Set<String> = []
    /// 426：点一下说话寄去认的几条：认回来（或等不到）就交给发那头，只交一次
    @ObservationIgnored private var tapWait: [String: (fallback: String, deliver: (String) -> Void)] = [:]
    @ObservationIgnored private var nextTry: [UUID: Date] = [:]
    /// 143：收拾请求正在寄着的几条
    @ObservationIgnored private var tidySending: Set<UUID> = []
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var recURL: URL?
    @ObservationIgnored private var recStart = Date.distantPast
    @ObservationIgnored private var loaded = false
    /// 197：带路卡的小图
    @ObservationIgnored private var guidePictures: [String: Data] = [:]

    private var zh: Bool { app?.lang.isZh ?? true }
    private func t(_ k: String) -> String { app?.lang.t(k) ?? k }

    /// 在等大脑回话的（聊天窗里显示「书童在想」）
    var thinking: Bool { lines.contains { $0.who == "he" && $0.state == "waiting" } }

    // ---------------------------------------------------------------- 存
    private var file: URL? {
        guard app?.demo == nil, let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("shutong.json")
    }

    func load() {
        guard !loaded else { return }
        loaded = true
        guard let file, let d = try? Data(contentsOf: file), let s = try? JSONDecoder().decode(ShutongStore.self, from: d) else { return }
        lines = s.lines
        unread = s.unread ?? false
        batches = s.batches
        slip = s.slip
        sweepRid = s.sweepRid
        // app 被杀过：还在等的那几句，回信来了照样认（按请求 id），超时的下面 tick 里收
        for l in lines where l.who == "he" && l.state == "waiting" { if let r = l.rid { chatWait[r] = (line: l.id, round: 1, at: l.at) } }
    }

    private func save() {
        if lines.count > ShutongModel.maxLines {
            VoiceBar.drop(lines.prefix(lines.count - ShutongModel.maxLines).compactMap(\.voice?.file))
            lines.removeFirst(lines.count - ShutongModel.maxLines)
        }
        if batches.count > ShutongModel.maxBatches { batches.removeFirst(batches.count - ShutongModel.maxBatches) }
        guard let file else { return }
        var s = ShutongStore(lines: lines, batches: batches, slip: slip, sweepRid: sweepRid)
        s.unread = unread
        if let d = try? JSONEncoder().encode(s) { try? d.write(to: file, options: .atomic) }
    }

    /// 设置里「清空书童聊天记录」：聊天记录清掉；快照留着（撤销还能用，只是看不到回执了）
    func clearChat() {
        VoiceBar.drop(lines.compactMap(\.voice?.file))
        lines = []
        save()
    }

    /// 回信来了认得出是书童的：在等的请求 id
    var waitingIDs: Set<String> { Set(chatWait.keys).union(hearWait).union(sweepRid.map { [$0] } ?? []) }

    // ---------------------------------------------------------------- 便签 ⇄ 书童眼里的样子
    private func snap(_ n: Note) -> ShutongNote {
        ShutongNote(id: n.id.uuidString, markdown: n.markdown, folder: n.folder?.name, pinned: n.pinned, trashed: n.trashed,
                    trashedAt: n.trashedAt, modifiedAt: n.modifiedAt, spoken: n.spoken, kind: n.kind,
                    manualPaper: n.pinnedTint != nil || CardDesk.shared.hidden(n),          // 448：汇报页的便签收拾时不碰
                    pinnedBy: n.shutongState.pinnedBy)
    }

    func allFolders() -> [Folder] {
        guard let app else { return [] }
        return ((try? app.context.fetch(FetchDescriptor<Folder>(sortBy: [SortDescriptor(\.order)]))) ?? []).filter { !$0.isListenOnly }
    }

    /// 现在的样子：便签（听力不算，扔了的也带上：撤销要放回）、文件夹名、书童自己建过几个
    func world() -> (notes: [String: ShutongNote], folders: [String], auto: Int) {
        guard let app else { return ([:], [], 0) }
        var notes: [String: ShutongNote] = [:]
        for n in app.allNotes() where n.kind != "listen" { notes[n.id.uuidString] = snap(n) }
        let fs = allFolders()
        return (notes, fs.map(\.name), fs.filter(\.auto).count)
    }

    private func card(_ n: Note) -> ShutongCard {
        ShutongCard(id: n.id.uuidString, title: n.title, folder: n.folder?.name ?? "", head: Markdown5.summary(n.markdown, maxChars: 200),
                    created: ISOTime.string(n.createdAt), modified: ISOTime.string(n.modifiedAt), chars: n.markdown.count, kind: n.kind,
                    locked: n.pinnedTint != nil || (n.pinned && !n.shutongState.pinnedBy) || CardDesk.shared.hidden(n))
    }

    func folderInfo() -> [ShutongFolderInfo] {
        allFolders().map { f in
            let live = (f.notes ?? []).filter { !$0.trashed }.sorted { $0.modifiedAt > $1.modifiedAt }
            return ShutongFolderInfo(name: f.name, auto: f.auto, count: live.count, samples: live.prefix(5).map(\.title))
        }
    }

    func history() -> [ShutongTalk] {
        lines.filter { $0.who == "he" || $0.who == "say" }.suffix(10).map { ShutongTalk(who: $0.who == "he" ? "he" : "shutong", text: String($0.said.prefix(400))) }
    }

    func catalog() -> [ShutongCard] {
        guard let app else { return [] }
        return app.allNotes().filter { !$0.trashed && $0.kind != "listen" }.sorted { $0.modifiedAt > $1.modifiedAt }
            .prefix(ShutongModel.catalogMax).map { card($0) }
    }

    /// 一条书童眼里的样子写回便签（标题、文件夹、正文、置顶、废纸篓、原话、改的时间）；镜像跟着走
    private func write(_ s: ShutongNote, to n: Note, folders: [String: Folder]) {
        guard let app else { return }
        let wasTrashed = n.trashed
        if n.markdown != s.markdown {
            n.markdown = s.markdown
            n.unsure = ""
        }
        n.folder = s.folder.flatMap { folders[$0] }
        n.pinned = s.pinned
        var st = n.shutongState
        st.pinnedBy = s.pinnedBy
        n.shutongState = st
        n.spoken = s.spoken
        n.trashed = s.trashed
        n.trashedAt = s.trashedAt
        n.modifiedAt = s.modifiedAt
        if s.trashed && !wasTrashed { app.mirror.trash(n.id); TodoDesk.shared.trashed([n]) }          // 162：小书童扔的也算
        else if !s.trashed && wasTrashed { app.mirror.restoreFromTrash(n.id); TodoDesk.shared.putBack([n.id]) }
        else if !s.trashed { app.mirror.saveSoon(n, attachments: app.attachments) }
    }

    private func folderMap() -> [String: Folder] {
        var m: [String: Folder] = [:]
        for f in allFolders() where m[f.name] == nil { m[f.name] = f }
        return m
    }

    // ---------------------------------------------------------------- 做一批、撤一批
    @discardableResult
    private func doBatch(_ acts: [ShutongAct], auto: Bool, record: Bool = true) -> ShutongBatch? {
        guard let app else { return nil }
        var (notes, folders, _) = world()
        let b = ShutongApply.run(acts, notes: &notes, folders: &folders, now: Date(), id: UUID().uuidString)
        guard !b.counts.isEmpty else { return nil }
        for name in b.made {
            if let f = app.folderNamed(name) { f.auto = true }
        }
        try? app.context.save()
        let fm = folderMap()
        for s in b.after {
            guard let id = UUID(uuidString: s.id), let n = app.note(id) else { continue }
            let textChanged = n.markdown != s.markdown
            write(s, to: n, folders: fm)
            if textChanged { NotificationCenter.default.post(name: .yiyeNoteReplaced, object: id) }
        }
        try? app.context.save()
        batches.append(b)
        if record {
            var line = receiptLine(b)
            line.auto = auto
            lines.append(line)
        }
        save()
        return b
    }

    private func receiptLine(_ b: ShutongBatch) -> ShutongLine {
        var line = ShutongLine(who: "receipt", text: ShutongReceipt.line(b.counts, zh: zh) ?? "")
        line.batch = b.id
        return line
    }

    // ---------------------------------------------------------------- 250 机器人群里的小书童
    /// 群里小书童那一封带给大脑的：目录、文件夹；要全文的第二轮带 full
    func groupAsk(round: Int, full: [String: String]?) -> ShutongAsk {
        load()
        return ShutongAsk(mode: "chat", round: round, notes: catalog(), folders: folderInfo(), full: full,
                          autoFolders: allFolders().filter(\.auto).count)
    }

    /// 群里小书童回的动作：跟聊天窗一样逐条查；扔、合并的列成清单等他点头；回执、清单、没动的那句交回群窗
    func groupActs(_ acts: [ShutongAct]) -> [ShutongLine] {
        load()
        guard !acts.isEmpty else { return [] }
        let (notes, folders, auto) = world()
        let c = ShutongPlan.check(acts, notes: notes, folders: folders, autoFolders: auto, mode: "chat")
        var out: [ShutongLine] = []
        if c.needsConfirm {
            out.append(ShutongLine(who: "confirm", text: "", acts: c.ok, state: "pending"))
        } else if !c.ok.isEmpty, let b = doBatch(c.ok, auto: false, record: false) {
            out.append(receiptLine(b))
        }
        if c.folderCapHit { out.append(ShutongLine(who: "note", text: t("shutong.folderCap"))) }
        if !c.skipped.isEmpty {
            let why = Array(Set(c.skipped.map { zh ? $0.why : ShutongModel.english($0.why) })).sorted().prefix(3).joined(separator: zh ? "；" : "; ")
            out.append(ShutongLine(who: "note", text: app?.lang.f("shutong.skipped", c.skipped.count, why) ?? why))
        }
        return out
    }

    /// 群里那张清单点了「照办」：划掉的不动，其余再查一遍再做
    func groupRun(_ l: ShutongLine) -> [ShutongLine] {
        let picked = (l.acts ?? []).enumerated().filter { !l.struck.contains($0.offset) }.map(\.element)
        let (notes, folders, auto) = world()
        let c = ShutongPlan.check(picked, notes: notes, folders: folders, autoFolders: auto, mode: "chat")
        guard !c.ok.isEmpty, let b = doBatch(c.ok, auto: false, record: false) else {
            return [ShutongLine(who: "note", text: t("shutong.nothingLeft"))]
        }
        return [receiptLine(b)]
    }

    /// 回执上「撤销这一批」：每条放回动之前；他后来又改过的那条不动，说一声
    func undo(_ batchID: String) {
        guard let app, let k = batches.firstIndex(where: { $0.id == batchID }), !batches[k].undone else { return }
        let b = batches[k]
        var (notes, folders, _) = world()
        let kept = Set(ShutongApply.undo(b, notes: &notes, folders: &folders))
        let fm = folderMap()
        for old in b.before where !kept.contains(old.id) {
            guard let id = UUID(uuidString: old.id), let n = app.note(id) else { continue }
            let textChanged = n.markdown != old.markdown
            write(old, to: n, folders: fm)
            if textChanged { NotificationCenter.default.post(name: .yiyeNoteReplaced, object: id) }
        }
        // 这一批建的文件夹：放回去以后空了就拿掉
        for f in allFolders() where f.auto && b.made.contains(f.name) && !folders.contains(f.name) && (f.notes ?? []).isEmpty {
            if app.settings.folderID == f.id.uuidString { app.settings.folderID = "" }
            app.context.delete(f)
        }
        try? app.context.save()
        batches[k].undone = true
        batchRevision += 1
        if let i = lines.firstIndex(where: { $0.batch == batchID }) { lines[i].undone = true }
        if !kept.isEmpty { lines.append(ShutongLine(who: "note", text: app.lang.f("shutong.keptAfterEdit", kept.count))) }
        save()
    }

    func isUndone(_ batchID: String) -> Bool {
        _ = batchRevision
        return batches.first { $0.id == batchID }?.undone ?? true
    }

    // ---------------------------------------------------------------- 查过再做
    /// 大脑回的一串动作：逐条查；扔、合并的先列出来等他点头；别的直接做。没动的记一笔
    private func act(_ acts: [ShutongAct], mode: String, say: String) {
        let (notes, folders, auto) = world()
        let c = ShutongPlan.check(acts, notes: notes, folders: folders, autoFolders: auto, mode: mode)
        if !say.isEmpty { lines.append(ShutongLine(who: "say", text: say)) }
        if c.needsConfirm {
            var l = ShutongLine(who: "confirm", text: "", acts: c.ok, state: "pending")
            l.mode = mode
            lines.append(l)
        } else if !c.ok.isEmpty {
            doBatch(c.ok, auto: false)
        }
        if c.folderCapHit { lines.append(ShutongLine(who: "note", text: t("shutong.folderCap"))) }
        if !c.skipped.isEmpty {
            let why = Array(Set(c.skipped.map { zh ? $0.why : ShutongModel.english($0.why) })).sorted().prefix(3).joined(separator: zh ? "；" : "; ")
            lines.append(ShutongLine(who: "note", text: app?.lang.f("shutong.skipped", c.skipped.count, why) ?? why))
        }
        save()
    }

    /// 没做的原因（YiyeKit 里是中文）：英文界面换成一句短的
    static func english(_ why: String) -> String {
        let map: [(String, String)] = [("不在白名单", "not allowed"), ("找不到", "note not found"), ("受保护", "protected (you pinned or colored it)"),
                                       ("已经有标题", "already has a title"), ("他放好的不挪", "already in a folder"), ("数字或代码", "numbers didn’t match"),
                                       ("合并后数字", "numbers didn’t match"), ("没有这个文件夹", "no such folder"), ("书童建的文件夹到", "folder limit reached"),
                                       ("文件夹名", "bad folder name"), ("标题不行", "bad title"), ("只收拾语音", "only voice notes get tidied")]
        return map.first { why.hasPrefix($0.0) }?.1 ?? "other"
    }

    /// 确认卡上点「照办」（清理建议是「照扔」）：划掉的不动，其余再查一遍（这期间可能变了）再做
    func confirm(_ lineID: UUID) {
        guard let i = lines.firstIndex(where: { $0.id == lineID }), lines[i].state == "pending" else { return }
        let l = lines[i]
        let picked = (l.acts ?? []).enumerated().filter { !l.struck.contains($0.offset) }.map(\.element)
        lines[i].state = "done"
        let (notes, folders, auto) = world()
        let c = ShutongPlan.check(picked, notes: notes, folders: folders, autoFolders: auto, mode: l.mode == "talk" ? "chat" : l.mode)
        if !c.ok.isEmpty { doBatch(c.ok, auto: false) } else { lines.append(ShutongLine(who: "note", text: t("shutong.nothingLeft"))) }
        save()
    }

    func cancel(_ lineID: UUID) {
        guard let i = lines.firstIndex(where: { $0.id == lineID }), lines[i].state == "pending" else { return }
        lines[i].state = "cancelled"
        save()
    }

    func strike(_ lineID: UUID, _ k: Int) {
        guard let i = lines.firstIndex(where: { $0.id == lineID }), lines[i].state == "pending" else { return }
        if let j = lines[i].struck.firstIndex(of: k) { lines[i].struck.remove(at: j) } else { lines[i].struck.append(k) }
        save()
    }

    /// 确认卡上一条怎么写：「扔：周末采购（3 个月没打开）」
    func describe(_ a: ShutongAct) -> String {
        let name: (String?) -> String = { [weak self] id in
            guard let self, let app = self.app, let s = id, let u = UUID(uuidString: s), let n = app.note(u) else { return "?" }
            return n.title.isEmpty ? self.t("note.untitled") : n.title
        }
        switch a.op {
        case "trash":
            let why = (a.why ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return name(a.note) + (why.isEmpty ? "" : (zh ? "（\(why)）" : " (\(why))"))
        case "merge": return app?.lang.f("shutong.mergeInto", name(a.note), name(a.into)) ?? ""
        case "title": return app?.lang.f("shutong.renameTo", name(a.note), a.title ?? "") ?? ""
        case "move": return app?.lang.f("shutong.moveTo", name(a.note), (a.folder ?? "").isEmpty ? t("list.all") : (a.folder ?? "")) ?? ""
        case "folder": return app?.lang.f("shutong.makeFolder", a.name ?? "") ?? ""
        case "pin": return name(a.note) + " · " + t((a.on ?? true) ? "note.pin" : "note.unpin")
        case "tidy": return app?.lang.f("shutong.tidyOne", name(a.note)) ?? ""
        default: return a.op
        }
    }

    // ---------------------------------------------------------------- 聊天窗：他说一句
    func send() {
        AutoRead.shared.stop()                                              // 425：他又发了一句，正在念的马上停
        HangCrumbs.shared.did("点了发送")                                     // 287：卡住了报得出刚点了什么
        load()
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input = ""
        var l = ShutongLine(who: "he", text: text)
        l.state = "waiting"
        lines.append(l)
        save()
        askChat(text: text, line: l.id, round: 1, full: nil)
    }

    /// 485：发一条语音条
    func sendVoice(_ clip: VoiceClip485) {
        AutoRead.shared.stop()
        HangCrumbs.shared.did("发了语音条")
        load()
        var l = ShutongLine(who: "he", text: "")
        l.state = "waiting"
        l.voice = clip
        lines.append(l)
        save()
        askChat(text: "", line: l.id, round: 1, full: nil)
    }

    var hasDeaf: Bool { lines.contains { $0.who == "he" && $0.state == "deaf" } }

    func resendDeaf() {
        for l in lines where l.who == "he" && l.state == "deaf" { retry(l.id) }
    }

    private func askChat(text: String, line: UUID, round: Int, full: [String: String]?) {
        guard let app else { return }
        let rid = UUID().uuidString
        var ask = ShutongAsk(mode: "chat", round: round, notes: catalog(), folders: folderInfo(), full: full,
                             history: history().dropLast().map { $0 }, autoFolders: allFolders().filter(\.auto).count)
        ask.gear = BotsModel.shared.gears[BotID.shutong]                       // 335：聊天窗上选的档位
        var req = ButlerRequest.shutong(id: rid, text: text, ask: ask, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        var files: [String: Data] = [:]
        if let clip = lines.first(where: { $0.id == line })?.voice {          // 485
            let path = Voice485.path("shutong", id: rid)
            req = req.voiced(audio: path, secs: clip.secs)
            if app.demo == nil {
                guard let d = VoiceBar.data(clip.file) else {
                    if let i = lines.firstIndex(where: { $0.id == line }) { lines[i].state = "failed" }
                    app.show(t("voice.gone"))
                    save()
                    return
                }
                files[path] = d
            }
        }
        chatWait[rid] = (line: line, round: round, at: Date())
        if let i = lines.firstIndex(where: { $0.id == line }) { lines[i].rid = rid }
        save()
        if app.demo != nil { fake(req); return }
        Task {
            switch await app.butler.sendShutong(req, files: files) {
            case .sent(let pc):
                if !pc { self.lines.append(ShutongLine(who: "note", text: self.t("shutong.queued"))); self.save() }
            case .noPair:
                self.chatFailed(rid, self.t("shutong.noPair"))
            case .failed(let why):
                self.chatFailed(rid, self.app?.lang.f("shutong.sendFailed", why) ?? why)
            }
        }
    }

    private func chatFailed(_ rid: String, _ why: String) {
        guard let w = chatWait.removeValue(forKey: rid) else { return }
        if let i = lines.firstIndex(where: { $0.id == w.line }) { lines[i].state = "failed" }
        lines.append(ShutongLine(who: "note", text: why))
        save()
    }

    /// 没回话的那句再问一次
    func retry(_ lineID: UUID) {
        guard let i = lines.firstIndex(where: { $0.id == lineID }), lines[i].who == "he", ["failed", "deaf"].contains(lines[i].state) else { return }
        lines[i].state = "waiting"
        save()
        askChat(text: lines[i].text, line: lineID, round: 1, full: nil)
    }

    // ---------------------------------------------------------------- 回信
    func answer(_ r: ButlerResult) {
        load()
        if tapWait[r.id] != nil {                                              // 426：点一下说话寄去认的
            let h = (r.heard ?? r.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            tapSettle(r.id, r.ok ? h : nil)
            return
        }
        if r.stage == "shutong-hear" || hearWait.contains(r.id) { heard(r); return }
        if let app, let n = app.allNotes().first(where: { $0.shutongState.rid == r.id }) { tidyReply(r, n); return }
        if r.id == sweepRid { sweepReply(r); return }
        guard let w = chatWait.removeValue(forKey: r.id) ?? lines.first(where: { $0.rid == r.id }).map({ (line: $0.id, round: 1, at: $0.at) }) else { return }
        guard let i = lines.firstIndex(where: { $0.id == w.line }) else { return }
        if lines[i].voice != nil {                                               // 485
            if let h = r.heardVoice {
                lines[i].voice?.heard = h.verbatim
                lines[i].voice?.ears = h.ears
                Task { VoiceBar.shared.resendDeaf(now: true) }
            } else if lines[i].voice?.heard == nil, Voice485.deaf(r, okMeansOld: true) {
                lines[i].state = "deaf"                                          // 老大管家：回的话对不上号，不照做
                save()
                return
            }
        }
        guard r.ok, let rep = r.shutong else {
            lines[i].state = "failed"
            lines.append(ShutongLine(who: "note", text: (r.error ?? "").isEmpty ? t("shutong.brainFailed") : (r.error ?? "")))
            save()
            return
        }
        if let need = rep.need, !need.isEmpty, w.round < 2 {             // 大脑要看全文：再寄一轮
            askChat(text: lines[i].text, line: lines[i].id, round: 2, full: fullTexts(need))
            return
        }
        lines[i].state = "answered"
        act(rep.acts ?? [], mode: "chat", say: (rep.say ?? r.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        AutoRead.shared.hear(id: r.id, rep.say ?? r.text ?? "")           // 425：小书童回的话自动念
        if let rel = rep.relay {                                          // 331：小书童转给了哪个合伙人、它说了什么
            relayLines(Relay331.origin(rel, rid: r.id))
            BotsModel.shared.keepCopy(rel.doer, Relay331.copy(rel, his: lines[i].said, rid: r.id))
        }
    }

    /// 331：传话的几行进小书童窗（小条、他的话、小书童的话、别的合伙人的话）
    func relayLines(_ add: [BotLine]) {
        load()
        for b in add {
            var l: ShutongLine
            if let k = b.relay {
                l = ShutongLine(who: "relay", text: b.text)
                l.relay = k
            } else if b.who == "he" {
                l = ShutongLine(who: "he", text: b.text)
                l.state = "answered"
            } else if b.who == BotID.shutong {
                l = ShutongLine(who: "say", text: b.text)
            } else {
                l = ShutongLine(who: "bot", text: b.text)
                l.by = b.who
            }
            l.at = b.at
            l.rid = b.rid
            if let m = b.msg {                                            // 后来那封：同一封寄两回不重复放
                guard !lines.contains(where: { $0.rid == "relay-" + m }) else { continue }
                l.rid = "relay-" + m
            }
            lines.append(l)
        }
        save()
    }

    func fullTexts(_ ids: [String]) -> [String: String] {
        guard let app else { return [:] }
        var out: [String: String] = [:]
        for s in ids.prefix(20) {
            guard let u = UUID(uuidString: s), let n = app.note(u) else { continue }
            out[s] = String(n.markdown.prefix(20_000))
        }
        return out
    }

    // ---------------------------------------------------------------- A：新便签一存下就收拾
    /// 新便签记一笔「等着收拾」（开关开着才记；老便签从来不碰）
    func enqueue(_ n: Note) {
        guard let app, app.settings.shutongAuto else { return }
        var st = n.shutongState
        guard st.phase.isEmpty else { return }
        st.phase = "queued"
        n.shutongState = st
    }

    /// 每 5 秒看一眼（ButlerService.look 叫）：该收拾的寄出去；聊天等太久的收掉；周日问一次清理建议
    func tick() {
        guard let app else { return }
        load()
        let now = Date()
        for (rid, w) in chatWait where now.timeIntervalSince(w.at) > 240 {
            chatFailed(rid, t("shutong.noAnswer"))
        }
        if app.settings.shutongAuto {
            var inflight = 0
            var due: [Note] = []
            for n in app.allNotes() where !n.trashed {
                let st = n.shutongState
                if st.phase == "sent" && !st.due(now: now) { inflight += 1; continue }
                guard st.due(now: now) else { continue }
                if let at = nextTry[n.id], at > now { continue }
                if n.markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                if n.kind == "photo" && n.butlerState.phase == .waiting { continue }           // 拍照的先等理顺
                if n.kind != "voice", case .editor(let id)? = app.path.last, id == n.id { continue }   // 打字的：离开写字页再收拾
                due.append(n)
            }
            // 143：信箱不让寄就先不寄（Demo 里不碰信箱）
            if app.demo == nil {
                let picked = Set(app.butler.autoPick(due.map { "tidy|\($0.id.uuidString)" }, inflight: tidySending.count))
                due = due.filter { picked.contains("tidy|\($0.id.uuidString)") }
            }
            for n in due.prefix(max(0, 3 - inflight)) { sendTidy(n) }
        }
        sweepIfSunday(now)
    }

    private func sendTidy(_ n: Note) {
        guard let app else { return }
        let rid = UUID().uuidString
        var st = n.shutongState
        st.phase = "sent"
        st.rid = rid
        st.sentAt = Date()
        st.sentModified = n.modifiedAt.timeIntervalSince1970
        st.tries += 1
        n.shutongState = st
        try? app.context.save()
        let ask = ShutongAsk(mode: "tidy", target: n.id.uuidString, notes: [card(n)], folders: folderInfo(),
                             full: [n.id.uuidString: String(n.markdown.prefix(20_000))], autoFolders: allFolders().filter(\.auto).count)
        let req = ButlerRequest.shutong(id: rid, text: "", ask: ask, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        if app.demo != nil { fake(req); return }
        let nid = n.id
        tidySending.insert(nid)
        Task {
            defer { self.tidySending.remove(nid) }
            switch await app.butler.sendShutong(req) {
            case .sent: app.butler.autoDone("tidy|\(nid.uuidString)", ok: true)   // 大管家不在：信在信箱里等它，不打扰他
            case .noPair, .failed:
                app.butler.autoDone("tidy|\(nid.uuidString)", ok: false)
                guard let n = app.note(nid) else { return }
                var s = n.shutongState
                guard s.rid == rid else { return }
                s.phase = "queued"                                   // 寄不出去：原样留着，排队，通了再收拾
                s.tries = max(0, s.tries - 1)                        // 143：没寄到不算试过一次
                n.shutongState = s
                try? app.context.save()
                self.nextTry[nid] = Date().addingTimeInterval(120)
            }
        }
    }

    private func tidyReply(_ r: ButlerResult, _ n: Note) {
        guard let app else { return }
        var st = n.shutongState
        guard r.ok, let rep = r.shutong else {                       // 大脑交不出来：原样留着，过 10 分钟再试，不打扰他
            st.phase = st.tries >= ShutongNoteState.maxTries ? "skip" : "queued"
            n.shutongState = st
            try? app.context.save()
            nextTry[n.id] = Date().addingTimeInterval(600)
            return
        }
        var acts = rep.acts ?? []
        if abs(n.modifiedAt.timeIntervalSince1970 - (st.sentModified ?? 0)) > 0.5 {
            acts = acts.filter { $0.op != "tidy" && $0.op != "title" }   // 寄出去以后他改过：正文、标题不动
        }
        st.phase = "done"
        n.shutongState = st
        try? app.context.save()
        let (notes, folders, auto) = world()
        let c = ShutongPlan.check(acts, notes: notes, folders: folders, autoFolders: auto, mode: "tidy", target: n.id.uuidString)
        if !c.ok.isEmpty, let b = doBatch(c.ok, auto: true), let line = ShutongReceipt.line(b.counts, zh: zh) {
            let bid = b.id
            app.show(t("shutong.name") + (zh ? "：" : ": ") + line, action: t("shutong.undo"), seconds: 5) { [weak self] in
                self?.undo(bid)
                self?.app?.toast = nil
            }
        }
        if c.folderCapHit { lines.append(ShutongLine(who: "note", text: t("shutong.folderCap"))); save() }
    }

    // ---------------------------------------------------------------- 清理建议
    static func weekKey(_ d: Date) -> String {
        let c = Calendar(identifier: .iso8601)
        return "\(c.component(.yearForWeekOfYear, from: d))-W\(c.component(.weekOfYear, from: d))"
    }

    private func sweepIfSunday(_ now: Date) {
        guard let app, app.demo == nil, Calendar.current.component(.weekday, from: now) == 1 else { return }
        let wk = ShutongModel.weekKey(now)
        guard app.settings.shutongSweepWeek != wk, sweepRid == nil else { return }
        guard app.allNotes().filter({ !$0.trashed && $0.kind != "listen" }).count >= 5 else { return }
        guard !app.butler.autoPick(["sweep"]).isEmpty else { return }        // 143：寄不出去别 5 秒问一次
        app.settings.shutongSweepWeek = wk
        askSweep()
    }

    private func askSweep() {
        guard let app else { return }
        let rid = UUID().uuidString
        let ask = ShutongAsk(mode: "sweep", notes: catalog(), folders: folderInfo(), autoFolders: allFolders().filter(\.auto).count)
        let req = ButlerRequest.shutong(id: rid, text: "", ask: ask, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        sweepRid = rid
        save()
        Task {
            switch await app.butler.sendShutong(req) {
            case .sent: app.butler.autoDone("sweep", ok: true)
            case .noPair, .failed:
                app.butler.autoDone("sweep", ok: false)
                self.sweepRid = nil
                self.app?.settings.shutongSweepWeek = ""                  // 没寄出去：下回再问
                self.save()
            }
        }
    }

    private func sweepReply(_ r: ButlerResult) {
        sweepRid = nil
        defer { save() }
        guard r.ok, let rep = r.shutong else { return }
        let (notes, folders, auto) = world()
        let c = ShutongPlan.check((rep.acts ?? []).filter { $0.op == "trash" || $0.op == "merge" }, notes: notes, folders: folders,
                                  autoFolders: auto, mode: "sweep")
        guard !c.ok.isEmpty else { slip = nil; return }
        var l = ShutongLine(who: "confirm", text: (rep.say ?? "").trimmingCharacters(in: .whitespacesAndNewlines), acts: c.ok, state: "pending")
        l.mode = "sweep"
        slip = l
    }

    /// 主页那张纸条点开：进聊天窗，清单在最底下
    func openSlip() {
        guard let s = slip else { return }
        slip = nil
        if !s.text.isEmpty { lines.append(ShutongLine(who: "say", text: s.text)) }
        lines.append(s)
        save()
        open = true
    }

    func dismissSlip() {
        slip = nil
        save()
    }

    // ---------------------------------------------------------------- 按住说话（SenseVoice 在大管家那头认）
    func startRecording(into sink: ((String) -> Void)? = nil) {
        guard let app, !recording, !hearing, !ShutongTalker.shared.on else { return }
        if app.companion.holdsButler { app.show(t("shutong.micBusy")); return }
        load()
        hearSink = sink
        AVAudioApplication.requestRecordPermission { ok in
            Task { @MainActor in
                guard ok else { self.app?.show(self.t("shutong.micDenied")); return }
                self.beginRecording()
            }
        }
    }

    private func beginRecording() {
        let s = AVAudioSession.sharedInstance()
        do {
            try s.setCategory(.playAndRecord, mode: .default, options: AudioRoute.options())
            try s.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("shutong-\(UUID().uuidString).wav")
            let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatLinearPCM), AVSampleRateKey: 16_000.0, AVNumberOfChannelsKey: 1,
                                           AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
            let r = try AVAudioRecorder(url: url, settings: settings)
            guard r.record() else { throw CocoaError(.fileWriteUnknown) }
            recorder = r
            recURL = url
            recStart = Date()
            recording = true
        } catch {
            app?.show(app?.lang.f("shutong.micFailed", error.localizedDescription) ?? "")
        }
    }

    func stopRecording() {
        guard recording, let r = recorder, let url = recURL else { return }
        r.stop()
        recorder = nil
        recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        defer { try? FileManager.default.removeItem(at: url) }
        guard Date().timeIntervalSince(recStart) >= 0.5, let data = try? Data(contentsOf: url), let app else { return }
        let rid = UUID().uuidString
        let path = "附件/shutong-\(rid.prefix(8)).wav"
        let req = ButlerRequest.shutongHear(id: rid, audio: path, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        hearWait.insert(rid)
        hearing = true
        Task {
            switch await app.butler.sendShutong(req, files: [path: data]) {
            case .sent(let pc):
                if !pc { self.hearWait.remove(rid); self.hearing = false; self.app?.show(self.t("shutong.hearOffline")) }
            case .noPair:
                self.hearWait.remove(rid); self.hearing = false; self.app?.show(self.t("shutong.noPair"))
            case .failed(let why):
                self.hearWait.remove(rid); self.hearing = false; self.app?.show(self.app?.lang.f("shutong.sendFailed", why) ?? why)
            }
        }
        Task {                                                           // 30 秒没认回来：不等了
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            if self.hearWait.remove(rid) != nil { self.hearing = false; self.app?.show(self.t("shutong.hearTimeout")) }
        }
    }

    /// 426：点一下说话说完了：录音寄给大管家认；认回来用它的字，几秒没回、不在线、没认出来，就用手机自己认的（fallback）。
    /// 认好的字交给 deliver（它把字放进输入框、发出去）；只交一次
    func hearThen(_ wav: Data, fallback: String, deliver: @escaping (String) -> Void) {
        guard let app else { deliver(fallback); return }
        let rid = UUID().uuidString
        let path = "附件/shutong-\(rid.prefix(8)).wav"
        let req = ButlerRequest.shutongHear(id: rid, audio: path, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        tapWait[rid] = (fallback, deliver)
        hearing = true
        Task {
            switch await app.butler.sendShutong(req, files: [path: wav]) {
            case .sent(let pc): if !pc { self.tapSettle(rid, nil) }
            case .noPair, .failed: self.tapSettle(rid, nil)
            }
        }
        Task {                                                           // 6 秒没认回来：不等了，用手机认的
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            self.tapSettle(rid, nil)
        }
    }

    private func tapSettle(_ rid: String, _ butler: String?) {
        guard let w = tapWait.removeValue(forKey: rid) else { return }
        if hearWait.isEmpty && tapWait.isEmpty { hearing = false }
        if let text = TapTalkText.pick(butler: butler, phone: w.fallback) { w.deliver(text) }
    }

    private func heard(_ r: ButlerResult) {
        hearWait.remove(r.id)
        hearing = false
        let h = (r.heard ?? r.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard r.ok, !h.isEmpty else { app?.show(t("shutong.notHeard")); return }
        if let sink = hearSink { hearSink = nil; sink(h); return }      // 250：机器人那边按的
        input = input.isEmpty ? h : input + " " + h                     // 认出的字先放进输入框：他看一眼、能改，再点发送
    }

    // ---------------------------------------------------------------- 137 开口说（ShutongTalker 叫）
    /// 他说的一句先占一行（字幕）：认出字以前是「…」
    func talkLine(rid: String) -> UUID {
        load()
        let l = ShutongLine(who: "he", text: "…", rid: rid, mode: "talk", state: "waiting")
        lines.append(l)
        save()
        return l.id
    }

    func talkSet(_ lineID: UUID, text: String? = nil, state: String? = nil, rid: String? = nil) {
        guard let i = lines.firstIndex(where: { $0.id == lineID }) else { return }
        if let text { lines[i].text = text }
        if let state { lines[i].state = state }
        if let rid { lines[i].rid = rid }
        save()
    }

    /// 不是他的声音：那一行拿掉
    func talkDrop(_ lineID: UUID) {
        lines.removeAll { $0.id == lineID }
        save()
    }

    func talkNote(_ text: String) {
        lines.append(ShutongLine(who: "note", text: text))
        save()
    }

    /// 问大管家带的：目录、文件夹、聊天前几句、是不是在等他点头；第二轮带全文
    func talkAsk(confirming: Bool, full: [String: String]? = nil) -> ShutongAsk {
        load()
        return ShutongAsk(mode: "talk", round: full == nil ? 1 : 2, notes: catalog(), folders: folderInfo(), full: full,
                          history: history().dropLast().map { $0 }, autoFolders: allFolders().filter(\.auto).count, confirming: confirming)
    }

    enum TalkActed { case done(ShutongCounts, skipped: Int), confirm, nothing(skipped: Int) }

    /// 大脑回的动作：跟聊天窗一样逐条查；扔、合并的列成清单等他点头（这回是嘴上点头）；别的直接做
    func talkAct(_ acts: [ShutongAct], say: String) -> TalkActed {
        let (notes, folders, auto) = world()
        let c = ShutongPlan.check(acts, notes: notes, folders: folders, autoFolders: auto, mode: "chat")
        if !say.isEmpty { lines.append(ShutongLine(who: "say", text: say)) }
        var out = TalkActed.nothing(skipped: c.skipped.count)
        if c.needsConfirm {
            var l = ShutongLine(who: "confirm", text: "", acts: c.ok, state: "pending")
            l.mode = "talk"
            lines.append(l)
            out = .confirm
        } else if !c.ok.isEmpty, let b = doBatch(c.ok, auto: false) {
            out = .done(b.counts, skipped: c.skipped.count)
        }
        if c.folderCapHit { lines.append(ShutongLine(who: "note", text: t("shutong.folderCap"))) }
        if !c.skipped.isEmpty {
            let why = Array(Set(c.skipped.map { zh ? $0.why : ShutongModel.english($0.why) })).sorted().prefix(3).joined(separator: zh ? "；" : "; ")
            lines.append(ShutongLine(who: "note", text: app?.lang.f("shutong.skipped", c.skipped.count, why) ?? why))
        }
        save()
        return out
    }

    /// 在等他嘴上点头的那张清单
    var talkPending: UUID? { lines.last(where: { $0.who == "confirm" && $0.mode == "talk" && $0.state == "pending" })?.id }

    /// 「对」：照办（划掉的不动）；「不对」、不吭声、他说了别的：不办。返回有没有在等的
    @discardableResult
    func talkNod(_ yes: Bool) -> Bool {
        guard let id = talkPending else { return false }
        if yes { confirm(id) } else { cancel(id) }
        return true
    }

    /// 「撤销」：撤最近那一批还没撤的。返回撤没撤
    func talkUndo() -> Bool {
        guard let b = batches.last(where: { !$0.undone }) else { return false }
        undo(b.id)
        return true
    }

    /// 干一遍不落地（假大管家算回执、算要念的清单用）
    func talkDryRun(_ acts: [ShutongAct]) -> (checked: ShutongChecked, counts: ShutongCounts) {
        var (notes, folders, auto) = world()
        let c = ShutongPlan.check(acts, notes: notes, folders: folders, autoFolders: auto, mode: "chat")
        let b = ShutongApply.run(c.ok, notes: &notes, folders: &folders, now: Date(), id: "dry")
        return (c, b.counts)
    }

    /// 假大管家（Demo）听到这一句回什么：跟聊天窗的假大脑一个路数
    func talkFakeActs(_ said: String) -> (say: String, acts: [ShutongAct]) {
        let z = zh
        let text = said.lowercased()
        let notes = catalog()
        func find(_ words: [String]) -> String? { notes.first { n in words.contains { n.title.lowercased().contains($0) } }?.id }
        if text.contains("扔") || text.contains("清") || text.contains("old") || text.contains("clean") || text.contains("trash") {
            var acts: [ShutongAct] = []
            for (w, why) in [(["旧", "old"], z ? "半年没打开" : "untouched for months"), (["读书", "reading"], z ? "很短，也没再动过" : "short and never touched again")] {
                if let id = find(w) { acts.append(ShutongAct(op: "trash", note: id, why: why)) }
            }
            return (z ? "这两条看着可以扔了。" : "These two look done.", acts)
        }
        if text.contains("机床") || text.contains("machine") {
            let folder = z ? "机床" : "Machines"
            var acts = [ShutongAct(op: "folder", name: folder)]
            if let id = find(["交接", "handover"]) { acts.append(ShutongAct(op: "move", note: id, folder: folder)) }
            if let id = find(["周会", "weekly"]) { acts.append(ShutongAct(op: "move", note: id, folder: folder)) }
            return (z ? "机床相关的放进『机床』了。" : "Put the machine stuff in “Machines”.", acts)
        }
        return (z ? "你说的是哪几条？" : "Which ones do you mean?", [])
    }

    /// 335：换了档位，聊天里留一小行
    func noteGear(_ text: String) {
        load()
        lines.append(ShutongLine(who: "note", text: text))
        save()
    }

    func noteTitle(_ id: String?) -> String {
        guard let s = id, let u = UUID(uuidString: s), let n = app?.note(u) else { return "?" }
        return n.title.isEmpty ? t("note.untitled") : n.title
    }

    // ---------------------------------------------------------------- 截图、UI 测试用的假大脑（Demo）
    private func fake(_ req: ButlerRequest) {
        guard let ask = req.shutong else { return }
        let z = zh
        var acts: [ShutongAct] = []
        var say = ""
        if ask.mode == "tidy", let target = ask.target {
            acts = [ShutongAct(op: "tidy", note: target, text: z ? "B 线冷却液快没了，晚班记得加。\n3 号机下午换刀，换完记一下 VMC-850 的件数。"
                                                                 : "Line B is low on coolant. Night shift, top it up.\nNew blade on #3 this afternoon. Log the VMC-850 count after."),
                    ShutongAct(op: "title", note: target, title: z ? "B 线冷却液和换刀" : "Coolant and the new blade"),
                    ShutongAct(op: "move", note: target, folder: z ? "工作" : "Work")]
        } else {
            let text = req.text.lowercased()
            let notes = ask.notes
            func find(_ words: [String]) -> String? { notes.first { n in words.contains { n.title.lowercased().contains($0) } }?.id }
            if text.contains("清") || text.contains("clean") {
                say = z ? "这两条看着可以扔了，你过目。" : "These two look done. Have a look."
                for (w, why) in [(["旧", "old"], z ? "半年没打开" : "untouched for months"), (["读书", "reading"], z ? "很短，也没再动过" : "short and never touched again")] {
                    if let id = find(w) { acts.append(ShutongAct(op: "trash", note: id, why: why)) }
                }
            } else {
                say = z ? "机床相关的放进『机床』了。" : "Put the machine stuff in “Machines”."
                let folder = z ? "机床" : "Machines"
                acts.append(ShutongAct(op: "folder", name: folder))
                if let id = find(["交接", "handover"]) { acts.append(ShutongAct(op: "move", note: id, folder: folder)) }
                if let id = find(["周会", "weekly"]) { acts.append(ShutongAct(op: "move", note: id, folder: folder)) }
                if let id = find(["明天早上", "team lunch"]) { acts.append(ShutongAct(op: "title", note: id, title: z ? "周会和机床" : "Lunch with the team")) }
                if let id = find(["采购", "groceries"]) { acts.append(ShutongAct(op: "move", note: id, folder: folder)) }   // 置顶又换过纸色的：受保护，不动
            }
        }
        var r = ButlerResult(id: req.id, note: "", ok: true, text: say, changes: nil, error: nil, host: "电脑", stage: "shutong",
                             shutong: ShutongReply(say: say, acts: acts, need: nil))
        if req.audio != nil, ProcessInfo.processInfo.environment["YIYE_PROBE485"] != "old" { r.heardVoice = VoiceHeard485(verbatim: z ? "把机床相关的放一起" : "Put the machine stuff together", ears: "gemini") }
        let reply = r
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            self.answer(reply)
        }
    }

    // ---------------------------------------------------------------- 158 大管家找 Song
    /// 大管家的话来了：进聊天窗（标明是大管家，带时间）；在前台弹一行（点「看」开窗），在后台发本地通知（点它进小书童）；没看就记着，小书桌上点个冷色的点
    func butlerSaid(_ d: ButlerDelivery) {
        load()
        guard !lines.contains(where: { $0.who == "butler" && $0.rid == d.id }) else { return }
        var l = ShutongLine(who: "butler", text: d.text)
        l.rid = d.id
        if let a = d.at, let at = ISOTime.date(a) { l.at = at }
        l.state = d.urgent == true ? "urgent" : ""
        lines.append(l)
        if !open { unread = true }
        save()
        guard let app else { return }
        let local = app.demo != nil || BarkNotice.heard(bark: d.bark, in: .standard)    // 204：Bark 响过了就别再弹一条
        if UIApplication.shared.applicationState == .active {
            if !open {
                app.show(app.lang.f("shutong.butlerSays", d.text), action: t("shutong.butlerOpen"), seconds: 8) { [weak self] in self?.open = true }
            }
        } else if local {
            ButlerNotice.post(title: t("shutong.butler"), body: d.text, id: d.id, link: ButlerNotice.scribe(d.id))
        }
    }

    // ---------------------------------------------------------------- 197 带路：请他点一下
    /// 一张带路的卡来了（或者换一句、点上了）：同一个号只有一张，新的请求挪到最下面
    func butlerGuide(_ d: ButlerDelivery, image: Data?) {
        load()
        guard let c = GuideCard(d) else { return }
        if let image { storeGuideImage(c.id, image) }
        if let i = lines.lastIndex(where: { $0.who == "guide" && $0.guide?.id == c.id }) {
            var l = lines[i]
            if c.status == "ask" {
                lines.remove(at: i)
                l.guide = c
                l.text = c.text
                l.at = Date()
                lines.append(l)
            } else {
                var done = l.guide ?? c                  // 点上了：圈、图照旧留着，换状态和那句话
                done.status = c.status
                done.text = c.text
                l.guide = done
                l.text = c.text
                lines[i] = l
            }
        } else if c.status == "ask" {
            var l = ShutongLine(who: "guide", text: c.text)
            l.guide = c
            lines.append(l)
        }
        RemoteModel.shared.guideUpdate(c)
        if c.status == "ask" && !open { unread = true }
        save()
        guard c.status == "ask", let app else { return }
        if UIApplication.shared.applicationState == .active {
            if !open {
                app.show(app.lang.f("shutong.guideSays", c.text), action: t("shutong.butlerOpen"), seconds: 8) { [weak self] in self?.open = true }
            }
        } else if app.demo == nil && d.bark != true {    // Demo 截图别被系统的通知授权框盖住（205 看到的）；204：Bark 响过的不弹
            ButlerNotice.post(title: t("shutong.butler"), body: c.text, id: d.id, link: ButlerNotice.scribe(d.id))
        }
    }

    // ---------------------------------------------------------------- 203 要他点头：自动工的确认
    /// 一张要他点头的卡来了（或者过期了、点过了）：同一个号只有一张
    func butlerConfirm(_ d: ButlerDelivery) {
        load()
        guard let c = ConfirmCard(d) else { return }
        if let i = lines.lastIndex(where: { $0.who == "ask203" && $0.ask203?.id == c.id }) {
            lines[i].ask203 = lines[i].ask203?.updated(by: c) ?? c
        } else if c.status == "ask" {
            var l = ShutongLine(who: "ask203", text: c.text)
            l.ask203 = c
            lines.append(l)
        }
        if c.status == "ask" && !open { unread = true }
        save()
        guard c.status == "ask", let app, app.demo == nil else { return }
        if UIApplication.shared.applicationState == .active {
            if !open {
                app.show(app.lang.f("shutong.askSays", c.text), action: t("shutong.butlerOpen"), seconds: 8) { [weak self] in self?.open = true }
            }
        } else if d.bark != true {
            ButlerNotice.post(title: t("shutong.butler"), body: c.text, id: d.id, link: ButlerNotice.scribe(d.id))
        }
    }

    /// 他点了同意 / 不同意：寄给在问的那台；寄不出去按钮放回来
    func tapConfirm(_ line: UUID, yes: Bool) {
        guard let app, let i = lines.firstIndex(where: { $0.id == line }), var c = lines[i].ask203, c.open(at: Date()) else { return }
        c.sent = yes ? "yes" : "no"
        c.said = nil
        lines[i].ask203 = c
        save()
        if app.demo != nil { demoConfirm(c.id); return }
        let req = ButlerRequest.confirm(id: UUID().uuidString, card: c, yes: yes, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        Task {
            guard let why = await app.butler.sendConfirm(req) else { return }
            if let j = self.lines.firstIndex(where: { $0.id == line }), var back = self.lines[j].ask203 {
                back.sent = nil
                back.said = self.app?.lang.f("shutong.sendFailed", why) ?? why
                self.lines[j].ask203 = back
                self.save()
            }
        }
    }

    /// 大管家回他点的那一下：收下了就写定；没收下（过期了、那台不在线）把那句话写在卡上
    func confirmAnswered(_ r: ButlerResult) {
        load()
        guard let a = r.confirm, let i = lines.lastIndex(where: { $0.ask203?.id == a.id }), var c = lines[i].ask203 else { return }
        if a.taken {
            if c.status == "ask", let s = c.sent { c.status = s }
        } else {
            c.said = r.text
        }
        lines[i].ask203 = c
        save()
    }

    /// Demo：假大管家过一会儿回「收下了」
    private func demoConfirm(_ id: String) {
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            var r = ButlerResult(id: "demo203", note: "", ok: true, text: "", changes: nil, error: nil, stage: "confirm")
            r.confirm = ConfirmReply(id: id, taken: true)
            self.confirmAnswered(r)
        }
    }

    /// 卡上的小图（Demo 里画的、真的存在手机里）
    func guideImage(_ id: String) -> UIImage? {
        if let d = guidePictures[id] { return UIImage(data: d) }
        guard let u = guideFile(id), let d = try? Data(contentsOf: u) else { return nil }
        guidePictures[id] = d
        return UIImage(data: d)
    }

    private func guideFile(_ id: String) -> URL? {
        guard app?.demo == nil, let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let folder = dir.appendingPathComponent("guides", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(id.filter { $0.isLetter || $0.isNumber } + ".jpg")
    }

    private func storeGuideImage(_ id: String, _ data: Data) {
        guidePictures[id] = data
        if let u = guideFile(id) { try? data.write(to: u, options: .atomic) }
    }

    /// 聊天窗开了：都算看过
    func markRead() {
        guard unread else { return }
        unread = false
        save()
    }

    /// 截图用：聊天窗里已经有一问一答一张回执 / 一张等他点头的清单；主页纸条
    func demo(_ screen: String) {
        guard let app else { return }
        loaded = true
        switch screen {
        case "shutong":
            input = app.lang.isZh ? "把机床相关的都放一起" : "Put the machine stuff together"
            send()
            open = true
        case "shutong-confirm":
            input = app.lang.isZh ? "清一清" : "Clean up a bit"
            send()
            open = true
        case "shutong-tell":                                // 158：小书童窗里两条大管家的话
            let z = app.lang.isZh
            var a = ShutongLine(who: "butler", text: z ? "Claude 登录还剩 2 天就过期了。到电脑上右键八卦鱼 → 控制台，点「续上」。"
                                                      : "Claude sign-in runs out in 2 days. On the PC: right-click the fish › Console › Renew.")
            a.state = "urgent"
            a.at = Date().addingTimeInterval(-3600 * 2)
            var b = ShutongLine(who: "butler", text: z ? "测试：大管家找你走小书童这条路，通了。（15:20）" : "Test: the butler reaches you through the scribe now. (3:20 PM)")
            b.at = Date().addingTimeInterval(-60)
            lines = [a, b]
            open = true
        case "shutong-links":                               // 195：三种气泡里的网址（假网址，不真登），最下面是续登那种长的
            let z = app.lang.isZh
            let he = ShutongLine(who: "he", text: z ? "帮我看看 https://example.com/he-195" : "Look at https://example.com/he-195")
            let say = ShutongLine(who: "say", text: z ? "Partial copy words 在这儿，选一段就能拷。回头看 https://example.com/say-195。"
                                                      : "Partial copy words stay selectable. Read https://example.com/say-195 later.")
            let long = "https://example.com/cai/oauth/authorize?code=true&client_id=195-demo-client-identifier-long-enough-to-wrap"
                + "&response_type=code&redirect_uri=https%3A%2F%2Fexample.com%2Foauth%2Fcode%2Fcallback&scope=user%3Aprofile"
                + "&code_challenge=AbCdEfGh1234567890AbCdEfGh1234567890abcde&state=END-195"
            var login = ShutongLine(who: "butler", text: (z ? "点这个网址登，登完把那串码整串发我：\n" : "Open this to sign in, then send me the code:\n") + long)
            login.at = Date().addingTimeInterval(-60)
            lines = [he, say, login]
            open = true
        case "askok":                                       // 203：一张要他点头的卡
            let z = app.lang.isZh
            var d = ButlerDelivery(id: "confirm-demo-1", kind: ConfirmCard.kind,
                                   text: z ? "掌机 207 单要做一步，等你点头：把测试文件放到桌面上"
                                           : "Handheld, order 207 needs your OK: put a test file on the desktop",
                                   audio: nil, marks: nil)
            d.confirm = "demo203"
            d.status = "ask"
            d.host = "handheld"
            d.order = "207"
            d.detail = "Bash：echo hello > C:/Users/me/Desktop/test.txt"
            d.expires = ISOTime.string(Date().addingTimeInterval(1200))
            lines = []
            butlerConfirm(d)
            open = true
        case "guide":                                       // 197：一张带路的卡（假屏右上角那块红圈起来）
            let z = app.lang.isZh
            var d = ButlerDelivery(id: "guide-demo-1", kind: GuideCard.kind,
                                   text: z ? "双击右上角那个红色的「安装」" : "Double-click the red “Install” at the top right",
                                   audio: nil, marks: nil)
            d.guide = "demo197"
            d.status = "ask"
            d.host = "handheld"
            d.screen = 0
            d.x = 1135.0 / 1280
            d.y = 95.0 / 800
            d.r = 0.1
            d.double = true
            lines = []
            butlerGuide(d, image: RemoteModel.demoScreen(1).jpegData(compressionQuality: 0.7))
            open = true
        case "shutong-slip":
            let z = app.lang.isZh
            let picks = app.allNotes().filter { !$0.trashed && ($0.title.contains(z ? "读书" : "Reading") || $0.title.contains(z ? "明天" : "Team")) }
            var l = ShutongLine(who: "confirm", text: z ? "这两条好久没动了。" : "These two haven’t moved in ages.",
                                acts: picks.map { ShutongAct(op: "trash", note: $0.id.uuidString, why: z ? "很久没打开" : "not opened in ages") }, state: "pending")
            l.mode = "sweep"
            slip = l
        default:
            break
        }
    }
}
