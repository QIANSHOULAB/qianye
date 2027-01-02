import Foundation
import YiyeKit

/// 521：听力里每一段停在第几秒，存在手机上（UserDefaults 一个键）。故意不是 @Observable：没有界面读它，记一回不许重画页面。
/// 规则在 YiyeKit 的 ListenSpot521；谁在用：AudioPlayback（Store/Voice）记和接、AppModel 开张时给它、笔记真删了叫它忘。
@MainActor final class ListenSpots {
    static let key = "yiye.listenSpots"
    /// 只在测试里用：演示模式带上 -YiyeSpotFile <文件名>，记到临时文件夹的那个文件里，关掉再开还在（DemoBooks 跟着用固定的笔记号）
    static var testFile: URL? {
        UserDefaults.standard.string(forKey: "YiyeSpotFile").map { FileManager.default.temporaryDirectory.appendingPathComponent($0) }
    }

    private var all: [String: ListenSpot]
    /// nil = 只记在内存里（演示）
    private let file: URL?
    private let persist: Bool

    init(persist: Bool) {
        self.persist = persist
        file = persist ? nil : ListenSpots.testFile
        let saved = persist ? UserDefaults.standard.data(forKey: ListenSpots.key) : file.flatMap { try? Data(contentsOf: $0) }
        all = saved.flatMap { try? JSONDecoder().decode([String: ListenSpot].self, from: $0) } ?? [:]
    }

    func spot(_ note: UUID) -> ListenSpot? { all[note.uuidString] }

    /// 这段放到了第几秒（太靠前、快放完的就是忘掉）
    func keep(_ track: Track, at t: Double, duration: Double) {
        let key = track.note.uuidString
        let new = ListenSpotRule.spot(path: track.path, at: t, duration: duration)
        guard all[key] != new else { return }
        all[key] = new
        save()
    }

    /// 放完了、笔记真删了
    func forget(_ note: UUID) {
        guard all.removeValue(forKey: note.uuidString) != nil else { return }
        save()
    }

    /// 录音换了（重配、重念，文件名常常还是那个）：老的秒数作废
    func forget(recording name: String) {
        let n = all.count
        all = all.filter { ($0.value.path as NSString).lastPathComponent != name }
        if all.count != n { save() }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(all) else { return }
        if persist {
            UserDefaults.standard.set(data, forKey: ListenSpots.key)
        } else if let file {
            try? data.write(to: file, options: .atomic)
        }
    }
}
