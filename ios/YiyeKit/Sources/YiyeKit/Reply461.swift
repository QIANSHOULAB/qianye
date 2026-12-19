import Foundation

// 461（Song 12-18「工作汇报这个我在内容下面直接就能回复」）：汇报页里的便签（项目待办、汇报类看板）下面接着写 = 回大管家。
// 接口 v3.42（ios/docs/大管家接口.md）。这里只有规则；动便签、寄信在 app 的 Store/ReplyDesk.swift。
// 谁在用：ReplyDesk、TodoBook（Todo162）、BoardBook（Board234）、MailAction（Mailbox）。

public enum ReplyText {
    /// 大管家办完寄来的那封
    public static let kindDone = "reply-done"

    /// 便签现在的字里哪一截算他写的。base = 大管家送的那段（标题加正文）。
    /// 原样在前面：后面加的字是回话；改了那段里面的字：整条都算，edited = true
    public static func mine(_ current: String, base: String) -> (text: String, edited: Bool) {
        if current.hasPrefix(base) {
            return (String(current.dropFirst(base.count)).trimmingCharacters(in: .whitespacesAndNewlines), false)
        }
        let all = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if all == base.trimmingCharacters(in: .whitespacesAndNewlines) { return ("", false) }
        return (all, true)
    }

    /// 大管家送来新的一段：只换前面那段，他写的接在后面。
    /// 他改过那段里面的字：旧段里没有的那几行算他写的，接在新段后面（一个字不丢）
    public static func carry(_ current: String, old: String, new: String) -> String {
        if old == new { return current }
        if current.hasPrefix(old) {
            let tail = String(current.dropFirst(old.count))
            if tail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return new }
            return new + (tail.hasPrefix("\n") ? tail : "\n\n" + tail)        // 紧挨着打的：另起一段
        }
        func key(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }
        let known = Set(old.components(separatedBy: "\n").map(key) + new.components(separatedBy: "\n").map(key))
        let kept = current.components(separatedBy: "\n").filter { !key($0).isEmpty && !known.contains(key($0)) }
        return kept.isEmpty ? new : new + "\n\n" + kept.joined(separator: "\n")
    }

    /// 打开时垫在后面的空行：还没写过空一行，写过了另起一行
    public static func padded(_ current: String, base: String) -> String {
        var s = current
        while let c = s.last, c.isWhitespace { s.removeLast() }
        return s + (mine(current, base: base).text.isEmpty ? "\n\n" : "\n")
    }

    /// 两份字只差结尾的空白
    public static func sameButTail(_ a: String, _ b: String) -> Bool {
        func cut(_ s: String) -> Substring {
            var x = Substring(s)
            while let c = x.last, c.isWhitespace { x.removeLast() }
            return x
        }
        return cut(a) == cut(b)
    }
}

/// 回话的账：便签 UUID → 上回寄的那截、送到没有、大管家回了什么（app 在 UserDefaults 里存一份 JSON）
public struct ReplyBook: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        /// todo / board
        public var src: String
        /// 大管家那边的 id（待办 id / 看板 id）
        public var target: String
        public var title: String
        /// 这一回的回话 id；空 = 没回过（只记着装新版以前写的字，不补寄）
        public var rid: String
        /// 上回寄的那截
        public var text: String
        public var edited: Bool
        public var delivered: Bool
        public var gotAt: String?
        public var done: String?
        public var doneAt: String?
    }

    public enum Status: Equatable, Sendable {
        case unanswered
        case pending
        case got(String?)
        case done(String, String?)
    }

    public var items: [String: Entry] = [:]
    /// 487：回话栏发的（见 Reply487.swift）
    public var msgs: [ReplyMsg]?

    public init() {}

    public static func load(_ data: Data?) -> ReplyBook {
        guard let data, let b = try? JSONDecoder().decode(ReplyBook.self, from: data) else { return ReplyBook() }
        return b
    }

    public func data() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }

    /// 装上这一版以前就写着的字：记下，不寄
    public mutating func baseline(note: UUID, src: String, target: String, text: String) {
        guard !text.isEmpty, items[note.uuidString] == nil else { return }
        items[note.uuidString] = Entry(src: src, target: target, title: "", rid: "", text: text, edited: false, delivered: false)
    }

    /// 他离开这条便签：跟上回寄的不一样、又不是空的，记一回新的（返回 true = 要寄）
    public mutating func queue(note: UUID, src: String, target: String, title: String, text: String, edited: Bool, rid: String) -> Bool {
        guard !text.isEmpty, items[note.uuidString]?.text != text else { return false }
        items[note.uuidString] = Entry(src: src, target: target, title: title, rid: rid, text: text, edited: edited, delivered: false)
        return true
    }

    /// 大管家换了前面那段：他那截的算法变了但不是他又写了，跟着改，别再寄
    public mutating func rebased(note: UUID, from old: String, to new: String) {
        guard !new.isEmpty, items[note.uuidString]?.text == old else { return }
        items[note.uuidString]?.text = new
    }

    /// 还没收到回执的
    public var pending: [Entry] {
        items.values.filter { !$0.rid.isEmpty && !$0.delivered }.sorted { $0.rid < $1.rid }
    }

    /// 回执到了
    public mutating func receipt(rid: String, at: String) {
        for i in (msgs ?? []).indices where msgs![i].rid == rid && !msgs![i].delivered {
            msgs![i].delivered = true
            msgs![i].gotAt = at
        }
        for (k, e) in items where e.rid == rid && !e.delivered {
            items[k]?.delivered = true
            items[k]?.gotAt = at
        }
    }

    /// 办完那封：按 note（大管家那边的 id）加 rid 对上那一回；同一个 rid 再来原地换字。对不上（他又寄了新的）不动
    public mutating func done(target: String, rid: String, text: String, at: String?, heard: VoiceHeard485? = nil) {
        for i in (msgs ?? []).indices where msgs![i].rid == rid && msgs![i].target == target && !rid.isEmpty {
            msgs![i].delivered = true
            msgs![i].gotAt = msgs![i].gotAt ?? at
            msgs![i].done = text
            msgs![i].doneAt = at
            if let h = heard {
                msgs![i].voice?.heard = h.verbatim
                msgs![i].voice?.ears = h.ears
            }
        }
        for (k, e) in items where e.rid == rid && e.target == target && !rid.isEmpty {
            items[k]?.delivered = true
            items[k]?.done = text
            items[k]?.doneAt = at
        }
    }

    public func replied(_ note: UUID) -> Bool {
        !(items[note.uuidString]?.rid.isEmpty ?? true) || !messages(note.uuidString).isEmpty
    }

    public func status(_ note: UUID) -> Status {
        guard let e = items[note.uuidString], !e.rid.isEmpty else { return .unanswered }
        if let d = e.done, !d.isEmpty { return .done(d, e.doneAt) }
        return e.delivered ? .got(e.gotAt) : .pending
    }
}

extension ButlerRequest {
    /// 461：他在便签下面写的那截（整截寄）。note 是大管家那边的待办 id / 看板 id
    public static func reply(id: String, note: String, src: String, title: String, rid: String, text: String, edited: Bool,
                             at: String, app: String) -> ButlerRequest {
        var r = ButlerRequest(id: id, note: note, kind: .text, text: text, images: nil, unsure: nil, ask: "reply", at: at, app: app)
        r.src = src
        r.title = title
        r.rid = rid
        r.edited = edited
        return r
    }

    /// 461：「办完了」那封收到了（回执）：note 是那封信的 id
    public static func replyOK(id: String, of letter: String, at: String, app: String) -> ButlerRequest {
        ButlerRequest(id: id, note: letter, kind: .text, text: "", images: nil, unsure: nil, ask: "reply-ok", at: at, app: app)
    }
}
