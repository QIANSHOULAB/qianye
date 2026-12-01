import UIKit

/// 287：掐表「点发送 → 能再点、能滑」。只在截图、UI 测试里开（-YiyeDemo），真用的时候一行都不跑。
/// - 点发送那一下（BotsModel.say）记 t0；
/// - 每一帧隔多久都记着：点下去以后 0.45 秒里最长的一帧（发送那一下）、0.45～1.6 秒里最长的一帧（假大管家 0.5 秒回话那一下）；
///   t0 以后第一帧什么时候到（= 主线程把这一下的活干完、能接下一下手指了）；
/// - 这 1.6 秒里主线程花在哪：存聊天记录、整窗重算几回、气泡重算几回、建 UITextView、量字高、认网址（次数/毫秒）。
/// 量完一行写进 UI 测试给的文件（YIYE_CLOCK287）：send …；不在发送里的时候每 0.5 秒写一行 frames …（这 0.5 秒最长一帧，滑的时候看掉没掉帧）。
@MainActor
final class SendClock: NSObject {
    static let shared = SendClock()
    static let on = DemoConfig.fromLaunch() != nil

    private var window = ""
    private var n = 0
    private var t0: CFTimeInterval = 0
    private var first: CFTimeInterval?
    private var sendFrame: Double = 0
    private var replyFrame: Double = 0
    private var idleFrame: Double = 0
    private var idleSince: CFTimeInterval = 0
    private var lastTick: CFTimeInterval = 0
    private var link: CADisplayLink?
    private var cost: [String: (n: Int, ms: Double)] = [:]
    private lazy var out: URL? = {
        guard let f = ProcessInfo.processInfo.environment["YIYE_CLOCK287"], !f.isEmpty else { return nil }
        return URL(fileURLWithPath: f)
    }()

    /// 发送那 1.6 秒里（不在发送里就是这 0.5 秒里，滑的时候），主线程上某件事花了多久
    func measure<T>(_ k: String, _ f: () -> T) -> T {
        guard SendClock.on, link != nil else { return f() }
        let a = CACurrentMediaTime()
        let r = f()
        let c = cost[k] ?? (0, 0)
        cost[k] = (c.n + 1, c.ms + (CACurrentMediaTime() - a) * 1000)
        return r
    }

    /// 数一下（整窗、气泡重算了几回）
    func count(_ k: String) {
        guard SendClock.on, link != nil else { return }
        let c = cost[k] ?? (0, 0)
        cost[k] = (c.n + 1, c.ms)
    }

    /// 开始看帧（聊天窗一出来就开着，滑的时候也量）
    func watch() {
        guard SendClock.on, out != nil, link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        idleSince = CACurrentMediaTime()
    }

    /// 点了发送
    func tapped(_ w: String) {
        guard SendClock.on, out != nil else { return }
        watch()
        if t0 > 0 { report("send", line()) }                        // 上一下还没量完又点了：先交上一下
        window = w
        n += 1
        t0 = CACurrentMediaTime()
        first = nil
        sendFrame = 0
        replyFrame = 0
        cost = [:]
    }

    @objc private func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        let gap = lastTick > 0 ? (l.timestamp - lastTick) * 1000 : 0
        lastTick = l.timestamp
        guard t0 > 0 else {
            idleFrame = max(idleFrame, gap)
            if now - idleSince >= 0.5 {
                report("frames", "max=\(Int(idleFrame.rounded())) " + costs())
                idleFrame = 0
                idleSince = now
                cost = [:]
            }
            return
        }
        if first == nil { first = now }
        let since = now - t0
        if since < 0.45 { sendFrame = max(sendFrame, gap) } else { replyFrame = max(replyFrame, gap) }
        if since >= 1.6 {
            report("send", line())
            t0 = 0
            idleFrame = 0
            idleSince = now
            cost = [:]
        }
    }

    private func line() -> String {
        let f = first.map { Int((($0 - t0) * 1000).rounded()) } ?? -1
        return "w=\(window) n=\(n) first=\(f) frame=\(Int(sendFrame.rounded())) reply=\(Int(replyFrame.rounded())) " + costs()
    }

    private func costs() -> String {
        cost.keys.sorted().map { k in "\(k)=\(Int(cost[k]!.ms.rounded())) \(k)N=\(cost[k]!.n) " }.joined()
    }

    private func report(_ kind: String, _ text: String) {
        guard let out, let d = (kind + " " + text + "\n").data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: out) {
            h.seekToEndOfFile()
            h.write(d)
            try? h.close()
        } else {
            try? d.write(to: out)
        }
    }
}
