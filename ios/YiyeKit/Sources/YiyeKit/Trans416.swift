import Foundation

// 416：拍的是机床程序，喇叭只念行话（英文、中文），G 代码、坐标、转速一个不念。

/// 喇叭要念的一段：什么字、是不是中文嗓子念
public struct TransSay: Equatable, Sendable {
    public var text: String
    public var chinese: Bool

    public init(_ text: String) {
        chinese = text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        // 全大写的词有的嗓子会一个字母一个字母地拼：三个字母以上、带元音的改小写；OD、ID、CNC 照旧按字母念
        self.text = chinese ? text : TransSay.words(text)
    }

    private static func words(_ s: String) -> String {
        var out = "", word = ""
        func flush() {
            let shout = word.count >= 3 && word.allSatisfy { $0.isUppercase } && word.contains { "AEIOU".contains($0) }
            out += shout ? word.lowercased() : word
            word = ""
        }
        for c in s {
            if c.isASCII && c.isLetter { word.append(c) } else { flush(); out.append(c) }
        }
        flush()
        return out
    }

    /// 一条行话念两段：原文、叫法
    public static func list(_ terms: [TransTerm]) -> [TransSay] { terms.flatMap { [TransSay($0.from), TransSay($0.to)] } }
}

extension TransEntry {
    /// 这一页喇叭念哪些行话。nil = 拍的不是程序（照旧念整页）；空的 = 是程序但没有行话。
    /// 这回大脑挑出来的排前面，以前收进方言库、这页上又出现的排后面（按在页上出现的先后）
    public func shopTalk(_ book: DialectBook) -> [TransTerm]? {
        guard !lines.isEmpty, !reply.cnc.isEmpty else { return nil }
        var seen: Set<String> = []
        var out: [TransTerm] = []
        for t in reply.terms where !t.from.trimmed.isEmpty && !t.to.trimmed.isEmpty && seen.insert(DialectBook.key(t.from)).inserted {
            out.append(TransTerm(from: t.from, to: book.word(t.from)?.to ?? t.to))       // 他改过叫法的照他的
        }
        let hay = DialectBook.key(source)
        let kept = book.words.filter { !seen.contains($0.id) && !$0.to.trimmed.isEmpty && DialectBook.has(hay, $0.id) }
        let at = { (w: DialectWord) in hay.range(of: w.id)?.lowerBound ?? hay.endIndex }
        out += kept.sorted { (at($0), $0.id) < (at($1), $1.id) }.map { TransTerm(from: $0.from, to: $0.to) }
        return out
    }
}
