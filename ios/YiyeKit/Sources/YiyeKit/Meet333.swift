import Foundation

/// 333 群里开会（接口 v3.35）：他在群里丢一件小活，各人先各说各的看法、队长分活、各干各的、队长汇总问他满不满意。
/// 群里的一句（GroupSay.meet）带这一块：
/// - role = strip：会上的小条（bot 是空串，text 是整句：「这次 X 当队长」「换 X 当队长」「会停在这：……」），icon = chief / warn / stop
/// - chief（队长先说的看法）/ view（别人的看法）/ plan（队长分活，parts 是分工）/ report（交差，what 是那块）/ sum（队长汇总，parts 带进度）
/// 后来才办完的（掌机装好）：kind=bot 的送来多 `group`（群 id），bot 是办事的那个，带 relay；进那个群，不进它自己的窗
public struct MeetPart: Codable, Equatable, Hashable, Sendable {
    public var who: String
    public var name: String
    public var what: String
    /// todo / doing / done / going（交出去了，在办）/ cant
    public var state: String?

    public init(who: String, name: String, what: String, state: String? = nil) {
        self.who = who; self.name = name; self.what = what; self.state = state
    }
}

public struct GroupMeet: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var role: String
    public var icon: String?
    public var chief: String?
    public var what: String?
    public var state: String?
    public var parts: [MeetPart]?

    public init(id: String, role: String, icon: String? = nil, chief: String? = nil, what: String? = nil, state: String? = nil,
                parts: [MeetPart]? = nil) {
        self.id = id; self.role = role; self.icon = icon; self.chief = chief; self.what = what; self.state = state; self.parts = parts
    }
}

/// 名字后面那一小截
public enum MeetTag: Equatable, Sendable {
    /// 队长说的（看法、分活、汇总）
    case lead
    /// 交差：这块干什么
    case part(String)
}

public enum Meet333 {
    public static func isStrip(_ m: GroupMeet?) -> Bool { m?.role == "strip" }

    public static func tag(_ m: GroupMeet?, who: String) -> MeetTag? {
        guard let m, m.role != "strip" else { return nil }
        if m.role == "report" {
            let w = (m.what ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return w.isEmpty ? nil : .part(w)
        }
        if ["chief", "plan", "sum"].contains(m.role) || (m.chief != nil && m.chief == who) { return .lead }
        return nil
    }

    /// 小条前的图标
    public static func symbol(_ icon: String?) -> String {
        switch icon {
        case "chief": return "person.crop.circle.badge.checkmark"
        case "warn": return "exclamationmark.circle"
        case "stop": return "pause.circle"
        case "skill": return "book.closed"                    // 336 本事本记下一条
        default: return "person.2"
        }
    }

    /// 队长分活、汇总那句底下的分工（谁 · 干哪块 · 进度）
    public static func parts(_ m: GroupMeet?) -> [MeetPart] {
        guard let m, m.role == "plan" || m.role == "sum" else { return [] }
        return (m.parts ?? []).filter { !$0.who.isEmpty && !$0.what.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// 进度的图标：交差了 ✓、在办 时钟、没办成 ✕；还没干的不画
    public static func stateSymbol(_ s: String?) -> String? {
        switch s {
        case "done": return "checkmark.circle.fill"
        case "going", "doing": return "clock"
        case "cant": return "xmark.circle"
        default: return nil
        }
    }

    /// 后来那封（kind=bot 带 group）→ 进哪个群、放哪几行：带 relay 的「X 办好了」+ X 说的；不带的就那一句
    public static func groupLines(_ d: ButlerDelivery) -> (window: String, lines: [BotLine])? {
        guard let g = d.group, !g.isEmpty, BotID.isGroup(g), let msg = d.msg, !msg.isEmpty, let bot = d.bot, !bot.isEmpty else { return nil }
        if d.relay != nil, let lines = Relay331.later(d) { return (g, lines) }
        let at = d.at.flatMap { ISOTime.date($0) } ?? Date()
        return (g, [BotLine(who: bot, text: d.text, at: at, msg: msg)])
    }
}
