import SwiftUI
import SwiftData
import PhotosUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import YiyeKit

/// 列表：一条笔记一张纸条（第一行当标题，下面一两行摘要，加时间）。置顶的在最上面。
/// 右滑扔进废纸篓（留 3 天，底下给撤销）；左滑置顶、小耳机；长按一条进批量选，手指不抬往上往下划，划过的都选上；
/// 批量选里沿左边那一条往上往下划，选一溜。这套删法 458 起抽成了零件，在 DeletableList.swift（ONE 里能删的列表都用它）。
struct ListScreen: View {
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<Note> { $0.trashed == false && $0.kind != "listen" }, sort: \Note.modifiedAt, order: .reverse) private var notes: [Note]
    @Query(sort: \Folder.order) private var folders: [Folder]
    /// 157：还没听过的听力稿（大管家送来、还没完整放过一遍的）：顶栏「听力」右上角一个小点
    @Query(filter: #Predicate<Note> { $0.trashed == false && $0.kind == "listen" && $0.heardAt == nil }) private var unheard: [Note]
    @State private var query = ""
    @State private var showFolders = false
    @State private var folderDetent: PresentationDetent = .medium
    /// 279：能一次选好几张，认成一条便签
    @State private var pickedItems: [PhotosPickerItem] = []
    /// 相册认字：菜单里放 PhotosPicker 点了没反应（Song 11-22），菜单里放普通按钮，再从这儿打开相册
    @State private var showAlbum = false
    @State private var showCamera = false
    @State private var showMirrorPicker = false
    /// 工具箱面板开着
    @State private var showTools = false
    @State private var broadcast = BroadcastTrigger()
    /// 批量选（111；458 起是 DeletableList 那个零件的）
    @State private var pick = DeletePick()

    private var t: Lang { app.lang }

    private var currentFolder: Folder? { folders.first { $0.id.uuidString == app.settings.folderID && !$0.isListenOnly } }

    private var shown: [Note] {
        var xs = notes
        let q = query.trimmed
        if let f = currentFolder { xs = xs.filter { $0.folder?.id == f.id } }
        else if q.isEmpty { xs = xs.filter { !CardDesk.shared.hidden($0) } }     // 448：汇报、待办不进「全部」（搜得到）
        if !q.isEmpty { xs = xs.filter { $0.markdown.localizedCaseInsensitiveContains(q) } }
        switch app.settings.sort {
        case .modifiedNew: xs.sort { $0.modifiedAt > $1.modifiedAt }
        case .modifiedOld: xs.sort { $0.modifiedAt < $1.modifiedAt }
        }
        return xs.filter(\.pinned) + xs.filter { !$0.pinned }
    }

    var body: some View {
        let _ = (pick.selecting, pick.selected)        // 458：批量选一变整页重画（跟以前 @State 一样），List 的格子才跟着刷新
        let scribeNew = ShutongModel.shared.unread     // 484：得在页面 body 里读，SmartBar 格子里读不刷新
        VStack(spacing: 0) {
            if pick.selecting {
                DeleteSelectBar(pick: pick) { shown.map(\.id) }
            } else {
            SmartBar(centerInset: Narrow.on ? 140 : 104) {      // 157：窄屏中间只给两边按钮之间那一段（长的文件夹名先缩小再省略，不压按钮）
                ToolboxButton(trigger: broadcast) {
                    withAnimation(.easeOut(duration: 0.2)) { showTools.toggle() }
                }
                // 136 书童：一点，从下面升起半屏聊天窗；250：建过别的机器人、群，点开先是名单（只有小书童一个就直接进它）
                // 484：有没看的话：右上角一个冷色小点，不弹出来挡他
                Button { BotsModel.shared.openFromBar() } label: {
                    Image(systemName: "studentdesk")
                        .overlay(alignment: .topTrailing) {
                            if scribeNew {
                                Circle().fill(Color(Ink.cool))
                                    .frame(width: 8, height: 8)
                                    .overlay(Circle().strokeBorder(Color(Ink.btnTop), lineWidth: 1.5))
                                    .offset(x: 6, y: -5)
                            }
                        }
                }
                    .buttonStyle(SmartButtonStyle(compact: Narrow.on))
                    .accessibilityLabel(t.t("shutong.name"))
                    .accessibilityValue(scribeNew ? "unread" : "")
                // 157 听力（Song 11-25「把听力放出来，经常用」）：一点直接进；有没听过的新稿子，右上角一个小点
                let fresh = unheard.contains { $0.listenPath != nil }
                Button { app.listening = ListenOpen() } label: {
                    Image(systemName: "headphones")
                        .overlay(alignment: .topTrailing) {
                            if fresh {
                                Circle().fill(Color(Ink.accent))
                                    .frame(width: 8, height: 8)
                                    .overlay(Circle().strokeBorder(Color(Ink.btnTop), lineWidth: 1.5))
                                    .offset(x: 6, y: -5)
                            }
                        }
                }
                .buttonStyle(SmartButtonStyle(compact: Narrow.on))
                .accessibilityLabel(t.t("listen.title"))
                .accessibilityValue(fresh ? t.t("listen.fresh") : "")
                .accessibilityIdentifier("bar.listen")
            } center: {
                Button { showFolders = true } label: {
                    HStack(spacing: 5) {
                        BarTitle(text: currentFolder?.name ?? t.t("list.all"), size: Narrow.on ? 15 : 17)
                        Image(systemName: "chevron.down")
                            .font(.system(size: Narrow.on ? 10 : 11, weight: .bold))
                            .foregroundStyle(Color(Ink.text3))
                    }
                    .hit44()
                }
                .buttonStyle(.plain)
            } right: {
                Button { app.startVoice() } label: { Image(systemName: "mic") }
                    .buttonStyle(SmartButtonStyle(compact: Narrow.on))
                    .accessibilityLabel(t.t("voice.title"))
                Menu {
                    Button { startCamera() } label: { Label(t.t("capture.shootPage"), systemImage: "camera") }
                    Button { showAlbum = true } label: { Label(t.t("capture.fromAlbum"), systemImage: "photo.on.rectangle") }
                } label: {
                    Image(systemName: "camera")
                }
                .menuStyle(.button)
                .buttonStyle(SmartButtonStyle(compact: Narrow.on))
                .accessibilityLabel(t.t("capture.camera"))
                Menu {
                    Button { app.newNote() } label: { Label(t.t("list.new"), systemImage: "square.and.pencil") }
                    Button { app.startVoice() } label: { Label(t.t("voice.title"), systemImage: "mic") }
                    Button { startCamera() } label: { Label(t.t("capture.camera"), systemImage: "camera") }
                    Button { showAlbum = true } label: { Label(t.t("capture.library"), systemImage: "photo.on.rectangle") }
                } label: {
                    Image(systemName: "plus")
                } primaryAction: {
                    app.newNote()
                }
                .menuStyle(.button)
                .buttonStyle(SmartButtonStyle(compact: Narrow.on))
                .accessibilityLabel(t.t("list.new"))
            }
            }

            SearchField(text: $query, placeholder: t.t("list.search"))

            if !pick.selecting, let slip = ShutongModel.shared.slip {              // 136：周日的清理建议，不点就当没看见
                ShutongSlip(slip: slip)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if app.showMirrorPrompt {
                MirrorPrompt(choose: { showMirrorPicker = true }, skip: {
                    app.settings.mirrorAsked = true
                    withAnimation(.easeOut(duration: 0.24)) { app.showMirrorPrompt = false }
                })
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if shown.isEmpty {
                if reportRowOn { reportRow.padding(.horizontal, 12).padding(.top, 5) }
                EmptyList(searching: !query.trimmed.isEmpty, newNote: { app.newNote() }, camera: { startCamera() })
            } else {
                List {
                    if reportRowOn {
                        reportRow
                            .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    ForEach(shown) { n in
                        row(n)
                    }
                    Color.clear.frame(height: pick.selecting ? 90 : 40).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.immediately)
                .overlay(alignment: .bottom) {
                    if pick.selecting {
                        DeleteBatchBar(pick: pick, trash: trashSelected) { moveMenu }
                    }
                }
            }
        }
        .background(DeskBackground())
        .task {                                                              // 截图用：直接开着文件夹面板（排序那排叶子）；folders-tall 拉到最高，看得到最底下的废纸篓；trash 再叠开废纸篓
            let s = app.demo?.screen ?? ""
            if ["folders", "folders-tall", "trash"].contains(s) { showFolders = true }
            if s == "folders-tall" { folderDetent = .large }
        }
        .task { if app.demo?.screen == "toolbox" { showTools = true } }      // 截图用：直接开着工具箱
        .task {                                                              // 截图用：批量选里已经选了三条
            guard app.demo?.screen == "batch" else { return }
            try? await Task.sleep(nanoseconds: 700_000_000)
            pick.selecting = true
            pick.selected = Set(shown.prefix(3).map(\.id))
        }
        .overlay {
            if showTools {
                ToolboxPanel(pick: openTool, dismiss: closeTools)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showFolders) { FolderSheet().presentationDetents([.medium, .large], selection: $folderDetent) }
        .photosPicker(isPresented: $showAlbum, selection: $pickedItems, maxSelectionCount: PictureBatch.limit,
                      selectionBehavior: .ordered, matching: .images)
        .onChange(of: pickedItems) { _, items in
            guard !items.isEmpty else { return }
            pickedItems = []
            app.recognizePicked(items)
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraFlow { img in
                showCamera = false
                if let img { app.recognize(img) }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showMirrorPicker) {
            FolderPickerView { url in
                showMirrorPicker = false
                guard let url else { return }
                do {
                    try app.mirror.use(url)
                    app.settings.mirrorAsked = true
                    app.showMirrorPrompt = false
                    for n in app.allNotes() where !n.trashed { app.mirror.saveNow(n, attachments: app.attachments) }
                    app.show(t.f("mirror.on", app.mirror.displayPath(t)))
                } catch {
                    app.show(t.f("mirror.failed", error.localizedDescription))
                }
            }
            .ignoresSafeArea()
        }
    }

    private func startCamera() { showCamera = true }

    // ---------------------------------------------------------------- 448 汇报置顶行
    /// 只在「全部」里有；搜的时候收起来
    private var reportRowOn: Bool { currentFolder == nil && query.trimmed.isEmpty }

    private var reportRow: some View {
        let desk = CardDesk.shared
        let answered = ReplyDesk.shared                                                          // 461：回过的不算
        let todos = notes.filter { $0.folder?.name == Todo.folder && !answered.replied($0.id) }.count
        let unread = notes.filter { $0.folder?.name != Todo.folder && desk.isReport($0) && desk.isUnread($0) && !answered.replied($0.id) }.count
        return Button {
            if !pick.selecting { app.path.append(.report) }
        } label: {
            ReportStrip(cards: desk.book.open.filter { !answered.cardReplied($0.card) }.count, todos: todos, unread: unread)
        }
        .buttonStyle(StripButtonStyle())
        .accessibilityIdentifier("list.report")
    }

    // ---------------------------------------------------------------- 一条纸条（111）
    /// 右滑扔、长按批量选、左边那一条划选、批量选里点一下选上：都是 DeletableList 那个零件管（458）
    private func row(_ n: Note) -> some View {
        NoteStrip(note: n)
            .deletableRow(n.id, pick: pick, order: { shown.map(\.id) }, title: t.t("trash.swipe"),
                          trash: { if let x = app.note(n.id) { app.delete(x) } },
                          open: { app.path.append(.editor(n.id)) })
            // 右滑扔（160）不用系统的 swipeActions（那条线是系统定的，滑一小段停成半开还要再点）；系统的左滑留给置顶、小耳机
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !pick.selecting {
                    Button { togglePin(n) } label: { Label(n.pinned ? t.t("note.unpin") : t.t("note.pin"), systemImage: n.pinned ? "pin.slash" : "pin") }
                        .tint(Color(Ink.accent))
                    // 小耳机：点了才进听力（Song 11-21：没点的不要进去）
                    Button { app.toggleListen(n) } label: {
                        Label(n.inListen ? t.t("listen.remove") : t.t("listen.add"), systemImage: n.inListen ? "minus.circle" : "headphones")
                    }
                    .tint(n.inListen ? Color(Ink.text3) : Color(Ink.accent))
                }
            }
    }

    // ---------------------------------------------------------------- 批量选（111）
    /// 底下那排「扔」后面的「挪到…」
    private var moveMenu: some View {
        Menu {
            Button(t.t("list.all")) { moveSelected(to: nil) }
            ForEach(movableFolders) { f in Button(f.name) { moveSelected(to: f) } }
        } label: {
            Label(t.t("batch.move"), systemImage: "folder").frame(maxWidth: .infinity)
        }
        .menuStyle(.button)
        .buttonStyle(SmartButtonStyle())
        .disabled(pick.selected.isEmpty)
    }

    /// 挪到…里不列只装听力的夹子（112：里面有便签、而且每一条都是听力）
    private var movableFolders: [Folder] { folders.filter { !$0.isListenOnly } }

    private func trashSelected(_ ids: [UUID]) {
        let picked = shown.filter { ids.contains($0.id) }
        app.deleteMany(picked)
    }

    private func moveSelected(to f: Folder?) {
        for n in shown where pick.selected.contains(n.id) { n.folder = f; app.changed(n) }
        pick.end()
    }

    private func closeTools() {
        withAnimation(.easeOut(duration: 0.2)) { showTools = false }
    }

    /// 工具箱里点一格：先收面板，再打开它
    private func openTool(_ tool: Tool) {
        closeTools()
        switch tool {
        case .settings: app.path.append(.settings)
        case .companion:
            if !broadcast.fire() { app.show(t.t("companion.noPanel")) }
        case .deep:
            app.companion.toggleDeep()
        case .dove:
            DoveModel.shared.open = true             // 128：飞鸽传书（RootView 里的 sheet）
        case .remote:
            RemoteModel.shared.open = true           // 172：遥控（RootView 里的 sheet）
        case .trans:
            TransDesk.shared.open = true             // 388：翻译（RootView 里盖满）
        case .book:
            BookDesk.shared.open = true              // 427：简写资料（RootView 里盖满）
        case .pool:
            PoolDesk.shared.show(thread: nil)        // 463：认知化粪池（RootView 里盖满）
        case .ququ:
            QuquDesk.shared.open = true              // 503：斗蛐蛐（RootView 里盖满）
        }
    }

    private func togglePin(_ n: Note) {
        withAnimation(.easeOut(duration: 0.24)) { n.pinned.toggle() }
        app.changed(n)
    }

}

/// 纸条：灰白纸、左边一颗小木钉、底下一道浅影
struct NoteStrip: View {
    let note: Note
    @Environment(AppModel.self) private var app

    var body: some View {
        let title = note.title
        let summary = note.summary
        HStack(alignment: .top, spacing: 10) {
            WoodPeg().padding(.top, -4)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if note.pinned {
                        Image(systemName: "pin.fill").font(.system(size: 11)).foregroundStyle(Color(Ink.accent))
                    }
                    Text(title.isEmpty ? app.lang.t("note.untitled") : title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(title.isEmpty ? Ink.text3 : Ink.text))
                        .lineLimit(1)
                }
                if !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 14))
                        .foregroundStyle(Color(Ink.text2))
                        .lineLimit(2)
                        .lineSpacing(2)
                }
                HStack(spacing: 8) {
                    if note.kind == "photo" { Image(systemName: "camera").font(.system(size: 11)) }
                    if !note.audioPaths.isEmpty { Image(systemName: "waveform").font(.system(size: 11)) }
                    if note.inListen { Image(systemName: "headphones").font(.system(size: 11)).foregroundStyle(Color(Ink.accent)) }
                    if !note.originalPaths.isEmpty || !Markdown5.imagePaths(note.markdown).isEmpty { Image(systemName: "photo").font(.system(size: 11)) }
                    ButlerMark(note: note)
                    Spacer(minLength: 0)
                    Text(When.short(note.modifiedAt, app.lang))
                        .font(.system(size: 12).monospacedDigit())
                }
                .foregroundStyle(Color(Ink.text3))
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .padding(.vertical, 12)
        .background {
            ZStack(alignment: .bottom) {
                PaperBackground(tint: note.pinnedTint)
                Rectangle().fill(Color(Ink.paperEdge)).frame(height: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .shadow(color: Color(red: 0.27, green: 0.16, blue: 0.06).opacity(0.22), radius: 2.5, x: 0, y: 1.5)
        }
        .lightIf(note.pinnedTint?.keepsLight == true)
    }
}

/// 列表里纸条上的大管家小记号
struct ButlerMark: View {
    let note: Note
    @Environment(AppModel.self) private var app
    var body: some View {
        let s = note.butlerState
        switch s.phase {
        case .waiting:
            // 大管家没连上：写「排队」、标红，不再假装「在理」
            if app.butler.presence.isHere {
                Label(app.lang.t("butler.short.waiting"), systemImage: "hourglass").labelStyle(.titleAndIcon).font(.system(size: 11))
            } else {
                Label(app.lang.t("butler.short.queued"), systemImage: "hourglass").labelStyle(.titleAndIcon).font(.system(size: 11))
                    .foregroundStyle(Color(Ink.danger))
            }
        case .offer: Label(app.lang.t("butler.short.offer"), systemImage: "sparkles").font(.system(size: 11)).foregroundStyle(Color(Ink.accent))
        case .failed: Image(systemName: "exclamationmark.circle").font(.system(size: 11)).foregroundStyle(Color(Ink.danger))
        default: EmptyView()
        }
    }
}

struct StripButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .brightness(configuration.isPressed ? -0.02 : 0)
            .animation(.easeOut(duration: 0.2), value: configuration.isPressed)
    }
}

struct SearchField: View {
    @Binding var text: String
    let placeholder: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color(Ink.text3))
            TextField(placeholder, text: $text)
                .font(.system(size: 15))
                .foregroundStyle(Color(Ink.text))
                .submitLabel(.search)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color(Ink.text3)) }
                    .buttonStyle(.plain)
                    .hit44()
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(Ink.paper).opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(Ink.paperEdge), lineWidth: 0.75))
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }
}

/// 第一次打开问一次：一句话加一个按钮，能跳过
struct MirrorPrompt: View {
    @Environment(AppModel.self) private var app
    let choose: () -> Void
    let skip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(app.lang.t("mirror.ask"))
                .font(.system(size: 15))
                .foregroundStyle(Color(Ink.text))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button(app.lang.t("mirror.choose")) { choose() }
                    .buttonStyle(SmartButtonStyle(prominent: true))
                Button(app.lang.t("mirror.skip")) { skip() }
                    .buttonStyle(PlainTextButtonStyle(color: Ink.text2))
                Spacer()
            }
        }
        .padding(16)
        .background(PaperBackground().clipShape(RoundedRectangle(cornerRadius: 4)).shadow(color: .black.opacity(0.15), radius: 2, y: 1))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

struct EmptyList: View {
    @Environment(AppModel.self) private var app
    let searching: Bool
    let newNote: () -> Void
    let camera: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Text(searching ? app.lang.t("list.noHit") : app.lang.t("list.empty"))
                .font(.system(size: 17))
                .foregroundStyle(Color(Ink.text2))
                .multilineTextAlignment(.center)
            if !searching {
                HStack(spacing: 12) {
                    Button(app.lang.t("list.new")) { newNote() }.buttonStyle(SmartButtonStyle(prominent: true))
                    Button(app.lang.t("capture.camera")) { camera() }.buttonStyle(SmartButtonStyle())
                    Button(app.lang.t("voice.title")) { app.startVoice() }.buttonStyle(SmartButtonStyle())
                }
            }
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(32)
    }
}

/// 时间：今天只写几点，今年写月日，再早写年月日
@MainActor
enum When {
    static func short(_ d: Date, _ lang: Lang) -> String {
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = lang.locale
        if cal.isDateInToday(d) { f.setLocalizedDateFormatFromTemplate("jmm") }
        else if cal.isDateInYesterday(d) { return lang.t("time.yesterday") }
        else if cal.component(.year, from: d) == cal.component(.year, from: Date()) { f.setLocalizedDateFormatFromTemplate("MMMd") }
        else { f.setLocalizedDateFormatFromTemplate("yMMMd") }
        return f.string(from: d)
    }

    /// 几点几分；不是今天的带上日期（「上次在线」用）
    static func clock(_ d: Date, _ lang: Lang) -> String {
        let f = DateFormatter()
        f.locale = lang.locale
        f.setLocalizedDateFormatFromTemplate(Calendar.current.isDateInToday(d) ? "jmm" : "MMMdjmm")
        return f.string(from: d)
    }

    static func long(_ d: Date, _ lang: Lang) -> String {
        let f = DateFormatter()
        f.locale = lang.locale
        f.setLocalizedDateFormatFromTemplate(lang.isZh ? "MMMdEEEjmm" : "EEEMMMdjmm")
        return f.string(from: d)
    }
}
