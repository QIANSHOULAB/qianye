import Foundation

// 516（Song 12-24 08:40）：书谁来写能切换，走 API（花钥匙的钱）还是走施工队（同一台电脑、同样的模型，吃包月）。
// 整个书架一个开关。他最后一次拨的说了算：手机和大管家各记着「拨到哪边、什么时候拨的」，晚的赢，信先到后到都不怕。
// 不碰界面；界面是 BookViews.swift 的 paySwitch，存在 BookDesk。接口见 ios/docs/大管家接口.md 的 v3.52。

public struct BookPay: Codable, Equatable, Sendable {
    public enum Side: String, Codable, Sendable, CaseIterable { case api, crew }
    public var side: Side
    /// 拨的那一刻（1970 起的秒）；0 = 从没拨过
    public var at: Double

    public init(side: Side, at: Double) { self.side = side; self.at = at }

    /// 开关现在摆在哪边：手机自己拨的和大管家说的，晚的那个；大管家从没说过（老版本）= nil，不显示开关
    public static func current(mine: BookPay?, said: BookPay?) -> BookPay? {
        guard let said else { return nil }
        guard let mine, mine.at > said.at else { return said }
        return mine
    }

    /// 他点了一下：手机的钟比电脑慢也要比上一回拨的晚
    public static func tapped(_ side: Side, now: Double, after last: BookPay?) -> BookPay {
        BookPay(side: side, at: (max(now, (last?.at ?? 0) + 0.001) * 1000).rounded() / 1000)
    }

    /// 两台大管家各说各的：晚拨的那个算
    public static func newer(_ a: BookPay?, _ b: BookPay?) -> BookPay? {
        guard let a else { return b }
        guard let b else { return a }
        return a.at > b.at ? a : b
    }
}
