import Foundation

// 273 深聊任何时候都有声（Song 11-30 10:02「我和他说话一会就断线不回答了，他去想问题也没说一句，我不知道他是不是去了」，
// 11:44 选 A「心跳」）：
// - 寄出一句，大管家一收到就回一封 got（不出声）。15 秒没等到：嘟嘟 +「信箱不通，在重连」。
// - 大管家判定是在问它（ack）：马上「嗯」。从「嗯」到回答念出来，每 20 秒一声很轻的「嘀」（他在说话、正在放声音时不嘀）。
// - 「嗯」了 15 分钟没回答：嘟嘟 +「想了 15 分钟没想出来」。大管家回 failed：嘟嘟 + 它写的原因。
// - 断过（寄不出去、等不到回执）以后，大管家又回信了：先说「连上了」。
// 不是叫它的（大管家只回 got、不回 ack）照旧不出声。纯算，能单测；手机那头每秒 tick 一下，照返回的声音放。

public struct DeepBeat: Equatable, Sendable {
    /// 寄出去这么久没等到大管家的回执（got 或别的任何一封）：算信箱不通
    public static let gotWait: TimeInterval = 15
    /// 「嗯」了以后，每这么久「嘀」一声
    public static let tickEvery: TimeInterval = 20
    /// 「嗯」了以后这么久没回答：算没想出来（Deep.answerWait，15 分钟）
    public static let answerWait: TimeInterval = Deep.answerWait
    /// 同一句原因这么久之内只念一回（嘟嘟照响）：信箱断着时他说五句，不念五遍
    public static let wordsEvery: TimeInterval = 60

    /// 要手机念的固定的话（都随 App 带晓晓录音）
    public static let lines: [String] = [Deep.saysMm, Deep.saysBack, Deep.saysMailDown, Deep.saysSlow, Deep.saysQuota,
                                         Deep.saysLogin, Deep.saysNet, Deep.saysNotYou, Deep.saysThought]

    public enum Sound: Equatable, Sendable {
        /// 「嗯」
        case mm
        /// 很轻的「嘀」
        case tick
        /// 「连上了」
        case back
        /// 嘟嘟两声，再念 words（nil = 刚念过同一句，只嘟嘟）。id：哪一句没成（手机把它的账清掉），nil = 不针对哪一句
        case trouble(words: String?, id: String?)
    }

    /// 寄出去、还没回执的：id → 寄出的时刻
    public private(set) var inFlight: [String: Date] = [:]
    /// 「嗯」了、还没回答的：id → 「嗯」的时刻
    public private(set) var thinking: [String: Date] = [:]
    /// 断着（寄不出去、等不到回执），下一封回信先说「连上了」
    public private(set) var broken = false
    private var lastTick: Date?
    private var said: [String: Date] = [:]

    public init() {}

    /// 还在等回答（「嘀」的时候）
    public var waiting: Bool { !thinking.isEmpty }

    /// 寄出一句
    public mutating func sent(_ id: String, at now: Date) { inFlight[id] = now }

    /// 大管家回了一封（got / ack / answer / failed / end / topic / gear / ……）
    public mutating func reply(_ id: String, stage: String?, at now: Date) -> [Sound] {
        inFlight[id] = nil
        var out: [Sound] = []
        if broken {
            broken = false
            out.append(.back)
        }
        switch stage {
        case "got":
            break
        case "ack":
            if thinking.isEmpty { lastTick = now }             // 第一声「嘀」在「嗯」之后 20 秒
            thinking[id] = now
            out.append(.mm)
        case "failed":
            thinking[id] = nil
            if thinking.isEmpty { lastTick = nil }
            out.append(.trouble(words: nil, id: nil))      // 原因是大管家写的字，跟着这封念（手机照 pending 放）
        default:
            thinking[id] = nil
            if thinking.isEmpty { lastTick = nil }
        }
        return out
    }

    /// 寄不出去（信箱连不上、大管家不在、没配对）：嘟嘟 + 原因
    public mutating func lost(_ id: String, words: String, at now: Date) -> [Sound] {
        inFlight[id] = nil
        broken = true
        return [.trouble(words: say(words, now), id: id)]
    }

    /// 每秒一下。quiet：他正在说、正在放声音（不嘀，「嘀」往后挪）
    public mutating func tick(at now: Date, quiet: Bool) -> [Sound] {
        var out: [Sound] = []
        for (id, t) in inFlight.sorted(by: { $0.value < $1.value }) where now.timeIntervalSince(t) >= Self.gotWait {
            inFlight[id] = nil
            broken = true
            out.append(.trouble(words: say(Deep.saysMailDown, now), id: id))
        }
        for (id, t) in thinking.sorted(by: { $0.value < $1.value }) where now.timeIntervalSince(t) >= Self.answerWait {
            thinking[id] = nil
            out.append(.trouble(words: say(Deep.saysSlow, now), id: id))
        }
        if thinking.isEmpty {
            lastTick = nil
        } else if let l = lastTick, now.timeIntervalSince(l) >= Self.tickEvery {
            if !quiet {
                lastTick = now
                out.append(.tick)
            }
        }
        return out
    }

    /// 深聊结束：账全清
    public mutating func clear() { self = DeepBeat() }

    private mutating func say(_ words: String, _ now: Date) -> String? {
        if let t = said[words], now.timeIntervalSince(t) < Self.wordsEvery { return nil }
        said[words] = now
        return words
    }
}
