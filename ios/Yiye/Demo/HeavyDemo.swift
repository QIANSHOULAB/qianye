import UIKit
import YiyeKit

/// 265：跟真的一样重的窗口（UI 测试量打开快不快用）：像素走私犯 200 条、一百多张 1100 宽的长截图、每条一段长话加一个网址；
/// 群 200 条；小书童 200 条。图只画 8 张，存成一百多个文件（每个名字各解一遍码，跟真的一样）。
enum HeavyDemo {
    static let bot = "bdemopx01"
    static let group = "gdemoheavy"

    /// 1100 宽、1200～2000 高的 JPEG：像网页截图（色块、几行字、密密的小格子，压出来跟真截图差不多大）
    static func pictures() -> [Data] {
        let heights: [CGFloat] = [2000, 1500, 1800, 1200, 2000, 1650, 1900, 1400]
        return heights.enumerated().map { n, h in draw(CGSize(width: 1100, height: h), seed: n) }
    }

    /// 287：试毒员寄的那种游戏截图：1080×608（照 12-01 那三碗真寄的尺寸），一张一百多 KB
    static func gameShot(_ seed: Int) -> Data { draw(CGSize(width: 1080, height: seed % 3 == 0 ? 675 : 608), seed: seed) }

    private static func draw(_ size: CGSize, seed: Int) -> Data {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        var rnd = UInt64(seed * 7919 + 17)
        func next() -> CGFloat {
            rnd = rnd &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((rnd >> 33) % 10_000) / 10_000
        }
        return UIGraphicsImageRenderer(size: size, format: f).jpegData(withCompressionQuality: 0.85) { ctx in
            UIColor(hue: CGFloat(seed) / 8, saturation: 0.12, brightness: 0.96, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            var y: CGFloat = 40
            while y < size.height - 60 {
                let h = 60 + next() * 260
                UIColor(hue: next(), saturation: 0.5, brightness: 0.4 + next() * 0.5, alpha: 1).setFill()
                ctx.fill(CGRect(x: 40, y: y, width: size.width - 80, height: h))
                for _ in 0..<60 {                                         // 细碎的小格子：压不小，跟真截图一样费解码
                    UIColor(white: next(), alpha: 1).setFill()
                    ctx.fill(CGRect(x: 40 + next() * (size.width - 120), y: y + next() * max(h - 20, 1), width: 6 + next() * 40, height: 4 + next() * 14))
                }
                let words = "PIXEL SMUGGLER \(seed)-\(Int(y)) · The punctum: one hero, everything else steps back"
                (words as NSString).draw(at: CGPoint(x: 48, y: y + h + 8),
                                         withAttributes: [.font: UIFont.systemFont(ofSize: 22 + next() * 10), .foregroundColor: UIColor.darkGray])
                y += h + 60
            }
        }
    }

    static func paragraph(_ i: Int, _ z: Bool) -> String {
        let url = "https://example.com/gallery/\(1000 + i)?from=pixel-smuggler&ref=one"
        return z
            ? "第 \(i) 条 刺点：整页只留一张大图和一行小字，导航缩成角上一个点。差别：同类网站把产品堆成九宫格，它一次只给你看一件，滚一下换一件，像翻画册。能偷的招：首屏别讲道理，先给一个让人停下来的画面；字号拉开三档，正文压到最小也不怕。\n\(url)"
            : "No. \(i) The punctum: one huge picture and a single line of type; the navigation shrinks to a dot in the corner. Others pile products into a grid; this one shows one thing at a time, like flipping through a catalogue. Borrow: lead with an image that stops the thumb, and spread type across three sizes.\n\(url)"
    }

    static func ask(_ i: Int, _ z: Bool) -> String {
        z ? "第 \(i) 条那个好看，再找几个这种的" : "Loved no. \(i), find me more like it"
    }

    /// 小书童 200 条：他问一句（带网址），它回一段
    static func scribe(_ z: Bool) -> [ShutongLine] {
        let base = Date().addingTimeInterval(-86_400 * 10)
        return (0..<200).map { i in
            var l = ShutongLine(who: i % 2 == 0 ? "he" : "say",
                                text: i % 2 == 0
                                    ? (z ? "把这个存一下 https://example.com/note/\(i) 顺手放进「机床」" : "Save this https://example.com/note/\(i) into Machines")
                                    : (z ? "好了，第 \(i) 条放进「机床」，标题叫「主轴换刀记录 \(i)」。原文里的网址留着：https://example.com/note/\(i - 1)"
                                         : "Done: note \(i) is in Machines, titled “Spindle tool change \(i)”. The link stays: https://example.com/note/\(i - 1)"))
            l.at = base.addingTimeInterval(Double(i) * 600)
            if i % 2 == 0 { l.state = "answered" }
            return l
        }
    }
}
