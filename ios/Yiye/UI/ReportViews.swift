// 448（Song 12-17「给我看的东西单独一个分类」）：汇报页（等你拍板 / 等你动手 / 只是汇报），和首页置顶那一行。
// 账在 Store/CardDesk.swift；哪些便签算汇报在 YiyeKit 的 Report448.swift。以后改汇报页只读这几个文件。
// 谁在用：ListScreen（置顶行）、YiyeApp（Route.report）。
// 458：待办、汇报都是右划扔（DeletableList 那一套）；为这个，整页是 List 不是 ScrollView，长相照旧。
import SwiftData
import SwiftUI
import YiyeKit

/// 首页最上面固定的那一行。count = 没答的卡 + 没做的待办 + 没看过的汇报；0 就不显示数字
struct ReportStrip: View {
    let cards: Int
    let todos: Int
    let unread: Int
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        let count = cards + todos + unread
        HStack(spacing: 10) {
            Image(systemName: "tray.full")
                .font(.system(size: 18))
                .foregroundStyle(Color(Ink.cool))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(t.t("report.title"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color(Ink.text))
                Text(count == 0 ? t.t("report.row.none") : t.f("report.row.sub", cards, todos, unread))
                    .font(.system(size: 14))
                    .foregroundStyle(Color(Ink.text2))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(Ink.paper))
                    .padding(.horizontal, 8)
                    .frame(minWidth: 24, minHeight: 24)
                    .background(Capsule().fill(Color(Ink.cool)))
                    .accessibilityIdentifier("report.count")
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .padding(.vertical, 14)
        .modifier(ReportCardBack())
    }
}

/// 汇报页
struct ReportScreen: View {
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<Note> { $0.trashed == false && $0.kind != "listen" }, sort: \Note.createdAt, order: .reverse)
    private var notes: [Note]
    @State private var showAnswered = false
    @State private var showOlder = false
    /// 487：进这一页的时候已经回过话的卡（沉底看这个）
    @State private var sunkCards: Set<String> = []

    private var t: Lang { app.lang }
    private var desk: CardDesk { CardDesk.shared }

    private var todos: [Note] { notes.filter { $0.folder?.name == Todo.folder } }
    private var reports: [Note] {
        notes.filter { $0.folder?.name != Todo.folder && desk.isReport($0) }
            .map { (note: $0, at: desk.date(of: $0)) }
            .sorted { $0.at > $1.at }
            .map(\.note)
    }

    var body: some View {
        VStack(spacing: 0) {
            SmartBar {
                Button { if !app.path.isEmpty { app.path.removeLast() } } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold))
                        Text(t.t("editor.back"))
                    }
                }
                .buttonStyle(SmartButtonStyle())
            } center: {
                BarTitle(text: t.t("report.title"))
            } right: {
                EmptyView()
            }

            ScrollViewReader { proxy in
                List {
                    cardSection
                    todoSection
                    reportSection
                    Color.clear.frame(height: 20).reportRow()
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .scrollDisabled(VoiceBar.shared.recording)          // 487：按住话筒往上滑是取消，别让列表跟着走
                .environment(\.defaultMinListRowHeight, 1)
                .animation(.easeOut(duration: 0.25), value: todos.map(\.id))
                .onAppear { focus(proxy) }
                .onChange(of: app.reportFocus) { _, _ in focus(proxy) }
            }
        }
        .background(DeskBackground().ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { sunkCards = Set(desk.book.open.map(\.card).filter { ReplyDesk.shared.cardReplied($0) }) }
        .onDisappear { VoiceBar.shared.abandon() }
    }

    /// 从 yiye://todo 进来的：滚到「等你动手」
    private func focus(_ proxy: ScrollViewProxy) {
        guard let id = app.reportFocus else { return }
        DispatchQueue.main.async {
            proxy.scrollTo(id, anchor: .top)
            app.reportFocus = nil
        }
    }

    // ---------------------------------------------------------------- 等你拍板
    @ViewBuilder private var cardSection: some View {
        let open = desk.book.open
        let pending = desk.book.pending
        let done = desk.book.answered.filter(\.delivered)
        head(t.t("report.decide")).id("card")
        if open.isEmpty && pending.isEmpty { empty(t.t("report.decide.none")) }
        // 487：回过话的沉到这一组没答的最下面。下回进这一页才挪：刚发完就跳走，到没到就看不见了
        ForEach(open.filter { !sunkCards.contains($0.card) } + open.filter { sunkCards.contains($0.card) }) { e in
            DecisionCard(entry: e).reportRow()
        }
        ForEach(pending) { e in AnsweredCard(entry: e).reportRow() }
        if !done.isEmpty {
            fold(t.f("report.answered", done.count), open: $showAnswered)
            if showAnswered { ForEach(done) { e in AnsweredCard(entry: e).reportRow() } }
        }
    }

    // ---------------------------------------------------------------- 等你动手
    @ViewBuilder private var todoSection: some View {
        head(t.t("report.do")).id("todo")
        if todos.isEmpty { empty(t.t("report.do.none")) }
        ForEach(sunk(todos)) { n in
            row(n, at: n.createdAt, dot: false)
                .deletableRow(n.id, insets: ReportRow.insets, title: t.t("trash.swipe"), trash: { throwAway(n.id) })   // 照旧寄 todo-done
        }
    }

    // ---------------------------------------------------------------- 只是汇报
    @ViewBuilder private var reportSection: some View {
        let now = Date()
        let all = reports
        let replied = all.filter { ReplyDesk.shared.replied($0.id) }        // 461：回过的沉底（「更早的」那一折上面）
        let rest = all.filter { !ReplyDesk.shared.replied($0.id) }
        let recent = rest.filter { !ReportRule.isOlder(desk.date(of: $0), now: now) }
        let older = rest.filter { ReportRule.isOlder(desk.date(of: $0), now: now) }
        head(t.t("report.read")).id("report")
        if all.isEmpty { empty(t.t("report.read.none")) }
        ForEach(recent + replied) { n in reportLine(n) }
        if !older.isEmpty {
            fold(t.f("report.older", older.count), open: $showOlder)
            if showOlder { ForEach(older) { n in reportLine(n) } }
        }
    }

    /// 461：回过的挪到这一组最下面
    private func sunk(_ list: [Note]) -> [Note] {
        list.filter { !ReplyDesk.shared.replied($0.id) } + list.filter { ReplyDesk.shared.replied($0.id) }
    }

    /// 一条汇报：右划扔（458，跟便签一样进废纸篓、底下撤销）
    private func reportLine(_ n: Note) -> some View {
        row(n, at: desk.date(of: n), dot: desk.isUnread(n))
            .deletableRow(n.id, insets: ReportRow.insets, title: t.t("trash.swipe"), trash: { throwAway(n.id) })
    }

    private func throwAway(_ id: UUID) {
        if let n = app.note(id) { app.delete(n) }
    }

    // ---------------------------------------------------------------- 零件
    private func head(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color(Ink.text2))
            .padding(.leading, 4)
            .padding(.top, 16)
            .accessibilityAddTraits(.isHeader)
            .reportRow()
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.system(size: 14)).foregroundStyle(Color(Ink.text3)).padding(.leading, 4).reportRow()
    }

    private func fold(_ text: String, open: Binding<Bool>) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { open.wrappedValue.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: open.wrappedValue ? "chevron.down" : "chevron.right").font(.system(size: 11, weight: .bold))
                Text(text).font(.system(size: 14))
            }
            .foregroundStyle(Color(Ink.text2))
            .padding(.leading, 4)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .reportRow()
    }

    /// 一条便签：标题、发出的日期时间；没看过的带一个冷色小点
    private func row(_ n: Note, at: Date, dot: Bool) -> some View {
        Button {
            app.path.append(.editor(n.id))
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(dot ? Color(Ink.cool) : .clear).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 4) {
                    Text(n.title.isEmpty ? t.t("note.untitled") : n.title)
                        .font(.system(size: 16, weight: dot ? .semibold : .regular))
                        .foregroundStyle(Color(Ink.text))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(ReportRule.stamp(at))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(Color(Ink.text3))
                    if let line = ReplyDesk.shared.line(n, t) {                    // 461：大管家回的那句
                        Text(line)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(Ink.text3))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                if let e = ReplyDesk.shared.old(n.id) {                            // 461 那条老路到没到
                    StateDot(done: e.delivered,
                             label: e.delivered ? t.f("reply.got", ReplyDesk.clock(e.gotAt)) : t.t("reply.pending"),
                             line: { e.delivered ? t.f("reply.butlerGot", ReplyDesk.clock(e.gotAt)) : t.t("reply.pending") },
                             again: { ReplyDesk.shared.resend(e.rid) })
                }
                if ReplyDesk.shared.replied(n.id) { RepliedTag() }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ReportCardBack())
        .accessibilityValue(dot ? "unread" : "")
    }
}

/// 「已回」小标
private struct RepliedTag: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Text(app.lang.t("reply.tag"))
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color(Ink.cool))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(Capsule().strokeBorder(Color(Ink.cool).opacity(0.5), lineWidth: 1))
    }
}

/// 458：汇报页是 List：一行的边距照以前 LazyVStack（行距 8、左右 12），透明底、没分隔线
enum ReportRow {
    static let insets = EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
}

private extension View {
    func reportRow() -> some View {
        listRowInsets(ReportRow.insets)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// 一张没答的卡：标题、背景、选项按钮
private struct DecisionCard: View {
    let entry: CardEntry
    @Environment(AppModel.self) private var app
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(Ink.text))
            if !entry.text.isEmpty {
                Text(entry.text).font(.system(size: 14)).foregroundStyle(Color(Ink.text2))
            }
            HStack(spacing: 8) {
                Text(meta).font(.system(size: 12).monospacedDigit()).foregroundStyle(Color(Ink.text3))
                if ReplyDesk.shared.cardReplied(entry.card) { RepliedTag() }
            }
            ForEach(entry.options, id: \.key) { o in
                Button { CardDesk.shared.answer(entry.card, key: o.key) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(o.key) \(o.label)").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(Ink.cool))
                        if let n = o.note, !n.isEmpty {
                            Text(n).font(.system(size: 13)).foregroundStyle(Color(Ink.text2))
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(Ink.cool).opacity(0.12)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color(Ink.cool).opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("report.option.\(entry.card).\(o.key)")
            }
            // 487：都不合适就打一句、按住说一句
            ReplyThread(key: entry.card)
            TalkBar(text: ReplyDesk.shared.draft(entry.card), idle: app.lang.t("reply.cardHint"), typing: $typing,
                    owner: entry.card, inputID: "card.input", sendID: "card.send",
                    send: { ReplyDesk.shared.sendDraft(entry.card) { ReplyDesk.shared.say(card: entry, text: $0) } },
                    clip: { ReplyDesk.shared.say(card: entry, voice: $0) })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .modifier(ReportCardBack())
    }

    private var meta: String {
        let at = entry.at.flatMap { ISOTime.date($0) }.map { ReportRule.stamp($0) } ?? ""
        return [at, entry.from].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// 答过的卡收成一行
private struct AnsweredCard: View {
    let entry: CardEntry
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.title).font(.system(size: 14)).foregroundStyle(Color(Ink.text2)).lineLimit(1)
            if !entry.picked.isEmpty {
                Text(app.lang.f("report.picked", entry.picked, entry.pickedLabel))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(Ink.text))
            }
            if ReplyDesk.shared.cardReplied(entry.card) {          // 487：他回的那句（语音条能放）和大管家回的那句
                Text(app.lang.t("reply.youSaid")).font(.system(size: 13)).foregroundStyle(Color(Ink.text2))
                ReplyThread(key: entry.card)
            }
            HStack(spacing: 4) {
                if let at = entry.at.flatMap({ ISOTime.date($0) }) {
                    Text(ReportRule.stamp(at))
                }
                if !entry.picked.isEmpty {
                    let got = ReplyDesk.clock(entry.gotAt)
                    StateDot(done: entry.delivered,
                             label: entry.delivered ? app.lang.f("reply.got", got) : app.lang.t("report.pending"),
                             line: { entry.delivered ? app.lang.f("reply.butlerGot", got) : app.lang.f("reply.resent", ReplyDesk.clock(entry.pickedAt)) },
                             again: { CardDesk.shared.resend(entry.card) })
                }
            }
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(Color(Ink.text3))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .modifier(ReportCardBack())
    }
}

/// 纸片底
private struct ReportCardBack: ViewModifier {
    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(Ink.paper))
                .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
        )
    }
}
