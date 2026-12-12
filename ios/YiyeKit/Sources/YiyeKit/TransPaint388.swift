import Foundation

// 388：中文画回照片原来那一行：这一行在哪儿、斜多少、底色字色是什么、往右往下还有多少空地、字多大、折不折行。
// 只算数，不画（画在 app 的 TransPainter），所以单测能跑。单位都是照片的像素，左上原点，y 往下。

/// 一行字在照片上占的那一条：左上角、宽、高、斜多少（弧度，顺时针为正）
public struct TransSpot: Equatable, Sendable {
    public var x: Double, y: Double, w: Double, h: Double
    public var tilt: Double

    public init(x: Double, y: Double, w: Double, h: Double, tilt: Double = 0) {
        self.x = x; self.y = y; self.w = w; self.h = h; self.tilt = tilt
    }

    /// 认出来的一行（平的框 + 斜多少 + 字真有多高）→ 斜着的那一条
    public init(_ l: TransLine, width: Double, height: Double) {
        let b = l.box.count == 4 ? l.box : [0, 0, 0, 0]
        let bx = b[0] * width, by = b[1] * height, bw = b[2] * width, bh = b[3] * height
        let a = l.tilt ?? 0
        guard abs(a) > 0.004, let t = l.tall, t > 0 else {
            self.init(x: bx, y: by, w: max(1, bw), h: max(1, bh))
            return
        }
        // 平的框是斜着那一条的外框：倒着算出左上角在哪儿（横着、倒着拍的也对）
        let h = t * height, s = sin(a), c = cos(a)
        let w = max(1, l.long.map { $0 * width } ?? (bw - h * abs(s)) / max(0.2, abs(c)))
        self.init(x: bx - min(0, w * c) - min(0, -h * s), y: by - min(0, w * s) - min(0, h * c), w: w, h: h, tilt: a)
    }

    /// 从底边中间往下走多远到照片的边
    func below(_ width: Double, _ height: Double) -> Double {
        let p = point(w / 2, h), dx = -sin(tilt), dy = cos(tilt)
        var t = Double.greatestFiniteMagnitude
        if dx > 1e-6 { t = min(t, (width - p.x) / dx) } else if dx < -1e-6 { t = min(t, -p.x / dx) }
        if dy > 1e-6 { t = min(t, (height - p.y) / dy) } else if dy < -1e-6 { t = min(t, -p.y / dy) }
        return max(0, t)
    }

    /// 这一条里的一点（沿着字往右 u、往下 v）在照片上的哪儿
    public func point(_ u: Double, _ v: Double) -> (x: Double, y: Double) {
        let s = sin(tilt), c = cos(tilt)
        return (x + u * c - v * s, y + u * s + v * c)
    }

    /// 照片上的一点换成这一条里的（u, v）
    public func inside(_ px: Double, _ py: Double) -> (u: Double, v: Double) {
        let s = sin(tilt), c = cos(tilt), dx = px - x, dy = py - y
        return (dx * c + dy * s, -dx * s + dy * c)
    }
}

/// 颜色，0–255
public struct TransRGB: Equatable, Sendable {
    public var r: Double, g: Double, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    public var luma: Double { 0.299 * r + 0.587 * g + 0.114 * b }
    public func far(_ o: TransRGB) -> Double { abs(r - o.r) * 0.35 + abs(g - o.g) * 0.45 + abs(b - o.b) * 0.2 }
}

/// 一张照片的像素（RGBA，一个像素 4 个字节，行紧挨着）
public struct TransPixels: Sendable {
    public let width: Int, height: Int
    public let bytes: [UInt8]
    public init(width: Int, height: Int, bytes: [UInt8]) { self.width = width; self.height = height; self.bytes = bytes }

    @inline(__always) public func at(_ x: Double, _ y: Double) -> TransRGB? {
        let i = Int(x.rounded(.down)), j = Int(y.rounded(.down))
        guard i >= 0, j >= 0, i < width, j < height else { return nil }
        let k = (j * width + i) * 4
        return TransRGB(Double(bytes[k]), Double(bytes[k + 1]), Double(bytes[k + 2]))
    }
}

/// 一行用什么颜色画：底（从左到右几段，照片上有光影，不是一个色）、字
public struct TransInk: Equatable, Sendable {
    public var ground: [TransRGB]
    public var ink: TransRGB

    public static let segments = 6
    /// 跟底差这么多才算字（或别的东西）
    static let apart = 26.0

    /// 一小块里占得最多的那种颜色（字只占一两成，占得最多的就是底）
    static func common(_ px: TransPixels, _ s: TransSpot, from a: Double, to b: Double) -> TransRGB? {
        var bins: [Int: (n: Double, r: Double, g: Double, b: Double)] = [:]
        let du = max(1, (b - a) / 40), dv = max(1, s.h / 24)
        var u = a
        while u < b {
            var v = -s.h * 0.08
            while v < s.h * 1.08 {
                let p = s.point(u, v)
                if let c = px.at(p.x, p.y) {
                    let key = Int(c.r / 20) * 10_000 + Int(c.g / 20) * 100 + Int(c.b / 20)
                    let o = bins[key] ?? (0, 0, 0, 0)
                    bins[key] = (o.n + 1, o.r + c.r, o.g + c.g, o.b + c.b)
                }
                v += dv
            }
            u += du
        }
        // 先按票数，一样多的按颜色号（同一张图每次画出来得一样）
        guard let top = bins.max(by: { ($0.value.n, -Double($0.key)) < ($1.value.n, -Double($1.key)) })?.value, top.n > 0 else { return nil }
        return TransRGB(top.r / top.n, top.g / top.n, top.b / top.n)
    }

    public static func sample(_ px: TransPixels, _ s: TransSpot) -> TransInk {
        let whole = common(px, s, from: 0, to: s.w) ?? TransRGB(255, 255, 255)
        var ground: [TransRGB] = []
        for k in 0..<segments {
            let a = s.w * Double(k) / Double(segments), b = s.w * Double(k + 1) / Double(segments)
            let c = common(px, s, from: a, to: b) ?? whole
            ground.append(c.far(whole) < 60 ? c : whole)            // 这一段差太多：踩着图案、边框了，照整行的底
        }
        // 字：离底最远的那一成
        var far: [(d: Double, c: TransRGB)] = []
        let du = max(1, s.w / 160), dv = max(1, s.h / 20)
        var u = 0.0
        while u < s.w {
            let g = ground[min(segments - 1, Int(u / max(1, s.w) * Double(segments)))]
            var v = s.h * 0.08
            while v < s.h * 0.92 {
                let p = s.point(u, v)
                if let c = px.at(p.x, p.y) { far.append((c.far(g), c)) }
                v += dv
            }
            u += du
        }
        far.sort { $0.d > $1.d }
        let n = max(1, far.count / 14)
        var sum = TransRGB(0, 0, 0), gone = 0.0, count = 0.0
        for f in far.prefix(n) {
            sum.r += f.c.r; sum.g += f.c.g; sum.b += f.c.b
            gone += f.d; count += 1
        }
        guard count > 0, gone / count > apart else {                // 没找着字的颜色：看底是深是浅，给黑的或白的
            return TransInk(ground: ground, ink: whole.luma < 128 ? TransRGB(245, 245, 245) : TransRGB(28, 28, 30))
        }
        var ink = TransRGB(sum.r / count, sum.g / count, sum.b / count)
        // 跟底分不开：往黑里、白里推一把，字得看得清
        let want = 110.0, gap = abs(ink.luma - whole.luma)
        if gap < want {
            let k = min(1, (want - gap) / want), to = ink.luma < whole.luma ? 0.0 : 255.0
            ink = TransRGB(ink.r + (to - ink.r) * k, ink.g + (to - ink.g) * k, ink.b + (to - ink.b) * k)
        }
        return TransInk(ground: ground, ink: ink)
    }

    /// 字右边还有多宽是空的（跟底一个色）：碰到别的东西、照片的边就停
    public static func clear(_ px: TransPixels, _ s: TransSpot, upTo limit: Double) -> Double {
        guard let g = common(px, s, from: max(0, s.w * 0.8), to: s.w) else { return s.w }
        let step = max(2, s.h / 6), dv = max(1, s.h / 14)
        var end = s.w, u = s.w + step * 0.5
        while u < limit {
            var n = 0, bad = 0
            var v = -s.h * 0.1
            while v < s.h * 1.1 {
                let p = s.point(u, v)
                guard let c = px.at(p.x, p.y) else { return max(s.w, end - s.h * 0.2) }
                n += 1
                if c.far(g) > apart { bad += 1 }
                v += dv
            }
            if n == 0 || Double(bad) > Double(n) * 0.1 { return max(s.w, end - s.h * 0.2) }
            end = u
            u += step
        }
        return max(s.w, min(end, limit))
    }

    /// 字底下还有多高是空的（折行用）：碰到表格线、图、别的字就停
    public static func clearBelow(_ px: TransPixels, _ s: TransSpot, upTo limit: Double) -> Double {
        guard limit > 0, let g = common(px, s, from: 0, to: s.w) else { return 0 }
        let step = max(1, s.h / 14), du = max(1, s.w / 80)
        var v = s.h * 1.04
        while v < s.h + limit {
            var n = 0, bad = 0
            var u = 0.0
            while u < s.w {
                let p = s.point(u, v)
                guard let c = px.at(p.x, p.y) else { return max(0, v - step - s.h) }
                n += 1
                if c.far(g) > apart { bad += 1 }
                u += du
            }
            if n == 0 || Double(bad) > Double(n) * 0.12 { return max(0, v - step * 2 - s.h) }
            v += step
        }
        return limit
    }
}

/// 一行中文怎么摆：字多大、分几行、占多宽多高
public struct TransFit: Equatable, Sendable {
    public var size: Double
    public var rows: [String]
    public var width: Double
    public var height: Double

    /// 行高 = 字号的几倍
    public static let leading = 1.18
    /// 缩到原来的六成还放不下就折行
    static let floor = 0.62

    /// width、height：原文那一条；room：往右最宽能到多少；below：底下空着多少；measure：一段字在某个字号有多宽
    public static func fit(_ text: String, width: Double, height: Double, room: Double, below: Double,
                           measure: (String, Double) -> Double) -> TransFit {
        let full = height * 0.86
        let wide = max(width, room)
        let need = max(1, measure(text, full))
        if need <= wide { return TransFit(size: full, rows: [text], width: need, height: height) }
        let k = wide / need * 0.99
        if k >= floor { return TransFit(size: full * k, rows: [text], width: min(wide, need * k), height: height) }
        let tall = height + max(0, below)
        var size = full * 0.82
        while true {
            let rows = wrap(text, wide, size, measure)
            let h = Double(rows.count) * size * leading
            if h <= tall || size < full * 0.4 {
                let most = max(1, Int(max(tall, size * leading) / (size * leading)))
                var out = rows
                if rows.count > most {                                 // 再小就看不清了：收个尾，整句在小卡里
                    out = Array(rows.prefix(most))
                    var last = out[most - 1]
                    while !last.isEmpty, measure(last + "…", size) > wide { last.removeLast() }
                    out[most - 1] = last + "…"
                }
                return TransFit(size: size, rows: out, width: out.map { measure($0, size) }.max() ?? wide, height: Double(out.count) * size * leading)
            }
            size *= 0.94
        }
    }

    private static let notFirst = Set("，。、；：！？）》」』】…%℃,.;:!?)]}")

    /// 折行：英文按词，中文按字，标点不放行首
    static func wrap(_ text: String, _ wide: Double, _ size: Double, _ measure: (String, Double) -> Double) -> [String] {
        var words: [String] = []
        for ch in text {
            if ch.isWhitespace || isWide(ch) || words.isEmpty { words.append(String(ch)); continue }
            let last = words[words.count - 1]
            if let l = last.last, !l.isWhitespace, !isWide(l) || notFirst.contains(ch) { words[words.count - 1] = last + String(ch) } else { words.append(String(ch)) }
        }
        var rows: [String] = []
        var row = ""
        for w in words {
            let first = w.first.map { notFirst.contains($0) } ?? false
            if row.isEmpty || first || measure(row + w, size) <= wide { row += w; continue }
            rows.append(row.trimmed)
            row = w.trimmed
        }
        if !row.trimmed.isEmpty { rows.append(row.trimmed) }
        return rows.filter { !$0.isEmpty }
    }
}

/// 一张照片上每一行怎么画回去
public struct TransPlan: Equatable, Sendable {
    public struct Piece: Equatable, Sendable, Identifiable {
        public var i: Int
        public var spot: TransSpot
        public var ink: TransInk
        public var fit: TransFit
        public var id: Int { i }
        /// 底色盖多宽、多高（原文那条一定盖住）
        public var coverW: Double { max(spot.w, fit.width) }
        public var coverH: Double { max(spot.h, fit.height) }
    }

    public var pieces: [Piece]

    /// 译文跟原文一样的、没有要翻的：照片上不动它
    public static func same(_ a: String, _ b: String) -> Bool {
        func bare(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace } }
        return bare(a) == bare(b)
    }

    public static func make(_ px: TransPixels, lines: [TransLine], reply: TransReply, measure: (String, Double) -> Double) -> TransPlan {
        let W = Double(px.width), H = Double(px.height)
        let spots = lines.map { (line: $0, spot: TransSpot($0, width: W, height: H)) }
        var out: [Piece] = []
        for (n, it) in spots.enumerated() {
            guard it.spot.w > 2, it.spot.h > 2, let zh = reply.line(it.line.i)?.zh, !zh.isEmpty, !same(zh, it.line.text) else { continue }
            let s = it.spot
            // 右边、底下最近的别的行
            var right = W + H, down = s.below(W, H)
            for (m, o) in spots.enumerated() where m != n {
                let p = s.inside(o.spot.x, o.spot.y)
                let overlapV = min(p.v + o.spot.h, s.h) - max(p.v, 0)
                if overlapV > min(s.h, o.spot.h) * 0.3, p.u > s.w * 0.5 { right = min(right, p.u - s.h * 0.35) }
                let overlapU = min(p.u + o.spot.w, s.w) - max(p.u, 0)
                if overlapU > 0, p.v > s.h * 0.5 { down = min(down, p.v - s.h) }
            }
            let room = TransInk.clear(px, s, upTo: max(s.w, right))
            let below = measure(zh, s.h * 0.86) * TransFit.floor > max(s.w, room) ? TransInk.clearBelow(px, s, upTo: max(0, down) * 0.9) : 0
            let fit = TransFit.fit(zh, width: s.w, height: s.h, room: room, below: below, measure: measure)
            out.append(Piece(i: it.line.i, spot: s, ink: TransInk.sample(px, s), fit: fit))
        }
        return TransPlan(pieces: out)
    }

    /// 点在哪一行上（照片的 0–1）：点中的那条；差一点点的归最近的一条
    public static func hit(_ x: Double, _ y: Double, lines: [TransLine], width: Double, height: Double) -> Int? {
        var best: (d: Double, i: Int)?
        for l in lines {
            let s = TransSpot(l, width: width, height: height)
            let p = s.inside(x * width, y * height)
            let du = max(0, -p.u, p.u - s.w), dv = max(0, -p.v, p.v - s.h)
            let slack = max(s.h * 0.6, width * 0.02)
            guard du <= slack, dv <= slack else { continue }
            let d = du + dv
            if best == nil || d < best!.d { best = (d, l.i) }
        }
        return best?.i
    }
}
