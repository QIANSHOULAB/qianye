import AVFoundation

/// 291：全 App 说话、录音的音频会话选项只在这儿配。
/// 有耳机（蓝牙、有线）走耳机，没有才走喇叭：`.defaultToSpeaker` 只管「没耳机时走喇叭不走听筒」，
/// 蓝牙三个选项保证耳机一直在可选线路里；戴蓝牙耳机用它的麦（iOS 26 AirPods 高音质收音，不支持退 HFP）。
/// 不许 overrideOutputAudioPort(.speaker) 强行外放。中途戴上、摘下由系统换线，不重开会话。
enum AudioRoute {
    static func options(mix: Bool = false) -> AVAudioSession.CategoryOptions {
        var o: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP, .bluetoothHighQualityRecording]
        if mix { o.insert(.mixWithOthers) }
        return o
    }

    /// 922：听力放录音用的会话。慢：真机上接着蓝牙耳机，开一回几百毫秒到一秒，只许在 Ear.queue 上叫（以前在主线程上，点一下播放整个界面就僵住）
    static func listen() throws {
        if pretend > 0 { Thread.sleep(forTimeInterval: pretend) }
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playback, mode: .spokenAudio)
        try s.setActive(true)
    }

    /// 模拟器开会话快得没感觉：界面测试里用环境变量 YIYE_SLOW922（秒）装成真机那么慢
    private static let pretend: Double = {
        guard UserDefaults.standard.bool(forKey: "YiyeDemo"), let s = ProcessInfo.processInfo.environment["YIYE_SLOW922"] else { return 0 }
        return Double(s) ?? 0
    }()
}
