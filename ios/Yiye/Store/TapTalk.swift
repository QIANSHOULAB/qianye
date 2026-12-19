import AVFoundation
import Observation
import YiyeKit

/// 426：聊天里点一下话筒就开始听；他说完、停 3 秒没有新字，自己收、自己发。
/// 听：手机本机一边录一边出字（VoiceRecorder，跟「录一段」同一套）；「说完了」按字算（TapTalkClock），不按音量。
/// 认：录音转成 16k 单声道 wav 寄给大管家认（准），它几秒没回、不在线，就用手机自己认的字发，不卡住。
/// 按住说照旧：按住、松手，字放进输入框，看一眼再发（TalkMic 里分点和按）。
@MainActor @Observable
final class TapTalk {
    static let shared = TapTalk()

    enum Phase: Equatable { case idle, listening, finishing }
    private(set) var phase: Phase = .idle
    var listening: Bool { phase == .listening }
    var busy: Bool { phase != .idle }

    @ObservationIgnored private var rec: VoiceRecorder?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var deliver: ((String) -> Void)?
    /// 485：这一回发语音条（不转字）
    @ObservationIgnored private var clip: ((VoiceClip485) -> Void)?
    private init() {}

    /// 485：点一下发语音条：同一套「停 3 秒自己收」，发的是录音
    func tap(clip: @escaping (VoiceClip485) -> Void) {
        if phase == .idle { self.clip = clip }
        tap(send: { _ in })
    }

    /// 点一下：没在听就开始听；在听就马上收、照样发
    func tap(send: @escaping (String) -> Void) {
        switch phase {
        case .idle: begin(send)
        case .listening: if rec?.phase != .preparing { Task { await end() } }     // 485：话筒还没开起来，这一下不算，别把话扔了
        case .finishing: break
        }
    }

    /// 截图用：摆一个正在听的样子
    func fake() { phase = .listening }

    /// 离开聊天页：不听了，不发
    func abandon() {
        guard phase == .listening else { return }
        watcher?.cancel(); watcher = nil
        rec?.cancel(); rec = nil
        deliver = nil; clip = nil
        phase = .idle
    }

    private func begin(_ send: @escaping (String) -> Void) {
        let app = AppModel.shared
        let s = ShutongModel.shared
        guard !s.recording, !s.hearing, !VoiceBar.shared.recording else { clip = nil; return }
        if ShutongTalker.shared.on || app.companion.holdsButler { app.show(app.lang.t("shutong.micBusy")); clip = nil; return }
        VoiceBar.shared.stop()
        AutoRead.shared.stop()                                   // 425：正在念的先停，别被话筒听进去
        phase = .listening
        deliver = send
        let r = VoiceRecorder()
        rec = r
        Task {
            await r.start(languageID: app.settings.voiceLang, t: app.lang)
            guard self.rec === r, self.phase == .listening else { r.cancel(); return }
            switch r.phase {
            case .recording:
                self.watch(r)
            case .denied:
                self.reset(r); app.show(app.lang.t("shutong.micDenied"))
            case .failed(let why):
                self.reset(r); app.show(app.lang.f("shutong.micFailed", why))
            default:
                self.reset(r)
            }
        }
    }

    private func reset(_ r: VoiceRecorder) {
        r.cancel()
        if rec === r { rec = nil }
        deliver = nil; clip = nil
        phase = .idle
    }

    /// 每 0.25 秒看一眼认出来的字
    private func watch(_ r: VoiceRecorder) {
        watcher?.cancel()
        watcher = Task { [weak self] in
            var clock = TapTalkClock(at: Date.timeIntervalSinceReferenceDate)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, !Task.isCancelled, self.rec === r, self.phase == .listening else { return }
                switch clock.tick(text: r.text, now: Date.timeIntervalSinceReferenceDate) {
                case .keep: continue
                case .spoke, .tooLong: await self.end(); return
                case .nothing:
                    if self.clip != nil, r.note != nil { await self.end(); return }      // 485：手机认不了字时别把录音扔了
                    self.reset(r)
                    AppModel.shared.show(AppModel.shared.lang.t("shutong.notHeard"))
                    return
                }
            }
        }
    }

    /// 收：停话筒、定稿、转 wav、寄给大管家认（认不回来就用手机认的）、发
    private func end() async {
        guard phase == .listening, let r = rec, let send = deliver else { return }
        phase = .finishing
        watcher?.cancel(); watcher = nil
        let out = await r.finish()
        let voice = clip
        rec = nil; deliver = nil; clip = nil
        defer { phase = .idle }
        if let voice {                                                      // 485：录音原样发
            guard let out, out.seconds >= VoiceBar.shortest, let c = VoiceBar.keep(out.url, secs: out.seconds) else {
                if let out { try? FileManager.default.removeItem(at: out.url) }
                AppModel.shared.show(AppModel.shared.lang.t("voice.tooShort"))
                return
            }
            voice(c)
            return
        }
        let phone = (out?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let out, !phone.isEmpty else {
            if let out { try? FileManager.default.removeItem(at: out.url) }
            AppModel.shared.show(AppModel.shared.lang.t("shutong.notHeard"))
            return
        }
        let wav = await Task.detached { WavMaker.wav16k(from: out.url) }.value
        try? FileManager.default.removeItem(at: out.url)
        if let wav {
            ShutongModel.shared.hearThen(wav, fallback: phone, deliver: send)
        } else {
            send(phone)
        }
    }
}

/// 录好的 m4a 转成大管家认字要的格式：16k、单声道、16 位的 wav
enum WavMaker {
    static func wav16k(from url: URL) -> Data? {
        guard let input = try? AVAudioFile(forReading: url),
              let outFmt = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
              let conv = AVAudioConverter(from: input.processingFormat, to: outFmt),
              let inBuf = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 8192) else { return nil }
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("talk-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: outURL) }
        do {
            let out = try AVAudioFile(forWriting: outURL, settings: outFmt.settings, commonFormat: .pcmFormatInt16, interleaved: true)
            let ratio = 16_000 / input.processingFormat.sampleRate
            while input.framePosition < input.length {
                try input.read(into: inBuf, frameCount: 8192)
                if inBuf.frameLength == 0 { break }
                guard let outBuf = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: AVAudioFrameCount(Double(inBuf.frameLength) * ratio) + 64) else { return nil }
                var fed = false
                var err: NSError?
                let st = conv.convert(to: outBuf, error: &err) { _, status in
                    if fed { status.pointee = .noDataNow; return nil }
                    fed = true
                    status.pointee = .haveData
                    return inBuf
                }
                if st == .error { return nil }
                try out.write(from: outBuf)
            }
        } catch {
            return nil
        }
        guard let d = try? Data(contentsOf: outURL), d.count > 1000 else { return nil }
        return d
    }
}
