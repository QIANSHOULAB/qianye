import Foundation

// 485 语音条：录音原样寄给大管家，不先转字。接口见 ios/docs/大管家接口.md「v3.45」，大管家那头是 486。

/// 聊天里「他」那一行带的语音条
public struct VoiceClip485: Codable, Equatable, Sendable {
    /// 手机上的录音文件名（voice/ 下）
    public var file: String
    public var secs: Double
    /// 大管家回的「听成了什么」、谁听的
    public var heard: String?
    public var ears: String?

    public init(file: String, secs: Double, heard: String? = nil, ears: String? = nil) {
        self.file = file; self.secs = secs; self.heard = heard; self.ears = ears
    }

    /// 带给大脑的前几句、传话里用它代这条语音
    public var words: String {
        let h = (heard ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return h.isEmpty ? "（语音条）" : h
    }

    public var label: String { "\(max(1, Int(secs.rounded())))″" }
}

/// 回信里的 `heard`
public struct VoiceHeard485: Codable, Equatable, Sendable {
    public var verbatim: String
    public var tone: String?
    /// gemini / claude / sensevoice
    public var ears: String?

    public init(verbatim: String, tone: String? = nil, ears: String? = nil) {
        self.verbatim = verbatim; self.tone = tone; self.ears = ears
    }
}

public enum Voice485 {
    /// 老大管家对空字的合伙人、群消息回的那一句
    static let oldSays = "没听见说什么"

    /// 这封回信说明大管家还不认语音条吗。小书童（老的照样回 ok，只是没有 heard）：okMeansOld = true
    public static func deaf(_ r: ButlerResult, okMeansOld: Bool) -> Bool {
        guard r.heardVoice == nil else { return false }
        if r.ok { return okMeansOld }
        return (r.error ?? "").contains(oldSays)
    }

    /// 录音在信里的路径。window：shutong / bot / group
    public static func path(_ window: String, id: String) -> String { "附件/\(window)-\(id.prefix(8)).m4a" }
}

extension ButlerRequest {
    /// 打字发的那封换成语音条：别的一个字不动
    public func voiced(audio: String, secs: Double) -> ButlerRequest {
        var r = self
        r.kind = .voice
        r.text = ""
        r.audio = audio
        r.secs = (secs * 10).rounded() / 10
        return r
    }
}
