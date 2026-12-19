import SwiftUI
import UIKit
import YiyeKit

/// 250 机器人：名单（小书童排第一，下面是建的机器人，再下面是群）→ 聊天窗 → 资料页。
/// 330：整页盖满，跟听力一样（原来是半屏、要往上推）；左上「关」退出，里面一层层照旧往里点、左上返回或左边缘右滑往回退。
struct BotsSheet: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var m = BotsModel.shared
        NavigationStack(path: $m.path) {
            BotListView()
                .botPage()
                .navigationDestination(for: BotRoute.self) { r in
                    BotRoutePage(route: r).botPage()
                }
        }
        .tint(Color(Ink.accent))
        .overlay(alignment: .bottom) { ToastView() }
        .onAppear { m.load(); LibraryModel.shared.sync() }                  // 258：顺手取灵感库新的
        .onDisappear {
            m.open = false; m.focus = nil; if ShutongModel.shared.recording { ShutongModel.shared.stopRecording() }; TapTalk.shared.abandon(); VoiceBar.shared.abandon()
            HangCrumbs.shared.screen("便签列表")                                   // 287
        }
    }
}

private struct BotRoutePage: View {
    let route: BotRoute

    var body: some View {
        switch route {
        case .chat(let id):
            if id == BotID.shutong { ShutongSheet() } else { BotChatView(window: id) }       // 357：小书童也是这一摞里的一页
        case .profile(let id):
            if BotID.isGroup(id) { GroupProfileView(id: id) } else { BotProfileView(id: id) }
        case .newBot: NewBotView()
        case .newGroup: NewGroupView()
        case .library: GalleryWall()
        }
    }
}

private extension View {
    /// 系统导航栏藏起来（顶上自己画），底下是纸
    func botPage() -> some View {
        toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden()
            .background(PaperBackground().ignoresSafeArea())
    }
}

/// 256：新建页右上那个「建好」：填齐才亮，寄出去以后换成转圈
struct BotMake {
    let ready: Bool
    let busy: Bool
    let tap: () -> Void
}

/// 顶上那一条：返回、名字（能点进资料页）、好了（256：新建页换成「建好」）
struct BotHeader: View {
    let title: String
    var back = true
    var onTitle: (() -> Void)?
    var onBack: (() -> Void)?
    var make: BotMake?
    /// 258：寄过设计图的机器人，右上多一个进灵感库的
    var onLibrary: (() -> Void)?
    /// 335：聊天窗标题后面的档位小钮（哪个窗）
    var gearWindow: String?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    init(title: String, back: Bool = true, onTitle: (() -> Void)? = nil, onBack: (() -> Void)? = nil, make: BotMake? = nil,
         onLibrary: (() -> Void)? = nil, gearWindow: String? = nil) {    // 258 起别的文件也用这条
        self.title = title; self.back = back; self.onTitle = onTitle; self.onBack = onBack; self.make = make; self.onLibrary = onLibrary
        self.gearWindow = gearWindow
    }

    private var t: Lang { app.lang }

    var body: some View {
        HStack(spacing: 6) {
            if back {
                Button { if let onBack { onBack() } else { dismiss() } } label: {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(Ink.accent)).hit44()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.t("bots.back"))
                .accessibilityIdentifier("bots.back")
            }
            if let onTitle {
                Button(action: onTitle) {
                    HStack(spacing: 4) {
                        BarTitle(text: title)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(Ink.text3))
                    }
                    .hit44()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("bots.title")
            } else {
                BarTitle(text: title)
            }
            if let gearWindow { BotGearMenu(window: gearWindow).layoutPriority(1) }
            Spacer(minLength: 0)
            if gearWindow != nil { AutoReadButton() }                       // 425：聊天页顶上的小喇叭
            if let onLibrary {
                Button(action: onLibrary) {
                    Image(systemName: "square.grid.2x2").font(.system(size: 17, weight: .medium)).foregroundStyle(Color(Ink.accent)).hit44()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.t("lib.title"))
                .accessibilityIdentifier("bots.header.library")
            }
            if let make {
                if make.busy {
                    ProgressView()
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("bots.creating")
                } else {
                    Button(t.t("bots.create"), action: make.tap)
                        .buttonStyle(PlainTextButtonStyle(color: make.ready ? Ink.accent : Ink.text3))
                        .disabled(!make.ready)
                        .opacity(make.ready ? 1 : 0.55)
                        .accessibilityIdentifier("bots.create")
                }
            } else {
                Button(t.t("common.done")) { BotsModel.shared.open = false }
                    .buttonStyle(PlainTextButtonStyle())
                    .accessibilityIdentifier("bots.done")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(alignment: .bottom) { BarBackdrop() }                  // 330：跟听力的顶栏一个底
        .zIndex(2)
    }
}

/// 335：聊天页顶上那个档位小钮：点开只列 Opus 低 → 最高，勾着现在的；超高、最高底下一行说慢多少
struct BotGearMenu: View {
    let window: String
    @Environment(AppModel.self) private var app
    private var t: Lang { app.lang }

    var body: some View {
        let m = BotsModel.shared
        let now = m.gear(window)
        let cur = BotGear.effort(of: now)
        Menu {
            Section(t.t("bots.gear.label")) {
                ForEach(BotGear.efforts, id: \.self) { e in
                    Button { m.setGear(window, e) } label: {
                        if e == cur {
                            Label(m.gearLabel(BotGear.pick(e)), systemImage: "checkmark")
                        } else {
                            Text(m.gearLabel(BotGear.pick(e)))
                        }
                        if BotGear.slow(e) { Text(t.t(e == "最高" ? "bots.gear.slow.max" : "bots.gear.slow.xhigh")) }
                    }
                    .accessibilityIdentifier("bots.gear.\(e)")
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(m.gearLabel(now))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(Color(Ink.text2))
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Capsule().fill(Color(Ink.text3).opacity(0.14)))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(t.t("bots.gear.label")) \(m.gearLabel(now))")
        .accessibilityIdentifier("bots.gear")
    }
}

/// 425：回了字自动念的开关，所有聊天页共用一个（开着时在念会有声波动）
struct AutoReadButton: View {
    @Environment(AppModel.self) private var app
    private var t: Lang { app.lang }

    var body: some View {
        let r = AutoRead.shared
        Button { r.on.toggle() } label: {
            Image(systemName: r.on ? "speaker.wave.2.fill" : "speaker.slash")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color(r.on ? Ink.accent : Ink.text3))
                .symbolEffect(.variableColor.iterative, isActive: r.speaking)
                .frame(minWidth: 40, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.t(r.on ? "autoread.on" : "autoread.off"))
        .accessibilityIdentifier("autoread.toggle")
    }
}

/// 头像：名字第一个字 + 一个颜色（按 id 定，不用挑）；小书童是它的小书桌
struct BotAvatar: View {
    let id: String
    let name: String
    var size: CGFloat = 36

    private static let colors: [Color] = [
        Color(red: 0.62, green: 0.36, blue: 0.30), Color(red: 0.33, green: 0.49, blue: 0.40), Color(red: 0.30, green: 0.43, blue: 0.62),
        Color(red: 0.55, green: 0.43, blue: 0.24), Color(red: 0.49, green: 0.36, blue: 0.55), Color(red: 0.28, green: 0.50, blue: 0.54),
    ]

    var body: some View {
        ZStack {
            if id == BotID.shutong {
                Circle().fill(Color(Ink.accent).opacity(0.16))
                Image(systemName: "studentdesk").font(.system(size: size * 0.48, weight: .medium)).foregroundStyle(Color(Ink.accent))
            } else if BotID.isGroup(id) {
                Circle().fill(Color(Ink.text3).opacity(0.18))
                Image(systemName: "person.3.fill").font(.system(size: size * 0.36, weight: .medium)).foregroundStyle(Color(Ink.text2))
            } else {
                Circle().fill(BotAvatar.colors[BotFace.color(id, count: BotAvatar.colors.count)])
                Text(BotFace.letter(name)).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 331：传话的小条。居中一枚淡底胶囊：图标 + 一句（转给 X / X 办好了 / X 转来的 / 回给 X）。小书童窗里也用它
struct RelayStripView: View {
    let kind: String
    let name: String
    @Environment(AppModel.self) private var app

    private static let keys: [RelayStrip: String] = [.to: "relay.to", .toCant: "relay.toCant", .done: "relay.done",
                                                     .from: "relay.from", .back: "relay.back"]

    var body: some View {
        let k = RelayStrip(rawValue: kind) ?? .to
        let who = name.isEmpty ? app.lang.t("relay.someone") : name
        HStack(spacing: 5) {
            Image(systemName: k.symbol).font(.system(size: 11, weight: .semibold))
            Text(app.lang.f(RelayStripView.keys[k] ?? "relay.to", who))
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(Color(k == .done ? Ink.accent : Ink.text2))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background { Capsule().fill(Color(Ink.text3).opacity(0.10)) }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("relay.\(k.rawValue)")
    }
}

/// 333：开会的小条。居中一块淡底：图标 + 一句（这次 X 当队长 / 换 X 当队长 / 会停在这……），跟 331 的小条一个样
struct MeetStripView: View {
    let icon: String?
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: Meet333.symbol(icon)).font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color(icon == "chief" ? Ink.accent : Ink.text2))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background { RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(Ink.text3).opacity(0.10)) }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("meet.strip.\(icon ?? "")")
    }
}

/// 333：队长分活、汇总底下的分工：小头像、谁、干哪块，右边进度（交差 ✓、在办 时钟、没办成 ✕）
struct MeetPartsView: View {
    let parts: [MeetPart]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(parts, id: \.self) { p in
                HStack(alignment: .center, spacing: 7) {
                    BotAvatar(id: p.who, name: p.name, size: 18)
                    Text(p.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(Ink.text2)).lineLimit(1)
                        .layoutPriority(1)
                    Text(p.what).font(.system(size: 13)).foregroundStyle(Color(Ink.text2)).lineLimit(2)
                    Spacer(minLength: 0)
                    if let s = Meet333.stateSymbol(p.state) {
                        Image(systemName: s).font(.system(size: 13)).foregroundStyle(Color(p.state == "done" ? Ink.accent : Ink.text3))
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(Ink.text3).opacity(0.08)) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("meet.parts")
    }
}

// ================================================================ 名单
private struct BotListView: View {
    @Environment(AppModel.self) private var app
    private var t: Lang { app.lang }
    private var m: BotsModel { BotsModel.shared }

    var body: some View {
        VStack(spacing: 0) {
            SmartBar {                                                       // 330：跟听力一样，左上「关」
                Button(t.t("listen.close")) { m.open = false }
                    .buttonStyle(SmartButtonStyle())
                    .accessibilityIdentifier("bots.close")
            } center: {
                BarTitle(text: t.t("bots.title"))
            } right: {
                EmptyView()
            }
                .onAppear { HangCrumbs.shared.screen("机器人名单") }                 // 287
            ScrollView {
                VStack(spacing: 0) {
                    if m.busy.contains("list") && m.others.isEmpty && m.groups.isEmpty { hint(t.t("bots.loading")) }
                    if let e = m.listError {
                        hint(e)
                        Button(t.t("shutong.retry")) { m.refresh() }.buttonStyle(PlainTextButtonStyle()).padding(.bottom, 8)
                    }
                    ForEach(m.roster) { b in
                        row(b.id, name: m.name(b.id), line: m.desc(b)) { m.openWindow(b.id) }
                    }
                    if !m.groups.isEmpty {
                        Text(t.t("bots.groups"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(Ink.text3))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 16)
                            .padding(.bottom, 4)
                        ForEach(m.groups) { g in
                            row(g.id, name: g.name, line: g.members.map { m.name($0) }.joined(separator: " · ")) { m.openWindow(g.id) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            HStack(spacing: 12) {
                Button(t.t("bots.new")) { m.path.append(.newBot) }
                    .buttonStyle(SmartButtonStyle(minWidth: 112))
                    .accessibilityIdentifier("bots.new")
                Button(t.t("bots.newGroup")) { m.path.append(.newGroup) }
                    .buttonStyle(SmartButtonStyle(minWidth: 112))
                    .disabled(m.roster.count < 2)
                    .accessibilityIdentifier("bots.newGroup")
            }
            .padding(.vertical, 12)
        }
    }

    private func hint(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 14))
            .foregroundStyle(Color(Ink.text3))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }

    private func row(_ id: String, name: String, line: String, tap: @escaping () -> Void) -> some View {
        let unread = id == BotID.shutong && ShutongModel.shared.unread
        return Button(action: tap) {
            HStack(spacing: 12) {
                BotAvatar(id: id, name: name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(Ink.text)).lineLimit(1)
                    if !line.isEmpty {
                        Text(line).font(.system(size: 13)).foregroundStyle(Color(Ink.text3)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if unread {                                                          // 484：小书童有没看的话
                    Circle().fill(Color(Ink.cool)).frame(width: 8, height: 8)
                }
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bots.row.\(id)")
        .accessibilityValue(unread ? "unread" : "")
    }
}

// ================================================================ 聊天窗（单聊、群聊）
private struct BotChatView: View {
    let window: String
    @Environment(AppModel.self) private var app
    /// 252：提醒点进来滚到的那一趟定时活：同一趟后面的信到了别把它顶走
    @State private var pinned: String?
    /// 252：点开全屏看的那一组图
    @State private var viewing: BotShown?
    /// 265：只画最后一截，从这一行画起（往上翻到顶再往前补）
    @State private var firstID: UUID?
    /// 265：从提醒点进来（指着某一句）：那截从顶上排起，不从底下大老远滚上去
    @State private var toLine: Bool
    /// 打开时停在底下还是从顶上排（打开那一下定了就不变）
    @State private var startBottom: Bool
    /// 287：要画的那截太重（从提醒点进很老的一句）才用 LazyVStack；打开那一下定了就不变
    @State private var lazyStack: Bool
    @FocusState private var typing: Bool

    init(window: String) {
        self.window = window
        let m = BotsModel.shared
        let rows = m.chats[window] ?? []
        let f = m.focus.flatMap { f in f.window == window ? rows.firstIndex { $0.line.msg == f.msg } : nil }
        _firstID = State(initialValue: ChatSpan.opening(rows, focus: f, budget: BotSpan.budget, weight: BotSpan.weight))
        _lazyStack = State(initialValue: f.map { BotSpan.heavy(rows, from: max(0, $0 - 2)) } ?? false)
        _toLine = State(initialValue: f != nil)
        _startBottom = State(initialValue: f == nil)
    }

    private var t: Lang { app.lang }
    private var m: BotsModel { BotsModel.shared }
    private var isGroup: Bool { BotID.isGroup(window) }

    var body: some View {
        let rows = m.chats[window] ?? []
        let from = ChatSpan.start(rows, from: firstID, budget: BotSpan.budget, weight: BotSpan.weight)
        let gallery = !isGroup && (LibraryModel.shared.book.owners.contains(window) || rows.contains { !($0.line.item ?? "").isEmpty })
        let toGallery: (() -> Void)? = gallery ? { typing = false; m.path.append(.library) } : nil
        let _ = SendClock.shared.count("body")                                     // 287：截图、UI 测试里数整窗重算几回
        VStack(spacing: 0) {
            BotHeader(title: m.name(window), onTitle: { typing = false; m.openProfile(window) }, onLibrary: toGallery, gearWindow: window)
            ScrollViewReader { proxy in
                ScrollView {
                    ChatStack(lazily: lazyStack) {                                    // 287：平时不懒排（见 ChatStack）
                        if rows.isEmpty {
                            Text(t.t(isGroup ? "bots.groupEmpty" : "bots.empty"))
                                .font(.system(size: 15))
                                .foregroundStyle(Color(Ink.text2))
                                .padding(.top, 8)
                        }
                        ForEach(rows[from...]) { r in
                            BotBubble(window: window, row: r) { names, i in
                                typing = false
                                viewing = BotShown(names: names, index: i)
                            }
                            .equatable()                                         // 287：这一行没变就不重算（发一句、回一句只算新的那行）
                            .id(r.id)
                        }
                        if m.thinking(window) {
                            Text(isGroup ? t.t("bots.thinkingGroup") : t.f("bots.thinking", m.name(window)))
                                .font(.system(size: 14))
                                .foregroundStyle(Color(Ink.text3))
                        }
                        Color.clear.frame(height: 4).id("bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .chatSpan(bottom: startBottom, more: from > 0 && !toLine) { if let id = ChatSpan.older(rows, from: from, budget: BotSpan.budget, weight: BotSpan.weight) { firstID = id } }   // 265
                .openClock(window, rows: rows.count - from)                                // 265：截图、UI 测试里掐表
                .onAppear {
                    if firstID == nil { firstID = ChatSpan.opening(rows, focus: nil, budget: BotSpan.budget, weight: BotSpan.weight) }
                    _ = jump(proxy)
                }
                // 287：多了一行、「在想」出来或收起，合成一次往底下跟（以前发一句两样一起变，同一下滚两回、各带一段动画）
                .onChange(of: ChatTail(count: rows.count, thinking: m.thinking(window))) { old, now in
                    if now.count != old.count { follow(proxy) } else { toBottom(proxy) }
                }
                .onChange(of: m.focus) { _, _ in _ = jump(proxy) }                          // 窗开着时又点了一条提醒
            }
            BotInputBar(window: window, typing: $typing)                               // 287：打字只重算输入栏，不碰上面的聊天
        }
        .onAppear { m.load(); SendClock.shared.watch(); HangCrumbs.shared.screen("机器人窗「\(m.name(window))」") }   // 287
        .onDisappear { if ShutongModel.shared.recording { ShutongModel.shared.stopRecording() }; TapTalk.shared.abandon(); VoiceBar.shared.abandon() }
        .fullScreenCover(item: $viewing) { BotPictureViewer(shown: $0) }
    }

    /// 252：提醒指的那一句到了就滚到它（在顶上），返回 true
    private func jump(_ proxy: ScrollViewProxy) -> Bool {
        let rows = m.chats[window] ?? []
        guard let f = m.focus, f.window == window, let i = rows.firstIndex(where: { $0.line.msg == f.msg }) else { return false }
        let row = rows[i]
        if let id = ChatSpan.reach(rows, i, from: ChatSpan.start(rows, from: firstID, budget: BotSpan.budget, weight: BotSpan.weight)) { firstID = id }   // 265：在画的那截外面，先补出来
        pinned = row.line.run
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(row.id, anchor: .top) }
            if m.focus == f { m.focus = nil }
            try? await Task.sleep(nanoseconds: 400_000_000)
            toLine = false                                       // 265：滚到了，再往上翻才往前补
        }
        return true
    }

    /// 多了一行：平时跟到底；在等提醒指的那句、或者正看着那一趟，就别动
    private func follow(_ proxy: ScrollViewProxy) {
        let last = m.chats[window]?.last?.line
        if last?.who != "he" {
            if jump(proxy) { return }
            if let f = m.focus, f.window == window, f.fresh { return }
            if let pinned, last?.run == pinned { return }
        }
        pinned = nil
        toBottom(proxy)
    }

    private func toBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
    }
}

/// 287：机器人窗只画最后一截，按「多重」凑：一句话算 1，每张图加 2（最多 3 张），长段落再加 1，凑够 24。
/// 带图、带网址长段落的窗（试毒员、像素走私犯）一打开画五六条，光字的窗画二十来条；往上翻每回也补这么重的一截
enum BotSpan {
    static let budget = 24

    static func weight(_ r: BotRow) -> Int {
        if r.card != nil { return 2 }
        return 1 + 2 * min(r.line.images?.count ?? 0, 3) + (r.line.text.count > 120 ? 1 : 0)
    }

    /// 从第 i 行画到底太重了（从提醒点进很老的一句）
    static func heavy(_ rows: [BotRow], from i: Int) -> Bool {
        guard i < rows.count else { return false }
        return rows[i...].reduce(0) { $0 + weight($1) } > budget * 3
    }
}

/// 287：聊天那一摞。平时用 VStack：只画最后一截（BotSpan），每行一次排好。
/// 以前是 LazyVStack：带图的长行（八九百点高）跟一句话的行（五十点）挨着，懒排估的高度来回跳；
/// 一弹键盘半屏重排，它边预取边重排停不下来，主线程卡死（12-01 Song 在试毒员窗里发消息卡死就是这个，模拟器里复现、抓到栈）。
/// 从提醒点进很老的一句、要画一大截时才懒排（不然一下要造几十个文本框）
struct ChatStack<Content: View>: View {
    let lazily: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        if lazily {
            LazyVStack(alignment: .leading, spacing: 10, content: content)
        } else {
            VStack(alignment: .leading, spacing: 10, content: content)
        }
    }
}

/// 287：聊天窗底下多了一行、「在想」变了，合成一个值看
private struct ChatTail: Equatable {
    let count: Int
    let thinking: Bool
}

/// 287：输入栏（群里还有 @ 弹出的成员名）单独一块：打一个字只重算这块，上面几十条带图、带网址的聊天不跟着重排
private struct BotInputBar: View {
    let window: String
    var typing: FocusState<Bool>.Binding
    @Environment(AppModel.self) private var app

    private var t: Lang { app.lang }
    private var m: BotsModel { BotsModel.shared }
    private var isGroup: Bool { BotID.isGroup(window) }
    private var text: Binding<String> { Binding(get: { m.inputs[window] ?? "" }, set: { m.inputs[window] = $0 }) }

    var body: some View {
        VStack(spacing: 0) {
            if isGroup { mentions }
            inputBar
        }
    }

    /// 打了 @：弹出成员名，点一下插进去
    @ViewBuilder private var mentions: some View {
        let found = BotMention.candidates(text.wrappedValue, members: memberCards)
        if !found.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(found) { b in
                        Button { m.inputs[window] = BotMention.insert(b.name, into: text.wrappedValue) } label: {
                            HStack(spacing: 6) {
                                BotAvatar(id: b.id, name: b.name, size: 22)
                                Text(m.name(b.id)).font(.system(size: 14)).foregroundStyle(Color(Ink.text))
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .background { Capsule().fill(Color(Ink.paper)) }
                            .overlay { Capsule().strokeBorder(Color(Ink.paperEdge), lineWidth: 0.75) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("bots.mention.\(b.id)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
        }
    }

    /// 群成员；小书童不在群里也能 @
    private var memberCards: [BotCard] {
        var ids = m.group(window)?.members ?? []
        if !ids.contains(BotID.shutong) { ids.append(BotID.shutong) }
        return ids.compactMap { m.card($0) }
    }

    private var inputBar: some View {
        TalkBar(text: text, idle: t.t("bots.placeholder"), typing: typing, inputID: "bots.input", sendID: "bots.send",
                send: { m.say(window) }, clip: { c in BotsModel.shared.sayVoice(window, c) })
            .modifier(TalkBarBack())
    }
}

private struct BotBubble: View, Equatable {
    let window: String
    let row: BotRow
    /// 252：点了一张图：这条的全部图、点的第几张
    let see: ([String], Int) -> Void
    @Environment(AppModel.self) private var app

    /// 287：同一个窗、同一行（字、图、状态、👎 都一样）就算没变；点图那一下每回都是新的闭包，不算
    static func == (a: BotBubble, b: BotBubble) -> Bool { a.window == b.window && a.row == b.row }

    private var t: Lang { app.lang }
    private var m: BotsModel { BotsModel.shared }
    private var line: BotLine { row.line }

    var body: some View {
        let _ = SendClock.shared.count("bubble")
        if let card = row.card {
            switch card.who {
            case "confirm": ShutongConfirmCard(line: card, group: (window, row.id))
            case "receipt": ShutongBubble(line: card)
            default: small(card.text)
            }
        } else if line.who == "he" {
            mine
        } else if line.who.isEmpty {
            if let k = line.relay {
                RelayStripView(kind: k, name: line.text)                                                       // 331
            } else if Meet333.isStrip(line.meet) {
                MeetStripView(icon: line.meet?.icon, text: line.text)                                          // 333
            } else {
                small(line.text)
            }
        } else {
            theirs
        }
    }

    private func small(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 13))
            .foregroundStyle(Color(Ink.text3))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func words(_ s: String) -> some View {
        if Links.find(s).isEmpty {
            Text(s)
                .font(.system(size: 16))
                .foregroundStyle(Color(Ink.text))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("bots.line")
        } else {
            LinkText(s, color: Ink.text, titles: .of(t))
        }
    }

    private var mine: some View {
        VStack(alignment: .trailing, spacing: 3) {
            if let v = line.voice {                                          // 485：语音条
                VoiceBubble(clip: v, deaf: line.state == "deaf") { m.retry(window, line.id) }
            } else {
                words(line.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(Ink.accent).opacity(0.16)) }
            }
            if line.state == "failed" {
                Button(t.t("shutong.retry")) { m.retry(window, line.id) }
                    .buttonStyle(PlainTextButtonStyle())
                    .font(.system(size: 13))
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
    }

    @ViewBuilder private var theirs: some View {
        if BotID.isGroup(window) || line.who != window {             // 群里、331 别人转回来的：谁说的，头像加名字
            HStack(alignment: .top, spacing: 8) {
                BotAvatar(id: line.who, name: m.name(line.who), size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    nameRow
                    said
                }
            }
            .padding(.trailing, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            said
                .padding(.trailing, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 群里谁说的；333 开会时名字后面一小截：队长说的「· 队长」，交差的「· 这块干什么」
    private var nameRow: some View {
        HStack(spacing: 4) {
            Text(m.name(line.who)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(Ink.text3))
            switch Meet333.tag(line.meet, who: line.who) {
            case .some(.lead):
                Text("· " + t.t("meet.lead")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(Ink.accent))
                    .accessibilityIdentifier("meet.lead")
            case .some(.part(let what)):
                Text("· " + what).font(.system(size: 12)).foregroundStyle(Color(Ink.text3)).lineLimit(1)
                    .accessibilityIdentifier("meet.part")
            case .none:
                EmptyView()
            }
        }
    }

    /// 252：图在字上面，按顺序；258：能评的底下只有一个很淡的 👎
    private var said: some View {
        VStack(alignment: .leading, spacing: 6) {
            let names = line.images ?? []
            ForEach(Array(names.enumerated()), id: \.offset) { p in
                BotPicture(name: p.element, first: p.offset == 0, id: "\(line.msg ?? "").\(p.offset)") { see(names, p.offset) }
            }
            words(line.text)
            let parts = Meet333.parts(line.meet)
            if !parts.isEmpty { MeetPartsView(parts: parts) }                                    // 333：分工
            let down = line.canReact == true && line.msg != nil
            if down || m.canPraise(line) {
                HStack(spacing: 4) {
                    if m.canPraise(line) { thumbUp }                  // 495
                    if down { thumbDown }
                    if m.justDropped.contains(row.id) { dropped }
                }
                .padding(.leading, -10)
                .animation(.easeOut(duration: 0.4), value: m.justDropped.contains(row.id))
            }
        }
    }

    /// 495：赞过亮冷色，不写字
    private var thumbUp: some View {
        let on = line.praised == true
        return Button { m.praise(window, row.id) } label: {
            Image(systemName: on ? "hand.thumbsup.fill" : "hand.thumbsup")
                .font(.system(size: 14))
                .foregroundStyle(Color(on ? Ink.cool : Ink.text3))
                .opacity(on ? 1 : 0.6)
                .frame(width: 40, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.t("bots.like"))
        .accessibilityIdentifier("bots.up.\(line.msg ?? "")")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private var thumbDown: some View {
        let on = line.reaction == "down"
        return Button { m.dislike(window, row.id) } label: {
            Image(systemName: on ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                .font(.system(size: 14))
                .foregroundStyle(Color(on ? Ink.accent : Ink.text3))
                .opacity(on ? 1 : 0.6)
                .frame(width: 40, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.t(m.libraryItem(line) != nil ? "lib.drop" : "bots.dislike"))
        .accessibilityIdentifier("bots.down.\(line.msg ?? "")")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// 258：设计图点了 👎：一行小字「不留了 · 撤回」，几秒后淡掉
    private var dropped: some View {
        HStack(spacing: 2) {
            Text(t.t("lib.dropped") + " ·")
                .font(.system(size: 13))
                .foregroundStyle(Color(Ink.text3))
                .accessibilityIdentifier("bots.dropped.\(line.msg ?? "")")
            Button { m.dislike(window, row.id) } label: {
                Text(t.t("lib.undo"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(Ink.accent))
                    .frame(minWidth: 36, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("bots.undo.\(line.msg ?? "")")
        }
        .transition(.opacity)
    }
}

// ================================================================ 252 图
/// 点开看的一组图
struct BotShown: Identifiable {
    let id = UUID()
    let names: [String]
    let index: Int
}

/// 聊天窗里的一张：第一张（裁出来的那块）铺满，后面的（整屏小图）小一号；四角跟聊天气泡一样圆；点开全屏，长按存相册
/// 265：宽高只读文件头，先按比例占好位置（排版不等图）；气泡里放按显示大小缩过的小图，后台解码；原图只在全屏看时读
private struct BotPicture: View {
    let name: String
    let first: Bool
    let id: String
    let open: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var scale
    @State private var thumb: UIImage?

    var body: some View {
        let _ = SendClock.shared.count("pic")
        if let size = OpenClock.shared.measure("pic", { BotPictures.size(name) }), size.height > 0 {
            let ratio = size.width / size.height
            let tall: CGFloat = first ? 340 : 220                    // 竖长的图别把一屏占满
            let wide: CGFloat = first ? 600 : 240
            let w = min(wide, tall * ratio)
            let px = Int((max(w, w / ratio) * max(scale, 1)).rounded(.up))
            let img = thumb ?? BotPictures.cachedThumb(name, px: px)
            ZStack {
                if let img {
                    Image(uiImage: img).resizable()
                } else {
                    Color(Ink.paperEdge).opacity(0.35)
                }
            }
            .task(id: name) { if img == nil { thumb = await BotPictures.thumb(name, px: px) } }
            .aspectRatio(ratio, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .frame(maxWidth: min(wide, tall * ratio), alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
            .onLongPressGesture { BotPictures.keep(name, app: app) }
            .accessibilityElement()
            .accessibilityAddTraits([.isImage, .isButton])
            .accessibilityLabel(app.lang.t("bots.picture"))
            .accessibilityAction { open() }
            .accessibilityAction(named: Text(app.lang.t("share.save"))) { BotPictures.keep(name, app: app) }
            .accessibilityIdentifier("bots.pic.\(id)")
        }
    }
}

/// 全屏看：双指放大、左右滑看这条里的下一张、长按存相册、点一下收起
private struct BotPictureViewer: View {
    let shown: BotShown
    @State private var page: Int
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    init(shown: BotShown) {
        self.shown = shown
        _page = State(initialValue: shown.index)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $page) {
                ForEach(Array(shown.names.enumerated()), id: \.offset) { p in
                    if let img = BotPictures.image(p.element) {
                        ZoomableImage(image: img, name: "bots.viewer.image.\(p.offset)",
                                      onTap: { dismiss() }, onLongPress: { BotPictures.keep(p.element, app: app) })
                            .ignoresSafeArea()
                            .tag(p.offset)
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: shown.names.count > 1 ? .automatic : .never))
            .ignoresSafeArea()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background { Circle().fill(.white.opacity(0.18)) }
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 12)
            .padding(.top, 4)
            .accessibilityLabel(app.lang.t("common.close"))
            .accessibilityIdentifier("bots.viewer.close")
        }
        .overlay(alignment: .bottom) { ToastView() }
        .statusBarHidden()
    }
}

// ================================================================ 259 文案风格
/// 大文本框：整段粘进来，换行、缩进照留
private struct StyleBox: View {
    @Binding var text: String
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(app.lang.t("bots.styleHint"))
                    .foregroundStyle(Color(Ink.text3))
                    .padding(.top, 8)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            TextEditor(text: $text)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 150, maxHeight: 320)
                .accessibilityIdentifier("bots.style")
        }
        .font(.system(size: 16))
    }
}

// ================================================================ 建机器人
/// 256：新建页顶上那一句：缺什么、哪里不对、大管家回的原话
private struct NewNote: View {
    let text: String
    let bad: Bool

    var body: some View {
        if !text.isEmpty {
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(Color(bad ? Ink.danger : Ink.text3))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 4)
                .accessibilityIdentifier(bad ? "bots.error" : "bots.hint")
        }
    }
}

private extension View {
    /// 256：填了字又点返回，先问一句
    @MainActor func dropAsk(_ asking: Binding<Bool>, _ t: Lang, drop: @escaping () -> Void) -> some View {
        alert(t.t("bots.dropAsk"), isPresented: asking) {                    // 用弹窗：两个按钮一定都在
            Button(t.t("bots.dropYes"), role: .destructive, action: drop)
            Button(t.t("bots.dropNo"), role: .cancel) {}
        }
    }
}

private struct NewBotView: View {
    @Environment(AppModel.self) private var app
    @State private var asking = false

    private var t: Lang { app.lang }

    var body: some View {
        @Bindable var m = BotsModel.shared
        let d = m.newBot
        let busy = m.busy.contains("new")
        let taken = m.roster.map(\.name)
        let line = topLine(d, BotNew.nameProblem(d.name, taken: taken), m.newError[.newBot])
        VStack(spacing: 0) {
            BotHeader(title: t.t("bots.newTitle"),
                      onBack: { if d.dirty && !busy { asking = true } else { leave() } },
                      make: BotMake(ready: d.ready(taken: taken), busy: busy) { m.create() })
            NewNote(text: line.text, bad: line.bad)
            Form {
                Section(t.t("bots.name")) {
                    TextField("", text: $m.newBot.name)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("bots.name")
                }
                Section(t.t("bots.persona")) {
                    TextField(t.t("bots.personaHint"), text: $m.newBot.persona, axis: .vertical)
                        .lineLimit(4...12)
                        .accessibilityIdentifier("bots.persona")
                }
                Section(t.t("bots.styleNew")) { StyleBox(text: $m.newBot.style) }
                Section(t.t("bots.desc")) {
                    TextField(t.t("bots.descNew"), text: $m.newBot.desc).accessibilityIdentifier("bots.desc")
                }
            }
            .disabled(busy)
            .scrollContentBackground(.hidden)
        }
        .onChange(of: m.newBot) { _, _ in m.newError[.newBot] = nil }         // 改了一个字，上回那句就撤了
        .dropAsk($asking, t) {
            BotsModel.shared.newBot = BotDraft()
            BotsModel.shared.newError[.newBot] = nil
            leave()
        }
    }

    private func leave() {
        if BotsModel.shared.path.last == .newBot { BotsModel.shared.path.removeLast() }
    }

    /// 名字不对 → 大管家回的话 → 还缺什么 → 建出来的名字跟打的不一样
    private func topLine(_ d: BotDraft, _ problem: BotNew.Problem?, _ error: String?) -> (text: String, bad: Bool) {
        switch problem {
        case .nameEmpty?: return (t.t("bots.nameNothing"), true)
        case .nameTooLong(let n)?: return (t.f("bots.nameLong", String(n)), true)
        case .nameTaken(let name)?: return (t.f("bots.nameTaken", name), true)
        case .none: break
        }
        if let n = BotNew.styleTooLong(d.style) { return (t.f("bots.styleLong", String(n)), true) }
        if let error { return (error, true) }
        let missing = d.missing.map { t.t($0 == .name ? "bots.needName" : "bots.needPersona") }
        if !missing.isEmpty { return (t.f("bots.need", missing.joined(separator: t.isZh ? "、" : ", ")), false) }
        let name = BotNew.cleanName(d.name)
        return (name == d.name.trimmingCharacters(in: .whitespacesAndNewlines) ? "" : t.f("bots.nameAs", name), false)
    }
}

// ================================================================ 机器人资料页
private struct BotProfileView: View {
    let id: String
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var desc = ""
    @State private var persona = ""
    @State private var style = ""
    /// 上回照着填的人设、文案风格：他没动过才让晚到的资料盖上去
    @State private var filled = ""
    @State private var filledStyle = ""
    @State private var asking = false
    /// 336：点开改的那条
    @State private var editing: BotSkill?
    @State private var editText = ""

    private var t: Lang { app.lang }
    private var m: BotsModel { BotsModel.shared }
    private var scribe: Bool { id == BotID.shutong }

    var body: some View {
        let card = m.card(id)
        let profile = m.profiles[id]
        let styled = BotNew.cleanStyle(style) != BotNew.cleanStyle(profile?.style ?? "")
        let changed = name != (card?.name ?? "") || desc != (card?.desc ?? "") || persona != (profile?.persona ?? "") || styled
        let long = BotNew.styleTooLong(style)
        VStack(spacing: 0) {
            BotHeader(title: m.name(id))
            List {
                if scribe {
                    Section { Text(t.t("bots.builtin")).font(.system(size: 14)).foregroundStyle(Color(Ink.text2)) }
                    styleSection(long)
                    Section {
                        Button(t.t("bots.save")) { m.editStyle(id, style: style) }
                            .disabled(!styled || long != nil || profile == nil || m.busy.contains(id))
                            .accessibilityIdentifier("bots.save")
                    }
                } else {
                    Section(t.t("bots.name")) { TextField("", text: $name).accessibilityIdentifier("bots.name") }
                    Section(t.t("bots.desc")) { TextField(t.t("bots.descHint"), text: $desc).accessibilityIdentifier("bots.desc") }
                    Section(t.t("bots.persona")) {
                        TextField(t.t("bots.personaHint"), text: $persona, axis: .vertical)
                            .lineLimit(3...12)
                            .accessibilityIdentifier("bots.persona")
                    }
                    styleSection(long)
                    Section {
                        Button(t.t("bots.save")) { m.edit(id, name: name, desc: desc, persona: persona, style: styled ? style : nil) }
                            .disabled(!changed || long != nil || profile == nil || m.busy.contains(id) || name.isEmpty || desc.isEmpty)
                            .accessibilityIdentifier("bots.save")
                    }
                }
                if !scribe { jobsSection }
                if !scribe { skillsSection(profile) }
                if !scribe { casesSection(profile) }
                Section(t.t("bots.memory")) {
                    if let profile {
                        if profile.memory.isEmpty { Text(t.t("bots.noMemory")).foregroundStyle(Color(Ink.text3)) }
                        // 458：右划扔（DeletableList），5 秒内能撤销，过了才叫大管家忘掉
                        ForEach(profile.memory.filter { !later.has(memoKey($0)) }, id: \.self) { memo in
                            MemoRow(memo: memo)
                                .deletableRow(nil, restyle: false, title: t.t("trash.swipe")) {
                                    later.trash(memoKey(memo), text: gone(memo.text), app: app) { m.forget(id, memo) }
                                }
                        }
                    } else {
                        Text(t.t("bots.loading")).foregroundStyle(Color(Ink.text3))
                    }
                }
                if !scribe {
                    Section {
                        Button(t.t("bots.delete"), role: .destructive) { asking = true }
                            .accessibilityIdentifier("bots.delete")
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .alert(t.t("bots.skillEdit"), isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("", text: $editText).accessibilityIdentifier("bots.skill.field")
            Button(t.t("common.cancel"), role: .cancel) { editing = nil }
            Button(t.t("bots.save")) {
                if let e = editing { m.editSkill(id, e, to: editText) }
                editing = nil
            }
            .accessibilityIdentifier("bots.skill.save")
        }
        .confirmationDialog(t.f("bots.fireAsk", m.name(id)), isPresented: $asking, titleVisibility: .visible) {
            Button(t.t("bots.fireYes"), role: .destructive) { m.delete(id) }
            Button(t.t("common.cancel"), role: .cancel) {}
        }
        .onAppear { fill() }
        .onChange(of: m.profiles[id]) { _, _ in if !changedByHim { fill() } }
    }

    /// 259：人设下面一栏文案风格；太长了底下说一句
    @ViewBuilder private func styleSection(_ long: Int?) -> some View {
        Section {
            StyleBox(text: $style)
        } header: {
            Text(t.t("bots.style"))
        } footer: {
            if let long { Text(t.f("bots.styleLong", String(long))).foregroundStyle(Color(Ink.danger)) }
        }
    }

    /// 336：本事本。一条一行：那句话，底下小字「类别 · 月-日」；被顶掉的划掉变淡。右划扔（458），点开改。
    /// 头上一句「这行活：……」，脚下一行整理过 / 出处（有才写）
    @ViewBuilder private func skillsSection(_ profile: BotProfile?) -> some View {
        Section {
            if let profile {
                let items = Skill336.sorted(profile.skills)
                if items.isEmpty { Text(t.t("bots.noSkills")).font(.system(size: 14)).foregroundStyle(Color(Ink.text3)) }
                ForEach(items.filter { !later.has(skillKey($0)) }) { item in
                    Button {
                        editText = item.text
                        editing = item
                    } label: {
                        SkillRow(item: item, kind: t.t(Skill336.kindKey(item.kind)))
                    }
                    .buttonStyle(.plain)
                    .deletableRow(nil, restyle: false, title: t.t("trash.swipe")) {           // 458：右划扔，5 秒后才真删
                        later.trash(skillKey(item), text: gone(item.text), app: app) { m.deleteSkill(id, item) }
                    }
                }
            } else {
                Text(t.t("bots.loading")).foregroundStyle(Color(Ink.text3))
            }
        } header: {
            Text(t.t("bots.skills"))
        } footer: {
            let s = profile?.skills
            let foot = [s?.line, s?.tidied.map { t.f("bots.skillTidied", $0) }, s?.source.map { t.f("bots.skillSource", $0) }]
                .compactMap { $0 }.filter { !$0.isEmpty }
            if !foot.isEmpty {
                Text(foot.joined(separator: "\n")).font(.system(size: 12)).foregroundStyle(Color(Ink.text3))
                    .accessibilityIdentifier("bots.skills.foot")
            }
        }
    }

    /// 495：案例：他赞过的话和好在哪。撤回了的不画；一条没有就整节不出
    @ViewBuilder private func casesSection(_ profile: BotProfile?) -> some View {
        let cases = (profile?.cases ?? []).filter { $0.struck != true && !($0.text ?? "").isEmpty }
        if !cases.isEmpty {
            Section(t.t("bots.cases")) {
                ForEach(Array(cases.enumerated()), id: \.offset) { _, c in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(c.text ?? "").font(.system(size: 15)).foregroundStyle(Color(Ink.text))
                        if let why = c.why, !why.isEmpty {
                            Text(t.f("bots.case.why", why)).font(.system(size: 13)).foregroundStyle(Color(Ink.text2))
                        }
                        if let d = c.date, !d.isEmpty {
                            Text(d).font(.system(size: 12).monospacedDigit()).foregroundStyle(Color(Ink.text3))
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 252：定时活，一条一行：什么时候、干什么，右边开关；右划扔（458）。新增在聊天里跟它说
    @ViewBuilder private var jobsSection: some View {
        Section(t.t("bots.jobs")) {
            if let list = m.jobs[id] {
                if list.isEmpty { Text(t.t("bots.noJobs")).font(.system(size: 14)).foregroundStyle(Color(Ink.text3)) }
                ForEach(list.filter { !later.has("job.\(id).\($0.id)") }) { j in
                    Toggle(isOn: Binding(get: { j.on }, set: { m.setJob(id, j.id, on: $0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(j.when).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(Ink.text))
                            Text(j.title).font(.system(size: 13)).foregroundStyle(Color(Ink.text2)).lineLimit(2)
                        }
                    }
                    .tint(Color(Ink.accent))
                    .accessibilityIdentifier("bots.job.\(j.id)")
                    .deletableRow(nil, restyle: false, title: t.t("trash.swipe")) {           // 458：右划扔，5 秒后才真删
                        later.trash("job.\(id).\(j.id)", text: gone(j.title), app: app) { m.deleteJob(id, j.id) }
                    }
                }
            } else {
                Text(m.jobsError[id] ?? t.t("bots.loading")).foregroundStyle(Color(Ink.text3))
            }
        }
    }

    // ---- 458：记性、本事、定时活右划扔：先藏 5 秒（TrashLater），能撤销
    private var later: TrashLater { TrashLater.shared }
    private func memoKey(_ memo: BotMemo) -> String { "memo.\(id).\(memo.text)" }
    private func skillKey(_ item: BotSkill) -> String { "skill.\(id).\(item.text)" }
    private func gone(_ text: String) -> String {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.f("trash.gone", s.count > 16 ? String(s.prefix(16)) + "…" : s)
    }

    /// 他改过名字、说明、人设以后，晚到的资料不盖掉
    private var changedByHim: Bool {
        guard let c = m.card(id) else { return false }
        return (!name.isEmpty && name != c.name) || (!desc.isEmpty && desc != c.desc) || persona != filled || style != filledStyle
    }

    private func fill() {
        let card = m.card(id)
        name = card?.name ?? ""
        desc = card?.desc ?? ""
        persona = m.profiles[id]?.persona ?? ""
        style = m.profiles[id]?.style ?? ""
        filled = persona
        filledStyle = style
    }
}

/// 336：本事本的一条
private struct SkillRow: View {
    let item: BotSkill
    let kind: String

    var body: some View {
        let gone = item.struck == true
        VStack(alignment: .leading, spacing: 2) {
            Text(item.text).font(.system(size: 15)).foregroundStyle(Color(gone ? Ink.text3 : Ink.text)).strikethrough(gone)
            Text(item.date.isEmpty ? kind : kind + " · " + Skill336.shortDate(item.date))
                .font(.system(size: 12)).foregroundStyle(Color(Ink.text3))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bots.skill")
    }
}

private struct MemoRow: View {
    let memo: BotMemo

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(memo.text).font(.system(size: 15)).foregroundStyle(Color(Ink.text))
            if !memo.date.isEmpty { Text(memo.date).font(.system(size: 12)).foregroundStyle(Color(Ink.text3)) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bots.memo")
    }
}

// ================================================================ 拉群、群资料页
/// 勾成员的一行
private struct PickRow: View {
    let card: BotCard
    let on: Bool
    let tap: () -> Void
    private var m: BotsModel { BotsModel.shared }

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 10) {
                BotAvatar(id: card.id, name: m.name(card.id), size: 28)
                Text(m.name(card.id)).foregroundStyle(Color(Ink.text))
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(Color(on ? Ink.accent : Ink.text3))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bots.pick.\(card.id)")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

private struct NewGroupView: View {
    @Environment(AppModel.self) private var app
    @State private var asking = false

    private var t: Lang { app.lang }

    var body: some View {
        @Bindable var m = BotsModel.shared
        let d = m.newGroup
        let busy = m.busy.contains("newGroup")
        let line = topLine(d, m.newError[.newGroup])
        VStack(spacing: 0) {
            BotHeader(title: t.t("bots.groupTitle"),
                      onBack: { if d.dirty && !busy { asking = true } else { leave() } },
                      make: BotMake(ready: d.ready, busy: busy) { m.createGroup() })
            NewNote(text: line.text, bad: line.bad)
            List {
                Section(t.t("bots.groupName")) {
                    TextField("", text: $m.newGroup.name)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("bots.groupName")
                }
                Section(t.t("bots.members")) {
                    ForEach(m.roster) { b in
                        PickRow(card: b, on: d.members.contains(b.id)) {
                            if let i = m.newGroup.members.firstIndex(of: b.id) {
                                m.newGroup.members.remove(at: i)
                            } else if m.newGroup.members.count < BotGroupDraft.membersMax {
                                m.newGroup.members.append(b.id)
                            }
                        }
                    }
                }
            }
            .disabled(busy)
            .scrollContentBackground(.hidden)
        }
        .onAppear {
            // 上回勾的里有删掉了的：拿掉，不然大管家不认
            let alive = Set(m.roster.map(\.id))
            if m.newGroup.members.contains(where: { !alive.contains($0) }) { m.newGroup.members.removeAll { !alive.contains($0) } }
        }
        .onChange(of: m.newGroup) { _, _ in m.newError[.newGroup] = nil }
        .dropAsk($asking, t) {
            BotsModel.shared.newGroup = BotGroupDraft()
            BotsModel.shared.newError[.newGroup] = nil
            leave()
        }
    }

    private func leave() {
        if BotsModel.shared.path.last == .newGroup { BotsModel.shared.path.removeLast() }
    }

    private func topLine(_ d: BotGroupDraft, _ error: String?) -> (text: String, bad: Bool) {
        if let n = d.nameTooLong { return (t.f("bots.groupLong", String(n)), true) }
        if let error { return (error, true) }
        var missing: [String] = []
        if d.sentName.isEmpty { missing.append(t.t("bots.needGroupName")) }
        if d.short > 0 { missing.append(t.f("bots.needMembers", String(d.short))) }
        return (missing.isEmpty ? "" : t.f("bots.need", missing.joined(separator: t.isZh ? "、" : ", ")), false)
    }
}

private struct GroupProfileView: View {
    let id: String
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var picked: [String] = []
    @State private var chief = BotID.shutong
    @State private var asking = false

    private var t: Lang { app.lang }
    private var m: BotsModel { BotsModel.shared }

    /// 总管：群里的，或者小书童
    private var chiefs: [String] { picked.contains(BotID.shutong) ? picked : [BotID.shutong] + picked }

    var body: some View {
        let g = m.group(id)
        let changed = name != (g?.name ?? "") || picked != (g?.members ?? []) || chief != (g?.chief ?? BotID.shutong)
        VStack(spacing: 0) {
            BotHeader(title: m.name(id))
            List {
                Section(t.t("bots.groupName")) { TextField("", text: $name).accessibilityIdentifier("bots.groupName") }
                Section(t.t("bots.members")) {
                    ForEach(m.roster) { b in
                        PickRow(card: b, on: picked.contains(b.id)) {
                            if let i = picked.firstIndex(of: b.id) { picked.remove(at: i) } else if picked.count < 6 { picked.append(b.id) }
                            if !chiefs.contains(chief) { chief = BotID.shutong }
                        }
                    }
                }
                Section {
                    Picker(t.t("bots.chief"), selection: $chief) {
                        ForEach(chiefs, id: \.self) { Text(m.name($0)).tag($0) }
                    }
                    .accessibilityIdentifier("bots.chief")
                }
                if let mem = g?.memory, !mem.isEmpty {
                    Section(t.t("bots.groupMemory")) { ForEach(mem, id: \.self) { MemoRow(memo: $0) } }
                }
                Section {
                    Button(t.t("bots.save")) { m.editGroup(id, name: name, members: picked, chief: chief) }
                        .disabled(!changed || name.isEmpty || !(2...6).contains(picked.count) || m.busy.contains(id))
                        .accessibilityIdentifier("bots.save")
                }
                Section {
                    Button(t.t("bots.deleteGroup"), role: .destructive) { asking = true }
                        .accessibilityIdentifier("bots.delete")
                }
            }
            .scrollContentBackground(.hidden)
        }
        .confirmationDialog(t.f("bots.deleteAsk", m.name(id)), isPresented: $asking, titleVisibility: .visible) {
            Button(t.t("bots.deleteYes"), role: .destructive) { m.deleteGroup(id) }
            Button(t.t("common.cancel"), role: .cancel) {}
        }
        .onAppear {
            guard let g = m.group(id) else { return }
            name = g.name
            picked = g.members
            chief = g.chief
        }
    }
}
