import SwiftUI
import SwiftData
import UserNotifications

@main
struct YiyeApp: App {
    @State private var app = AppModel.shared
    @Environment(\.scenePhase) private var phase

    // 484：得在启动完之前接上，从通知冷启动才收得到
    init() { UNUserNotificationCenter.current().delegate = NoticeTap.shared }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .modelContainer(app.container)
                .environment(\.locale, app.lang.locale)
                .preferredColorScheme(app.demo?.forcedScheme ?? app.appearance.scheme)
                .onChange(of: phase) { _, p in
                    app.scenePhase(p)
                    if p == .active { app.appearance.apply() }
                    if p == .background { DoveModel.shared.wipeKey() }      // 128：钥匙不在后台的内存里留着
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        @Bindable var dove = DoveModel.shared
        @Bindable var remote = RemoteModel.shared
        @Bindable var bots = BotsModel.shared
        @Bindable var trans = TransDesk.shared
        NavigationStack(path: $app.path) {
            ListScreen()
                .navigationDestination(for: Route.self) { r in
                    switch r {
                    case .editor(let id): EditorScreen(noteID: id)
                    case .settings: SettingsScreen().hangScreen("设置")
                    case .report: ReportScreen().hangScreen("汇报")
                    }
                }
        }
        .tint(Color(uiColor: Ink.accent))
        .frame(maxWidth: Narrow.demo ? 375 : .infinity)                                            // 157 截图：限宽 375 看小屏挤不挤
        .overlay(alignment: .bottom) { ToastView() }
        .overlay(alignment: .top) { CallBar() }                                                     // 139 打电话式
        .overlay { if app.busy != nil { BusyOverlay() } }
        .fullScreenCover(item: $app.voiceTarget) { target in RecorderScreen(target: target) }
        .background {
            Color.clear.fullScreenCover(item: $app.listening) { o in PlaylistScreen(open: o) }
        }
        .background { Color.clear.sheet(isPresented: $dove.open) { DoveSheet() } }                 // 128 飞鸽传书
        .background { Color.clear.sheet(item: $dove.secret) { c in SecretCardView(card: c) } }    // 128 特勤局机密文件
        .background { Color.clear.fullScreenCover(isPresented: $bots.open) { BotsSheet() } }       // 250 机器人（330 起整页盖满，跟听力一样）
        .background { Color.clear.fullScreenCover(isPresented: $remote.open) { RemoteSheet() } }   // 172 遥控（240 起盖满整屏）
        .background { Color.clear.fullScreenCover(isPresented: $trans.open) { TransScreen() } }    // 388 翻译
        .modifier(BookCover())                                                                     // 427 简写资料
        .modifier(PoolCover())                                                                     // 463 认知化粪池
        .modifier(QuquCover())                                                                     // 503 斗蛐蛐
        .task {                                                                                    // 截图、UI 测试用
            if let s = app.demo?.screen, ["shutong", "shutong-confirm", "shutong-slip", "shutong-tell", "shutong-links", "guide", "askok", "shutong-quiet"].contains(s) {
                app.started()
                try? await Task.sleep(nanoseconds: 400_000_000)
                if s == "shutong-quiet" { AutoRead.shared.on = false }                     // 425：喇叭关着的样子
                ShutongModel.shared.demo(s == "shutong-quiet" ? "shutong" : s)
            }
        }
        .task {                                                                                    // 截图用
            if let s = app.demo?.screen, ["dove", "dove-done", "secret"].contains(s) { DoveModel.shared.demo(s) }
        }
        .task {                                                                                    // 250 UI 测试：名单、从提醒进群
            if let s = app.demo?.screen, ["bots", "link-group", "link-eye", "talk-listen", "heavy", "heavy-link", "shidu", "shidu-fresh"].contains(s) {
                app.started()
                try? await Task.sleep(nanoseconds: 800_000_000)
                if s == "link-eye" || s == "talk-listen" {
                    BotsModel.shared.demoEye()
                } else if s.hasPrefix("shidu") {
                    BotsModel.shared.demoShidu(fresh: s == "shidu-fresh")                                                       // 287：Song 发消息卡死的那个窗
                    ShutongModel.shared.lines = HeavyDemo.scribe(app.lang.isZh)                                                         // 252：掌眼寄来带图的几句
                } else if s.hasPrefix("heavy") {
                    BotsModel.shared.demoHeavy()                                                       // 265：跟真的一样重的窗口
                    ShutongModel.shared.lines = HeavyDemo.scribe(app.lang.isZh)
                } else {
                    BotsModel.shared.demoSeed()
                }
                if s == "heavy-link", let u = URL(string: "yiye://bot?id=\(HeavyDemo.bot)&msg=zh20") {        // 265：提醒指着老的一条
                    app.openLink(u)
                } else if s == "bots" || s == "heavy" || s.hasPrefix("shidu") {
                    BotsModel.shared.showList()
                } else if let u = URL(string: s == "talk-listen" ? "yiye://bot?id=bdemoeye1" : s == "link-eye" ? "yiye://bot?id=bdemoeye1&msg=zdemo1" : "yiye://group?id=gdemo0001") {
                    app.openLink(u)
                }
                if s == "talk-listen" {                                                            // 426：话筒正在听的样子
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    TapTalk.shared.fake()
                }
            }
        }
        .task {                                                                                    // 204 UI 测试：装作从提醒点进来
            if let s = app.demo?.screen, ["link-shutong", "link-todo"].contains(s) {
                app.started()
                try? await Task.sleep(nanoseconds: 800_000_000)
                BarkModel.shared.demoLink(s)
            }
        }
        .onOpenURL { url in
            if url.isFileURL { BookDesk.shared.addShared(url) } else { app.openLink(url) }      // 427：「用 ONE 打开」一本书
        }                                                            // 204：Bark 提醒点进来
        .onAppear { app.started() }
    }
}

/// 隐藏了系统导航栏以后，左边缘右滑返回照样能用
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

/// 427 简写资料：盖满的那一页。单独成一块：RootView 的 body 里再叠一层 background，编译器会算不过来
struct BookCover: ViewModifier {
    @Bindable private var book = BookDesk.shared

    func body(content: Content) -> some View {
        content.background { Color.clear.fullScreenCover(isPresented: $book.open, onDismiss: { book.dismissed() }) { BookScreen().hangScreen("简写资料") } }
    }
}
