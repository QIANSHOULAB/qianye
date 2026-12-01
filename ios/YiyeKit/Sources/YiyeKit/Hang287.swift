import Foundation

/// 287：界面卡住的看门狗。后台每 0.1 秒往主线程丢一下（上一下没跑到就不丢）：主线程晚了超过 0.5 秒才跑到 = 卡了这么久。
/// 卡着的时候（还没跑到）每 0.5 秒在本地写一笔「正卡着」：被系统关掉也留得下，下回打开寄出去。
public enum HangRule {
    public static let limit: Double = 0.5
    public static let every: Double = 0.1
    /// 卡着的时候多久写一回盘
    public static let noteEvery: Double = 0.5
    /// 刚回前台的这几秒不算（开 app 时 SwiftData 读库、建界面本来就慢）
    public static let graceAfterActive: Double = 5

    /// 丢下去的那一下还没跑到：卡了多久（没过线回 nil）。posted 在宽限期里的不算
    public static func stuck(posted: Double, now: Double, since: Double) -> Double? {
        guard posted - since > graceAfterActive else { return nil }
        let lag = now - posted
        return lag > limit ? lag : nil
    }
}

/// 卡住的一回：在哪个界面、刚点了什么、点完多久开始卡的、卡了多久；ended = false 是卡着被关掉的（下回打开才寄）
public struct HangNote: Codable, Equatable, Sendable {
    public var seconds: Double
    public var screen: String
    public var did: String
    /// 点完那一下到开始卡隔了几秒（没点过 nil）
    public var didAgo: Double?
    public var ended: Bool
    /// 哪一版 App 卡的
    public var app: String

    public init(seconds: Double, screen: String, did: String, didAgo: Double?, ended: Bool, app: String = "") {
        self.seconds = seconds; self.screen = screen; self.did = did; self.didAgo = didAgo; self.ended = ended; self.app = app
    }

    /// 寄给大管家那一行（存在电脑的 yiye-diag.jsonl，原话给修的人看）
    public var line: String {
        var place = screen.isEmpty ? "不知道哪个界面" : screen
        if !did.isEmpty {
            if let a = didAgo, a < 10 {
                place += " · " + String(format: "%.1f", a) + " 秒前\(did)"
            } else {
                place += " · 之前\(did)"
            }
        }
        let s = String(format: "%.1f", seconds)
        let v = app.isEmpty ? "" : "，\(app) 版"
        return ended ? "界面卡了 \(s) 秒（\(place)）" : "卡着被关掉了（卡了 \(s) 秒以上，\(place)\(v)）"
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
    public static func decode(_ d: Data) -> HangNote? { try? JSONDecoder().decode(HangNote.self, from: d) }
}
