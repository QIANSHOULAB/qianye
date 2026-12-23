import Foundation
import YiyeKit

/// 922：照他手机上攒的量搭一个重的手机（-YiyeScreen listen-heavy，停在便签列表；listen-heavy-book 直接停在一本书里）：
/// 20 天 60 篇新闻（每篇一百来句的时间表）、两本书各 30 段、250 条便签、60 条汇报。
/// 界面测试 ListenStallTests 拿它量「点开听力、点播放、换下一篇」主线程卡多久。要改轻重只改这一个文件。
@MainActor enum DemoListenHeavy {
    static func seed(_ app: AppModel, _ screen: String) {
        let ctx = app.context, store = app.attachments, now = Date()
        // 录音只现做一份（170 秒），别的照抄，省得开 App 就等半天
        guard let one = Demo.silence(store, name: "heavy922.m4a", seconds: 170) else { return }
        let news = Folder(name: "英语", order: 6), books = Folder(name: "书", order: 7), report = Folder(name: "进展", order: 8)
        ctx.insert(news); ctx.insert(books); ctx.insert(report)

        func piece(_ title: String, sentences: Int, at: Date, folder: Folder, heard: Bool, tag: BookTag? = nil) {
            let n = Note()
            let lines = (0..<sentences).map { "\(words[$0 % words.count]) That was number \($0 + 1)." }
            n.kind = "listen"
            n.markdown = "# \(title)\n" + lines.joined(separator: "\n")
            n.createdAt = at
            n.modifiedAt = at
            n.inListen = true
            n.folder = folder
            n.book = tag?.encoded() ?? ""
            if heard { n.heardAt = at.addingTimeInterval(3600) }
            let rel = "\(MirrorFolder.attachName)/\(Listen.deliveryName(note: n.id, ext: "m4a"))"
            try? FileManager.default.copyItem(at: store.url(one), to: store.url(rel))
            n.audioPaths = [rel]
            n.markTable = [rel: lines.enumerated().map { ListenMark(t: Double($0.offset) * 1.5, s: $0.element) }]
            ctx.insert(n)
            app.shelf.delivered(n.id, audio: rel, voice: ListenVoice(engine: "gemini", name: "Achird", label: "Achird"), trans: nil)
        }

        for d in 0..<20 {
            for k in 0..<3 {
                piece("Heavy \(d * 3 + k + 1)", sentences: 110, at: now.addingTimeInterval(-Double(d) * 86_400 - Double(k) * 60 - 5), folder: news, heard: d > 3)
            }
        }
        for (b, name) in ["Being You", "The Elephant in the Brain"].enumerated() {
            for p in 0..<30 {
                piece("\(name) \(p + 1)", sentences: 100, at: now.addingTimeInterval(-Double(b) * 7200 - Double(30 - p) * 300), folder: books, heard: p < 10,
                      tag: BookTag(id: "heavy-\(b)", title: name, chapter: p / 6 + 1, chapterTitle: "Chapter \(p / 6 + 1)", part: p % 6 + 1, parts: 6, by: "Opus 5.5"))
            }
        }
        for i in 0..<310 {
            let n = Note(), at = now.addingTimeInterval(-Double(i) * 5400 - 60)
            n.markdown = "# Note \(i + 1)\n" + (0..<12).map { words[(i + $0) % words.count] }.joined(separator: "\n")
            n.createdAt = at
            n.modifiedAt = at
            if i % 5 == 0 { n.folder = report }
            ctx.insert(n)
        }
    }

    static func show(_ app: AppModel, _ screen: String) {
        app.settings.listenRepeat = 0                       // 界面测试里别自己跳到下一篇
        app.settings.listenCategory = screen == "listen-heavy-book" ? "book" : "news"
        if screen == "listen-heavy-book" { app.listening = ListenOpen(book: "heavy-0") }
    }

    private static let words = ["The central bank held rates steady on Wednesday.",
                                "Prices of fresh vegetables rose for the third month in a row, and many families said they now buy less meat and more rice.",
                                "A small factory in the south hired forty new workers.",
                                "Engineers say the new bridge will open before the winter holiday if the weather stays dry.",
                                "Oil fell two percent."]
}
