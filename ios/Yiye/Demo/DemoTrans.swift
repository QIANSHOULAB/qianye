import UIKit
import YiyeKit

/// 388 截图、UI 测试里的翻译页：照片是现画的三张（通知、机床屏幕、刀具单，拍歪一点点，每一行在哪儿算得出来），大脑的回信写死。
/// -YiyeTransPage notice|screen|sheet 头一张是哪个，往后轮着来；-YiyeTransPace 秒 一张照片翻多久；-YiyeTransCamera YES 按相机真开相机页（取景是一张图）；
/// -YiyeTransRoad api|butler|system|fail 走哪条路；-YiyeTransOffline YES 装没网；-YiyeTransSlow YES 停在等大脑；-YiyeTransClip YES 剪贴板里有字；
/// -YiyeTransOCR YES 照片上的行由本机真认一遍（不用算好的位置）
@MainActor
enum DemoTrans {
    static let clip = "Hi Song, the T8 drill is chipping again on the ID pocket. Can you drop the feed by 20% and send me the run-out before lunch?"

    static func spoken(_ lang: String) -> String { lang == "zh-CN" ? "这把刀跳动有点大，我换把新的再试。" : "Hold this lot until QA signs off." }
    static let toIndonesian = "三号机的刀换好了，可以开机了，翻成印尼语"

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
        case toIndonesian:
            return TransReply(text: "Pahat di mesin nomor 3 sudah diganti, sudah bisa jalan.", target: "id")
        default:
            return TransText.target(for: ask.text) == "en" ? TransReply(text: "Got it. I’ll have it done before the shift ends.") : TransReply(text: "开机前先打一下跳动。")
        }
    }

    /// 照每一行的字找译文：本机真认出来的，隔得远的几段会拆成几行，断法跟画的时候不一样
    private static func look(_ ask: TransAsk) -> TransReply {
        let words = Set(ask.lines.map { key($0.text) })
        let page = every.max { a, b in hits(a, words) < hits(b, words) } ?? notice
        var r = page.reply
        r.blocks = ask.lines.compactMap { l in page.rows.first { key($0.text) == key(l.text) && !$0.zh.isEmpty }.map { TransZh(i: l.i, zh: $0.zh, note: $0.note) } }
        r.target = ask.target == TransTongue.auto ? (page.name == "service" ? "en" : "zh-Hans") : ask.target
        r.text = r.blocks.isEmpty ? page.rows.map(\.zh).filter { !$0.isEmpty }.joined(separator: "\n") : ""
        return (try? r.checked()) ?? r
    }

    private static func hits(_ p: Page, _ words: Set<String>) -> Int { p.rows.filter { words.contains(key($0.text)) }.count }
    private static func key(_ s: String) -> String { s.uppercased().filter { $0.isLetter || $0.isNumber } }

    /// 第几张照片卡住不动、第几张翻不成（连拍那张截图用）
    static var stuck: Int?, broken: Int?
    private static var asked = 0

    /// 走的是真的那套先后（TransRoad.run），只是每条路通不通、回什么是写死的
    static func translate(_ ask: TransAsk, step: (TransRoad) -> Void) async throws -> (reply: TransReply, road: TransRoad) {
        let d = UserDefaults.standard
        let want = d.string(forKey: "YiyeTransRoad") ?? "api"
        return try await TransRoad.run(step: step) { road in
            if d.bool(forKey: "YiyeTransSlow") { try await Task.sleep(nanoseconds: 3_600_000_000_000) }
            let pace = ask.mode == .text ? 0 : d.double(forKey: "YiyeTransPace")
            try await Task.sleep(nanoseconds: UInt64(max(0.2, pace) * 1_000_000_000))
            if ask.mode != .text {
                if road == .api { asked += 1 }
                if asked == stuck { try await Task.sleep(nanoseconds: 3_600_000_000_000) }
                if asked == broken { throw TransError.away }
            }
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
        let id = UUID(), big = id.uuidString + ".jpg", small = id.uuidString + "-s.jpg", image = sheet.shot.image
        try? image.jpegData(compressionQuality: 0.85)?.write(to: dir.appendingPathComponent(big))
        let box = CGRect(x: 0, y: 0, width: 180, height: 199)
        let s = UIGraphicsImageRenderer(size: box.size).image { _ in image.draw(in: box) }
        try? s.jpegData(compressionQuality: 0.8)?.write(to: dir.appendingPathComponent(small))
        let lines = sheet.shot.lines
        book.add(TransEntry(id: id, at: ago(15), mode: .cnc, target: "zh-Hans", source: sheet.rows.map(\.text).joined(separator: "\n"), lines: lines,
                            reply: look(TransAsk(mode: .cnc, target: TransTongue.auto, lines: lines)), by: .api, photo: big, thumb: small))
    }

    // ------------------------------------------------ 照片
    private static var snapped = 0

    /// 按相机、按相册：三张轮着来
    static func snap() {
        let want = UserDefaults.standard.string(forKey: "YiyeTransPage")
        let first = pages.firstIndex { $0.name == want } ?? 0
        let p = want == "service" ? service : pages[(first + snapped) % pages.count]
        snapped += 1
        TransDesk.shared.start(p.shot.image, lines: UserDefaults.standard.bool(forKey: "YiyeTransOCR") ? [] : p.shot.lines)
    }

    /// 相机页里装作取景的那张
    static var still: UIImage { opening.shot.image }
    private static var opening: Page { every.first { $0.name == UserDefaults.standard.string(forKey: "YiyeTransPage") } ?? notice }

    private struct Row {
        let text: String
        /// 译文；程序照片上是小标签。空 = 大脑没回这一行
        var zh = ""
        var note = ""
        let y: Double
        var size = 50.0
        var bold = false
        var mono = true
    }

    @MainActor private struct Page {
        let name: String
        let rows: [Row]
        /// 机床屏幕：黑底绿字；不然是一张白纸
        var dark = false
        var cnc: [TransTool] = []
        var terms: [TransTerm] = []
        /// 420 大脑认出的页：screen = 机床屏幕
        var kind: String?
        let shot: (image: UIImage, lines: [TransLine])

        init(_ name: String, dark: Bool = false, cnc: [TransTool] = [], terms: [TransTerm] = [], kind: String? = nil, rows: [Row]) {
            self.name = name; self.rows = rows; self.dark = dark; self.cnc = cnc; self.terms = terms; self.kind = kind
            shot = DemoTrans.draw(rows, dark: dark)
        }

        var reply: TransReply { TransReply(text: "", cnc: cnc, terms: terms, page: kind) }
    }

    private static let pages = [notice, screen, sheet]
    /// 轮着来的三张之外，-YiyeTransPage service 才出现的：420 中文的机床保养画面
    private static var every: [Page] { pages + [service] }

    private static let service = Page("service", dark: true, terms: [
        TransTerm(from: "EMG", to: "急停"), TransTerm(from: "ILK", to: "互锁"), TransTerm(from: "Maintenance Cycle", to: "保养周期"),
        TransTerm(from: "Grease", to: "润滑脂"), TransTerm(from: "Axis", to: "轴"),
    ], kind: "screen", rows: [
        Row(text: "4142", y: 235, size: 44),
        Row(text: "N00090", y: 330, size: 44),
        Row(text: "EMG", y: 425, size: 44),
        Row(text: "ILK", y: 520, size: 44),
        Row(text: "0002", y: 615, size: 44),
        Row(text: "排序", zh: "Sort", y: 760, size: 52, mono: false),
        Row(text: "保养周期", zh: "Maintenance cycle", y: 880, size: 52, mono: false),
        Row(text: "已选", zh: "Selected", y: 1000, size: 52, mono: false),
        Row(text: "保养项目", zh: "Maintenance items", y: 1120, size: 52, mono: false),
        Row(text: "手动给所有轴加润滑脂。", zh: "Manually grease all axes.", y: 1240, size: 52, mono: false),
    ])

    private static let notice = Page("notice", terms: [TransTerm(from: "SHIFT LEAD", to: "班长")], rows: [
        Row(text: "NOTICE", zh: "通知", y: 235, size: 84, bold: true, mono: false),
        Row(text: "NO COMPRESSED AIR THIS SUNDAY", zh: "这个周日没有压缩空气", note: "早上六点停到中午，换一个漏气的阀", y: 395, size: 54, bold: true, mono: false),
        Row(text: "6 AM TO NOON, VALVE REPLACEMENT", zh: "早上六点到中午，换阀", y: 520, size: 46, mono: false),
        Row(text: "1. PARK MACHINES WITH DOORS CLOSED", zh: "1. 机床停好，门关上", y: 700, size: 48, mono: false),
        Row(text: "2. NO TOOLS LEFT IN THE SPINDLE", zh: "2. 主轴上别留刀", note: "气压一掉，夹不住，刀会自己掉下来", y: 820, size: 48, mono: false),
        Row(text: "3. AIR GUNS WILL NOT WORK EITHER", zh: "3. 气枪也用不了", y: 940, size: 48, mono: false),
        Row(text: "QUESTIONS? ASK YOUR SHIFT LEAD", zh: "有事问班长", y: 1140, size: 48, bold: true, mono: false),
        Row(text: "FM-204", y: 1420, size: 38, mono: false),
    ])

    private static let screen = Page("screen", dark: true, cnc: [
        TransTool(tool: "T5 端铣刀 12mm", what: "粗铣外形，零件外面那一圈", why: "12MM EM ROUGH OD"),
        TransTool(tool: "T6 端铣刀 10mm", what: "精铣外形，零件外面那一圈", why: "10MM EM FINISH OD"),
        TransTool(tool: "T8 钻头 8.5mm", what: "钻 6 个通孔", why: "8.5 DRILL 6X THRU"),
        TransTool(tool: "T3 面铣刀 63mm", what: "猜的：铣顶面", why: "D63 FACE MILL"),
    ], terms: [TransTerm(from: "ROUGH OD", to: "粗铣外形"), TransTerm(from: "FACE MILL", to: "面铣刀")], rows: [
        Row(text: "FANUC Series 31i-MODEL B", y: 215, size: 40, mono: false),
        Row(text: "O1187 (COVER PLATE OP10)", y: 330, size: 44),
        Row(text: "N20 T5 M06 (12MM EM ROUGH OD)", zh: "端铣刀·外形", y: 440, size: 44),
        Row(text: "N30 G00 G54 X-65. Y-40. S5200 M03", y: 540, size: 44),
        Row(text: "N40 G43 H05 Z10. M08", y: 640, size: 44),
        Row(text: "N90 T6 M06 (10MM EM FINISH OD)", zh: "端铣刀·外形", y: 740, size: 44),
        Row(text: "N100 G01 X50. F900", y: 840, size: 44),
        Row(text: "N130 T8 M06 (8.5 DRILL 6X THRU)", zh: "钻头·通孔", y: 940, size: 44),
        Row(text: "N140 G81 Z-14. R2. F380", y: 1040, size: 44),
        Row(text: "N170 T3 M06 (D63 FACE MILL)", zh: "面铣刀·端面", y: 1140, size: 44),
        Row(text: "N180 G01 X80. F1200", y: 1240, size: 44),
        Row(text: "ABS     REL     ALL     HNDL     OPRT", y: 1440, size: 36, mono: false),
    ])

    private static let sheet = Page("sheet", cnc: [
        TransTool(tool: "T5 端铣刀 12mm", what: "粗铣外形，零件外面那一圈", why: "12MM EM ROUGH OD"),
        TransTool(tool: "T8 钻头 8.5mm", what: "钻里面的孔，留着攻 M10", why: "8.5 DRILL ID"),
        TransTool(tool: "T9 丝攻 M10", what: "攻 M10 通孔的牙", why: "M10 TAP T/H"),
        TransTool(tool: "T12 倒角刀 10mm", what: "外形边上倒 45 度角", why: "10MM CHAM 45DEG"),
    ], terms: [TransTerm(from: "RUN-OUT", to: "跳动"), TransTerm(from: "OFFSET", to: "刀补")], rows: [
        Row(text: "SETUP SHEET", y: 225, size: 78, bold: true, mono: false),
        Row(text: "BRACKET LH    OP10    MAKINO A51", y: 375, size: 46, mono: false),
        Row(text: "T5   12MM EM ROUGH OD", zh: "端铣刀·外形", y: 560),
        Row(text: "T8   8.5 DRILL ID", zh: "钻头·内孔", y: 690),
        Row(text: "T9   M10 TAP T/H", zh: "丝攻·螺纹", y: 820),
        Row(text: "T12  10MM CHAM 45DEG", zh: "倒角刀·倒角", y: 950),
        Row(text: "CHECK RUN-OUT BEFORE START", y: 1150, size: 48, bold: true, mono: false),
        Row(text: "DO NOT CHANGE OFFSET H05 WITHOUT SETTER", y: 1270, size: 42, mono: false),
        Row(text: "LAST PART MUST BE CHECKED BY QA", y: 1380, size: 42, mono: false),
    ])

    private static let W = 1500.0, H = 1660.0, lean = 0.021

    private static func draw(_ rows: [Row], dark: Bool) -> (image: UIImage, lines: [TransLine]) {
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
            (dark ? UIColor.black : UIColor.white).setFill()
            c.fill(paper)
            c.restoreGState()
            c.saveGState()
            c.clip(to: paper)
            if dark {
                shade(c, paper, UIColor(red: 0.07, green: 0.10, blue: 0.11, alpha: 1), UIColor(red: 0.03, green: 0.05, blue: 0.06, alpha: 1))
            } else {
                shade(c, paper, UIColor(red: 0.975, green: 0.968, blue: 0.94, alpha: 1), UIColor(red: 0.89, green: 0.875, blue: 0.84, alpha: 1))
            }
            c.restoreGState()
            let ink = dark ? UIColor(red: 0.62, green: 0.95, blue: 0.72, alpha: 1) : UIColor(red: 0.12, green: 0.14, blue: 0.20, alpha: 1)
            for (n, row) in rows.enumerated() {
                let w: UIFont.Weight = row.bold ? .bold : .medium
                let font = row.mono ? UIFont.monospacedSystemFont(ofSize: row.size, weight: w) : UIFont.systemFont(ofSize: row.size, weight: w)
                let s = NSAttributedString(string: row.text, attributes: [.font: font, .foregroundColor: ink])
                s.draw(at: CGPoint(x: 180, y: row.y - (font.ascender - font.capHeight)))
                let h = row.size * 1.02, top = row.y + Double(font.capHeight) / 2 - h / 2
                lines.append(line(n, row.text, 180, top, Double(s.size().width), h))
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
            case "trans-speak": d.heard(toIndonesian)                    // 说一句带「翻成印尼语」
            case "trans-photo", "trans-wait": snap()
            case "trans-cnc": snap()                                     // 配 -YiyeTransPage screen：机床程序，只有刀
            case "trans-queue":                                          // 连拍四张：好了、没翻成、正在翻、排队
                (broken, stuck) = (2, 3)
                for _ in 0..<4 { snap(); try? await Task.sleep(nanoseconds: 300_000_000) }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if let one = d.roll.first { d.show(one) }
            case "trans-history": d.path = [.history]
            case "trans-dialect": d.path = [.dialect]
            case "trans-mic": if let app = d.app { TransMic.shared.press(app) }
            default: break
            }
        }
    }
}
