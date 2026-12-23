import Foundation
import YiyeKit

/// 508：听力「书」的截图和界面测试。
/// listen-shelf 两本（照他手机上的样子）、listen-shelf6 六本、listen-book 一本两段、listen-book30 三十段跨五章、
/// listen-book-new 第 1 段刚重配好（还多一段新来的）、listen-book-live 三十段停在中间，20 秒后真走一遍收信：上面插一段、重配一段
@MainActor enum DemoBooks {
    static var opened: String?

    private static let being = "Being You : A New Science of Consciousness (9780571337736)"
    private static let elephant = "The Elephant in the Brain: Hidden Motives in Everyday Life"

    static func seed(_ app: AppModel, _ screen: String, zh: Bool) {
        opened = nil
        if screen == "listen-shelf" { app.settings.listenRepeat = 1 }                 // 界面测试等它放完一段接下一段
        let folder = Folder(name: zh ? "书" : "Books", order: 4)
        app.context.insert(folder)
        func add(_ book: String, _ title: String, _ ch: Int, _ chapter: String, _ part: Int, of parts: Int, minutes: Double, heard: Bool = false, seconds: Double = 40) -> Note {
            let n = Note()
            let tag = BookTag(id: book, title: title, chapter: ch, chapterTitle: chapter, part: part, parts: parts, by: "Opus 5.5", checked: "Fable 5.2")
            n.kind = "listen"
            n.markdown = text(title, ch, part)
            n.createdAt = Date().addingTimeInterval(-minutes * 60)
            n.modifiedAt = n.createdAt
            n.book = tag.encoded()
            n.inListen = true
            n.folder = folder
            if heard { n.heardAt = Date().addingTimeInterval(-minutes * 60 + 30) }
            app.context.insert(n)
            if let rel = Demo.silence(app.attachments, name: Listen.deliveryName(note: n.id, ext: "m4a"), seconds: seconds) {
                n.audioPaths = [rel]
                app.setMarks(n, path: rel, marks: Listen.sentences(n.markdown).enumerated().map { ListenMark(t: Double($0.offset) * 5, s: $0.element) })
                app.shelf.delivered(n.id, audio: rel, voice: ListenVoice(engine: "gemini", name: "Achird", label: "Achird"), trans: nil)
            }
            return n
        }
        switch screen {
        case "listen-book30", "listen-book-live":
            // 五章，每章缺一段（第 4 段）：看新来的插在哪
            let names = ["Praise", "Prologue", "I: LEVEL", "II: CONTENT", "III: SELF"]
            var k = 0
            for (c, name) in names.enumerated() {
                for p in [1, 2, 3, 5, 6, 7] {
                    k += 1
                    let n = add("demo-being", being, c + 1, name, p, of: 12, minutes: Double(400 - k), heard: k < 15, seconds: Double(40 + (k * 37) % 80))
                    if k == 15 { app.settings.listenBooks["demo-being"] = BookPlace(note: n.id.uuidString, at: Date().addingTimeInterval(-900)) }
                }
            }
            opened = "demo-being"
        case "listen-book-new":
            let old = add("demo-being", being, 3, "I: LEVEL", 1, of: 12, minutes: 300, heard: true)
            _ = add("demo-being", being, 3, "I: LEVEL", 7, of: 12, minutes: 200)
            app.settings.listenBooks["demo-being"] = BookPlace(note: old.id.uuidString, at: Date().addingTimeInterval(-900))
            try? app.context.save()
            deliver(app, ch: 3, chapter: "I: LEVEL", part: 1, redo: 1)
            deliver(app, ch: 3, chapter: "I: LEVEL", part: 3)
            app.toast = nil
            opened = "demo-being"
        default:
            let short = screen == "listen-shelf6" ? 0.0 : 1.0
            _ = add("demo-elephant", elephant, 1, elephant, 1, of: 1, minutes: 40, heard: true)
            _ = add("demo-elephant", elephant, 4, "Part I Why We Hide Our Motives", 1, of: 16, minutes: 30)
            _ = add("demo-being", being, 3, "I: LEVEL", 1, of: 12, minutes: 20, heard: screen == "listen-shelf6", seconds: 9)
            _ = add("demo-being", being, 3, "I: LEVEL", 7, of: 12, minutes: 10)
            if short == 0 {
                let more: [(String, String, [Int], Int)] = [("d1", "The Time Machine", [1, 3, 2], 4), ("d2", "Seeing Like a State: How Certain Schemes to Improve the Human Condition Have Failed", [4, 9, 6, 7, 5], 17),
                                                           ("d3", zh ? "人类简史：从动物到上帝" : "Sapiens: A Brief History of Humankind", [6, 6, 8, 5, 9, 11], 30), ("d4", "Dune", [1], 0)]
                for (i, b) in more.enumerated() {
                    var k = 0
                    for (c, count) in b.2.enumerated() {
                        for p in 1...count { k += 1; _ = add(b.0, b.1, c + 1, "", p, of: count, minutes: Double(600 + i * 300 - k), heard: k <= b.3, seconds: 5) }
                    }
                }
            }
            if screen == "listen-book" { opened = "demo-being" }
        }
    }

    /// 真走一遍收信那条路（AppModel.addDelivery）
    static func deliver(_ app: AppModel, ch: Int, chapter: String, part: Int, redo: Int? = nil) {
        let id = UUID().uuidString
        let tag = BookTag(id: "demo-being", title: being, chapter: ch, chapterTitle: chapter, part: part, parts: 12, by: "Opus 5.5", checked: "Fable 5.2", redo: redo)
        let body = text(being, ch, part)
        guard let rel = Demo.silence(app.attachments, name: "demo-\(id.prefix(8)).m4a", seconds: 40), let data = try? Data(contentsOf: app.attachments.url(rel)) else { return }
        let marks = Listen.sentences(body).enumerated().map { ["t": Double($0.offset) * 5, "s": $0.element] as [String: Any] }
        let json: [String: Any] = ["v": 1, "id": id, "kind": "listen", "text": body, "at": ISOTime.string(Date()), "folder": "书", "audio": "附件/\(id.prefix(8))-听-1.m4a",
                                   "marks": marks, "book": (try? JSONSerialization.jsonObject(with: Data(tag.encoded().utf8))) ?? [:]]
        guard let d = try? JSONDecoder().decode(ButlerDelivery.self, from: JSONSerialization.data(withJSONObject: json)) else { return }
        app.addDelivery(d, audio: data)
    }

    static func later(_ app: AppModel, _ screen: String) {
        guard screen == "listen-book-live" else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            deliver(app, ch: 1, chapter: "Praise", part: 4)                    // 前面第 1 章补来一段：他看着的那几行不许动
            deliver(app, ch: 3, chapter: "I: LEVEL", part: 3, redo: 1)         // 停着的那段重配好了
        }
    }

    private static func text(_ title: String, _ ch: Int, _ part: Int) -> String {
        "# \(title) · Chapter \(ch) · Part \(part)\nYou open your eyes and the world is there. It feels simple, but it is not. Your brain is making a guess. It checks the guess against what your eyes tell it."
    }
}
