import Foundation
import PDFKit
import UIKit
import YiyeKit
import YiyeOCR

// 427：PDF 在手机上读。大管家电脑上没有读 PDF 的库，所以手机先把每页的字和书签读出来（PDFKit），
// 扫描的页（没有字、只有图）用手机自己的认字（Vision）认，整本变成一份小小的 JSON（{title, pages[], outline[]}）寄过去。
// 加了锁的 PDF（要密码）不读，直接回「这本加了锁，打不开」，不破解。

enum BookPDF {
    struct Fail: Error { var words: String; var locked = false }

    /// 一页字少于这个数，当成扫描页，去认字
    static let scanBelow = 25
    /// 认字用的图：长边这么多像素
    static let ocrSide: CGFloat = 1800

    /// 读一本。progress 报第几页、共几页；返回要寄的 JSON
    @MainActor
    static func read(_ url: URL, progress: (Int, Int) -> Void) async throws -> Data {
        try await book(url, ocr: true, progress: progress).json
    }

    /// 读一本，连每页的字一起给。ocr = false：没有字的页就空着，不认（513 认知化粪池传书）
    @MainActor
    static func book(_ url: URL, ocr: Bool, progress: (Int, Int) -> Void = { _, _ in }) async throws -> (json: Data, pages: [String]) {
        guard let doc = PDFDocument(url: url) else { throw Fail(words: "这个 PDF 打不开") }
        if doc.isLocked { throw Fail(words: BookLockedWords.text, locked: true) }
        let n = doc.pageCount
        guard n > 0 else { throw Fail(words: "这个 PDF 是空的") }
        var pages: [String] = []
        var scanned = 0
        for i in 0..<n {
            progress(i, n)
            let page = doc.page(at: i)
            var text = page?.string ?? ""
            if ocr, text.trimmingCharacters(in: .whitespacesAndNewlines).count < scanBelow, let page, let img = image(page) {
                if let r = try? await VisionOCR.recognize(img) {
                    let got = r.transcript
                    if got.count > text.count { text = got; scanned += 1 }
                }
            }
            pages.append(text)
            if i % 8 == 7 { await Task.yield() }
        }
        progress(n, n)
        var out: [String: Any] = ["pages": pages, "scanned": scanned * 2 > n]
        if let t = doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, !t.trimmingCharacters(in: .whitespaces).isEmpty {
            out["title"] = t
        }
        var outline: [[String: Any]] = []
        if let root = doc.outlineRoot { walk(root, doc: doc, level: 1, into: &outline) }
        out["outline"] = outline
        return (try JSONSerialization.data(withJSONObject: out), pages)
    }

    /// 书签：一层一层往下数，标题 + 第几页（从 0 数）+ 第几层
    @MainActor
    private static func walk(_ node: PDFOutline, doc: PDFDocument, level: Int, into out: inout [[String: Any]]) {
        for i in 0..<node.numberOfChildren {
            guard let c = node.child(at: i) else { continue }
            if let label = c.label, !label.trimmingCharacters(in: .whitespaces).isEmpty,
               let p = c.destination?.page {
                let idx = doc.index(for: p)
                if idx != NSNotFound { out.append(["title": label, "page": idx, "level": level]) }
            }
            if level < 4 { walk(c, doc: doc, level: level + 1, into: &out) }
        }
    }

    /// 一页画成一张图给认字
    @MainActor
    private static func image(_ page: PDFPage) -> CGImage? {
        let box = page.bounds(for: .mediaBox)
        guard box.width > 1, box.height > 1 else { return nil }
        let k = ocrSide / max(box.width, box.height)
        let size = CGSize(width: box.width * k, height: box.height * k)
        let r = UIGraphicsImageRenderer(size: size)
        let img = r.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.cgContext.translateBy(x: 0, y: size.height)
            ctx.cgContext.scaleBy(x: k, y: -k)
            page.draw(with: .mediaBox, to: ctx.cgContext)
        }
        return img.cgImage
    }
}

/// 「这本加了锁，打不开」：大管家那头也是这句话（LOCKED_WORDS）
enum BookLockedWords {
    static let text = "这本加了锁，打不开"
}
