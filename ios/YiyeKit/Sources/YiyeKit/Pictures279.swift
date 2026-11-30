import Foundation

// 279：相册一次选多张（Song 11-30「便签一次无法选择多张图片，选一张就自动加入了」）：点图只打勾，点「添加」才进。

public enum PictureBatch {
    /// 一次最多几张
    public static let limit = 30

    /// 几张认出来的字按点的先后接成一份：张和张之间空一行，原图按同样的先后排。没有字的那份不算。一份都没有：nil
    public static func joined(_ parts: [Intake]) -> Intake? {
        var markdown = ""
        var unsure: [NSRange] = []
        var originals: [Data] = []
        for raw in parts {
            let p = IntakeFormatter.tidy(raw)                    // 头尾空行先去掉，接缝正好空一行
            guard !p.markdown.trimmed.isEmpty else { continue }
            if !markdown.isEmpty { markdown += "\n\n" }
            let base = markdown.u16
            unsure += p.unsure.map { $0.shifted(base) }
            markdown += p.markdown
            originals += p.originals
        }
        guard !markdown.isEmpty else { return nil }
        return Intake(kind: .photo, markdown: markdown, unsure: unsure, originals: originals)
    }

    /// 存原图时长边缩到多少：一次超过 20 张，大脑要求每张长边不过 2000
    public static func originalSide(count: Int) -> Int { count > 20 ? 2000 : 2048 }

    /// 一封信里原图加起来最多多少（信箱一封 24 MB、备用信箱 10 MB，装进信封还要涨三分之一）
    public static let letterBytes = 6_000_000

    /// 寄给大管家的那份要不要缩：返回长边缩到多少；nil = 原样寄。手机上存的原图不动
    public static func letterSide(count: Int, bytes: Int) -> Int? {
        guard bytes > letterBytes || count > 20 else { return nil }
        return count <= 12 ? 1600 : 1280
    }
}
