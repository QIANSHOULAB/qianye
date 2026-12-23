// 458（Song 12-18「把删除方案统一……以后都这么做，加了新功能的话，要删的时候都是统一一划」）：ONE 里删东西只有这一套，就是这个零件。
// 手感是便签列表那套（133 长按批量选、135 左边那一条划选、160 右划扔）原样搬来的，管四样：
//   1. 右划扔：一行往右拖，左边露红底、垃圾桶、「扔」，过了一半轻震，松手飞出去（便签进废纸篓留 3 天；底下 5 秒撤销）；
//   2. 长按一行进批量选，手指不抬往上往下划，划过的都选上；
//   3. 批量选里沿左边那一条（圆圈那列）往上往下划，起手那条没选就选一溜，选了就取消一溜；
//   4. 选好了一起扔（底下那排的「扔」）。
// 全挂在 List 底下的 UICollectionView 上：SwiftUI 手势会压住点按和系统左滑（0.7.8–0.7.12），446 在 ScrollView 上自己写的手势真机划不出来。
// 所以用它的列表一定是 List。
// 怎么用：一行 `.deletableRow(...)`；要批量选的列表再放一个 DeletePick、顶上 DeleteSelectBar、底下 DeleteBatchBar。
// 不是便签的东西（翻译记录、合伙人的记性……）没有废纸篓：扔了交给 TrashLater，先藏起来、5 秒后才真删，照样给撤销。
// 谁在用：ListScreen（便签）、PlaylistScreen（听力，行和组标题）、ReportScreen（待办、汇报）、TransLists（翻过的、方言库）、
// BotViews（定时活、本事本、记性）、FolderSheet（文件夹）。新功能要删东西就挂这个，不另写手势（pc-butler 规矩.md）。
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import YiyeKit

// ---------------------------------------------------------------- 批量选的状态（111、133、135）
/// 一个列表一份。ids 的先后（order）由列表给：连选按它算「从按下那条到这一条」
@MainActor @Observable
final class DeletePick {
    var selecting = false
    var selected: Set<UUID> = []
    /// 508：勾、全选、取消用什么颜色（听力的书用冷色，别处照整体配色）
    var tint: UIColor?
    @ObservationIgnored private var dragBase: Set<UUID> = []
    @ObservationIgnored private var dragAnchor = 0
    /// 长按起来的时刻（松手变回 nil）；松手的时刻。松手那一下按钮要是也算一次点按，就不理它（133）
    @ObservationIgnored private var pressBeganAt: Date?
    @ObservationIgnored private var pressEndedAt = Date.distantPast
    /// 沿左边那一条划（135）：这一划是在选（起手那条原来没选）还是在取消
    @ObservationIgnored private var sweepAdds = true

    func on(_ id: UUID) -> Bool { selected.contains(id) }

    /// 长按着、或者刚松手：这一下点按是长按的尾巴，不算（别进了批量选马上被点掉，也别顺手打开）
    var tapEaten: Bool {
        if let b = pressBeganAt, Date().timeIntervalSince(b) < 30 { return true }
        return Date().timeIntervalSince(pressEndedAt) < 0.25
    }

    func haptic() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }

    func toggle(_ id: UUID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
        haptic()
    }

    func all(_ order: [UUID]) {
        selected = Set(order)
        haptic()
    }

    func end() {
        withAnimation(.easeOut(duration: 0.2)) { selecting = false }
        selected = []
    }

    /// 长按 0.4 秒起来了：按的那条进批量选
    func pressBegan(_ id: UUID, order: [UUID]) {
        pressBeganAt = Date()
        dragBase = selected
        dragAnchor = order.firstIndex(of: id) ?? 0
        if !selected.contains(id) { selected.insert(id); haptic() }
        if !selecting { withAnimation(.easeOut(duration: 0.2)) { selecting = true } }
    }

    /// 手指（没抬）划到了 id 这条：从按下那条到这一条都选上；往回划，退掉的不选
    func pressMoved(_ id: UUID, order: [UUID]) {
        guard let current = order.firstIndex(of: id) else { return }
        let next = BatchSelect.selection(base: dragBase, order: order, anchor: dragAnchor, current: current)
        if next != selected {
            if next.count > selected.count { haptic() }
            selected = next
        }
    }

    func touchEnded() {
        pressBeganAt = nil
        pressEndedAt = Date()
    }

    /// 批量选里从左边那一条起手往上往下划（135）：起手那条没选 → 这一划是选；选了 → 这一划是取消（跟苹果邮件一样）
    func sweepBegan(_ id: UUID, order: [UUID]) {
        guard selecting, let at = order.firstIndex(of: id) else { return }
        dragBase = selected
        dragAnchor = at
        sweepAdds = !selected.contains(id)
        sweepMoved(id, order: order)
    }

    /// 手指划到了 id 这条：起手那条到这一条都选上（或都取消）；往回划，退掉的回到划之前的样子
    func sweepMoved(_ id: UUID, order: [UUID]) {
        guard selecting, let current = order.firstIndex(of: id) else { return }
        let span = BatchSelect.span(order, from: dragAnchor, to: current)
        let next = sweepAdds ? dragBase.union(span) : dragBase.subtracting(span)
        if next != selected {
            haptic()
            selected = next
        }
    }
}

// ---------------------------------------------------------------- 一行
extension View {
    /// 挂上统一的删法。
    /// - id：这一行是谁（批量选用）；nil = 不进批量选，只能右划扔（听力的组标题）
    /// - pick：这个列表的批量选；nil = 这个列表只有右划扔
    /// - order：列表里能选的那些，从上到下（连选用；到用的时候才算）
    /// - insets：这一行的 listRowInsets（红底照它铺）
    /// - title：红底上的字
    /// - open：整行是一个按钮时点开它（批量选里点 = 选上 / 取消）；nil = 行里有自己的按钮，批量选里盖一层点了选上
    /// - restyle：false = 行的边距、底色、分隔线照列表原样（Form 里的分组行）；红底铺满整格
    func deletableRow(_ id: UUID?, pick: DeletePick? = nil, order: @escaping @MainActor () -> [UUID] = { [] },
                      insets: EdgeInsets = DeleteRow.insets, restyle: Bool = true, title: String,
                      trash: @escaping @MainActor () -> Void, open: (@MainActor () -> Void)? = nil) -> some View {
        // 选没选、在不在批量选在这里读（列表的 body 里），不在 DeleteRow 里读：List 的格子自己读 @Observable 不一定跟着刷新
        let selecting = pick?.selecting ?? false
        let on = id.map { pick?.selected.contains($0) ?? false } ?? false
        return modifier(DeleteRow(id: id, pick: pick, selecting: selecting, on: on, order: order, insets: restyle ? insets : EdgeInsets(),
                                  restyle: restyle, title: title, trash: trash, open: open))
    }
}

struct DeleteRow: ViewModifier {
    /// 便签列表那一行的边距（纸条之间 10 点）
    static let insets = EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12)

    let id: UUID?
    let pick: DeletePick?
    let selecting: Bool
    let on: Bool
    let order: @MainActor () -> [UUID]
    let insets: EdgeInsets
    let restyle: Bool
    let title: String
    let trash: @MainActor () -> Void
    let open: (@MainActor () -> Void)?

    @ViewBuilder func body(content: Content) -> some View {
        if restyle {
            row(content)
                .listRowInsets(insets)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        } else {
            row(content)
        }
    }

    private func row(_ content: Content) -> some View {
        let pickable = selecting && id != nil
        return Group {
            if let open {
                Button {
                    if let pick {
                        if pick.tapEaten { return }
                        if pick.selecting { if let id { pick.toggle(id) }; return }
                    }
                    open()
                } label: {
                    HStack(spacing: 10) {
                        if pickable { check(on) }
                        content
                    }
                }
                .buttonStyle(StripButtonStyle())
            } else {
                HStack(spacing: 10) {
                    if pickable { check(on) }
                    content
                        .overlay {
                            if pickable, let id, let pick {
                                Color.clear.contentShape(Rectangle())
                                    .onTapGesture { if !pick.tapEaten { pick.toggle(id) } }
                            }
                        }
                }
            }
        }
        .background(tag(selecting))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityAction(named: Text(title)) { if !selecting { trash() } }      // 160：右滑是自己的拖，VoiceOver 的「扔」补上
    }

    private func check(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22))
            .foregroundStyle(Color(on ? pick?.tint ?? Ink.accent : Ink.text3))
            .transition(.move(edge: .leading).combined(with: .opacity))
    }

    private func tag(_ selecting: Bool) -> RowTag {
        var t = RowTag(id: id, insets: insets, trash: trash, trashTitle: title)
        if let pick {
            let order = self.order
            t.pickable = true
            t.selecting = selecting
            t.begin = { id in pick.pressBegan(id, order: order()) }
            t.move = { id in pick.pressMoved(id, order: order()) }
            t.end = { pick.touchEnded() }
            t.sweepBegin = { id in pick.sweepBegan(id, order: order()) }
            t.sweepMove = { id in pick.sweepMoved(id, order: order()) }
        }
        return t
    }
}

// ---------------------------------------------------------------- 批量选的顶栏、底下那排
/// 顶栏换成「选了 N 条 · 全选 · 取消」
struct DeleteSelectBar: View {
    let pick: DeletePick
    let order: () -> [UUID]
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        // 条数在这里先算好：SmartBar 的格子是后来才画的，在那里面读 pick.selected，选了几条变了它不跟着变（458 头一回 CI 卡在「0 selected」）
        let title = t.f("batch.selected", pick.selected.count)
        let tint = pick.tint ?? Ink.accent
        SmartBar {
            EmptyView()
        } center: {
            BarTitle(text: title)
        } right: {
            Button(t.t("batch.all")) { pick.all(order()) }
                .buttonStyle(PlainTextButtonStyle(color: tint))
            Button(t.t("batch.cancel")) { pick.end() }
                .buttonStyle(PlainTextButtonStyle(color: tint))
        }
    }
}

/// 底下那排：「扔」，后面可以再挂别的（便签的「挪到…」）。扔的是选上的那些（trash 拿到的是 id）
struct DeleteBatchBar<More: View>: View {
    let pick: DeletePick
    let trash: ([UUID]) -> Void
    @ViewBuilder var more: () -> More
    @Environment(AppModel.self) private var app

    init(pick: DeletePick, trash: @escaping ([UUID]) -> Void, @ViewBuilder more: @escaping () -> More) {
        self.pick = pick
        self.trash = trash
        self.more = more
    }

    var body: some View {
        let none = pick.selected.isEmpty
        HStack(spacing: 12) {
            Button {
                let ids = Array(pick.selected)
                pick.end()
                trash(ids)
            } label: {
                Label(app.lang.t("batch.trash"), systemImage: "trash").frame(maxWidth: .infinity)
            }
            .buttonStyle(SmartButtonStyle())
            .disabled(none)
            .accessibilityIdentifier("batch.trash")
            more()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(Ink.paper).opacity(0.96).overlay(alignment: .top) { Rectangle().fill(Color(Ink.rule)).frame(height: 0.5) })
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

extension DeleteBatchBar where More == EmptyView {
    init(pick: DeletePick, trash: @escaping ([UUID]) -> Void) {
        self.init(pick: pick, trash: trash) { EmptyView() }
    }
}

// ---------------------------------------------------------------- 不是便签的东西：晚 5 秒真删
/// 翻译记录、方言、合伙人的记性、本事、定时活、文件夹没有废纸篓：扔了先从列表里藏起来，底下给 5 秒「撤销」，过了才真删。
/// 列表自己过滤 `TrashLater.shared.has(key)`。App 在 5 秒里被关掉：没删成，下回还在（宁可多留）。
@MainActor @Observable
final class TrashLater {
    static let shared = TrashLater()
    private(set) var hidden: Set<String> = []
    @ObservationIgnored private var jobs: [String: Task<Void, Never>] = [:]

    func has(_ key: String) -> Bool { hidden.contains(key) }

    /// text：底下那句；commit：5 秒后真删
    func trash(_ key: String, text: String, app: AppModel, commit: @escaping @MainActor () -> Void) {
        jobs[key]?.cancel()
        withAnimation(.easeOut(duration: 0.25)) { _ = hidden.insert(key) }
        jobs[key] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_300_000_000)
            guard let self, !Task.isCancelled else { return }
            self.jobs[key] = nil
            commit()
            self.hidden.remove(key)
        }
        app.show(text, action: app.lang.t("toast.undo"), seconds: 5) { [weak self, weak app] in
            self?.undo(key)
            app?.toast = nil
        }
    }

    func undo(_ key: String) {
        jobs[key]?.cancel()
        jobs[key] = nil
        withAnimation(.easeOut(duration: 0.25)) { _ = hidden.remove(key) }
    }
}

// ---------------------------------------------------------------- 每行垫的小记号（133）
/// 每一行背后垫一个看不见、不接触摸的小 UIView：记着自己是哪一行、扔了干什么，顺着父视图找到列表底下的 UICollectionView，
/// 给它挂上长按、左边划选、右划扔三个识别器（一个列表各挂一个）。
struct RowTag: UIViewRepresentable {
    let id: UUID?
    var insets = DeleteRow.insets
    /// 右划过一半松手：扔这一行；红底上的字
    var trash: @MainActor () -> Void
    var trashTitle = ""
    /// 这个列表有批量选：长按、左边那一条划选的回调
    var pickable = false
    var selecting = false
    var begin: @MainActor (UUID) -> Void = { _ in }
    var move: @MainActor (UUID) -> Void = { _ in }
    var end: @MainActor () -> Void = {}
    var sweepBegin: @MainActor (UUID) -> Void = { _ in }
    var sweepMove: @MainActor (UUID) -> Void = { _ in }

    func makeUIView(context: Context) -> RowTagView {
        let v = RowTagView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        return v
    }

    func updateUIView(_ v: RowTagView, context: Context) {
        v.rowID = id
        v.insets = UIEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing)
        v.trash = trash
        v.trashTitle = trashTitle
        v.pickable = pickable
        v.selecting = selecting
        v.begin = begin
        v.move = move
        v.end = end
        v.sweepBegin = sweepBegin
        v.sweepMove = sweepMove
        v.install()
    }
}

final class RowTagView: UIView {
    var rowID: UUID?
    var insets = UIEdgeInsets(top: 5, left: 12, bottom: 5, right: 12)
    var trash: (@MainActor () -> Void)?
    var trashTitle = ""
    var pickable = false
    var selecting = false
    var begin: (@MainActor (UUID) -> Void)?
    var move: (@MainActor (UUID) -> Void)?
    var end: (@MainActor () -> Void)?
    var sweepBegin: (@MainActor (UUID) -> Void)?
    var sweepMove: (@MainActor (UUID) -> Void)?

    /// 长按、划选认的是它：能进批量选的行才有
    var pickID: UUID? { pickable ? rowID : nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        install()
    }

    /// 找到列表，挂上（挂过就只告诉它在不在批量选）。回调不交给识别器：它起手时找手指底下那一行，用那一行自己的
    /// （458 头一回：一个列表一份回调，听力的组标题最后挂上，带的是空的先后，长按往下划就选不上）
    func install() {
        guard window != nil else { return }
        var v = superview
        while let s = v, !(s is UICollectionView) { v = s.superview }
        guard let cv = v as? UICollectionView else { return }
        // 133：长按批量选；135：沿左边那一条划
        if pickable {
            _ = DeletePress.on(cv)
            DeleteSweep.on(cv).selecting = selecting
        }
        // 160：右滑扔
        if trash != nil {
            let w = DeleteSwipe.on(cv)
            w.selecting = selecting
            w.demoOnce()
        }
    }

    /// 这一格里垫着的那个
    static func find(in v: UIView) -> RowTagView? {
        if let t = v as? RowTagView { return t }
        for s in v.subviews {
            if let t = find(in: s) { return t }
        }
        return nil
    }

    /// 列表里这一点上那一格（空白处：nil）
    static func cell(in cv: UICollectionView, at p: CGPoint) -> UICollectionViewCell? {
        if let ip = cv.indexPathForItem(at: p), let c = cv.cellForItem(at: ip) { return c }
        return cv.visibleCells.first { $0.frame.contains(p) }
    }

    /// 手指底下能进批量选的那一行（空白处、组标题、最底下垫的那一格：nil）
    static func pickID(in cv: UICollectionView, at p: CGPoint) -> UUID? {
        cell(in: cv, at: p).flatMap { find(in: $0)?.pickID }
    }

    /// 同上，连那一行的小记号一起（起手时拿它的回调）
    static func pickRow(in cv: UICollectionView, at p: CGPoint) -> (id: UUID, tag: RowTagView)? {
        guard let t = cell(in: cv, at: p).flatMap({ find(in: $0) }), let id = t.pickID else { return nil }
        return (id, t)
    }
}

// ---------------------------------------------------------------- 长按批量选（133）
/// 列表上的长按：按住 0.4 秒起来，按的那条进批量选；手指不抬往上往下划，划过的都选上；划到上下边缘，列表自己往那边滚。
/// 为什么不用 SwiftUI 手势：0.7.8–0.7.12 在每条纸条上挂 highPriorityGesture(长按→拖)，把按钮的点按和 List 的左右滑都压住了（133）。
/// 这个识别器挂在 UICollectionView 上：手指一动（超过 10 点）它就作废，点按、左右滑、上下滚照常；
/// 起来那一刻 cancelsTouchesInView 把这次触摸从按钮上收走，松手不会再算一次点按（DeletePick.tapEaten 另外也挡了一道）。
final class DeletePress: UILongPressGestureRecognizer, UIGestureRecognizerDelegate {
    /// 起手那一行的回调
    private var onMove: (@MainActor (UUID) -> Void)?
    private var onEnd: (@MainActor () -> Void)?
    private weak var list: UICollectionView?
    private var link: CADisplayLink?
    private var speed: CGFloat = 0
    private var lastID: UUID?
    private var scrollWas = true
    private var active = false

    static func on(_ cv: UICollectionView) -> DeletePress {
        if let g = cv.gestureRecognizers?.first(where: { $0 is DeletePress }) as? DeletePress { return g }
        let g = DeletePress(target: nil, action: nil)
        g.list = cv
        g.minimumPressDuration = 0.4
        g.cancelsTouchesInView = true
        g.delegate = g
        g.addTarget(g, action: #selector(DeletePress.handle))
        cv.addGestureRecognizer(g)
        return g
    }

    private func rowID(at p: CGPoint) -> UUID? {
        guard let cv = list else { return nil }
        return RowTagView.pickID(in: cv, at: p)
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === self, let cv = list else { return true }
        if cv.isDragging || cv.isDecelerating { return false }
        return rowID(at: location(in: cv)) != nil
    }

    /// 按钮自己的识别器照常跑（松手那一下由 cancelsTouchesInView 和 tapEaten 挡掉）；拖动类的（上下滚、左右滑）不能跟长按一起
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        !(other is UIPanGestureRecognizer)
    }

    @objc private func handle() {
        guard let cv = list else { return }
        switch state {
        case .began:
            guard let hit = RowTagView.pickRow(in: cv, at: location(in: cv)), let begin = hit.tag.begin else { return }
            let id = hit.id
            active = true
            lastID = id
            onMove = hit.tag.move
            onEnd = hit.tag.end
            scrollWas = cv.isScrollEnabled
            cv.isScrollEnabled = false
            begin(id)
            startLink()
        case .changed:
            guard active else { return }
            follow()
        default:
            guard active else { return }
            active = false
            stopLink()
            cv.isScrollEnabled = scrollWas
            lastID = nil
            onEnd?()
            onMove = nil
            onEnd = nil
        }
    }

    /// 手指到了哪条：选上那一段；离列表上下边缘 80 点以内，越靠边滚得越快
    private func follow() {
        guard let cv = list else { return }
        let p = location(in: cv)
        pick(p)
        let y = p.y - cv.contentOffset.y
        let h = cv.bounds.height
        let edge: CGFloat = 80
        if y < edge { speed = -min(edge, edge - y) / 6 }
        else if y > h - edge { speed = min(edge, y - (h - edge)) / 6 }
        else { speed = 0 }
    }

    private func pick(_ p: CGPoint) {
        guard let id = rowID(at: p), id != lastID else { return }
        lastID = id
        onMove?(id)
    }

    private func startLink() {
        link?.invalidate()
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
        speed = 0
    }

    @objc private func tick() {
        guard speed != 0, let cv = list else { return }
        let top = -cv.adjustedContentInset.top
        let bottom = max(top, cv.contentSize.height + cv.adjustedContentInset.bottom - cv.bounds.height)
        let y = min(max(cv.contentOffset.y + speed, top), bottom)
        guard y != cv.contentOffset.y else { return }
        cv.contentOffset.y = y
        pick(location(in: cv))
    }
}

// ---------------------------------------------------------------- 沿左边那一条划选（135）
/// 批量选开着时，从左边那一条（圆圈那列连同纸条左边，离格子左边 stripWidth 点以内）按下、往上往下划：
/// 起手那条没选，划过的都选上；起手那条选了，划过的都取消（DeletePick.sweepBegan 定）。划到上下边缘，列表自己往那边滚，接着选。
/// 跟 133 的长按、点按、左右滑、上下滚怎么不打架：
/// - 没在批量选、或者手指没落在左边那一条上：手指一落下它就作废（touchesBegan 里直接 failed），别的识别器一点不等它；
/// - 列表自己的上下滚要等它作废才动（require(toFail:)）；落在左边那一条上、手指横着走，它也作废，照旧滚；
/// - 它起来了，cancelsTouchesInView 把这次触摸从按钮上收走，松手不算点；长按手指一动超过 10 点自己就作废了。
final class DeleteSweep: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    /// 左边那一条多宽：行左边距 12 + 圆圈 22 + 间距 10 + 纸条左边距 6 + 小木钉 22 = 72，多给 4 点
    static let stripWidth: CGFloat = 76
    var selecting = false
    /// 起手那一行的回调
    private var onMove: (@MainActor (UUID) -> Void)?
    private var onEnd: (@MainActor () -> Void)?
    private weak var list: UICollectionView?
    private var link: CADisplayLink?
    private var speed: CGFloat = 0
    private var lastID: UUID?
    private var active = false

    static func on(_ cv: UICollectionView) -> DeleteSweep {
        if let g = cv.gestureRecognizers?.first(where: { $0 is DeleteSweep }) as? DeleteSweep { return g }
        let g = DeleteSweep(target: nil, action: nil)
        g.list = cv
        g.maximumNumberOfTouches = 1
        g.cancelsTouchesInView = true
        g.delegate = g
        g.addTarget(g, action: #selector(DeleteSweep.handle))
        cv.addGestureRecognizer(g)
        cv.panGestureRecognizer.require(toFail: g)
        return g
    }

    /// 这一点落在哪一行的左边那一条上（不在左边那一条上、空白处、组标题：nil）
    private func stripRow(at p: CGPoint) -> UUID? { stripTag(at: p)?.pickID }

    private func stripTag(at p: CGPoint) -> RowTagView? {
        guard let cv = list, let cell = RowTagView.cell(in: cv, at: p), p.x - cell.frame.minX < Self.stripWidth,
              let t = RowTagView.find(in: cell), t.pickID != nil else { return nil }
        return t
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard state == .possible else { return }
        guard selecting, let cv = list, let t = touches.first, stripRow(at: t.location(in: cv)) != nil else {
            state = .failed
            return
        }
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === self else { return true }
        guard selecting, let cv = list else { return false }
        let tr = translation(in: cv)
        guard abs(tr.y) >= abs(tr.x) else { return false }                 // 横着走：不是划选
        let start = CGPoint(x: location(in: cv).x - tr.x, y: location(in: cv).y - tr.y)
        return stripRow(at: start) != nil
    }

    @objc private func handle() {
        guard let cv = list else { return }
        switch state {
        case .began:
            let tr = translation(in: cv)
            let p = location(in: cv)
            guard let tag = stripTag(at: CGPoint(x: p.x - tr.x, y: p.y - tr.y)), let id = tag.pickID, let begin = tag.sweepBegin else { return }
            active = true
            lastID = id
            onMove = tag.sweepMove
            onEnd = tag.end
            begin(id)
            startLink()
            follow()
        case .changed:
            guard active else { return }
            follow()
        default:
            guard active else { return }
            active = false
            stopLink()
            lastID = nil
            onEnd?()
            onMove = nil
            onEnd = nil
        }
    }

    /// 手指到了哪条：起手那条到这一条都选上（或取消）；离列表上下边缘 80 点以内，越靠边滚得越快
    private func follow() {
        guard let cv = list else { return }
        let p = location(in: cv)
        pick(p)
        let y = p.y - cv.contentOffset.y
        let h = cv.bounds.height
        let edge: CGFloat = 80
        if y < edge { speed = -min(edge, edge - y) / 6 }
        else if y > h - edge { speed = min(edge, y - (h - edge)) / 6 }
        else { speed = 0 }
    }

    private func pick(_ p: CGPoint) {
        guard let cv = list, let id = RowTagView.pickID(in: cv, at: p), id != lastID else { return }
        lastID = id
        onMove?(id)
    }

    private func startLink() {
        link?.invalidate()
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
        speed = 0
    }

    @objc private func tick() {
        guard speed != 0, let cv = list else { return }
        let top = -cv.adjustedContentInset.top
        let bottom = max(top, cv.contentSize.height + cv.adjustedContentInset.bottom - cv.bounds.height)
        let y = min(max(cv.contentOffset.y + speed, top), bottom)
        guard y != cv.contentOffset.y else { return }
        cv.contentOffset.y = y
        pick(location(in: cv))
    }
}

// ---------------------------------------------------------------- 右滑扔（160）
/// 往右拖一行：这一行跟着手指走，左边露出红底、垃圾桶、「扔」；过了一行宽的一半（SwipeTrash.line）轻震一下，垃圾桶从停在最左边
/// 改成跟着这一行左边走，一看就知道松手就扔；拖回线内再震一下。松手：线外这一行往右飞出去、收起（扔了干什么看那一行的 trash：
/// 便签是 app.delete，废纸篓留 3 天、底下撤销照旧）；线内弹回原位。系统的 swipeActions 定不了这条线，所以挂在 UICollectionView 上：
/// - 只认往右、横比竖多、走过几点的拖（gestureRecognizerShouldBegin）；斜着往下、往左（系统的左滑）它都作废；
/// - 批量选里不认（左边那一条的划选照旧）；某条左滑开着（系统的置顶、小耳机露着）不认，让系统把它收回去；
/// - 列表的上下滚等它作废再动（require(toFail:)，跟 135 一样）；它起来了 cancelsTouchesInView，松手不算点；
/// - 起来了别的手势都让它（默认不同时认）：长按（手指一动就作废）、系统的左滑都不动。
final class DeleteSwipe: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    var selecting = false
    private weak var list: UICollectionView?
    private weak var cell: UICollectionViewCell?
    /// 起手那一行的扔法、红底的字、边距
    private var onTrash: (@MainActor () -> Void)?
    private var title = ""
    private var insets = UIEdgeInsets(top: 5, left: 12, bottom: 5, right: 12)
    private var track = SwipeTrash(width: 1)
    private var back: SwipeBack?
    /// 起手时那一格的位置（有了 transform 以后 frame 就不准了）
    private var home = CGRect.zero
    private let buzz = UIImpactFeedbackGenerator(style: .medium)

    static func on(_ cv: UICollectionView) -> DeleteSwipe {
        if let g = cv.gestureRecognizers?.first(where: { $0 is DeleteSwipe }) as? DeleteSwipe { return g }
        let g = DeleteSwipe(target: nil, action: nil)
        g.list = cv
        g.maximumNumberOfTouches = 1
        g.cancelsTouchesInView = true
        g.delegate = g
        g.addTarget(g, action: #selector(DeleteSwipe.handle))
        cv.addGestureRecognizer(g)
        cv.panGestureRecognizer.require(toFail: g)
        return g
    }

    /// 有一条左滑开着：系统把那一格的内容往左推开了（行里垫的 RowTagView 跑到了它自己左边距的左边）。
    /// 11-25 CI：先前看「类名带 SwipeAction 的视图露着」不行——SwiftUI 的列表平时就挂着那些视图，一直当成开着，右拖从来起不了手
    static func swipeOpen(_ cv: UICollectionView) -> Bool {
        for c in cv.visibleCells {
            guard let tag = RowTagView.find(in: c) else { continue }
            if tag.convert(tag.bounds, to: c).minX < tag.insets.left - 8 { return true }
        }
        return false
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === self, let cv = list else { return true }
        let tr = translation(in: cv)
        let open = Self.swipeOpen(cv)
        guard SwipeTrash.begins(dx: Double(tr.x), dy: Double(tr.y), selecting: selecting, swipeOpen: open) else {
            debug(String(format: "no: dx %.0f dy %.0f sel %d open %d", tr.x, tr.y, selecting ? 1 : 0, open ? 1 : 0))
            return false
        }
        let p = location(in: cv)
        guard let c = RowTagView.cell(in: cv, at: CGPoint(x: p.x - tr.x, y: p.y - tr.y)), let tag = RowTagView.find(in: c),
              let trash = tag.trash else { debug("no: cell"); return false }
        take(c, tag)
        onTrash = trash
        debug("begin")
        return true
    }

    private func take(_ c: UICollectionViewCell, _ tag: RowTagView) {
        cell = c
        title = tag.trashTitle
        insets = tag.insets
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        debug("touch")
    }

    /// UI 测试看得到的一行（只在 -YiyeDemo 下）：这个识别器最近一次为什么起 / 不起手
    private static var tag: UILabel?
    private func debug(_ why: String) {
        guard UserDefaults.standard.bool(forKey: "YiyeDemo"), let w = list?.window else { return }
        if Self.tag == nil || Self.tag?.window !== w {
            let l = UILabel(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
            l.alpha = 0.02
            l.isUserInteractionEnabled = false
            l.accessibilityIdentifier = "swipe.debug"
            w.addSubview(l)
            Self.tag = l
        }
        Self.tag?.text = why
        Self.tag?.accessibilityLabel = why
    }

    /// 截图用（Demo 画面 swipe-in / swipe-out）：第二行停在拖到一半（YiyeSwipeDemo = 一行宽的几成）的样子
    private var demoDone = false
    func demoOnce() {
        let f = UserDefaults.standard.double(forKey: "YiyeSwipeDemo")
        guard f > 0, !demoDone else { return }
        demoDone = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, let cv = self.list else { return }
            let cells = cv.visibleCells.filter { RowTagView.find(in: $0)?.pickID != nil }.sorted { $0.frame.minY < $1.frame.minY }
            guard cells.count > 1, let tag = RowTagView.find(in: cells[1]) else { return }
            let c = cells[1]
            self.take(c, tag)
            self.home = c.frame
            self.track = SwipeTrash(width: Double(c.bounds.width))
            let b = SwipeBack(title: self.title)
            cv.insertSubview(b, belowSubview: c)
            self.back = b
            self.follow(c, c.bounds.width * CGFloat(f))
        }
    }

    /// 列表自己的左右滑（系统 swipeActions 的拖动）也会接右拖（11-25 CI：它先接走了，什么都不干，松手还算成点开）：
    /// 别的拖动类手势都等它先作废。往左、往下、批量选里、左滑开着，它一走动就作废，系统的照常；135 自己的不等它
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        g === self && other is UIPanGestureRecognizer && !(other is DeleteSweep) && other !== self
    }

    @objc private func handle() {
        guard let cv = list, let c = cell else { return }
        let dx = max(0, translation(in: cv).x)
        switch state {
        case .began:
            c.transform = .identity
            home = c.frame
            track = SwipeTrash(width: Double(c.bounds.width))
            buzz.prepare()
            back?.removeFromSuperview()
            let b = SwipeBack(title: title)
            cv.insertSubview(b, belowSubview: c)
            back = b
            follow(c, dx)
        case .changed:
            follow(c, dx)
        case .ended:
            debug(String(format: "ended dx %.0f of %.0f", dx, c.bounds.width))
            if track.release(Double(dx)) { flyOut(c) } else { snapBack(c) }
        default:
            snapBack(c)
        }
    }

    /// 这一行跟着手指走；红底从这一行原来的左边一直铺到它现在的左边；过线、回线各轻震一下
    private func follow(_ c: UICollectionViewCell, _ dx: CGFloat) {
        if track.move(Double(dx)) != .none { buzz.impactOccurred(); buzz.prepare() }
        c.transform = CGAffineTransform(translationX: dx, y: 0)
        back?.place(in: home, insets: insets, dx: dx, track: track)
    }

    private func flyOut(_ c: UICollectionViewCell) {
        let run = onTrash, w = c.bounds.width, b = back, h = home, ins = insets
        back = nil
        cell = nil
        onTrash = nil
        UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseIn]) {
            c.transform = CGAffineTransform(translationX: w + 40, y: 0)
            b?.place(in: h, insets: ins, dx: w + 40, track: self.track)
        } completion: { _ in
            run?()
            UIView.animate(withDuration: 0.25) { b?.alpha = 0 } completion: { _ in b?.removeFromSuperview() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { c.transform = .identity }   // 这一格收起以后会被别的行拿去用
        }
    }

    private func snapBack(_ c: UICollectionViewCell) {
        let b = back, h = home, ins = insets
        back = nil
        cell = nil
        onTrash = nil
        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0) {
            c.transform = .identity
            b?.place(in: h, insets: ins, dx: 0, track: self.track)
        } completion: { _ in b?.removeFromSuperview() }
    }
}

/// 右滑时这一行后面露出来的红底：垃圾桶 + 「扔」。矮的行（听力的组标题）垃圾桶和字排成一横
final class SwipeBack: UIView {
    private let icon = UIImageView(image: UIImage(systemName: "trash.fill"))
    private let label = UILabel()
    private let iconW: CGFloat = 64

    init(title: String) {
        super.init(frame: .zero)
        backgroundColor = .systemRed
        layer.cornerRadius = 6
        clipsToBounds = true
        isUserInteractionEnabled = false
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        label.text = title
        label.textColor = .white
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textAlignment = .center
        addSubview(icon)
        addSubview(label)
        accessibilityIdentifier = "swipe.back"
    }

    required init?(coder: NSCoder) { fatalError() }

    /// cell：那一格原来的位置（没挪的）；insets：那一行的边距；dx：这一行往右挪了多少。红底从这一行原来的左边铺到它现在的左边
    func place(in cell: CGRect, insets: UIEdgeInsets, dx: CGFloat, track: SwipeTrash) {
        frame = CGRect(x: cell.minX + insets.left, y: cell.minY + insets.top, width: max(0, dx),
                       height: max(0, cell.height - insets.top - insets.bottom))
        let x = CGFloat(track.iconX(Double(dx), iconWidth: Double(iconW)))
        let midY = bounds.height / 2
        if bounds.height < 44 {
            icon.frame = CGRect(x: x + 6, y: midY - 7, width: 14, height: 14)
            label.frame = CGRect(x: x + 22, y: midY - 9, width: iconW - 22, height: 18)
            label.textAlignment = .left
        } else {
            icon.frame = CGRect(x: x + (iconW - 22) / 2, y: midY - 20, width: 22, height: 22)
            label.frame = CGRect(x: x, y: midY + 4, width: iconW, height: 18)
            label.textAlignment = .center
        }
    }
}
