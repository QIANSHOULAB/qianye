import Foundation

// 416：拍的是机床程序，喇叭只念行话，G 代码、坐标、转速一个不念。417：只念英文那半，中文叫法不念。

/// 喇叭要念的一段：什么字、是不是中文嗓子念
public struct TransSay: Equatable, Sendable {
    public var text: String
    public var chinese: Bool

    public init(_ text: String) {
        chinese = text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        // 全大写的词有的嗓子会一个字母一个字母地拼：四个字母以上、带元音的改小写；OD、ID、EMG、CNC 照旧按字母念
        self.text = chinese ? text : TransSay.words(text)
    }

    private static func words(_ s: String) -> String {
        var out = "", word = ""
        func flush() {
            let shout = word.count >= 4 && word.allSatisfy { $0.isUppercase } && word.contains { "AEIOU".contains($0) }
            out += shout ? word.lowercased() : word
            word = ""
        }
        for c in s {
            if c.isASCII && c.isLetter { word.append(c) } else { flush(); out.append(c) }
        }
        flush()
        return out
    }

    /// 417 一条行话只念原文；叫法（中文）不念，原文本身是中文的也不念
    public static func list(_ terms: [TransTerm]) -> [TransSay] { terms.map { TransSay($0.from) }.filter { !$0.chinese } }
}

extension String {
    var hasHan: Bool { unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }
}

extension TransTerm {
    /// 方言库里一律英文在前：中文画面收进来的，大脑要是把中文写在 from、英文写在 to，这里换过来
    public var englishFirst: TransTerm {
        guard from.hasHan, !to.hasHan else { return self }
        return TransTerm(from: to, to: from, note: note)
    }
}

extension TransReply {
    /// 420 机床的屏幕（刀具单、程序也算）：喇叭只念英文行话
    public var isScreen: Bool { pageType == "screen" || !cnc.isEmpty }
    /// 跟 CNC 有关的页（机床屏幕、说明书、标牌）：这页上的 CNC 常用词自动收进方言库
    public var isCNC: Bool { isScreen || pageType == "cnc" }
}

extension TransEntry {
    /// 这一页喇叭念哪些行话。nil = 拍的不是机床画面（照旧念整页）；空的 = 是程序但没有行话。
    /// 这回大脑挑出来的排前面，以前收进方言库、这页上又出现的排后面（按在页上出现的先后）
    public func shopTalk(_ book: DialectBook) -> [TransTerm]? {
        guard !lines.isEmpty, reply.isScreen else { return nil }
        var seen: Set<String> = []
        var out: [TransTerm] = []
        for t in reply.terms.map(\.englishFirst) where !t.from.trimmed.isEmpty && !t.to.trimmed.isEmpty && seen.insert(DialectBook.key(t.from)).inserted {
            out.append(TransTerm(from: t.from, to: book.word(t.from)?.to ?? t.to))       // 他改过叫法的照他的
        }
        let hay = DialectBook.key(source)
        let kept = book.words.filter { !seen.contains($0.id) && !$0.to.trimmed.isEmpty && DialectBook.appears($0, in: hay) }
        let at = { (w: DialectWord) in hay.range(of: w.id)?.lowerBound ?? hay.range(of: DialectBook.key(w.to))?.lowerBound ?? hay.endIndex }
        out += kept.sorted { (at($0), $0.id) < (at($1), $1.id) }.map { TransTerm(from: $0.from, to: $0.to) }
        return out
    }
}
