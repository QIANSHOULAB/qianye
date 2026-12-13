import SwiftUI
import UIKit
import AVFoundation
import AVKit
import VisionKit
import Vision
import CoreImage
import UniformTypeIdentifiers
import YiyeKit

// 拍照：VisionKit 文档相机（找纸边、拉正）。iOS 26 上有它拍完就闪退的报告：
// 打开前记一笔，正常关掉再划掉；下次启动发现那一笔还在（多半闪退了），以后就换成自己做的相机 + Vision 找边拉正。

enum CameraCanary {
    static let key = "yiye.docCamOpen"
    static func arm() { UserDefaults.standard.set(true, forKey: key) }
    static func disarm() { UserDefaults.standard.set(false, forKey: key) }

    @MainActor static func checkOnLaunch(_ settings: Settings) {
        if UserDefaults.standard.bool(forKey: key) {
            settings.useFallbackCamera = true
            disarm()
        }
    }
}

/// 拍照入口：拍完回一张（多页的按页拼成一张长图前先各认各的，这里只取第一页以外的也一起给）
struct CameraFlow: View {
    let done: (UIImage?) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.settings.useFallbackCamera || !VNDocumentCameraViewController.isSupported {
            FallbackCamera(done: done)
        } else {
            DocumentCamera(done: done)
        }
    }
}

struct DocumentCamera: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        CameraCanary.arm()
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            CameraCanary.disarm()
            guard scan.pageCount > 0 else { done(nil); return }
            if scan.pageCount == 1 { done(scan.imageOfPage(at: 0)); return }
            // 多页：上下拼成一张（每页先缩到同宽）
            let pages = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
            done(Self.stack(pages))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            CameraCanary.disarm()
            done(nil)
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            CameraCanary.disarm()
            done(nil)
        }

        static func stack(_ pages: [UIImage]) -> UIImage {
            let w: CGFloat = 1600
            let sizes = pages.map { CGSize(width: w, height: w * $0.size.height / max(1, $0.size.width)) }
            let total = CGSize(width: w, height: sizes.reduce(0) { $0 + $1.height })
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1
            return UIGraphicsImageRenderer(size: total, format: fmt).image { _ in
                var y: CGFloat = 0
                for (p, s) in zip(pages, sizes) { p.draw(in: CGRect(x: 0, y: y, width: s.width, height: s.height)); y += s.height }
            }
        }
    }
}

// ================================================================ 自己做的相机：拍一张，Vision 找纸边，透视拉正
struct FallbackCamera: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    /// 388 翻译：整张照片原样交出去（不找纸边、不裁），手机横着拿也转正
    var whole = false
    /// 截图、UI 测试里没有镜头：摆一张图装作取景，按快门就是它
    var still: UIImage?
    func makeUIViewController(context: Context) -> FallbackCameraController {
        let c = FallbackCameraController()
        c.still = still
        c.done = done
        c.whole = whole
        return c
    }
    func updateUIViewController(_ uiViewController: FallbackCameraController, context: Context) {}
}

final class FallbackCameraController: UIViewController, AVCapturePhotoCaptureDelegate {
    var done: ((UIImage?) -> Void)?
    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private var preview: AVCaptureVideoPreviewLayer?
    private let shutter = UIButton(type: .custom)
    private let cancel = UIButton(type: .system)
    private var finished = false
    var whole = false
    var still: UIImage?
    /// 翻译：翻成哪种话，默认自动，选了一直用，按钮上写着现在是哪种
    private let tongue = UIButton(type: .system)
    private var turn: AVCaptureDevice.RotationCoordinator?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        if whole { view.addInteraction(AVCaptureEventInteraction { [weak self] e in if e.phase == .ended { self?.shoot() } }) }     // 音量键、相机控制键也能按
        shutter.layer.cornerRadius = 36
        shutter.layer.borderWidth = 5
        shutter.layer.borderColor = UIColor.white.cgColor
        shutter.backgroundColor = UIColor.white.withAlphaComponent(0.25)
        shutter.addTarget(self, action: #selector(shoot), for: .touchUpInside)
        shutter.accessibilityLabel = AppModel.shared.lang.t("capture.shoot")
        cancel.setTitle(AppModel.shared.lang.t("common.cancel"), for: .normal)
        cancel.setTitleColor(.white, for: .normal)
        cancel.titleLabel?.font = .systemFont(ofSize: 17)
        cancel.addTarget(self, action: #selector(quit), for: .touchUpInside)
        [shutter, cancel].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; view.addSubview($0) }
        NSLayoutConstraint.activate([
            shutter.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            shutter.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            shutter.widthAnchor.constraint(equalToConstant: 72),
            shutter.heightAnchor.constraint(equalToConstant: 72),
            cancel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            cancel.centerYAnchor.constraint(equalTo: shutter.centerYAnchor),
            cancel.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        if whole { addTongue() }
        if let still {
            let v = UIImageView(image: still)
            v.contentMode = .scaleAspectFit
            v.frame = view.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.insertSubview(v, at: 0)
            return
        }
        AVCaptureDevice.requestAccess(for: .video) { ok in
            Task { @MainActor in ok ? self.setUp() : self.finish(nil) }
        }
    }

    private func addTongue() {
        tongue.showsMenuAsPrimaryAction = true
        tongue.accessibilityIdentifier = "trans.tongue.pick"
        tongue.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tongue)
        NSLayoutConstraint.activate([
            tongue.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            tongue.centerYAnchor.constraint(equalTo: shutter.centerYAnchor),
            tongue.leadingAnchor.constraint(greaterThanOrEqualTo: shutter.trailingAnchor, constant: 12),
            tongue.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        sayTongue()
    }

    private func sayTongue() {
        let desk = TransDesk.shared, t = AppModel.shared.lang, now = desk.tongue
        func name(_ c: String) -> String { c == TransTongue.auto ? t.t("trans.tongue.auto") : TransTongue.name(c, zh: t.isZh) }
        func item(_ c: String) -> UIAction {
            UIAction(title: name(c), subtitle: c == TransTongue.auto ? t.t("trans.tongue.autoHow") : nil, state: c == now ? .on : .off) { [weak self] _ in
                desk.tongue = c
                self?.sayTongue()
            }
        }
        var c = UIButton.Configuration.filled()
        c.cornerStyle = .capsule
        c.baseBackgroundColor = UIColor.white.withAlphaComponent(now == TransTongue.auto ? 0.2 : 0.92)
        c.baseForegroundColor = now == TransTongue.auto ? .white : .black
        c.image = UIImage(systemName: "translate", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        c.imagePadding = 5
        c.attributedTitle = AttributedString(name(now), attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 15, weight: .semibold)]))
        c.titleLineBreakMode = .byTruncatingTail
        tongue.configuration = c
        tongue.accessibilityLabel = t.t("trans.tongue.pick") + " · " + name(now)
        tongue.menu = UIMenu(title: t.t("trans.tongue.pick"), children: [item(TransTongue.auto), UIMenu(options: .displayInline, children: TransTongue.choices.map(item))])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    private func setUp() {
        session.sessionPreset = .photo
        guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: dev),
              session.canAddInput(input), session.canAddOutput(output) else { finish(nil); return }
        session.addInput(input)
        session.addOutput(output)
        let p = AVCaptureVideoPreviewLayer(session: session)
        p.videoGravity = whole ? .resizeAspect : .resizeAspectFill          // 翻译：看到多少拍到多少
        p.frame = view.bounds
        view.layer.insertSublayer(p, at: 0)
        preview = p
        if whole { turn = AVCaptureDevice.RotationCoordinator(device: dev, previewLayer: p) }
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
    }

    @objc private func shoot() {
        if let still { finish(still); return }
        guard shutter.isEnabled, !whole || session.isRunning else { return }
        shutter.isEnabled = false
        if let a = turn?.videoRotationAngleForHorizonLevelCapture, let c = output.connection(with: .video), c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
        output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        if whole { preview?.connection?.isEnabled = false }          // 画面定住：拍到了
    }

    @objc private func quit() { finish(nil) }

    private func finish(_ img: UIImage?) {
        guard !finished else { return }
        finished = true
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.stopRunning() }
        done?(img)
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        Task { @MainActor in
            guard let data, let img = UIImage(data: data) else { self.finish(nil); return }
            if self.whole { self.finish(img); return }
            let flat = await DocumentFlattener.flatten(img)
            self.finish(flat)
        }
    }
}

/// 找纸的四个角（Vision DetectDocumentSegmentationRequest），透视拉正（CIPerspectiveCorrection）
enum DocumentFlattener {
    static func flatten(_ img: UIImage) async -> UIImage {
        let up = Capture.upright(img)
        guard let cg = up.cgImage else { return up }
        guard let obs = try? await DetectDocumentSegmentationRequest().perform(on: cg) else { return up }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        func vec(_ p: NormalizedPoint) -> CIVector { CIVector(cgPoint: CGPoint(x: p.x * w, y: p.y * h)) }
        let ci = CIImage(cgImage: cg)
        guard let f = CIFilter(name: "CIPerspectiveCorrection") else { return up }
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(vec(obs.topLeft), forKey: "inputTopLeft")
        f.setValue(vec(obs.topRight), forKey: "inputTopRight")
        f.setValue(vec(obs.bottomLeft), forKey: "inputBottomLeft")
        f.setValue(vec(obs.bottomRight), forKey: "inputBottomRight")
        guard let out = f.outputImage, let res = CIContext().createCGImage(out, from: out.extent) else { return up }
        // 拉出来太小（多半找错边了）就用原图
        if CGFloat(res.width) * CGFloat(res.height) < w * h * 0.15 { return up }
        return UIImage(cgImage: res)
    }
}

// ================================================================ 镜像文件夹：文件面板开在 iCloud 云盘那一层
struct FolderPickerView: UIViewControllerRepresentable {
    let done: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        p.allowsMultipleSelection = false
        p.directoryURL = URL(fileURLWithPath: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let done: (URL?) -> Void
        init(done: @escaping (URL?) -> Void) { self.done = done }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls.first) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done(nil) }
    }
}

// ================================================================ 看原图
struct OriginalsViewer: View {
    let paths: [String]
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SmartBar {
                Button(app.lang.t("common.close")) { dismiss() }.buttonStyle(SmartButtonStyle())
            } center: {
                BarTitle(text: app.lang.t("editor.original"))
            } right: {
                EmptyView()
            }
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(paths, id: \.self) { p in
                        if let img = app.attachments.image(p) {
                            Image(uiImage: img).resizable().scaledToFit()
                                .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
                        } else {
                            Text(app.lang.t("editor.originalMissing")).foregroundStyle(Color(Ink.text3)).padding(40)
                        }
                    }
                }
                .padding(16)
            }
            .background(DeskBackground())
        }
    }
}
