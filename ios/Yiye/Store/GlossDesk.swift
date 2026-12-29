import Foundation
import Observation
import YiyeKit

// 518：听力里点词，稿子没带译文：拿这一整句去问（大管家 → 直连 → 系统翻译兜底），问来的存进这条听力的译文里。
// 一次只问一句，点到才问；只发这一句，不进日志。大管家补译的信（517）到了，以它的为准。
// 纯算的部分在 YiyeKit/Gloss518.swift。

@MainActor @Observable
final class GlossDesk {
    static let shared = GlossDesk()
    weak var app: AppModel?

    /// 两条大脑的路都不通的句子（卡片上给整句的系统翻译）
    private(set) var failed: Set<String> = []
    @ObservationIgnored private var flying: Set<String> = []
    /// 寄给大管家、等着回信的那几封
    @ObservationIgnored private var waits: [String: ButlerResult?] = [:]
    var waitingIDs: Set<String> { Set(waits.keys) }

    private static let offKey = "yiye.glossApiOff"

    private func key(_ sentence: String, _ note: UUID) -> String { note.uuidString + "|" + sentence }

    func isFailed(_ sentence: String, note: UUID) -> Bool { failed.contains(key(sentence, note)) }

    /// 这一句没有译文：去问。正在问着的、已经有的不重复问
    func ask(_ sentence: String, note: UUID) {
        guard let app, app.shelf.extras(note).trans?.line(for: sentence) == nil else { return }
        let k = key(sentence, note)
        guard !flying.contains(k) else { return }
        failed.remove(k)
        if app.demo != nil { demo(sentence, note: note); return }
        flying.insert(k)
        Task {
            var line = await viaButler(sentence)
            if line == nil { line = await viaAPI(sentence) }
            flying.remove(k)
            if let line { app.shelf.learned(note, line) } else { failed.insert(k) }
        }
    }

    /// 一、大管家：寄一封 ask=gloss。不在线：马上换下一条（信撤回来）
    private func viaButler(_ sentence: String) async -> ListenTrans.Line? {
        guard let app else { return nil }
        let id = UUID().uuidString
        waits[id] = .some(nil)
        defer { waits[id] = nil }
        let req = ButlerRequest.gloss(id: id, sentence: sentence, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        guard case .sent(true) = await app.butler.sendTrans(req) else { return nil }
        let end = Date().addingTimeInterval(Gloss.butlerWait)
        while Date() < end {
            if let r = waits[id] ?? nil {
                guard r.ok, var line = r.line, !line.zh.isEmpty else { return nil }      // 老大管家：没有 line
                line.s = sentence
                return line
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        return nil
    }

    /// 二、直连：翻译页那根线。被拒了（没钱、钥匙不认）当天不再试
    private func viaAPI(_ sentence: String) async -> ListenTrans.Line? {
        let today = ISOTime.string(Date()).prefix(10)
        guard UserDefaults.standard.string(forKey: GlossDesk.offKey) != String(today) else { return nil }
        let system = Gloss.system, ask = Gloss.userPrompt(sentence), wait = Gloss.apiWait
        let line = ClaudeLine.shared
        do {
            let data = try await Patience.wait(wait) {
                try await line.run { relay in
                    var conf: [String: String] = [:]
                    do { conf = try await relay.conf("fanyi") } catch ClaudeRelayError.other(_) {}
                    return try await relay.json(TransModels(conf).of(.text), system: system, parts: [.text(ask)], timeout: wait)
                }
            }
            return Gloss.parse(data, sentence: sentence)
        } catch {
            if Gloss.refused(error) { UserDefaults.standard.set(String(today), forKey: GlossDesk.offKey) }
            return nil
        }
    }

    /// 大管家回的 stage=gloss（老大管家不认识这个 ask 时回的没有 stage，按在等的请求认）
    func answer(_ r: ButlerResult) {
        guard waits[r.id] != nil, r.stage != "got" else { return }
        waits[r.id] = .some(r)
    }

    /// 截图和界面测试：-YiyeGloss ok = 过一会儿回一行假的；fail = 两条路都不通
    private func demo(_ sentence: String, note: UUID) {
        let mode = UserDefaults.standard.string(forKey: "YiyeGloss") ?? ""
        guard mode == "ok" || mode == "fail" else { return }
        let k = key(sentence, note)
        flying.insert(k)
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            flying.remove(k)
            guard mode == "ok" else { failed.insert(k); return }
            let known = ["politics": "政治", "was": "成了", "now": "现在", "the": "这个", "main": "主要的", "thing": "事情"]
            var w: [String: String] = [:]
            for x in Gloss.keys(sentence) { w[x] = known[x] ?? "大脑：\(x)" }
            app?.shelf.learned(note, .init(s: sentence, zh: "现在政治才是最主要的东西。", w: w))
        }
    }
}
