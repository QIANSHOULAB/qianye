import Foundation

/// 336 本事本（接口 v3.36）：每个合伙人一本，记这行活怎么干、怎么干得让他满意（他这个人的事归记忆）。
/// 建了就有（大管家照人设起草第一版），每次接活先翻，挨了他说自己往里加一条经验；资料页能看、左滑删、点开改。
/// - 回信 `bot.skills`：line（这行活：……）、source（老合伙人第一版从哪几个文件来）、tidied（整理过：哪天合并了几条）、items
/// - 后来那封（kind=bot）带 `strip = "skill"`：一行小条（「记下了：…」「本事本整理过，合并了 N 条」），进它的窗；带 group 就进那个群
public struct BotSkill: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// 做法 / 标准 / 自查 / 经验（大管家那边的字，原样）
    public var kind: String
    public var date: String
    public var text: String
    /// 被后来的经验顶掉了（划掉，下回整理时去掉）
    public var struck: Bool?

    public var id: String { kind + "|" + text }

    public init(kind: String, date: String = "", text: String, struck: Bool? = nil) {
        self.kind = kind; self.date = date; self.text = text; self.struck = struck
    }
}

public struct BotSkills: Codable, Equatable, Hashable, Sendable {
    public var line: String?
    public var source: String?
    public var tidied: String?
    public var items: [BotSkill]

    public init(line: String? = nil, source: String? = nil, tidied: String? = nil, items: [BotSkill] = []) {
        self.line = line; self.source = source; self.tidied = tidied; self.items = items
    }
}

public enum Skill336 {
    public static let kinds = ["做法", "标准", "自查", "经验"]

    /// 类别的字（多语言的键）
    public static func kindKey(_ kind: String) -> String {
        switch kind {
        case "做法": return "skill.how"
        case "标准": return "skill.bar"
        case "自查": return "skill.check"
        default: return "skill.lesson"
        }
    }

    /// 资料页：按类排（做法、标准、自查、经验），同类照原来的先后
    public static func sorted(_ s: BotSkills?) -> [BotSkill] {
        let items = s?.items ?? []
        return kinds.flatMap { k in items.filter { $0.kind == k } } + items.filter { !kinds.contains($0.kind) }
    }

    /// 日期只留月-日（12-03）
    public static func shortDate(_ d: String) -> String {
        let p = d.split(separator: "-")
        return p.count == 3 ? "\(p[1])-\(p[2])" : d
    }

    /// 后来那封带 strip=skill：进哪个窗（群或它自己）、放一行小条
    public static func stripLine(_ d: ButlerDelivery) -> (window: String, line: BotLine)? {
        guard d.strip == "skill", let bot = d.bot, !bot.isEmpty, !d.text.isEmpty else { return nil }
        let win = d.group.flatMap { BotID.isGroup($0) ? $0 : nil } ?? bot
        let at = d.at.flatMap { ISOTime.date($0) } ?? Date()
        return (win, BotLine(who: "", text: d.text, at: at, msg: d.msg,
                             meet: GroupMeet(id: "skill", role: "strip", icon: "skill")))
    }
}
