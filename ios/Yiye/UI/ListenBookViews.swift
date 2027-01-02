import SwiftUI
import UIKit
import YiyeKit

// 508：听力的「书」两屏。书架：一本一行；点开一本：整页只有这一本，照章、段从前往后。
// 接线在 ListenViews 的 PlaylistScreen（顶栏、播放条、原文页、撤销条都是它的）；规则在 YiyeKit 的 ListenBooks，队在 Store/ListenBooksDesk。
// 删（右划、长按批量选、划选）全是 DeletableList 那一套；星、纸片底、等配音那行是听力原来的零件。颜色只用冷色（Ink.cool）。
// 520：一本书那页每一章能折起来，一打开只摊开停着的那章；规则在 YiyeKit 的 ListenFold，开合的状态在 BookPage 开头那几行。

// ---------------------------------------------------------------- 书架
struct BookShelfPage: View {
    let books: [ListenBook<UUID>]
    let byID: [UUID: Note]
    let open: (String) -> Void
    let trash: ([UUID]) -> Void
    @Environment(AppModel.self) private var app
    private var player: AudioPlayback { AudioPlayback.shared }

    var body: some View {
        let names = BookName.shorts(books.map(\.title))
        let on = player.playlist ? player.track?.day : nil
        let playing = player.playing
        List {
            ForEach(Array(books.enumerated()), id: \.element.id) { i, b in
                row(b, names[i], on: on == b.key, playing: playing)
                    .deletableRow(nil, insets: EdgeInsets(top: i == 0 ? 10 : 4, leading: 12, bottom: 4, trailing: 12), title: app.lang.t("trash.swipe"), trash: { trash(b.ids) })
            }
            BookPage.tail(8)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .animation(.easeOut(duration: 0.25), value: books.map(\.id))
    }

    private func row(_ b: ListenBook<UUID>, _ name: String, on: Bool, playing: Bool) -> some View {
        let shown = name.isEmpty ? app.lang.t("note.untitled") : name
        let here = app.resumePart(b)
        let tracks = app.bookTracks(b, byID)
        return HStack(spacing: 0) {
            Button { open(b.id) } label: {
                VStack(alignment: .leading, spacing: 12) {
                    Text(shown)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(Ink.text))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    PartStrip(chapters: b.chapters.map { $0.parts.map { PartStrip.Mark(heard: $0.heard != nil, here: $0.id == here) } })
                }
                .padding(.leading, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("shelf.open.\(shown)")
            .accessibilityLabel(BookName.clean(b.title))
            .accessibilityValue("\(b.parts.filter { $0.heard != nil }.count) / \(b.parts.count)")

            Button { app.playBook(b, tracks) } label: {
                Image(systemName: on && playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(on ? Color.white : Color(Ink.cool))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Color(Ink.cool).opacity(on ? 1 : 0.14)))
                    .padding(.horizontal, 14)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(tracks.isEmpty)
            .opacity(tracks.isEmpty ? 0.35 : 1)
            .accessibilityIdentifier("shelf.play.\(shown)")
            .accessibilityLabel(app.lang.t(on && playing ? "voice.pause" : "voice.play"))
            .accessibilityValue(on && playing ? "playing" : "")
        }
        .background(PlaylistCard.sheet)
    }
}

/// 听到哪：一段一小截，章和章之间空宽一点。听过的冷色，没听的灰；一个亮点停在上次那段的头上，像进度条的滑块。不写字。
/// 书架上画整本，折着的章名右边画那一章（520）
private struct PartStrip: View {
    struct Mark: Equatable { var heard: Bool; var here: Bool }
    let chapters: [[Mark]]
    /// 听过的、没听的那几截多浓：直接画在桌面上（比纸片深）的要浓一点才看得见
    var done: Double = 0.55
    var rest: Double = 0.3

    var body: some View {
        ZStack {
            Ticks(chapters: chapters, want: .heard).fill(Color(Ink.cool).opacity(done))
            Ticks(chapters: chapters, want: .rest).fill(Color(Ink.text3).opacity(rest))
            Ticks(chapters: chapters, want: .knob).fill(Color(Ink.cool))
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    /// 922：以前是 Canvas，头一回画要在主线程上现编译显卡程序（模拟器里量到 0.7 秒）；普通图形不用
    private struct Ticks: Shape {
        enum Want { case heard, rest, knob }
        let chapters: [[Mark]]
        let want: Want

        func path(in rect: CGRect) -> Path {
            var p = Path()
            let n = chapters.reduce(0) { $0 + $1.count }
            guard n > 0 else { return p }
            let gap: CGFloat = n > 40 ? 1 : 2, wide: CGFloat = n > 40 ? 4 : 7
            let blanks = CGFloat(n - chapters.count) * gap + CGFloat(chapters.count - 1) * wide
            let w = max(1, (rect.width - blanks) / CGFloat(n))
            var x: CGFloat = 0
            var knob: CGFloat?
            for c in chapters {
                for m in c {
                    if want != .knob, m.heard == (want == .heard) {
                        p.addRoundedRect(in: CGRect(x: x, y: (rect.height - 4) / 2, width: w, height: 4),
                                         cornerSize: CGSize(width: min(4, w) / 2, height: min(4, w) / 2))
                    }
                    if m.here { knob = x }
                    x += w + gap
                }
                x += wide - gap
            }
            if want == .knob, let knob {
                p.addEllipse(in: CGRect(x: min(knob, rect.width - 10), y: (rect.height - 10) / 2, width: 10, height: 10))
            }
            return p
        }
    }
}

// ---------------------------------------------------------------- 一本书
struct BookPage: View {
    let book: ListenBook<UUID>
    let byID: [UUID: Note]
    let tracks: [Track]
    let pick: DeletePick
    let openText: (Track) -> Void
    let trash: ([UUID]) -> Void
    @Environment(AppModel.self) private var app
    @State private var keep = ListKeep()
    // 520：开着哪几章、记不记，就这几行。nil = 他还没点过：只摊开停着的那章。只活在这一页里（换一本、回书架、关听力都从头来）
    @State private var opened: Set<Int>?
    /// 上回放着（还没放过就是停着）的是哪章：换到另一章才自己摊开
    @State private var lastChapter: Int?
    private var player: AudioPlayback { AudioPlayback.shared }
    private var t: Lang { app.lang }

    /// 跟新闻那一栏的行一样的边距
    static let rowInsets = EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)

    /// 列表最底下垫一块
    static func tail(_ height: CGFloat) -> some View {
        Color.clear.frame(height: height)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    var body: some View {
        // List 的格子自己读 @Observable 不一定跟着刷新，都在这里读好
        let _ = (pick.selecting, pick.selected, app.shelf.version, player.measured)
        let groups = BookRenumber.groupStarts(book.chapters.map(\.group))
        let on = player.playlist ? player.track?.note : nil
        let playing = player.playing
        let here = app.resumePart(book)
        let ids = book.ids
        let open = opened ?? ListenFold.initial(book, resume: here)          // 520：头一帧就要对，不许先全摊开再收
        let playingChapter = ListenFold.chapter(of: on, in: book)
        let shrinking = keep.changed(rows: ListenFold.rows(book, open: open))
        let byNote = Dictionary(tracks.map { ($0.note, $0) }, uniquingKeysWith: { a, _ in a })
        ScrollViewReader { proxy in
            List {
                ForEach(Array(book.chapters.enumerated()), id: \.element.number) { i, ch in
                    header(ch, first: i == 0, group: groups[i] ? ch.group : nil, open: open.contains(ch.number), here: here)
                    ForEach(open.contains(ch.number) ? ch.parts : [], id: \.id) { p in
                        if let n = byID[p.id] {
                            Group {
                                if let tr = byNote[p.id] {
                                    row(p, tr, on: on == p.id, playing: playing, here: here == p.id)
                                } else {
                                    WaitingRow(note: n, title: name(p), full: t.bookBar(p.tag), openText: openText)
                                }
                            }
                            .background(ListKeep.Finder(keep: keep))
                            .deletableRow(p.id, pick: pick, order: { [keep] in keep.visible }, insets: Self.rowInsets, title: t.t("trash.swipe"), trash: { trash([p.id]) })
                            .id(p.id)
                        }
                    }
                }
                Self.tail(pick.selecting ? 90 : 8)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
            .animation(shrinking ? .easeOut(duration: 0.25) : nil, value: ids)      // 扔掉的那行收起；来了新的直接在位置上，不推来推去
            .overlay(alignment: .bottom) {
                if pick.selecting { DeleteBatchBar(pick: pick, trash: trash) }
            }
            .onChange(of: playingChapter) { _, now in                          // 520：放到另一章（接着放、下一篇），那章自己摊开
                let next = ListenFold.follow(open: opened ?? open, last: lastChapter, playing: now)
                lastChapter = next.last
                opened = next.open
            }
            .onAppear {
                if opened == nil {
                    opened = open
                    lastChapter = playingChapter ?? ListenFold.chapter(of: here, in: book)
                }
                guard let here else { return }
                DispatchQueue.main.async { proxy.scrollTo(here, anchor: .center) }
            }
        }
    }

    private func name(_ p: BookPart<UUID>) -> String { t.f("book.spot.part", p.tag.part) }

    /// 章名那一行（只写这一回）：整行是开合的开关；折着时右边有这一章听到哪。往右划整章扔，折着也能划
    private func header(_ ch: ListenChapter<UUID>, first: Bool, group: String?, open: Bool, here: UUID?) -> some View {
        var title = BookName.chapter(ch.heading, book: book.title)
        if title.isEmpty && ch.cut >= 2 && ch.no.isEmpty { title = ch.heading }
        let heard = ch.parts.allSatisfy { $0.heard != nil }
        return VStack(alignment: .leading, spacing: 0) {
            if let group {                                              // 510：哪一部，只在这一部的头一章上面写一回；不算能点的地方
                PartHeader(text: group).lineLimit(2).padding(.top, first ? 6 : 14)
            }
            Button {
                toggle(ch)
            } label: {
                HStack(spacing: 10) {
                    Text(t.chapterHeading(no: ch.no, n: ch.number, title: title, cut: ch.cut))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(heard ? Ink.text2 : Ink.text))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !open {
                        if ch.parts.contains(where: \.fresh) {
                            Circle().fill(Color(Ink.cool)).frame(width: 7, height: 7).accessibilityHidden(true)
                        }
                        PartStrip(chapters: [ch.parts.map { PartStrip.Mark(heard: $0.heard != nil, here: $0.id == here) }], done: 0.7, rest: 0.6)
                            .frame(width: min(96, CGFloat(ch.parts.count) * 15))
                            .transition(.opacity)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(Ink.text2))
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .animation(.easeOut(duration: 0.2), value: open)
                        .frame(width: 14)
                        .accessibilityHidden(true)
                }
                .padding(.leading, 4)
                .padding(.trailing, 8)
                .frame(minHeight: 44)
                .contentShape(Sideways(by: 12))                        // 左右留白那两条也能点
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("book.chapter.\(ch.number)")
            .accessibilityValue(open ? "open" : "closed")
            .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .deletableRow(nil, pick: pick, insets: EdgeInsets(top: first ? 4 : 0, leading: 12, bottom: 0, trailing: 12),
                      title: t.t("trash.swipe"), trash: { trash(ch.parts.map(\.id)) })
    }

    private func toggle(_ ch: ListenChapter<UUID>) {
        guard let now = opened else { return }
        keep.byHand()
        if now.contains(ch.number) { keep.folding(Set(ch.parts.map(\.id))) } else { keep.unfolding(ch.parts.count) }
        withAnimation(.easeOut(duration: 0.2)) { opened = ListenFold.toggle(ch.number, in: now) }
    }

    /// 只往左右撑开的点按范围（上下不撑：上面是「哪一部」那行，不算）
    private struct Sideways: Shape {
        let by: CGFloat
        func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: -by, dy: 0)) }
    }

    @ViewBuilder private func row(_ p: BookPart<UUID>, _ tr: Track, on: Bool, playing: Bool, here: Bool) -> some View {
        let dim: Double = p.heard != nil && !on ? 0.55 : 1          // 听完的淡一点，不加字
        if p.heard != nil, !on, let v = app.shelf.voice(for: tr) {
            VStack(alignment: .leading, spacing: 0) {
                line(p, tr, on: on, playing: playing, here: here).opacity(dim)
                VoiceStars(voice: v, note: tr.note, tag: "row", small: true, tint: Ink.cool)
                    .padding(.leading, 40)
            }
            .modifier(PlaylistCard())
        } else {
            line(p, tr, on: on, playing: playing, here: here)
                .modifier(PlaylistCard())
                .opacity(dim)
        }
    }

    private func line(_ p: BookPart<UUID>, _ tr: Track, on: Bool, playing: Bool, here: Bool) -> some View {
        let total = player.length(tr.path, store: app.attachments)
        return HStack(spacing: 10) {
            Button {
                if pick.tapEaten { return }                              // 长按选段的尾巴，不算点（不然松手就开始放）
                if on { player.playing ? player.pause() : player.resume() }
                else if let i = tracks.firstIndex(where: { $0.note == tr.note }) { player.play(tracks, from: i, store: app.attachments) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: on && playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(on ? Color.white : Color(Ink.cool))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color(Ink.cool).opacity(on ? 1 : 0.14)))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            if p.fresh {
                                Circle().fill(Color(Ink.cool)).frame(width: 7, height: 7).accessibilityHidden(true)
                            }
                            Text(name(p))
                                .font(.system(size: 16, weight: on || here ? .semibold : .regular))
                                .foregroundStyle(Color(Ink.text))
                                .lineLimit(1)
                        }
                        if on {
                            PassLine(total: total)
                                .font(.system(size: 13).monospacedDigit())
                                .foregroundStyle(Color(Ink.cool))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if !on {
                        Text(total > 0 ? VoiceText.clock(total) : " ")
                            .font(.system(size: 13).monospacedDigit())
                            .foregroundStyle(Color(Ink.text3))
                    }
                    if app.shelf.voice(for: tr)?.isLocal == true {       // 510：本机嗓子配的；Gemini 配的什么都不写
                        Text(t.t("listen.local"))
                            .font(.system(size: 12))
                            .foregroundStyle(Color(Ink.text3))
                            .accessibilityIdentifier("book.local.\(p.tag.chapter).\(p.tag.part)")
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("book.part.\(p.tag.chapter).\(p.tag.part)")
            .accessibilityValue(on ? "playing" : p.fresh ? "new" : p.heard != nil ? "heard" : "")

            Button { openText(tr) } label: { Text(t.t("listen.text")).font(.system(size: 15, weight: .medium)) }
                .buttonStyle(SmartButtonStyle())
                .accessibilityLabel(t.t("listen.showText"))
        }
    }
}

// ---------------------------------------------------------------- 上面插进来一段，他正看着的那行不动
/// List 底下的 UICollectionView 往上面插行，整页会往下掉一截。行一变（body 里先知道，格子还没换）就记住屏幕上头一行在哪，
/// 新的排好以后（contentSize 变了）把它摆回原处。他手指在划、或者过了半秒，就不管了
@MainActor final class ListKeep {
    /// 从上到下每一行是谁（章的小标题 = nil）
    private var rows: [UUID?] = []
    private var shrinking = false
    /// 520：下一回行变是他自己点章名开合的
    private var hand = false
    private weak var list: UICollectionView?
    private var watch: NSKeyValueObservation?
    private var anchor: (id: UUID, gap: CGFloat, until: Date)?

    /// 520：现在列表里看得见的段，从上到下（连选按它算；用到的时候现取，开合以后不会拿到旧的）
    var visible: [UUID] { ListenFold.order(rows) }

    /// 520：他点章名开合之前调：插进来的那几行不是「上面来了新的」，别去按住底下那章的段（会把刚点的章名顶出屏幕）
    func byHand() { hand = true; anchor = nil }

    /// 520：折起来之前调（ids = 那章的段）。底下剩的不够一屏时列表只能往下掉，刚点的章名跟着跑：先在最底下垫够
    func folding(_ ids: Set<UUID>) {
        guard let list, list.numberOfSections == 1, list.numberOfItems(inSection: 0) == rows.count + 1 else { return }
        let gone = rows.indices.filter { rows[$0].map(ids.contains) ?? false }
            .compactMap { list.layoutAttributesForItem(at: IndexPath(item: $0, section: 0))?.frame.height }
            .reduce(0, +)
        let safe = list.adjustedContentInset.bottom - list.contentInset.bottom
        let scrolled = list.contentOffset.y > 0.5 - list.adjustedContentInset.top
        let short = list.contentOffset.y + list.bounds.height - safe - (list.contentSize.height - gone)
        list.contentInset.bottom = scrolled ? max(0, short) : 0
    }

    /// 520：摊开之前调：垫着的那段按摊出来的段数往回收（一段最矮 58，宁可少收）
    func unfolding(_ parts: Int) {
        guard let list, list.contentInset.bottom > 0 else { return }
        list.contentInset.bottom = max(0, list.contentInset.bottom - CGFloat(parts) * 58)
    }

    /// body 里调：行变了没有。只少不多（扔了）= true，收起时要动画。520：行数没少的不算（折着来了一整章新的，还得按住）
    func changed(rows new: [UUID?]) -> Bool {
        guard new != rows else { return shrinking }
        let old = Set(rows.compactMap { $0 }), now = Set(new.compactMap { $0 })
        shrinking = new.count < rows.count && now.isSubset(of: old)
        rows = new
        anchor = shrinking || hand || old.isEmpty ? nil : top(among: now)
        hand = false
        return shrinking
    }

    /// 屏幕上头一行（换完以后还在的）离屏幕顶多远
    private func top(among ids: Set<UUID>) -> (id: UUID, gap: CGFloat, until: Date)? {
        guard let list, list.window != nil, !list.isTracking, !list.isDecelerating else { return nil }
        let y = list.contentOffset.y + list.adjustedContentInset.top
        let cells = list.visibleCells.filter { $0.frame.maxY > y }.sorted { $0.frame.minY < $1.frame.minY }
        for c in cells {
            if let id = RowTagView.find(in: c)?.rowID, ids.contains(id) { return (id, c.frame.minY - list.contentOffset.y, Date().addingTimeInterval(0.5)) }
        }
        return nil
    }

    fileprivate func found(_ cv: UICollectionView) {
        guard list !== cv else { return }
        list = cv
        watch = cv.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.settle() } }
    }

    private func settle() {
        guard let a = anchor, let list else { return }
        guard Date() < a.until, !list.isTracking, !list.isDragging else { anchor = nil; return }
        guard let i = rows.firstIndex(of: a.id), list.numberOfSections == 1, list.numberOfItems(inSection: 0) == rows.count + 1,
              let f = list.layoutAttributesForItem(at: IndexPath(item: i, section: 0))?.frame else { return }
        let top = -list.adjustedContentInset.top
        let bottom = max(top, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height)
        let y = min(max(f.minY - a.gap, top), bottom)
        if abs(y - list.contentOffset.y) > 0.5 { list.contentOffset.y = y }
    }

    /// 垫在行底下，顺着父视图找到列表
    struct Finder: UIViewRepresentable {
        let keep: ListKeep
        func makeUIView(context: Context) -> FinderView {
            let v = FinderView()
            v.isUserInteractionEnabled = false
            v.keep = keep
            return v
        }
        func updateUIView(_ v: FinderView, context: Context) { v.keep = keep; v.look() }
    }

    final class FinderView: UIView {
        weak var keep: ListKeep?
        override func didMoveToWindow() { super.didMoveToWindow(); look() }
        func look() {
            guard window != nil else { return }
            var v = superview
            while let s = v, !(s is UICollectionView) { v = s.superview }
            if let cv = v as? UICollectionView { keep?.found(cv) }
        }
    }
}
