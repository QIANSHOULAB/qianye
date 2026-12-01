import Darwin
import Foundation

/// 287：UI 测试里主线程卡死时看它卡在哪。只在截图、UI 测试里开（环境变量 YIYE_HANG287 = 一个文件，真用的时候一行都不跑）。
/// 后台每 0.1 秒往主线程丢一下；超过 1 秒没跑到，就把主线程停一下、顺着栈帧读出一串返回地址、马上放开，再在后台查名字，
/// 一行一行写进那个文件（卡 1 秒、3 秒、8 秒各一回）。停着的时候不分配内存、不加锁（只读栈、读寄存器），免得跟主线程抢锁卡死。
final class HangProbe: @unchecked Sendable {
    static let shared = HangProbe()
    private let q = DispatchQueue(label: "lab.qianshou.yiye.hang287", qos: .userInteractive)
    private let lock = NSLock()
    private var mainThread: thread_t = 0
    private var timer: DispatchSourceTimer?
    private var waiting = false
    private var posted: Double = 0
    private var shots: Set<Int> = []
    private var out: URL?
    private let frames = UnsafeMutablePointer<UInt>.allocate(capacity: 128)

    /// 在主线程上叫（App 一起来）
    func start() {
        guard let f = ProcessInfo.processInfo.environment["YIYE_HANG287"], !f.isEmpty else { return }
        out = URL(fileURLWithPath: f)
        mainThread = mach_thread_self()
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

    /// 主线程的返回地址（停着的时候只读寄存器和栈），放开以后再查名字
    private func stack() -> String {
        #if arch(arm64)
        let t = mainThread
        guard t != 0, thread_suspend(t) == KERN_SUCCESS else { return "  (停不住主线程)\n" }
        var n = 0
        var state = arm_thread_state64_t()
        var count = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(count)) { thread_get_state(t, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &count) }
        }
        if kr == KERN_SUCCESS {
            frames[0] = UInt(state.__pc)
            frames[1] = UInt(state.__lr)
            n = 2
            var fp = UInt(state.__fp)
            var pair: (UInt, UInt) = (0, 0)
            while n < 128, fp != 0, fp % 8 == 0 {
                var got: vm_size_t = 0
                let r = withUnsafeMutablePointer(to: &pair) { p in
                    vm_read_overwrite(mach_task_self_, vm_address_t(fp), vm_size_t(MemoryLayout<(UInt, UInt)>.size), vm_address_t(UInt(bitPattern: p)), &got)
                }
                guard r == KERN_SUCCESS else { break }
                frames[n] = pair.1
                n += 1
                if pair.0 <= fp { break }
                fp = pair.0
            }
        }
        thread_resume(t)
        var text = ""
        for i in 0..<n {
            let pc = frames[i] & 0x0000_000F_FFFF_FFFF                  // 去掉指针签名那几位
            var info = Dl_info()
            if pc > 0, dladdr(UnsafeRawPointer(bitPattern: pc), &info) != 0 {
                let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
                let name = info.dli_sname.map { String(cString: $0) } ?? "?"
                let off = info.dli_saddr.map { pc - UInt(bitPattern: $0) } ?? 0
                text += "  \(i) \(image) \(name) +\(off)\n"
            } else {
                text += String(format: "  %d 0x%lx\n", i, pc)
            }
        }
        return text
        #else
        return "  (只认 arm64)\n"
        #endif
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
