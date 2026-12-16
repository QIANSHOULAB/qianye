import Foundation

/// 426：聊天里点一下话筒说话，说完停 3 秒自己收、自己发。
/// 「说完了」按字算，不按音量算：手机一边听一边出字，3 秒没有新字就算说完——车间里机器一直响，音量永远静不下来，字却不会冒。
public struct TapTalkClock: Sendable, Equatable {
    public enum Verdict: Sendable, Equatable {
        /// 接着听
        case keep
        /// 说完了：停 3 秒没有新字
        case spoke
        /// 一直没出声（或一直没出字）：收掉，不发
        case nothing
        /// 说满 60 秒：到点收，有字就发
        case tooLong
    }

    /// 最后一个字出来以后停多久算说完
    public var quiet: TimeInterval
    /// 一开始等多久还没字就不听了
    public var firstWord: TimeInterval
    /// 一次最长
    public var longest: TimeInterval

    private let start: TimeInterval
    private var seen = ""
    private var changedAt: TimeInterval

    public init(at start: TimeInterval, quiet: TimeInterval = 3, firstWord: TimeInterval = 8, longest: TimeInterval = 60) {
        self.start = start; self.changedAt = start
        self.quiet = quiet; self.firstWord = firstWord; self.longest = longest
    }

    /// 每隔一会儿叫一次：现在认出来的全部字、现在几点（秒，只要同一个钟）
    public mutating func tick(text: String, now: TimeInterval) -> Verdict {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t != seen { seen = t; changedAt = now }
        if now - start >= longest { return t.isEmpty ? .nothing : .tooLong }
        if t.isEmpty { return now - start >= firstWord ? .nothing : .keep }
        return now - changedAt >= quiet ? .spoke : .keep
    }
}

/// 426：点一下说话认出来的字怎么交：大管家那头认的准，等它几秒；它没回、不在线，就用手机自己认的
public enum TapTalkText {
    /// 大管家的字有就用它，没有（空、没认出来）用手机的；都没有回 nil（不发）
    public static func pick(butler: String?, phone: String) -> String? {
        let b = (butler ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !b.isEmpty { return b }
        let p = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        return p.isEmpty ? nil : p
    }

    /// 输入框里原来就有字（按住说放进去、没发的）：新说的接在后面，一起发
    public static func joined(_ old: String, _ heard: String) -> String {
        let o = old.trimmingCharacters(in: .whitespacesAndNewlines)
        return o.isEmpty ? heard : o + " " + heard
    }
}
