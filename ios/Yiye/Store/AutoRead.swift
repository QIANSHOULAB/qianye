import AVFoundation
import MediaPlayer
import Observation
import UIKit
import YiyeKit

/// 425：聊天里回了字就用晓晓念出来，锁屏也念。
/// 嗓子：手机直接连微软的念书服务（跟随 App 带的固定录音一个嗓子，+5%），连不上就退苹果自带的中文嗓子，这回念完了事。
/// 开关：聊天页顶上的小喇叭，所有聊天页共用这一个（默认开）。
/// 只念「新回来的」：回答到的那一下才来叫它，打开聊天页翻出来的老记录不念。
@MainActor @Observable
final class AutoRead {
    static let shared = AutoRead()

    /// 开着没有（所有聊天页共用）
    var on: Bool {
        didSet {
            UserDefaults.standard.set(on, forKey: "yiye.autoRead425")
            gate.on = on
            if !on { stop() }
        }
    }
    /// 正在念（喇叭上画声波用）
    private(set) var speaking = false
    /// 截图、界面测试：不真出声，只记下「本来要念什么」
    @ObservationIgnored var mute = false
    @ObservationIgnored private(set) var lastText = ""
    /// 这回念的嗓子：ms 微软晓晓 / apple 苹果 / ""
    @ObservationIgnored private(set) var lastVoice = ""

    @ObservationIgnored private var gate: AutoReadGate
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var synth: AVSpeechSynthesizer?
    @ObservationIgnored private let hands = Hands()
    @ObservationIgnored private var bgTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var touchedSession = false
    @ObservationIgnored private var commandsSet = false

    private init() {
        let v = UserDefaults.standard.object(forKey: "yiye.autoRead425") as? Bool ?? true
        on = v
        gate = AutoReadGate(on: v)
        hands.finished = { [weak self] who in self?.finishedByItself(who) }
    }

    // ---------------------------------------------------------------- 进出口
    /// 回答到了：id 是这条回答的编号（同一条寄两回不念第二次）
    func hear(id: String?, _ text: String) {
        guard let say = gate.take(id: id, text: text) else { return }
        lastText = say
        guard !mute else { return }
        stop()
        generation += 1
        let gen = generation
        beginBackground()
        job = Task { [weak self] in
            guard let self else { return }
            let data = await self.fetch(say)
            guard !Task.isCancelled, gen == self.generation else { return }
            if let data, self.play(data) {
                self.lastVoice = "ms"
            } else {
                self.lastVoice = "apple"
                self.speakApple(say)
            }
        }
    }

    /// 他又发了一句、关了开关、或者锁屏上点了停：马上停
    func stop() {
        generation += 1
        job?.cancel(); job = nil
        player?.stop(); player = nil
        synth?.stopSpeaking(at: .immediate); synth = nil
        cleanup()
    }

    // ---------------------------------------------------------------- 微软晓晓
    private func fetch(_ text: String) async -> Data? {
        var req = URLRequest(url: EdgeTTS.url())
        req.httpShouldHandleCookies = false
        req.timeoutInterval = 8
        for (k, v) in EdgeTTS.headers { req.setValue(v, forHTTPHeaderField: k) }
        let ws = URLSession.shared.webSocketTask(with: req)
        ws.resume()
        let killer = Task { try? await Task.sleep(nanoseconds: 15_000_000_000); ws.cancel(with: .goingAway, reason: nil) }
        defer { killer.cancel(); ws.cancel(with: .goingAway, reason: nil) }
        do {
            let ts = EdgeTTS.timestamp()
            try await ws.send(.string(EdgeTTS.configMessage(timestamp: ts)))
            try await ws.send(.string(EdgeTTS.ssmlMessage(text: text, timestamp: ts)))
            var audio = Data()
            while true {
                switch try await ws.receive() {
                case .data(let d):
                    if let a = EdgeTTS.audio(in: d) { audio.append(a) }
                case .string(let s):
                    if s.contains("Path:turn.end") { return audio.count > 2000 ? audio : nil }
                @unknown default: break
                }
            }
        } catch {
            return nil
        }
    }

    private func play(_ data: Data) -> Bool {
        guard let p = try? AVAudioPlayer(data: data) else { return false }
        prepareSession()
        p.delegate = hands
        p.volume = 1
        guard p.play() else { return false }
        player = p
        speaking = true
        nowPlaying(on: true)
        return true
    }

    // ---------------------------------------------------------------- 苹果的嗓子（微软没连上时）
    private func speakApple(_ text: String) {
        let u = AVSpeechUtterance(string: text)
        u.voice = PhoneVoice.bestVoice("zh-CN")
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        let s = AVSpeechSynthesizer()
        s.delegate = hands
        prepareSession()
        synth = s
        speaking = true
        nowPlaying(on: true)
        s.speak(u)
    }

    // ---------------------------------------------------------------- 会话、锁屏、后台
    /// 静音键拨着也念（.playback）；别的 App 在放歌就压低（念完还回去）；通话、陪玩开着耳朵时照它的会话，不动
    private func prepareSession() {
        let s = AVAudioSession.sharedInstance()
        if s.category == .playAndRecord { return }
        try? s.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? s.setActive(true)
        touchedSession = true
    }

    private func nowPlaying(on: Bool) {
        let c = MPRemoteCommandCenter.shared()
        if on {
            if !commandsSet {
                commandsSet = true
                for cmd in [c.stopCommand, c.pauseCommand, c.togglePlayPauseCommand] {
                    cmd.addTarget { [weak self] _ in
                        Task { @MainActor in self?.stop() }
                        return .success
                    }
                }
            }
            c.stopCommand.isEnabled = true; c.pauseCommand.isEnabled = true; c.togglePlayPauseCommand.isEnabled = true
            c.playCommand.isEnabled = false; c.nextTrackCommand.isEnabled = false; c.previousTrackCommand.isEnabled = false
            MPNowPlayingInfoCenter.default().nowPlayingInfo = [
                MPMediaItemPropertyTitle: AppModel.shared.lang.t("autoread.nowReading"),
                MPNowPlayingInfoPropertyPlaybackRate: 1.0,
            ]
        } else {
            c.stopCommand.isEnabled = false; c.pauseCommand.isEnabled = false; c.togglePlayPauseCommand.isEnabled = false
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
    }

    /// 取声音那几秒、念的时候：向系统要一段后台时间，念完就放掉，不一直占着
    private func beginBackground() {
        endBackground()
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "autoread") { [weak self] in
            Task { @MainActor in self?.stop() }
        }
    }

    private func endBackground() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    /// 老的那个被叫停以后才到的回调不算（新的已经在念了）
    private func finishedByItself(_ who: AnyObject) {
        guard who === player || who === synth else { return }
        player = nil; synth = nil
        cleanup()
    }

    private func cleanup() {
        speaking = false
        nowPlaying(on: false)
        endBackground()
        if touchedSession {
            touchedSession = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)   // 别的 App 的声音还回去
        }
    }

    // ---------------------------------------------------------------- 播放完的回调（只转给上面）
    private final class Hands: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        var finished: (@MainActor (AnyObject) -> Void)?
        func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { done(player) }
        func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { done(player) }
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { done(synthesizer) }
        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { done(synthesizer) }
        private func done(_ who: AnyObject) { Task { @MainActor [finished] in finished?(who) } }
    }
}
