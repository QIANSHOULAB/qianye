import CoreGraphics
import UIKit
import YiyeKit

/// 388：把中文画回照片上原来那几行。摆哪儿、多大、什么颜色、折不折行都在 YiyeKit 的 TransPlan 里算（有单测），
/// 这儿只取像素、量字宽、落笔。不碰界面，在后台线程跑。
enum TransPainter {
    /// 画好的整张；程序照片（403）只在换刀那行旁边贴小标签，标签在哪儿也交出去，给点的
    static func paint(_ cg: CGImage, lines: [TransLine], reply: TransReply, tint: CGColor) -> (image: CGImage, tags: [TransTag])? {
        guard let c = canvas(cg), let data = c.data else { return nil }
        let w = cg.width, h = cg.height
        if reply.tagged {
            let tags = TransTag.place(width: Double(w), height: Double(h), lines: lines, reply: reply, measure: ruler())
            upright(c, h)
            UIGraphicsPushContext(c)
            for t in tags { tilted(c, t.spot) { pill(c, t, tint) } }
            UIGraphicsPopContext()
            return c.makeImage().map { ($0, tags) }
        }
        let px = TransPixels(width: w, height: h, bytes: [UInt8](UnsafeRawBufferPointer(start: data, count: w * h * 4)))
        let plan = TransPlan.make(px, lines: lines, reply: reply, measure: ruler())
        guard !plan.pieces.isEmpty else { return (cg, []) }

        upright(c, h)
        for p in plan.pieces { tilted(c, p.spot) { ground(c, p) } }          // 底先全铺完再写字：铺下一行的底不会盖到上一行的字
        UIGraphicsPushContext(c)
        for p in plan.pieces { tilted(c, p.spot) { words(p) } }
        UIGraphicsPopContext()
        return c.makeImage().map { ($0, []) }
    }

    /// 换成左上原点、y 往下，跟 TransSpot 一个方向
    private static func upright(_ c: CGContext, _ h: Int) {
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 1, y: -1)
        c.interpolationQuality = .high
    }

    /// 一个小标签：重点色的药丸、白字，带一点影子，黑屏幕、白纸上都看得清
    private static func pill(_ c: CGContext, _ t: TransTag, _ tint: CGColor) {
        let r = CGRect(x: 0, y: 0, width: t.spot.w, height: t.spot.h)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: t.spot.h * 0.06), blur: t.spot.h * 0.2, color: CGColor(gray: 0, alpha: 0.45))
        c.setFillColor(tint)
        c.addPath(CGPath(roundedRect: r, cornerWidth: r.height / 2, cornerHeight: r.height / 2, transform: nil))
        c.fillPath()
        c.restoreGState()
        let s = NSAttributedString(string: t.text, attributes: [.font: font(t.size), .foregroundColor: UIColor.white]), size = s.size()
        s.draw(at: CGPoint(x: (r.width - size.width) / 2, y: (r.height - size.height) / 2))
    }

    private static func canvas(_ cg: CGImage) -> CGContext? {
        guard let rgb = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: rgb,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return c
    }

    private static func tilted(_ c: CGContext, _ s: TransSpot, _ draw: () -> Void) {
        c.saveGState()
        c.translateBy(x: s.x, y: s.y)
        c.rotate(by: s.tilt)
        draw()
        c.restoreGState()
    }

    /// 底色：原来那一条的颜色，左到右几段连成渐变；边上虚一点，看不出贴了一块
    private static func ground(_ c: CGContext, _ p: TransPlan.Piece) {
        let pad = p.spot.h * 0.05
        let r = CGRect(x: -pad, y: -pad, width: p.coverW + pad * 2, height: p.coverH + pad * 2)
        let path = CGPath(roundedRect: r, cornerWidth: min(pad * 2, r.width / 2), cornerHeight: min(pad * 2, r.height / 2), transform: nil)
        let colors = p.ink.ground.map(color)
        c.saveGState()
        c.setShadow(offset: .zero, blur: pad * 2, color: colors[colors.count / 2])
        c.setFillColor(colors[colors.count / 2])
        c.addPath(path)
        c.fillPath()
        c.restoreGState()
        let n = Double(colors.count)
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
                                 locations: (0..<colors.count).map { CGFloat((Double($0) + 0.5) / n) }) else { return }
        c.addPath(path)
        c.clip()
        c.drawLinearGradient(g, start: .zero, end: CGPoint(x: p.spot.w, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func words(_ p: TransPlan.Piece) {
        let f = p.fit, step = f.size * TransFit.leading
        let top = max(0, (p.spot.h - Double(f.rows.count) * step) / 2)
        for (k, row) in f.rows.enumerated() {
            let s = NSAttributedString(string: row, attributes: [.font: font(f.size), .foregroundColor: UIColor(cgColor: color(p.ink.ink))])
            let mid = f.rows.count == 1 ? p.spot.h / 2 : top + (Double(k) + 0.5) * step
            s.draw(at: CGPoint(x: 0, y: mid - s.size().height / 2))
        }
    }

    private static func color(_ c: TransRGB) -> CGColor { CGColor(srgbRed: c.r / 255, green: c.g / 255, blue: c.b / 255, alpha: 1) }
    private static func font(_ size: Double) -> UIFont { .systemFont(ofSize: size, weight: .medium) }

    /// 一段字在某个字号有多宽：按 100 点量一回记下来，别的字号照比例（折行时一句要量几十回）
    private static func ruler() -> (String, Double) -> Double {
        let at100: [NSAttributedString.Key: Any] = [.font: font(100)]
        var seen: [String: Double] = [:]
        return { s, size in
            let w: Double
            if let k = seen[s] {
                w = k
            } else {
                w = Double((s as NSString).size(withAttributes: at100).width)
                seen[s] = w
            }
            return w * size / 100
        }
    }
}
