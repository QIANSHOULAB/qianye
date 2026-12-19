import AVFoundation
import Observation
import YiyeKit

/// 485 语音条：按住录、录音收在手机上、点一下播放；大管家还不认的记着，装好以后补寄。
/// 点一下说话（说完停 3 秒自己发）那一路还在 TapTalk 里，录好的文件也交到这儿收着。
@MainActor @Observable
final class VoiceBar: NSObject, AVAudioPlayerDelegate {
    static let shared = VoiceBar()

    /// 按住录着；手指滑上去了（松手就不发）
    private(set) var recording = false
    var cancelling = false
    /// 487：按的是哪个话筒（一页上不止一个时；聊天窗是空串）
    var owner = ""
    /// 正在放的那个文件名
    private(set) var playing: String?

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var startedAt = Date.distantPast
    /// 手指还按着（话筒授权的框回来时他可能早松手了）
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var player: AVAudioPlayer?

    static let longest: TimeInterval = 60
    static let shortest: TimeInterval = 0.8

    // ---------------------------------------------------------------- 文件
    static func url(_ file: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("voice", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(file)
    }

    /// 录好的临时文件收进来
    static func keep(_ tmp: URL, secs: TimeInterval) -> VoiceClip485? {
        let name = UUID().uuidString + ".m4a"
        do {
            try FileManager.default.moveItem(at: tmp, to: url(name))
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            return nil
        }
        return VoiceClip485(file: name, secs: min(secs, longest))
    }

    static func data(_ file: String) -> Data? { try? Data(contentsOf: url(file)) }

    static func drop(_ files: [String]) {
        for f in files { try? FileManager.default.removeItem(at: url(f)) }
    }

    // ---------------------------------------------------------------- 按住录
    func holdStart() {
        let app = AppModel.shared
        guard !recording, !TapTalk.shared.busy else { return }
        if ShutongTalker.shared.on || app.companion.holdsButler { app.show(app.lang.t("shutong.micBusy")); return }
        wanted = true
        cancelling = false
        stop()
        AutoRead.shared.stop()
        AVAudioApplication.requestRecordPermission { ok in
            Task { @MainActor in
                guard self.wanted else { return }
                guard ok else { app.show(app.lang.t("shutong.micDenied")); return }
                self.begin()
            }
        }
    }

    private func begin() {
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: AudioRoute.options())
            try s.setActive(true)
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let r = try AVAudioRecorder(url: tmp, settings: [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 16_000.0,
                                                             AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32_000])
            guard r.record(forDuration: VoiceBar.longest) else { throw CocoaError(.fileWriteUnknown) }
            recorder = r
            startedAt = Date()
            recording = true
        } catch {
            AppModel.shared.show(AppModel.shared.lang.f("shutong.micFailed", error.localizedDescription))
        }
    }

    /// 松手：够长、没滑掉就交出去
    func holdEnd(send: (VoiceClip485) -> Void) {
        wanted = false
        guard recording, let r = recorder else { return }
        let secs = Date().timeIntervalSince(startedAt)
        let url = r.url
        let dropped = cancelling
        r.stop()
        recorder = nil
        recording = false
        cancelling = false
        if !AudioPlayback.shared.playing { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        if dropped || secs < VoiceBar.shortest {
            try? FileManager.default.removeItem(at: url)
            if !dropped { AppModel.shared.show(AppModel.shared.lang.t("voice.tooShort")) }
            return
        }
        if let clip = VoiceBar.keep(url, secs: secs) { send(clip) }
    }

    /// 离开聊天页：录着的不要了，放着的停下
    func abandon() {
        wanted = false
        if recording {
            cancelling = true
            holdEnd { _ in }
        }
        stop()
    }

    // ---------------------------------------------------------------- 播放
    func toggle(_ file: String) {
        if playing == file { stop(); return }
        stop()
        AutoRead.shared.stop()
        do {
            let s = AVAudioSession.sharedInstance()
            if !AudioPlayback.shared.playing { try s.setCategory(.playback, mode: .default, options: [.duckOthers]) }
            try s.setActive(true)
            let p = try AVAudioPlayer(contentsOf: VoiceBar.url(file))
            p.delegate = self
            guard p.play() else { return }
            player = p
            playing = file
        } catch {
            AppModel.shared.show(AppModel.shared.lang.t("voice.gone"))
        }
    }

    func stop() {
        guard player != nil else { return }
        player?.stop()
        player = nil
        playing = nil
        if !AudioPlayback.shared.playing { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }

    // ---------------------------------------------------------------- 补寄
    private static let triedKey = "yiye.voiceDeafAt"

    /// 打开 App 时：有「大管家还不会听」的语音条，隔够一个钟头再寄一回；听到新大管家回了 heard 就马上寄
    func resendDeaf(now: Bool = false) {
        guard AppModel.shared.demo == nil else { return }
        let last = UserDefaults.standard.double(forKey: VoiceBar.triedKey)
        guard now || Date().timeIntervalSince1970 - last > 3600 else { return }
        ShutongModel.shared.load()
        BotsModel.shared.load()
        guard ShutongModel.shared.hasDeaf || BotsModel.shared.hasDeaf else { return }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: VoiceBar.triedKey)
        ShutongModel.shared.resendDeaf()
        BotsModel.shared.resendDeaf()
    }
}
