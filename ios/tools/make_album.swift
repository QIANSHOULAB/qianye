// 279 UI 测试用：现画五张带 1–5 大数字的图，放进模拟器相册，好认点的先后。
// 第 n 张：宽 900 + 10n（进了便签靠宽度认是哪张）、下面一个词（认字认出来的先后）、拍摄日期 2031 年 n 月（系统相册里靠月份认）。
// 用法：swift ios/tools/make_album.swift <输出目录>
import CoreGraphics
import CoreText
import Foundation
import ImageIO

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

for (i, word) in ["ALPHA", "BRAVO", "CHARLIE", "DELTA", "ECHO"].enumerated() {
    let n = i + 1
    let w = 900 + n * 10, h = 360                           // 扁的：插进三张，一屏看得全
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    func draw(_ text: String, size: CGFloat, y: CGFloat) {
        let attrs: [CFString: Any] = [kCTFontAttributeName: CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil),
                                      kCTForegroundColorAttributeName: CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)]
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary)!)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        ctx.textPosition = CGPoint(x: (CGFloat(w) - width) / 2, y: y)
        CTLineDraw(line, ctx)
    }
    draw("\(n)", size: 230, y: 140)
    draw("\(word) PAGE", size: 80, y: 36)
    let date = String(format: "2031:%02d:15 12:00:00", n)
    let url = out.appendingPathComponent("p\(n).jpg")
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
    let meta: [CFString: Any] = [
        kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: date, kCGImagePropertyExifDateTimeDigitized: date],
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: date],
    ]
    CGImageDestinationAddImage(dest, ctx.makeImage()!, meta as CFDictionary)
    precondition(CGImageDestinationFinalize(dest), "写不出 \(url.path)")
    print(url.path)
}
