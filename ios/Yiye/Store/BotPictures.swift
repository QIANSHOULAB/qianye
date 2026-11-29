import Foundation
import ImageIO
import Photos
import UIKit

/// 252 机器人话里的图：跟聊天记录一起留（最近 200 条，掉出去的图一起删）。截图、UI 测试放临时目录。
@MainActor
enum BotPictures {
    static var demo = false
    private static let cache = NSCache<NSString, UIImage>()
    /// 265：每张图多宽多高（只读文件头）；气泡里那张缩过的小图
    private static var sizes: [String: CGSize] = [:]
    private static let thumbs: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 96 << 20
        return c
    }()

    private static var dir: URL? {
        let base = demo ? FileManager.default.temporaryDirectory : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let d = base?.appendingPathComponent(demo ? "bot-images-demo" : "bot-images", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @discardableResult
    static func save(_ data: Data, name: String) -> Bool {
        guard let u = dir?.appendingPathComponent(name) else { return false }
        do { try data.write(to: u, options: .atomic) } catch { return false }
        forget(name)
        return true
    }

    private static func forget(_ name: String) {
        cache.removeObject(forKey: name as NSString)
        thumbs.removeObject(forKey: name as NSString)
        sizes[name] = nil
    }

    /// 265：多宽多高（像素，按方向转过）：只读文件头，不解码
    static func size(_ name: String) -> CGSize? {
        if let s = sizes[name] { return s }
        guard let u = dir?.appendingPathComponent(name), let s = BotThumb.pixelSize(u) else { return nil }
        sizes[name] = s
        return s
    }

    /// 265：已经缩好的小图（够这么大才算）
    static func cachedThumb(_ name: String, px: Int) -> UIImage? {
        guard let i = thumbs.object(forKey: name as NSString), Int(max(i.size.width, i.size.height) * i.scale) >= px - 2 else { return nil }
        return i
    }

    /// 265：气泡里那张：缩到最长边 px 像素，在后台线程读、解码
    static func thumb(_ name: String, px: Int) async -> UIImage? {
        if let i = cachedThumb(name, px: px) { return i }
        guard let u = dir?.appendingPathComponent(name) else { return nil }
        let box = await BotThumb.run(u, px: px)
        guard let i = box.image else { return nil }
        thumbs.setObject(i, forKey: name as NSString, cost: Int(i.size.width * i.size.height * i.scale * i.scale * 4))
        return i
    }

    static func data(_ name: String) -> Data? {
        dir.flatMap { try? Data(contentsOf: $0.appendingPathComponent(name)) }
    }

    /// 同一个名字回同一张（放大看的时候界面刷新不会跳回原大小）
    static func image(_ name: String) -> UIImage? {
        if let i = cache.object(forKey: name as NSString) { return i }
        guard let d = data(name), let i = UIImage(data: d) else { return nil }
        cache.setObject(i, forKey: name as NSString)
        return i
    }

    static func remove(_ names: [String]) {
        for n in names {
            forget(n)
            if let u = dir?.appendingPathComponent(n) { try? FileManager.default.removeItem(at: u) }
        }
    }

    /// 长按存进相册（只要「添加照片」权限）；原样存那份 JPEG。截图、UI 测试不碰相册
    static func keep(_ name: String, app: AppModel) {
        guard let d = data(name) else { return }
        keep(data: d, demo: demo, app: app)
    }

    /// 258：灵感库的图也走这条
    static func keep(data d: Data, demo: Bool, app: AppModel) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if demo { app.show(app.lang.t("share.saved")); return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in app.show(app.lang.t("share.noPermission"), seconds: 6) }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: d, options: nil)
            }) { ok, err in
                Task { @MainActor in
                    app.show(ok ? app.lang.t("share.saved") : app.lang.f("share.saveFailed", err?.localizedDescription ?? ""))
                }
            }
        }
    }
}

/// 265：不碰主线程的那两下：读文件头拿宽高、按大小直接解出小图（JPEG 能按 1/2、1/4 解，整张不用先解开）
enum BotThumb {
    struct Box: @unchecked Sendable { let image: UIImage? }

    /// 一次最多解两张：一屏几十张一起解会把 CPU 占满，主线程跟着卡
    private static let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 2
        q.qualityOfService = .userInitiated
        return q
    }()

    static func run(_ u: URL, px: Int) async -> Box {
        await withCheckedContinuation { c in
            queue.addOperation { c.resume(returning: Box(image: make(u, px: px))) }
        }
    }

    static func pixelSize(_ u: URL) -> CGSize? {
        let no = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(u as CFURL, no),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, no) as? [CFString: Any],
              let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, w > 0, h > 0 else { return nil }
        let o = (p[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return (5...8).contains(o) ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    static func make(_ u: URL, px: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                  kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceShouldCacheImmediately: true,
                                  kCGImageSourceThumbnailMaxPixelSize: max(px, 64)]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, o as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
