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
}
