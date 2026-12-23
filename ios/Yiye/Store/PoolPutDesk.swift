import Foundation
import Observation
import SwiftUI
import UIKit
import YiyeKit

/// 513 认知化粪池传书的总管：选好的文件抄一份留在手机上、一片一片寄、收回执、断了接着、撤；PDF 落盘以后把每页的字也寄过去。
/// 一本怎么走、信怎么写在 YiyeKit PoolPut513.swift（有单测），界面在 UI/PoolPutViews.swift。接口 v3.51。
/// 接线：PoolDesk 里 start / flush（每 5 秒一回）/ deskOnline / closed / answer。
@MainActor @Observable
final class PoolPutDesk {
    static let shared = PoolPutDesk()

    private(set) var items: [PoolPutItem] = []
    /// 文件选择器开着；给哪一本选的（nil = 随便传）
    var picking = false
    private(set) var target: String?

    /// 有一封正在寄
    @ObservationIgnored private var busy = false
    /// 正在读字的 PDF
    @ObservationIgnored private var reading: Set<String> = []

    private var pool: PoolDesk { PoolDesk.shared }
    private var t: Lang { pool.t }

    /// 书架上摆出来的：传着的、排着的、没传成的、这一回刚传完的
    var shown: [PoolPutItem] { items.filter { !$0.seen && !TrashLater.shared.has(PoolPut.key + $0.id) } }

    // ---------------------------------------------------------------- 存
    private static let dir: URL? = {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        var d = base.appendingPathComponent("pool513", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? d.setResourceValues(rv)
        return d
    }()

    private static func url(_ name: String) -> URL? { dir?.appendingPathComponent(name) }
    private static func wordsName(_ id: String) -> String { id + ".words.json" }

    private func save() {
        guard !pool.demo, let u = Self.url("items.json"), let d = try? JSONEncoder().encode(items) else { return }
        try? d.write(to: u, options: .atomic)
    }

    func start() {
        guard let u = Self.url("items.json"), let d = try? Data(contentsOf: u),
              let old = try? JSONDecoder().decode([PoolPutItem].self, from: d) else { return }
        for x in old where x.phase == .preparing || x.phase == .done { removeFiles(x) }     // 抄到一半被杀的：那份不全，不要了
        items = old.filter { $0.phase != .preparing && $0.phase != .done }
        save()
    }

    /// 离开这一页：传完的那几行收掉（PDF 的字还没寄完的留在后面接着寄，只是不摆了）
    func closed() {
        for x in items where x.phase == .done { removeFiles(x) }
        items.removeAll { $0.phase == .done }
        for i in items.indices where items[i].phase == .words { items[i].seen = true }
        save()
    }

    private func edit(_ id: String, _ f: (inout PoolPutItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.easeOut(duration: 0.25)) { f(&items[i]) }
        save()
    }

    private func removeFiles(_ x: PoolPutItem) {
        for n in [x.file, Self.wordsName(x.id)] { if let u = Self.url(n) { try? FileManager.default.removeItem(at: u) } }
    }

    // ---------------------------------------------------------------- 选
    func pick(for book: String?) {
        target = book
        picking = true
    }

    func add(_ urls: [URL]) {
        for u in urls { add(u, book: target) }
    }

    private enum Copied: Sendable { case ok(Int, String), empty, tooBig }

    private func add(_ url: URL, book: String?) {
        let name = url.lastPathComponent
        guard BookFormats.accepted(name: name) else { pool.app?.show(t.t("book.badKind"), seconds: 5); return }
        let id = UUID().uuidString
        let file = id + "." + url.pathExtension.lowercased()
        guard let dest = Self.url(file) else { return }
        withAnimation(.easeOut(duration: 0.25)) { items.append(PoolPutItem(id: id, name: name, file: file, book: book)) }
        Task {
            let got = await Task.detached(priority: .userInitiated) { Self.copy(url, to: dest) }.value
            switch got {
            case .ok(let size, let sha):
                edit(id) { $0.prepared(size: size, sha: sha) }
                flush()
            case .empty, .tooBig:
                if let x = items.first(where: { $0.id == id }) { removeFiles(x) }
                withAnimation(.easeOut(duration: 0.25)) { items.removeAll { $0.id == id } }
                var tooBig = false
                if case .tooBig = got { tooBig = true }
                pool.app?.show(t.t(tooBig ? "pool.put.tooBig" : "book.empty"), seconds: 5)
            }
        }
    }

    /// 抄一份进来（iCloud 里还没下下来的，这里会等它下完），量大小、算 sha
    nonisolated private static func copy(_ url: URL, to dest: URL) -> Copied {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var out = Copied.empty
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &err) { u in
            guard let size = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0 else { return }
            if size > PoolPut.maxBytes { out = .tooBig; return }
            guard (try? FileManager.default.copyItem(at: u, to: dest)) != nil, let sha = try? PoolPut.sha(of: dest) else { return }
            out = .ok(size, sha)
        }
        return out
    }

    /// 右划撤（5 秒能撤销）：没传完的寄撤回，电脑清掉那几片；没传成的只是收掉这一行
    func trash(_ id: String) {
        guard let app = pool.app else { return }
        TrashLater.shared.trash(PoolPut.key + id, text: t.t("pool.put.trashed"), app: app) { [weak self] in
            guard let self, let x = self.items.first(where: { $0.id == id }) else { return }
            if x.phase == .words { self.edit(id) { $0.seen = true }; return }       // 文件已经在电脑上了，字接着寄
            self.removeFiles(x)
            self.items.removeAll { $0.id == id }
            self.save()
            guard x.phase == .sending, let service = self.pool.service, !self.pool.demo else { return }
            let p = PoolPutAsk.drop(id: UUID().uuidString, rid: id, at: ISOTime.string(Date()), app: ButlerService.appVersion)
            Task { _ = await service.sendPut(p) }
        }
    }

    // ---------------------------------------------------------------- 寄
    func deskOnline() {
        for i in items.indices { items[i].deskCame() }
        save()
    }

    /// 该寄的下一封寄出去；PDF 该读字的读字
    func flush() {
        guard !pool.demo, let service = pool.service else { return }
        readWords()
        let mine = items.filter { !TrashLater.shared.has(PoolPut.key + $0.id) }
        guard !busy, let x = PoolPutItem.pick(mine, now: Date(), deskOn: pool.deskOn),
              !service.autoPick([PoolPut.key + x.id]).isEmpty else { return }               // 寄不出去就退避
        busy = true
        edit(x.id) { $0.sending(at: Date()) }
        let rid = x.id, id = UUID().uuidString, now = ISOTime.string(Date()), app = ButlerService.appVersion
        let words = x.phase == .words
        let ask = words ? PoolPutAsk.words(id: id, x, at: now, app: app) : PoolPutAsk.part(id: id, x, at: now, app: app)
        let url = Self.url(words ? Self.wordsName(rid) : x.file), part = x.next
        pool.reqs[id] = PoolPut.key + rid
        let hold = UIApplication.shared.beginBackgroundTask(withName: "pool513")
        Task {
            let data = await Task.detached { () -> Data? in
                guard let url else { return nil }
                if words { return try? Data(contentsOf: url) }
                return try? PoolPut.slice(url, part: part)
            }.value
            if let data, !data.isEmpty {
                let r = await service.sendPut(ask, files: [words ? "text" : "book": data])
                var ok = false
                if case .sent = r { ok = true }
                service.autoDone(PoolPut.key + rid, ok: ok)
                edit(rid) {
                    guard $0.sentAt != nil, $0.next == part, ($0.phase == .words) == words else { return }     // 回执先到了
                    if ok { $0.sentAt = Date() } else { $0.notSent() }
                }
            } else {
                edit(rid) {
                    $0.phase = words ? .done : .bad
                    if !words { $0.why = self.t.t("pool.put.lost") }
                }
            }
            busy = false
            if hold != .invalid { UIApplication.shared.endBackgroundTask(hold) }
            flush()
            try? await Task.sleep(nanoseconds: 600_000_000_000)
            pool.reqs[id] = nil
        }
    }

    /// 落了盘的 PDF：用 PDFKit 把每页的字和书签读出来等着寄。扫描的、加了锁的、大得一封装不下的不寄
    private func readWords() {
        guard reading.isEmpty, let x = items.first(where: { $0.phase == .words && !$0.wordsReady }),
              let from = Self.url(x.file), let to = Self.url(Self.wordsName(x.id)) else { return }
        reading.insert(x.id)
        Task {
            let got = try? await BookPDF.book(from, ocr: false)
            try? FileManager.default.removeItem(at: from)                   // 书已经在电脑上了，手机不留
            if let got, PoolPut.worthSending(pages: got.pages), !BookFormats.tooBig(got.json.count),
               (try? got.json.write(to: to, options: .atomic)) != nil {
                edit(x.id) { $0.wordsReady = true }
            } else {
                edit(x.id) { $0.phase = .done }
            }
            reading.remove(x.id)
            sweep()
            flush()
        }
    }

    /// 他看过、又全寄完了的：收掉
    private func sweep() {
        for x in items where x.phase == .done && x.seen { removeFiles(x) }
        items.removeAll { $0.phase == .done && $0.seen }
        save()
    }

    // ---------------------------------------------------------------- 收
    func answer(_ r: PoolReply?, ok: Bool, key: String?, deskOnly: Bool) {
        let rid = r?.rid ?? key.map { String($0.dropFirst(PoolPut.key.count)) } ?? ""
        guard let x = items.first(where: { $0.id == rid }) else { return }     // 撤了的
        guard ok, let r else {
            edit(rid) { $0.refused(deskOnly: deskOnly) }
            return
        }
        var landed = false
        edit(rid) { landed = $0.receipt(r) }
        if landed || (r.text == true && x.phase == .words) {
            if !x.isPDF || r.text == true { removeFiles(x) }
            pool.shelfChanged()
            Task {                                                              // 没说是哪本的，电脑对书要一会儿：再问一回
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                pool.shelfChanged()
            }
        }
        sweep()
        flush()
    }

    // ---------------------------------------------------------------- 截图
    func demoSeed(_ screen: String, zh: Bool) {
        func x(_ id: String, _ name: String, _ f: (inout PoolPutItem) -> Void) -> PoolPutItem {
            var p = PoolPutItem(id: id, name: name, file: "")
            p.prepared(size: 5 * PoolPut.partBytes, sha: "")
            f(&p)
            return p
        }
        items = [
            x("p1", zh ? "国家解剖学.epub" : "Anatomy of the State.epub") { $0.book = "anatomy"; $0.next = 4; $0.sentAt = Date() },
            x("p2", zh ? "主权个人.pdf" : "The Sovereign Individual.pdf") { _ in },
            x("p3", zh ? "人的行为.epub" : "Human Action.epub") { $0.phase = .done },
            x("p4", zh ? "血流成河.epub" : "Rivers of Blood.epub") { $0.phase = .bad; $0.why = "这个文件里面不是 EPUB，打不开" },
        ]
        if screen == "pool-put-one" { items = [] }
    }
}
