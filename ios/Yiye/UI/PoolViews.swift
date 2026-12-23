import SwiftUI
import UIKit
import YiyeKit

// 463 认知化粪池（工具箱里一格，盖满的一页）。他书架上读过的书，按类一层一层沉着；问一句，电脑翻原文答回来，好的一点存进思想排泄物。
// 摆法是「地层」：一类一层，越往下越深；每层一排书脊（原文在 = 实心，还没放 = 虚线，读不了 = 暗的带叹号；顶上小点 = 章节地图画好了），
// 下面是这一层的思考工具（点开看四样），最底下一层是「工具互殴」。整页固定暗色冷调，不跟整体配色走。
// 状态在 Store/PoolDesk.swift，规则在 YiyeKit Pool463.swift。删一串用 DeletableList 的右划（所以书架那页是 List）。
// 513 传书的入口、进度在 UI/PoolPutViews.swift。
// 467 的小字、星、「记下了」、统计、右上角「…」在 UI/PoolTaste.swift，这里只接线。

/// 这一页的几处开关
enum PoolLook {
    /// 回答下面那行「翻了 3 章」和「想翻没原文」：他定过回答里不点名，这一行可能要关（聊天那边在问他）。false = 不显示
    static let showTrail = true
    /// 问过的一次露几串，多的点「全部」
    static let recent = 3
}

// ---------------------------------------------------------------- 颜色：暗、冷，不用红橙粉
enum PoolInk {
    static let bg = Color(pool: 0x0A0F17)
    static let raised = Color(pool: 0x111925)
    static let card = Color(pool: 0x16202E)
    static let line = Color.white.opacity(0.07)
    static let text = Color(pool: 0xE6ECF4)
    static let text2 = Color(pool: 0x95A4B7)
    static let text3 = Color(pool: 0x5F6E82)
    static let cool = Color(uiColor: Ink.cool)
    /// 一类一个色相（蓝、青、绿松、靛、钢）；「还没归类」灰
    private static let hues: [UInt32] = [0x5B8DEF, 0x4FB6D8, 0x52C7A8, 0x8C8CF0, 0x7FA3C6]
    static func hue(_ index: Int, loose: Bool = false) -> Color {
        loose ? Color(pool: 0x6B7A8F) : Color(pool: hues[index % hues.count])
    }
    /// 第几层的底色：越往下越深
    static func layer(_ index: Int, of count: Int) -> Color {
        let k = count <= 1 ? 0 : Double(index) / Double(count - 1)
        return Color(red: 0.075 - 0.03 * k, green: 0.105 - 0.04 * k, blue: 0.155 - 0.05 * k)
    }
}

extension Color {
    init(pool hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// 盖满的那一页（RootView 里一行 .modifier(PoolCover())）
struct PoolCover: ViewModifier {
    @Bindable private var pool = PoolDesk.shared

    func body(content: Content) -> some View {
        content.background { Color.clear.fullScreenCover(isPresented: $pool.open) { PoolScreen().hangScreen("认知化粪池") } }
    }
}

struct PoolScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var d = PoolDesk.shared
        NavigationStack(path: $d.path) {
            PoolHome()
                .navigationDestination(for: String.self) { id in PoolThreadScreen(threadID: id) }
                .toolbar(.hidden, for: .navigationBar)
        }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, 70) }
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .tint(PoolInk.cool)
        .onAppear { d.opened() }
        .onDisappear { if !d.open { d.closed() } }
    }
}

// ---------------------------------------------------------------- 书架那一页
private struct PoolHome: View {
    @Environment(AppModel.self) private var app
    @State private var tool: PoolToolPick?
    @State private var all = false
    @FocusState private var typing: Bool

    private var t: Lang { app.lang }

    var body: some View {
        let d = PoolDesk.shared
        // @Observable 的东西在这一页的 body 里先读，再往下传进 List 的格子（格子自己读不一定刷新）
        let shelf = d.shelf
        let threads = d.log.threads(in: d.cat).filter { !d.hidden($0.id) }      // 467：站在一类，只露归到这一类的
        let stats = d.stats
        let shown = all ? threads : Array(threads.prefix(PoolLook.recent))
        let cat = d.cat, book = d.book
        let paired = d.paired, deskOn = d.deskOn
        let ask = d.shelfAsk
        let puts = PoolPutDesk.shared.shown                                     // 513：传着的、排着的、刚传完的
        let more: String? = threads.count > PoolLook.recent ? (all ? t.t("pool.less") : t.f("pool.all", threads.count)) : nil
        VStack(spacing: 0) {
            PoolTopBar(title: nil) { d.open = false }
                .overlay(alignment: .trailing) { PoolGradeMenu().padding(.trailing, 14) }
            List {
                PoolHeader(shelf: shelf, ask: ask, paired: paired, deskOn: deskOn)
                    .plainRow(top: 4, bottom: 18)
                if !puts.isEmpty {
                    ForEach(puts) { p in
                        PoolPutRow(item: p, paired: paired)
                            .deletableRow(nil, insets: EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16), title: t.t("trash.swipe"),
                                          trash: { PoolPutDesk.shared.trash(p.id) })
                            .accessibilityIdentifier("pool.put.row")
                    }
                    Color.clear.frame(height: 14).plainRow(top: 0, bottom: 0)
                }
                if !threads.isEmpty {
                    PoolSectionLabel(text: t.t("pool.asked"), trailing: more) {
                        withAnimation(.easeOut(duration: 0.2)) { all.toggle() }
                    }
                    .plainRow(top: 0, bottom: 6)
                    ForEach(shown) { th in
                        PoolThreadRow(thread: th, line: lineText(th, paired: paired, deskOn: deskOn))
                            .deletableRow(nil, insets: EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16), title: t.t("trash.swipe"),
                                          trash: { d.trash(th.id) }, open: { d.enter(th.id) })
                            .accessibilityIdentifier("pool.thread")
                    }
                    Color.clear.frame(height: 14).plainRow(top: 0, bottom: 0)
                }
                if let shelf, !shelf.isEmpty {
                    PoolSectionLabel(text: t.t("pool.strata"), trailing: nil, tap: nil).plainRow(top: 0, bottom: 8)
                    ForEach(Array(shelf.cats.enumerated()), id: \.element.id) { i, c in
                        PoolLayer(cat: c, index: i, count: shelf.cats.count, shelf: shelf, standing: cat == c.id, book: book,
                                  puts: puts, tool: { tool = PoolToolPick(id: $0) })
                            .plainRow(top: 0, bottom: 0)
                    }
                    if !shelf.fights.isEmpty {
                        PoolFights(shelf: shelf, tool: { tool = PoolToolPick(id: $0) })
                            .plainRow(top: 22, bottom: 24)
                    }
                }
                if let stats, stats.judged > 0 {
                    PoolStatsLine(stats: stats).plainRow(top: 4, bottom: 24)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .environment(\.defaultMinListRowHeight, 1)
            PoolAskBar(shelf: shelf, cat: cat, book: book, placeholder: t.t("pool.ask.new"), typing: $typing)
        }
        .background(PoolInk.bg.ignoresSafeArea())
        .modifier(PoolPutPicker())
        .sheet(item: $tool) { p in
            if let shelf { PoolToolSheet(shelf: shelf, toolID: p.id) }
        }
        .task {                                                           // 截图用：直接开着一把工具
            if let id = d.demoTool {
                d.demoTool = nil
                try? await Task.sleep(nanoseconds: 500_000_000)
                tool = PoolToolPick(id: id)
            }
        }
    }

    private func lineText(_ th: PoolThread, paired: Bool, deskOn: Bool) -> String {
        guard let last = th.turns.last else { return "" }
        return PoolText.line(PoolLog.line(last, paired: paired, deskOn: deskOn), t)
    }
}

struct PoolToolPick: Identifiable { let id: String }

private extension View {
    func plainRow(top: CGFloat, bottom: CGFloat) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// 顶栏：左边返回或关，中间小标题（书架那页不写，大标题在下面）
private struct PoolTopBar: View {
    let title: String?
    var back = false
    let action: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 8) {
            Button(action: action) {
                Image(systemName: back ? "chevron.left" : "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PoolInk.text2)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(PoolInk.card))
            }
            .accessibilityLabel(app.lang.t(back ? "pool.back" : "common.close"))
            .accessibilityIdentifier(back ? "pool.back" : "pool.close")
            if let title {
                Text(verbatim: title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(PoolInk.text)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.trailing, 44)
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }
}

/// 大标题、一句副标题、这一页的家底（几本、原文在几本、几把工具），书架没到时一句人话
private struct PoolHeader: View {
    let shelf: PoolShelf?
    let ask: PoolDesk.ShelfAsk
    let paired: Bool
    let deskOn: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                Text(t.t("pool.title"))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(PoolInk.text)
                    .accessibilityIdentifier("pool.heading")
                Spacer(minLength: 8)
                PoolPutButton(book: nil)
            }
            Text(t.t("pool.subtitle"))
                .font(.system(size: 15))
                .foregroundStyle(PoolInk.text2)
            if let shelf, !shelf.isEmpty {
                let n = shelf.counts
                Text(t.f("pool.counts", n.books, n.ok, n.tools))
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(PoolInk.text3)
                    .padding(.top, 6)
            } else {
                Text(emptyLine(t))
                    .font(.system(size: 14))
                    .foregroundStyle(PoolInk.text2)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(PoolInk.raised))
                    .padding(.top, 12)
                    .accessibilityIdentifier("pool.noShelf")
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func emptyLine(_ t: Lang) -> String {
        if !paired { return t.t("pool.shelf.noPair") }
        switch ask {
        case .asking: return t.t("pool.shelf.asking")
        case .unsupported: return t.t("pool.shelf.old")
        default: return deskOn ? t.t("pool.shelf.asking") : t.t("pool.shelf.none")
        }
    }
}

private struct PoolSectionLabel: View {
    let text: String
    let trailing: String?
    let tap: (() -> Void)?

    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PoolInk.text3)
                .textCase(.uppercase)
                .kerning(0.6)
            Spacer()
            if let trailing, let tap {
                Button(trailing, action: tap)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PoolInk.cool)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pool.all")
            }
        }
        .padding(.horizontal, 20)
    }
}

/// 问过的一行：名字、最后一问那行小字；有答回来没看的，左边一个冷色小点
private struct PoolThreadRow: View {
    let thread: PoolThread
    let line: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(thread.unread ? PoolInk.cool : Color.clear)
                .frame(width: 8, height: 8)
                .padding(.top, 7)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: thread.name)
                    .font(.system(size: 16, weight: thread.unread ? .semibold : .regular))
                    .foregroundStyle(PoolInk.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(verbatim: line)
                    .font(.system(size: 12))
                    .foregroundStyle(PoolInk.text3)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PoolInk.text3)
                .padding(.top, 5)
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(PoolInk.raised))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(thread.unread ? "unread" : "")
    }
}

// ---------------------------------------------------------------- 一层（一类）
private struct PoolLayer: View {
    let cat: PoolCat
    let index: Int
    let count: Int
    let shelf: PoolShelf
    let standing: Bool
    let book: String?
    /// 513：在传的那几本
    let puts: [PoolPutItem]
    let tool: (String) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        let hue = PoolInk.hue(index, loose: cat.isLoose)
        let picked = cat.books.first { $0.id == book }
        VStack(alignment: .leading, spacing: 12) {
            Button { PoolDesk.shared.stand(cat: cat.id) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(String(format: "%02d", index + 1))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(hue)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: cat.name)
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(PoolInk.text)
                        if !cat.line.isEmpty {
                            Text(verbatim: cat.line)
                                .font(.system(size: 14))
                                .foregroundStyle(PoolInk.text2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(standing ? t.t("pool.standing") : t.f("pool.layerCount", cat.books.count, cat.tools.count))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(standing ? hue : PoolInk.text3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .accessibilityIdentifier("pool.layer")
            if !cat.books.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(Array(cat.books.enumerated()), id: \.element.id) { k, b in
                            PoolSpine(book: b, hue: hue, seed: k, picked: b.id == book, rise: puts.last { $0.book == b.id && !$0.landed && $0.phase != .bad }?.progress)
                                .onTapGesture { PoolDesk.shared.stand(book: b.id == book ? nil : b.id) }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 2)
                }
                .scrollClipDisabled()
                Rectangle().fill(hue.opacity(0.25)).frame(height: 1).padding(.horizontal, 20).padding(.top, -12)   // 书脊踩着的那块板
            }
            if let picked {
                PoolBookLine(book: picked, hue: hue)
                    .padding(.horizontal, 20)
                    .transition(.opacity)
                if picked.shelf != .ok, !puts.contains(where: { $0.book == picked.id && $0.phase != .bad }) {
                    PoolPutButton(book: picked.id).padding(.horizontal, 20)
                }
            }
            if !cat.tools.isEmpty {
                PoolFlow(spacing: 8) {
                    ForEach(cat.tools) { tl in
                        Button { tool(tl.id) } label: {
                            PoolChip(number: shelf.number(of: tl.id), name: tl.name, hue: hue)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("pool.tool")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .padding(.vertical, 20)
        .background {
            ZStack(alignment: .leading) {
                PoolInk.layer(index, of: count)
                Rectangle().fill(hue.opacity(standing ? 0.9 : 0.35)).frame(width: standing ? 3 : 2)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(PoolInk.line).frame(height: 0.5) }
        .animation(.easeOut(duration: 0.2), value: book)
    }
}

/// 一本书脊：书名竖着排；高矮按书名长短稍有起伏，一排看着像真书架
private struct PoolSpine: View {
    let book: PoolBook
    let hue: Color
    let seed: Int
    let picked: Bool
    /// 513：正从手机传这一本，传到哪了：书脊从底下往上填
    var rise: Double?
    @Environment(AppModel.self) private var app

    var body: some View {
        let h: CGFloat = 104 + CGFloat((seed * 37 + book.title.count * 5) % 34)
        let w: CGFloat = 34
        ZStack {
            shape
            if let rise {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Rectangle().fill(hue.opacity(0.45)).frame(height: h * max(0.06, rise))
                }
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .animation(.easeOut(duration: 0.4), value: rise)
            }
            VStack(spacing: 0) {
                mapDot.frame(height: 14)
                spineTitle(h - 30)
                    .frame(maxHeight: .infinity)
                if book.shelf == .bad {
                    Image(systemName: "exclamationmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(PoolInk.text2)
                        .frame(height: 14)
                } else {
                    Color.clear.frame(height: 8)
                }
            }
            .padding(.vertical, 4)
        }
        .frame(width: w, height: h)
        .offset(y: picked ? -8 : 0)
        .shadow(color: .black.opacity(picked ? 0.5 : 0), radius: 6, y: 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: book.title))
        .accessibilityValue(Text(PoolText.bookState(book, app.lang)))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("pool.book")
    }

    @ViewBuilder private var shape: some View {
        let r = RoundedRectangle(cornerRadius: 5, style: .continuous)
        switch book.shelf {
        case .ok:
            r.fill(LinearGradient(colors: [hue.opacity(0.95), hue.opacity(0.7)], startPoint: .leading, endPoint: .trailing))
                .overlay(r.strokeBorder(Color.white.opacity(picked ? 0.8 : 0.12), lineWidth: picked ? 1.5 : 0.5))
        case .none:
            r.fill(hue.opacity(0.06))
                .overlay(r.strokeBorder(hue.opacity(picked ? 0.9 : 0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
        case .bad:
            r.fill(Color(pool: 0x1B2230))
                .overlay(r.strokeBorder(PoolInk.text3.opacity(picked ? 0.9 : 0.5), lineWidth: 1))
        }
    }

    /// 顶上小点：章节地图画好了 = 实心，画着 = 空心，没画 = 没有
    @ViewBuilder private var mapDot: some View {
        let c: Color = book.shelf == .ok ? .white.opacity(0.9) : hue
        switch book.map {
        case "done": Circle().fill(c).frame(width: 5, height: 5)
        case "doing": Circle().strokeBorder(c, lineWidth: 1).frame(width: 6, height: 6)
        default: Color.clear.frame(width: 5, height: 5)
        }
    }

    @ViewBuilder private func spineTitle(_ len: CGFloat) -> some View {
        let color: Color = book.shelf == .ok ? Color(pool: 0x0A0F17) : (book.shelf == .bad ? PoolInk.text3 : PoolInk.text2)
        let name = book.title.replacingOccurrences(of: "《", with: "").replacingOccurrences(of: "》", with: "")
        if app.lang.isZh || name.unicodeScalars.contains(where: { $0.value > 0x2E80 }) {
            // 中文竖排：一个字一行，放不下的收尾
            Text(verbatim: name.map(String.init).joined(separator: "\n"))
                .font(.system(size: 12, weight: .semibold))
                .lineSpacing(-2)
                .multilineTextAlignment(.center)
                .foregroundStyle(color)
                .minimumScaleFactor(0.6)
                .lineLimit(9)
        } else {
            Text(verbatim: name)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: len)
                .rotationEffect(.degrees(90))
                .frame(width: 20, height: len)
        }
    }
}

/// 点了一本书：书名、原文在不在、地图画了没（还没放的，下面一个「从手机传这本」）
private struct PoolBookLine: View {
    let book: PoolBook
    let hue: Color
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: book.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(PoolInk.text)
                Text(PoolText.bookState(book, t))
                    .font(.system(size: 13))
                    .foregroundStyle(book.shelf == .ok ? hue : PoolInk.text2)
            }
            if book.shelf == .bad, !book.why.isEmpty {
                Text(verbatim: book.why)
                    .font(.system(size: 13))
                    .foregroundStyle(PoolInk.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(t.t("pool.book.askHere"))
                .font(.system(size: 12))
                .foregroundStyle(PoolInk.text3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pool.bookLine")
    }
}

/// 一把工具的小牌：编号 + 名字
private struct PoolChip: View {
    let number: Int?
    let name: String
    let hue: Color

    var body: some View {
        HStack(spacing: 6) {
            if let number {
                Text("\(number)")
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(PoolInk.bg)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(Circle().fill(hue.opacity(0.9)))
            }
            Text(verbatim: name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(PoolInk.text)
                .lineLimit(1)
        }
        .padding(.leading, 5)
        .padding(.trailing, 11)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.white.opacity(0.05)))
        .overlay(Capsule().strokeBorder(hue.opacity(0.3), lineWidth: 0.75))
        .contentShape(Capsule())
    }
}

/// 最底下一层：工具互殴。两张小牌中间一道闪电，下面一段说分界在哪
private struct PoolFights: View {
    let shelf: PoolShelf
    let tool: (String) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PoolSectionLabel(text: app.lang.t("pool.fights"), trailing: nil, tap: nil)
            ForEach(shelf.fights) { f in
                PoolFightCard(shelf: shelf, fight: f, tool: tool)
                    .padding(.horizontal, 16)
            }
        }
    }
}

private struct PoolFightCard: View {
    let shelf: PoolShelf
    let fight: PoolFight
    let tool: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PoolFlow(spacing: 6) {
                side(fight.a)
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(PoolInk.text3)
                    .frame(height: 30)
                side(fight.b)
            }
            Text(verbatim: fight.text)
                .font(.system(size: 14))
                .foregroundStyle(PoolInk.text2)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(PoolInk.raised))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(PoolInk.line, lineWidth: 0.5))
        .accessibilityIdentifier("pool.fight")
    }

    @ViewBuilder private func side(_ id: String) -> some View {
        let i = shelf.cats.firstIndex { $0.tools.contains { $0.id == id } } ?? 0
        let tl = shelf.tool(id)
        Button { tool(id) } label: {
            PoolChip(number: shelf.number(of: id), name: tl?.name ?? id, hue: PoolInk.hue(i, loose: shelf.cats[safe: i]?.isLoose ?? false))
        }
        .buttonStyle(.plain)
        .disabled(tl == nil)
    }
}

fileprivate extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// 一把工具点开：盯着、怎么走、什么时候掏、示范，有打折的带上；跟它打架的几组
private struct PoolToolSheet: View {
    let shelf: PoolShelf
    let toolID: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let t = app.lang
        let i = shelf.cats.firstIndex { $0.tools.contains { $0.id == toolID } } ?? 0
        let hue = PoolInk.hue(i, loose: shelf.cats[safe: i]?.isLoose ?? false)
        ScrollView {
            if let tl = shelf.tool(toolID) {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            if let n = shelf.number(of: tl.id) {
                                Text("\(n)")
                                    .font(.system(size: 13, weight: .bold).monospacedDigit())
                                    .foregroundStyle(PoolInk.bg)
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(hue))
                            }
                            if let c = shelf.cats[safe: i] {
                                Text(verbatim: c.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(hue)
                            }
                            if tl.checked {
                                Label(t.t("pool.tool.checked"), systemImage: "checkmark.seal")
                                    .font(.system(size: 12))
                                    .foregroundStyle(PoolInk.text2)
                            }
                        }
                        Text(verbatim: tl.name)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(PoolInk.text)
                        let src = shelf.sources(of: tl).map { "《\($0.title.trimmingCharacters(in: CharacterSet(charactersIn: "《》")))》" }
                        if !src.isEmpty {
                            Text(verbatim: src.joined(separator: " "))
                                .font(.system(size: 14))
                                .foregroundStyle(PoolInk.text2)
                        }
                    }
                    part(t.t("pool.tool.watch"), tl.watch, big: true, hue: hue)
                    part(t.t("pool.tool.walk"), tl.walk, hue: hue)
                    part(t.t("pool.tool.when"), tl.when, hue: hue)
                    part(t.t("pool.tool.demo"), tl.demo, hue: hue)
                    if !tl.note.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(t.t("pool.tool.note"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(PoolInk.text3)
                            Text(verbatim: tl.note)
                                .font(.system(size: 15))
                                .foregroundStyle(PoolInk.text2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.04)))
                    }
                    let fights = shelf.fights(of: tl.id)
                    if !fights.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(t.t("pool.tool.fights"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(PoolInk.text3)
                            ForEach(fights) { f in
                                PoolFightCard(shelf: shelf, fight: f, tool: { _ in })
                            }
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 26)
                .padding(.bottom, 30)
                .textSelection(.enabled)
            }
        }
        .background(PoolInk.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(PoolInk.bg)
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("pool.toolSheet")
    }

    @ViewBuilder private func part(_ label: String, _ text: String, big: Bool = false, hue: Color) -> some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(hue.opacity(0.9))
                Text(verbatim: text)
                    .font(.system(size: big ? 19 : 16, weight: big ? .semibold : .regular))
                    .foregroundStyle(PoolInk.text)
                    .lineSpacing(big ? 3 : 5)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// ---------------------------------------------------------------- 一串
struct PoolThreadScreen: View {
    let threadID: String
    @Environment(AppModel.self) private var app
    @FocusState private var typing: Bool
    @State private var trailOpen: Set<String> = []

    var body: some View {
        let d = PoolDesk.shared
        let t = app.lang
        let thread = d.log.thread(threadID)
        let paired = d.paired, deskOn = d.deskOn
        let shelf = d.shelf
        let grade = d.grade
        let saved: [String: Bool] = Dictionary(uniqueKeysWithValues: (thread?.turns ?? []).map { ($0.rid, d.savedNote($0) != nil) })
        VStack(spacing: 0) {
            PoolTopBar(title: thread?.name, back: true) { d.path = [] }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(thread?.turns ?? []) { turn in
                            PoolTurnView(turn: turn, line: PoolText.line(PoolLog.line(turn, paired: paired, deskOn: deskOn), t),
                                         place: PoolText.stand(cat: turn.cat, book: turn.book, shelf: shelf),
                                         tag: turn.tag(grade: grade), shelf: shelf,
                                         saved: saved[turn.rid] ?? false,
                                         trailOpen: trailOpen.contains(turn.rid),
                                         toggleTrail: {
                                             withAnimation(.easeOut(duration: 0.2)) {
                                                 if trailOpen.contains(turn.rid) { trailOpen.remove(turn.rid) } else { trailOpen.insert(turn.rid) }
                                             }
                                         })
                                .id(turn.rid)
                        }
                        Color.clear.frame(height: 20).id("end")
                    }
                    .padding(.horizontal, 22)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { proxy.scrollTo(thread?.turns.last?.rid ?? "end", anchor: .top) }
                .onChange(of: thread?.turns.count ?? 0) { _, _ in
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(thread?.turns.last?.rid ?? "end", anchor: .top) }
                }
            }
            PoolAskBar(shelf: shelf, cat: d.cat, book: d.book, placeholder: t.t("pool.ask.more"), typing: $typing)
        }
        .background(PoolInk.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { d.read(threadID) }
        .onChange(of: thread?.unread ?? false) { _, u in if u { d.read(threadID) } }
    }
}

/// 一问一答
private struct PoolTurnView: View {
    let turn: PoolTurn
    let line: String
    let place: String?
    let tag: PoolTag?
    let shelf: PoolShelf?
    let saved: Bool
    let trailOpen: Bool
    let toggleTrail: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        let d = PoolDesk.shared
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5).fill(PoolInk.cool).frame(width: 3)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: turn.q)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(PoolInk.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    if let w = place {
                        Text(verbatim: w)
                            .font(.system(size: 12))
                            .foregroundStyle(PoolInk.text3)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let ack = turn.ack, !ack.isEmpty {
                PoolAck(text: ack)
            }
            if turn.phase == .noted {
                EmptyView()
            } else if turn.phase != .done {
                HStack(spacing: 6) {
                    if turn.phase == .reading || turn.phase == .queued {
                        ProgressView().controlSize(.mini).tint(PoolInk.text3)
                    }
                    Text(verbatim: line)
                        .font(.system(size: 13))
                        .foregroundStyle(turn.phase == .failed ? PoolInk.text2 : PoolInk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("pool.status")
                if turn.phase == .failed {
                    Button(t.t("pool.retry")) { d.retry(turn.rid) }
                        .buttonStyle(PoolButtonStyle())
                        .accessibilityIdentifier("pool.retry")
                }
            } else {
                if let tag {
                    PoolTagLine(turn: turn, tag: tag, shelf: shelf)
                }
                PoolAnswerText(text: turn.text ?? "")
                    .accessibilityIdentifier("pool.answer")
                PoolStars(turn: turn)
                if PoolLook.showTrail {
                    trail(t)
                }
                HStack(spacing: 10) {
                    if saved {
                        Button { d.openSaved(turn) } label: { Label(t.t("pool.saved"), systemImage: "checkmark") }
                            .buttonStyle(PoolButtonStyle(on: true))
                            .accessibilityIdentifier("pool.saved")
                    } else {
                        Button { d.save(turn) } label: { Label(t.t("pool.save"), systemImage: "tray.and.arrow.down") }
                            .buttonStyle(PoolButtonStyle())
                            .accessibilityIdentifier("pool.save")
                    }
                    Spacer()
                    Text(verbatim: line)
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(PoolInk.text3)
                }
            }
        }
        .padding(.vertical, 22)
        .overlay(alignment: .bottom) { Rectangle().fill(PoolInk.line).frame(height: 0.5) }
    }

    @ViewBuilder private func trail(_ t: Lang) -> some View {
        if !turn.trail.isEmpty || !turn.miss.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if !turn.trail.isEmpty {
                    Button(action: toggleTrail) {
                        HStack(spacing: 4) {
                            Text(t.f("pool.trail", turn.trail.count))
                            Image(systemName: trailOpen ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold))
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(PoolInk.text3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pool.trail")
                    if trailOpen {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(turn.trail.enumerated()), id: \.offset) { _, x in
                                Text(verbatim: x.chapter.isEmpty ? x.book : "\(x.book) · \(x.chapter)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(PoolInk.text2)
                            }
                        }
                        .padding(.leading, 2)
                    }
                }
                if !turn.miss.isEmpty {
                    Text(t.f("pool.miss", turn.miss.joined(separator: t.isZh ? "、" : ", ")))
                        .font(.system(size: 12))
                        .foregroundStyle(PoolInk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// 回答：纯文字照段落排，字能选、能拷（一整段 UITextView，选字能跨段）。不当 Markdown 画
private struct PoolAnswerText: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isEditable = false
        v.isSelectable = true
        v.isScrollEnabled = false
        v.backgroundColor = .clear
        v.textContainerInset = .zero
        v.textContainer.lineFragmentPadding = 0
        v.dataDetectorTypes = []
        v.tintColor = Ink.cool
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        let body = PoolNote.paragraphs(text).joined(separator: "\n")
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 6
        p.paragraphSpacing = 14
        let a = NSAttributedString(string: body, attributes: [
            .font: UIFont.systemFont(ofSize: 17),
            .foregroundColor: UIColor(red: 0.90, green: 0.925, blue: 0.957, alpha: 1),
            .paragraphStyle: p,
        ])
        if v.attributedText != a { v.attributedText = a }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let w = proposal.width ?? 320
        let s = uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: ceil(s.height))
    }
}

struct PoolButtonStyle: ButtonStyle {
    var on = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(on ? PoolInk.bg : PoolInk.cool)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(on ? PoolInk.cool : PoolInk.cool.opacity(configuration.isPressed ? 0.22 : 0.12)))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

// ---------------------------------------------------------------- 输入条
/// 底下的输入条：站在哪一类 / 哪本书里，上面一枚小签（点叉离开）；话筒照小书童那套（寄出去的是字）
private struct PoolAskBar: View {
    let shelf: PoolShelf?
    let cat: String?
    let book: String?
    let placeholder: String
    var typing: FocusState<Bool>.Binding
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var d = PoolDesk.shared
        let t = app.lang
        let stand = PoolText.stand(cat: cat, book: book, shelf: shelf)
        let empty = d.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        VStack(alignment: .leading, spacing: 8) {
            if let stand {
                HStack(spacing: 6) {
                    Text(verbatim: stand)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PoolInk.text2)
                        .lineLimit(1)
                    Button { d.leaveStand() } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(PoolInk.text3)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t.t("pool.leave"))
                }
                .padding(.leading, 10)
                .padding(.trailing, 4)
                .padding(.vertical, 3)
                .background(Capsule().fill(PoolInk.card))
                .accessibilityIdentifier("pool.stand")
            }
            HStack(alignment: .bottom, spacing: 6) {
                TalkMic(hold: { heard in d.draft = TapTalkText.joined(d.draft, heard) },
                        send: { heard in
                            d.draft = TapTalkText.joined(d.draft, heard)
                            d.ask()
                        })
                TextField("", text: $d.draft, prompt: Text(TalkMic.placeholder(t, idle: placeholder)).foregroundStyle(PoolInk.text3), axis: .vertical)
                    .font(.system(size: 16))
                    .foregroundStyle(PoolInk.text)
                    .lineLimit(1...6)
                    .focused(typing)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(PoolInk.card))
                    .accessibilityIdentifier("pool.input")
                Button {
                    d.ask()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(empty ? PoolInk.text3 : PoolInk.bg)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(empty ? PoolInk.card : PoolInk.cool))
                }
                .disabled(empty)
                .padding(.bottom, 2)
                .accessibilityLabel(t.t("pool.send"))
                .accessibilityIdentifier("pool.send")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(PoolInk.bg.overlay(alignment: .top) { Rectangle().fill(PoolInk.line).frame(height: 0.5) })
    }
}

// ---------------------------------------------------------------- 一排放不下就换行
struct PoolFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            let w = min(z.width, width)
            if x > 0 && x + w > width { y += row + spacing; x = 0; row = 0 }
            x += w + spacing
            row = max(row, z.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: width.isFinite ? width : widest, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            let w = min(z.width, bounds.width)
            if x > bounds.minX && x + w > bounds.maxX { y += row + spacing; x = bounds.minX; row = 0 }
            s.place(at: CGPoint(x: x, y: y + (row > 0 ? 0 : 0)), proposal: ProposedViewSize(width: w, height: z.height))
            x += w + spacing
            row = max(row, z.height)
        }
    }
}

// ---------------------------------------------------------------- 字
@MainActor
enum PoolText {
    /// 一问底下那行小字
    static func line(_ l: PoolLine, _ t: Lang) -> String {
        switch l {
        case .noPair: return t.t("pool.line.noPair")
        case .unsent: return t.t("pool.line.unsent")
        case .deskOff: return t.t("pool.line.deskOff")
        case .unsupported: return t.t("pool.line.old")
        case .held: return t.t("pool.line.held")
        case .queued(let n): return n > 0 ? t.f("pool.line.queued", n) : t.t("pool.line.next")
        case .reading(let note): return note.isEmpty ? t.t("pool.line.reading") : note
        case .done(let at): return t.f("pool.line.done", clock(at)).trimmingCharacters(in: .whitespaces)
        case .failed(let why): return why.isEmpty ? t.t("pool.line.failed") : t.f("pool.line.failedWhy", why)
        case .noted(let note): return note.isEmpty ? t.t("pool.line.noted") : note
        }
    }

    static func clock(_ iso: String) -> String {
        guard let d = ISOTime.date(iso) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "M/d HH:mm"
        return f.string(from: d)
    }

    /// 一本书的状态一句：原文在 · 地图画好了（12 章）
    static func bookState(_ b: PoolBook, _ t: Lang) -> String {
        switch b.shelf {
        case .none: return t.t("pool.book.none")
        case .bad: return t.t("pool.book.bad")
        case .ok:
            switch b.map {
            case "done": return t.f("pool.book.mapped", b.chapters)
            case "doing": return t.t("pool.book.mapping")
            default: return t.t("pool.book.ok")
            }
        }
    }

    /// 站在哪：「国家与权力 · 国家的视角」；都没有 = nil
    static func stand(cat: String?, book: String?, shelf: PoolShelf?) -> String? {
        let c = shelf?.cat(cat)?.name ?? (shelf.flatMap { s in book.flatMap { s.catOf(book: $0)?.name } })
        let b = shelf?.book(book)?.title
        let parts = [c, b].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
