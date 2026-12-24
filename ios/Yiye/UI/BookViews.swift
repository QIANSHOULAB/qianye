import SwiftUI
import UniformTypeIdentifiers
import YiyeKit

// 427 简写资料：工具箱里的一格。上传一本书 → 挑章 → 大管家一段一段写成英文听力稿、配音、送进听力（一本书一个组）。
// 两页：书架（传书、各本书走到哪了）和章节表（勾哪几章、写一章要多少钱、每章走到哪了）。

struct BookScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var d = BookDesk.shared
        ZStack {
            PaperBackground().ignoresSafeArea()
            if let bid = d.shown, let book = d.status.books.first(where: { $0.bid == bid }) {
                BookChapters(book: book)
            } else {
                BookShelf()
            }
        }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, 8) }
        .tint(Color(Ink.accent))
        .onAppear { d.opened() }
        .onDisappear { if !d.open { d.closed() } }
    }
}

// ---------------------------------------------------------------- 书架
private struct BookShelf: View {
    @Environment(AppModel.self) private var app
    @State private var picking = false
    /// 510：点了顶上那行 API 花费
    @State private var moneyTold = false

    private var t: Lang { app.lang }

    var body: some View {
        let d = BookDesk.shared
        VStack(spacing: 0) {
            SmartBar(centerInset: 104) {
                Color.clear.frame(width: 44, height: 44)
            } center: {
                BarTitle(text: t.t("tools.book"))
            } right: {
                Button(t.t("common.close")) { d.open = false }
                    .buttonStyle(SmartButtonStyle())
                    .accessibilityIdentifier("book.close")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(spacing: 4) {
                        if d.pay != nil { PaySwitch().frame(maxWidth: .infinity) }
                        if d.free {
                            Text(t.t("book.pay.crew.line"))
                                .font(.system(size: 12)).foregroundStyle(Color(Ink.text3))
                                .frame(maxWidth: .infinity, minHeight: 24)
                                .accessibilityIdentifier("book.pay.line")
                        } else if let m = d.status.api, m.isThisMonth(now: Date()) { money(m) }
                    }
                    Button { picking = true } label: { Text(t.t("book.choose")).frame(maxWidth: .infinity) }
                        .buttonStyle(SmartButtonStyle(prominent: true, minWidth: 160))
                        .accessibilityIdentifier("book.choose")
                    Text(t.t("book.formats"))
                        .font(.system(size: 13))
                        .foregroundStyle(Color(Ink.text3))
                        .frame(maxWidth: .infinity, alignment: .center)
                    ForEach(d.pending) { up in UploadRow(up: up) }
                    ForEach(d.status.books) { b in
                        Button { d.shown = b.bid } label: { BookRow(book: b) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("book.row")
                    }
                    if d.status.books.isEmpty && d.pending.isEmpty {
                        Text(t.t("book.empty.shelf"))
                            .font(.system(size: 15))
                            .foregroundStyle(Color(Ink.text2))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 36)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
            .refreshable { d.refresh() }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true) { r in
            // 507：一次可以选几本，一本一行各走各的（倒着加，书架上排的顺序就是他选的顺序）
            if case .success(let urls) = r { for u in urls.reversed() { d.add(u) } }
        }
    }
}

extension BookShelf {
    /// 510：这个月 API 约花了多少：一行小灰字，过八成换成亮一点的冷色（不用红）；点一下出准数去哪看
    fileprivate func money(_ m: BookMoney) -> some View {
        VStack(spacing: 4) {
            Button { withAnimation(.easeOut(duration: 0.15)) { moneyTold.toggle() } } label: {
                Text(t.f("book.money", m.usedText, m.capText))
                    .font(.system(size: 12))
                    .foregroundStyle(Color(m.near ? Ink.cool : Ink.text3))
                    .frame(maxWidth: .infinity, minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("book.money")
            if moneyTold {
                Text(t.t("book.money.tip")).font(.system(size: 12)).foregroundStyle(Color(Ink.text3))
                    .accessibilityIdentifier("book.money.tip")
                if let url = URL(string: BookMoney.console) {
                    Link(BookMoney.console, destination: url)
                        .font(.system(size: 12)).foregroundStyle(Color(Ink.cool))
                        .accessibilityIdentifier("book.money.link")
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct BookRow: View {
    @Environment(AppModel.self) private var app
    let book: BookInfo
    private var t: Lang { app.lang }

    var body: some View {
        let p = book.progress
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(book.title.isEmpty ? t.t("note.untitled") : book.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color(Ink.text))
                    .lineLimit(2)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(Ink.text3))
            }
            Text(summary(p))
                .font(.system(size: 14))
                .foregroundStyle(Color(book.state == "stuck" ? Ink.stuck : Ink.text2))
            if book.spent > 0 {
                Text(t.f("book.spent", BookCost.dollars(book.spent)))
                    .font(.system(size: 12)).foregroundStyle(Color(Ink.text3))
                    .accessibilityIdentifier("book.spent")
            }
            if p.parts > 0 {
                ProgressView(value: Double(p.sent), total: Double(max(1, p.parts)))
                    .tint(Color(Ink.accent))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 3).fill(Color(Ink.paper)).shadow(color: .black.opacity(0.12), radius: 1.5, y: 1))
        .contentShape(Rectangle())
    }

    private func summary(_ p: (sent: Int, parts: Int)) -> String {
        let n = book.chapters.count
        if !book.hasPicked { return n == 1 ? t.t("book.sum.none.1") : t.f("book.sum.none", n) }
        switch book.state {
        case "paused": return t.f("book.sum.paused", p.sent, p.parts)
        case "wait": return t.t("book.sum.wait")
        case "stuck": return t.t("book.sum.stuck")
        case "working": return t.f("book.sum.working", p.sent, p.parts)
        default:
            if book.allDone { return p.parts == 1 ? t.t("book.sum.done.1") : t.f("book.sum.done", p.parts) }
            return t.f("book.sum.working", p.sent, p.parts)
        }
    }
}

private struct UploadRow: View {
    @Environment(AppModel.self) private var app
    let up: BookUpload
    private var t: Lang { app.lang }

    var body: some View {
        let d = BookDesk.shared
        VStack(alignment: .leading, spacing: 6) {
            Text(up.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(Ink.text)).lineLimit(2)
            switch up.step {
            case .reading:
                Text(up.pages > 0 ? t.f("book.up.reading", up.page, up.pages) : t.t("book.up.opening"))
                    .font(.system(size: 14)).foregroundStyle(Color(Ink.text2))
                if up.pages > 0 { ProgressView(value: Double(up.page), total: Double(max(1, up.pages))).tint(Color(Ink.accent)) }
            case .sending:
                Text(t.t("book.up.sending")).font(.system(size: 14)).foregroundStyle(Color(Ink.text2))
            case .waiting:
                Text(up.isQuiet(now: Date()) ? t.t("book.up.quiet") : t.t("book.up.waiting"))
                    .font(.system(size: 14)).foregroundStyle(Color(Ink.text2))
            case .failed:
                Text(up.error ?? t.t("book.up.failed")).font(.system(size: 14)).foregroundStyle(Color(Ink.text2))
                HStack(spacing: 8) {
                    if !up.locked {
                        Button(t.t("book.up.retry")) { d.retry(up.id) }.buttonStyle(SmartButtonStyle())
                    }
                    Button(t.t("book.up.remove")) { d.discard(up.id) }.buttonStyle(SmartButtonStyle())
                }
            case .opened:
                EmptyView()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 3).fill(Color(Ink.paper)).shadow(color: .black.opacity(0.12), radius: 1.5, y: 1))
        .accessibilityIdentifier("book.upload")
    }
}

/// 516：谁来写：「API」「施工队」两格，跟档位那条（effortBar）一个样子。书架顶上、章节表底下各摆一个，拨的是同一个
private struct PaySwitch: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let d = BookDesk.shared
        HStack(spacing: 0) {
            ForEach(BookPay.Side.allCases, id: \.self) { side in
                let on = d.pay?.side == side
                let name = app.lang.t(side == .api ? "book.pay.api" : "book.pay.crew")
                Button { d.choosePay(side) } label: {
                    Text(name)
                        .font(.system(size: 13, weight: on ? .semibold : .regular))
                        .foregroundStyle(Color(on ? Ink.accent : Ink.text2))
                        .lineLimit(1)
                        .frame(minWidth: 56, minHeight: 36)
                        .padding(.horizontal, 6)
                        .background(on ? Color(Ink.accent).opacity(0.12) : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(name)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("book.pay." + side.rawValue)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(Ink.rule), lineWidth: 0.5))
        .fixedSize()
    }
}

// ---------------------------------------------------------------- 章节表
private struct BookChapters: View {
    @Environment(AppModel.self) private var app
    let book: BookInfo
    @State private var confirmDrop = false
    /// 444：展开了各段的章
    @State private var opened: Set<Int> = []
    /// 489：点了小点、把那行字亮出来的章
    @State private var told: Set<Int> = []
    private var t: Lang { app.lang }

    var body: some View {
        let d = BookDesk.shared
        let sum = d.chosenSum(book)
        VStack(spacing: 0) {
            SmartBar(centerInset: 104) {
                Button { d.shown = nil } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(SmartButtonStyle())
                    .accessibilityLabel(t.t("bots.back"))
                    .accessibilityIdentifier("book.back")
            } center: {
                BarTitle(text: book.title)
            } right: {
                Button(t.t("book.all")) { d.selectAll(book) }
                    .buttonStyle(SmartButtonStyle())
                    .accessibilityIdentifier("book.all")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if book.spent > 0 || book.hasPicked {
                        HStack(spacing: 8) {
                            if book.spent > 0 {
                                Text(t.f("book.spent", BookCost.dollars(book.spent)))
                                    .font(.system(size: 12)).foregroundStyle(Color(Ink.text3))
                                    .accessibilityIdentifier("book.spent")
                            }
                            Spacer(minLength: 0)
                            if book.hasPicked {
                                Button(t.t("book.listen")) { d.listen(book) }          // 477
                                    .buttonStyle(SmartButtonStyle())
                                    .accessibilityIdentifier("book.listen")
                            }
                        }
                        .padding(.bottom, 2)
                    }
                    let groups = BookRenumber.groupStarts(book.chapters.map(\.group))
                    ForEach(Array(book.chapters.enumerated()), id: \.element.id) { i, ch in
                        VStack(alignment: .leading, spacing: 4) {
                            if groups[i] { PartHeader(text: ch.group).padding(.top, i == 0 ? 0 : 8) }
                            HStack(alignment: .top, spacing: 6) {
                                chapterRow(ch, on: d.chosen.contains(ch.n))
                                if ch.parts > 1 {
                                    Button { if opened.contains(ch.n) { opened.remove(ch.n) } else { opened.insert(ch.n) } } label: {
                                        Image(systemName: opened.contains(ch.n) ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(Ink.text2))
                                            .frame(width: 34, height: 44)
                                            .background(RoundedRectangle(cornerRadius: 3).fill(Color(Ink.paper)).shadow(color: .black.opacity(0.10), radius: 1.2, y: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(t.f("book.parts.open", ch.parts))
                                    .accessibilityIdentifier("book.parts.\(ch.n)")
                                }
                            }
                            if opened.contains(ch.n) { partChips(ch) }
                            chapterActions(ch)
                        }
                    }
                    HStack(spacing: 8) {
                        if book.hasPicked && !book.allDone {
                            if !book.waiting.isEmpty {
                                Button(t.t("book.go")) { d.next(book) }
                                    .buttonStyle(SmartButtonStyle(prominent: true))
                                    .accessibilityIdentifier("book.next")
                                Button(t.t("book.rest")) { d.next(book, rest: true) }
                                    .buttonStyle(SmartButtonStyle())
                                    .accessibilityIdentifier("book.rest")
                            }
                            if book.state == "paused" {
                                Button(t.t("book.go")) { d.control(book, "go") }.buttonStyle(SmartButtonStyle())
                            } else if book.waiting.isEmpty {
                                Button(t.t("book.stop")) { d.control(book, "stop") }.buttonStyle(SmartButtonStyle())
                            }
                        }
                        Button(t.t("book.drop")) { confirmDrop = true }.buttonStyle(PlainTextButtonStyle(color: Ink.danger))
                    }
                    .padding(.top, 10)
                    if !book.skipped.isEmpty {
                        Text(t.f("book.skipped", book.skipped.joined(separator: " · ")))
                            .font(.system(size: 12)).foregroundStyle(Color(Ink.text3)).padding(.top, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            let show = !d.chosen.isEmpty || !d.redoPicks(book).isEmpty
            if show || book.hasPicked { pickBar(sum, show: show) }
        }
        .confirmationDialog(t.t("book.drop.ask"), isPresented: $confirmDrop, titleVisibility: .visible) {
            Button(t.t("book.drop"), role: .destructive) { d.drop(book) }
        }
        .overlay(alignment: .topLeading) {
            // 界面测试读的：演示模式本来要寄出去的那封信（只有 -YiyeBookProbe YES 才有字，看不见）
            if !d.letterProbe.isEmpty {
                Text(d.letterProbe).font(.system(size: 1)).foregroundStyle(Color.clear).frame(width: 2, height: 2).clipped()
                    .accessibilityLabel(d.letterProbe)
                    .accessibilityIdentifier("book.letter")
            }
        }
    }

    /// 489：章名那一下是挑这一章；底下一段一个小点（点一下出字，再点收起）；卡住的原因一直露着
    private func chapterRow(_ ch: BookChapter, on: Bool) -> some View {
        let d = BookDesk.shared
        let show = told.contains(ch.n) || opened.contains(ch.n)
        let stuckWhy = ch.state == "stuck" && !ch.why.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            Button { if ch.pickable { d.toggle(ch.n) } } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: ch.isDone ? "checkmark.circle.fill" : on ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(ch.isDone ? Ink.ok : on ? Ink.accent : Ink.text3))
                        .frame(width: 22)
                    Text(book.cut >= 2 ? t.chapterHeading(no: ch.no, n: ch.n, title: ch.title, cut: 2) : ch.title).font(.system(size: 16, weight: .medium)).foregroundStyle(Color(Ink.text)).lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("book.chapter.\(ch.n)")
            VStack(alignment: .leading, spacing: 3) {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        if told.contains(ch.n) { told.remove(ch.n) } else { told.insert(ch.n) }
                    }
                } label: {
                    partDots(ch)
                        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(line(ch))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("book.state.\(ch.n)")
                if show {
                    Text(line(ch)).font(.system(size: 13)).foregroundStyle(Color(Ink.text2))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("book.line.\(ch.n)")
                }
                if !ch.why.isEmpty && (stuckWhy || show) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if stuckWhy { StateShape(kind: .stuck) }
                        Text(ch.why).font(.system(size: 13)).foregroundStyle(Color(Ink.text2))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.leading, 44)
            .padding(.trailing, 12)
            .padding(.bottom, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 3).fill(Color(Ink.paper)).shadow(color: .black.opacity(0.10), radius: 1.2, y: 1))
    }

    /// 第 k 段现在的样子。老大管家没给每段状态：前 sent 段算做好，其余算没做
    private func partState(_ ch: BookChapter, _ k: Int) -> String {
        ch.partStates.indices.contains(k - 1) ? ch.partStates[k - 1] : (k <= ch.sent ? "done" : "none")
    }

    private func kind(_ st: String) -> StateKind {
        switch st {
        case "done": return .done
        case "working": return .working
        case "queued": return .queued
        case "stuck": return .stuck
        default: return .none
        }
    }

    /// 一段一个点，从左到右第 1 段到第 N 段；一行摆不下就换成分段的细条
    private func partDots(_ ch: BookChapter) -> some View {
        let kinds = (1...max(1, ch.parts)).map { kind(partState(ch, $0)) }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                ForEach(kinds.indices, id: \.self) { i in StateShape(kind: kinds[i]) }
            }
            HStack(spacing: 2) {
                ForEach(kinds.indices, id: \.self) { i in StateShape(kind: kinds[i], bar: true) }
            }
        }
    }

    /// 444：这一章的各段：一段一个小格（做好了 / 在做 / 停着 / 没做），点哪段就做哪段，可以点几段；476：做好的点一下摘掉 ✓（要重做）
    private func partChips(_ ch: BookChapter) -> some View {
        let d = BookDesk.shared
        return VStack(alignment: .leading, spacing: 4) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(1...max(1, ch.parts), id: \.self) { k in
                    let st = partState(ch, k)
                    let state = kind(st)
                    let on = (st == "done" ? d.redoParts : d.chosenParts)[ch.n]?.contains(k) == true
                    Button { d.togglePart(ch, k) } label: {
                        HStack(spacing: 2) {
                            if st == "done" && !on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                            Text("\(k)").font(.system(size: 14, weight: on ? .semibold : .regular))
                        }
                        // 489：颜色跟上面的点对齐：做好浅绿带 ✓、在做冷色底、排着冷色描边、没做灰、卡住紫色描边
                        .foregroundStyle(Color(on ? Ink.paper : state == .none ? Ink.text2 : state.color))
                        .frame(minWidth: 40, minHeight: 34)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color(on ? Ink.accent : Ink.paper))
                            .shadow(color: .black.opacity(0.10), radius: 1.2, y: 1))
                        .overlay {
                            if !on && state == .working { RoundedRectangle(cornerRadius: 3).fill(Color(Ink.cool).opacity(0.18)) }
                            if !on && (state == .queued || state == .stuck) {
                                RoundedRectangle(cornerRadius: 3).strokeBorder(Color(state.color), lineWidth: 1.2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityLabel(st == "done" && on ? t.f("book.part.redo", k) : partStateName(k, st))
                    .accessibilityIdentifier("book.part.\(ch.n).\(k)")
                }
            }
        }
        .padding(.leading, 12)
    }

    private func partStateName(_ k: Int, _ st: String) -> String {
        switch st {
        case "done": return t.f("book.part.done", k)
        case "working": return t.f("book.part.working", k)
        case "stuck": return t.f("book.part.stuck", k)
        case "queued": return t.f("book.part.queued", k)
        default: return t.f("book.part.none", k)
        }
    }

    /// 437：挑了的章后面写是哪个模型写的（每章可以不一样）
    private func line(_ ch: BookChapter) -> String {
        let base = baseLine(ch)
        guard ch.picked || ch.state != "none" else { return base }
        let st = BookDesk.shared.status
        let who = BookModelChoice.label(ch.model.isEmpty ? st.defaultModel : ch.model, in: st)
        // 443：大管家说了这章用哪一档就写上（「Opus 5.5（最高）」）；老大管家没说就不写
        guard !ch.effort.isEmpty else { return base + " · " + who }
        return base + " · " + t.f("book.with.effort", who, effortName(ch.effort))
    }

    /// 443：档位的名字：认得的三档按手机的语言写（高 / High …），不认得的用大管家起的名
    private func effortName(_ id: String) -> String {
        switch id.lowercased() {
        case "high": return t.t("book.effort.high")
        case "xhigh": return t.t("book.effort.xhigh")
        case "max": return t.t("book.effort.max")
        default: return BookEffortChoice.zhName(id, in: BookDesk.shared.status)
        }
    }

    /// 441：这一章每一段的按钮：等着的章「接着来」「剩下的都做」；送进听力过的章「重写第 N 段」。476：这章有摘了 ✓ 的段就不露，只走底下「开写」
    @ViewBuilder
    private func chapterActions(_ ch: BookChapter) -> some View {
        let d = BookDesk.shared
        let last = d.redoPicks(book)[ch.n] == nil && ch.state != "working" && ch.state != "queued" ? ch.lastPart : nil
        if ch.waits || last != nil {
            HStack(spacing: 8) {
                if ch.waits {
                    Button(t.t("book.go")) { d.next(book, chapter: ch.n) }
                        .buttonStyle(SmartButtonStyle(prominent: true))
                        .accessibilityIdentifier("book.next.\(ch.n)")
                    Button(t.t("book.rest")) { d.next(book, chapter: ch.n, rest: true) }
                        .buttonStyle(SmartButtonStyle())
                        .accessibilityIdentifier("book.rest.\(ch.n)")
                }
                if let last {
                    Button(t.f("book.redo.part", last)) { d.redo(book, chapter: ch) }
                        .buttonStyle(SmartButtonStyle())
                        .accessibilityIdentifier("book.redo.\(ch.n)")
                }
            }
            .padding(.leading, 12)
        }
    }

    private func baseLine(_ ch: BookChapter) -> String {
        switch ch.line {
        case .none: return ch.parts == 1 ? t.t("book.ch.none.1") : t.f("book.ch.none", ch.parts)
        case .queued(let n): return n == 1 ? t.t("book.ch.queued.1") : t.f("book.ch.queued", n)
        case .working(let w, let v, let s, let n): return t.f("book.ch.working", w, v, s, n)
        case .stuck: return t.t("book.ch.stuck")
        case .paused: return t.t("book.ch.paused")
        case .wait(let s, let n): return t.f("book.ch.wait", s, n)
        case .done(let n): return n == 1 ? t.t("book.ch.done.1") : t.f("book.ch.done", n)
        }
    }

    /// 437：选模型（名单是大管家每天问 Anthropic 来的）：每个写着现在是哪一版、这几章用它大概多少钱
    /// 441：reviewer = true 是「谁来挑毛病」那一排：每格底下写的是这几章换成它挑毛病、写稿的不变要多少；调不通的灰着写原因
    /// 443：格子底下的价钱按现在选的档位算；一章都没勾时写「一段约 X 美元」（这本书一段的平均价）
    private func modelCells(_ d: BookDesk, reviewer: Bool, show: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(d.modelOptions) { m in
                let on = (reviewer ? d.review : d.model) == m.family
                let usable = !reviewer || m.ok
                Button { if usable { if reviewer { d.chooseReview(m.family) } else { d.choose(m.family) } } } label: {
                    VStack(spacing: 1) {
                        Text(m.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(Ink.text))
                        Text(m.label).font(.system(size: 11)).foregroundStyle(Color(Ink.text2))
                        if !usable || !d.free {                // 516：施工队写不花 API 的钱，不写价
                            Text(usable ? cellPrice(d, m, reviewer: reviewer, show: show) : m.why)
                                .font(.system(size: 11)).foregroundStyle(Color(Ink.text3))
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    .opacity(usable ? 1 : 0.45)
                    .frame(minWidth: 76)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 8)
                    .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color(Ink.accent).opacity(0.12) : Color(Ink.paper)))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(on ? Ink.accent : Ink.rule), lineWidth: on ? 1.5 : 0.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(m.label)
                .accessibilityValue(!usable ? m.why : d.free ? "" : cellPrice(d, m, reviewer: reviewer, show: show))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier((reviewer ? "book.review." : "book.model.") + m.family)
            }
        }
    }

    private func cellPrice(_ d: BookDesk, _ m: BookModel, reviewer: Bool, show: Bool) -> String {
        if show {
            let s = reviewer ? d.chosenSum(book, model: d.model, review: m.family) : d.chosenSum(book, model: m.family)
            return s.priced ? t.f("book.model.cost", BookCost.dollars(s.usd)) : "—"
        }
        let v = reviewer ? d.partCost(book, model: d.model, review: m.family) : d.partCost(book, model: m.family, review: d.review)
        return v.map { t.f("book.model.part", BookCost.dollars($0)) } ?? "—"
    }

    /// 443：一条三段的档位（高 / 超高 / 最高）：写稿一条、挑毛病一条；选了就一直用，直到他再换
    private func effortBar(_ d: BookDesk, reviewer: Bool) -> some View {
        let cur = reviewer ? d.reviewEffort : d.effort
        return HStack(spacing: 0) {
            ForEach(d.effortOptions) { e in
                let on = cur == e.id
                Button { if reviewer { d.chooseReviewEffort(e.id) } else { d.chooseEffort(e.id) } } label: {
                    Text(effortName(e.id))
                        .font(.system(size: 13, weight: on ? .semibold : .regular))
                        .foregroundStyle(Color(on ? Ink.accent : Ink.text2))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(minWidth: 40, minHeight: 36)
                        .padding(.horizontal, 4)
                        .background(on ? Color(Ink.accent).opacity(0.12) : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(effortName(e.id))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier((reviewer ? "book.reveffort." : "book.effort.") + e.id)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(Ink.rule), lineWidth: 0.5))
        .fixedSize()
    }

    /// 443：一排 = 左边模型、右边一条档位（393 宽放得下）；放不下（375 宽、或名单多了）就档位挪到模型下面一行，模型那边自己横着滑
    private func pickRow(_ d: BookDesk, reviewer: Bool, show: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 8) {
                modelCells(d, reviewer: reviewer, show: show)
                Spacer(minLength: 0)
                effortBar(d, reviewer: reviewer)
            }
            .padding(.horizontal, 16)
            VStack(alignment: .leading, spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    modelCells(d, reviewer: reviewer, show: show).padding(.horizontal, 16)
                }
                effortBar(d, reviewer: reviewer).padding(.horizontal, 16)
            }
        }
    }

    /// 516：「谁来写」那行字，右边是 API / 施工队；一行放不下，开关就挪到下一行
    @ViewBuilder
    private func writerTitle(_ d: BookDesk) -> some View {
        let words = Text(t.t("book.model.title")).font(.system(size: 12)).foregroundStyle(Color(Ink.text3))
        if d.pay == nil {
            words.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { words.lineLimit(1).fixedSize(); Spacer(minLength: 0); PaySwitch() }
                VStack(alignment: .leading, spacing: 4) { words; PaySwitch() }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// 441：下面一条：两排选模型（谁来写、谁来挑毛病，下一段开工起算数）；勾了章的话再加「开写」和价钱
    private func pickBar(_ sum: BookCost.Sum, show: Bool) -> some View {
        let d = BookDesk.shared
        return VStack(spacing: 6) {
            writerTitle(d).padding(.horizontal, 16).padding(.top, 6)
            pickRow(d, reviewer: false, show: show)
            Text(t.t("book.review.title")).font(.system(size: 12)).foregroundStyle(Color(Ink.text3))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16)
            pickRow(d, reviewer: true, show: show)
            if show {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.f("book.pick.sum", sum.chapters, sum.parts))
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(Ink.text))
                        Text(d.free ? t.f("book.pick.time", sum.minutes) : sum.priced ? t.f("book.pick.cost", BookCost.dollars(sum.usd), sum.minutes) : t.f("book.pick.cost.nop", sum.minutes))
                            .font(.system(size: 12)).foregroundStyle(Color(Ink.text2))
                    }
                    Spacer(minLength: 0)
                    Button(t.t("book.pick.go")) { d.start(book) }
                        .buttonStyle(SmartButtonStyle(prominent: true, minWidth: 96))
                        .accessibilityIdentifier("book.pick")
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 8)
        .background(Color(Ink.paper).overlay(alignment: .top) { Rectangle().fill(Color(Ink.rule)).frame(height: 0.5) }.ignoresSafeArea(edges: .bottom))
    }
}
