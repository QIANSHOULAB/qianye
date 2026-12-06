import SwiftUI
import UIKit

/// 354：原文页上下滑动卡不卡。UI 测试带环境变量 YIYE_HITCH354（一个文件路径）才开，真用的时候一行都不跑。
/// 手指按下、拖、松手后的惯性滑动期间，每一帧记隔了多久：比屏幕刷新间隔晚一截的算一次「卡」，
/// 晚了多少毫秒累加起来除以这段滑动的秒数 = 卡顿比（ms/s，跟 XCTHitchMetric 的 Hitch Time Ratio 同一个口径）。
/// 滑完（回到 idle）往文件追加一行：scroll n secs=… frames=… hitches=… hitchMs=… ratio=… worstMs=…
@MainActor
final class HitchProbe: NSObject {
    static let shared = HitchProbe()
    static let path: String? = {
        let p = ProcessInfo.processInfo.environment["YIYE_HITCH354"] ?? ""
        return p.isEmpty ? nil : p
    }()
    static var on: Bool { path != nil }

    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var started: CFTimeInterval = 0
    private var frames = 0
    private var hitches = 0
    private var hitchMs = 0.0
    private var worstMs = 0.0
    private var count = 0

    /// 滑动阶段变了：拖着、惯性滑着就开始记，回到 idle 就收
    func phase(_ p: ScrollPhase) {
        guard Self.on else { return }
        switch p {
        case .interacting, .decelerating: start()
        case .idle: stop()
        default: break
        }
    }

    private func start() {
        guard link == nil else { return }
        frames = 0; hitches = 0; hitchMs = 0; worstMs = 0
        last = 0
        started = CACurrentMediaTime()
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    @objc private func tick(_ l: CADisplayLink) {
        defer { last = l.timestamp }
        guard last > 0 else { return }
        let dt = l.timestamp - last
        let expected = max(0.001, l.targetTimestamp - l.timestamp)
        frames += 1
        worstMs = max(worstMs, dt * 1000)
        if dt > expected * 1.5 {
            hitches += 1
            hitchMs += (dt - expected) * 1000
        }
    }

    private func stop() {
        guard let l = link else { return }
        l.invalidate()
        link = nil
        let secs = max(0.001, CACurrentMediaTime() - started)
        guard frames > 3 else { return }
        count += 1
        let line = String(format: "scroll %d secs=%.2f frames=%d hitches=%d hitchMs=%.1f ratio=%.2f worstMs=%.1f\n",
                          count, secs, frames, hitches, hitchMs, hitchMs / secs, worstMs)
        guard let path = Self.path else { return }
        if let h = FileHandle(forWritingAtPath: path) {
            h.seekToEndOfFile()
            h.write(Data(line.utf8))
            try? h.close()
        } else {
            try? line.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
}
