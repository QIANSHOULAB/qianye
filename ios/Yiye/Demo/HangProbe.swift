import Foundation

/// 287：UI 测试里主线程卡死时看它卡在哪。只在截图、UI 测试里开（环境变量 YIYE_HANG287 = 一个文件，真用的时候一行都不跑）。
/// 后台每 0.1 秒往主线程丢一下；超过 1 秒没跑到，就把主线程停一下、顺着栈帧读出一串返回地址、马上放开，再在后台查名字，
/// 一行一行写进那个文件（卡 1 秒、3 秒、8 秒各一回）。停着的时候不分配内存、不加锁（只读栈、读寄存器），免得跟主线程抢锁卡死。
final class HangProbe: @unchecked Sendable {
    static let shared = HangProbe()
    private let q = DispatchQueue(label: "lab.qianshou.yiye.hang287", qos: .userInteractive)
    private let lock = NSLock()
    private var timer: DispatchSourceTimer?
    private var waiting = false
    private var posted: Double = 0
    private var shots: Set<Int> = []
    private var out: URL?

    /// 在主线程上叫（App 一起来）
    func start() {
        guard let f = ProcessInfo.processInfo.environment["YIYE_HANG287"], !f.isEmpty else { return }
        out = URL(fileURLWithPath: f)
        MainActor.assumeIsolated { MainStack.shared.arm() }
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + 1, repeating: 0.1)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        if waiting {
            let lag = now - posted
            lock.unlock()
            for mark in [1, 3, 8] where lag >= Double(mark) && !shots.contains(mark) {
                shots.insert(mark)
                write("hang \(mark)s\n" + stack())
            }
            return
        }
        waiting = true
        posted = now
        lock.unlock()
        shots = []
        DispatchQueue.main.async {
            self.lock.lock()
            let lag = ProcessInfo.processInfo.systemUptime - self.posted
            self.waiting = false
            self.lock.unlock()
            if lag >= 1 { self.q.async { self.write(String(format: "back after %.1fs\n", lag)) } }
        }
    }

    /// 主线程的返回地址，一行一个（922 起读栈在 Store/MainStack.swift）
    private func stack() -> String {
        MainStack.shared.read().enumerated().map { "  \($0.offset) \($0.element.image) \($0.element.name) +\($0.element.offset)\n" }.joined()
    }

    private func write(_ s: String) {
        guard let out, let d = s.data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: out) {
            h.seekToEndOfFile()
            h.write(d)
            try? h.close()
        } else {
            try? d.write(to: out)
        }
    }
}
