import Darwin
import Foundation
import YiyeKit

/// 922：主线程卡着的时候，从后台看它卡在哪：把它停一下、顺着栈帧读出一串返回地址、马上放开，再查名字。
/// 从 287 的 HangProbe 里抽出来的：以前只有界面测试能读，真手机上只报得出「卡了 0.9 秒」，报不出卡在哪。
/// 停着的时候不分配内存、不加锁（只读寄存器和栈，写进事先要好的几块内存），免得主线程正抱着的锁把两边都锁死。
/// 谁在用：StallWatch（真手机，一回卡顿读一次，只寄函数名）、HangProbe（界面测试）。
final class MainStack: @unchecked Sendable {
    static let shared = MainStack()
    private let lock = NSLock()
    private var main: thread_t = 0
    private let cap = 128
    private let pcs = UnsafeMutablePointer<UInt>.allocate(capacity: 128)
    private let pair = UnsafeMutablePointer<UInt>.allocate(capacity: 2)

    /// 在主线程上叫一次，记住哪条是主线程
    @MainActor func arm() {
        lock.lock(); defer { lock.unlock() }
        if main == 0 { main = mach_thread_self() }
    }

    /// 主线程现在在哪（从里到外）。读不了就是空的。别在主线程上叫
    func read() -> [HangFrame] {
        lock.lock(); defer { lock.unlock() }
        let n = walk()
        return (0..<n).map { i in
            let pc = pcs[i] & 0x0000_000F_FFFF_FFFF                  // 去掉指针签名那几位
            var info = Dl_info()
            guard pc > 0, dladdr(UnsafeRawPointer(bitPattern: pc), &info) != 0 else { return HangFrame(image: "?", name: "", offset: pc) }
            let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
            let base = info.dli_fbase.map { UInt(bitPattern: $0) } ?? 0
            return HangFrame(image: image, name: info.dli_sname.map { String(cString: $0) } ?? "", offset: pc &- base)
        }
    }

    private func walk() -> Int {
        #if arch(arm64)
        let t = main
        guard t != 0 else { return 0 }
        var state = arm_thread_state64_t()
        var count = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        var got: vm_size_t = 0
        let size = vm_size_t(2 * MemoryLayout<UInt>.size)
        var n = 0
        guard thread_suspend(t) == KERN_SUCCESS else { return 0 }
        let kr = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(count)) { thread_get_state(t, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &count) }
        }
        if kr == KERN_SUCCESS {
            pcs[0] = UInt(state.__pc)
            pcs[1] = UInt(state.__lr)
            n = 2
            var fp = UInt(state.__fp)
            while n < cap, fp != 0, fp % 8 == 0 {
                guard vm_read_overwrite(mach_task_self_, vm_address_t(fp), size, vm_address_t(UInt(bitPattern: pair)), &got) == KERN_SUCCESS else { break }
                pcs[n] = pair[1]
                n += 1
                if pair[0] <= fp { break }
                fp = pair[0]
            }
        }
        thread_resume(t)
        return n
        #else
        return 0
        #endif
    }
}
