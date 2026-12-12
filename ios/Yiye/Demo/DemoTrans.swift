import UIKit
import YiyeKit

/// 388 截图、UI 测试里的翻译页：照片是现画的一张刀具单（拍歪一点点，每一行在哪儿算得出来），大脑的回信写死。
/// -YiyeTransRoad api|butler|system|fail 走哪条路；-YiyeTransOffline YES 装没网；-YiyeTransSlow YES 停在等大脑；-YiyeTransClip YES 剪贴板里有字；
/// -YiyeTransOCR YES 照片上的行由本机真认一遍（不用算好的位置）
@MainActor
enum DemoTrans {
    static let clip = "Hi Song, the T8 drill is chipping again on the ID pocket. Can you drop the feed by 20% and send me the run-out before lunch?"

    static func spoken(_ lang: String) -> String { lang == "zh-CN" ? "这把刀跳动有点大，我换把新的再试。" : "Hold this lot until QA signs off." }

    // ------------------------------------------------ 大脑
    private static func text(_ ask: TransAsk) -> TransReply {
        switch ask.text {
        case clip:
            return TransReply(text: "Song，T8 钻头打内框那块又崩刃了。进给先降 20%，午饭前把跳动发我一下，行吗？",
                              terms: [TransTerm(from: "run-out", to: "跳动"), TransTerm(from: "chipping", to: "崩刃")])
        case spoken("zh-CN"):
            return TransReply(text: "This tool has a bit too much run-out. I’ll swap in a fresh one and try again.")
        case spoken("en-US"):
            return TransReply(text: "这批先压着，等 QA 签字再放。")
        default:
            return ask.target == "en" ? TransReply(text: "Got it. I’ll have it done before the shift ends.") : TransReply(text: "开机前先打一下跳动。")
        }
    }

    private static let photo = TransReply(
        text: rows.map(\.zh).joined(separator: "\n"),
        blocks: rows.enumerated().map { TransZh(i: $0.offset, zh: $0.element.zh, note: $0.element.note) },
        cnc: [TransTool(tool: "T5", what: "粗铣外形", why: "注释写 ROUGH OD：先把外面那一圈的大肉铣掉，留量给后面精加工。"),
              TransTool(tool: "T8", what: "钻内孔", why: "注释写 DRILL ID：打 8.5 的底孔，给 M10 的牙用。"),
              TransTool(tool: "T9", what: "攻 M10 通孔的牙", why: "T/H 是通孔，丝锥直接穿过去。"),
              TransTool(tool: "T12", what: "倒角", why: "45 度，去掉外形边上的利口。")],
        terms: [TransTerm(from: "RUN-OUT", to: "跳动"), TransTerm(from: "OFFSET", to: "刀补")])

    /// 照每一行的字找译文：本机真认出来的，隔得远的几段会拆成几行，断法跟画的时候不一样
    private static func look(_ ask: TransAsk) -> TransReply {
        var r = photo
        r.blocks = ask.lines.map { l in TransZh(i: l.i, zh: said[key(l.text)]?.zh ?? l.text, note: said[key(l.text)]?.note ?? "") }
        return r
    }

    private static func key(_ s: String) -> String { s.uppercased().filter { $0.isLetter || $0.isNumber } }

    private static let panelRows: [(en: String, zh: String, y: Double, size: Double, color: UIColor)] = [
        ("PROGRAM CHECK", "程序检查", 120, 52, .white),
        ("O1234 (BRACKET LH OP10)", "O1234（左支架 第一道工序）", 260, 44, .white),
        ("N10 T5 M06 (12MM EM ROUGH OD)", "N10 T5 M06（12MM 立铣刀 粗铣外形）", 350, 44, UIColor(red: 1, green: 0.9, blue: 0.3, alpha: 1)),
        ("G54 G90 S3200 M03", "G54 G90 S3200 M03", 440, 44, .white),
        ("N20 T8 M06 (8.5 DRILL ID POCKET)", "N20 T8 M06（8.5 钻头 钻内框底孔）", 530, 44, .white),
        ("G81 Z-15.0 R2.0 F200", "G81 Z-15.0 R2.0 F200", 620, 44, .white),
        ("(CHECK RUN-OUT BEFORE START)", "（开机前先打跳动）", 710, 44, .white),
        ("ALARM 1012 SPINDLE OVERLOAD", "报警 1012 主轴过载，停下来看看负载表，别硬顶着往下铣", 880, 48, UIColor(red: 1, green: 0.35, blue: 0.3, alpha: 1)),
        ("SEE SUPERVISOR", "找主管", 960, 40, .white),
    ]
    private static let panel: UIImage = {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let size = CGSize(width: 1600, height: 1200)
        return UIGraphicsImageRenderer(size: size, format: f).image { r in
            let c = r.cgContext
            shade(c, CGRect(origin: .zero, size: size), UIColor(red: 0.55, green: 0.56, blue: 0.55, alpha: 1), UIColor(red: 0.40, green: 0.41, blue: 0.41, alpha: 1))
            c.translateBy(x: 800, y: 600); c.rotate(by: -0.03); c.translateBy(x: -800, y: -600)
            let glass = CGRect(x: 110, y: 60, width: 1380, height: 1010)
            c.saveGState(); c.clip(to: glass)
            shade(c, glass, UIColor(red: 0.04, green: 0.06, blue: 0.16, alpha: 1), UIColor(red: 0.10, green: 0.13, blue: 0.26, alpha: 1))
            c.restoreGState()
            for x in panelRows {
                let font = UIFont.monospacedSystemFont(ofSize: x.size, weight: .semibold)
                NSAttributedString(string: x.en, attributes: [.font: font, .foregroundColor: x.color]).draw(at: CGPoint(x: 170, y: x.y - (font.ascender - font.capHeight)))
            }
        }
    }()

    private static let said: [String: (zh: String, note: String)] = {
        var d: [String: (zh: String, note: String)] = [:]
        for x in panelRows { d[key(x.en)] = (x.zh, "") }
        for r in rows {
            d[key(r.text)] = (r.zh, r.note)
            let a = r.text.components(separatedBy: "  ").map(\.trimmed).filter { !$0.isEmpty }
            let b = r.zh.components(separatedBy: "  ").map(\.trimmed).filter { !$0.isEmpty }
            if a.count == b.count { for (x, y) in zip(a, b) where d[key(x)] == nil { d[key(x)] = (y, r.note) } }
        }
        return d
    }()

    /// 走的是真的那套先后（TransRoad.run），只是每条路通不通、回什么是写死的
    static func translate(_ ask: TransAsk, step: (TransRoad) -> Void) async throws -> (reply: TransReply, road: TransRoad) {
        let d = UserDefaults.standard
        let want = d.string(forKey: "YiyeTransRoad") ?? "api"
        return try await TransRoad.run(step: step) { road in
            if d.bool(forKey: "YiyeTransSlow") { try await Task.sleep(nanoseconds: 3_600_000_000_000) }
            try await Task.sleep(nanoseconds: 200_000_000)
            guard road.rawValue == want else {
                switch road {
                case .api: throw ClaudeRelayError.quota
                case .butler: throw TransError.away
                case .system: throw TransError.noPack
                }
            }
            return ask.mode == .text ? text(ask) : look(ask)
        }
    }

    // ------------------------------------------------ 翻过的、方言库
    static func seed(_ book: inout TransBook, _ dialect: inout DialectBook, _ dir: URL?) {
        let now = Date()
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        let words = [("FIN", "精加工", ""), ("SPOT", "点钻", "打中心窝，不是点焊"), ("BULL NOSE", "圆鼻刀", "带 R 角的立铣刀"), ("T/H", "通孔", ""),
                     ("CB", "沉头孔", "图纸上写 C'BORE 的也是它")]
        for (n, w) in words.enumerated() { dialect.put(w.0, w.1, note: w.2, now: ago(Double(600 - n * 60))) }
        book.add(TransEntry(at: ago(60 * 24 * 6), mode: .text, target: "zh-Hans", source: "Please advise on the revised delivery date.",
                            reply: TransReply(text: "新的交期是哪天，给个准话。"), by: .butler))
        book.add(TransEntry(at: ago(60 * 24), mode: .text, target: "en", source: spoken("zh-CN"),
                            reply: TransReply(text: "This tool has a bit too much run-out. I’ll swap in a fresh one and try again."), by: .api))
        book.add(TransEntry(at: ago(40), mode: .text, target: "zh-Hans", source: spoken("en-US"), reply: TransReply(text: "这批先压着，等 QA 签字再放。"), by: .api))
        guard let dir else { return }
        let id = UUID(), big = id.uuidString + ".jpg", small = id.uuidString + "-s.jpg"
        try? sheet.image.jpegData(compressionQuality: 0.85)?.write(to: dir.appendingPathComponent(big))
        let box = CGRect(x: 0, y: 0, width: 180, height: 199)
        let s = UIGraphicsImageRenderer(size: box.size).image { _ in sheet.image.draw(in: box) }
        try? s.jpegData(compressionQuality: 0.8)?.write(to: dir.appendingPathComponent(small))
        book.add(TransEntry(id: id, at: ago(15), mode: .cnc, target: "zh-Hans", source: rows.map(\.text).joined(separator: "\n"), lines: sheet.lines,
                            reply: photo, by: .api, photo: big, thumb: small))
    }

    // ------------------------------------------------ 照片
    /// 按相机、按相册：都是这一张
    static func snap() { if UserDefaults.standard.bool(forKey: "YiyePanel") { TransDesk.shared.start(panel); return }; TransDesk.shared.start(sheet.image, lines: UserDefaults.standard.bool(forKey: "YiyeTransOCR") ? [] : sheet.lines) }

    private struct Row {
        let text: String, zh: String
        var note = ""
        let y: Double
        var size = 50.0
        var bold = false
        var mono = true
    }

    private static let rows: [Row] = [
        Row(text: "SETUP SHEET", zh: "装夹单", note: "上机前照着摆的那张", y: 225, size: 78, bold: true, mono: false),
        Row(text: "BRACKET LH    OP10    MAKINO A51", zh: "左支架    第一道工序    MAKINO A51", y: 375, size: 46, mono: false),
        Row(text: "T5   12MM EM ROUGH OD", zh: "T5   12MM 立铣刀 粗铣外形", note: "先把外面一圈的大肉铣掉", y: 560),
        Row(text: "T8   8.5 DRILL ID", zh: "T8   8.5 钻头 钻内孔", note: "给 M10 的牙打底孔", y: 690),
        Row(text: "T9   M10 TAP T/H", zh: "T9   M10 丝锥 攻通孔", note: "通孔，直接攻穿", y: 820),
        Row(text: "T12  10MM CHAM 45DEG", zh: "T12  10MM 倒角刀 45 度", note: "去利口", y: 950),
        Row(text: "CHECK RUN-OUT BEFORE START", zh: "开机前先打跳动", note: "刀装好先拿表打一下，别直接开", y: 1150, size: 48, bold: true, mono: false),
        Row(text: "DO NOT CHANGE OFFSET H05 WITHOUT SETTER", zh: "H05 的刀补，没设定员在别动", note: "H05 是 5 号刀的长度补偿", y: 1270, size: 42, mono: false),
        Row(text: "LAST PART MUST BE CHECKED BY QA", zh: "最后一件得让 QA 量过", y: 1380, size: 42, mono: false),
    ]

    private static let W = 1500.0, H = 1660.0, lean = 0.021
    static let sheet: (image: UIImage, lines: [TransLine]) = draw()

    private static func draw() -> (image: UIImage, lines: [TransLine]) {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        var lines: [TransLine] = []
        let all = CGRect(x: 0, y: 0, width: W, height: H), paper = CGRect(x: 120, y: 110, width: 1260, height: 1440)
        let image = UIGraphicsImageRenderer(size: all.size, format: f).image { r in
            let c = r.cgContext
            shade(c, all, UIColor(red: 0.36, green: 0.38, blue: 0.40, alpha: 1), UIColor(red: 0.22, green: 0.23, blue: 0.25, alpha: 1))      // 工作台
            c.translateBy(x: W / 2, y: H / 2)
            c.rotate(by: lean)
            c.translateBy(x: -W / 2, y: -H / 2)
            c.saveGState()
            c.setShadow(offset: CGSize(width: 0, height: 12), blur: 34, color: UIColor.black.withAlphaComponent(0.5).cgColor)
            UIColor.white.setFill()
            c.fill(paper)
            c.restoreGState()
            c.saveGState()
            c.clip(to: paper)
            shade(c, paper, UIColor(red: 0.975, green: 0.968, blue: 0.94, alpha: 1), UIColor(red: 0.89, green: 0.875, blue: 0.84, alpha: 1))
            c.restoreGState()
            UIColor(red: 0.35, green: 0.36, blue: 0.38, alpha: 0.55).setFill()
            for y in [480.0, 640, 770, 900, 1040] { c.fill(CGRect(x: 190, y: y, width: 1120, height: 2.5)) }
            for (n, row) in rows.enumerated() {
                let w: UIFont.Weight = row.bold ? .bold : .medium
                let font = row.mono ? UIFont.monospacedSystemFont(ofSize: row.size, weight: w) : UIFont.systemFont(ofSize: row.size, weight: w)
                let s = NSAttributedString(string: row.text, attributes: [.font: font, .foregroundColor: UIColor(red: 0.12, green: 0.14, blue: 0.20, alpha: 1)])
                s.draw(at: CGPoint(x: 200, y: row.y - (font.ascender - font.capHeight)))
                let h = row.size * 1.02, top = row.y + Double(font.capHeight) / 2 - h / 2
                lines.append(line(n, row.text, 200, top, Double(s.size().width), h))
            }
        }
        return (image, lines)
    }

    private static func shade(_ c: CGContext, _ r: CGRect, _ a: UIColor, _ b: UIColor) {
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [a.cgColor, b.cgColor] as CFArray, locations: [0, 1]) else { return }
        c.drawLinearGradient(g, start: CGPoint(x: r.minX, y: r.minY), end: CGPoint(x: r.maxX, y: r.maxY), options: [])
    }

    /// 平着的一条转了 lean 以后，认字那头会报成什么样：外框、斜多少、真有多高多长
    private static func line(_ i: Int, _ text: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> TransLine {
        let ps = [(x, y), (x + w, y), (x, y + h), (x + w, y + h)].map { p -> (Double, Double) in
            let dx = p.0 - W / 2, dy = p.1 - H / 2
            return (W / 2 + dx * cos(lean) - dy * sin(lean), H / 2 + dx * sin(lean) + dy * cos(lean))
        }
        let x0 = ps.map { $0.0 }.min() ?? 0, x1 = ps.map { $0.0 }.max() ?? 0, y0 = ps.map { $0.1 }.min() ?? 0, y1 = ps.map { $0.1 }.max() ?? 0
        return TransLine(i: i, text: text, box: [x0 / W, y0 / H, (x1 - x0) / W, (y1 - y0) / H], tilt: lean, tall: h / H, long: w / W)
    }

    // ------------------------------------------------ 打开就摆成那样（截图用）
    static func show(_ screen: String) {
        let d = TransDesk.shared
        d.open = true
        Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            switch screen {
            case "trans-text": d.paste(clip)
            case "trans-photo", "trans-wait": snap()
            case "trans-history": d.path = [.history]
            case "trans-dialect": d.path = [.dialect]
            case "trans-mic": if let app = d.app { TransMic.shared.press(app) }
            default: break
            }
        }
    }
}
