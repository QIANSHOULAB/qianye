import SwiftUI
import UIKit
import YiyeKit

// 503 斗蛐蛐点进去的几页：一道题（放大的线、桌上坐着谁、盘口走势、判完的结果）、一只（它信什么、准不准、老书的旧账）、你的卡（一列、一张）。
// 公共零件（小圆、小线、顶栏、输入条、颜色、字）在 UI/QuquViews.swift，状态在 Store/QuquDesk.swift，规则在 YiyeKit Ququ503.swift。

// ================================================================ 一道题
struct QuquQuestionPage: View {
    let id: String
    @Environment(AppModel.self) private var app
    @State private var picked: String?

    var body: some View {
        let d = QuquDesk.shared
        let t = app.lang
        let board = d.board
        let q = board?.question(id)
        let players = board?.players ?? []
        let cards = board?.cards ?? []
        let said = d.log.says(qid: id, card: nil).filter { $0.over && $0.rid != d.log.hanging(qid: id, card: nil)?.rid }
        let mate = q?.pair.flatMap { board?.question($0) }
        VStack(spacing: 0) {
            QuquTopBar(title: q?.topic ?? "", back: true) { back() }
            ScrollView {
                if let q {
                    let latest = q.latest(players)
                    let on = picked.flatMap { p in latest.first { $0.player.id == p } } ?? boldest(latest, q)
                    VStack(alignment: .leading, spacing: 0) {
                        head(q, t)
                        if !q.isOpen { QuquVerdict(q: q).padding(.top, 18) }
                        QuquBigLine(q: q, latest: latest, on: on?.player.id) { p in
                            withAnimation(.easeOut(duration: 0.15)) { picked = p }
                        }
                        .padding(.top, 22)
                        if let on { QuquVoice(player: on.player, bets: q.bets(of: on.player.id), cards: cards, won: q.won(on.bet)).padding(.top, 14) }
                        if !q.table.isEmpty { QuquTable(seats: q.table).padding(.top, 34) }
                        if !q.path.isEmpty { QuquPathChart(q: q, latest: latest, on: on?.player.id).padding(.top, 34) }
                        if let mate { pairRow(mate, players, t).padding(.top, 30) }
                        if !said.isEmpty { heard(said, t).padding(.top, 30) }
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                } else {
                    Text(t.t("ququ.q.gone"))
                        .font(.system(size: 15)).foregroundStyle(QuquInk.text2)
                        .frame(maxWidth: .infinity).padding(.top, 80)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            QuquSayBar(place: .question(id), placeholder: t.t("ququ.say.q"))
        }
        .background(QuquInk.bg.ignoresSafeArea())
    }

    private func back() { if !QuquDesk.shared.path.isEmpty { QuquDesk.shared.path.removeLast() } }

    /// 没点过：先摆跟盘口差得最远的那只，它话最值得听
    private func boldest(_ latest: [(player: QuquPlayer, bet: QuquBet)], _ q: QuquQuestion) -> (player: QuquPlayer, bet: QuquBet)? {
        let talk = latest.filter { !$0.bet.why.isEmpty && $0.player.role != .control }
        return (talk.isEmpty ? latest : talk).max { abs($0.bet.v - $0.bet.price) < abs($1.bet.v - $1.bet.price) }
    }

    private func head(_ q: QuquQuestion, _ t: Lang) -> some View {
        let title = QuquTitle(q.title)
        let due = (t.isZh ? title.when : nil) ?? t.f("ququ.q.due", QuquText.day(q.due, t))
        return VStack(alignment: .leading, spacing: 6) {
            Text(q.isOpen ? due : t.f("ququ.q.done", QuquText.day(q.done ?? q.due, t)))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(QuquInk.text3)
            Text(verbatim: title.ask)
                .font(.system(size: 25, weight: .bold))
                .foregroundStyle(QuquInk.text)
                .fixedSize(horizontal: false, vertical: true)
            if !q.how.isEmpty {
                Text(verbatim: q.how)
                    .font(.system(size: 14))
                    .foregroundStyle(QuquInk.text2)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
    }

    private func pairRow(_ mate: QuquQuestion, _ players: [QuquPlayer], _ t: Lang) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            QuquLabel(text: t.t("ququ.q.pair"), trailing: nil)
            QuquQuestionRow(q: mate, players: players)
        }
    }

    private func heard(_ said: [QuquSay], _ t: Lang) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            QuquLabel(text: t.t("ququ.q.said"), trailing: nil)
            ForEach(said.reversed()) { s in
                QuquSaid(say: s, line: QuquLog.line(s, paired: true, deskOn: true)).padding(.horizontal, 20)
            }
        }
    }
}

/// 判完的：结果和那句复盘
private struct QuquVerdict: View {
    let q: QuquQuestion
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(QuquText.outcome(q.outcome, app.lang))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(q.outcome == .void ? QuquInk.text3 : QuquInk.cool)
                .fixedSize()
            if let n = q.note {
                Text(verbatim: n)
                    .font(.system(size: 16))
                    .foregroundStyle(QuquInk.text)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(QuquInk.card))
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ququ.verdict")
    }
}

/// 放大的线：盘口一根竖线，每只一个小圆。挤在一起就往上下分层，挪开了的牵一根细线指回真正的位置；每只占 44 见方，点得中
private struct QuquBigLine: View {
    let q: QuquQuestion
    let latest: [(player: QuquPlayer, bet: QuquBet)]
    let on: String?
    let pick: (String) -> Void
    @State private var width: Double = 393
    @Environment(AppModel.self) private var app

    private static let cell = 44.0
    private static let pad = 26.0

    var body: some View {
        let t = app.lang
        let w = width
        let spots = QuquSwarm.place(latest.map { at($0.bet.v, w) }, lo: 22, hi: w - 22, pitch: Self.cell, lanes: 5, slack: 14)
        let up = Double(spots.map(\.lane).min() ?? 0), down = Double(spots.map(\.lane).max() ?? 0)
        let axis = 34 + (-up + 0.5) * Self.cell
        let height = axis + (down + 0.5) * Self.cell + 22
        let price = at(q.price, w)
        ZStack(alignment: .topLeading) {
            // 线、两头
            Capsule().fill(Color.white.opacity(0.14)).frame(width: w - Self.pad * 2, height: 2).position(x: w / 2, y: axis)
            ForEach([0, 100], id: \.self) { n in
                Text("\(n)").font(.system(size: 11).monospacedDigit()).foregroundStyle(QuquInk.text3)
                    .position(x: at(n, w), y: height - 8)
            }
            // 盘口
            Capsule().fill(QuquInk.text.opacity(q.stale ? 0.4 : 0.9))
                .frame(width: 2, height: height - 48)
                .position(x: price, y: 24 + (height - 48) / 2)
            Text(t.f("ququ.price", q.price))
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(q.stale ? QuquInk.text3 : QuquInk.text)
                .fixedSize()
                .position(x: min(w - 48, max(48, price)), y: 11)
            // 挪开了的：细线指回真正的位置
            ForEach(Array(latest.enumerated()), id: \.element.player.id) { i, x in
                let real = at(x.bet.v, w)
                let y = axis + Double(spots[i].lane) * Self.cell
                if spots[i].lane != 0 || abs(spots[i].x - real) > 3 {
                    Path { p in
                        p.move(to: CGPoint(x: spots[i].x, y: y))
                        p.addLine(to: CGPoint(x: real, y: axis))
                    }
                    .stroke(x.player.id == on ? QuquInk.cool : Color.white.opacity(0.2), lineWidth: 1)
                    Circle().fill(x.player.id == on ? QuquInk.cool : QuquInk.text3).frame(width: 5, height: 5).position(x: real, y: axis)
                }
            }
            ForEach(Array(latest.enumerated()), id: \.element.player.id) { i, x in
                Button { pick(x.player.id) } label: {
                    QuquToken(p: x.player, size: 34, ring: ring(x), lit: x.player.id == on)
                        .frame(width: Self.cell, height: Self.cell)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .position(x: spots[i].x, y: axis + Double(spots[i].lane) * Self.cell)
                .accessibilityLabel(Text(verbatim: x.player.name))
                .accessibilityValue(Text(verbatim: "\(x.bet.v)"))
                .accessibilityIdentifier("ququ.token.\(x.player.id)")
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = Double($0) }
    }

    private func at(_ v: Int, _ w: Double) -> Double { Self.pad + (w - Self.pad * 2) * Double(v) / 100 }

    /// 判完的题：赢的一圈绿、输的一圈紫
    private func ring(_ x: (player: QuquPlayer, bet: QuquBet)) -> Color? {
        guard let won = q.won(x.bet) else { return nil }
        return won ? QuquInk.win : QuquInk.lose
    }
}

/// 点中的那只说的一句；改过数的，底下一行小字写从几改到几；用上的卡点得开
private struct QuquVoice: View {
    let player: QuquPlayer
    /// 新的在前
    let bets: [QuquBet]
    let cards: [QuquCard]
    let won: Bool?
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        if let b = bets.first {
            VStack(alignment: .leading, spacing: 10) {
                Button { QuquDesk.shared.path.append(.player(player.id)) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: player.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(QuquInk.cool)
                        Text(track)
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(won.map { $0 ? QuquInk.win : QuquInk.lose } ?? QuquInk.text2)
                        if b.bySong {
                            Text(t.t("ququ.bySong")).font(.system(size: 13)).foregroundStyle(QuquInk.text3)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if !b.why.isEmpty {
                    Text(verbatim: b.why)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(QuquInk.text)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("ququ.why")
                }
                if !b.cards.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(b.cards, id: \.id) { u in
                            if let c = cards.first(where: { $0.id == u.id }) {
                                Button { QuquDesk.shared.path.append(.card(c.id)) } label: {
                                    HStack(spacing: 5) {
                                        Text(verbatim: c.name)
                                        Text(QuquText.signed(u.push)).monospacedDigit().foregroundStyle(QuquInk.text3)
                                    }
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(QuquInk.text2)
                                    .padding(.horizontal, 11)
                                    .frame(height: 30)
                                    .background(Capsule().fill(QuquInk.raised))
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 36 → 30（旧的在前，最多露三回）
    private var track: String { bets.prefix(3).reversed().map { "\($0.v)" }.joined(separator: " → ") }
}

/// 桌上坐着谁：每人两边，嘴上说的灰着、真图的亮着，中间一道缝。点开看他疼在哪、多半怎么做
private struct QuquTable: View {
    let seats: [QuquSeat]
    @State private var opened: Set<Int> = []
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        VStack(alignment: .leading, spacing: 0) {
            Text(t.t("ququ.table"))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(QuquInk.text)
            Text(t.t("ququ.table.by"))
                .font(.system(size: 13))
                .foregroundStyle(QuquInk.text3)
                .padding(.top, 3)
            HStack(spacing: 0) {
                Text(t.t("ququ.table.says")).foregroundStyle(QuquInk.text3).frame(maxWidth: .infinity, alignment: .leading)
                Text(t.t("ququ.table.wants")).foregroundStyle(QuquInk.cool).padding(.leading, 14).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.top, 18)
            .padding(.bottom, 4)
            ForEach(Array(seats.enumerated()), id: \.offset) { i, s in
                Button {
                    guard more(s) else { return }
                    withAnimation(.easeOut(duration: 0.2)) { if opened.contains(i) { opened.remove(i) } else { opened.insert(i) } }
                } label: { seat(s, open: opened.contains(i), t) }
                    .buttonStyle(QuquPress())
                    .accessibilityIdentifier("ququ.seat")
            }
        }
        .padding(.horizontal, 20)
    }

    private func more(_ s: QuquSeat) -> Bool { !s.hurts.isEmpty || !s.will.isEmpty }

    private func seat(_ s: QuquSeat, open: Bool, _ t: Lang) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Text(verbatim: s.who).font(.system(size: 14, weight: .semibold)).foregroundStyle(QuquInk.text2)
                Spacer(minLength: 0)
                if more(s) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(QuquInk.text3)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
            }
            HStack(alignment: .top, spacing: 0) {
                Text(verbatim: t.isZh ? "「\(s.says)」" : "“\(s.says)”")
                    .font(.system(size: 16))
                    .foregroundStyle(QuquInk.text3)
                    .padding(.trailing, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: s.wants)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(QuquInk.text)
                    .padding(.leading, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .leading) { Capsule().fill(QuquInk.cool).frame(width: 2) }
            }
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    if !s.hurts.isEmpty { detail(t.t("ququ.table.hurts"), s.hurts) }
                    if !s.will.isEmpty { detail(t.t("ququ.table.will"), s.will) }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(QuquInk.card))
                .transition(.opacity)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) { Rectangle().fill(QuquInk.line).frame(height: 0.5) }
        .contentShape(Rectangle())
    }

    private func detail(_ name: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(QuquInk.text3).fixedSize()
            Text(verbatim: text).font(.system(size: 15)).foregroundStyle(QuquInk.text2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 盘口从上场那天走到今天。小圆 = 各只出手的那天写的数；点中的那只拉一根横的虚线，看盘口在往谁那边走
private struct QuquPathChart: View {
    let q: QuquQuestion
    let latest: [(player: QuquPlayer, bet: QuquBet)]
    let on: String?
    @Environment(AppModel.self) private var app

    private static let height = 190.0
    private static let dot = 18.0

    private struct Mark: Identifiable { let id: String; let player: QuquPlayer; let x: Double; let y: Double }

    var body: some View {
        let t = app.lang
        let track = QuquTrack(q.path)
        VStack(alignment: .leading, spacing: 10) {
            Text(t.t("ququ.path"))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(QuquInk.text)
                .padding(.horizontal, 20)
            GeometryReader { g in
                let w = Double(g.size.width)
                let left = 74.0, right = w - 50                 // 左边留给第一天出手的那一堆，右边留给今天的数
                let marks = self.marks(track, left: left, right: right)
                ZStack {
                    ForEach([0, 50, 100], id: \.self) { n in
                        Rectangle().fill(QuquInk.line).frame(width: right - left, height: 0.5).position(x: (left + right) / 2, y: y(n))
                    }
                    if let mine = latest.first(where: { $0.player.id == on }) {
                        Path { p in
                            p.move(to: CGPoint(x: left, y: y(mine.bet.v)))
                            p.addLine(to: CGPoint(x: right, y: y(mine.bet.v)))
                        }
                        .stroke(QuquInk.cool.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    }
                    Path { p in
                        for (i, pt) in track.line.enumerated() {
                            let c = CGPoint(x: left + (right - left) * pt.x, y: y(pt.v))
                            if i == 0 { p.move(to: c) } else { p.addLine(to: c) }
                        }
                    }
                    .stroke(QuquInk.text, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    if let last = track.line.last {
                        let x = left + (right - left) * last.x
                        Circle().fill(QuquInk.text).frame(width: 7, height: 7).position(x: x, y: y(last.v))
                        Text("\(last.v)")
                            .font(.system(size: 17, weight: .bold).monospacedDigit())
                            .foregroundStyle(QuquInk.text)
                            .fixedSize()
                            .position(x: x + 24, y: y(last.v))
                    }
                    ForEach(marks) { m in
                        QuquToken(p: m.player, size: Self.dot, ring: m.player.id == on ? QuquInk.cool : nil, lit: m.player.id == on)
                            .position(x: m.x, y: m.y)
                            .zIndex(m.player.id == on ? 1 : 0)
                    }
                }
            }
            .frame(height: Self.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(t.t("ququ.path"))
            .accessibilityValue(Text(verbatim: q.path.map { "\($0.v)" }.joined(separator: " ")))
            HStack {
                Text(q.path.first.map { QuquText.day($0.d, t) } ?? "").padding(.leading, 74)
                Spacer()
                Text(q.path.last.map { QuquText.day($0.d, t) } ?? "").padding(.trailing, 50)
            }
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(QuquInk.text3)
        }
    }

    private func y(_ v: Int) -> Double { 10 + (Self.height - 20) * (1 - Double(v) / 100) }

    /// 同一天出手的几只摆成一小堆，往左排开（第一天的落在图左边留的空里）
    private func marks(_ track: QuquTrack, left: Double, right: Double) -> [Mark] {
        let groups = Dictionary(grouping: latest) { String($0.bet.at.prefix(10)) }
        var out: [Mark] = []
        for (day, group) in groups {
            let x = left + (right - left) * track.x(day)
            let spots = QuquSwarm.place(group.map { y($0.bet.v) }, lo: 9, hi: Self.height - 9, pitch: Self.dot, lanes: 3, slack: 2)
            // 层号 0、1、-1 换成第几列，列列往左
            for (i, g) in group.enumerated() {
                let col = spots[i].lane == 0 ? 0.0 : (spots[i].lane == 1 ? 1 : 2)
                out.append(Mark(id: g.player.id, player: g.player, x: x - 10 - col * Self.dot, y: spots[i].x))
            }
        }
        return out.sorted { $0.id < $1.id }
    }
}

// ================================================================ 一只
struct QuquPlayerPage: View {
    let id: String
    @Environment(AppModel.self) private var app

    var body: some View {
        let d = QuquDesk.shared
        let t = app.lang
        let board = d.board
        let p = board?.player(id)
        let players = board?.players ?? []
        let played = (board?.questions ?? []).filter { q in q.bets.contains { $0.p == id } }
        VStack(spacing: 0) {
            QuquTopBar(title: "", back: true) { if !d.path.isEmpty { d.path.removeLast() } }
            ScrollView {
                if let p, let board {
                    VStack(alignment: .leading, spacing: 0) {
                        head(p)
                        if !board.fresh { score(p, base: board.base, t).padding(.top, 26) }
                        if let w = p.weak { block(t.t("ququ.p.weak"), w).padding(.top, 28) }
                        if let b = p.best { block(t.t("ququ.p.best"), QuquTitle(b).ask, QuquInk.win).padding(.top, 22) }
                        if let w = p.worst { block(t.t("ququ.p.worst"), QuquTitle(w).ask, QuquInk.lose).padding(.top, 22) }
                        if p.role == .you { cardsLink(t).padding(.top, 26) }
                        if let past = p.past { QuquPastView(past: past).padding(.top, 32) }
                        if !played.isEmpty {
                            QuquLabel(text: t.t(p.role == .you ? "ququ.p.played.you" : "ququ.p.played"), trailing: nil).padding(.top, 32)
                            ForEach(played) { q in QuquQuestionRow(q: q, players: players, only: id) }
                        }
                        if p.role == .book, !p.checked {
                            Text(t.t("ququ.p.draft"))
                                .font(.system(size: 13)).foregroundStyle(QuquInk.text3)
                                .padding(.horizontal, 20).padding(.top, 24)
                        }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            QuquSayBar(place: .player(id), placeholder: t.t("ququ.say.home"))
        }
        .background(QuquInk.bg.ignoresSafeArea())
    }

    private func head(_ p: QuquPlayer) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                QuquToken(p: p, size: 52)
                Text(verbatim: p.name)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(QuquInk.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            Text(verbatim: p.line)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(QuquInk.text)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
    }

    /// 差几个筹码、判过几注、跟裸眼比、跟盘口比
    private func score(_ p: QuquPlayer, base: Int, _ t: Lang) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(QuquText.signed(p.chips - base))
                    .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(QuquInk.sign(p.chips - base))
                Text(t.f("ququ.p.n", p.n)).font(.system(size: 13)).foregroundStyle(QuquInk.text3)
            }
            Spacer(minLength: 12)
            VStack(alignment: .leading, spacing: 0) {
                versus(t.t("ququ.p.eye"), p.eye)
                versus(t.t("ququ.p.house"), p.house)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(QuquInk.card))
        .padding(.horizontal, 16)
    }

    /// 更准 = 绿、不如 = 紫、差不多 = 冷色、还早 = 灰圈
    private func versus(_ name: String, _ s: String) -> some View {
        HStack(spacing: 9) {
            Group {
                switch s {
                case "up": Image(systemName: "arrowtriangle.up.fill").foregroundStyle(QuquInk.win)
                case "down": Image(systemName: "arrowtriangle.down.fill").foregroundStyle(QuquInk.lose)
                case "even": Image(systemName: "equal").foregroundStyle(QuquInk.cool)
                default: Image(systemName: "circle").foregroundStyle(QuquInk.text3)
                }
            }
            .font(.system(size: 11, weight: .bold))
            .frame(width: 14)
            Text(name).font(.system(size: 15)).foregroundStyle(QuquInk.text2)
        }
        .frame(height: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(Text(verbatim: s))
    }

    private func block(_ name: String, _ text: String, _ color: Color = QuquInk.text3) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
            Text(verbatim: text)
                .font(.system(size: 16))
                .foregroundStyle(QuquInk.text)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
    }

    private func cardsLink(_ t: Lang) -> some View {
        Button { QuquDesk.shared.path.append(.cards) } label: {
            HStack {
                Text(t.t("ququ.cards")).font(.system(size: 16, weight: .medium)).foregroundStyle(QuquInk.cool)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(QuquInk.text3)
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(QuquPress())
    }
}

/// 老书的旧账（504 以后才有数据）：方向对几条、日子也对几条；一条一行，前面两个点（方向、日子）
private struct QuquPastView: View {
    let past: QuquPast
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        VStack(alignment: .leading, spacing: 0) {
            Text(t.t("ququ.past")).font(.system(size: 20, weight: .bold)).foregroundStyle(QuquInk.text)
            HStack(spacing: 26) {
                count(past.dir, t.t("ququ.past.dir"))
                count(past.time, t.t("ququ.past.time"))
                if past.void > 0 { count(past.void, t.t("ququ.past.void"), dim: true) }
            }
            .padding(.top, 14)
            .padding(.bottom, 6)
            ForEach(Array(past.items.enumerated()), id: \.offset) { _, i in
                HStack(alignment: .top, spacing: 12) {
                    HStack(spacing: 4) { dot(i.dir); dot(i.time) }.padding(.top, 6)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: i.say).font(.system(size: 16)).foregroundStyle(QuquInk.text)
                        Text(verbatim: when(i)).font(.system(size: 13).monospacedDigit()).foregroundStyle(QuquInk.text3)
                        if !i.note.isEmpty { Text(verbatim: i.note).font(.system(size: 14)).foregroundStyle(QuquInk.text2) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { Rectangle().fill(QuquInk.line).frame(height: 0.5) }
            }
        }
        .padding(.horizontal, 20)
        .accessibilityIdentifier("ququ.past")
    }

    private func when(_ i: QuquPastItem) -> String { [i.year, i.due].filter { !$0.isEmpty }.joined(separator: " → ") }

    private func count(_ n: Int, _ name: String, dim: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(n)").font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(dim ? QuquInk.text3 : QuquInk.text)
                Text("/\(past.total)").font(.system(size: 14).monospacedDigit()).foregroundStyle(QuquInk.text3)
            }
            Text(name).font(.system(size: 13)).foregroundStyle(QuquInk.text3)
        }
    }

    @ViewBuilder private func dot(_ s: String) -> some View {
        switch s {
        case "yes": Circle().fill(QuquInk.win).frame(width: 9, height: 9)
        case "half": Circle().fill(QuquInk.cool).frame(width: 9, height: 9)
        case "no": Circle().fill(QuquInk.lose).frame(width: 9, height: 9)
        default: Circle().strokeBorder(QuquInk.text3, lineWidth: 1.5).frame(width: 9, height: 9)
        }
    }
}

// ================================================================ 你的卡
struct QuquCardsPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let d = QuquDesk.shared
        let t = app.lang
        let cards = d.board.map { d.log.cards($0) }?.filter { !d.hidden($0.id) } ?? []
        VStack(spacing: 0) {
            QuquTopBar(title: t.t("ququ.cards"), back: true) { if !d.path.isEmpty { d.path.removeLast() } }
            if cards.isEmpty {
                Text(t.t("ququ.cards.empty"))
                    .font(.system(size: 15)).foregroundStyle(QuquInk.text2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(cards) { c in
                        QuquCardRow(card: c)
                            .deletableRow(nil, insets: EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16), title: t.t("trash.swipe"),
                                          trash: { d.trash(c) }, open: { d.path.append(.card(c.id)) })
                            .accessibilityIdentifier("ququ.card")
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .environment(\.defaultMinListRowHeight, 1)
            }
            QuquSayBar(place: .cards, placeholder: t.t("ququ.say.home"))
        }
        .background(QuquInk.bg.ignoresSafeArea())
    }
}

/// 一张一行：颜色点（涨、跌、还没判过）、名字、一句话、净赚几个筹码。停用的整行暗下去
private struct QuquCardRow: View {
    let card: QuquCard

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            QuquCardDot(state: card.state).padding(.top, 7)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: card.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(QuquInk.text)
                Text(verbatim: card.say)
                    .font(.system(size: 15)).foregroundStyle(QuquInk.text2)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let n = card.net {
                Text(QuquText.signed(n)).font(.system(size: 17, weight: .semibold).monospacedDigit()).foregroundStyle(QuquInk.sign(n)).fixedSize()
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(QuquInk.card))
        .opacity(card.on ? 1 : 0.45)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(card.on ? "on" : "off")
    }
}

private struct QuquCardDot: View {
    let state: String

    var body: some View {
        Group {
            switch state {
            case "up": Circle().fill(QuquInk.win)
            case "down": Circle().fill(QuquInk.lose)
            default: Circle().strokeBorder(QuquInk.text3, lineWidth: 1.5)
            }
        }
        .frame(width: 9, height: 9)
    }
}

/// 一张卡：什么题用得上、往哪推、出现什么算它错；停用 / 放回；用上它的题
struct QuquCardPage: View {
    let id: String
    @Environment(AppModel.self) private var app

    var body: some View {
        let d = QuquDesk.shared
        let t = app.lang
        let board = d.board
        let card = board.flatMap { d.log.cards($0).first { $0.id == id } }
        let players = board?.players ?? []
        let used = (board?.questions ?? []).filter { q in q.bets.contains { $0.cards.contains { $0.id == id } } }
        VStack(spacing: 0) {
            QuquTopBar(title: "", back: true, action: { if !d.path.isEmpty { d.path.removeLast() } }) {
                if let card {
                    Button(t.t(card.on ? "ququ.card.off" : "ququ.card.on")) { d.turn(id, on: !card.on) }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(QuquInk.cool)
                        .buttonStyle(.plain)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("ququ.card.turn")
                }
            }
            ScrollView {
                if let c = card {
                    VStack(alignment: .leading, spacing: 26) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(verbatim: c.name).font(.system(size: 28, weight: .bold)).foregroundStyle(QuquInk.text)
                                Spacer(minLength: 12)
                                if let n = c.net {
                                    Text(QuquText.signed(n)).font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(QuquInk.sign(n))
                                }
                            }
                            Text(verbatim: c.say)
                                .font(.system(size: 20, weight: .medium)).foregroundStyle(QuquInk.text).lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 20)
                        part(t.t("ququ.card.when"), c.when)
                        part(t.t("ququ.card.push"), c.push)
                        part(t.t("ququ.card.wrong"), c.wrong)
                        Text(foot(c, t)).font(.system(size: 13).monospacedDigit()).foregroundStyle(QuquInk.text3).padding(.horizontal, 20)
                        if !used.isEmpty {
                            VStack(spacing: 0) {
                                QuquLabel(text: t.t("ququ.card.where"), trailing: nil)
                                ForEach(used) { q in QuquQuestionRow(q: q, players: players, only: board?.you?.id) }
                            }
                        }
                    }
                    .opacity(c.on ? 1 : 0.6)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            QuquSayBar(place: .card(id), placeholder: t.t("ququ.say.card"))
        }
        .background(QuquInk.bg.ignoresSafeArea())
    }

    private func foot(_ c: QuquCard, _ t: Lang) -> String {
        let n = t.f("ququ.card.used", c.used)
        return c.from.isEmpty ? n : QuquText.day(c.from, t) + " · " + n
    }

    @ViewBuilder private func part(_ name: String, _ text: String) -> some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(QuquInk.text3)
                Text(verbatim: text).font(.system(size: 16)).foregroundStyle(QuquInk.text).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
        }
    }
}
