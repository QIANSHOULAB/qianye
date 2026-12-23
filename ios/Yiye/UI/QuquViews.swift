import SwiftUI
import UIKit
import YiyeKit

// 503 斗蛐蛐（工具箱里一格，盖满的一页）：几本书的想法拿虚拟筹码跟预测市场对押，看谁准。
// 头一屏从上到下三样：比分（最大）、名次、场上的题。摆法叫「一根中轴」：比分的冒号、名次的「打平」线是同一根竖线，
// 赢的往右长、输的往左长，名字坐在对面那边；条的头上就是那只蛐蛐，跟题目那条线上的小圆是同一颗。
// 这个文件：颜色、头一屏、公共零件（小圆、线、顶栏、输入条）。点进去的几页在 UI/QuquPages.swift。
// 状态在 Store/QuquDesk.swift，规则在 YiyeKit Ququ503.swift。整页固定暗色冷调，不跟整体配色走，也不跟别的页共用零件（话筒、右划扔除外）。
// 以后要改：头一屏的先后在 QuquHome.body 里那三块；颜色全在 QuquInk。

// ---------------------------------------------------------------- 颜色：暗、冷，不用红橙粉
enum QuquInk {
    static let bg = hex(0x0A0E13)
    static let card = hex(0x131A22)
    static let raised = hex(0x1D2731)
    static let line = Color.white.opacity(0.09)
    static let text = hex(0xE9EEF2)
    static let text2 = hex(0x9AA8B5)
    static let text3 = hex(0x667482)
    /// 赢、涨、更准
    static let win = hex(0x35C2A0)
    /// 输、跌、不如
    static let lose = hex(0x9189EE)
    /// 点得动的、选中的
    static let cool = hex(0x62B5E8)
    /// 蛐蛐的小圆：书、对照、你
    static let book = hex(0x6E9DBF)
    static let control = hex(0x4E5B67)
    static let you = hex(0xF1F5F8)

    static func hex(_ h: UInt32) -> Color {
        Color(red: Double((h >> 16) & 0xFF) / 255, green: Double((h >> 8) & 0xFF) / 255, blue: Double(h & 0xFF) / 255)
    }

    static func sign(_ d: Int) -> Color { d > 0 ? win : (d < 0 ? lose : text3) }

    static func role(_ r: QuquPlayer.Kind) -> Color {
        switch r {
        case .book: return book
        case .control: return control
        case .you: return you
        }
    }
}

// ---------------------------------------------------------------- 盖满的那一页
/// RootView 里一行 .modifier(QuquCover())
struct QuquCover: ViewModifier {
    @Bindable private var desk = QuquDesk.shared

    func body(content: Content) -> some View {
        content.background { Color.clear.fullScreenCover(isPresented: $desk.open) { QuquScreen().hangScreen("斗蛐蛐") } }
    }
}

struct QuquScreen: View {
    var body: some View {
        @Bindable var d = QuquDesk.shared
        NavigationStack(path: $d.path) {
            QuquHome()
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: QuquRoute.self) { r in
                    Group {
                        switch r {
                        case .question(let id): QuquQuestionPage(id: id)
                        case .player(let id): QuquPlayerPage(id: id)
                        case .cards: QuquCardsPage()
                        case .card(let id): QuquCardPage(id: id)
                        }
                    }
                    .toolbar(.hidden, for: .navigationBar)
                }
        }
        .overlay(alignment: .bottom) { QuquToast().padding(.bottom, 76) }
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .tint(QuquInk.cool)
        .onAppear { d.opened() }
        .onDisappear { if !d.open { d.closed() } }
    }
}

/// 底下冒出来的一句（扔了哪张、撤销）：整页冷色，不用那条米色带橙字的
private struct QuquToast: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let t = app.toast {
                HStack(spacing: 12) {
                    Text(t.text).font(.system(size: 15)).foregroundStyle(QuquInk.text).lineLimit(2)
                    if let a = t.actionTitle, let run = t.action {
                        Spacer(minLength: 4)
                        Button { run() } label: {
                            Text(a).font(.system(size: 15, weight: .semibold)).foregroundStyle(QuquInk.cool)
                                .frame(minWidth: 44, minHeight: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(QuquInk.raised))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(QuquInk.line, lineWidth: 0.5))
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(t.id)
            }
        }
        .animation(.easeOut(duration: 0.24), value: app.toast?.id)
    }
}

// ---------------------------------------------------------------- 头一屏
private struct QuquHome: View {
    @Environment(AppModel.self) private var app
    @State private var allJudged = false

    var body: some View {
        let d = QuquDesk.shared
        let t = app.lang
        // @Observable 的东西在这一页的 body 里先读，再往下传
        let board = d.board
        let moves = d.log.moves
        let cards = board.map { d.log.cards($0).count } ?? 0
        let ask = d.boardAsk, paired = d.paired, deskOn = d.deskOn
        VStack(spacing: 0) {
            QuquTopBar(title: t.t("ququ.title"), back: false, action: { d.open = false }) {
                if board != nil {
                    Button { d.path.append(.cards) } label: {
                        HStack(spacing: 5) {
                            Text(t.t("ququ.cards"))
                            Text("\(cards)").monospacedDigit().foregroundStyle(QuquInk.text3)
                        }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(QuquInk.cool)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ququ.cards")
                }
            }
            ScrollView {
                VStack(spacing: 0) {
                    // ① 比分
                    QuquDuelView(duel: board?.duel ?? QuquDuel(a: QuquSide(name: t.t("ququ.duel.a"), win: 0), b: QuquSide(name: t.t("ququ.duel.b"), win: 0)))
                        .padding(.top, 6)
                    if let board {
                        // ② 名次（还没开打：九只先上场，各一句它信什么）
                        if board.fresh {
                            QuquIntro(players: board.lineup)
                        } else {
                            QuquRanks(board: board, bars: board.bars(), moves: moves)
                        }
                        // ③ 场上的题，后面是判完的
                        questions(board, t)
                    } else {
                        Text(emptyLine(t, ask: ask, paired: paired, deskOn: deskOn))
                            .font(.system(size: 15))
                            .foregroundStyle(QuquInk.text2)
                            .multilineTextAlignment(.center)
                            .lineSpacing(4)
                            .padding(.horizontal, 40)
                            .padding(.top, 56)
                            .accessibilityIdentifier("ququ.empty")
                    }
                }
                .padding(.bottom, 24)
            }
            .refreshable { await d.refresh() }
            .scrollDismissesKeyboard(.interactively)
            QuquSayBar(place: nil, placeholder: t.t("ququ.say.home"))
        }
        .background(QuquInk.bg.ignoresSafeArea())
    }

    @ViewBuilder private func questions(_ board: QuquBoard, _ t: Lang) -> some View {
        let live = board.live, judged = board.judged
        if !live.isEmpty {
            QuquLabel(text: t.t("ququ.live"), trailing: board.next.map { t.f("ququ.next", QuquText.day($0, t)) })
                .padding(.top, 26)
            ForEach(live) { q in QuquQuestionRow(q: q, players: board.players) }
        }
        if !judged.isEmpty {
            let shown = allJudged ? judged : Array(judged.prefix(3))
            QuquLabel(text: t.t("ququ.judged"), trailing: nil)
                .padding(.top, 26)
            ForEach(shown) { q in QuquQuestionRow(q: q, players: board.players) }
            if judged.count > 3 {
                Button { withAnimation(.easeOut(duration: 0.2)) { allJudged.toggle() } } label: {
                    Text(allJudged ? t.t("ququ.less") : t.f("ququ.all", judged.count))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(QuquInk.cool)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func emptyLine(_ t: Lang, ask: QuquDesk.BoardAsk, paired: Bool, deskOn: Bool) -> String {
        if !paired { return t.t("ququ.empty.noPair") }
        if ask == .unsupported { return t.t("ququ.empty.old") }
        return deskOn ? t.t("ququ.empty.asking") : t.t("ququ.empty.off")
    }
}

/// 比分：这台东西要回答的那个问题。冒号落在中轴上，领先的那边亮
private struct QuquDuelView: View {
    let duel: QuquDuel

    var body: some View {
        let a = duel.a.win, b = duel.b.win
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 0) {
                side(duel.a, lit: a >= b).frame(maxWidth: .infinity)
                Text(":")
                    .font(.system(size: 50, weight: .semibold, design: .rounded))
                    .foregroundStyle(QuquInk.text3)
                    .padding(.top, 2)
                side(duel.b, lit: b >= a).frame(maxWidth: .infinity)
            }
            GeometryReader { g in
                let all = CGFloat(max(1, a + b + duel.tie))
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(QuquInk.raised)
                    if a + b > 0 {
                        Rectangle().fill(QuquInk.cool).frame(width: w * CGFloat(a) / all)
                        Rectangle().fill(QuquInk.control).frame(width: w * CGFloat(b) / all)
                            .offset(x: w - w * CGFloat(b) / all)
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 5)
            .padding(.horizontal, 24)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ququ.duel")
    }

    private func side(_ s: QuquSide, lit: Bool) -> some View {
        VStack(spacing: 0) {
            Text("\(s.win)")
                .font(.system(size: 64, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(lit ? QuquInk.text : QuquInk.text3)
                .contentTransition(.numericText())
            Text(verbatim: s.name)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(lit ? QuquInk.text2 : QuquInk.text3)
        }
    }
}

// ---------------------------------------------------------------- 名次
private struct QuquRanks: View {
    let board: QuquBoard
    let bars: [String: QuquBar]
    let moves: QuquMoves
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            Text(app.lang.t("ququ.even"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(QuquInk.text3)
                .padding(.top, 20)
                .padding(.bottom, 6)
            VStack(spacing: 0) {
                ForEach(board.players) { p in
                    Button { QuquDesk.shared.path.append(.player(p.id)) } label: {
                        QuquRankRow(p: p, delta: p.chips - board.base, bar: bars[p.id] ?? QuquBar(chips: 0, sure: 0), move: moves.move(p.id, in: board))
                    }
                    .buttonStyle(QuquPress())
                    .accessibilityIdentifier("ququ.rank.\(p.id)")
                }
            }
            .background { Rectangle().fill(Color.white.opacity(0.16)).frame(width: 1) }        // 中轴：跟盘口打平
        }
    }
}

/// 一只：条从中轴往外长（赢右输左），头上是它的小圆，再外面是差几个筹码；名字在对面。深 = 落袋，浅 = 按今天盘口估的
private struct QuquRankRow: View {
    let p: QuquPlayer
    let delta: Int
    let bar: QuquBar
    let move: Int

    var body: some View {
        GeometryReader { g in
            let mid = g.size.width / 2, y = g.size.height / 2
            let span = max(40, mid - 86)                    // 留给小圆和数字
            let right = delta >= 0
            let dir: CGFloat = right ? 1 : -1
            let tip = mid + CGFloat(bar.chips) * span
            // 名字那边让开：小圆压在中轴上时、落袋的那截伸到对面来时
            let back = max(0, -dir * CGFloat(bar.sure) * span)
            let gap = max(12, 24 - abs(tip - mid), back > 0 ? back + 10 : 0)
            let room = max(40, mid - gap - 16)
            let quiet = p.role == .control
            ZStack {
                segment(from: mid + CGFloat(bar.soft.lowerBound) * span, to: mid + CGFloat(bar.soft.upperBound) * span, y: y,
                        color: QuquInk.sign(delta).opacity(quiet ? 0.18 : 0.34))
                segment(from: mid, to: mid + CGFloat(bar.solid) * span, y: y,
                        color: QuquInk.sign(bar.sure >= 0 ? (bar.sure == 0 ? 0 : 1) : -1).opacity(quiet ? 0.5 : 1))
                QuquToken(p: p, size: 28)
                    .position(x: tip, y: y)
                Text(QuquText.signed(delta))
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(quiet ? QuquInk.text3 : QuquInk.sign(delta))
                    .fixedSize()
                    .frame(width: 48, alignment: right ? .leading : .trailing)
                    .position(x: tip + dir * (14 + 6 + 24), y: y)
                name(quiet: quiet, right: right)
                    .frame(width: room, alignment: right ? .trailing : .leading)
                    .position(x: right ? mid - gap - room / 2 : mid + gap + room / 2, y: y)
            }
        }
        .frame(height: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: p.name))
        .accessibilityValue(Text(verbatim: QuquText.signed(delta)))
        .accessibilityAddTraits(.isButton)
    }

    private func name(quiet: Bool, right: Bool) -> some View {
        HStack(spacing: 5) {
            if right { arrow }
            Text(verbatim: p.name)
                .font(.system(size: 16, weight: p.role == .you ? .bold : (quiet ? .regular : .medium)))
                .foregroundStyle(p.role == .you ? QuquInk.you : (quiet ? QuquInk.text3 : QuquInk.text))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if !right { arrow }
        }
    }

    /// 比昨天升了、降了：一个小三角，没动不画
    @ViewBuilder private var arrow: some View {
        if move != 0 {
            Image(systemName: move > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                .font(.system(size: 7))
                .foregroundStyle((move > 0 ? QuquInk.win : QuquInk.lose).opacity(0.85))
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func segment(from a: CGFloat, to b: CGFloat, y: CGFloat, color: Color) -> some View {
        let w = abs(b - a)
        if w > 0.5 {
            Rectangle().fill(color).frame(width: w, height: 6).position(x: (a + b) / 2, y: y)
        }
    }
}

/// 还没开打：九只先上场，各一句它信什么
private struct QuquIntro: View {
    let players: [QuquPlayer]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(players) { p in
                Button { QuquDesk.shared.path.append(.player(p.id)) } label: {
                    HStack(alignment: .top, spacing: 14) {
                        QuquToken(p: p, size: 34)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: p.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(p.role == .control ? QuquInk.text2 : QuquInk.text)
                            Text(verbatim: p.line)
                                .font(.system(size: 14))
                                .foregroundStyle(p.role == .control ? QuquInk.text3 : QuquInk.text2)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 9)
                    .padding(.horizontal, 20)
                    .contentShape(Rectangle())
                }
                .buttonStyle(QuquPress())
            }
        }
        .padding(.top, 22)
    }
}

// ---------------------------------------------------------------- 一道题的一行：一行字加一条 0–100 的线
struct QuquQuestionRow: View {
    let q: QuquQuestion
    let players: [QuquPlayer]
    /// 只看一只（那只的页上）：别的小点变淡
    var only: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        Button { QuquDesk.shared.path.append(.question(q.id)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: QuquTitle(q.title).ask)
                        .font(.system(size: 16))
                        .foregroundStyle(q.isOpen ? QuquInk.text : QuquInk.text2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    trailing(t)
                }
                QuquMiniLine(q: q, players: players, only: only)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
            .overlay(alignment: .bottom) { Rectangle().fill(QuquInk.line).frame(height: 0.5).padding(.horizontal, 20) }
            .contentShape(Rectangle())
        }
        .buttonStyle(QuquPress())
        .accessibilityIdentifier("ququ.q.\(q.id)")
    }

    /// 右边：场上的写还有几天（一个星期里到期的亮一点），判完的写结果
    @ViewBuilder private func trailing(_ t: Lang) -> some View {
        if q.isOpen {
            let left = QuquDay.left(q.due, now: Date())
            Text(QuquText.due(q.due, t))
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle((left ?? 99) <= 7 ? QuquInk.cool : QuquInk.text3)
                .fixedSize()
        } else {
            Text(QuquText.outcome(q.outcome, t))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(QuquInk.text2)
                .fixedSize()
        }
    }
}

/// 小的那条线：一根竖的是盘口，小点是各只。判完的：盘口那根没了，答案那头亮一截，点的颜色变成赢和输
struct QuquMiniLine: View {
    let q: QuquQuestion
    let players: [QuquPlayer]
    var only: String?

    var body: some View {
        GeometryReader { g in
            let pad = 5.0, w = Double(g.size.width), y = Double(g.size.height) / 2
            let latest = q.latest(players)
            let spots = QuquSwarm.place(latest.map { pad + (w - pad * 2) * Double($0.bet.v) / 100 }, lo: pad, hi: w - pad, pitch: 10, lanes: 3, slack: 3)
            ZStack {
                Capsule().fill(Color.white.opacity(0.11)).frame(width: w, height: 2).position(x: w / 2, y: y)
                if q.outcome == .yes || q.outcome == .no {
                    Capsule().fill(QuquInk.text).frame(width: 3, height: 22).position(x: q.outcome == .yes ? w - 1.5 : 1.5, y: y)
                }
                ForEach(Array(latest.enumerated()), id: \.element.player.id) { i, x in
                    Circle()
                        .fill(color(x.player, x.bet))
                        .overlay(Circle().strokeBorder(QuquInk.bg, lineWidth: 1))
                        .frame(width: 10, height: 10)
                        .position(x: spots[i].x, y: y + Double(spots[i].lane) * 9)
                        .zIndex(x.player.role == .you ? 2 : 1)
                }
                if q.isOpen {
                    Capsule().fill(QuquInk.text.opacity(q.stale ? 0.4 : 0.95)).frame(width: 2, height: 28)
                        .position(x: pad + (w - pad * 2) * Double(q.price) / 100, y: y)
                }
            }
        }
        .frame(height: 30)
        .accessibilityHidden(true)
    }

    private func color(_ p: QuquPlayer, _ b: QuquBet) -> Color {
        let dim = only != nil && only != p.id
        if q.isOpen || q.outcome == .void { return QuquInk.role(p.role).opacity(dim ? 0.3 : 1) }
        switch q.won(b) {
        case .some(true): return QuquInk.win.opacity(dim ? 0.3 : 1)
        case .some(false): return QuquInk.lose.opacity(dim ? 0.3 : 1)
        case .none: return QuquInk.control
        }
    }
}

// ---------------------------------------------------------------- 公共零件
/// 一只蛐蛐：小圆里一个字。你 = 白底，对照 = 只有圈，书 = 实的。ring：选中、赢、输的那圈颜色
struct QuquToken: View {
    let p: QuquPlayer
    var size: CGFloat = 32
    var ring: Color?
    var lit = false

    var body: some View {
        Text(verbatim: p.short)
            .font(.system(size: size * (p.short.count > 1 ? 0.38 : 0.46), weight: .semibold))
            .foregroundStyle(ink)
            .frame(width: size, height: size)
            .background(Circle().fill(fill))
            .overlay(Circle().strokeBorder(ring ?? edge, lineWidth: ring == nil ? 1 : 2))
    }

    private var ink: Color {
        if lit { return QuquInk.bg }
        switch p.role {
        case .you: return QuquInk.bg
        case .control: return QuquInk.text2
        case .book: return QuquInk.text
        }
    }

    private var fill: Color {
        if lit { return ring ?? QuquInk.cool }
        switch p.role {
        case .you: return QuquInk.you
        case .control: return QuquInk.bg
        case .book: return QuquInk.hex(0x2A3947)
        }
    }

    private var edge: Color {
        switch p.role {
        case .you: return .clear
        case .control: return QuquInk.control
        case .book: return QuquInk.book.opacity(0.55)
        }
    }
}

struct QuquLabel: View {
    let text: String
    let trailing: String?

    var body: some View {
        HStack {
            Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(QuquInk.text2)
            Spacer()
            if let trailing { Text(trailing).font(.system(size: 13)).foregroundStyle(QuquInk.text3) }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 2)
    }
}

struct QuquPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(Color.white.opacity(configuration.isPressed ? 0.05 : 0))
    }
}

/// 顶栏：左边返回或关，中间标题，右边随页面放
struct QuquTopBar<Right: View>: View {
    let title: String
    let back: Bool
    let action: () -> Void
    @ViewBuilder var right: () -> Right
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            Text(verbatim: title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(QuquInk.text)
                .lineLimit(1)
                .padding(.horizontal, 96)
            HStack {
                Button(action: action) {
                    Image(systemName: back ? "chevron.left" : "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(QuquInk.text2)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.lang.t(back ? "ququ.back" : "common.close"))
                .accessibilityIdentifier(back ? "ququ.back" : "ququ.close")
                Spacer()
                right()
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 16)
        .padding(.top, 4)
    }
}

extension QuquTopBar where Right == EmptyView {
    init(title: String, back: Bool, action: @escaping () -> Void) {
        self.init(title: title, back: back, action: action) { EmptyView() }
    }
}

/// 每一屏底下同一个输入条：话筒、字、发。上面挂着在这儿刚说的那句，办完了回的话写在它底下
struct QuquSayBar: View {
    let place: QuquRoute?
    let placeholder: String
    @FocusState private var typing: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var d = QuquDesk.shared
        let t = app.lang
        let hung = d.log.hanging(qid: place?.qid, card: place?.card)
        let paired = d.paired, deskOn = d.deskOn
        let empty = d.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        VStack(alignment: .leading, spacing: 10) {
            if let hung {
                QuquSaid(say: hung, line: QuquLog.line(hung, paired: paired, deskOn: deskOn))
                    .padding(.horizontal, 10)
                    .transition(.opacity)
            }
            HStack(alignment: .bottom, spacing: 4) {
                TalkMic(hold: { heard in d.draft = TapTalkText.joined(d.draft, heard) },
                        send: { heard in
                            d.draft = TapTalkText.joined(d.draft, heard)
                            d.say(at: place)
                        },
                        live: UIColor(QuquInk.cool), idle: UIColor(QuquInk.text2))
                TextField("", text: $d.draft, prompt: Text(TalkMic.placeholder(t, idle: placeholder)).foregroundStyle(QuquInk.text3), axis: .vertical)
                    .font(.system(size: 16))
                    .foregroundStyle(QuquInk.text)
                    .lineLimit(1...6)
                    .focused($typing)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(QuquInk.raised))
                    .accessibilityIdentifier("ququ.input")
                Button { d.say(at: place) } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(empty ? QuquInk.text3 : QuquInk.bg)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(empty ? QuquInk.raised : QuquInk.cool))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(empty)
                .accessibilityLabel(t.t("ququ.send"))
                .accessibilityIdentifier("ququ.send")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(QuquInk.bg.overlay(alignment: .top) { Rectangle().fill(QuquInk.line).frame(height: 0.5) }.ignoresSafeArea(edges: .bottom))
        .onDisappear { d.leave(place) }
    }
}

/// 刚说的那句和它的下文。小点：灰圈还没到、冷色一明一暗在想、浅绿办完、紫方块没办成（点一下再寄）
struct QuquSaid: View {
    let say: QuquSay
    let line: QuquLine?
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { if say.phase == .failed { QuquDesk.shared.retry(say.rid) } } label: {
                StateShape(kind: kind).frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .disabled(say.phase != .failed)
            .accessibilityLabel(app.lang.t(say.phase == .failed ? "ququ.again" : "ququ.state"))
            .accessibilityValue(say.phase.rawValue)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: say.text)
                    .font(.system(size: 14))
                    .foregroundStyle(QuquInk.text3)
                    .lineLimit(2)
                if let words = QuquText.line(line, app.lang) {
                    Text(verbatim: words)
                        .font(.system(size: 15))
                        .foregroundStyle(QuquInk.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("ququ.note")
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var kind: StateKind {
        switch say.phase {
        case .sending: return .none
        case .queued: return .working
        case .done: return .done
        case .failed: return .stuck
        }
    }
}

// ---------------------------------------------------------------- 字
@MainActor
enum QuquText {
    /// 差几个筹码：+140、−60、0
    static func signed(_ d: Int) -> String { d > 0 ? "+\(d)" : (d < 0 ? "−\(-d)" : "0") }

    /// 「3 月 31 日」/「Mar 31」；读不懂的日子原样写
    static func day(_ s: String, _ t: Lang) -> String {
        guard let d = QuquDay.date(s) else { return s }
        let f = DateFormatter()
        f.locale = t.locale
        f.dateFormat = t.isZh ? "M 月 d 日" : "MMM d"
        return f.string(from: d)
    }

    /// 到期：两个星期里写还有几天，远的写日子
    static func due(_ s: String, _ t: Lang) -> String {
        guard let n = QuquDay.left(s, now: Date()) else { return s }
        if n <= 0 { return t.t("ququ.due.today") }
        return n <= 14 ? t.f("ququ.due.days", n) : day(s, t)
    }

    static func outcome(_ o: QuquQuestion.Outcome, _ t: Lang) -> String {
        switch o {
        case .yes: return t.t("ququ.yes")
        case .no: return t.t("ququ.no")
        case .void: return t.t("ququ.void")
        case .open: return ""
        }
    }

    static func line(_ l: QuquLine?, _ t: Lang) -> String? {
        switch l {
        case .none: return nil
        case .some(.noPair): return t.t("ququ.line.noPair")
        case .some(.deskOff): return t.t("ququ.line.off")
        case .some(.old): return t.t("ququ.line.old")
        case .some(.failed): return t.t("ququ.line.failed")
        case .some(.note(let s)): return s
        }
    }
}
