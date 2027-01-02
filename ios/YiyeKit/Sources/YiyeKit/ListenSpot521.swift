import Foundation

// 521（Song 01-02 13:44「听到某一个地方下次打开它会从头开始」）：听力列表里每一段各记放到第几秒，下回从那一句接着放。
// 这里是不碰界面的规则：记不记、忘不忘、从第几秒接。存和取在 app 的 Store/ListenSpots，接线在 Store/Voice。
// 以后要改退多少、多久存一回、多短不记：改下面这几个数。

/// 一段停在哪：哪个录音、第几秒
public struct ListenSpot: Codable, Equatable, Sendable {
    public var path: String
    public var t: Double
    public init(path: String, t: Double) { self.path = path; self.t = t }
}

public enum ListenSpotRule {
    /// 放了不到这么多秒：不记
    public static let minStart: Double = 10
    /// 离结尾不到这么多秒：当放完
    public static let nearEnd: Double = 5
    /// 没有句子时间点：退几秒
    public static let back: Double = 3
    /// 正在放的时候几秒记一回
    public static let every: TimeInterval = 5

    /// 离结尾这么近算放完（duration = 0 是还不知道多长：不算）
    public static func finished(_ t: Double, duration: Double) -> Bool { duration > 0 && duration - t < nearEnd }

    /// 放到 t 时记成什么（nil = 不记，这段的旧记录也忘掉）
    public static func spot(path: String, at t: Double, duration: Double) -> ListenSpot? {
        t < minStart || finished(t, duration: duration) ? nil : ListenSpot(path: path, t: t)
    }

    /// 这回从第几秒接。没记过、录音换了：0。有句子时间点退到那一句开头，没有就退 3 秒
    public static func start(_ spot: ListenSpot?, path: String, marks: [ListenMark]) -> Double {
        guard let spot, spot.path == path else { return 0 }
        if let i = Listen.index(at: spot.t, in: marks) { return max(0, min(marks[i].t, spot.t)) }
        return max(0, spot.t - back)
    }
}
