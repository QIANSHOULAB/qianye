import SwiftData
import SwiftUI
import Translation
import UIKit
import YiyeKit

/// 听力：一张播放列表，跟音乐 app 一样一行一篇，默认只有声音。
/// 听力（kind == listen）只住这儿，便签那边一条都不出现（112）；这里收全：不管哪条路进来、有没有声音都列；听完满 7 天自己进废纸篓，听完的淡一点。
/// 大管家送来的每日简讯直接进（088，Song 11-23 15:05），Song 自己点小耳机放进来的也在。还没声音的也列着，写明在等大管家配音。
/// 按日期分组（088）：一天一个小标题，新的一天在上面，组里新的在上面（简讯 1→6）；放完一篇接下一篇，一天放完接着放前一天的。
/// 每篇放几遍（1/2/3/5/一直），放够了自动下一篇；想看字点那一行后面的「文」
/// 🔁 开着时每天的标题右边一个小圈（144）：亮 = 这天在循环里，可以亮好几天，第一个标题旁边「全部」一下全亮
/// 删（458）：跟便签一套（DeletableList）：一行右划扔、组标题右划整组扔、长按进批量选连选、选好一起扔。为这个列表是 List（底下才有 UICollectionView）
/// 508：「书」那一栏是两屏：书架、一本书（UI/ListenBookViews.swift），这里只留接线：顶栏、播放条、原文页、撤销条、挑哪一类
struct PlaylistScreen: View {
    let open: ListenOpen
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<Note> { $0.trashed == false }, sort: \Note.createdAt, order: .reverse)
    private var everything: [Note]
    @State private var textFor: Track?
    /// 382：原文页一打开就是全屏；他拉成半屏以后换篇还是半屏，关掉再开回到全屏
    @State private var textDetent: PresentationDetent = .large
    @State private var began = false
    /// 428：顶上挑的那一类（没挑过 = 照 `current` 算：从哪篇进来的、上次停在哪）、打开后要滚到的那一条
    @State private var picked: ListenCategory?
    @State private var scrollTo: UUID?
    /// 508：「书」那一栏点开的是哪本（nil = 书架；这本一段都不剩了也回书架）
    @State private var bookID: String?
    /// 458：批量选
    @State private var pick = DeletePick()
    /// 小耳机收全（112）：听力不管哪条路进来都在，加上 Song 自己点小耳机放进来的普通便签。条件放在代码里（查询里写太复杂，编译器吃不下）
    private var notes: [Note] { everything.filter { ListenRule.inPlaylist(kind: $0.kind, inListen: $0.inListen, trashed: $0.trashed) } }
    private var player: AudioPlayback { AudioPlayback.shared }
    private var t: Lang { app.lang }

    /// 一条属于哪一类（书 / 新闻）
    private func category(_ n: Note) -> ListenCategory { ListenCategory.of(bookTag: n.book) }
    private var today: String { ListenLoop.key(Date()) }

    /// 922：画一屏要用的，开头算一遍，底下全用这一份（以前每一样都是现算的：分天、日期标题画一屏要重算二十几遍，
    /// 他攒下几十篇以后，点开听力主线程要卡两秒）
    private struct Page {
        var notes: [Note] = []
        var byID: [UUID: Note] = [:]
        /// 428：现在看的是哪一类
        var current = ListenCategory.news
        /// 新闻：一天一组（笔记 createdAt，手机的时区）。新的在上面
        var sections: [ListenSection] = []
        /// 508：书架（一本一份，里面照章、段排）；没在看书就空着
        var books: [ListenBook<UUID>] = []

        /// 144：那几天的钥匙，从上到下
        var dayKeys: [String] { sections.map(\.key) }
        /// 新闻从上到下；能选的那些也是它（458 连选按它算）
        var order: [UUID] { sections.flatMap(\.ids) }
    }

    private func makePage() -> Page {
        var p = Page()
        p.notes = notes
        p.byID = Dictionary(p.notes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var news: [(id: UUID, at: Date)] = []
        var counts: [String: Int] = [:]                          // 428：每一类里有几条（决定打开时停在哪一类）
        for n in p.notes {
            let c = category(n)
            counts[c.id, default: 0] += 1
            if c == .news { news.append((id: n.id, at: n.createdAt)) }
        }
        // 428：从某一篇进来的（写字页的小耳机），停在那一篇的类
        let start = open.startNote.flatMap { p.byID[$0] }.map { category($0) }
        p.current = picked ?? ListenCategories.opening(start: start, saved: app.settings.listenCategory, counts: counts)
        p.sections = ListenDays.group(news)
            .map { ListenSection(key: ListenLoop.key($0.start), at: $0.start, title: dayTitle($0.start), ids: $0.ids) }
            .sorted { $0.at > $1.at }
        if p.current == .book { p.books = app.bookShelf(p.notes) }
        return p
    }

    /// 新闻里能放的（有录音的那些），照分组从上到下的顺序
    private func newsTracks(_ p: Page) -> [Track] { p.order.compactMap { id in p.byID[id].flatMap { n in app.track(n) } } }

    var body: some View {
        // 508：这一屏是哪些书、点开的是哪本、底下播放条没在放时从哪放（书架上 = 最前面那本）
        let page = makePage()
        let onBooks = page.current == .book
        let byID = page.byID
        let books = page.books
        let book = books.first { $0.id == bookID }
        let front = book ?? books.first
        let tracks = onBooks ? (front.map { app.bookTracks($0, byID) } ?? []) : newsTracks(page)
        let start = front.map { app.startIndex($0, tracks) }
        let bookName = book.map { BookName.short($0.title) }
        let _ = (pick.selecting, pick.selected, player.measured)        // 458：批量选一变整页重画，List 的格子才跟着刷新
        VStack(spacing: 0) {
            if pick.selecting {
                DeleteSelectBar(pick: pick) { book?.ids ?? page.order }
            } else if let bookName {
                SmartBar(centerInset: 92) {
                    Button { backToShelf() } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                            Text(t.t("listen.shelf"))
                        }
                    }
                    .buttonStyle(SmartButtonStyle())
                    .accessibilityIdentifier("listen.shelf")
                } center: {
                    BarTitle(text: bookName)
                } right: {
                    Button(t.t("listen.close")) { app.listening = nil }
                        .buttonStyle(SmartButtonStyle())
                }
            } else {
                SmartBar {
                    Button(t.t("listen.close")) { app.listening = nil }
                        .buttonStyle(SmartButtonStyle())
                } center: {
                    BarTitle(text: t.t("listen.title"))
                } right: {
                    EmptyView()
                }
            }

            // 446：这一页是盖满的，根上的撤销条被它挡住：这里再放一条（在播放条上面）
            VStack(spacing: 0) { listArea(tracks, page, book) }
            .frame(maxHeight: .infinity)
            .overlay(alignment: .bottom) { ToastView() }
            if !page.notes.isEmpty {
                PlayerBar(tracks: tracks, start: start, tint: onBooks ? Ink.cool : Ink.accent)
            }
        }
        .background(DeskBackground().ignoresSafeArea())
        // 381：用 isPresented 不用 item，换篇（textFor 换成另一篇）时 sheet 不闪、不重新弹，高度不变
        .sheet(isPresented: Binding(get: { textFor != nil }, set: { if !$0 { textFor = nil } }),
               onDismiss: { textDetent = .large }) {
            if let tr = textFor {
                TextSheet(track: tr, tracks: tracks, onSwitch: { textFor = $0 })
                    .id(tr.id)
                    .presentationDetents([.medium, .large], selection: $textDetent)
            }
        }
        .onAppear {
            begin()
            app.askRenumber()                   // 510
        }
        .onChange(of: tracks) { _, _ in app.refreshQueue() }      // 144：循环到一半来了新稿子，排进去（亮着的话）。508：排的是正在放的那本书 / 新闻，不是这一页
        .hangScreen("听力")
    }

    /// 列表那一块（空的时候是一句话）。单独成一块：body 再往里叠，编译器容易算不过来
    @ViewBuilder private func listArea(_ tracks: [Track], _ page: Page, _ book: ListenBook<UUID>?) -> some View {
        let byID = page.byID
        if page.notes.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "headphones").font(.system(size: 34)).foregroundStyle(Color(Ink.text3))
                Text(t.t("listen.empty"))
                    .font(.system(size: 16))
                    .foregroundStyle(Color(Ink.text2))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Spacer()
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else if let book {
            BookPage(book: book, byID: byID, tracks: tracks, pick: pick, openText: { textFor = $0 }, trash: trash)
                .id(book.id)
                .transition(.opacity)
        } else {
            // 428：新闻 / 书。点哪类只看哪类
            Segmented(items: ListenCategory.all.map { ($0, t.t($0.titleKey)) },
                      selection: Binding(get: { page.current }, set: { choose($0) }))
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .accessibilityIdentifier("listen.categories")
            if !page.books.isEmpty {
                BookShelfPage(books: page.books, byID: byID, open: openBook, trash: trash)
                    .transition(.opacity)
            } else if page.current == .book || page.sections.isEmpty {
                Spacer()
                Text(t.t(page.current.emptyKey))
                    .font(.system(size: 16))
                    .foregroundStyle(Color(Ink.text2))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    playlist(tracks, page)
                        .onAppear { scrollBack(proxy) }
                        .onChange(of: scrollTo) { _, _ in scrollBack(proxy) }
                }
            }
        }
    }

    /// 一行的边距：行和行之间 8 点、左右 12（446 以前 LazyVStack 的样子）
    private static let rowInsets = EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)

    /// 458：List（不是 ScrollView）：删法挂在它底下的 UICollectionView 上。卡片照旧：透明底、没分隔线、行距不变
    private func playlist(_ tracks: [Track], _ page: Page) -> some View {
        let keys = page.dayKeys, order = page.order
        let place = Dictionary(tracks.enumerated().map { ($0.element.note, $0.offset) }, uniquingKeysWith: { a, _ in a })
        return List {
            ForEach(page.sections, id: \.key) { day in
                header(day, first: day.key == keys.first, keys: keys)
                ForEach(day.ids, id: \.self) { id in
                    if let n = page.byID[id] {
                        Group {
                            if let i = place[id] {
                                row(i, tracks, n, keys: keys)
                            } else {
                                WaitingRow(note: n, title: title(n), full: title(n), openText: { textFor = $0 })
                            }
                        }
                        .deletableRow(n.id, pick: pick, order: { order }, insets: Self.rowInsets, title: t.t("trash.swipe"),
                                      trash: { trash([n.id]) })
                        .id(n.id)
                    }
                }
            }
            Color.clear.frame(height: pick.selecting ? 90 : 8)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .animation(.easeOut(duration: 0.25), value: order)     // 446：扔掉的那行收起
        .overlay(alignment: .bottom) {
            if pick.selecting { DeleteBatchBar(pick: pick, trash: trash) }
        }
    }

    /// 428：挑一类。正在放的不停（它的队还是原来那类的）；这类上次停的那条滚到眼前
    private func choose(_ c: ListenCategory) {
        guard c != makePage().current else { return }
        if pick.selecting { pick.end() }                         // 458：换一类，选的那些不带过去
        picked = c
        app.settings.listenCategory = c.id
        bookID = nil                                             // 508：点「书」先到书架
        pick.tint = c == .book ? Ink.cool : nil
        if c == .news { scrollTo = resumeNews() }
    }

    private func openBook(_ id: String) {
        pick.tint = Ink.cool
        withAnimation(.easeOut(duration: 0.18)) { bookID = id }
    }

    private func backToShelf() {
        if pick.selecting { pick.end() }
        withAnimation(.easeOut(duration: 0.18)) { bookID = nil }
    }

    /// 428：新闻上次停的那条（还在才算）
    private func resumeNews() -> UUID? {
        ListenCategories.resume(saved: app.settings.listenLast[ListenCategory.news.id], in: makePage().order.map(\.uuidString))
            .flatMap(UUID.init(uuidString:))
    }

    private func scrollBack(_ proxy: ScrollViewProxy) {
        guard let id = scrollTo else { return }
        DispatchQueue.main.async {
            proxy.scrollTo(id, anchor: .center)
            scrollTo = nil
        }
    }

    /// 446：右滑扔（一行或一整组）；458 起批量选一起扔也走这儿。走 app 的废纸篓那一套（底下 5 秒撤销）；扔的是正在放的，接着放下一段
    private func trash(_ ids: [UUID]) {
        let gone = notes.filter { ids.contains($0.id) }
        guard !gone.isEmpty else { return }
        app.deleteMany(gone)
        player.drop(Set(gone.map(\.id)))                          // 508：先扔再换：换到下一段时队要重排，扔掉的不能又排回来
    }

    private func begin() {
        guard !began else { return }
        began = true
        player.repeatTarget = app.settings.listenRepeat
        player.rate = Float(app.settings.listenRate)
        let page = makePage()
        let first = open.book == nil ? page.current : ListenCategory.book       // 477：「去听」进来的停在「书」
        picked = first                                           // 428：这回停在哪一类定下来，记住
        app.settings.listenCategory = first.id
        if first == .news, open.startNote == nil { scrollTo = resumeNews() }
        // 508：直接进那本：「去听」指名的、从哪一段的小耳机进来的、上次听的那本；都没有就停在书架
        let books = first == .book ? app.bookShelf(page.notes) : []
        let startBook = open.startNote.flatMap { id in books.first { $0.ids.contains(id) } }
        if first == .book {
            pick.tint = Ink.cool
            bookID = ListenBooks.opening(asked: open.book, start: startBook?.id, books: books.map(\.id), places: app.settings.listenBooks)
        }
        let today = self.today
        app.changeLoop { $0.open(today: today) }               // 144：换了一天，回到只亮今天
        let tracks = startBook.map { app.bookTracks($0, page.byID) } ?? newsTracks(page)
        guard let id = open.startNote, let i = tracks.firstIndex(where: { $0.note == id }) else { return }
        // 从写字页进来的：直接放这篇
        if player.track?.note != id || !player.playlist {
            if startBook == nil {
                let keys = page.dayKeys, day = tracks[i].day
                app.changeLoop { $0.played(day: day, days: keys, today: today) }
            }
            player.play(tracks, from: i, store: app.attachments)
        }
        if open.showText { textFor = tracks[i] }
    }

    @ViewBuilder private func row(_ i: Int, _ tracks: [Track], _ n: Note, keys: [String]) -> some View {
        let tr = tracks[i]
        let heard = n.heardAt != nil
        let on = player.playlist && player.track?.note == tr.note
        let dim: Double = heard && !on ? 0.55 : 1          // 听完的淡一点，不加字
        // 225：听完了就能打：听完的那几行下面摆五颗小星星（正在放的那条看播放条）
        if heard && !on, let v = app.shelf.voice(for: tr) {
            VStack(alignment: .leading, spacing: 0) {
                rowLine(i, tracks, keys: keys).opacity(dim)
                VoiceStars(voice: v, note: tr.note, tag: "row", small: true)
                    .padding(.leading, 40)
            }
            .modifier(PlaylistCard())
        } else {
            rowLine(i, tracks, keys: keys)
                .modifier(PlaylistCard())
                .opacity(dim)
        }
    }

    private func rowLine(_ i: Int, _ tracks: [Track], keys: [String]) -> some View {
        let tr = tracks[i]
        let on = player.playlist && player.track?.note == tr.note
        let total = player.length(tr.path, store: app.attachments)
        return HStack(spacing: 10) {
            Button {
                if on { player.playing ? player.pause() : player.resume() }
                else {
                    let today = self.today
                    app.changeLoop { $0.played(day: tr.day, days: keys, today: today) }   // 144：点了没亮那天的一篇：循环换成只亮那天
                    player.play(tracks, from: i, store: app.attachments)
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: on && player.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(on ? Color.white : Color(Ink.accent))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(on ? Color(Ink.accent) : Color(Ink.accent).opacity(0.12)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr.title)
                            .font(.system(size: 16, weight: on ? .semibold : .regular))
                            .foregroundStyle(Color(Ink.text))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if on {
                            PassLine(total: total)          // 354：进度自己读，不拖着整张列表一秒重画 20 回
                                .font(.system(size: 13).monospacedDigit())
                                .foregroundStyle(Color(Ink.accent))
                        } else {
                            Text(total > 0 ? VoiceText.clock(total) : " ")
                                .font(.system(size: 13).monospacedDigit())
                                .foregroundStyle(Color(Ink.text3))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("listen.row.\(tr.title)")
            .accessibilityValue(on ? "playing" : "")

            textButton(tr)
        }
    }

    private func title(_ n: Note) -> String { n.title.isEmpty ? t.t("note.untitled") : n.title }

    private func textButton(_ tr: Track) -> some View {
        Button { textFor = tr } label: { Text(t.t("listen.text")).font(.system(size: 15, weight: .medium)) }
            .buttonStyle(SmartButtonStyle())
            .accessibilityLabel(t.t("listen.showText"))
    }

    /// 一天的小标题；🔁 开着时右边一个小圈（亮 = 这天在循环里），第一个标题旁边还有「全部」（144）
    private func header(_ day: ListenSection, first: Bool, keys: [String]) -> some View {
        let key = day.key
        let loop = app.settings.listenLoop
        let lit = loop.shown(keys).contains(key)
        let title = day.title
        let today = self.today
        return HStack(alignment: .center, spacing: 2) {
            DayHeader(text: title, top: 0)
            Spacer(minLength: 8)
            if loop.on {
                if first {
                    let all = loop.allLit(keys)
                    Button(t.t("listen.loopEvery")) { app.changeLoop { $0.lightAll(today: today) } }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(all ? Color(Ink.text3) : Color(Ink.accent))
                        .buttonStyle(.plain)
                        .disabled(all)
                        .padding(.horizontal, 8)
                        .accessibilityIdentifier("listen.loopEvery")
                }
                Button { app.changeLoop { $0.toggle(key, days: keys, today: today) } } label: {
                    Image(systemName: lit ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 19))
                        .foregroundStyle(lit ? Color(Ink.accent) : Color(Ink.text3))
                        .frame(width: 36, height: 22)
                        .contentShape(Rectangle().inset(by: -11))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .accessibilityLabel(t.f("listen.loopDay", title))
                .accessibilityIdentifier("listen.loop.\(key)")
                .accessibilityValue(lit ? "on" : "off")
                .accessibilityAddTraits(lit ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
        // 446：整组一起扔；458 起同一套右划。组标题不进批量选（id nil）。上面多空 12 点，跟上一组隔开
        .deletableRow(nil, pick: pick, insets: EdgeInsets(top: first ? 12 : 16, leading: 12, bottom: 4, trailing: 12),
                      title: t.t("trash.swipe"), trash: { trash(day.ids) })
    }

    /// 组的小标题：今天、昨天，再早的写日期加星期（不是今年的带年份）
    private func dayTitle(_ start: Date) -> String {
        switch ListenDays.label(start) {
        case .today: return t.t("listen.today")
        case .yesterday: return t.t("time.yesterday")
        case .date(let d, let withYear):
            let f = DateFormatter()
            f.locale = t.locale
            f.setLocalizedDateFormatFromTemplate(withYear ? (t.isZh ? "yMMMdEEE" : "EEEMMMdy") : (t.isZh ? "MMMdEEE" : "EEEMMMd"))
            return f.string(from: d)
        }
    }

}

/// 还没声音的一行：在等大管家配音（几点交的、大管家在不在），或者点一下让手机先念（新闻、书两边都用）
struct WaitingRow: View {
    let note: Note
    let title: String
    /// 原文页顶上的名字
    let full: String
    let openText: (Track) -> Void
    @Environment(AppModel.self) private var app
    private var t: Lang { app.lang }

    var body: some View {
        let n = note
        let waiting = n.dubRequest != nil
        let here = app.butler.presence.isHere
        let sub: String
        if waiting {
            sub = here ? t.f("listen.waitDub", n.dubSentAt.map { When.short($0, t) } ?? "") : t.t("listen.waitDubAway")
        } else {
            sub = t.t("listen.noAudio")
        }
        return HStack(spacing: 10) {
            Button {
                if !waiting { app.speak(n) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: waiting ? "hourglass" : "speaker.wave.2")
                        .font(.system(size: 14))
                        .foregroundStyle(Color(Ink.text2))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color(Ink.text3).opacity(0.14)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 16))
                            .foregroundStyle(Color(Ink.text2))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(sub)
                            .font(.system(size: 13))
                            .foregroundStyle(waiting && !here ? Color(Ink.danger) : Color(Ink.text3))
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // 没在等配音、也没有声音：挂「重配」，走现有的 requestDub（112：不许有哪条听力两边都看不到）
            if !waiting {
                Button(t.t("listen.redub")) { app.dub(n) }
                    .buttonStyle(SmartButtonStyle())
            }
            Button { openText(Track(note: n.id, path: "", title: full, marks: [])) } label: { Text(t.t("listen.text")).font(.system(size: 15, weight: .medium)) }
                .buttonStyle(SmartButtonStyle())
                .accessibilityLabel(t.t("listen.showText"))
        }
        .modifier(PlaylistCard())
    }
}

/// 听力列表（新闻）的一组：一天
private struct ListenSection {
    var key: String
    var at: Date
    var title: String
    var ids: [UUID]
}

/// 354：列表里正在放的那行的「0:12 / 0:45 · 第 1 遍 / 3」。读进度的只有它，一秒刷 20 回只重画这一行字
struct PassLine: View {
    let total: TimeInterval
    @Environment(AppModel.self) private var app
    private var player: AudioPlayback { AudioPlayback.shared }

    var body: some View {
        let n = player.passes + 1
        let of = player.repeatTarget == 0 ? "∞" : "\(player.repeatTarget)"
        Text("\(VoiceText.clock(player.position)) / \(VoiceText.clock(total))  ·  " + app.lang.f("listen.pass", n) + " / \(of)")
    }
}

/// 一天的小标题：13 号字、灰，跟 iOS 设置的分组标题一个意思（不全大写）
struct DayHeader: View {
    let text: String
    var top: CGFloat = 16
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color(Ink.text2))
            .padding(.leading, 4)
            .padding(.top, top)
            .padding(.bottom, 0)
            .accessibilityAddTraits(.isHeader)
    }
}

/// 510：书里「哪一部」那行更小的灰字
struct PartHeader: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color(Ink.text3))
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// 播放列表一行的纸片底
struct PlaylistCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.vertical, 8)
            .background(Self.sheet)
    }

    /// 只要那张纸（书架的行自己留白）
    static var sheet: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color(Ink.paper))
            .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
    }
}

/// 354：播放条上的「0:12 ▬▬▬ 0:45」：读进度的只有它
private struct PlayerProgress: View {
    let path: String
    var tint: UIColor = Ink.accent
    @Environment(AppModel.self) private var app
    private var player: AudioPlayback { AudioPlayback.shared }

    var body: some View {
        HStack(spacing: 8) {
            Text(VoiceText.clock(player.position)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Color(Ink.text3))
                .accessibilityIdentifier("listen.position")
            ProgressLine(position: player.position, total: player.duration, tint: tint) { f in
                player.seek(path, to: f, store: app.attachments)
            }
            .frame(height: 28)
            Text(VoiceText.clock(player.duration)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Color(Ink.text3))
                .accessibilityIdentifier("listen.duration")
        }
    }
}

/// 底下的播放条：上一篇、放/停、下一篇，进度，每篇几遍、倍速
struct PlayerBar: View {
    let tracks: [Track]
    /// 508：什么都没在放时大播放钮从哪篇开始（书：上次停的那段）；nil = 照 🔁 亮着的
    var start: Int?
    /// 508：书那两屏全用冷色；新闻照整体配色
    var tint: UIColor = Ink.accent
    @Environment(AppModel.self) private var app
    private var player: AudioPlayback { AudioPlayback.shared }
    private var t: Lang { app.lang }

    /// 144：🔁 开着时大播放钮从亮着的第一篇开始
    private var firstLit: Int {
        let loop = app.settings.listenLoop
        guard loop.on else { return 0 }
        let lit = loop.shown(ListenLoop.ordered(tracks.map(\.day)))
        return tracks.firstIndex { lit.contains($0.day) } ?? 0
    }

    var body: some View {
        @Bindable var settings = app.settings
        VStack(spacing: 10) {
            if let tr = player.playlist ? player.track : nil {
                Text(tr.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(Ink.text)).lineLimit(1)
                if let v = app.shelf.voice(for: tr) {            // 225：谁配的、打几星
                    VoiceStars(voice: v, note: tr.note, tag: "bar", tint: tint)
                }
                PlayerProgress(path: tr.path, tint: tint)               // 354：进度条自己读进度，不拖着整个播放条一秒重画 20 回
            }
            HStack(spacing: 28) {
                Button { player.previousTrack() } label: { Image(systemName: "backward.end.fill").font(.system(size: 20)).hit44() }
                    .accessibilityLabel(t.t("listen.prev"))
                Button {
                    if player.playlist, player.track != nil { player.playing ? player.pause() : player.resume() }
                    else if !tracks.isEmpty {
                        player.play(tracks, from: start ?? firstLit, store: app.attachments)
                    }
                } label: {
                    Image(systemName: player.playlist && player.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Color(tint)))
                }
                .accessibilityLabel(player.playing ? t.t("voice.pause") : t.t("voice.play"))
                .accessibilityIdentifier("listen.bigPlay")
                Button { player.nextTrack() } label: { Image(systemName: "forward.end.fill").font(.system(size: 20)).hit44() }
                    .accessibilityLabel(t.t("listen.next"))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color(Ink.text2))
            HStack(spacing: 8) {
                Segmented(items: [(1, t.t("listen.times1")), (2, t.t("listen.times2")), (3, t.t("listen.times3")), (5, t.t("listen.times5")), (0, t.t("listen.always"))],
                          selection: Binding(get: { settings.listenRepeat }, set: { settings.listenRepeat = $0; player.repeatTarget = $0 }))
                // 🔁 总开关（112 整串循环；144 开着时每天的标题上挑哪几天）。一个图标，开着高亮，不加字
                Button {
                    app.changeLoop { $0.on.toggle() }
                } label: {
                    Image(systemName: "repeat")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(settings.listenLoopAll ? Color.white : Color(Ink.text2))
                        .frame(width: 44, height: 40)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(settings.listenLoopAll ? Color(tint) : Color(Ink.text3).opacity(0.14)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.t("listen.loopAll"))
                .accessibilityAddTraits(settings.listenLoopAll ? .isSelected : [])
            }
            Segmented(items: [(0.75, "0.75×"), (1.0, "1×"), (1.25, "1.25×")],
                      selection: Binding(get: { settings.listenRate }, set: { settings.listenRate = $0; player.rate = Float($0) }))
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(Ink.barTop), Color(Ink.barBottom)], startPoint: .top, endPoint: .bottom)
                Rectangle().fill(Color(Ink.barLine)).frame(height: 0.5)
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

/// 原文：一句一行，正在放的那句标亮。点一下选一个词、点两下选整句，弹小卡片给中文意思（222）；
/// 「从这句放」「单句循环」在卡片上和底下那排；「跟着放」开着时正在放的那句自己滚到中间
struct TextSheet: View {
    let track: Track
    let tracks: [Track]
    /// 381：播放器换到下一篇时，开着的正是刚才在放的那篇，就换成新的那篇
    var onSwitch: (Track) -> Void = { _ in }
    @Environment(AppModel.self) private var app
    private var player: AudioPlayback { AudioPlayback.shared }
    private var t: Lang { app.lang }
    /// 381：换篇时卡片开着，先欠着，卡片一关再换
    @State private var owed = false
    /// 437：简写资料这一段是哪个模型写的（「Sonnet 5.5」）；不是书、老稿子是空
    @State private var writtenBy = ""
    /// 441：……和哪个模型查过的（「Fable 5.2」）；没查是空
    @State private var checkedBy = ""

    /// 222：点中的词或整句（卡片开着）
    @State private var pick: TextPick?
    /// 卡片上刚点过的「难词」「已掌握」
    @State private var marked: WordMark?
    /// 手刚碰过文字：跟着放先停一会儿
    @State private var hold = FollowHold()
    /// 长按拖选着字的那一句
    @State private var selecting: Int?
    @State private var frames = RowFrames()
    @State private var translator = PhoneTranslator()

    private var mine: Bool { player.track?.note == track.note && player.current == track.path }
    private var lines: [String] {
        if !track.marks.isEmpty { return track.marks.map(\.s) }
        return Listen.sentences(app.note(track.note)?.markdown ?? "")
    }

    /// 能不能自己滚的几样条件，哪样一变就重新等一回
    private struct FollowKey: Equatable {
        var until: Date?
        var card: Bool
        var selecting: Bool
        var on: Bool
    }
    private var followKey: FollowKey {
        FollowKey(until: hold.until, card: pick != nil, selecting: selecting != nil, on: app.settings.listenFollow)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(track.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(Ink.text))
                .lineLimit(2)
                .accessibilityIdentifier("listen.sheetTitle")
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
                .padding(.horizontal, 20)
                .contentShape(Rectangle())
                .onTapGesture { close() }
            let local = app.shelf.voice(for: track)?.isLocal == true         // 510
            let signed = writtenBy.isEmpty ? "" : (checkedBy.isEmpty ? t.f("book.by", writtenBy) : t.f("book.by.both", writtenBy, checkedBy))
            let by = [signed, local ? t.t("listen.localVoice") : ""].filter { !$0.isEmpty }.joined(separator: " · ")
            if !by.isEmpty {
                Text(by)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(Ink.text3))
                    .padding(.top, 2)
                    .accessibilityIdentifier("listen.sheetBy")
            }
            ScrollViewReader { proxy in
                textArea(self.lines)
                    .task(id: followKey) { await follow(proxy) }
                    .onChange(of: player.sentence) { _, _ in scrollNow(proxy) }
            }
            if let v = app.shelf.voice(for: track) {
                VoiceStars(voice: v, note: track.note, tag: "sheet")          // 225：原文页底下也能打
                    .padding(.top, 4)
            }
            if !track.marks.isEmpty { bar }
        }
        .coordinateSpace(.named("textsheet"))
        .overlay { cardLayer }
        .background(PaperBackground().ignoresSafeArea())
        .translationTask(translator.config) { [translator = self.translator] session in await translator.run(session) }
        .onChange(of: app.shelf.version) { _, _ in refreshPick() }
        .onChange(of: player.track) { old, new in followTrack(old, new) }
        .onChange(of: pick == nil) { _, closed in if closed && owed { switchNow() } }
        .onAppear(perform: demoPick)
        .task(id: track.note) {
            let tag = BookTag.decode(app.note(track.note)?.book ?? "")
            writtenBy = BookEffortChoice.localize(tag?.by ?? "", zh: app.lang.isZh)       // 443：「Opus 5.5（最高）」英文手机上写「Opus 5.5 (Max)」
            checkedBy = BookEffortChoice.localize(tag?.checked ?? "", zh: app.lang.isZh)
        }
        .onDisappear { translator.cancel() }
    }

    /// 一句一行；点在字外面的空地上收起卡片，一滚也收
    private func textArea(_ lines: [String]) -> some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(lines.indices, id: \.self) { i in
                        row(i, lines[i])
                    }
                    if track.marks.isEmpty && !track.path.isEmpty {
                        Text(t.t("listen.noTiming")).font(.system(size: 13)).foregroundStyle(Color(Ink.text3)).padding(10)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .top)
                .background(Color.clear.contentShape(Rectangle()).onTapGesture { close() })
            }
            .onScrollPhaseChange { old, new in scrolled(old, new) }
        }
    }

    private func row(_ i: Int, _ line: String) -> some View {
        let now = mine && player.sentence == i
        let chosen = pick?.line == i
        let whole = chosen && pick?.range == nil
        let fill: Color = whole ? Color(Ink.accent).opacity(0.26) : now ? Color(Ink.accent).opacity(0.13) : .clear
        return SentenceText(text: line, color: now || whole ? Ink.text : Ink.text2,
                            picked: chosen ? pick?.range : nil,
                            titles: (t.t("word.markKnown"), t.t("word.markLearning")),
                            name: "listen.line.\(i)",
                            onWord: { w, m in app.markWord(w, m, note: track.note) },
                            onTap: { tap in picked(i, line, tap) },
                            onTouch: { hold.touched() },
                            onSelecting: { on in selectionChanged(i, on) },
                            cardOpen: pick != nil)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(fill))
            .overlay {
                if whole { RoundedRectangle(cornerRadius: 6).strokeBorder(Color(Ink.accent), lineWidth: 1.5).allowsHitTesting(false) }
            }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("textsheet")) }, action: { frames.map[i] = $0 })
            .id(i)
    }

    /// 底下那排：上一句、播放/暂停、下一句、单句循环（只有图标）、跟着放（353：播放/暂停居中、最大）
    private var bar: some View {
        HStack(spacing: 6) {
            Button { close(); hold.clear(); player.previousSentence() } label: { Image(systemName: "backward.fill").font(.system(size: 18)).hit44() }
                .buttonStyle(.plain)
                .accessibilityLabel(t.t("listen.prevSentence"))
            Button { togglePlay() } label: {
                Image(systemName: mine && player.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color(Ink.accent)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("listen.sheetPlay")
            .accessibilityLabel(mine && player.playing ? t.t("voice.pause") : t.t("voice.play"))
            Button { close(); hold.clear(); player.nextSentence() } label: { Image(systemName: "forward.fill").font(.system(size: 18)).hit44() }
                .buttonStyle(.plain)
                .accessibilityLabel(t.t("listen.nextSentence"))
            Button { close(); if mine { player.toggleSentenceLoop() } } label: {
                Image(systemName: "repeat.1")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(SmartButtonStyle(prominent: mine && player.locked != nil))
            .accessibilityIdentifier("listen.loopOne")
            .accessibilityLabel(t.t("listen.loopOne"))
            .accessibilityValue(mine && player.locked != nil ? "on" : "off")
            Button {
                close()
                app.settings.listenFollow.toggle()
                hold.clear()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: app.settings.listenFollow ? "checkmark.circle.fill" : "circle").font(.system(size: 14))
                    Text(t.t("listen.follow")).lineLimit(1)
                }
            }
            .buttonStyle(SmartButtonStyle(prominent: app.settings.listenFollow))
            .accessibilityIdentifier("listen.follow")
            .accessibilityValue(app.settings.listenFollow ? "on" : "off")
        }
        .foregroundStyle(Color(Ink.text2))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    /// 353：放着就暂停，停着就接着放（单句循环锁着也接着循环）；不是正在放的这篇：从选中的那句放，没选就从头
    private func togglePlay() {
        if mine {
            close()
            player.playing ? player.pause() : player.resume()
            return
        }
        let line = pick?.line
        start()
        if let line, !track.marks.isEmpty { player.jump(to: line) }
    }

    // ---------------------------------------------------------------- 点词、点句、卡片
    /// 225：大管家给这一句译好的（老稿、对不上：nil）
    private func translated(_ line: String) -> ListenTrans.Line? {
        app.shelf.extras(track.note).trans?.line(for: line)
    }

    private func picked(_ i: Int, _ line: String, _ tap: SentenceTap) {
        let row = frames.map[i] ?? .zero
        let english = !WordPick.words(in: line).isEmpty
        let tl = translated(line)
        defer { if tl == nil && english && pick != nil { GlossDesk.shared.ask(line, note: track.note) } }      // 518：没带译文：问这一整句
        let zh = tl.flatMap { $0.zh.isEmpty ? nil : $0.zh }
        let whole = TextPick(line: i, range: nil, text: line, area: row, translatable: english || zh != nil, butler: zh)
        switch tap {
        case .word(let r, let w, let rect):
            let near = rect.offsetBy(dx: row.minX, dy: row.minY)
            if let tl, let hit = TransLookup.word(r, in: line, line: tl) {
                // 词组：整个标出来，卡片躲开整句（词组可能折行）
                open(TextPick(line: i, range: hit.range, text: hit.text, area: hit.range == r ? near : row, translatable: true, butler: hit.zh))
            } else {
                open(TextPick(line: i, range: r, text: w, area: near, translatable: true))
            }
        case .sentence:
            open(whole)
        case .blank:
            // 一个英文词都没有的句子：点一下就给整句的卡片（「从这句放」在那上面）
            if !english && pick == nil { open(whole) } else { close() }
        }
    }

    private func open(_ p: TextPick) {
        marked = nil
        pick = p
        if let m = p.butler { translator.show(m) }
        else if p.translatable { translator.ask(p.text, demo: app.demo != nil, context: context(p)) }
        else { translator.cancel() }
    }

    /// 518：点的是词、这一句没带译文：整句也让系统翻一下，大脑两条路都不通时摆在词义下面
    private func context(_ p: TextPick) -> String? {
        guard p.range != nil, lines.indices.contains(p.line), translated(lines[p.line]) == nil else { return nil }
        return lines[p.line]
    }

    /// 卡片开着时补译的信、问来的这一句到了：系统翻译换成大脑的
    private func refreshPick() {
        guard var p = pick, p.butler == nil, lines.indices.contains(p.line), let tl = translated(lines[p.line]) else { return }
        if let r = p.range {
            guard let hit = TransLookup.word(r, in: lines[p.line], line: tl) else { return }
            p.range = hit.range
            p.text = hit.text
            p.butler = hit.zh
        } else {
            guard !tl.zh.isEmpty else { return }
            p.butler = tl.zh
        }
        open(p)
    }

    /// 381：开着的是刚才在放的那篇、播放器换去了另一篇：跟着换（卡片开着等关）；开着别的篇就不动
    private func followTrack(_ old: Track?, _ new: Track?) {
        guard let old, let new, old.note == track.note, old.path == track.path,
              new.note != old.note || new.path != old.path else { return }
        if pick != nil { owed = true } else { switchNow() }
    }

    private func switchNow() {
        owed = false
        guard player.playlist || player.current != nil, let cur = player.track else { return }
        if cur.note != track.note || cur.path != track.path { onSwitch(cur) }
    }

    private func close() {
        guard pick != nil else { return }
        pick = nil
        marked = nil
        translator.cancel()
    }

    private func selectionChanged(_ i: Int, _ on: Bool) {
        if on {
            close()
            selecting = i
        } else if selecting == i {
            selecting = nil
        }
        hold.touched()
    }

    /// 卡片贴着点中的词（句）：下面地方大放下面，不然放上面，不盖住它（点第二下还落在原处）
    @ViewBuilder private var cardLayer: some View {
        if let p = pick {
            GeometryReader { geo in
                card(p, in: geo.size)
            }
        }
    }

    private func card(_ p: TextPick, in size: CGSize) -> some View {
        let h = size.height, w = size.width
        let below = h - p.area.maxY >= p.area.minY
        let room = max(140, (below ? h - p.area.maxY : p.area.minY) - 12)
        let width = p.range == nil ? max(0, w - 24) : max(0, min(320, w - 24))
        let x = min(max(12, p.area.midX - width / 2), max(12, w - width - 12))
        let above = max(0, min(p.area.maxY + 6, h - room))          // 卡片放下面时，它上头空多少
        let under = max(0, min(h - p.area.minY + 6, h - room))      // 放上面时，它底下空多少
        return VStack(alignment: .leading, spacing: 0) {
            if below {
                Color.clear.frame(width: 1, height: above).allowsHitTesting(false)
            } else {
                Spacer(minLength: 0)
            }
            WordCard(pick: p, state: translator.state, system: translator.system, marked: marked, timed: !track.marks.isEmpty,
                     looping: mine && player.locked == p.line, t: t,
                     around: gaveUp(p) ? translator.around : nil,
                     onMark: { m in mark(p, m) },
                     onPlay: { playFrom(p.line) },
                     onLoop: { loop(p.line) },
                     onRetry: { translator.ask(p.text, demo: app.demo != nil, context: context(p)) })
                .frame(width: width)
                .frame(maxHeight: room, alignment: below ? .top : .bottom)
                .layoutPriority(1)
            if below {
                Spacer(minLength: 0)
            } else {
                Color.clear.frame(width: 1, height: under).allowsHitTesting(false)
            }
        }
        .padding(.leading, x)
        .frame(width: w, height: h, alignment: .topLeading)
    }

    private func mark(_ p: TextPick, _ m: WordMark) {
        app.markWord(p.text, m, note: track.note)
        marked = m
    }

    /// 这篇还没在放：先放上这篇
    private func start() {
        if !mine, let k = tracks.firstIndex(where: { $0.note == track.note }) {
            player.play(tracks, from: k, store: app.attachments)
        }
    }

    private func playFrom(_ i: Int) {
        guard !track.marks.isEmpty else { return }
        close()
        hold.clear()
        start()
        player.jump(to: i)
    }

    private func loop(_ i: Int) {
        guard !track.marks.isEmpty else { return }
        start()
        player.loopSentence(i)
    }

    // ---------------------------------------------------------------- 跟着放
    private func scrolled(_ old: ScrollPhase, _ new: ScrollPhase) {
        HitchProbe.shared.phase(new)             // 354：测试里量滑动卡不卡，平时不跑
        switch new {
        case .interacting:
            close()             // 一滚，卡片就跟字对不上了
            hold.touched()
        case .tracking, .decelerating:
            hold.touched()
        case .idle:
            if old == .interacting || old == .decelerating { hold.touched() }       // 5 秒从松手算
        default:
            break
        }
    }

    private func scrollNow(_ proxy: ScrollViewProxy) {
        guard mine, let i = player.sentence,
              hold.mayScroll(on: app.settings.listenFollow, card: pick != nil, selecting: selecting != nil) else { return }
        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(i, anchor: .center) }
    }

    /// 停够了（或者卡片收了、开关开了）就回到正在放的那句
    private func follow(_ proxy: ScrollViewProxy) async {
        let wait = hold.left()
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64((wait + 0.05) * 1_000_000_000)) }
        guard !Task.isCancelled else { return }
        scrollNow(proxy)
    }

    /// 截图用：开着一张卡片的样子
    /// 518：这一句问过大脑、两条路都不通
    private func gaveUp(_ p: TextPick) -> Bool {
        p.range != nil && lines.indices.contains(p.line) && GlossDesk.shared.isFailed(lines[p.line], note: track.note)
    }

    private func demoPick() {
        guard let s = app.demo?.screen, s == "listen-word" || s == "listen-line" else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            let lines = self.lines
            guard lines.count > 1, let row = frames.map[1], let r = WordPick.words(in: lines[1]).first else { return }
            if s == "listen-line" {
                open(TextPick(line: 1, range: nil, text: lines[1], area: row, translatable: true))
            } else {
                let word = (lines[1] as NSString).substring(with: r)
                let area = CGRect(x: row.minX + 10, y: row.minY, width: 64, height: row.height)
                open(TextPick(line: 1, range: r, text: word, area: area, translatable: true))
            }
        }
    }
}

extension Track: Identifiable {
    var id: String { "\(note.uuidString)|\(path)" }
}

extension Lang {
    /// 446：书的一段怎么叫。「第 3 章 · 第 2 段」
    func bookSpot(_ tag: BookTag) -> String {
        // 510：新编号用书上自己的章号；引言、尾声没有章号，写名字
        if tag.version >= 2 {
            if let no = tag.no { return f("book.spot.no", no, tag.part) }
            return [tag.chapterTitle, f("book.spot.part", tag.part)].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return tag.chapter > 0 ? f("book.spot", tag.chapter, tag.part) : f("book.spot.part", tag.part)
    }

    /// 510：章的小标题。新编号写「第 1 章　Animal Behavior」（没章号只写名字）；老编号照旧
    func chapterHeading(no: String, n: Int, title: String, cut: Int) -> String {
        if cut >= 2 { return [no.isEmpty ? "" : f("book.chapter.no", no), title].filter { !$0.isEmpty }.joined(separator: "\u{3000}") }
        return [n > 0 ? f("book.chapter", n) : "", title].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// 播放条、原文页、锁屏：段在前、书名在后（放不下截书名）
    func bookBar(_ tag: BookTag) -> String {
        [bookSpot(tag), BookName.short(tag.title)].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension AppModel {
    /// 144：改 🔁 和亮着的天：存进设置，播放器跟着换
    func changeLoop(_ change: (inout ListenLoop) -> Void) {
        var l = settings.listenLoop
        change(&l)
        settings.listenLoop = l
        AudioPlayback.shared.loop = l
    }
}
