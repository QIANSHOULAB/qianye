import PhotosUI
import SwiftUI
import UIKit
import YiyeKit

// 388 翻译 · 照片那一页：中文直接画在照片原来那几行上。按住看原文，松手回中文；点一行弹小卡；双指放大。
// 等大脑的时候，认出来的行从上往下一行行亮。图是 TransPainter 画好的整张，这儿只管摆、翻、点。
// 403：拍一张排一张，底下一排小图是这一轮拍的，点哪张大图换哪张；程序照片只在换刀那行旁边贴小标签，点了出那把刀。

struct TransPhotoPage: View {
    let shot: TransShot
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var camera = false
    @State private var pick: PhotosPickerItem?

    private var t: Lang { app.lang }

    var body: some View {
        let d = TransDesk.shared
        VStack(spacing: 0) {
            SmartBar(centerInset: 104) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(Ink.accent)).hit44()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.t("bots.back"))
                .accessibilityIdentifier("trans.back")
            } center: {
                BarTitle(text: t.t("trans.photo"))
            } right: {
                Button(t.t("common.close")) { d.open = false }
                    .buttonStyle(SmartButtonStyle())
                    .accessibilityIdentifier("trans.close")
            }
            TransShotView(shot: shot).id(shot.id)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if d.roll.count > 1 { TransStrip() }
                HStack(spacing: 0) {
                    TransGrabButtons(camera: $camera, pick: $pick, onlyAlbum: true)
                    Spacer(minLength: 8)
                    Button(t.t("trans.shootAgain")) { TransGrab.shoot(app, $camera) }          // 前一张还在翻也能接着拍
                        .buttonStyle(TransMainStyle())
                        .accessibilityIdentifier("trans.shootAgain")
                }
                .padding(.leading, 8)
                .padding(.trailing, 14)
                .padding(.vertical, 6)
            }
            .background { TransDockBack() }
        }
        .modifier(TransGrab(camera: $camera, pick: $pick))
    }
}

// ================================================================ 底下那排小图
/// 这一轮拍的，最新的在最右边；不够一排就靠右摆，拇指近
private struct TransStrip: View {
    var body: some View {
        let d = TransDesk.shared
        ScrollViewReader { r in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(d.roll.enumerated()), id: \.element.id) { n, s in TransThumb(shot: s, n: n, on: s === d.shot).id(s.id) }
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 4)
            }
            .defaultScrollAnchor(.trailing)
            .onChange(of: d.shot?.id) { _, id in
                if let id { withAnimation(.easeOut(duration: 0.2)) { r.scrollTo(id) } }
            }
        }
    }
}

private struct TransThumb: View {
    let shot: TransShot
    let n: Int
    let on: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { TransDesk.shared.show(shot) } label: {
            ZStack {
                if let i = shot.small { Image(uiImage: i).resizable().scaledToFill() } else { Color(Ink.btnPressed) }
                if shot.busy { Color.black.opacity(shot.step == .waiting ? 0.45 : 0.3) }
                if shot.step == .reading || shot.step == .asking { ProgressView().tint(.white) }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(Ink.paperEdge), lineWidth: 0.5) }
            .overlay(alignment: .bottomTrailing) { badge.padding(3) }
            .padding(3)
            .overlay { if on { RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color(Ink.accent), lineWidth: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) { TransDesk.shared.drop(shot) } label: { Label(app.lang.t("trans.delete"), systemImage: "trash") }
        }
        .accessibilityLabel(app.lang.f("trans.thumb", n + 1) + " · " + app.lang.t(mark))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("trans.thumb.\(n)")
    }

    /// 右下角的小记号：排队是钟，好了是勾，没翻成是叹号；正在翻的中间转圈
    @ViewBuilder private var badge: some View {
        switch shot.step {
        case .waiting: sign("clock.fill", .white, .black.opacity(0.55))
        case .reading, .asking: EmptyView()
        case .done: sign("checkmark.circle.fill", .white, TransMainStyle.deep)
        case .failed: sign("exclamationmark.circle.fill", .white, Color(Ink.danger))
        }
    }

    private func sign(_ name: String, _ a: Color, _ b: Color) -> some View {
        Image(systemName: name).font(.system(size: 16, weight: .semibold)).symbolRenderingMode(.palette).foregroundStyle(a, b)
    }

    private var mark: String {
        switch shot.step {
        case .waiting: return "trans.mark.waiting"
        case .reading, .asking: return "trans.mark.running"
        case .done: return "trans.mark.done"
        case .failed: return "trans.mark.failed"
        }
    }
}

// ================================================================ 大图和它底下的
private struct TransShotView: View {
    let shot: TransShot
    @Environment(AppModel.self) private var app
    @State private var picked: Picked?
    /// 按住看过原文了：那句提示不再出来
    @AppStorage("yiye.transHeld") private var held = false

    private struct Picked: Equatable { var i: Int; var rect: CGRect }
    private var t: Lang { app.lang }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                picture.zIndex(1)
                under
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // ------------------------------------------------ 照片
    private var picture: some View {
        TransPicture(before: shot.face, after: shot.painted, lines: shot.lines, tags: shot.tags, waiting: shot.step == .asking, calm: app.demo != nil, picked: picked?.i,
                     say: { l in say(l) },
                     hold: { on in
                         if on { drop(); if app.demo == nil { held = true } }
                     },
                     tap: { i, rect in
                         withAnimation(.easeOut(duration: 0.15)) {
                             picked = i.flatMap { n in picked?.i == n || !answers(n) ? nil : Picked(i: n, rect: rect) }
                         }
                     })
            .overlay { card }
    }

    private func say(_ l: TransLine) -> String {
        guard let r = shot.entry?.reply else { return l.text }
        if r.tagged { return r.tool(line: l.i, text: l.text).map { $0.tool + "。" + $0.what } ?? l.text }
        return (r.line(l.i)?.zh).map { $0 + "。" + l.text } ?? l.text
    }

    /// 点这一行有没有东西好看。程序照片上只有说到刀的行有，坐标、主轴那些点了没反应
    private func answers(_ i: Int) -> Bool {
        guard let r = shot.entry?.reply, let l = shot.lines.first(where: { $0.i == i }) else { return false }
        return !r.tagged || r.tool(line: i, text: l.text) != nil
    }

    private func drop() {
        if picked != nil { withAnimation(.easeOut(duration: 0.12)) { picked = nil } }
    }

    /// 小卡贴着那一行：在上半截放下面，在下半截放上面
    @ViewBuilder private var card: some View {
        if let p = picked, let line = shot.lines.first(where: { $0.i == p.i }) {
            GeometryReader { g in
                let low = p.rect.midY > g.size.height * 0.55
                VStack(spacing: 0) {
                    if low { Spacer(minLength: 0) }
                    Group {
                        if let r = shot.entry?.reply, r.tagged, let tool = r.tool(line: p.i, text: line.text) {
                            TransToolCard(tool: tool, popped: true).modifier(TransCardFace())
                        } else {
                            TransLineCard(line: line, zh: shot.entry?.reply.line(p.i))
                        }
                    }
                    if !low { Spacer(minLength: 0) }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(low ? .bottom : .top, low ? max(8, g.size.height - p.rect.minY + 8) : max(8, p.rect.maxY + 8))
            }
            .transition(.opacity)
        }
    }

    // ------------------------------------------------ 照片底下
    @ViewBuilder private var under: some View {
        let d = TransDesk.shared
        if shot.step == .waiting {
            HStack(spacing: 10) {
                Image(systemName: "clock").font(.system(size: 15)).foregroundStyle(Color(Ink.text3))
                Text(t.f("trans.wait.line", d.place(shot))).font(.system(size: 15)).foregroundStyle(Color(Ink.text2))
            }
            .frame(minHeight: 32)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("trans.queued")
        } else if shot.step == .reading {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(t.t("trans.wait.reading")).font(.system(size: 15)).foregroundStyle(Color(Ink.text2))
            }
            .frame(minHeight: 32)
        } else if shot.step == .asking {
            TransWaiting(road: shot.road ?? .api, photo: true)
        } else if let x = shot.trouble {
            TransTroubleLines(trouble: x, again: { d.retry(shot) })
        } else if let e = shot.entry {
            VStack(alignment: .leading, spacing: 0) {
                TransTongueLine(entry: e)
                TransActions(entry: e, album: { d.album(shot) }, again: { d.retry(shot) })
                if !held && !e.reply.blocks.isEmpty {
                    Text(t.t(e.reply.tagged ? "trans.photo.hintTools" : "trans.photo.hint")).font(.system(size: 13)).foregroundStyle(Color(Ink.text3)).padding(.top, 2)
                }
                TransToolsBlock(tools: e.reply.cnc)
                TransTermsBlock(terms: e.reply.terms, all: e.reply.isCNC)
                if e.reply.tagged { EmptyView() } else if e.by == .system && !e.reply.blocks.isEmpty { pairs(e) } else { whole(e) }
            }
        }
    }

    /// 整页译文：照片上字小，想顺着读的在这儿读
    private func whole(_ e: TransEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TransHead(text: t.t("trans.whole"))
            TransTextBox(text: .constant(e.reply.text), name: "trans.result", size: TransType.body(app), menu: t.t("trans.addWord"))
        }
        .padding(.top, 26)
    }

    /// 系统翻译顶的：一行原文一行译文，对着看
    private func pairs(_ e: TransEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TransHead(text: t.t("trans.whole"))
            ForEach(e.lines) { l in
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.text).font(.system(size: 13)).foregroundStyle(Color(Ink.text3))
                    Text(e.reply.line(l.i)?.zh ?? l.text).font(.system(size: 17)).foregroundStyle(Color(Ink.text))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 26)
    }

}

/// 点一行弹的小卡：原文、中文、一句白话
struct TransLineCard: View {
    let line: TransLine
    let zh: TransZh?
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TransTextBox(text: .constant(line.text), name: "trans.card.from", size: 15, color: Ink.text2, menu: app.lang.t("trans.addWord"))
            if let zh {
                Text(zh.zh)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color(Ink.text))
                    .accessibilityIdentifier("trans.card.to")
                if !zh.note.isEmpty {
                    Text(zh.note)
                        .font(.system(size: 15))
                        .foregroundStyle(Color(Ink.text2))
                        .accessibilityIdentifier("trans.card.note")
                }
            }
        }
        .modifier(TransCardFace())
    }
}

/// 浮在照片上的小卡长什么样
struct TransCardFace: ViewModifier {
    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: 420, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(Ink.paper))
                    .shadow(color: Color.black.opacity(0.22), radius: 12, x: 0, y: 4)
            }
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(Ink.paperEdge), lineWidth: 0.75) }
    }
}

// ================================================================ 两层图：底下原图，上面画好中文的
struct TransPicture: UIViewRepresentable {
    let before: UIImage
    let after: UIImage?
    let lines: [TransLine]
    /// 程序照片上的小标签（after 那张图的像素）
    let tags: [TransTag]
    /// 在等大脑：一行行亮
    let waiting: Bool
    /// 截图、UI 测试：不放循环的动画
    let calm: Bool
    let picked: Int?
    /// 读屏念这一行的什么
    let say: (TransLine) -> String
    let hold: (Bool) -> Void
    let tap: (Int?, CGRect) -> Void

    func makeUIView(context: Context) -> TransPictureView { TransPictureView() }

    func updateUIView(_ v: TransPictureView, context: Context) {
        v.calm = calm
        v.say = say
        v.hold = hold
        v.pick = tap
        v.show(before, lines)
        v.cover(after, tags)
        v.wait(waiting)
        v.mark(picked)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TransPictureView, context: Context) -> CGSize? {
        let w = proposal.width ?? UIScreen.main.bounds.width
        guard w.isFinite, w > 1, before.size.width > 0 else { return nil }
        return CGSize(width: w, height: (w * before.size.height / before.size.width).rounded())
    }
}

final class TransPictureView: UIScrollView, UIScrollViewDelegate {
    var calm = false
    var say: (TransLine) -> String = { $0.text }
    var hold: (Bool) -> Void = { _ in }
    var pick: (Int?, CGRect) -> Void = { _, _ in }

    /// 放大缩小的是它：两层图、亮着的行、点中的框
    private let stage = UIView()
    private let under = UIImageView()
    private let over = UIImageView()
    private let glow = CALayer()
    private let ring = CALayer()
    private var lines: [TransLine] = []
    private var tags: [TransTag] = []
    private var waiting = false
    private var marked: Int?
    private var laid = CGSize.zero

    init() {
        super.init(frame: .zero)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 5
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        panGestureRecognizer.isEnabled = false                   // 没放大时上下滑归整页
        accessibilityIdentifier = "trans.picture"
        for v in [under, over] { v.contentMode = .scaleToFill; stage.addSubview(v) }
        over.isHidden = true
        ring.isHidden = true
        ring.borderWidth = 1.5
        stage.layer.addSublayer(glow)
        stage.layer.addSublayer(ring)
        addSubview(stage)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        press.minimumPressDuration = 0.25
        addGestureRecognizer(press)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    // ------------------------------------------------ 摆
    func show(_ img: UIImage, _ rows: [TransLine]) {
        if under.image !== img { under.image = img }
        guard rows != lines else { return }
        lines = rows
        boxes()
    }

    /// 画好的那张盖上去：刚等来的从上往下揭开，翻旧账的直接摆
    func cover(_ img: UIImage?, _ marks: [TransTag]) {
        guard over.image !== img else { return }
        tags = marks
        defer { names() }                                        // 有译文了：读屏念的也换
        let fresh = over.image == nil && waiting && !calm
        over.image = img
        over.isHidden = img == nil
        over.alpha = 1
        if fresh && img != nil { unveil() }
    }

    func wait(_ on: Bool) {
        guard on != waiting else { return }
        waiting = on
        light()
    }

    func mark(_ i: Int?) {
        guard i != marked else { return }
        marked = i
        circle()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1, bounds.size != laid else { return }
        zoomScale = 1
        laid = bounds.size
        stage.frame = CGRect(origin: .zero, size: laid)
        under.frame = stage.bounds
        over.frame = stage.bounds
        contentSize = laid
        boxes()
    }

    /// 一行一个框（歪着拍的，框也歪着）
    private func place(_ b: CALayer, on l: TransLine) {
        let s = TransSpot(l, width: Double(laid.width), height: Double(laid.height)), pad = s.h * 0.14
        let p = s.point(-pad, -pad)
        b.setAffineTransform(.identity)
        b.anchorPoint = .zero
        b.bounds = CGRect(x: 0, y: 0, width: s.w + pad * 2, height: s.h + pad * 2)
        b.position = CGPoint(x: p.x, y: p.y)
        b.cornerRadius = min(5, s.h * 0.3)
        b.setAffineTransform(CGAffineTransform(rotationAngle: s.tilt))
    }

    private func boxes() {
        guard laid.width > 1 else { return }
        still {
            glow.sublayers?.forEach { $0.removeFromSuperlayer() }
            glow.frame = CGRect(origin: .zero, size: laid)
            let ink = Ink.accent.resolvedColor(with: traitCollection).withAlphaComponent(0.3).cgColor
            for l in lines {
                let b = CALayer()
                place(b, on: l)
                b.backgroundColor = ink
                b.opacity = 0
                glow.addSublayer(b)
            }
        }
        light()
        circle()
        names()
    }

    /// 读屏、UI 测试认得的：一行一个，小标签也一个一个
    private func names() {
        guard laid.width > 1 else { return }
        func spot(_ id: String, _ say: String, _ r: CGRect) -> UIAccessibilityElement {
            let e = UIAccessibilityElement(accessibilityContainer: stage)
            e.accessibilityIdentifier = id
            e.accessibilityLabel = say
            e.accessibilityTraits = .button
            e.accessibilityFrameInContainerSpace = r
            return e
        }
        stage.accessibilityElements = lines.map { spot("trans.line.\($0.i)", say($0), around(TransSpot($0, width: Double(laid.width), height: Double(laid.height)))) }
            + tags.map { spot("trans.tag.\($0.i)", $0.text, around(here($0))) }
    }

    /// 小标签换成眼前这张图上的尺寸
    private func here(_ t: TransTag) -> TransSpot {
        guard let w = over.image?.size.width, w > 0 else { return t.spot }
        let k = Double(laid.width / w), s = t.spot
        return TransSpot(x: s.x * k, y: s.y * k, w: s.w * k, h: s.h * k, tilt: s.tilt)
    }

    /// 等着的时候从上往下一行行亮过去，慢慢地，循环
    private func light() {
        let rows = glow.sublayers ?? []
        still {
            for b in rows { b.removeAllAnimations(); b.opacity = 0 }
            guard waiting, !rows.isEmpty else { return }
            if calm {
                for (k, b) in rows.enumerated() { b.opacity = k < rows.count / 2 ? 0.35 : (k == rows.count / 2 ? 1 : 0) }
                return
            }
            let tail = 1.6, cycle = min(7, 1.2 + Double(rows.count) * 0.14) + tail
            for (k, b) in rows.enumerated() {
                let on = Double(k) / Double(rows.count) * (cycle - tail)
                let a = CAKeyframeAnimation(keyPath: "opacity")
                a.values = [0, 0, 1, 0.3, 0]
                let beats: [Double] = [0, on / cycle, (on + 0.25) / cycle, (on + 1) / cycle, 1]
                a.keyTimes = beats.map { NSNumber(value: $0) }
                a.duration = cycle
                a.repeatCount = .infinity
                a.isRemovedOnCompletion = false                  // 切出去再回来还亮着
                b.add(a, forKey: "light")
            }
        }
    }

    private func circle() {
        still {
            guard let i = marked, let l = lines.first(where: { $0.i == i }), laid.width > 1 else { ring.isHidden = true; return }
            place(ring, on: l)
            ring.borderColor = Ink.accent.resolvedColor(with: traitCollection).cgColor
            ring.isHidden = false
        }
    }

    private func unveil() {
        guard laid.height > 1 else { return }
        let h = laid.height, m = CAGradientLayer()
        m.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        m.locations = [0, 0.8, 1]
        m.frame = CGRect(x: 0, y: 0, width: laid.width, height: h * 1.25)
        over.layer.mask = m
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated { if self?.over.layer.mask === m { self?.over.layer.mask = nil } }
        }
        let a = CABasicAnimation(keyPath: "position.y")
        a.fromValue = -h * 0.625
        a.toValue = h * 0.625
        a.duration = 0.8
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        m.add(a, forKey: "down")
        CATransaction.commit()
    }

    /// 图层默认改什么都带动画：这儿不要
    private func still(_ run: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        run()
        CATransaction.commit()
    }

    /// 斜着那一条的外框（没放大时的坐标）
    private func around(_ s: TransSpot) -> CGRect {
        let ps = [s.point(0, 0), s.point(s.w, 0), s.point(0, s.h), s.point(s.w, s.h)]
        let xs = ps.map(\.x), ys = ps.map(\.y)
        let x0 = xs.min() ?? 0, y0 = ys.min() ?? 0
        return CGRect(x: x0, y: y0, width: (xs.max() ?? 0) - x0, height: (ys.max() ?? 0) - y0)
    }

    // ------------------------------------------------ 点、按住、放大
    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard laid.width > 1 else { return }
        let p = g.location(in: stage), x = Double(p.x / laid.width), y = Double(p.y / laid.height)
        let spot: TransSpot, i: Int
        if over.alpha > 0, let img = over.image, let k = TransTag.hit(x, y, tags: tags, width: Double(img.size.width), height: Double(img.size.height)),
           let t = tags.first(where: { $0.i == k }) {
            (spot, i) = (here(t), k)
        } else if let k = TransPlan.hit(x, y, lines: lines, width: Double(laid.width), height: Double(laid.height)), let l = lines.first(where: { $0.i == k }) {
            (spot, i) = (TransSpot(l, width: Double(laid.width), height: Double(laid.height)), k)
        } else { pick(nil, .zero); return }
        let r = stage.convert(around(spot), to: self).offsetBy(dx: -bounds.minX, dy: -bounds.minY)
        pick(i, r.intersection(CGRect(origin: .zero, size: bounds.size)))
    }

    @objc private func pressed(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began:
            guard over.image != nil else { return }
            UIView.animate(withDuration: 0.1) { self.over.alpha = 0 }
            hold(true)
        case .ended, .cancelled, .failed:
            guard over.alpha < 1 else { return }
            UIView.animate(withDuration: 0.16) { self.over.alpha = 1 }
            hold(false)
        default: break
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { stage }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { pick(nil, .zero) }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { panGestureRecognizer.isEnabled = zoomScale > 1.01 }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { pick(nil, .zero) }
}
