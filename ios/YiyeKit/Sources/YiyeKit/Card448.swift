import Foundation

// 448 答题卡（接口 v3.41，ios/docs/大管家接口.md）：大管家寄一道拍板题，他在 ONE 里点一下。
// 这里是不碰界面的账：卡怎么认、原地换、撤卡、点了以后算没送到。动存储、寄信在 app 的 Store/CardDesk.swift。
public struct CardOption: Codable, Equatable, Sendable {
    public var key: String
    public var label: String
    public var note: String?

    public init(key: String, label: String, note: String? = nil) {
        self.key = key; self.label = label; self.note = note
    }
}

public struct CardEntry: Codable, Equatable, Sendable, Identifiable {
    /// 卡的号（重寄、改字再寄都是它）
    public var card: String
    public var title: String
    public var text: String
    public var options: [CardOption]
    public var from: String
    /// 发出的时间（ISO）
    public var at: String?
    /// 他点的那个 key（空 = 还没答）
    public var picked: String
    public var pickedAt: String?
    /// 大管家回话了才算送到
    public var delivered: Bool
    /// 487：他在卡底下回的话让大管家把这张卡了结了（可能一个选项都没点）
    public var closed: Bool?
    /// 大管家收到他点的那一下是几点
    public var gotAt: String?

    public var id: String { card }
    public var answered: Bool { !picked.isEmpty || closed == true }
    public var pickedLabel: String { options.first { $0.key == picked }?.label ?? "" }
}

public struct CardBook: Codable, Equatable, Sendable {
    public static let kind = "card"
    public static let doneKind = "card-done"

    public enum Step: Equatable, Sendable {
        /// 新来一张（要弹那一句）
        case new
        case updated
        case removed
        case ignored
    }

    public var items: [String: CardEntry] = [:]
    /// 撤过的卡 → 撤的时间：撤了以后才到的旧信不让它复活
    public var gone: [String: String] = [:]

    public init() {}

    public static func load(_ data: Data?) -> CardBook {
        guard let data, let b = try? JSONDecoder().decode(CardBook.self, from: data) else { return CardBook() }
        return b
    }

    public func data() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }

    public static func isCardLetter(_ kind: String) -> Bool { kind == CardBook.kind || kind == doneKind }

    private static func older(_ a: String?, than b: String?) -> Bool {
        guard let x = a.flatMap({ ISOTime.date($0) }), let y = b.flatMap({ ISOTime.date($0) }) else { return false }
        return x < y
    }

    /// replied = 他在这张卡底下回过话
    public mutating func receive(_ d: ButlerDelivery, replied: Bool = false) -> Step {
        let id = (d.card ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return .ignored }
        if d.kind == CardBook.doneKind {
            gone[id] = d.at ?? ISOTime.string(Date())
            guard var e = items[id] else { return .ignored }
            let key = d.key ?? ""
            if key.isEmpty {
                if e.answered || replied {                     // 487：他回过话的，撤卡 = 了结，进「答过的」
                    close(card: id, key: nil, at: d.at)
                    return .updated
                }
                items[id] = nil                                // 没答就撤了：直接收走
                return .removed
            }
            e.picked = key                                     // 他在别处答过了：进「答过的」
            e.delivered = true
            e.pickedAt = e.pickedAt ?? d.at
            items[id] = e
            return .updated
        }
        if let g = gone[id], !CardBook.older(g, than: d.at) { return .ignored }
        guard let options = d.options, !options.isEmpty, let title = d.title, !title.isEmpty else { return .ignored }
        if var e = items[id] {
            if e.answered || CardBook.older(d.at, than: e.at) { return .ignored }
            e.title = title; e.text = d.text; e.options = options; e.from = d.from ?? ""; e.at = d.at
            items[id] = e
            return .updated
        }
        gone[id] = nil
        items[id] = CardEntry(card: id, title: title, text: d.text, options: options, from: d.from ?? "", at: d.at,
                              picked: "", pickedAt: nil, delivered: false)
        return .new
    }

    /// 他点了一个。点过的不能改
    public mutating func pick(card: String, key: String, at: String) -> Bool {
        guard var e = items[card], !e.answered, e.options.contains(where: { $0.key == key }) else { return false }
        e.picked = key
        e.pickedAt = at
        e.delivered = false
        items[card] = e
        return true
    }

    /// 大管家回了一句（不管说的什么）
    public mutating func confirmed(card: String, at: String? = nil) {
        guard items[card] != nil else { return }
        items[card]?.delivered = true
        items[card]?.gotAt = at
    }

    /// 487：reply-done 带 closed: true（或撤卡时他回过话）。key 有值且是这张卡的选项，就照点了它显示
    public mutating func close(card: String, key: String?, at: String?) {
        guard var e = items[card] else { return }
        let k = key ?? ""
        if e.picked.isEmpty, e.options.contains(where: { $0.key == k }) { e.picked = k }
        e.closed = true
        e.delivered = true
        e.pickedAt = e.pickedAt ?? at ?? ISOTime.string(Date())
        items[card] = e
    }

    private static func time(_ s: String?) -> Date { s.flatMap { ISOTime.date($0) } ?? Date.distantPast }

    /// 还没答的，新的在上
    public var open: [CardEntry] {
        items.values.filter { !$0.answered }.sorted { (CardBook.time($0.at), $0.card) > (CardBook.time($1.at), $1.card) }
    }

    /// 答过的，新答的在上
    public var answered: [CardEntry] {
        items.values.filter { $0.answered }.sorted { (CardBook.time($0.pickedAt), $0.card) > (CardBook.time($1.pickedAt), $1.card) }
    }

    /// 点了还没送到的
    public var pending: [CardEntry] { answered.filter { !$0.delivered } }
}

extension ButlerRequest {
    /// 448：卡收到了（回执）：note 是那封信的 id
    public static func cardOK(id: String, of letter: String, at: String, app: String) -> ButlerRequest {
        ButlerRequest(id: id, note: letter, kind: .text, text: "", images: nil, unsure: nil, ask: "card-ok", at: at, app: app)
    }

    /// 448：他选了：note 是卡的号，text 是选项的 key
    public static func cardAnswer(id: String, card: String, key: String, at: String, app: String) -> ButlerRequest {
        ButlerRequest(id: id, note: card, kind: .text, text: key, images: nil, unsure: nil, ask: "card-answer", at: at, app: app)
    }
}
