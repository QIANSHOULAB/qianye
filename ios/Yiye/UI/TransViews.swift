import AVFoundation
import PhotosUI
import SwiftUI
import Translation
import UIKit
import UIKit.UIGestureRecognizerSubclass
import YiyeKit

// 388 翻译：工具箱里那一格打开的整页。就一张纸：原文、一道细线、译文、几个小图标；底下一排是拇指够得着的：说、拍、相册、一个主按钮。
// 干活的在 TransDesk；照片那一页在 TransPhoto.swift，翻过的、车间方言库在 TransLists.swift。

struct TransScreen: View {
    @Environment(\.scenePhase) private var scene

    var body: some View {
        @Bindable var d = TransDesk.shared
        NavigationStack(path: $d.path) {
            TransHome()
                .transPage()
                .navigationDestination(for: TransRoute.self) { r in
                    TransRoutePage(route: r).transPage()
                }
        }
        .tint(Color(Ink.accent))
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, d.listing ? 0 : 56) }           // 别盖住底下那排
        .translationTask(d.packConfig) { session in await TransDesk.shared.packRun(session) }
        .onAppear { d.opened() }
        .onDisappear { if !d.open { d.closed() } }
        .onChange(of: scene) { _, now in if now == .active { d.lookAtClip() } }                     // 去别处拷了字再回来
    }
}

private struct TransRoutePage: View {
    let route: TransRoute

    var body: some View {
        switch route {
        case .photo:
            if let s = TransDesk.shared.shot { TransPhotoPage(shot: s).id(s.id) } else { Color.clear }
        case .history: TransHistoryPage()
        case .dialect: TransDialectPage()
        }
    }
}

private extension View {
    /// 系统导航栏藏起来（顶上自己画），底下是纸
    func transPage() -> some View {
        toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden()
            .background(PaperBackground().ignoresSafeArea())
    }
}

/// 字号跟着设置里的小、中、大走
enum TransType {
    @MainActor static func body(_ app: AppModel) -> CGFloat { EditorMetrics.of(app.settings.fontSize).size }
    @MainActor static func big(_ app: AppModel) -> CGFloat { body(app) + 4 }
}

// ---------------------------------------------------------------- 主页
struct TransHome: View {
    @Environment(AppModel.self) private var app
    @State private var typing = false

    private var t: Lang { app.lang }

    var body: some View {
        let d = TransDesk.shared, mic = TransMic.shared
        let writing = mic.on || (d.road == nil && d.shown == nil && d.trouble == nil)
        VStack(spacing: 0) {
            SmartBar(centerInset: 104) {
                Button { go(.history) } label: { Image(systemName: "clock") }
                    .buttonStyle(SmartButtonStyle())
                    .accessibilityLabel(t.t("trans.history"))
                    .accessibilityIdentifier("trans.history")
                Button { go(.dialect) } label: { Image(systemName: "character.book.closed") }
                    .buttonStyle(SmartButtonStyle())
                    .accessibilityLabel(t.t("trans.dialect"))
                    .accessibilityIdentifier("trans.dialect")
            } center: {
                BarTitle(text: t.t("tools.trans"))
            } right: {
                Button(t.t("common.close")) { typing = false; d.open = false }
                    .buttonStyle(SmartButtonStyle())
                    .accessibilityIdentifier("trans.close")
            }
            Group {
                if writing { writer(d, mic) } else { answer(d) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { TransDock(typing: $typing) }
    }

    private func go(_ r: TransRoute) {
        typing = false
        TransDesk.shared.path.append(r)
    }

    // ------------------------------------------------ 写
    private func writer(_ desk: TransDesk, _ mic: TransMic) -> some View {
        @Bindable var d = desk
        let big = TransType.big(app)
        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                TransTextBox(text: $d.draft, name: "trans.input", size: big, editable: true, hint: t.t("trans.placeholder"),
                             inset: UIEdgeInsets(top: 18, left: 20, bottom: 18, right: 48), focused: $typing, menu: t.t("trans.addWord"))
                    .opacity(mic.on ? 0 : 1)
                    .accessibilityHidden(mic.on)
                if mic.on { hearing(mic, big) }
            }
            .overlay(alignment: .topTrailing) {
                if !d.draft.isEmpty && !mic.on {
                    Button { d.fresh() } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(Color(Ink.text3)).hit44()
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 7)
                    .padding(.trailing, 4)
                    .accessibilityLabel(t.t("trans.clear"))
                    .accessibilityIdentifier("trans.clear")
                }
            }
            if d.draft.isEmpty && !typing && !mic.on && (d.pack == .missing || d.pack == .fetching) { packLine(d) }
        }
    }

    /// 按着说：听到的字边说边出来
    private func hearing(_ mic: TransMic, _ big: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(mic.text.isEmpty ? t.t(mic.phase == .warming ? "trans.mic.warming" : "trans.mic.listening") : mic.text)
                .font(.system(size: big))
                .lineSpacing(big * 0.3)
                .foregroundStyle(Color(mic.text.isEmpty ? Ink.text3 : Ink.text))
                .accessibilityIdentifier("trans.heard")
            if let n = mic.note {
                Text(n).font(.system(size: 13)).foregroundStyle(Color(Ink.text3))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 没网时靠手机自己的离线包：没下过才提一句，下完就没这行了
    private func packLine(_ d: TransDesk) -> some View {
        HStack(spacing: 8) {
            Text(t.t("trans.pack"))
                .font(.system(size: 13))
                .foregroundStyle(Color(Ink.text3))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if d.pack == .fetching {
                ProgressView().controlSize(.small).frame(minWidth: 44, minHeight: 44)
            } else {
                Button(t.t("trans.pack.get")) { d.fetchPack() }
                    .buttonStyle(PlainTextButtonStyle())
                    .accessibilityIdentifier("trans.pack.get")
            }
        }
        .padding(.horizontal, 20)
    }

    // ------------------------------------------------ 看
    private func answer(_ d: TransDesk) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TransTextBox(text: .constant(d.draft), name: "trans.source", size: TransType.body(app), color: Ink.text2, lines: 4,
                             menu: t.t("trans.addWord"), tap: { d.edit() })
                Rectangle().fill(Color(Ink.rule)).frame(height: 0.5).padding(.vertical, 14)
                if let road = d.road {
                    TransWaiting(road: road)
                } else if let e = d.shown {
                    TransTextBox(text: .constant(e.reply.text), name: "trans.result", size: TransType.big(app), weight: .medium, menu: t.t("trans.addWord"))
                    TransActions(entry: e, again: { d.go() })
                    TransToolsBlock(tools: e.reply.cnc, lines: e.source.components(separatedBy: "\n")).id(e.id)
                    TransTermsBlock(terms: e.reply.terms).id(e.id)
                } else if let x = d.trouble {
                    TransTroubleLines(trouble: x)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

// ---------------------------------------------------------------- 几块共用的
/// 等大脑：一个小圈，一句走到哪了
struct TransWaiting: View {
    let road: TransRoad
    var photo = false
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(app.lang.t(key)).font(.system(size: 15)).foregroundStyle(Color(Ink.text2))
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trans.waiting")
    }

    private var key: String {
        switch road {
        case .api: return photo ? "trans.wait.photo" : "trans.wait.api"
        case .butler: return "trans.wait.butler"
        case .system: return "trans.wait.system"
        }
    }
}

/// 没翻成：一句话，底下小字写两条路各卡在哪
struct TransTroubleLines: View {
    let trouble: TransTrouble

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(trouble.words)
                .font(.system(size: 17))
                .foregroundStyle(Color(Ink.text))
                .accessibilityIdentifier("trans.trouble")
            if !trouble.detail.isEmpty {
                Text(trouble.detail).font(.system(size: 13)).foregroundStyle(Color(Ink.text3))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 译文底下那一排：复制、朗读、存便签（照片多一个存相册），右边一行小字：谁翻的
struct TransActions: View {
    let entry: TransEntry
    var album: (() -> Void)?
    /// 系统翻译顶的：再问一次大脑
    var again: (() -> Void)?
    @Environment(AppModel.self) private var app

    var body: some View {
        let d = TransDesk.shared, voice = TransVoice.shared, text = entry.reply.text
        HStack(spacing: 0) {
            icon("doc.on.doc", "trans.copy") { d.copy(text) }
            icon(voice.saying == text ? "stop.fill" : "speaker.wave.2", voice.saying == text ? "trans.hush" : "trans.speak") { voice.toggle(text, app: app) }
            icon(d.noted(entry) ? "checkmark" : "note.text.badge.plus", "trans.note", on: d.noted(entry)) { d.note(entry) }
            if let album { icon("square.and.arrow.down", "trans.album", run: album) }
            Spacer(minLength: 8)
            Text(app.lang.t(by))
                .font(.system(size: 12))
                .foregroundStyle(Color(Ink.text3))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("trans.by")
            if entry.by == .system, let again {
                Button(app.lang.t("trans.again"), action: again)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(Ink.accent))
                    .buttonStyle(.plain)
                    .padding(.leading, 10)
                    .hit44()
                    .accessibilityIdentifier("trans.again")
            }
        }
        .padding(.leading, -12)                                 // 图标的左边对齐上面的字
        .padding(.top, 6)
    }

    private func icon(_ symbol: String, _ key: String, on: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color(Ink.accent))
                .hit44()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(app.lang.t(key))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(key)
    }

    private var by: String {
        switch entry.by {
        case .api: return "trans.by.api"
        case .butler: return "trans.by.butler"
        case .system: return entry.offline == false ? "trans.by.systemOnline" : "trans.by.system"
        }
    }
}

/// 小标题：跟设置页的分组标题一个样
struct TransHead: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color(Ink.text3))
            .accessibilityAddTraits(.isHeader)
    }
}

/// 「这几把刀在干嘛」：一把刀一行，点开看原来的注释
struct TransToolsBlock: View {
    let tools: [TransTool]
    let lines: [String]
    @Environment(AppModel.self) private var app
    @State private var opened: Set<Int> = []

    var body: some View {
        if !tools.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                TransHead(text: app.lang.t("trans.tools")).padding(.bottom, 4)
                ForEach(tools.indices, id: \.self) { n in
                    row(n, tools[n])
                    if n < tools.count - 1 { Rectangle().fill(Color(Ink.rule)).frame(height: 0.5) }
                }
            }
            .padding(.top, 26)
        }
    }

    private func row(_ n: Int, _ x: TransTool) -> some View {
        let origin = x.origins(in: lines), open = opened.contains(n)
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { if open { opened.remove(n) } else { opened.insert(n) } }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if !x.tool.isEmpty {
                    Text(x.tool)
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(Ink.accent))
                        .frame(minWidth: 40, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(x.what).font(.system(size: 17)).foregroundStyle(Color(Ink.text))
                    if !x.why.isEmpty { Text(x.why).font(.system(size: 13)).foregroundStyle(Color(Ink.text2)) }
                    if open {
                        ForEach(origin.indices, id: \.self) { k in
                            Text(origin[k]).font(.system(size: 13, design: .monospaced)).foregroundStyle(Color(Ink.text3))
                        }
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if !origin.isEmpty {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(Ink.text3))
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
            }
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!origin.isEmpty)
        .accessibilityIdentifier("trans.tool.\(n)")
    }
}

/// 大脑碰到的新行话：点一下收进车间方言库，以后都照这个说
struct TransTermsBlock: View {
    let terms: [TransTerm]
    @Environment(AppModel.self) private var app
    /// 打开时库里还没有的那几条：收了就打勾，不当场消失
    @State private var offered: [TransTerm]?

    var body: some View {
        let d = TransDesk.shared
        let list = offered ?? d.dialect.fresh(terms)
        let left = d.dialect.fresh(list)
        Group {
            if !list.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        TransHead(text: app.lang.t("trans.terms"))
                        Spacer(minLength: 8)
                        if left.isEmpty {
                            Text(app.lang.t("trans.terms.kept")).font(.system(size: 13)).foregroundStyle(Color(Ink.text3)).frame(minHeight: 44)
                        } else {
                            Button(app.lang.t("trans.terms.keep")) { d.learn(left) }
                                .buttonStyle(PlainTextButtonStyle())
                                .accessibilityIdentifier("trans.keep")
                        }
                    }
                    ForEach(list, id: \.self) { x in row(x, kept: !left.contains(x), alone: list.count == 1) }
                }
                .padding(.top, 16)
            }
        }
        .onAppear { if offered == nil { offered = d.dialect.fresh(terms) } }
    }

    private func row(_ x: TransTerm, kept: Bool, alone: Bool) -> some View {
        Button { TransDesk.shared.learn([x]) } label: {
            HStack(spacing: 8) {
                Text(x.from).foregroundStyle(Color(Ink.text))
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(Ink.text3))
                Text(x.to).foregroundStyle(Color(Ink.text))
                Spacer(minLength: 4)
                if !alone || kept {
                    Image(systemName: kept ? "checkmark" : "plus.circle")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(Color(kept ? Ink.text3 : Ink.accent))
                        .frame(width: 24)
                }
            }
            .font(.system(size: 17))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!kept)
    }
}

// ---------------------------------------------------------------- 底下那一排
struct TransDock: View {
    @Binding var typing: Bool
    @Environment(AppModel.self) private var app
    /// 手指按着话筒没有。系统弹窗打断、手指滑走，它自己会归位
    @GestureState private var pressing = false
    @State private var camera = false
    @State private var pick: PhotosPickerItem?

    private var t: Lang { app.lang }

    var body: some View {
        let d = TransDesk.shared, mic = TransMic.shared
        HStack(spacing: 0) {
            micButton(mic)                                       // 一直排第一个：按着的时候别的都收起来，它不动
            if mic.on {
                LevelBars(levels: mic.levels, live: mic.phase == .listening)
                    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                    .clipped()
                    .accessibilityHidden(true)
            } else {
                Button { mic.flip(app) } label: {
                    Text(mic.lang == "zh-CN" ? "中" : "EN")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(Ink.text2))
                        .frame(width: 40, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.leading, -5)                          // 挨着话筒：它管的是话筒听哪种话
                .accessibilityLabel(t.t(mic.lang == "zh-CN" ? "trans.mic.zh" : "trans.mic.en"))
                .accessibilityIdentifier("trans.mic.lang")
                TransGrabButtons(camera: $camera, pick: $pick)
                Spacer(minLength: 8)
                main(d)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .padding(.vertical, 6)
        .background { TransDockBack() }
        .modifier(TransGrab(camera: $camera, pick: $pick))
    }

    private func micButton(_ mic: TransMic) -> some View {
        Image(systemName: mic.on ? "mic.fill" : "mic")
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(Color(mic.on ? Ink.danger : Ink.text2))
            .frame(width: 44, height: 44)
            .background { Circle().fill(Color(Ink.btnPressed).opacity(mic.on ? 1 : 0)) }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).updating($pressing) { _, now, _ in now = true })
            .onChange(of: pressing) { _, down in
                if down { mic.press(app) } else { mic.release(app) { TransDesk.shared.heard($0) } }
            }
            .accessibilityLabel(t.t("trans.mic"))
            .accessibilityIdentifier("trans.mic")
            .accessibilityAddTraits(.isButton)
    }

    /// 一个主按钮：有字是「翻译」，空着、剪贴板里有新的字就是「粘贴」，翻完是「再来一条」
    @ViewBuilder private func main(_ d: TransDesk) -> some View {
        if d.road != nil {
            Button(t.t("common.cancel")) { d.edit() }
                .buttonStyle(TransMainStyle(quiet: true))
                .accessibilityIdentifier("trans.cancel")
        } else if d.trouble != nil {
            Button(t.t("trans.again")) { d.go() }
                .buttonStyle(TransMainStyle())
                .accessibilityIdentifier("trans.retry")
        } else if d.clip && (d.shown != nil || d.draft.isEmpty) {
            paste(d)
        } else if d.shown != nil {
            Button(t.t("trans.next")) { d.fresh() }
                .buttonStyle(TransMainStyle())
                .accessibilityIdentifier("trans.next")
        } else {
            Button(t.t("trans.go")) { typing = false; d.go() }
                .buttonStyle(TransMainStyle())
                .disabled(d.draft.trimmed.isEmpty)
                .accessibilityIdentifier("trans.go")
        }
    }

    /// 系统那颗粘贴按钮：点了就是同意，不弹「允许粘贴」
    @ViewBuilder private func paste(_ d: TransDesk) -> some View {
        if app.demo != nil {
            Button { typing = false; d.paste(DemoTrans.clip) } label: { Label(t.t("trans.paste"), systemImage: "doc.on.clipboard") }
                .buttonStyle(TransMainStyle())
                .accessibilityIdentifier("trans.paste")
        } else {
            PasteButton(payloadType: String.self) { strings in
                let s = strings.joined(separator: "\n")
                Task { @MainActor in typing = false; TransDesk.shared.paste(s) }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(TransMainStyle.deep)
            .accessibilityIdentifier("trans.paste")
        }
    }
}

/// 底栏的底：跟小书童输入框那条一样，渐变 + 上面一道细线
struct TransDockBack: View {
    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(Ink.barTop), Color(Ink.barBottom)], startPoint: .top, endPoint: .bottom)
            Rectangle().fill(Color(Ink.barLine)).frame(height: 0.5)
        }
        .ignoresSafeArea(edges: .bottom)
    }
}

/// 主按钮：44 高的胶囊，戴着手套也好按
struct TransMainStyle: ButtonStyle {
    var quiet = false

    /// 深浅两套都用浅色那套的重点色：暗色里的重点色太亮，白字压不住
    @MainActor static var deep: Color { Color(Ink.accent.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))) }

    func makeBody(configuration: Configuration) -> some View { Face(quiet: quiet, pressed: configuration.isPressed, label: configuration.label) }

    private struct Face: View {
        let quiet: Bool
        let pressed: Bool
        let label: ButtonStyleConfiguration.Label
        @Environment(\.isEnabled) private var enabled
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            label
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(quiet ? Color(Ink.text) : Color.white)
                .padding(.horizontal, 20)
                .frame(minWidth: 96, minHeight: 44)
                .background { Capsule().fill(quiet ? Color(scheme == .dark ? Ink.btnTop : Ink.btnPressed) : TransMainStyle.deep) }
                .opacity(enabled ? (pressed ? 0.75 : 1) : 0.35)
                .contentShape(Capsule())
                .animation(.easeOut(duration: 0.15), value: pressed)
        }
    }
}

// ---------------------------------------------------------------- 拍、挑照片（主页、照片页共用）
struct TransGrabButtons: View {
    @Binding var camera: Bool
    @Binding var pick: PhotosPickerItem?
    /// 照片页上主按钮就是「再拍一张」，这儿只剩相册
    var onlyAlbum = false
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 0) {
            if !onlyAlbum {
                Button { TransGrab.shoot(app, $camera) } label: { face("camera") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.lang.t("trans.camera"))
                    .accessibilityIdentifier("trans.camera")
            }
            if app.demo != nil {
                Button { DemoTrans.snap() } label: { face("photo") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.lang.t("trans.album.pick"))
                    .accessibilityIdentifier("trans.photos")
            } else {
                PhotosPicker(selection: $pick, matching: .images) { face("photo") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.lang.t("trans.album.pick"))
                    .accessibilityIdentifier("trans.photos")
            }
        }
    }

    private func face(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(Color(Ink.text2)).hit44()
    }
}

struct TransGrab: ViewModifier {
    @Binding var camera: Bool
    @Binding var pick: PhotosPickerItem?
    @Environment(AppModel.self) private var app

    /// 按了相机。没给过权限的：提一句，带「去设置」
    @MainActor static func shoot(_ app: AppModel, _ camera: Binding<Bool>) {
        if app.demo != nil { DemoTrans.snap(); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted:
            app.show(app.lang.t("trans.cameraDenied"), action: app.lang.t("voice.openSettings"), seconds: 6) {
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            }
        default: camera.wrappedValue = true
        }
    }

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $camera) {
                FallbackCamera(done: { img in
                    camera = false
                    if let img { TransDesk.shared.start(img) }
                }, whole: true)
                .ignoresSafeArea()
            }
            .onChange(of: pick) { _, item in
                guard let item else { return }
                pick = nil
                Task {
                    if let d = try? await item.loadTransferable(type: Data.self), let img = await TransCook.open(d) {
                        TransDesk.shared.start(img)
                    } else {
                        app.show(app.lang.t("trans.badPhoto"))
                    }
                }
            }
    }
}

// ---------------------------------------------------------------- 能选字的一块字
/// 写字、看字都用它：长按一个英文词，菜单最前面多一项「加进生词」。看字时自己撑开高度，写字时占满、里头滚
struct TransTextBox: UIViewRepresentable {
    @Binding var text: String
    let name: String
    var size: CGFloat = 17
    var weight: UIFont.Weight = .regular
    var color: UIColor = Ink.text
    var editable = false
    /// 最多几行（0 = 全显示）
    var lines = 0
    /// 空着时的灰字
    var hint = ""
    var inset = UIEdgeInsets.zero
    var focused: Binding<Bool> = .constant(false)
    /// 「加进生词」那几个字；空 = 不加这一项
    var menu = ""
    var tap: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> TransTextView {
        let v = TransTextView(frame: .zero, textContainer: nil)
        Probe388.watch()
        Probe388.log("make \(name)")
        v.backgroundColor = .clear
        v.textContainer.lineFragmentPadding = 0
        v.adjustsFontForContentSizeCategory = false
        v.isEditable = editable
        v.isSelectable = true
        v.isScrollEnabled = editable
        v.alwaysBounceVertical = editable
        v.keyboardDismissMode = .interactive
        v.accessibilityIdentifier = name
        v.delegate = context.coordinator
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if tap != nil {
            let g = TransTap(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
            g.cancelsTouchesInView = false
            g.delegate = context.coordinator
            v.addGestureRecognizer(g)
        }
        return v
    }

    func updateUIView(_ v: TransTextView, context: Context) {
        context.coordinator.box = self
        Probe388.log("update \(name) sel=\(v.selectedRange)")
        let para = NSMutableParagraphStyle()
        para.lineSpacing = (size * 0.3).rounded()
        v.look = [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: para]
        v.lookKey = "\(size)|\(weight.rawValue)|\(Theme.shared.choice)"
        v.tintColor = Ink.accent
        if v.textContainerInset != inset { v.textContainerInset = inset }
        if v.textContainer.maximumNumberOfLines != lines {
            v.textContainer.maximumNumberOfLines = lines
            v.textContainer.lineBreakMode = lines > 0 ? .byTruncatingTail : .byWordWrapping
        }
        v.put(text)
        if v.hint.text != hint { v.hint.text = hint; v.accessibilityLabel = hint.isEmpty ? nil : hint; v.showHint() }
        guard editable else { return }
        let want = focused.wrappedValue
        if want != v.isFirstResponder {
            DispatchQueue.main.async {
                if want, v.window != nil, !v.isFirstResponder { v.becomeFirstResponder() }
                if !want, v.isFirstResponder { v.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TransTextView, context: Context) -> CGSize? {
        let room = proposal.replacingUnspecifiedDimensions(by: CGSize(width: UIScreen.main.bounds.width - 40, height: 100))
        guard !editable else { return room }
        guard room.width.isFinite, room.width > 1 else { return nil }
        let h = uiView.sizeThatFits(CGSize(width: room.width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: room.width, height: h.rounded(.up))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var box: TransTextBox
        init(_ box: TransTextBox) { self.box = box }

        func textViewDidChange(_ v: UITextView) {
            box.text = v.text
            (v as? TransTextView)?.showHint()
        }

        func textViewDidChangeSelection(_ v: UITextView) { Probe388.log("SEL \(box.name) \(v.selectedRange)") }

        func textViewDidBeginEditing(_ v: UITextView) { if !box.focused.wrappedValue { box.focused.wrappedValue = true } }
        func textViewDidEndEditing(_ v: UITextView) { if box.focused.wrappedValue { box.focused.wrappedValue = false } }

        func textView(_ v: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            let all = (v.text ?? "") as NSString
            Probe388.log("MENU \(box.name) \(range)")
            guard !box.menu.isEmpty, range.length > 0, NSMaxRange(range) <= all.length, let w = WordMark.clean(all.substring(with: range)),
                  w.range(of: "[A-Za-z]", options: .regularExpression) != nil, TransText.target(for: w) != "en" else { return nil }
            let add = UIAction(title: box.menu, image: UIImage(systemName: "character.book.closed")) { _ in TransDesk.shared.word(w) }
            return UIMenu(children: [add] + suggestedActions)
        }

        @objc func tapped(_ g: TransTap) {
            Probe388.log("TAPPED had=\(g.hadPick)")
            if let v = g.view as? UITextView, g.hadPick || v.selectedRange.length > 0 { v.selectedRange = NSRange(location: 0, length: 0); return }    // 点一下先收起选中的
            box.tap?()
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// 「点一下」：手指按了超过 0.35 秒就不算，那是在长按选字。系统那个要按到 0.75 秒才作废，可 0.5 秒字就选中了：
/// 中间松手（或者机器慢，松手先到）两个都算数，刚选中的当场又被收掉。时间看手指的，不看主线程忙不忙
final class TransTap: UITapGestureRecognizer {
    /// 按下那一刻已经选着字：这一下是来收选中的
    private(set) var hadPick = false
    private var down: TimeInterval = 0

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        down = touches.first?.timestamp ?? 0
        hadPick = ((view as? UITextView)?.selectedRange.length ?? 0) > 0
        Probe388.log(String(format: "down ts=%.3f had=\(hadPick)", down))
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let t = touches.first { Probe388.log(String(format: "up ts=%.3f held=%.3f", t.timestamp, t.timestamp - down)) }
        if let t = touches.first, t.timestamp - down > 0.35 { state = .failed; return }
        super.touchesEnded(touches, with: event)
    }
}

/// 只在 quick388：时间戳都是开机以来的秒数，跟手指的 timestamp 同一把尺
enum Probe388 {
    static let path = ProcessInfo.processInfo.environment["YIYE_PROBE"]
    private static let lock = NSLock()
    private static var on = false

    static func log(_ s: String) {
        guard let path else { return }
        let line = String(format: "%.3f ", ProcessInfo.processInfo.systemUptime) + s + "\n"
        lock.lock(); defer { lock.unlock() }
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? line.write(toFile: path, atomically: false, encoding: .utf8) }
    }

    static func watch() {
        guard path != nil, !on else { return }
        on = true
        Thread.detachNewThread {
            while true {
                let t0 = ProcessInfo.processInfo.systemUptime
                let sem = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { sem.signal() }
                sem.wait()
                let d = ProcessInfo.processInfo.systemUptime - t0
                if d > 0.12 { log(String(format: "STALL from %.3f for %.2f s", t0, d)) }
                usleep(30_000)
            }
        }
    }
}

final class TransTextView: UITextView {
    let hint = UILabel()
    override func becomeFirstResponder() -> Bool { let r = super.becomeFirstResponder(); Probe388.log("become \(accessibilityIdentifier ?? "") \(r)"); return r }
    override func resignFirstResponder() -> Bool { let r = super.resignFirstResponder(); Probe388.log("resign \(accessibilityIdentifier ?? "") \(r)"); return r }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { Probe388.log("cancelled"); super.touchesCancelled(touches, with: event) }
    /// 字的样子（字号、颜色、行距），lookKey 变了才算换了样子
    var look: [NSAttributedString.Key: Any] = [:]
    var lookKey = ""
    private var worn = ""

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        hint.numberOfLines = 0
        hint.textColor = Ink.text3
        hint.isAccessibilityElement = false
        addSubview(hint)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    /// 字没变、样子没变就不动它：正在拼拼音、正选着一段，一重设就断了
    func put(_ s: String) {
        defer { showHint() }
        if worn != lookKey { hint.font = look[.font] as? UIFont; hint.textColor = Ink.text3 }
        guard text != s || (worn != lookKey && markedTextRange == nil) else { return }
        attributedText = NSAttributedString(string: s, attributes: look)
        typingAttributes = look
        worn = lookKey
    }

    func showHint() { hint.isHidden = !text.isEmpty || (hint.text ?? "").isEmpty }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !hint.isHidden else { return }
        let w = bounds.width - textContainerInset.left - textContainerInset.right
        let h = hint.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height
        hint.frame = CGRect(x: textContainerInset.left, y: textContainerInset.top, width: w, height: h)
    }
}
