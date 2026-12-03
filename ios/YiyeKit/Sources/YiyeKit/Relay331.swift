import Foundation

/// 331 合伙人之间传话（接口 v3.34）：他在哪个窗里叫当前这个合伙人办它办不了的事，它自己转给能办的（小书童或别的合伙人），
/// 结果回到他说话的那个窗。大管家回信里的 `relay` 那一块：
/// - 单聊回话（bot.relay）、小书童回话（shutong.relay）：to / toName 接的那个，from / fromName 转出的那个，ask 转的那件事，
///   say 接的那个说的话，state = going（交出去了，办完再说）/ done / cant（它也办不了）
/// - 后来才办完的（掌机卸完游戏）：kind=bot 的信带 relay {by, byName, from, fromName, ask, state}，信进转出的那个窗
public struct BotRelay: Codable, Equatable, Sendable {
    public var to: String?
    public var toName: String?
    public var from: String?
    public var fromName: String?
    public var ask: String?
    public var say: String?
    public var state: String?
    /// 后来那封：谁办的
    public var by: String?
    public var byName: String?

    public init(to: String? = nil, toName: String? = nil, from: String? = nil, fromName: String? = nil, ask: String? = nil,
                say: String? = nil, state: String? = nil, by: String? = nil, byName: String? = nil) {
        self.to = to; self.toName = toName; self.from = from; self.fromName = fromName; self.ask = ask; self.say = say
        self.state = state; self.by = by; self.byName = byName
    }

    /// 办这件事的那个（回话里是 to，后来那封是 by）
    public var doer: String { (by ?? to ?? "").trimmingCharacters(in: .whitespaces) }
    public var doerName: String { (byName ?? toName ?? "").trimmingCharacters(in: .whitespaces) }
    public var cant: Bool { state == "cant" }
}

/// 小条的种类（BotLine.relay）：转给 X / 转给 X · 它也办不了 / X 办好了 / 从 X 转来 / 回给 X
public enum RelayStrip: String, Sendable {
    case to, toCant = "to-cant", done, from, back

    public var symbol: String {
        switch self {
        case .to, .toCant: return "arrow.turn.up.right"
        case .done: return "checkmark.circle"
        case .from: return "arrow.turn.down.right"
        case .back: return "arrow.uturn.backward"
        }
    }
}

public enum Relay331 {
    /// 回话里带的转话 → 原来那个窗里接在回话后面的：一条「转给 X」，再一句 X 说的（X 说空话就只留小条）
    public static func origin(_ r: BotRelay, rid: String?, at: Date = Date()) -> [BotLine] {
        let doer = r.doer, name = r.doerName
        guard !doer.isEmpty else { return [] }
        var out = [BotLine(who: "", text: name, at: at, rid: rid, relay: (r.cant ? RelayStrip.toCant : .to).rawValue)]
        let say = (r.say ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !say.isEmpty { out.append(BotLine(who: doer, text: say, at: at.addingTimeInterval(0.001), rid: rid)) }
        return out
    }

    /// 接的那个自己窗里留的记录：一条「从 Y 转来」、他那句原话、它说的
    public static func copy(_ r: BotRelay, his: String, rid: String?, at: Date = Date()) -> [BotLine] {
        let doer = r.doer
        let from = (r.fromName ?? "").trimmingCharacters(in: .whitespaces)
        guard !doer.isEmpty else { return [] }
        var out = [BotLine(who: "", text: from, at: at, rid: rid, relay: RelayStrip.from.rawValue)]
        let he = his.trimmingCharacters(in: .whitespacesAndNewlines)
        if !he.isEmpty { out.append(BotLine(who: "he", text: he, at: at.addingTimeInterval(0.001), rid: rid, state: "answered")) }
        let say = (r.say ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !say.isEmpty { out.append(BotLine(who: doer, text: say, at: at.addingTimeInterval(0.002), rid: rid)) }
        return out
    }

    /// 后来才办完的那封（kind=bot 带 relay）→ 原来那个窗：「X 办好了」+ X 说的（这句带信的号，同一封寄两回不重复放）
    public static func later(_ d: ButlerDelivery) -> [BotLine]? {
        guard let r = d.relay, let win = d.bot, !win.isEmpty, let msg = d.msg, !msg.isEmpty, !r.doer.isEmpty else { return nil }
        let at = d.at.flatMap { ISOTime.date($0) } ?? Date()
        let strip = r.cant ? RelayStrip.toCant : .done
        return [BotLine(who: "", text: r.doerName, at: at, msg: "\(msg)-strip", relay: strip.rawValue),
                BotLine(who: r.doer, text: d.text, at: at.addingTimeInterval(0.001), msg: msg)]
    }

    /// 后来那封在办事那个自己窗里的记录：「回给 Y」+ 它说的
    public static func laterCopy(_ d: ButlerDelivery) -> [BotLine]? {
        guard let r = d.relay, let msg = d.msg, !msg.isEmpty, !r.doer.isEmpty else { return nil }
        let at = d.at.flatMap { ISOTime.date($0) } ?? Date()
        let from = (r.fromName ?? "").trimmingCharacters(in: .whitespaces)
        return [BotLine(who: "", text: from, at: at, msg: "\(msg)-copy-strip", relay: RelayStrip.back.rawValue),
                BotLine(who: r.doer, text: d.text, at: at.addingTimeInterval(0.001), msg: "\(msg)-copy")]
    }
}
