import Foundation

// 271 手机这头也全走大脑（Song 11-30 11:37「直接不走本地全走大脑，除非连接不上，以后所有的环节都是这个方式」）：
// 电话里说完一句照常寄给大管家，挂不挂、是不是在叫它，由大管家的大脑判断，回 stage=end 手机才挂。
// 连不上（寄不出去、大管家不在、patience 秒里信没取走也没回一封）才用手机本地那套（Call139 的 HangUp），念一声。
// 设置里关掉「挂电话听大管家的」回到老办法（短句先在手机上认）。纯算，能单测。

public struct CallJudge: Equatable, Sendable {
    /// 寄出去这么久大管家没动静（信没取走、也没回一封）算连不上。要比大管家那头长：它深聊门的超时是 15 秒（270），再加认字和路上
    public static let patience: TimeInterval = 20

    /// true = 听大脑的（默认）；false = 老办法
    public let brain: Bool
    /// 寄出去、大脑还没下文的句子：id → 短不短（短的才可能是挂断词）
    private var open: [String: Bool] = [:]
    private var told = false

    public init(brain: Bool = true) { self.brain = brain }

    /// 说完一句：要不要手机先自己认挂断词（只有老办法、短句）
    public func phoneFirst(seconds: Double) -> Bool { !brain && seconds <= HangUp.maxSeconds }

    /// 寄给大脑一句，等下文
    public mutating func sent(_ id: String, seconds: Double) {
        if brain { open[id] = seconds <= HangUp.maxSeconds }
    }

    /// 还在等下文
    public func waiting(_ id: String) -> Bool { open[id] != nil }

    /// 大管家那头有动静（取走了这封信、回了一封）：连得上，这一句归大脑，手机不管了
    public mutating func reached(_ id: String) {
        guard open.removeValue(forKey: id) != nil else { return }
        told = false                                        // 连上了：下回断了再念一声
    }

    /// 大管家回了一封（stage）。回 true：叫挂
    public mutating func reply(_ id: String, stage: String?) -> Bool {
        reached(id)
        return stage == "end"
    }

    /// 寄不出去 / 大管家不在。回这一句短不短（短的手机认一下挂断词）；nil = 早有下文了
    public mutating func unsent(_ id: String) -> Bool? { open.removeValue(forKey: id) }

    /// 等了 patience 秒还没下文：短句才叫手机认一下。账先留着，大管家晚一步到了照样算它的
    public func slow(_ id: String) -> Bool { open[id] == true }

    /// 连不上时手机认出来的字：挂不挂
    public static func localHang(_ text: String?) -> Bool { text.map { HangUp.endsCall($0) } ?? false }

    /// 要不要念「大管家连不上，先按老办法听」：断一回只念一回
    public mutating func tell() -> Bool {
        defer { told = true }
        return !told
    }
}
