import SwiftUI
import UIKit
import YiyeKit

/// 136 书童的聊天窗：347 起整页盖满，跟听力、合伙人一样（左上「关」退出）。能打字，能按住说（大管家用 SenseVoice 认，认出的字先放进输入框给他看一眼）。
/// 他说的靠右，书童说的靠左；一批动作一张回执，上面「撤销这一批」；扔、合并的先列成清单，划掉不想动的，点「照办」才做。
struct ShutongSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var holding = false
    @State private var fakeSay = ""
    /// 265：只画最后一截，从这一行画起（往上翻到顶再往前补）
    @State private var firstID: UUID?
    /// 265：从提醒点进来（指着某一句）：那截从顶上排起，不从底下大老远滚上去
    @State private var toLine: Bool
    /// 打开时停在底下还是从顶上排（打开那一下定了就不变）
    @State private var startBottom: Bool
    @FocusState private var typing: Bool

    init() {
        let lines = ShutongModel.shared.lines
        let f = BarkModel.shared.focus.flatMap { want in lines.lastIndex { $0.rid == want } }
        _firstID = State(initialValue: ChatSpan.opening(lines, focus: f))
        _toLine = State(initialValue: f != nil)
        _startBottom = State(initialValue: f == nil)
    }

    private var t: Lang { app.lang }

    var body: some View {
        @Bindable var m = ShutongModel.shared
        @Bindable var remote = RemoteModel.shared
        let from = ChatSpan.start(m.lines, from: firstID)
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button(t.t("listen.close")) { m.open = false; dismiss() }          // 347：跟听力一样，左上「关」
                    .buttonStyle(SmartButtonStyle())
                    .fixedSize()
                    .accessibilityIdentifier("shutong.close")
                    .padding(.trailing, 4)
                // 250：点名字进小书童的资料页（它记得的）；还是一行字（UI 测试拿它拖窗）
                BarTitle(text: t.t("shutong.name"))
                    .contentShape(Rectangle())
                    .onTapGesture { typing = false; BotsModel.shared.scribeProfile() }
                    .accessibilityIdentifier("shutong.title")
                BotGearMenu(window: BotID.shutong)                                       // 335
                Spacer(minLength: 0)
                // 250：别的机器人、群、建新的
                Button { typing = false; BotsModel.shared.listFromScribe() } label: {
                    Image(systemName: "person.2")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color(Ink.accent))
                        .hit44()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.t("bots.title"))
                .accessibilityIdentifier("shutong.bots")
                talkButton.fixedSize()                                                   // 347：不然挤成「开…」
                Button(t.t("common.done")) { m.open = false; dismiss() }.buttonStyle(PlainTextButtonStyle()).fixedSize()
            }
            .padding(.horizontal, 8)
            .frame(height: 52)
            .background(alignment: .bottom) { BarBackdrop() }                  // 347：跟听力的顶栏一个底
            .zIndex(2)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if m.lines.isEmpty {
                            Text(t.t("shutong.hint"))
                                .font(.system(size: 15))
                                .foregroundStyle(Color(Ink.text2))
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 8)
                        }
                        ForEach(m.lines[from...]) { line in
                            ShutongBubble(line: line).id(line.id)
                        }
                        if m.thinking {
                            Text(t.t("shutong.thinking"))
                                .font(.system(size: 14))
                                .foregroundStyle(Color(Ink.text3))
                                .id("thinking")
                        }
                        Color.clear.frame(height: 4).id("bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                // 265：一打开就停在最底下（第一帧就是最新那几条）；往前补、底下多了字，看着的那块不动
                .chatSpan(bottom: startBottom, more: from > 0 && !toLine) { if let id = ChatSpan.older(ShutongModel.shared.lines, from: from) { firstID = id } }   // 265
                .openClock(BotID.shutong, rows: m.lines.count - from)                      // 265：截图、UI 测试里掐表
                .onAppear {
                    if firstID == nil { firstID = ChatSpan.opening(ShutongModel.shared.lines, focus: nil) }
                    _ = toFocus(proxy)
                }
                .onChange(of: m.lines.count) { _, _ in
                    if !toFocus(proxy) { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) } }
                }
                .onChange(of: BarkModel.shared.focus) { _, _ in _ = toFocus(proxy) }        // 204：窗开着时又点了一条提醒
                .onChange(of: m.thinking) { _, _ in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) } }
            }

            if ShutongTalker.shared.on { talkBar } else { inputBar(m) }
        }
        .background(PaperBackground().ignoresSafeArea())
        .overlay(alignment: .bottom) { ToastView() }                        // 347：整页盖住了主页的提示条，自己带一条
        .onAppear { m.load(); m.markRead(); HangCrumbs.shared.screen("小书童窗") }   // 158：开了窗，大管家的话都算看过；287
        .onDisappear { HangCrumbs.shared.screen("便签列表"); m.open = false; BarkModel.shared.focus = nil; if m.recording { m.stopRecording() }; ShutongTalker.shared.stop() }
        .fullScreenCover(isPresented: $remote.guideOpen) { RemoteSheet() }     // 197：从带路卡上开遥控，叠在小书童上面（240 盖满）
    }

    /// 204：从提醒点进来要看的那条在不在：在就等版面排好滚过去，返回 true；还没到（信在路上）返回 false
    private func toFocus(_ proxy: ScrollViewProxy) -> Bool {
        let lines = ShutongModel.shared.lines
        guard let want = BarkModel.shared.focus, let i = lines.lastIndex(where: { $0.rid == want }) else { return false }
        let line = lines[i]
        if let id = ChatSpan.reach(lines, i, from: ChatSpan.start(lines, from: firstID)) { firstID = id }   // 265：在画的那截外面，先补出来
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(line.id, anchor: .center) }
            if BarkModel.shared.focus == want { BarkModel.shared.focus = nil }
            try? await Task.sleep(nanoseconds: 400_000_000)
            toLine = false                                       // 265：滚到了，再往上翻才往前补
        }
        return true
    }

    /// 137 开口说：一按像打电话，再按一下退出
    private var talkButton: some View {
        let talker = ShutongTalker.shared
        return Button { typing = false; talker.toggle() } label: {
            Label(talker.on ? t.t("shutong.talkEnd") : t.t("shutong.talk"), systemImage: talker.on ? "phone.down.fill" : "waveform")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(talker.on ? Ink.danger : Ink.accent))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background { Capsule().fill(Color(talker.on ? Ink.danger : Ink.accent).opacity(0.12)) }
        }
        .buttonStyle(.plain)
        .disabled(ShutongModel.shared.recording || ShutongModel.shared.hearing)
        .accessibilityIdentifier("shutong.talk")
    }

    /// 开口说开着：输入框换成一条「在听 / 在琢磨 / 在说」，像通话中的条
    private var talkBar: some View {
        let talker = ShutongTalker.shared
        let (icon, words): (String, String) = {
            switch talker.phase {
            case .hearing: return ("waveform", t.t("shutong.talkHearing"))
            case .thinking: return ("ellipsis", t.t("shutong.talkThinking"))
            case .speaking: return ("speaker.wave.2.fill", t.t("shutong.talkSpeaking"))
            default: return ("mic.fill", t.t("shutong.talkListening"))
            }
        }()
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(Ink.accent))
                    .symbolEffect(.pulse, options: .repeating, isActive: talker.phase == .listening || talker.phase == .hearing)
                    .frame(width: 28)
                Text(words)
                    .font(.system(size: 15))
                    .foregroundStyle(Color(Ink.text2))
                    .accessibilityIdentifier("shutong.talkState")
                Spacer(minLength: 0)
            }
            if app.demo != nil {                                  // 截图、UI 测试：没有话筒，假装说一句
                HStack(spacing: 8) {
                    TextField(t.t("shutong.talkFake"), text: $fakeSay)
                        .font(.system(size: 15))
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("talk.fake")
                    Button(t.t("shutong.send")) { talker.fakeHeard(fakeSay); fakeSay = "" }
                        .buttonStyle(SmartButtonStyle())
                        .accessibilityIdentifier("talk.say")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 56)
        .background {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(Ink.barTop), Color(Ink.barBottom)], startPoint: .top, endPoint: .bottom)
                Rectangle().fill(Color(Ink.barLine)).frame(height: 0.5)
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private func inputBar(_ model: ShutongModel) -> some View {
        @Bindable var m = model
        return HStack(alignment: .bottom, spacing: 8) {
            // 按住说：松开把录音寄给大管家认字（SenseVoice），认出的字放进输入框
            Image(systemName: m.recording ? "mic.fill" : (m.hearing ? "ellipsis" : "mic"))
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color(m.recording ? Ink.danger : Ink.text2))
                .frame(width: 44, height: 44)
                .background { Circle().fill(Color(Ink.btnPressed).opacity(m.recording ? 1 : 0)) }
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !holding else { return }
                        holding = true
                        m.startRecording()
                    }
                    .onEnded { _ in
                        holding = false
                        m.stopRecording()
                    })
                .accessibilityLabel(t.t("shutong.hold"))
            TextField(m.recording ? t.t("shutong.hold") : (m.hearing ? t.t("shutong.hearing") : t.t("shutong.placeholder")),
                      text: $m.input, axis: .vertical)
                .font(.system(size: 17))
                .lineLimit(1...5)
                .focused($typing)
                .submitLabel(.send)
                .onSubmit { typing = false; m.send() }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(Ink.paper)) }
                .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color(Ink.paperEdge), lineWidth: 0.75) }
                .accessibilityIdentifier("shutong.input")
            let canSend = !m.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            Button { typing = false; m.send() } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Color(canSend ? Ink.accent : Ink.text3))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel(t.t("shutong.send"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(Ink.barTop), Color(Ink.barBottom)], startPoint: .top, endPoint: .bottom)
                Rectangle().fill(Color(Ink.barLine)).frame(height: 0.5)
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

/// 聊天窗里的一行
struct ShutongBubble: View {
    let line: ShutongLine
    @Environment(AppModel.self) private var app
    @State private var editing = false
    @State private var fixing = ""

    /// 250：机器人群里也用它画回执
    init(line: ShutongLine) { self.line = line }

    private var t: Lang { app.lang }
    private var m: ShutongModel { ShutongModel.shared }

    var body: some View {
        switch line.who {
        case "he": he
        case "say": say
        case "receipt": receipt
        case "confirm": ShutongConfirmCard(line: line)
        case "butler": butler
        case "guide": ShutongGuideCard(line: line)           // 197
        case "ask203": ShutongAskCard(line: line)            // 203
        case "relay": RelayStripView(kind: line.relay ?? "to", name: line.text)     // 331
        case "bot": partner                                   // 331：小书童转给的合伙人说的
        default:
            if Links.find(line.text).isEmpty {
                Text(line.text)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(Ink.text3))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LinkText(line.text, size: 13, color: Ink.text3, titles: .of(t))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var he: some View {
        VStack(alignment: .trailing, spacing: 3) {
            if line.mode == "talk" {                                // 137：开口说的字幕
                Label(t.t("shutong.talkSaid"), systemImage: "waveform")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(Ink.text3))
            }
            LinkText(line.text, color: Ink.text, titles: .of(t))   // 195：网址能点，字能选一段
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(Ink.accent).opacity(0.16)) }
            if line.state == "failed" {
                Button(t.t("shutong.retry")) { m.retry(line.id) }
                    .buttonStyle(PlainTextButtonStyle())
                    .font(.system(size: 13))
            }
            if line.mode == "talk", line.state != "waiting" {      // 认歪了：点开改字，照改后的再办一遍
                Button(t.t("shutong.talkFix")) { fixing = line.text; editing = true }
                    .buttonStyle(PlainTextButtonStyle())
                    .font(.system(size: 13))
                    .accessibilityIdentifier("shutong.talkFix")
                    .alert(t.t("shutong.talkFixTitle"), isPresented: $editing) {
                        TextField("", text: $fixing)
                        Button(t.t("shutong.talkFixGo")) { ShutongTalker.shared.resend(line.id, text: fixing) }
                        Button(t.t("common.cancel"), role: .cancel) {}
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
    }

    /// 158：大管家找他：一行小标题「大管家 · 15:20」（急的带个红点），下面一块淡色的底
    private var butler: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if line.state == "urgent" { Circle().fill(Color(Ink.danger)).frame(width: 7, height: 7) }
                Text(t.t("shutong.butler") + " · " + When.short(line.at, t))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(Ink.text3))
            }
            VStack(alignment: .leading, spacing: 8) {
                LinkText(line.text, color: Ink.text, titles: .of(t))
                // 195 续登那种登录网址：旁边一个「打开」，点了直接开浏览器（码照旧贴回下面的输入框）
                ForEach(Links.signIns(line.text), id: \.self) { url in
                    Button(t.t("link.open")) { LinkOpener.open(url) }
                        .buttonStyle(SmartButtonStyle(prominent: true, minWidth: 88))
                        .accessibilityIdentifier("shutong.openLink")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(Ink.text3).opacity(0.12)) }
        }
        .padding(.trailing, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shutong.butlerLine")
    }

    private var say: some View {
        LinkText(line.text, color: Ink.text, titles: .of(t))
            .padding(.trailing, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 331：别的合伙人在小书童窗里说的：头像加名字，跟群里一个样子
    private var partner: some View {
        let id = line.by ?? ""
        let name = BotsModel.shared.name(id)
        return HStack(alignment: .top, spacing: 8) {
            BotAvatar(id: id, name: name, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(Ink.text3))
                LinkText(line.text, color: Ink.text, titles: .of(t))
            }
        }
        .padding(.trailing, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var receipt: some View {
        let undone = line.undone || (line.batch.map { m.isUndone($0) } ?? true)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: undone ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                    .foregroundStyle(Color(undone ? Ink.text3 : Ink.accent))
                VStack(alignment: .leading, spacing: 2) {
                    if line.auto {
                        Text(t.t("shutong.auto")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(Ink.text3))
                    }
                    Text(line.text)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color(undone ? Ink.text3 : Ink.text))
                        .strikethrough(undone)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if undone {
                Text(t.t("shutong.undone")).font(.system(size: 13)).foregroundStyle(Color(Ink.text3))
            } else if let b = line.batch {
                Button(t.t("shutong.undo")) { m.undo(b) }
                    .buttonStyle(SmartButtonStyle())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(Ink.paper)) }
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(Ink.paperEdge), lineWidth: 0.75) }
    }
}

/// 197 卡上的小图：等比放，圈画在上面
struct GuideThumb: View {
    let card: GuideCard
    let image: UIImage

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .aspectRatio(image.size.width / max(image.size.height, 1), contentMode: .fit)
            .overlay {
                GeometryReader { g in
                    if let x = card.x, let y = card.y {
                        let d = max(22.0, 2 * (card.r ?? 0.04) * Double(g.size.width))
                        GuideRing()
                            .frame(width: d, height: d)
                            .position(x: x * Double(g.size.width), y: y * Double(g.size.height))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .frame(maxHeight: 190, alignment: .leading)
    }
}

/// 197 带路卡：大管家请他点一下。小图上画着圈，「去点」开那台的遥控
struct ShutongGuideCard: View {
    let line: ShutongLine
    @Environment(AppModel.self) private var app

    private var t: Lang { app.lang }

    var body: some View {
        let c = line.guide
        let status = c?.status ?? "done"
        VStack(alignment: .leading, spacing: 8) {
            Text(t.t("shutong.butler") + " · " + When.short(line.at, t))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(Ink.text3))
            Text(line.text)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color(status == "ask" ? Ink.text : Ink.text2))
                .fixedSize(horizontal: false, vertical: true)
            if let c, let img = ShutongModel.shared.guideImage(c.id) {
                GuideThumb(card: c, image: img)
                    .opacity(status == "ask" ? 1 : 0.55)
            }
            if status == "ask", let c {
                Button(t.t("shutong.guideGo")) { RemoteModel.shared.openGuide(c) }
                    .buttonStyle(SmartButtonStyle(prominent: true, minWidth: 88))
                    .accessibilityIdentifier("shutong.guideGo")
            } else {
                Text(status == "stuck" ? t.t("shutong.guideStuck") : t.t("shutong.guideDone"))
                    .font(.system(size: 13))
                    .foregroundStyle(Color(Ink.text3))
                    .accessibilityIdentifier("shutong.guideState")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(Ink.paper)) }
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(Ink.danger).opacity(status == "ask" ? 0.45 : 0), lineWidth: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shutong.guideCard")
    }
}

/// 203 要他点头的卡：大管家说哪台哪单做什么，下面原样一小块（工具 + 命令或路径），「同意」「不同意」。点一下只放这一回
struct ShutongAskCard: View {
    let line: ShutongLine
    @Environment(AppModel.self) private var app

    private var t: Lang { app.lang }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { clock in card(at: max(clock.date, Date())) }   // 到点自己变「过期了」
    }

    private func card(at now: Date) -> some View {
        let c = line.ask203
        let status = c?.shown(at: now) ?? "expired"
        let open = c?.open(at: now) ?? false
        return VStack(alignment: .leading, spacing: 8) {
            Text(t.t("shutong.butler") + " · " + When.short(line.at, t))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(Ink.text3))
            Text(line.text)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color(status == "ask" ? Ink.text : Ink.text2))
                .fixedSize(horizontal: false, vertical: true)
            if let d = c?.detail, !d.isEmpty {
                Text(verbatim: d)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Color(Ink.text2))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(Ink.text).opacity(0.06)) }
                    .accessibilityIdentifier("shutong.askDetail")
            }
            if open {
                HStack(spacing: 12) {
                    Button(t.t("shutong.askYes")) { ShutongModel.shared.tapConfirm(line.id, yes: true) }
                        .buttonStyle(SmartButtonStyle(prominent: true, minWidth: 96))
                        .accessibilityIdentifier("shutong.askYes")
                    Button(t.t("shutong.askNo")) { ShutongModel.shared.tapConfirm(line.id, yes: false) }
                        .buttonStyle(SmartButtonStyle(minWidth: 96))
                        .accessibilityIdentifier("shutong.askNo")
                }
            } else if c?.said == nil {
                Text(state(status, sent: c?.sent))
                    .font(.system(size: 13))
                    .foregroundStyle(Color(Ink.text3))
                    .accessibilityIdentifier("shutong.askState")
            }
            if let said = c?.said, !said.isEmpty {
                Text(said)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(Ink.text2))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("shutong.askSaid")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(Ink.paper)) }
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(Ink.danger).opacity(open ? 0.45 : 0), lineWidth: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shutong.askCard")
    }

    private func state(_ status: String, sent: String?) -> String {
        switch status {
        case "yes": return t.t("shutong.askYesDone")
        case "no": return t.t("shutong.askNoDone")
        case "expired": return t.t("shutong.askExpired")
        default: return t.t("shutong.askSent")
        }
    }
}

/// 要他点头的清单：一条一行，点一下划掉（不动它）；「照办」/「照扔」、「算了」
struct ShutongConfirmCard: View {
    let line: ShutongLine
    /// 250：这张卡在机器人群里：点、划、照办归群窗管
    var group: (window: String, row: UUID)?
    @Environment(AppModel.self) private var app

    private var t: Lang { app.lang }

    var body: some View {
        let m = ShutongModel.shared
        let acts = line.acts ?? []
        let pending = line.state == "pending"
        let allTrash = acts.allSatisfy { $0.op == "trash" }
        VStack(alignment: .leading, spacing: 8) {
            Text(line.mode == "sweep" ? t.t("shutong.sweepTitle") : t.t("shutong.confirm"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(Ink.text))
            ForEach(Array(acts.enumerated()), id: \.offset) { pair in
                let struck = line.struck.contains(pair.offset)
                Button {
                    if let g = group { BotsModel.shared.strike(g.window, g.row, pair.offset) } else { m.strike(line.id, pair.offset) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: struck ? "circle" : (pair.element.op == "trash" ? "trash.circle.fill" : "checkmark.circle.fill"))
                            .foregroundStyle(Color(struck ? Ink.text3 : (pair.element.op == "trash" ? Ink.danger : Ink.accent)))
                        Text(m.describe(pair.element))
                            .font(.system(size: 15))
                            .foregroundStyle(Color(struck ? Ink.text3 : Ink.text))
                            .strikethrough(struck)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!pending)
            }
            if pending {
                HStack(spacing: 12) {
                    Button(allTrash ? t.t("shutong.trashIt") : t.t("shutong.doIt")) {
                        if let g = group { BotsModel.shared.confirm(g.window, g.row) } else { m.confirm(line.id) }
                    }
                        .buttonStyle(SmartButtonStyle(prominent: true, minWidth: 88))
                    Button(t.t("shutong.never")) {
                        if let g = group { BotsModel.shared.cancel(g.window, g.row) } else { m.cancel(line.id) }
                    }
                        .buttonStyle(PlainTextButtonStyle(color: Ink.text2))
                }
                .padding(.top, 2)
            } else {
                Text(line.state == "done" ? t.t("shutong.done") : t.t("shutong.cancelled"))
                    .font(.system(size: 13))
                    .foregroundStyle(Color(Ink.text3))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(Ink.paper)) }
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(Ink.danger).opacity(pending && allTrash ? 0.35 : 0), lineWidth: 1) }
    }
}

/// 主页顶上的小纸条（每周日一次）：「书童觉得这几条可以扔了 · 3 条」。点了进聊天窗过目，点 × 这周不看了
struct ShutongSlip: View {
    let slip: ShutongLine
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        HStack(spacing: 10) {
            Image(systemName: "studentdesk").foregroundStyle(Color(Ink.accent))
            Button { ShutongModel.shared.openSlip() } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.t("shutong.sweepTitle")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(Ink.text))
                    Text(t.f("shutong.slipCount", (slip.acts ?? []).count) + " · " + t.t("shutong.slipOpen"))
                        .font(.system(size: 12)).foregroundStyle(Color(Ink.text3))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { withAnimation(.easeOut(duration: 0.2)) { ShutongModel.shared.dismissSlip() } } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(Ink.text3)).hit44()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t.t("shutong.never"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(minHeight: 52)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(Ink.paper))
                .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }
}

/// 写字页顶上「原话」展开的那块（136）：收拾之前那一版，一个字不丢；一键换回原话
struct SpokenPanel: View {
    let note: Note
    let compact: Bool
    let swapBack: () -> Void
    @Environment(AppModel.self) private var app

    @ViewBuilder private var spokenText: some View {
        if Links.find(note.spoken).isEmpty {
            Text(note.spoken)
                .font(.system(size: 15))
                .foregroundStyle(Color(Ink.text2))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("shutong.spoken")
        } else {
            LinkText(note.spoken, size: 15, color: Ink.text2, titles: .of(app.lang))   // 195
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("shutong.spoken")
        }
    }

    var body: some View {
        let t = app.lang
        let same = note.markdown == note.spoken
        VStack(alignment: .leading, spacing: 8) {
            // 短的多高占多高；长的才放进一个固定高的框里滚（ScrollView 会把空的地方也撑满）
            if note.spoken.count <= 240 {
                spokenText
            } else {
                ScrollView { spokenText }
                    .frame(height: UIScreen.main.bounds.height * (compact ? 0.16 : 0.32))
            }
            HStack {
                if same {
                    Text(t.t("editor.isSpoken")).font(.system(size: 13)).foregroundStyle(Color(Ink.text3))
                } else {
                    Button(t.t("editor.useSpoken"), action: swapBack).buttonStyle(SmartButtonStyle())
                }
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(Ink.text).opacity(0.06))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(Ink.barLine)).frame(height: 0.5) }
    }
}
