import Foundation

// 403：翻译页第二轮，不碰界面的那一半：翻成哪种话、连拍的照片怎么排队、程序照片上那几把刀的小标签贴哪儿、中英两路听写听谁的。

// ================================================================ 翻成哪种话
/// 语言码（大脑回的 target、相机上选的）。auto = 让大脑自己看：中文翻英文，别的都翻中文
public enum TransTongue {
    public static let auto = "auto"
    /// 相机上能选的，车间里常用的放前面
    public static let choices = ["ja", "id", "ms", "hi", "th", "vi", "ta", "ko", "en", "zh-Hans"]

    private static let names: [String: (zh: String, en: String)] = [
        "ja": ("日语", "Japanese"), "id": ("印尼语", "Indonesian"), "ms": ("马来语", "Malay"), "hi": ("印地语", "Hindi"), "th": ("泰语", "Thai"),
        "vi": ("越南语", "Vietnamese"), "ta": ("泰米尔语", "Tamil"), "ko": ("韩语", "Korean"), "en": ("英语", "English"), "zh": ("中文", "Chinese"),
    ]

    /// en-US、en 是一种话；zh-Hans、zh-CN 也是。印尼语有的写成 in
    public static func base(_ code: String) -> String {
        let b = code.trimmed.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
        return b == "in" ? "id" : b
    }

    public static func same(_ a: String, _ b: String) -> Bool { base(a) == base(b) }

    /// 给他看的名字；不认识的码让系统去叫，系统也不认识就原样
    public static func name(_ code: String, zh: Bool) -> String {
        let b = base(code)
        if let n = names[b] { return zh ? n.zh : n.en }
        return Locale(identifier: zh ? "zh-Hans" : "en").localizedString(forLanguageCode: b) ?? code
    }

    /// 大脑回的 target 像不像一个语言码（「auto」、一句话都不算）
    public static func code(_ s: String) -> String? {
        let t = s.trimmed, b = base(t)
        guard t.lowercased() != auto, (2...3).contains(b.count), b.allSatisfy({ $0.isASCII && $0.isLetter }), t.count <= 12 else { return nil }
        return b == "zh" ? "zh-Hans" : t
    }
}

extension TransText {
    /// 照片没指定语言时翻成什么（只给手机自己的系统翻译用，大脑自己会看）：有一行正经外文就翻中文，通篇中文才翻英文
    public static func target(lines: [String]) -> String {
        var han = 0, other = 0
        for l in lines {
            if l.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }), target(for: l) == "en" { han += 1; continue }
            let words = l.split(whereSeparator: { !$0.isLetter }).filter { $0.count >= 3 }
            if words.count >= 2 || l.unicodeScalars.contains(where: { $0.value > 0x24F && $0.properties.isAlphabetic }) { other += 1 }
        }
        return han > 0 && other == 0 ? "en" : "zh-Hans"
    }
}

// ================================================================ 连拍排队
/// 这一轮拍的照片：按拍的先后，同时只翻一张
public struct TransQueue: Equatable, Sendable {
    public enum Mark: String, Equatable, Sendable { case waiting, running, done, failed }

    public struct Item: Equatable, Sendable, Identifiable {
        public let id: UUID
        public internal(set) var mark: Mark
        /// 切出去太久、线断了，回来接着翻过几回
        var resumed = 0
    }

    /// 先拍的在前
    public private(set) var items: [Item] = []
    /// 断了最多自己接几回
    static let patience = 3

    public init() {}

    public func mark(_ id: UUID) -> Mark? { items.first { $0.id == id }?.mark }
    public var running: UUID? { items.first { $0.mark == .running }?.id }
    /// 都有结果了（成的、没成的都算）
    public var idle: Bool { !items.contains { $0.mark == .waiting || $0.mark == .running } }

    public mutating func add(_ id: UUID) {
        guard mark(id) == nil else { return }
        items.append(Item(id: id, mark: .waiting))
    }

    /// 手上空着就拿最早拍的那张开始翻；正翻着一张、没有等着的：nil
    public mutating func start() -> UUID? {
        guard running == nil, let k = items.firstIndex(where: { $0.mark == .waiting }) else { return nil }
        items[k].mark = .running
        return items[k].id
    }

    public mutating func finish(_ id: UUID, ok: Bool) { set(id, from: .running, to: ok ? .done : .failed) }

    /// 他点了「再翻一次」
    public mutating func again(_ id: UUID) {
        guard let k = items.firstIndex(where: { $0.id == id }), items[k].mark == .failed || items[k].mark == .done else { return }
        items[k].mark = .waiting
        items[k].resumed = 0
    }

    /// 切到别的 app 时线断了：放回去等着，回来自己接着翻。接了几回还断：算没翻成，回 false
    public mutating func resume(_ id: UUID) -> Bool {
        guard let k = items.firstIndex(where: { $0.id == id && $0.mark == .running }), items[k].resumed < TransQueue.patience else { return false }
        items[k].mark = .waiting
        items[k].resumed += 1
        return true
    }

    /// 删掉一张；排着队的删了就不翻
    public mutating func remove(_ id: UUID) { items.removeAll { $0.id == id } }

    /// 前面还有几张（正翻的也算）；没在排队：nil
    public func ahead(_ id: UUID) -> Int? {
        guard let k = items.firstIndex(where: { $0.id == id && $0.mark == .waiting }) else { return nil }
        return items[..<k].filter { $0.mark == .waiting }.count + (running == nil ? 0 : 1)
    }

    private mutating func set(_ id: UUID, from: Mark, to: Mark) {
        guard let k = items.firstIndex(where: { $0.id == id && $0.mark == from }) else { return }
        items[k].mark = to
    }
}

// ================================================================ 程序照片：换刀那行旁边贴一个小标签
extension TransReply {
    /// 只给刀（403 起程序照片、刀具单都这样）：各行是小标签，不是整行译文。老的（0.7.74 翻的）一行不落都有，照原样盖
    public var tagged: Bool { !cnc.isEmpty && blocks.count <= cnc.count }

    /// 整页译文：大脑只回要翻的那几行，别的照原文补进去，从上到下。没有一行一行的：就是那一整段
    public func page(_ lines: [TransLine]) -> String {
        guard !tagged, !blocks.isEmpty, !lines.isEmpty else { return text }
        // 420 机床画面：没翻的行是状态栏的编号、计数，不进译文（喇叭、复制都不带）
        let out = lines.compactMap { line($0.i)?.zh ?? (isScreen ? nil : $0.text) }.joined(separator: "\n")
        return out.isEmpty ? text : out
    }

    /// 这一行说的是哪把刀：小标签跟刀一个顺序；对不上数的按刀号找
    public func tool(line i: Int, text: String) -> TransTool? {
        if let k = blocks.firstIndex(where: { $0.i == i }), blocks.count == cnc.count { return cnc[k] }
        return cnc.first { $0.mentioned(in: text) }
    }
}

/// 贴在照片上的一个小标签：哪一行的、在哪儿（照片像素）、写什么、字多大
public struct TransTag: Equatable, Sendable, Identifiable {
    public var i: Int
    public var spot: TransSpot
    public var text: String
    public var size: Double
    public var id: Int { i }

    /// 点中了哪个标签（照片的 0–1）
    public static func hit(_ x: Double, _ y: Double, tags: [TransTag], width: Double, height: Double) -> Int? {
        tags.first { t in
            let p = t.spot.inside(x * width, y * height), slack = max(t.spot.h * 0.35, width * 0.012)
            return p.u > -slack && p.u < t.spot.w + slack && p.v > -slack && p.v < t.spot.h + slack
        }?.i
    }

    /// 每个标签摆哪儿：这一排字的右边；右边放不下先缩一点，再不行挪到下面空一点的地方（下面是坐标，盖住也不要紧），
    /// 底下也是换刀行就贴着照片右边。字不小于图宽的 2.6%（手机上看得清），也不会高过两个标签的间距
    public static func place(width W: Double, height H: Double, lines: [TransLine], reply: TransReply, measure: (String, Double) -> Double) -> [TransTag] {
        let spots = lines.map { (i: $0.i, s: TransSpot($0, width: W, height: H)) }
        let mine = reply.blocks.compactMap { b in spots.first { $0.i == b.i }.map { (text: b.zh, i: b.i, s: $0.s) } }
        var pitch = Double.greatestFiniteMagnitude
        for a in mine { for b in mine where b.i != a.i { let v = abs(a.s.inside(b.s.x, b.s.y).v); if v > 1 { pitch = min(pitch, v) } } }
        return mine.map { m in
            let s = m.s
            var end = s.w
            for o in spots where o.i != m.i {                                    // 表格里一格是一行：要排到这一排最右边
                let p = s.inside(o.s.x, o.s.y)
                if min(p.v + o.s.h, s.h) - max(p.v, 0) > min(s.h, o.s.h) * 0.5, p.u > 0 { end = max(end, p.u + o.s.w) }
            }
            let h = max(s.h * 1.1, min(W * 0.042, pitch * 0.9)), gap = s.h * 0.45
            let limit = end + TransTag.ahead(s, from: end, W, H) - h * 0.2
            func wide(_ k: Double) -> Double { measure(m.text, h * 0.62 * k) + h * 0.8 * k }
            func tag(_ u: Double, _ v: Double, _ k: Double) -> TransTag {
                let p = s.point(u, v)
                return TransTag(i: m.i, spot: TransSpot(x: p.x, y: p.y, w: wide(k), h: h * k, tilt: s.tilt), text: m.text, size: h * 0.62 * k)
            }
            for k in [1, 0.86, 0.74] where end + gap + wide(k) <= limit { return tag(end + gap, (s.h - h * k) / 2, k) }
            let k = 0.86, u = max(0, limit - wide(k)), under = s.h * 1.08
            let taken = mine.contains { o in
                guard o.i != m.i else { return false }
                let p = s.inside(o.s.x, o.s.y)
                return p.v > 0 && p.v < under + h * k
            }
            return tag(u, taken ? (s.h - h * k) / 2 : under, k)
        }
    }

    /// 从这一行往右走多远到照片的边
    private static func ahead(_ s: TransSpot, from u: Double, _ W: Double, _ H: Double) -> Double {
        let p = s.point(u, s.h / 2), dx = cos(s.tilt), dy = sin(s.tilt)
        var t = Double.greatestFiniteMagnitude
        if dx > 1e-6 { t = min(t, (W - p.x) / dx) } else if dx < -1e-6 { t = min(t, -p.x / dx) }
        if dy > 1e-6 { t = min(t, (H - p.y) / dy) } else if dy < -1e-6 { t = min(t, -p.y / dy) }
        return max(0, t)
    }
}

// ================================================================ 听写：中英两路一起听，听谁的
/// 一路听写听到的：哪种话、字、把握（0–1，没有报的是 nil）
public struct TransHeard: Equatable, Sendable {
    public var lang: String
    public var text: String
    public var sure: Double?
    public init(lang: String, text: String, sure: Double?) { self.lang = lang; self.text = text; self.sure = sure }

    /// 听谁的。纯英文：英文那路 0.88–0.98，中文那路 0.16–0.28；中文里夹英文词：两路都在 0.3–0.7，英文那路有时还高一点。
    /// 所以英文那路得高出一大截才算数，差不多的都给中文（夹的英文词中文那路也听得出）。403 拿 15 句合成的话量过，15 句都分对
    public static func pick(_ all: [TransHeard]) -> TransHeard? {
        let live = all.filter { !$0.text.trimmed.isEmpty }
        guard live.count > 1, let zh = live.first(where: { TransTongue.base($0.lang) == "zh" }),
              let en = live.first(where: { TransTongue.base($0.lang) == "en" }) else { return live.first }
        guard let b = en.sure else { return zh }
        guard let a = zh.sure else { return b >= 0.8 ? en : zh }
        return b > a + margin ? en : zh
    }

    static let margin = 0.35
}
