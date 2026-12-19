import Foundation

// 487 回话栏：汇报页每一条（待办、汇报、答题卡）底下发的话，一条一封（msg = true）；打字或语音条。接口见大管家接口 v3.46。
// 461 在正文里接着写的老路还在 ReplyBook.items（Reply461.swift），这里是另一本账 ReplyBook.msgs。
// 谁在用：app 的 Store/ReplyDesk.swift、UI/ReplyViews.swift。

public struct ReplyMsg: Codable, Equatable, Sendable, Identifiable {
    public var rid: String
    /// 挂在哪：便签 UUID / 卡号
    public var key: String
    /// todo / board / card
    public var src: String
    /// 大管家那边的 id（待办 id / 看板 id / 卡号）
    public var target: String
    public var title: String
    /// 打的字；语音条是空的
    public var text: String
    public var voice: VoiceClip485?
    /// 他发的时间（ISO）
    public var at: String
    public var delivered: Bool
    public var gotAt: String?
    /// 大管家办完回的那句
    public var done: String?
    public var doneAt: String?

    public var id: String { rid }

    public init(rid: String, key: String, src: String, target: String, title: String, text: String, voice: VoiceClip485? = nil, at: String) {
        self.rid = rid; self.key = key; self.src = src; self.target = target; self.title = title
        self.text = text; self.voice = voice; self.at = at; self.delivered = false
    }
}

extension ReplyBook {
    public mutating func add(_ m: ReplyMsg) { msgs = (msgs ?? []) + [m] }

    /// 这一条 / 这张卡底下的话，先发的在上
    public func messages(_ key: String) -> [ReplyMsg] { (msgs ?? []).filter { $0.key == key } }

    /// 还没收到回执的
    public var pendingMsgs: [ReplyMsg] { (msgs ?? []).filter { !$0.delivered } }

    /// 扔掉便签：它底下的话一起走。返回要删的录音文件
    public mutating func drop(key: String) -> [String] {
        let files = messages(key).compactMap { $0.voice?.file }
        msgs?.removeAll { $0.key == key }
        return files
    }
}

extension ButlerRequest {
    /// 487：回话栏的一条
    public static func reply(id: String, msg m: ReplyMsg, at: String, app: String) -> ButlerRequest {
        var r = reply(id: id, note: m.target, src: m.src, title: m.title, rid: m.rid, text: m.text, edited: false, at: at, app: app)
        r.msg = true
        if let v = m.voice { r = r.voiced(audio: Voice485.path("reply", id: m.rid), secs: v.secs) }
        return r
    }
}
