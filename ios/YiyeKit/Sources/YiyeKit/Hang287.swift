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
    public static func stuck(posted: Double, now: Double, since: Double, limit: Double = HangRule.limit) -> Double? {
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
    /// 922：主线程那会儿停在哪几个函数里（HangStack.brief；读不到、老版本留下的是 nil）
    public var at: String?

    public init(seconds: Double, screen: String, did: String, didAgo: Double?, ended: Bool, app: String = "", at: String? = nil) {
        self.seconds = seconds; self.screen = screen; self.did = did; self.didAgo = didAgo; self.ended = ended; self.app = app; self.at = at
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
        let head = ended ? "界面卡了 \(s) 秒（\(place)）" : "卡着被关掉了（卡了 \(s) 秒以上，\(place)\(v)）"
        guard let at, !at.isEmpty else { return head }
        return head + "，卡在 " + at
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
    public static func decode(_ d: Data) -> HangNote? { try? JSONDecoder().decode(HangNote.self, from: d) }
}

/// 922：主线程栈上的一层：哪个库、哪个函数（查不到是空的）、离这个库开头多远
public struct HangFrame: Equatable, Sendable {
    public var image: String
    public var name: String
    public var offset: UInt
    public init(image: String, name: String, offset: UInt) { self.image = image; self.name = name; self.offset = offset }
}

/// 922：一整串栈缩成一行，跟着卡顿那封诊断寄走（一封最长 300 字）。只有函数名，没有便签内容
public enum HangStack {
    /// 谁都有的几层（等消息、排队、主循环），写了等于没写
    static let dull = ["libsystem_kernel.dylib", "libsystem_pthread.dylib", "libsystem_platform.dylib", "libdispatch.dylib", "libobjc.A.dylib", "libswiftCore.dylib",
                       "libsystem_malloc.dylib", "CoreFoundation", "GraphicsServices", "dyld", "libxpc.dylib", "?"]
    public static let longest = 190

    /// app：自己这个程序在栈里叫什么（"Yiye"；调试版是 "Yiye.debug.dylib"）。最里面 3 层有名有姓的系统函数，加自己的头 2 层
    public static func brief(_ frames: [HangFrame], app: String = "Yiye") -> String {
        var system: [String] = [], own: [String] = []
        for f in frames {
            if f.image == app || f.image.hasPrefix(app + ".") {
                guard own.count < 2 else { continue }
                own.append(app + (f.name.isEmpty ? "" : " " + clip(f.name)) + "+0x" + String(f.offset, radix: 16))
            } else if own.isEmpty, system.count < 3, !dull.contains(f.image), !f.name.isEmpty {
                let line = f.image + " " + clip(f.name)
                if system.last != line { system.append(line) }
            }
        }
        let all = (system + own).joined(separator: " < ")
        return all.count > longest ? String(all.prefix(longest)) : all
    }

    private static func clip(_ s: String) -> String { s.count > 48 ? String(s.prefix(48)) + "…" : s }
}
