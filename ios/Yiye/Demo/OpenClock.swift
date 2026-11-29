import SwiftUI
import UIKit

/// 265：掐表「从名单点名字 → 最新那条看得见、动画收完」要多久。只在截图、UI 测试里开（-YiyeDemo），真用的时候一行都不跑。
/// - 点名字那一下记 t0（BotsModel.openWindow）；
/// - 聊天窗的滚动区每次排版报一次离底多远：到底了 = 最新那条的底边在屏幕上，记「看得见」；第一次排出来离底很远 = 先停在上面再跳下去；
/// - 推进（机器人窗）/ 升起（小书童那张半屏）的系统动画收完，记「到位」；
/// - 每一帧隔多久都记着：打开这一下最长的一帧、打开以后（往上翻）最长的一帧；往前补的时候，正看着的那块挪了多少。
/// 量完一行一行写进 UI 测试给的文件（YIYE_CLOCK265）：open …（打开那一下）、scroll …（之后往上翻）。
/// 打开这一下主线程花在哪也记着：建 UITextView、量字高、读图头（次数/毫秒）。
/// UI 测试给了 YIYE_SHOTS265 目录就连拍三张：点下去、推进一半、停稳。
@MainActor
final class OpenClock: NSObject {
    static let shared = OpenClock()
    static let on = DemoConfig.fromLaunch() != nil

    private var window = ""
    private var t0: CFTimeInterval = 0
    private var handoffAt: CFTimeInterval?
    private var visibleAt: CFTimeInterval?
    private var pushedAt: CFTimeInterval?
    private var movedAt: CFTimeInterval = 0
    private var firstGap: CGFloat?
    private var lastGap: CGFloat?
    private var openFrame: Double = 0
    private var scrollFrame: Double = 0
    private var jumps: [Int] = []
    private var rows = 0
    private var atTop = false
    private var reported = false
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var lastScrollReport: CFTimeInterval = 0
    private var scrollLine = ""
    private var midShot = false
    private var moving: CFTimeInterval?
    private var geo: (offset: CGFloat, size: CGFloat)?
    private var older: (offset: CGFloat, size: CGFloat)?
    private var settle: Int?
    private var settleLeft = 0
    weak var probe: ClockProbeView?

    private var cost: [String: (n: Int, ms: Double)] = [:]
    private lazy var out: URL? = {
        guard let f = ProcessInfo.processInfo.environment["YIYE_CLOCK265"], !f.isEmpty else { return nil }
        return URL(fileURLWithPath: f)
    }()

    /// 打开这一下（还没量完）主线程上某件事花了多久
    func measure<T>(_ k: String, _ f: () -> T) -> T {
        guard OpenClock.on, t0 > 0, !reported else { return f() }
        let a = CACurrentMediaTime()
        let r = f()
        let c = cost[k] ?? (0, 0)
        cost[k] = (c.n + 1, c.ms + (CACurrentMediaTime() - a) * 1000)
        return r
    }

    private lazy var shots: URL? = {
        guard let d = ProcessInfo.processInfo.environment["YIYE_SHOTS265"], !d.isEmpty else { return nil }
        return URL(fileURLWithPath: d)
    }()

    /// 点了名单里的一行
    func start(_ w: String) {
        guard OpenClock.on else { return }
        window = w
        t0 = CACurrentMediaTime()
        handoffAt = nil; visibleAt = nil; pushedAt = nil; movedAt = 0
        firstGap = nil; lastGap = nil; openFrame = 0; scrollFrame = 0; jumps = []; rows = 0; atTop = false
        reported = false; midShot = false; moving = nil; geo = nil; older = nil; scrollLine = ""; probe = nil; cost = [:]
        lastTick = 0
        if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        }
        photo("1-点下去")
    }

    /// 小书童：名单那张收起、它那张开始升起
    func handedOff() {
        guard OpenClock.on, handoffAt == nil else { return }
        handoffAt = CACurrentMediaTime()
    }

    /// 聊天窗滚动区的一次排版
    func scroll(_ w: String, offset: CGFloat, content: CGFloat, bottom: CGFloat, rows n: Int) {
        guard OpenClock.on, w == window, t0 > 0 else { return }
        let now = CACurrentMediaTime()
        rows = n
        atTop = offset <= 1
        let gap = content - bottom
        if firstGap == nil, content > 0 { firstGap = gap }
        if let o = older, abs(content - o.size) > 1 {                       // 往前补了一截：看得见的那块该一动不动
            let moved = Int(abs((content - o.size) - (offset - o.offset)).rounded())   // 补完、挪回去以后还差多少（取接下来几次里最小的）
            settle = min(settle ?? moved, moved)
            settleLeft -= 1
            if settleLeft <= 0 { jumps.append(settle ?? moved); older = nil; settle = nil }
        }
        geo = (offset, content)
        if content > 0, gap <= 24 {
            if visibleAt == nil { visibleAt = now }
        }
        if visibleAt != nil, !reported, let l = lastGap, abs(l - gap) > 2 { movedAt = now }
        lastGap = gap
    }

    /// 聊天窗要往前补一截了（补之前那一刻的位置）
    func olderAdded() {
        guard OpenClock.on, let g = geo else { return }
        older = g
        settle = nil
        settleLeft = 12
    }

    @objc private func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        if lastTick > 0 {
            let gap = (l.timestamp - lastTick) * 1000
            if reported { scrollFrame = max(scrollFrame, gap) } else { openFrame = max(openFrame, gap) }
        }
        lastTick = l.timestamp
        guard t0 > 0 else { return }
        if pushedAt == nil, let p = probe, p.window != nil, p.owner?.transitionCoordinator == nil { pushedAt = now }
        // 推进一半：新窗进了窗口、动画走了 0.15 秒那一帧（没等到就 0.6 秒时拍）
        if moving == nil, let p = probe, p.window != nil, p.owner?.transitionCoordinator != nil { moving = now }
        if !midShot, (moving.map { now - $0 >= 0.15 } ?? false) || now - t0 >= 0.6 { midShot = true; photo("2-推进一半") }
        if !reported {
            let ready = visibleAt != nil && pushedAt != nil && now - max(movedAt, pushedAt ?? 0, visibleAt ?? 0) > 0.25
            if ready || now - t0 > 10 {
                reported = true
                report("open", openLine())
                photo("3-停稳")
            }
        } else if now - lastScrollReport > 0.5 {
            lastScrollReport = now
            let s = "w=\(window) frame=\(Int(scrollFrame)) rows=\(rows) top=\(atTop ? 1 : 0) jump=\(jumps.max() ?? 0) adds=\(jumps.count) off=\(Int(geo?.offset ?? -1)) "
            if s != scrollLine { scrollLine = s; report("scroll", s) }
        }
    }

    private func ms(_ t: CFTimeInterval?) -> Int { t.map { Int((($0 - t0) * 1000).rounded()) } ?? -1 }

    private func openLine() -> String {
        let settled = [visibleAt, pushedAt, movedAt > 0 ? movedAt : nil].compactMap { $0 }.max()
        return "w=\(window) visible=\(ms(visibleAt)) settled=\(visibleAt == nil ? -1 : ms(settled)) pushed=\(ms(pushedAt)) "
            + "handoff=\(ms(handoffAt)) frame=\(Int(openFrame)) first=\(Int(firstGap ?? -1)) rows=\(rows) "
            + cost.keys.sorted().map { k in "\(k)=\(Int(cost[k]!.ms)) \(k)N=\(cost[k]!.n) " }.joined()
    }

    /// 连拍：整个窗口照屏幕上那一刻的样子画下来
    private func photo(_ name: String) {
        guard let dir = shots,
              let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        let img = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in _ = w.drawHierarchy(in: w.bounds, afterScreenUpdates: false) }
        try? img.jpegData(compressionQuality: 0.8)?.write(to: dir.appendingPathComponent("265-\(name).jpg"))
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

/// 垫在聊天窗底下的一个空 UIView：看推进 / 升起的动画收完没有
final class ClockProbeView: UIView {
    var owner: UIViewController? {
        var r: UIResponder? = self
        while let n = r { if let vc = n as? UIViewController { return vc }; r = n.next }
        return nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { OpenClock.shared.probe = self }
    }
}

private struct ClockProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> ClockProbeView {
        let v = ClockProbeView()
        v.isUserInteractionEnabled = false
        v.isAccessibilityElement = false
        return v
    }

    func updateUIView(_ v: ClockProbeView, context: Context) {}
}

extension View {
    /// 265：挂在聊天窗的 ScrollView 上；只在截图、UI 测试里量
    @ViewBuilder func openClock(_ window: String, rows: Int) -> some View {
        if OpenClock.on {
            self
                .onScrollGeometryChange(for: [CGFloat].self) { g in
                    [min(g.contentOffset.y + g.contentInsets.top, g.visibleRect.minY), g.contentSize.height, g.visibleRect.maxY]
                } action: { _, v in
                    OpenClock.shared.scroll(window, offset: v[0], content: v[1], bottom: v[2], rows: rows)
                }
                .background(ClockProbe().allowsHitTesting(false))
        } else {
            self
        }
    }
}
