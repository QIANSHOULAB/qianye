import Foundation

// 273 深聊任何时候都有声（Song 11-30 10:02「我和他说话一会就断线不回答了，他去想问题也没说一句，我不知道他是不是去了」，
// 11:44 选 A「心跳」）：
// - 寄出一句，大管家一收到就回一封 got（不出声）。15 秒没等到：嘟嘟 +「信箱不通，在重连」。
// - 大管家判定是在问它（ack）：马上「嗯」。从「嗯」到回答念出来，每 20 秒一声很轻的「嘀」（他在说话、正在放声音时不嘀）。
// - 「嗯」了 15 分钟没回答：嘟嘟 +「想了 15 分钟没想出来」。大管家回 failed：嘟嘟 + 它写的原因。
// - 断过（寄不出去、等不到回执）以后，大管家又回信了：先说「连上了」。
// 不是叫它的（大管家只回 got、不回 ack）照旧不出声。纯算，能单测；手机那头每秒 tick 一下，照返回的声音放。

// 284（Song 12-01「深聊里每句都回」）：大管家那头不再判门，每句都回一封出声的信（say：前台自己答 / 「是跟我说吗？」；ack：
// 前台的应声，带录音；failed：没听清……）。手机这头两个钟按信箱实测定（12-01 真信箱：got 0.7–1.4 秒，第一声 3.8–6.7 秒，前台冷起
// 来要 12–19 秒）：寄出 10 秒没回执 = 断了（嘟嘟 +「信箱不通，在重连」）；got 之后 12 秒还没出声 =「还在想」（一句只说一回）。
// 346（Song 12-04「深聊还是半天不反应」）：说完到第一声要 4～8 秒（录音寄上去 1.5～10 秒 + 前台 1.4～7 秒）。got 一到手机就知道大管家
// 收到了：got 之后 0.3 秒还没出声，先「嗯」一声（一句一回；他正在说、正在放声音就不嗯），回答照常到。
public struct DeepBeat: Equatable, Sendable {
    /// 346：got 之后这么久还没出声：先「嗯」
    public static let mmWait: TimeInterval = 0.3
    /// 寄出去这么久没等到大管家的回执（got 或别的任何一封）：算信箱不通（273 是 15 秒，284 按实测改 10 秒）
    public static let gotWait: TimeInterval = 10
    /// 284：got 之后这么久还没出声（say / ack / answer / failed ……都没来）：说一句「还在想」
    public static let replyWait: TimeInterval = 12
    /// 「嗯」了以后，每这么久「嘀」一声
    public static let tickEvery: TimeInterval = 20
    /// 「嗯」了以后这么久没回答：算没想出来（Deep.answerWait，15 分钟）
    public static let answerWait: TimeInterval = Deep.answerWait
    /// 同一句原因这么久之内只念一回（嘟嘟照响）：信箱断着时他说五句，不念五遍
    public static let wordsEvery: TimeInterval = 60

    /// 要手机念的固定的话（都随 App 带晓晓录音）
    public static let lines: [String] = [Deep.saysMm, Deep.saysBack, Deep.saysMailDown, Deep.saysSlow, Deep.saysQuota,
                                         Deep.saysLogin, Deep.saysNet, Deep.saysNotYou, Deep.saysThought, Deep.saysStill]

    public enum Sound: Equatable, Sendable {
        /// 「嗯」
        case mm
        /// 很轻的「嘀」
        case tick
        /// 「连上了」
        case back
        /// 284：「还在想」（got 了，12 秒没出声）
        case still
        /// 嘟嘟两声，再念 words（nil = 刚念过同一句，只嘟嘟）。id：哪一句没成（手机把它的账清掉），nil = 不针对哪一句
        case trouble(words: String?, id: String?)
    }

    /// 寄出去、还没回执的：id → 寄出的时刻
    public private(set) var inFlight: [String: Date] = [:]
    /// 「嗯」了、还没回答的：id → 「嗯」的时刻
    public private(set) var thinking: [String: Date] = [:]
    /// 284：got 了、还没出声的：id → got 的时刻
    public private(set) var quietSince: [String: Date] = [:]
    /// 346：got 了、还没「嗯」也没出声的：id → got 的时刻
    public private(set) var mmSince: [String: Date] = [:]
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
        quietSince[id] = nil
        mmSince[id] = nil
        var out: [Sound] = []
        if broken {
            broken = false
            out.append(.back)
        }
        switch stage {
        case "got":
            quietSince[id] = now
            mmSince[id] = now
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
        quietSince[id] = nil
        mmSince[id] = nil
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
        var mm = false
        for (id, t) in mmSince where now.timeIntervalSince(t) >= Self.mmWait {
            mmSince[id] = nil                                  // 一句一回；他在说、在放声音就不嗯了（回答马上要到）
            if !quiet { mm = true }
        }
        if mm { out.append(.mm) }                              // 几句同时到点只嗯一声
        for (id, t) in quietSince.sorted(by: { $0.value < $1.value }) where now.timeIntervalSince(t) >= Self.replyWait {
            quietSince[id] = nil                               // 一句只说一回；之后照常等（回答晚到照样念）
            out.append(.still)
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
