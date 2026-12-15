import AVFoundation
import Observation
import UIKit
import YiyeKit

// 388 翻译页的嘴和耳朵：朗读用手机自己的嗓子，听写用手机自己的 SpeechAnalyzer（「录一段」那套），都不上传。

/// 朗读译文：再点一下停
@MainActor @Observable
final class TransVoice: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = TransVoice()
    /// 正在念的那段；nil = 没在念
    private(set) var saying: String?
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private var owns = false
    /// 排着队念的最后一段：它念完才算念完
    @ObservationIgnored private var tail: ObjectIdentifier?

    override init() {
        super.init()
        synth.delegate = self
    }

    /// lang：译文是哪种话（翻成印尼语的得用印尼嗓子念）
    func toggle(_ text: String, lang code: String, app: AppModel) {
        let s = text.trimmed
        say(s.isEmpty ? [] : [(s, PhoneVoice.language(of: s), code)], key: text, app: app)
    }

    /// 416 拍的是机床程序：只念行话，原文用英文嗓子、叫法用中文嗓子
    func toggle(_ parts: [TransSay], key: String, app: AppModel) {
        say(parts.map { ($0.text, $0.chinese ? "zh-CN" : "en-US", "") }, key: key, app: app)
    }

    /// 一段段排着念。text：念什么；lang：哪个嗓子；code：译文是哪种话
    private func say(_ parts: [(text: String, lang: String, code: String)], key: String, app: AppModel) {
        if saying == key { stop(); return }
        stop()
        guard !parts.isEmpty else { return }
        if AudioPlayback.shared.playing { AudioPlayback.shared.pause() }
        // 陪玩、小书童开口说占着声音的时候别动它的会话，直接从那条路出声
        owns = !app.companion.holdsButler && !ShutongTalker.shared.on
        if owns {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
            try? session.setActive(true)
        }
        saying = key
        for (k, p) in parts.enumerated() {
            let base = TransTongue.base(p.code)
            let u = AVSpeechUtterance(string: p.text)
            let native = ["zh", "en", "auto", ""].contains(base) ? nil : AVSpeechSynthesisVoice.speechVoices().first { TransTongue.base($0.language) == base }
            u.voice = native ?? PhoneVoice.bestVoice(p.lang)
            u.rate = AVSpeechUtteranceDefaultSpeechRate * (p.lang == "en-US" ? 0.94 : 1)
            if parts.count > 1 && k % 2 == 1 { u.postUtteranceDelay = 0.35 }       // 一条行话念完歇一下
            tail = ObjectIdentifier(u)
            synth.speak(u)
        }
    }

    func stop() {
        guard saying != nil else { return }
        saying = nil
        synth.stopSpeaking(at: .immediate)
        quiet()
    }

    private func quiet() {
        if owns { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        owns = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let done = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard self.saying != nil, self.tail == done else { return }           // 还没念到最后一段；停了又念别的：上一段的尾巴不算
            self.saying = nil
            self.quiet()
        }
    }
}

/// 按住说话：按下就听，松开交出字。没按稳、没听见都只提一句，不留东西。
/// 说中文、说英文不用先选：两路一起听，听把握大的（403）
@MainActor @Observable
final class TransMic {
    static let shared = TransMic()
    enum Phase { case off, warming, listening, closing }

    private(set) var phase = Phase.off
    private(set) var rec: VoiceRecorder?
    @ObservationIgnored private var held = false
    @ObservationIgnored private var since = Date()

    var on: Bool { phase != .off }
    var text: String { rec?.text ?? "" }
    var levels: [Float] { rec?.levels ?? [] }
    /// 头一回要搬语音模型的那句
    var note: String? { rec?.note }

    func press(_ app: AppModel) {
        guard phase == .off else { return }
        if app.companion.holdsButler || ShutongTalker.shared.on { app.show(app.lang.t("shutong.micBusy")); return }
        held = true
        since = Date()
        TransVoice.shared.stop()
        if AudioPlayback.shared.playing { AudioPlayback.shared.pause() }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let r = VoiceRecorder()
        rec = r
        phase = .warming
        if app.demo != nil {                                        // 截图、UI 测试没有话筒：装作听见一句
            r.fake(text: [DemoTrans.spoken("zh-CN")], seconds: 3)
            phase = .listening
            return
        }
        Task {
            await r.start(languageID: "zh-CN", also: "en-US", t: app.lang)
            guard self.rec === r else { r.cancel(); return }
            switch r.phase {
            case .recording:
                if self.held { self.phase = .listening } else { self.drop(); app.show(app.lang.t("trans.micHint"), seconds: 3) }
            case .denied:
                self.drop()
                app.show(app.lang.t("voice.denied"), action: app.lang.t("voice.openSettings"), seconds: 6) {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }
            case .failed(let why):
                self.drop()
                app.show(app.lang.f("voice.failed", why))
            default:
                self.drop()
            }
        }
    }

    func release(_ app: AppModel, _ done: @escaping @MainActor (String) -> Void) {
        held = false
        guard phase == .listening, let r = rec else { return }      // 话筒还没热好就松了：press 里那一段自己收
        if app.demo != nil {
            let s = r.text
            rec = nil
            phase = .off
            done(s)
            return
        }
        guard Date().timeIntervalSince(since) > 0.5 else {
            drop()
            app.show(app.lang.t("trans.micHint"), seconds: 3)
            return
        }
        phase = .closing
        Task {
            let out = await r.finish()
            if let out { try? FileManager.default.removeItem(at: out.url) }      // 只要字，录音不留
            guard self.rec === r else { return }
            self.rec = nil
            self.phase = .off
            let s = (out?.text ?? "").trimmed
            if s.isEmpty { app.show(app.lang.t("trans.nothingHeard"), seconds: 3) } else { done(s) }
        }
    }

    /// 不要了（没按稳、页面关了）
    func drop() {
        held = false
        rec?.cancel()
        rec = nil
        phase = .off
    }
}
