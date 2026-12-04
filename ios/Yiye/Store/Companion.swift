import AVFoundation
import Network
import Observation
import UIKit
import YiyeKit

/// 陪玩模式（pc-butler 施工单 100，Song 11-24 10:07）：
/// 「像游戏陪玩那样，打开以后它能实时读我的屏幕，然后可以实时问它问题，它可以实时做出反馈」「主要是一些英文内容，我不太看得懂」。
/// - 104（Song 11-24）：没有「陪玩模式」开关了。工具栏耳机右边一个小图标，点一下弹苹果的直播面板选一叶笺（苹果规定这一下要人点）；开了直播就算开，停了直播就算关。之后全自动。
/// - 直播开着就在后台听（后台音频）：本机按音量判断开口、说完（停 0.8 秒），这一句录成 16 kHz 单声道 WAV（开口前 0.3 秒一起要，最长 20 秒），
///   录音走信箱（两头加密）交给大管家；大管家用本机 SenseVoice 认字、看图答话、配好音回来，直接放（别的 App 的声音压低）。
/// - 108（Song 11-24 12:20 选 A）：不用苹果听写了。出错就说：凡是会让「他说了话却什么都不发生」的地方，都弹一行字、念出哪一步坏了，小圆点变红。
///   开听那一下「叮」一声。小圆点：在听绿，判到他在说绿色一闪一闪，等大管家橙，出错红。每次开听体检一次，工具箱「陪玩」下面显示，也寄给大管家记日志。
/// - 截到的屏幕只取开口那一刻的一帧，录音、截图只交自己的大管家，都不存。
/// - 107 深聊：陪玩开着锁屏（系统停了直播）话筒不撒手，转深聊；工具箱「深聊」一格亮屏时直接进。不截屏，说完停 1.5 秒算一句，每一句录音寄给大管家，
///   大管家认完字判是不是在问它（127：不用喊「大管家」）；收到了回一封 ack，手机马上「嗯」一声（273：之前一收到信先回 got，想的时候每 20 秒「嘀」，没回成嘟嘟两声再说原因，见 YiyeKit DeepBeat）；想好了回口语版 mp3 + 完整文字，
///   到了就念（他正说着就等他说完），完整文字存成「深聊」文件夹里的一条便签。说「结束」、再点一下「深聊」、30 分钟一句没问：退出，撒手话筒。
/// - 117（Song 11-24 14:02–14:54，照掌机那套「语音陪玩」）：
///   不聋：来电、闹钟、Siri、别的 App 出声、蓝牙耳机连上断开、媒体服务重置，话筒被系统停了自动整个重开；15 秒一次看话筒还有没有声音进来，
///   没了也重开；重开不了念出来、变红。边说边传：判到他开口就先去取那一刻的截图、先寄出去，说完只寄录音。边想边说：大管家一句一句寄回来，
///   到一句放一句。插嘴：放回答时也判开口（更响、更长才算）；声纹建好以前够响够长就停，建好以后先把头 1 秒寄去对声纹，是他才停。
///   一个嗓子：手机自己念的固定的话都是随 App 带的晓晓录音。陪玩开着每 4 分钟敲一下大管家（大脑不下班），关了陪玩说一声（这一场结束）。
/// - 139 打电话式（Song 11-25 07:56）：Siri / 捷径「叫大管家」接通（嘟一声），就是深聊那套；说「挂掉」「拜拜」就挂，
///   嘟嘟两声、撒手话筒、放掉会话，别家的歌自己接着放。电话耳朵不跟别家的声音混（歌停）、戴蓝牙耳机用耳机的麦。
///   挂的时候还在等的回答不扔：到了存进深聊，下次接通先提一句。锁着屏接通过一次，就开「答完 60 秒没话自己挂」。
/// - 271（Song 11-30 11:37 全走大脑）：挂不挂由大管家判（回 end 手机才挂）；连不上它才在手机上认挂断词，念「大管家连不上，
///   先按老办法听」。设置里关掉「挂电话听大管家的」回到手机先认。
@MainActor @Observable
final class Companion {
    typealias Phase = CompanionPhase

    fileprivate(set) var phase: Phase = .off
    /// 直播扩展在跑（回环口子能连上）
    fileprivate(set) var live = false
    /// 上一问从说完到出声几秒
    private(set) var lastTotal: Double?
    /// 这一问哪一步出了错（念过了）：小圆点红，到他下次开口
    fileprivate(set) var alert: CompanionTrouble?
    /// 体检那一行（工具箱「陪玩」下面）
    private(set) var healthLine: String?
    /// 上一句大管家认出来的字（工具箱「陪玩」下面，听歪了一眼看得出来）。只在内存里
    fileprivate(set) var lastHeard: String?
    /// 117：声纹攒到哪了（工具箱「陪玩」下面）
    fileprivate(set) var voiceprintLine: String?

    var light: CompanionLight? { CompanionLight.of(phase, alert: alert != nil) }
    /// 在深聊（107）
    fileprivate(set) var deep = false

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored private let bell = LiveBell()
    @ObservationIgnored private let mouth = AVSpeechSynthesizer()
    @ObservationIgnored fileprivate var lineMouth: AVAudioPlayer?
    @ObservationIgnored fileprivate var ear: Ear?
    @ObservationIgnored fileprivate var current: String?
    @ObservationIgnored fileprivate var clock: LookClock?
    @ObservationIgnored fileprivate var prev: [String: Double] = [:]
    @ObservationIgnored fileprivate var shorts = 0
    @ObservationIgnored fileprivate var probeTimer: Timer?
    @ObservationIgnored fileprivate var startedAt: Date?
    @ObservationIgnored fileprivate var batteryAtStart: Float?
    // 117
    @ObservationIgnored fileprivate var parts = PartQueue()
    @ObservationIgnored fileprivate var doneTotal: Int?
    @ObservationIgnored fileprivate var doneTiming: [String: Double] = [:]
    @ObservationIgnored fileprivate var statsLater = false
    @ObservationIgnored fileprivate var gear = 1
    @ObservationIgnored fileprivate var deadline: Date?
    @ObservationIgnored fileprivate var preID: String?
    @ObservationIgnored fileprivate var preState: PreState = .none
    @ObservationIgnored fileprivate var pingTimer: Timer?
    @ObservationIgnored fileprivate var whoID: String?
    @ObservationIgnored fileprivate var vpReady = false
    /// 170：管这一场的耳朵（开、该重开才重开、开不起来再试、回声消除的退路、一分钟里重开太多回就停）
    @ObservationIgnored fileprivate var keeper: EarKeeper<Ear>?
    /// 170：这一回重开好了要不要说一声「话筒刚才断了，又接上了」
    @ObservationIgnored fileprivate var tellBack = false
    /// 在开 / 在重开耳朵
    fileprivate var rebuilding: Bool { keeper?.busy ?? false }
    // 107 深聊
    @ObservationIgnored fileprivate var topic = DeepTopic()
    @ObservationIgnored fileprivate var limiter = TroubleLimiter()
    @ObservationIgnored fileprivate var deepSent: Set<String> = []
    @ObservationIgnored fileprivate var deepWaiting: String?
    @ObservationIgnored fileprivate var deepIdle: Timer?
    /// 273 心跳：寄出去等回执、「嗯」了等回答的账；每秒看一眼
    @ObservationIgnored fileprivate var beat = DeepBeat()
    @ObservationIgnored fileprivate var beatTimer: Timer?
    @ObservationIgnored fileprivate var pending: (ButlerResult, Data?)?
    @ObservationIgnored fileprivate var lockAt: Date?
    @ObservationIgnored fileprivate var cutByCall = false
    @ObservationIgnored fileprivate var observers: [NSObjectProtocol] = []
    // 139 打电话式
    /// 在打电话（「叫大管家」接通的）
    fileprivate(set) var callOn = false
    /// 139 秒数：说完到第一声、说「挂掉」到挂断（工具箱「陪玩」下面一行）
    fileprivate(set) var callTimes: String?
    @ObservationIgnored fileprivate var line = CallLine(idleOn: false)
    @ObservationIgnored fileprivate var carried: Set<String> = []
    @ObservationIgnored fileprivate var callTimer: Timer?
    @ObservationIgnored fileprivate let reader = ClipReader()
    @ObservationIgnored fileprivate var hangWho: (id: String, done: (Bool) -> Void)?
    @ObservationIgnored fileprivate var heldOff = false
    @ObservationIgnored fileprivate var lastSpokeEnd: Double?
    @ObservationIgnored fileprivate var firstSound: Double?
    @ObservationIgnored fileprivate var demoSays: [String] = []
    // 271 挂不挂听大脑的：寄出去等下文的账；那几句的录音（连不上时认挂断词、大脑叫挂时对一下是不是他）
    @ObservationIgnored fileprivate var judge = CallJudge()
    @ObservationIgnored fileprivate var heldClips: [String: (wav: Data, spokeEnd: Double)] = [:]
    /// 正在念「大管家连不上」、念完就挂（0 = 没有）
    @ObservationIgnored fileprivate var hangingAfter = 0
    @ObservationIgnored fileprivate var hangCount = 0

    enum After { case nothing, listen, stop }
    /// 117：开口那一刻的截图先寄了没有
    enum PreState { case none, pending, sent, failed(CompanionTrouble) }

    /// 开着陪玩、在听（170：在重开耳朵也算）：后台也别断信箱
    var holdsButler: Bool { ear != nil || keeper != nil }

    /// 170 诊断：现在是哪个入口
    var diagEntry: EarDiag.Entry { callOn ? .call : deep ? .deep : (ear != nil || keeper != nil) ? .companion : .none }

    func setUp() {
        bell.onRing = { [weak self] name in self?.ring(name) }
        Task { await probe() }          // 开 app 时直播要是已经在跑，接着听
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lockAt = Date() }            // 锁屏了：接下来直播停，是锁屏停的
        })
        observers.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.becameActive() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let raw = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) ?? 0
            let began = AVAudioSession.InterruptionType(rawValue: raw) == .began
            MainActor.assumeIsolated { self?.interrupted(began: began) }
        })
        // 117 不聋：换了耳机（蓝牙连上、断开）、媒体服务重置
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            let raw = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) ?? 0
            MainActor.assumeIsolated { self?.routeChanged(raw) }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildEar("媒体服务重置", tell: true) }
        })
    }

    // ---------------------------------------------------------------- 直播在不在
    private func ring(_ name: String) {
        heldOff = false                                   // 139：直播重开 / 停了，挂电话时的「整个陪玩都停」作废
        if name == LiveWire.started {
            live = true
            Task {
                _ = await LiveLink.fetch("hello")          // 先把口子认领下来
                self.startListening()
            }
        } else if name == LiveWire.stopped {
            liveGone()
        }
    }

    private func probe() async {
        // 117 不聋：话筒还在不在出声（引擎停了、15 秒里一块声音都没进来）：整个重开
        if let ear, !rebuilding, !ear.healthy() {
            rebuildEar("话筒没声音了", tell: true)
        }
        let r = await LiveLink.fetch("hello")
        if case .down = r {
            if deep { live = false; return }            // 深聊不看直播
            if live || ear != nil || keeper != nil { liveGone() }
            return
        }
        live = true
        if ear == nil, keeper == nil, !heldOff { startListening() }      // 139：陪玩开着时说了挂断词：整个陪玩停，直播还开着也不自己接着听
    }

    private func liveGone() {
        live = false
        if deep { return }                              // 深聊里直播停了不管
        if ear != nil, locking {                        // 锁屏把直播停了：话筒不撒手，转深聊（107）
            beginDeep()
            return
        }
        stopListening()
        phase = .off
        alert = nil
    }

    /// 刚锁屏（或者正锁着）
    private var locking: Bool {
        if !UIApplication.shared.isProtectedDataAvailable { return true }
        if let t = lockAt, Date().timeIntervalSince(t) < 15 { return true }
        return false
    }

    // ---------------------------------------------------------------- 听
    fileprivate func startListening(deep wantDeep: Bool = false, call: Bool = false) {
        guard ear == nil, keeper == nil, let app, app.demo == nil else { return }
        Task {
            guard await AVAudioApplication.requestRecordPermission() else {
                self.healthLine = CompanionHealth(mic: false, live: self.live, mail: app.butler.relayUp, noise: nil, echo: false).line
                return self.fail(.noMic, app.lang.t("companion.noMic"))
            }
            guard self.ear == nil, self.keeper == nil, self.live || wantDeep else { return }
            // 170：开耳朵在后台队列上做（不卡界面）；开不起来隔一会再试，最多 3 次，回声消除开不了就不开
            let k = self.makeKeeper(call: call)
            self.keeper = k
            let ear: Ear
            do {
                ear = try await k.open()
            } catch {
                guard self.keeper === k else { return }         // 开到一半被关了
                self.keeper = nil
                Ear.releaseSession()
                let detail = EarText.detail(error)
                EarText.log("开话筒", detail)
                EarDiagSender.shared.send(EarDiag(kind: .failed, entry: wantDeep ? (call ? .call : .deep) : .companion,
                                                  line: "开话筒：\(detail)", code: (error as NSError).code, rebuilds: 0, ignored: 0,
                                                  echo: !k.rules.echoOff))
                return self.fail(.earFailed, detail)
            }
            guard self.keeper === k else { Ear.release(ear); return }
            self.ear = ear
            self.phase = .listening
            self.alert = nil
            self.startedAt = Date()
            self.shorts = 0
            UIDevice.current.isBatteryMonitoringEnabled = true
            self.batteryAtStart = UIDevice.current.batteryLevel
            self.app?.butler.start()
            if wantDeep {
                self.beginDeep()
            } else {
                self.app?.butler.lookWarm()
            }
            if call {                                         // 139：电话接通了：嘟一声（不念长句）
                ear.beep(1)
                self.connected(companion: false)
            } else {
                ear.chime()                                   // 真正开始听了：叮
            }
            self.probeTimer?.invalidate()
            let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in Task { @MainActor in await self?.probe() } }
            RunLoop.main.add(t, forMode: .common)
            self.probeTimer = t
            self.armPing()
            // 体检：等底噪稳下来（门槛看最近 3 秒）再量
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if self.ear === ear { self.checkUp(ear) }
        }
    }

    /// 170：这一场的耳朵管家。开、撒手都在耳朵队列上；「配置变了」交给它判（刚开的头 1.5 秒不算、引擎还在跑不动）
    private func makeKeeper(call: Bool) -> EarKeeper<Ear> {
        let k = EarKeeper<Ear>(.init(make: { [weak self] echo in
            guard let self else { throw CancellationError() }
            return try await self.makeEar(call: call, echo: echo)
        }, release: { e, keep in
            await Ear.later { e.stop(keepSession: keep) }
        }, running: { $0.healthy(within: 1.0) }, startedAt: { $0.startedAt }))
        k.onRebuilding = { [weak self] _ in self?.ear = nil }
        k.onRebuilt = { [weak self] e, why, took in self?.rebuilt(e, why: why, took: took) }
        k.onGaveUp = { [weak self] why, err in self?.gaveUp(why, err) }
        return k
    }

    /// 一只耳朵：话筒、门槛、嘴。开不起来抛错（170：在耳朵队列上开）
    private func makeEar(call: Bool, echo: Bool) async throws -> Ear {
        let ear = Ear(call: call, echo: echo)
        ear.onStart = { [weak self] in Task { @MainActor in self?.heardStart() } }
        ear.onClip = { [weak self] wav, secs, peak, end in
            Task { @MainActor in self?.heard(wav, seconds: secs, peak: peak, spokeEnd: end) }
        }
        ear.onDrop = { [weak self] in Task { @MainActor in self?.dropped() } }
        ear.onBarge = { [weak self] in Task { @MainActor in self?.barge() } }
        ear.onProbe = { [weak self] wav in Task { @MainActor in self?.askWho(wav) } }
        ear.onLost = { [weak self, weak ear] why in
            Task { @MainActor in
                guard let self, let ear else { return }
                self.keeper?.configChanged(ear, why: why)        // 170：先等一等、看一眼，真停了才重开
            }
        }
        do {
            try await Ear.run { try ear.start() }
        } catch {
            await Ear.later { ear.stop(keepSession: true) }
            throw error
        }
        return ear
    }

    /// 117 不聋：话筒被系统停了，整个耳朵重开（后台也试：音频会话还是我们的）。重开不了：念出来、变红（深聊里照旧等亮屏提示）。
    /// 170：重开交给 keeper：换一只新的、开不起来隔一会再试（最多 3 次）、一分钟里重开太多回就停下报错，不再在主线程上转圈
    fileprivate func rebuildEar(_ why: String, tell: Bool) {
        guard let k = keeper, !k.busy, ear != nil else { return }
        tellBack = tell
        Task { await k.rebuild(why) }
    }

    /// 170：重开好了
    private func rebuilt(_ e: Ear, why: String, took: Double) {
        e.setDeep(deep)
        ear = e
        if phase == .speaking || phase == .hearing { phase = restPhase }
        if current != nil, phase != .asking { dropAnswer() }       // 放到一半被打断的回答不接着放了
        if tellBack { notice(.earBack) }
        tellBack = false
        if let k = keeper {
            EarDiagSender.shared.send(EarDiag(kind: .rebuilt, entry: diagEntry, line: why, rebuilds: k.rules.rebuilds,
                                              ignored: k.rules.ignored, echo: e.echo, took: took))
        }
    }

    /// 170：重开不成（3 次都开不起来，或者一分钟里重开太多回）：念出来、变红；错误码写全
    private func gaveUp(_ why: String, _ err: Error?) {
        let k = keeper
        let detail = err.map { EarText.detail($0) } ?? "一分钟里重开了 \(k?.rules.rebuilds ?? 0) 回还是不稳，先停了"
        EarText.log(why, detail)
        EarDiagSender.shared.send(EarDiag(kind: err == nil ? .gaveUp : .failed, entry: diagEntry, line: "\(why)：\(detail)",
                                          code: err.map { ($0 as NSError).code }, rebuilds: k?.rules.rebuilds ?? 0,
                                          ignored: k?.rules.ignored ?? 0, echo: !(k?.rules.echoOff ?? false)))
        if deep {
            cutByCall = true
            alert = .deepCut
            stopListening()
            phase = .failed(CompanionTrouble.deepCut.words)
        } else {
            fail(.earLost, "\(why)：\(detail)")
        }
    }

    private func routeChanged(_ raw: UInt) {
        guard ear != nil else { return }
        let reason = AVAudioSession.RouteChangeReason(rawValue: raw)
        guard reason == .newDeviceAvailable || reason == .oldDeviceUnavailable || reason == .override else { return }
        // 引擎多半自己会喊「配置变了」（onLost）；1.5 秒后再看一眼，话筒没声了就重开
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if let ear = self.ear, !self.rebuilding, !ear.healthy(within: 1.2) { self.rebuildEar("换了耳机", tell: false) }
        }
    }

    private func checkUp(_ ear: Ear) {
        guard let app else { return }
        let h = CompanionHealth(mic: true, live: live, mail: app.butler.relayUp, noise: ear.noise, echo: ear.echo)
        healthLine = h.line
        app.butler.lookCheck(h)
    }

    /// 117 陪玩开着大脑不下班：每 4 分钟敲一下大管家（深聊里不敲，深聊有自己的）
    private func armPing() {
        pingTimer?.invalidate()
        let t = Timer(timeInterval: 240, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.ear != nil, !self.deep else { return }
                self.app?.butler.lookWarm()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        pingTimer = t
    }

    fileprivate func stopListening() {
        callTimer?.invalidate()                           // 139
        callTimer = nil
        callOn = false
        probeTimer?.invalidate()
        probeTimer = nil
        pingTimer?.invalidate()
        pingTimer = nil
        if deep { dropDeep() }
        let k = keeper
        keeper = nil
        let old = k?.close() ?? ear                      // 170：在重开的那只也一起停
        ear = nil
        if let old { Ear.release(old) }
        if let id = current { app?.butler.forgetLook(id) }
        current = nil
        clock = nil
        parts = PartQueue()
        doneTotal = nil
        preID = nil
        preState = .none
        app?.butler.lookOff()                             // 117：这一场结束
        if UIApplication.shared.applicationState == .background { app?.butler.stop() }
    }

    /// 开不起来：停听、红点、弹一行、念出来
    private func fail(_ t: CompanionTrouble, _ detail: String) {
        stopListening()
        phase = .failed(t.words)
        if let app { app.show(app.lang.f("companion.failed", detail), seconds: 6) }
        say(t.words, after: .nothing)
    }

    private func heardStart() {
        if callOn { line.heard(now: Date()) }             // 139：他说话了，60 秒从头数
        if phase == .listening || (deep && phase == .asking) {
            phase = .hearing
            alert = nil
        }
        if !deep { sendPre() }
    }

    /// 117 边说边传：他一开口就去取这一刻的截图、先寄出去（这一问将来的 id 先定下来）
    fileprivate func sendPre() {
        guard live, let app else { preID = nil; preState = .none; return }
        let qid = UUID().uuidString
        preID = qid
        preState = .pending
        Task {
            let r = await LiveLink.fetch(qid)
            var trouble: CompanionTrouble?
            switch r {
            case .frame(let d):
                let path = ButlerRequest.lookPrePath(qid)
                let req = ButlerRequest.lookPre(id: UUID().uuidString, question: qid, image: path, at: ISOTime.string(Date()),
                                                app: ButlerService.appVersion)
                app.butler.lookPre(req, files: [path: d])
                if self.preID == qid { self.preState = .sent }
                return
            case .noFrame: trouble = .noFrame
            case .refused: trouble = .frameRefused
            case .down:
                self.live = false
                trouble = .liveDown
            }
            if let trouble {
                if self.preID == qid {
                    self.preState = .failed(trouble)
                } else if self.current == qid {
                    self.notice(trouble)                        // 这一问已经寄了（说是先寄了图）：少了图照样答，说一声
                }
            }
        }
    }

    /// 他说完了（或者那一下不算一句）：回到「在听」，深聊里在等回答的回到「等」
    fileprivate var restPhase: Phase { deep && deepWaiting != nil ? .asking : .listening }

    /// 太短的一下（咔哒、咳嗽）：不算一句，记个数跟下一封信走
    private func dropped() {
        shorts += 1
        if phase == .hearing { phase = current != nil ? .asking : restPhase }
        playPending()
    }

    // ---------------------------------------------------------------- 问
    private func heard(_ wav: Data, seconds: Double, peak: Double, spokeEnd: Double) {
        if deep { return heardDeep(wav, seconds: seconds, peak: peak, spokeEnd: spokeEnd) }
        guard ear != nil, let app else { return }
        let id = preID ?? UUID().uuidString               // 117：截图先寄的那一问就用那个 id
        let st = preState
        preID = nil
        preState = .none
        if let old = current {                           // 上一句还在等 / 还在放：不要了，它的账先记上
            app.butler.forgetLook(old)
            ear?.stopPlaying()
            finishStats()
            parts = PartQueue()
            doneTotal = nil
        }
        current = id
        clock = LookClock(spokeEnd: spokeEnd, rec: seconds, peak: peak)
        phase = .asking
        alert = nil
        let prevSend = takePrev()
        Task {
            let audioPath = ButlerRequest.lookAudioPath(id)
            var files: [String: Data] = [audioPath: wav]
            var path: String?
            var pre = false
            var trouble: CompanionTrouble?
            switch st {
            case .sent, .pending:
                pre = true                                  // 图已经（或正在）先寄了，大管家那头等它 1.5 秒
            case .failed(let t):
                trouble = t
            case .none:
                if self.live {                              // 开口时没取（插嘴、刚开直播）：现在取
                    switch await LiveLink.fetch(id) {
                    case .frame(let d):
                        let p = "陪玩/\(id.prefix(8))-屏.jpg"
                        files[p] = d
                        path = p
                    case .noFrame: trouble = .noFrame
                    case .refused: trouble = .frameRefused
                    case .down:
                        self.live = false
                        trouble = .liveDown
                    }
                } else {
                    trouble = .liveDown
                }
            }
            guard self.current == id else { return }
            self.clock?.frame = ProcessInfo.processInfo.systemUptime
            self.clock?.frameOK = pre || path != nil
            if let trouble { self.notice(trouble) }           // 少了图照样问，先说一声
            let req = ButlerRequest.look(id: id, question: "", audio: audioPath, image: path, at: ISOTime.string(Date()),
                                         app: ButlerService.appVersion, prev: prevSend, pre: pre, stream: true)
            let r = await app.butler.sendLook(req, files: files)
            guard self.current == id else { return }
            self.clock?.sent = ProcessInfo.processInfo.systemUptime
            switch r {
            case .sent(true):
                self.clock?.sentOK = true
                self.watch(id)
            case .sent(false):
                self.clock?.sentOK = false
                self.giveUp(id, .away)
            case .noPair:
                self.clock?.sentOK = false
                self.giveUp(id, .noPair)
            case .failed:
                self.clock?.sentOK = false
                self.giveUp(id, .noMail)
            }
            if !self.live { self.liveGone() }
        }
    }

    /// 117：寄出去以后盯着：一档 45 秒、档越高越久没回音（每来一句重新算），还一句都没到就念「大管家没回」；放了几句、done 没来：收尾
    private func watch(_ id: String) {
        deadline = Date().addingTimeInterval(LookWait.seconds(gear: gear))
        Task {
            while self.current == id {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard self.current == id, let d = self.deadline, Date() > d else { continue }
                if self.parts.played == 0, self.phase == .asking {
                    self.giveUp(id, .noAnswer)
                } else if !(self.ear?.busy ?? false) {
                    self.answerFinished()
                }
                return
            }
        }
    }

    /// 这一问走不下去了：记账、红点、弹一行、念出来，念完接着听
    private func giveUp(_ id: String, _ t: CompanionTrouble) {
        app?.butler.forgetLook(id)
        current = nil
        parts = PartQueue()
        doneTotal = nil
        finishStats()
        alert = t
        app?.show(t.words, seconds: 5)
        phase = .speaking
        say(t.words, after: .listen)
    }

    /// 这一问还接着走，只是哪一步差了点（没截到图）：红点、弹一行、念一句，不改现在在干嘛
    private func notice(_ t: CompanionTrouble) {
        alert = t
        app?.show(t.words, seconds: 5)
        say(t.words, after: .nothing)
    }

    /// 大管家的回信到了（ButlerService 收信时叫）：117 起一句一句来（part），最后一封 done；老大管家还是一封带整段声音
    func answer(_ r: ButlerResult, audio: Data?) {
        if carried.contains(r.id) { return carriedAnswer(r, audio: audio) }    // 139：挂了以后才到的回答
        if deepSent.contains(r.id) { return deepAnswer(r, audio: audio) }
        if r.stage == "who" { return whoAnswer(r) }
        if let line = VoiceprintLine.of(r.timing) {
            voiceprintLine = line
            vpReady = (r.timing?["vpOK"] ?? 0) > 0
        }
        guard r.id == current, let ear else { return }        // 不是最新那一问的：不放（只要最新的）
        if let g = r.timing?["gear"], g >= 1, g <= 4 { gear = Int(g) }
        deadline = Date().addingTimeInterval(LookWait.seconds(gear: gear))
        if clock?.back == nil { clock?.back = ProcessInfo.processInfo.systemUptime }
        if r.stage == "part" {
            enqueue(parts.add(Int(r.timing?["part"] ?? 0), audio ?? Data()))
            return
        }
        // done（117）或者老的一封
        if let h = r.heard { lastHeard = h.isEmpty ? "（什么都没听出来）" : h }
        let timing = r.timing ?? [:]
        if (timing["notHim"] ?? 0) > 0 {                     // 不是他的声音：不答，接着听
            lastHeard = "（不是你的声音，没答）"
            current = nil
            parts = PartQueue()
            finishStats(butler: timing)
            if phase == .asking { phase = restPhase }
            return
        }
        let total = Int(timing["parts"] ?? 0)
        if total > 0 || parts.played > 0 {
            doneTotal = total
            doneTiming = timing
            if clock?.playing != nil { finishStats(butler: timing) } else { statsLater = true }
            partPlayed()
            Task {                                              // 落在后面的那几句：最多再等 4 秒
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard self.current == r.id else { return }
                self.enqueue(self.parts.finish(total: total))
                if !(self.ear?.busy ?? false) { self.answerFinished() }
            }
            return
        }
        current = nil
        let missed = (timing["miss"] ?? 0) > 0
        if missed {
            alert = .misheard
            app?.show(CompanionTrouble.misheard.words, seconds: 4)
        }
        phase = .speaking
        let done: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.played() } }
        let started: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.playing(timing) } }
        if let audio {
            if ear.play(audio, started: started, done: done) { return }
            alert = .cantPlay                                   // 配好的声音坏了：弹一行
            app?.show(CompanionTrouble.cantPlay.words, seconds: 5)
        }
        let words = (r.text?.isEmpty == false ? r.text : nil) ?? (missed ? CompanionTrouble.misheard.words : CompanionTrouble.brainFailed.words)
        speakLine(words, started: started, done: done)
    }

    /// 117：按顺序到了的几句接着放
    private func enqueue(_ items: [Data]) {
        guard let ear, !items.isEmpty else { return }
        for d in items {
            let first = clock?.playing == nil
            let started: @Sendable () -> Void = { [weak self] in Task { @MainActor in if first { self?.partStarted() } } }
            let done: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.partPlayed() } }
            if !ear.enqueue(d, started: started, done: done) {
                alert = .cantPlay
            }
        }
        if phase == .asking || phase == .listening { phase = .speaking }
    }

    private func partStarted() {
        clock?.playing = ProcessInfo.processInfo.systemUptime
        clock?.playOK = true
        if let t = clock?.summary()["total"] { lastTotal = t }
        if statsLater {
            statsLater = false
            finishStats(butler: doneTiming)
        }
    }

    /// 放完一句：done 来了、该到的都到了、都放完了：这一问结束
    private func partPlayed() {
        guard current != nil, let ear, !ear.busy, let total = doneTotal, parts.next >= total else { return }
        answerFinished()
    }

    fileprivate func answerFinished() {
        if let id = current { app?.butler.forgetLook(id) }
        current = nil
        parts = PartQueue()
        doneTotal = nil
        if statsLater {
            statsLater = false
            finishStats(butler: doneTiming)
        }
        if ear != nil, phase == .speaking || phase == .asking { phase = restPhase }
        playPending()
    }

    /// 放到一半不放了（插嘴、话筒重开）
    fileprivate func dropAnswer() {
        ear?.stopPlaying()
        if let id = current { app?.butler.forgetLook(id) }
        current = nil
        parts = PartQueue()
        doneTotal = nil
        statsLater = false
        finishStats()
    }

    fileprivate func playing(_ butler: [String: Double]) {
        clock?.playing = ProcessInfo.processInfo.systemUptime
        clock?.playOK = true
        finishStats(butler: butler)
    }

    fileprivate func played() {
        if callOn { line.answered(now: Date()) }          // 139：它说完了，60 秒从这儿数
        if clock != nil {                                     // 放完了还没开始出声：没放出来
            clock?.playOK = false
            finishStats()
            alert = .cantPlay
            app?.show(CompanionTrouble.cantPlay.words, seconds: 5)
        }
        if ear != nil, phase == .speaking { phase = restPhase }
        playPending()
    }

    // ---------------------------------------------------------------- 插嘴（117）
    /// 他在回答放着的时候开口了（够响、够长）。声纹没建好：就是他（拿手机的人离话筒最近），马上停；建好了：头 1 秒寄去对声纹
    private func barge() {
        guard let ear else { return }
        if vpReady {
            ear.wantProbe()
            return
        }
        stopForHim()
    }

    /// 停念、丢掉没念完的，接着录他这句当新问题（截图也先寄）
    private func stopForHim() {
        dropAnswer()
        phase = .hearing
        alert = nil
        sendPre()
    }

    private func askWho(_ wav: Data) {
        guard let app, ear?.busy == true else { return }
        let id = UUID().uuidString
        whoID = id
        let path = ButlerRequest.lookWhoPath(id)
        let req = ButlerRequest.lookWho(id: id, audio: path, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        Task {
            let r = await app.butler.sendLook(req, files: [path: wav])
            if case .sent(true) = r {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
            }
            if self.whoID == id {                           // 问不了 / 2.5 秒没回：当是他
                self.whoID = nil
                app.butler.forgetLook(id)
                if self.ear?.busy == true { self.stopForHim() }
            }
        }
    }

    private func whoAnswer(_ r: ButlerResult) {
        if let h = hangWho, r.id == h.id {                // 139：说挂断词的是不是他
            hangWho = nil
            app?.butler.forgetLook(r.id)
            return h.done((r.timing?["him"] ?? 1) > 0)
        }
        guard r.id == whoID else { return }
        whoID = nil
        app?.butler.forgetLook(r.id)
        if (r.timing?["him"] ?? 1) > 0 {
            if ear?.busy == true { stopForHim() }
        } else {
            ear?.dropCurrentClip()                          // 别人在说话：接着念，这一句录音扔掉
        }
    }

    // ---------------------------------------------------------------- 说（117：固定的话放随 App 带的晓晓录音）
    /// 一句固定的话的晓晓录音（不是固定的话回 nil）
    fileprivate func line(_ words: String) -> Data? {
        guard let name = VoiceLines.file(for: words), let url = Bundle.main.url(forResource: name, withExtension: "mp3") else { return nil }
        return try? Data(contentsOf: url)
    }

    /// 走耳朵念一句：固定的话放晓晓录音，别的（大管家的回答字，声音坏了时）才用苹果的嗓子
    fileprivate func speakLine(_ words: String, started: @escaping @Sendable () -> Void, done: @escaping @Sendable () -> Void) {
        guard let ear else { return }
        if let d = line(words), ear.play(d, started: started, done: done) { return }
        ear.speak(words, voice: PhoneVoice.bestVoice("zh-CN"), started: started, done: done)
    }

    /// 念一句。在听就走耳朵；耳朵没开就直接放。念完：接着听 / 不管 / 撒手话筒
    fileprivate func say(_ words: String, after: After) {
        guard ear != nil else {
            // 170：耳朵刚停（在耳朵队列上停、放掉会话）：开放的会话也排在那条队列上，停完再开，念的这句不会被放会话掐掉
            let d = line(words)
            Ear.queue.async {
                if d != nil {
                    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
                    try? AVAudioSession.sharedInstance().setActive(true)
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let d {
                        self.lineMouth = try? AVAudioPlayer(data: d)
                        if self.lineMouth?.play() == true { return }
                    }
                    let u = AVSpeechUtterance(string: words)
                    u.voice = PhoneVoice.bestVoice("zh-CN")
                    self.mouth.speak(u)
                }
            }
            return
        }
        speakLine(words, started: {}, done: { [weak self] in
            Task { @MainActor in
                switch after {
                case .listen: self?.played()
                case .stop: self?.stopAfterSaying()
                case .nothing: break
                }
            }
        })
    }

    private func stopAfterSaying() {
        guard !deep, !live, ear != nil else { return }
        stopListening()
        phase = .off
    }

    // ---------------------------------------------------------------- 记账（只有是 / 否和秒数，跟下一封信走）
    private func finishStats(butler: [String: Double] = [:]) {
        guard let c = clock else { return }
        prev = c.summary(butler: butler)
        if let t = prev["total"] { lastTotal = t }
        clock = nil
    }

    fileprivate func takePrev() -> [String: Double] {
        var p = prev
        prev = [:]
        UIDevice.current.isBatteryMonitoringEnabled = true
        let bat = UIDevice.current.batteryLevel
        if bat >= 0 { p["bat"] = Double((bat * 100).rounded()) }
        if let b0 = batteryAtStart, b0 >= 0 { p["bat0"] = Double((b0 * 100).rounded()) }
        if let s = startedAt { p["mins"] = (Date().timeIntervalSince(s) / 60 * 10).rounded() / 10 }
        if shorts > 0 { p["short"] = Double(shorts) }
        shorts = 0
        return p
    }
}

// ================================================================ 深聊（107）
extension Companion {
    /// 工具箱「深聊」那一格：没在深聊就进（亮屏时开话筒，然后锁屏揣兜里），在深聊就退
    func toggleDeep() {
        if callOn { return hangUp(.button) }               // 139：电话里点「深聊」= 挂
        if deep { return exitDeep(say: Deep.saysEnd) }
        if ear != nil {
            beginDeep()
        } else {
            startListening(deep: true)
        }
        if let app { app.show(app.lang.t("companion.deepOn"), seconds: 6) }
    }

    /// 进深聊：话筒照开着（锁屏也不撒手），不截屏、不看直播，说完停 1.5 秒算一句
    fileprivate func beginDeep() {
        guard let ear else { return }
        deep = true
        ear.setDeep(true)
        if phase != .speaking { phase = .listening }
        alert = nil
        if current != nil { dropAnswer() }
        clock = nil
        preID = nil
        preState = .none
        app?.butler.deepWarm()
        armDeepIdle()
        armBeat()
    }

    /// 出深聊：直播还开着就回陪玩，不然念完一句撒手话筒
    func exitDeep(say words: String? = nil) {
        guard deep else { return }
        dropDeep()
        if live, let ear {
            ear.setDeep(false)
            phase = .listening
            if let words { say(words, after: .nothing) }
            return
        }
        if let words, ear != nil {
            phase = .speaking
            say(words, after: .stop)
        } else {
            stopListening()
            phase = .off
        }
    }

    /// 深聊的账清掉（话筒不管）
    fileprivate func dropDeep() {
        deep = false
        deepIdle?.invalidate()
        deepIdle = nil
        beatTimer?.invalidate()
        beatTimer = nil
        beat.clear()
        deepWaiting = nil
        pending = nil
        for id in deepSent { app?.butler.forgetLook(id) }
        deepSent = []
        heldClips = [:]
        hangingAfter = 0
    }

    /// 273：每秒看一眼心跳的账（锁屏也走：话筒开着 App 就醒着）
    fileprivate func armBeat() {
        beatTimer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.beatTick() } }
        RunLoop.main.add(t, forMode: .common)
        beatTimer = t
    }

    fileprivate func beatTick() {
        guard deep else { return }
        let quiet = (ear?.busy ?? true) || phase == .hearing || phase == .speaking || pending != nil
        for s in beat.tick(at: Date(), quiet: quiet) { playBeat(s) }
    }

    /// 273：嗯、嘀、连上了、嘟嘟 + 原因
    fileprivate func playBeat(_ s: DeepBeat.Sound) {
        switch s {
        case .mm: say(Deep.saysMm, after: .nothing)
        case .back: say(Deep.saysBack, after: .nothing)
        case .still: say(Deep.saysStill, after: .nothing)     // 284
        case .tick: ear?.tick()
        case .trouble(let words, let id):
            if let id, deepWaiting == id {                 // 「嗯」了 15 分钟没回答：不等了（晚到的回答照样收）
                deepWaiting = nil
                if phase == .asking { phase = .listening }
            }
            if let words {
                alert = words == Deep.saysSlow ? .deepNoAnswer : .noMail
                app?.show(words, seconds: 5)
            }
            troubleSay(words)
        }
    }

    /// 273：嘟嘟两声，嘟完再念原因（nil = 只嘟嘟）
    fileprivate func troubleSay(_ words: String?) {
        ear?.beep(2)
        guard let words else { return }
        Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            self.say(words, after: .nothing)
        }
    }

    /// 30 分钟一句没问：退出深聊
    fileprivate func armDeepIdle() {
        deepIdle?.invalidate()
        let t = Timer(timeInterval: Deep.idle, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.exitDeep(say: Deep.saysEnd) }
        }
        RunLoop.main.add(t, forMode: .common)
        deepIdle = t
    }

    /// 深聊里说完一句。271：照寄，挂不挂听大脑的。老办法（设置关掉了）：139 电话里短的一句先在手机上认字，
    /// 是挂断词（「不聊了」也算）就挂，不过信箱；别的照常寄
    fileprivate func heardDeep(_ wav: Data, seconds: Double, peak: Double, spokeEnd: Double = 0) {
        lastSpokeEnd = spokeEnd > 0 ? spokeEnd : ProcessInfo.processInfo.systemUptime
        guard hangingAfter == 0 else { return }                  // 271：马上要挂了
        guard callOn, judge.phoneFirst(seconds: seconds) else { return sendDeep(wav, seconds: seconds, peak: peak) }
        if phase == .hearing { phase = restPhase }
        let end = lastSpokeEnd
        Task {
            if let text = await self.reader.read(Wav.decode(wav)), HangUp.endsCall(text), await self.isHim(wav) {
                return self.hangUp(.words, spokeEnd: end)
            }
            guard self.deep else { return }
            self.sendDeep(wav, seconds: seconds, peak: peak)
        }
    }

    /// 录音寄给大管家（是不是在问它，它认完字判）。寄出去就回到在听
    fileprivate func sendDeep(_ wav: Data, seconds: Double, peak: Double) {
        guard let app else { return }
        let id = UUID().uuidString
        let path = ButlerRequest.deepAudioPath(id)
        var prev = takePrev()
        prev["deep"] = 1
        prev["beat"] = 1                                  // 273：这台会嗯 / 嘀 / 嘟嘟，大管家一收到先回 got
        prev["say"] = 1                                   // 284：这台认 stage=say（前台的一句，念完就完，不记笔记）
        prev["rec"] = (seconds * 100).rounded() / 100
        prev["peak"] = peak
        let req = ButlerRequest.deep(id: id, audio: path, topic: topic.current(Date()), at: ISOTime.string(Date()),
                                     app: ButlerService.appVersion, prev: prev)
        deepSent.insert(id)
        beat.sent(id, at: Date())
        if phase == .hearing { phase = restPhase }
        playPending()
        if callOn, judge.brain {                          // 271：记上账，大脑太久没动静再用手机本地那套
            judge.sent(id, seconds: seconds)
            heldClips[id] = (wav, lastSpokeEnd ?? 0)
            Task {
                try? await Task.sleep(nanoseconds: UInt64(CallJudge.patience * 1_000_000_000))
                self.slowCall(id)
            }
        }
        Task {
            let r = await app.butler.sendLook(req, files: [path: wav])
            switch r {
            case .sent(true): break
            case .sent(false):
                self.deepSent.remove(id)
                _ = self.beat.lost(id, words: CompanionTrouble.away.words, at: Date())   // 273：断着，下回回信说「连上了」
                self.lostCall(id, .away)
            case .noPair:
                self.deepSent.remove(id)
                _ = self.beat.lost(id, words: CompanionTrouble.noPair.words, at: Date())
                self.lostCall(id, .noPair)
            case .failed:
                self.deepSent.remove(id)
                _ = self.beat.lost(id, words: CompanionTrouble.noMail.words, at: Date())
                self.lostCall(id, .noMail)
            }
        }
    }

    /// 深聊里每一句都寄（不知道是不是在问），所以「大管家不在」「信箱连不上」这种 10 分钟最多念一回
    fileprivate func deepTrouble(_ t: CompanionTrouble) {
        guard deep else { return }                         // 139：已经挂了：不再念（会把会话又抢回来，别家的歌又停）
        alert = t
        guard limiter.allow("\(t)", now: Date()) else { return troubleSay(nil) }   // 273：念过了也嘟嘟
        app?.show(t.words, seconds: 5)
        troubleSay(t.words)
    }

    /// 深聊的回信：ack（收到了）、end、topic、gear（117 换档）、answer / failed
    fileprivate func deepAnswer(_ r: ButlerResult, audio: Data?) {
        if let h = r.heard, !h.isEmpty { lastHeard = h }
        if let line = VoiceprintLine.of(r.timing) { voiceprintLine = line }
        _ = judge.reply(r.id, stage: r.stage)             // 271：回了一封：连得上
        for s in beat.reply(r.id, stage: r.stage, at: Date()) where s == .back { playBeat(s) }   // 273：断过：「连上了」
        if r.stage == "got" {                              // 273：大管家收到了，录音留着等它判
            Task { [weak self] in                          // 346：到点马上看一眼（不等每秒那下）：0.3 秒还没出声就「嗯」
                try? await Task.sleep(nanoseconds: UInt64((DeepBeat.mmWait + 0.05) * 1_000_000_000))
                self?.beatTick()
            }
            return
        }
        let clip = heldClips.removeValue(forKey: r.id)
        switch r.stage {
        case "ack":
            if callOn {                                    // 139：在等的回答（挂了也不扔）、说完到第一声几秒
                line.asked(r.id)
                if let s = lastSpokeEnd, firstSound == nil { firstSound = ProcessInfo.processInfo.systemUptime - s }
            }
            topic.asked(Date())
            armDeepIdle()
            deepWaiting = r.id
            alert = nil
            if phase == .listening { phase = .asking }
            // 273：马上「嗯」（大管家写的是别的应声，比如「好，我看看」，照念）；15 分钟没回答、每 20 秒的「嘀」归 beat 管
            // 284：前台的应声带了录音（大管家配的），放录音
            let t = r.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let audio, !t.isEmpty, t != Deep.saysGot, let ear, ear.play(audio, started: {}, done: {}) { break }
            say(t.isEmpty || t == Deep.saysGot ? Deep.saysMm : t, after: .nothing)
        case "end":
            deepSent.remove(r.id)
            app?.butler.forgetLook(r.id)
            if callOn {                                    // 271：大脑叫挂（老办法里：手机没认出来、大管家认出来的）
                guard judge.brain, let clip else { return hangUp(.butler) }
                Task {                                     // 别人说的「拜拜」还是不算：声纹照 139 对一下
                    if await self.isHim(clip.wav) { self.hangUp(.butler, spokeEnd: clip.spokeEnd) }
                }
                return
            }
            exitDeep(say: (r.text?.isEmpty == false ? r.text : nil) ?? Deep.saysEnd)
        case "topic":
            deepSent.remove(r.id)
            app?.butler.forgetLook(r.id)
            topic.renew()
            topic.asked(Date())
            armDeepIdle()
            say((r.text?.isEmpty == false ? r.text : nil) ?? Deep.saysTopic, after: .nothing)
        case "say":                                        // 284：前台的一句（「在，你说」「嗯？是跟我说吗？」），念完就完
            deepSent.remove(r.id)
            app?.butler.forgetLook(r.id)
            line.got(r.id)
            if callOn, let s = lastSpokeEnd, firstSound == nil { firstSound = ProcessInfo.processInfo.systemUptime - s }
            topic.asked(Date())
            armDeepIdle()
            alert = nil
            pending = (r, audio)
            playPending()
        case "gear":                                       // 117：深聊里换档，念一句「三档」
            deepSent.remove(r.id)
            app?.butler.forgetLook(r.id)
            armDeepIdle()
            pending = (r, audio)
            playPending()
        default:                                           // answer / failed
            line.got(r.id)
            if callOn, let s = lastSpokeEnd, firstSound == nil { firstSound = ProcessInfo.processInfo.systemUptime - s }
            deepSent.remove(r.id)
            app?.butler.forgetLook(r.id)
            if deepWaiting == r.id { deepWaiting = nil }
            if phase == .asking { phase = .listening }
            if r.stage == "answer", let text = r.text, !text.isEmpty {
                app?.addDeepNote(id: r.id, title: r.title ?? "", text: text, audio: audio)
            }
            if r.stage != "answer" { alert = .deepNoAnswer }
            pending = (r, audio)
            guard r.stage == "failed", ear != nil else { return playPending() }
            ear?.beep(2)                                   // 273：没答上来：嘟嘟两声，再念大管家写的原因
            Task {
                try? await Task.sleep(nanoseconds: 650_000_000)
                self.playPending()
            }
        }
    }

    /// 回答到了：他没在说话就念（正说着就等他说完）
    fileprivate func playPending() {
        guard let p = pending, let ear, phase != .hearing else { return }
        let (r, audio) = p
        pending = nil
        phase = .speaking
        let done: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.played() } }
        if let audio, ear.play(audio, started: {}, done: done) { return }
        if audio != nil {
            alert = .cantPlay
            app?.show(CompanionTrouble.cantPlay.words, seconds: 5)
        }
        let words = (r.text?.isEmpty == false ? r.text : nil) ?? CompanionTrouble.deepNoAnswer.words
        speakLine(words, started: {}, done: done)
    }

    // ---------------------------------------------------------------- 来电话、回到前台
    /// 来电话、闹钟、Siri、别的 App 把话筒打断了：挂了以后接着开；接不上整个重开（117）；还不行念出来、变红
    fileprivate func interrupted(began: Bool) {
        guard let ear, !began else { return }
        if ear.resume() { return }
        rebuildEar("被打断了", tell: true)
    }

    fileprivate func becameActive() {
        guard cutByCall else { return }
        cutByCall = false
        app?.show(CompanionTrouble.deepCut.words, action: app?.lang.t("companion.restart"), seconds: 10) { [weak self] in
            self?.startListening(deep: true)
        }
    }
}

// ================================================================ 打电话式（139）
/// 挂电话那几步接到耳朵上（顺序 YiyeKit CallLine 定：嘟嘟、停话筒、停放、放掉会话）
private final class EarPort: CallPort, @unchecked Sendable {
    let ear: Ear
    let release: @Sendable () -> Void
    init(ear: Ear, release: @escaping @Sendable () -> Void) { self.ear = ear; self.release = release }
    func beep(_ times: Int) { ear.beep(times) }
    func stopMic() { ear.deafen() }
    func stopPlaying() {}                                  // 嘟嘟已经顶掉了正在放的回答；嘟完连引擎一起停
    func releaseSession(notifyOthers: Bool) { release() } // 嘟完 ear.stop()：setActive(false, .notifyOthersOnDeactivation)
}

/// 截图、UI 测试（模拟器没有真话筒）：什么都不碰
private final class NoPort: CallPort {
    func beep(_ times: Int) {}
    func stopMic() {}
    func stopPlaying() {}
    func releaseSession(notifyOthers: Bool) {}
}

extension Companion {
    /// 「叫大管家」（Siri、捷径、侧键）：接通，就是深聊那套（停 1.5 秒自动发，带搜索答）。
    /// 陪玩开着：陪玩里转深聊（声音照陪玩：混着、压低）；没开：开一只电话耳朵（别家的歌停、戴蓝牙耳机用耳机的麦）
    func startCall() {
        guard let app else { return }
        if callOn { ear?.beep(1); return }
        if app.demo != nil { return demoCall() }
        heldOff = false
        firstSound = nil
        Task { await reader.prepare() }
        if let ear {
            if !deep { beginDeep() }
            ear.beep(1)
            connected(companion: true)
        } else {
            startListening(deep: true, call: true)
        }
    }

    /// 意图用：接通，等话筒真开了（最多 3 秒）。返回接通没有（锁屏里系统不让开话筒就是 false）
    func startCallWaiting() async -> Bool {
        startCall()
        for _ in 0..<30 {
            if callOn { return true }
            if case .failed = phase { return false }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return callOn
    }

    /// 接通了（嘟一声已经响了）
    fileprivate func connected(companion: Bool) {
        guard let app else { return }
        line = CallLine(idleOn: app.settings.callLockOK)
        line.connect(now: Date(), companion: companion)
        callOn = true
        judge = CallJudge(brain: app.settings.byBrain)           // 271：这一通听谁的，接通时定
        heldClips = [:]
        hangingAfter = 0
        if !UIApplication.shared.isProtectedDataAvailable {      // 锁着屏接通过：锁屏喊得回来，答完 60 秒没话自己挂可以开
            app.settings.callLockOK = true
            line.idleOn = true
        }
        callTimer?.invalidate()
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in Task { @MainActor in self?.callTick() } }
        RunLoop.main.add(t, forMode: .common)
        callTimer = t
        // 上回挂了以后才到的回答：先提一句
        if let words = CallLine.carryLine(titles: app.settings.callCarry, zh: app.lang.isZh) {
            app.settings.callCarry = []
            say(words, after: .nothing)
        }
    }

    private func callTick() {
        guard callOn, let ear else { return }
        let busy = ear.busy || phase == .hearing || deepWaiting != nil || pending != nil
        if line.idleDue(now: Date(), busy: busy) { hangUp(.idle) }
    }

    /// 挂：嘟嘟两声、话筒马上不听、嘟完停引擎放掉会话（别家的歌自己接着放）。还在等的回答不扔；陪玩开着也整个停。
    /// spokeEnd：他说完挂断词的那一刻（量「说挂掉到挂断」几秒）
    func hangUp(_ why: CallLine.Why, spokeEnd: Double? = nil) {
        guard callOn else { return }
        guard let ear else { callOn = false; return }
        let beepAt = ProcessInfo.processInfo.systemUptime
        let port = EarPort(ear: ear) { [weak self] in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 650_000_000)     // 嘟嘟放完
                guard let self, self.ear === ear else { return }
                self.stopListening()
                self.phase = .off
                self.alert = nil
            }
        }
        let left = line.hangUp(why, port: port)
        callOn = false
        hangingAfter = 0
        heldClips = [:]
        if live { heldOff = true }                      // 陪玩开着说挂：整个陪玩都停（直播还开着也不再自己接着听）
        carried.formUnion(left)
        deepSent.subtract(left)                         // dropDeep 不把它们忘掉：回答到了照样收
        if let w = deepWaiting, left.contains(w) { deepWaiting = nil }
        callTimer?.invalidate()
        callTimer = nil
        var parts: [String] = []
        if let f = firstSound { parts.append(String(format: "说完到第一声 %.1f 秒", f)) }
        if let s = spokeEnd { parts.append(String(format: "说挂掉到挂断 %.1f 秒", beepAt - s)) }
        if !parts.isEmpty { callTimes = "电话：" + parts.joined(separator: " · ") }
        app?.show(app?.lang.t("call.hungUp") ?? "", seconds: 5)
    }

    /// 挂了以后才到的回答：不念，存进深聊，下次接通先提一句
    fileprivate func carriedAnswer(_ r: ButlerResult, audio: Data?) {
        guard r.stage != "ack" else { return }
        carried.remove(r.id)
        app?.butler.forgetLook(r.id)
        guard let app, r.stage == "answer", let text = r.text, !text.isEmpty else { return }
        app.addDeepNote(id: r.id, title: r.title ?? "", text: text, audio: audio)
        let title = (r.title?.isEmpty == false ? r.title! : String(text.prefix(12)))
        app.settings.callCarry = Array((app.settings.callCarry + [title]).suffix(3))
    }

    // ---------------------------------------------------------------- 271 大管家够不着：手机本地那套兜底
    /// 大管家把那封信取走了（信箱说 gone）：连得上，这一句归大脑
    func letterTaken(_ id: String) { judge.reached(id) }

    /// 这一句寄不出去 / 大管家不在。电话里短句手机认一下挂断词；这回断线第一次念「大管家连不上，先按老办法听」。
    /// 陪玩里的深聊、老办法：照旧念哪一步坏了
    fileprivate func lostCall(_ id: String, _ trouble: CompanionTrouble) {
        guard callOn, judge.brain else { return deepTrouble(trouble) }
        guard hangingAfter == 0, let short = judge.unsent(id) else { return }   // 早有下文了
        let clip = heldClips.removeValue(forKey: id)
        Task {
            if short, let clip, CallJudge.localHang(await self.reader.read(Wav.decode(clip.wav))) {
                return self.hangLocally(spokeEnd: clip.spokeEnd)
            }
            guard self.callOn else { return }                      // 认字这一会儿挂了：不念了
            guard self.judge.tell() else { return self.deepTrouble(trouble) }
            self.alert = trouble
            _ = self.limiter.allow("\(trouble)", now: Date())      // 刚念过连不上：同一件事别紧跟着再念一遍
            self.app?.show(Deep.saysLocal, seconds: 5)
            self.troubleSay(Deep.saysLocal)                        // 273：嘟嘟两声再念
        }
    }

    /// 寄出去 20 秒大管家没动静：短句手机认一下，是挂断词才挂（别的接着等它）
    fileprivate func slowCall(_ id: String) {
        guard callOn, hangingAfter == 0, judge.slow(id), let clip = heldClips[id] else {
            if !judge.waiting(id) { heldClips[id] = nil }          // 早取走了、没回信（不是在跟它说话）：录音不留了
            return
        }
        Task {
            guard CallJudge.localHang(await self.reader.read(Wav.decode(clip.wav))),
                  self.callOn, self.judge.unsent(id) != nil else { return }      // 认字这一会儿它回话了：归它
            self.deepSent.remove(id)                               // 晚到的回信不认了
            self.app?.butler.forgetLook(id)
            self.hangLocally(spokeEnd: clip.spokeEnd)
        }
    }

    /// 手机认出了挂断词：这回断线还没念过就先念那一句、念完挂（最多等 6 秒），念过了直接挂
    fileprivate func hangLocally(spokeEnd: Double) {
        guard callOn, hangingAfter == 0 else { return }
        guard ear != nil, judge.tell() else { return hangUp(.words, spokeEnd: spokeEnd) }
        hangCount += 1
        let n = hangCount
        hangingAfter = n
        phase = .speaking
        app?.show(Deep.saysLocal, seconds: 5)
        let go: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in
                guard let self, self.hangingAfter == n else { return }
                self.hangUp(.words, spokeEnd: spokeEnd)
            }
        }
        speakLine(Deep.saysLocal, started: {}, done: go)
        Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            go()
        }
    }

    /// 117 的声纹建好了：说挂断词的是不是他（别人说「拜拜」不算）。问不了、2 秒没回：当是他（信箱断了也挂得掉）
    fileprivate func isHim(_ wav: Data) async -> Bool {
        guard vpReady, let app else { return true }
        let id = UUID().uuidString
        let path = ButlerRequest.lookWhoPath(id)
        let req = ButlerRequest.lookWho(id: id, audio: path, at: ISOTime.string(Date()), app: ButlerService.appVersion)
        return await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            let once = Once()
            let finish: (Bool) -> Void = { him in if once.take() { c.resume(returning: him) } }
            self.hangWho = (id, finish)
            Task {
                let r = await app.butler.sendLook(req, files: [path: wav])
                if case .sent(true) = r { try? await Task.sleep(nanoseconds: 2_000_000_000) }
                if self.hangWho?.id == id { self.hangWho = nil }
                app.butler.forgetLook(id)
                finish(true)
            }
        }
    }

    /// 截图、UI 测试：假装接通（模拟器没有真话筒、没有信箱）。-YiyeCallSay「书童做完没|挂掉」是他要说的几句（| 隔开）。
    /// 不靠计时往下走（CI 的模拟器慢起来截一张图要好几秒）：测试点一下顶上的状态字走一步——在听 → 他说下一句（没有信箱 = 连不上，
    /// 271 那套兜底：手机本地认挂断词挂；别的当问了：在想）→ 在说 → 在听
    fileprivate func demoCall() {
        line = CallLine(idleOn: false)
        line.connect(now: Date(), companion: false)
        callOn = true
        deep = true
        phase = .listening
        demoSays = (UserDefaults.standard.string(forKey: "YiyeCallSay") ?? "").split(separator: "|").map(String.init)
    }

    /// 截图、UI 测试：走一步（见 demoCall）
    func demoNext() {
        guard app?.demo != nil, callOn else { return }
        switch phase {
        case .asking: phase = .speaking
        case .speaking: phase = .listening
        default:
            guard !demoSays.isEmpty else { return }
            let s = demoSays.removeFirst()
            if CallJudge.localHang(s) {
                line.hangUp(.words, port: NoPort())
                callOn = false
                deep = false
                phase = .off
                callTimes = "电话：说挂掉到挂断 0.0 秒（模拟器）"
                app?.show(app?.lang.t("call.hungUp") ?? "", seconds: 5)
                return
            }
            lastHeard = s
            phase = .asking
        }
    }
}

// ================================================================ 门铃：扩展开播、停播
final class LiveBell: @unchecked Sendable {
    var onRing: (@MainActor (String) -> Void)?

    init() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let me = Unmanaged.passUnretained(self).toOpaque()
        for n in [LiveWire.started, LiveWire.stopped] {
            CFNotificationCenterAddObserver(center, me, { _, observer, name, _, _ in
                guard let observer, let name else { return }
                let bell = Unmanaged<LiveBell>.fromOpaque(observer).takeUnretainedValue()
                let s = name.rawValue as String
                DispatchQueue.main.async { MainActor.assumeIsolated { bell.onRing?(s) } }
            }, n as CFString, nil, .deliverImmediately)
        }
    }

    static func post(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
    }
}

// ================================================================ 回环：去扩展取一帧
enum LiveFetch: Equatable { case frame(Data), noFrame, refused, down }

enum LiveLink {
    /// 主 App 的口令：装上以后随机一次，一直用它（扩展只认开播后第一个报上来的）
    static var token: String {
        let k = "yiye.liveToken"
        if let t = UserDefaults.standard.string(forKey: k), t.count == 32 { return t }
        let t = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        UserDefaults.standard.set(t, forKey: k)
        return t
    }

    /// 包里的直播扩展（SideStore 重签时会改 bundle id，所以现找）
    static var extensionID: String? {
        guard let dir = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return nil }
        for u in items where u.pathExtension == "appex" {
            guard let b = Bundle(url: u), let ext = b.object(forInfoDictionaryKey: "NSExtension") as? [String: Any],
                  (ext["NSExtensionPointIdentifier"] as? String) == "com.apple.broadcast-services-upload" else { continue }
            return b.bundleIdentifier
        }
        return nil
    }

    static func fetch(_ id: String, timeout: TimeInterval = 1.5) async -> LiveFetch {
        guard let port = NWEndpoint.Port(rawValue: LiveWire.port) else { return .down }
        let token = self.token
        return await withCheckedContinuation { (cont: CheckedContinuation<LiveFetch, Never>) in
            let q = DispatchQueue(label: "lab.qianshou.yiye.livelink")
            let c = NWConnection(host: NWEndpoint.Host(LiveWire.host), port: port, using: .tcp)
            let once = Once()
            let finish: @Sendable (LiveFetch) -> Void = { r in
                guard once.take() else { return }
                c.cancel()
                cont.resume(returning: r)
            }
            c.stateUpdateHandler = { st in
                switch st {
                case .ready:
                    c.send(content: LiveWire.request(token: token, id: id), completion: .contentProcessed { e in
                        if e != nil { finish(.down) }
                    })
                    LiveLink.read(c, Data()) { data in
                        guard let data, let head = LiveWire.parseHead(data) else { return finish(.down) }
                        let (s, n) = head
                        switch s {
                        case .frame: finish(n > 0 ? .frame(Data(data.dropFirst(5).prefix(n))) : .noFrame)
                        case .none: finish(.noFrame)
                        case .refused: finish(.refused)
                        }
                    }
                case .failed, .waiting, .cancelled:
                    finish(.down)
                default:
                    break
                }
            }
            c.start(queue: q)
            q.asyncAfter(deadline: .now() + timeout) { finish(.down) }
        }
    }

    private static func read(_ c: NWConnection, _ got: Data, _ done: @escaping @Sendable (Data?) -> Void) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, complete, err in
            var all = got
            if let data { all.append(data) }
            if all.count >= 5 {
                guard let head = LiveWire.parseHead(all) else { return done(nil) }
                if all.count >= 5 + head.1 { return done(all) }
            }
            if complete || err != nil { return done(nil) }
            LiveLink.read(c, all, done)
        }
    }
}

final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func take() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

// ================================================================ 耳朵和嘴：话筒、切句录音、放回答
/// 一个 AVAudioEngine 从开到关一直跑着（后台不能随便重新开话筒，所以不停；117：系统把它停了，Companion 整个换一只新的）：
/// - 话筒开回声消除（voice processing），别的 App 的声音在有人说话时压低（advanced ducking），自己放的回答不会被自己听进去；
/// - 每一小块转成 16 kHz 单声道交给 ClipCutter：判开口、说完，开口前 0.3 秒一起要，最长 20 秒；说完把这一句编成 WAV 交出去（108）；
/// - 放回答时（117）照样判开口，但要更响、更长（插嘴，onBarge）；叮、念一句以后再等 0.3 秒；
/// - 回答一句一句排着放（enqueue），插嘴时 stopPlaying 全停。
final class Ear: @unchecked Sendable {
    /// 139：电话耳朵（不跟别家的声音混：歌停，挂了接着放；戴蓝牙耳机用耳机的麦）
    let call: Bool
    /// 170：这只开不开回声消除（开了出事的退路：不开，陪玩照样能用）
    let wantEcho: Bool
    /// 170：开起来的那一刻（systemUptime）；头 1.5 秒里来的「配置变了」不算掉线
    private(set) var startedAt: Double = 0
    private var deaf = false
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let playFormat = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!
    private let earFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(ClipCutter.rate), channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?
    private let synth = AVSpeechSynthesizer()
    private let backup = AVSpeechSynthesizer()
    private let lock = NSLock()
    private var cutter = ClipCutter()
    private var mutedUntil: Double = 0
    /// 排着、正在放的段数（0 = 没在放）
    private var queued = 0
    private var playGen = 0
    private var running = false
    private var lastBuffer: Double = 0
    private var probeWanted = false
    private var dropClip = false
    private var configObserver: NSObjectProtocol?
    /// 回声消除开上了没有（体检用）
    private(set) var echo = false

    var onStart: (@Sendable () -> Void)?
    /// 一句说完：WAV、录了几秒、最响一块的 dB、说完的那一刻（systemUptime）
    var onClip: (@Sendable (Data, Double, Double, Double) -> Void)?
    var onDrop: (@Sendable () -> Void)?
    /// 117：放回答时他开口了（够响、够长）
    var onBarge: (@Sendable () -> Void)?
    /// 117：插嘴那一句的头 1 秒（要对声纹时）
    var onProbe: (@Sendable (Data) -> Void)?
    /// 117：系统把引擎停了 / 换了配置（换耳机）
    var onLost: (@Sendable (String) -> Void)?

    init(call: Bool = false, echo: Bool = true) { self.call = call; self.wantEcho = echo }

    /// 170：开、停耳朵都放在这条后台队列上（setActive、开回声消除、起引擎一回几百毫秒到一秒多，以前在主线程上做，界面跟着卡）。
    /// 一条串行队列：停老的、开新的不会交叉
    static let queue = DispatchQueue(label: "lab.qianshou.yiye.ear", qos: .userInitiated)

    /// 在耳朵队列上做一件会抛错的事，等它做完
    static func run<T>(_ f: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<T, Error>) in
            queue.async { c.resume(with: Result { try f() }) }
        }
    }

    /// 在耳朵队列上做一件不抛错的事，等它做完
    static func later(_ f: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            queue.async { f(); c.resume() }
        }
    }

    /// 这一场结束：在耳朵队列上停掉、放掉会话（不在主线程上等；后面要念一句的，也排到这条队列上开会话，不会跟放会话撞上）
    static func release(_ ear: Ear) {
        queue.async { ear.stop() }
    }

    /// 170：开不起来以后会话还开着：放掉（别家的歌接着放）
    static func releaseSession() {
        queue.async { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    /// 门槛现在的底噪（dBFS）
    var noise: Double {
        lock.lock(); defer { lock.unlock() }
        return cutter.noise
    }

    /// 在放回答（或叮、念的一句）
    var busy: Bool {
        lock.lock(); defer { lock.unlock() }
        return queued > 0
    }

    /// 117 不聋：引擎在转、最近 within 秒里有声音块进来
    func healthy(within: Double = 6) -> Bool {
        lock.lock()
        let last = lastBuffer, run = running
        lock.unlock()
        return run && engine.isRunning && ProcessInfo.processInfo.systemUptime - last < within
    }

    func start() throws {
        let s = AVAudioSession.sharedInstance()
        if call {
            // 139：跟打电话一样，别家的歌停（不带 mixWithOthers），挂的时候 notifyOthersOnDeactivation 叫它接着放；
            // 戴蓝牙耳机：用耳机的麦（HFP），挂了歌回 A2DP 原音质
            try s.setCategory(.playAndRecord, mode: .default, options: AudioRoute.options())
        } else {
            try s.setCategory(.playAndRecord, mode: .default, options: AudioRoute.options(mix: true))
        }
        try s.setActive(true)
        let input = engine.inputNode
        if wantEcho {
            do {
                try input.setVoiceProcessingEnabled(true)
                if !call {
                    input.voiceProcessingOtherAudioDuckingConfiguration = AVAudioVoiceProcessingOtherAudioDuckingConfiguration(
                        enableAdvancedDucking: true, duckingLevel: .mid)
                }
                echo = true
            } catch {
                echo = false        // 没有回声消除也照样能用：放回答时只认更响的插嘴
            }
        } else {
            echo = false            // 170 退路：这一场回声消除一开就出事，不开了
        }
        // 170：话筒这会儿没有格式（换路由换到一半、模拟器没话筒）：装 tap 会直接崩，先当开不起来
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0, inFormat.channelCount > 0 else { throw EarError.noInput(inFormat.sampleRate, Int(inFormat.channelCount)) }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playFormat)
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buf, _ in self?.hear(buf) }
        engine.prepare()
        try engine.start()
        lock.lock()
        running = true
        lastBuffer = ProcessInfo.processInfo.systemUptime
        startedAt = lastBuffer
        cutter.gate.strictFloor = echo ? -38 : -25        // 117：没有回声消除，自己放的声音也进话筒：插嘴要更响
        lock.unlock()
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.onLost?("话筒的配置变了")
        }
    }

    /// 深聊（107）：停 1.5 秒才算说完，一句最长 60 秒；陪玩：0.8 秒、20 秒
    func setDeep(_ on: Bool) {
        lock.lock()
        cutter.gate.endSilenceMs = on ? Deep.endSilenceMs : 800
        cutter.maxSeconds = on ? Deep.maxSeconds : 20
        cutter.gate.maxMs = cutter.maxSeconds * 1000
        cutter.gate.followMs = on ? Deep.followMs : 0     // 346：说着话背景吵起来，也能判说完
        lock.unlock()
    }

    /// 来电话打断以后接着开（后台能不能再开话筒看系统，开不了回 false）
    func resume() -> Bool {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning { try engine.start() }
            lock.lock()
            lastBuffer = ProcessInfo.processInfo.systemUptime
            lock.unlock()
            return true
        } catch {
            return false
        }
    }

    /// keepSession（170）：重开时不放掉音频会话（一放一开，系统又改一遍格式、又喊「配置变了」）
    func stop(keepSession: Bool = false) {
        if let o = configObserver { NotificationCenter.default.removeObserver(o) }
        configObserver = nil
        lock.lock()
        running = false
        cutter = ClipCutter()
        queued = 0
        playGen += 1
        lock.unlock()
        player.stop()
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        synth.stopSpeaking(at: .immediate)
        if !keepSession { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    enum EarError: LocalizedError {
        case noInput(Double, Int)
        var errorDescription: String? {
            switch self {
            case .noInput(let rate, let ch): return "话筒这会儿没有声音格式（\(Int(rate)) Hz、\(ch) 声道）"
            }
        }
    }

    /// 139 挂了：话筒马上不听（引擎还转着，把嘟嘟放完）
    func deafen() {
        lock.lock()
        deaf = true
        lock.unlock()
    }

    /// 139：电话的音频会话选项。蓝牙耳机用它的麦：iOS 26 的 AirPods 高音质收音（bluetoothHighQualityRecording），
    /// 耳机不支持就退到 HFP（allowBluetoothHFP，SDK 写明两个一起给时 HFP 兜底）。挂了会话一放，歌回 A2DP 原音质
    static var callOptions: AVAudioSession.CategoryOptions {
        AudioRoute.options()
    }

    /// 117 插嘴：这一句的头 1 秒交出去对声纹
    func wantProbe() {
        lock.lock()
        probeWanted = true
        lock.unlock()
    }

    /// 117 插嘴的是别人：这一句录完扔掉
    func dropCurrentClip() {
        lock.lock()
        if cutter.speaking { dropClip = true }
        lock.unlock()
    }

    // ---------------------------------------------------------------- 听
    private func hear(_ buf: AVAudioPCMBuffer) {
        guard buf.frameLength > 0, let samples = toEar(buf), !samples.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        guard running, !deaf else { lock.unlock(); return }
        lastBuffer = now
        let playing = queued > 0
        let mute = !playing && now < mutedUntil
        let ev = cutter.feed(samples, mute: mute, strict: playing)
        var probe: Data?
        if probeWanted, cutter.speaking, cutter.clip.count >= ClipCutter.rate {
            probeWanted = false
            probe = Wav.encode(Array(cutter.clip.prefix(ClipCutter.rate)))
        }
        var dropThis = false
        if case .clip? = ev { dropThis = dropClip; dropClip = false }
        if case .tooShort? = ev { dropClip = false; probeWanted = false }
        let endSilence = cutter.gate.endSilenceMs / 1000
        let maxSeconds = cutter.maxSeconds
        let startCB = onStart, dropCB = onDrop, clipCB = onClip, bargeCB = onBarge, probeCB = onProbe
        lock.unlock()
        if let probe { probeCB?(probe) }
        switch ev {
        case .start?:
            if playing { bargeCB?() } else { startCB?() }
        case .tooShort?:
            dropCB?()
        case .clip(let s, let secs, let peak)?:
            if dropThis {
                dropCB?()
                return
            }
            let end = secs >= maxSeconds - 0.01 ? now : now - endSilence
            clipCB?(Wav.encode(s), secs, peak, end)
        case nil:
            break
        }
    }

    /// 话筒那一块 → 16 kHz 单声道浮点。转换器一直用同一个（接着上一块转，接缝不咔哒）
    private func toEar(_ b: AVAudioPCMBuffer) -> [Float]? {
        if converter == nil || converter?.inputFormat != b.format {
            converter = AVAudioConverter(from: b.format, to: earFormat)
            converter?.downmix = true
        }
        guard let conv = converter else { return nil }
        let cap = AVAudioFrameCount(Double(b.frameLength) * earFormat.sampleRate / b.format.sampleRate) + 256
        guard let out = AVAudioPCMBuffer(pcmFormat: earFormat, frameCapacity: cap) else { return nil }
        let fed = Once()
        var err: NSError?
        let st = conv.convert(to: out, error: &err) { _, status in
            if fed.take() {
                status.pointee = .haveData
                return b
            }
            status.pointee = .noDataNow
            return nil
        }
        guard st != .error, err == nil else { return nil }
        guard out.frameLength > 0, let d = out.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: d[0], count: Int(out.frameLength)))
    }

    // ---------------------------------------------------------------- 说
    /// 真正开始听的那一下：很短的「叮」（两个音，不念字）
    func chime() {
        let sr = playFormat.sampleRate
        let parts: [(Double, Double)] = [(1318.5, 0.07), (1760, 0.10)]
        let counts = parts.map { Int($0.1 * sr) }
        let total = counts.reduce(0, +)
        guard let buf = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(total)), let d = buf.floatChannelData else { return }
        var i = 0
        for (j, part) in parts.enumerated() {
            let n = counts[j]
            for k in 0..<n {
                let fadeIn = min(1, Double(k) / (0.004 * sr))
                let fadeOut = min(1, Double(n - k) / (0.03 * sr))
                d[0][i] = Float(sin(2 * Double.pi * part.0 * Double(k) / sr) * 0.22 * fadeIn * fadeOut)
                i += 1
            }
        }
        buf.frameLength = AVAudioFrameCount(total)
        schedule(buf, started: {}, done: {}, interrupt: true)
    }

    /// 139：电话的「嘟」：接通 1 声，挂断 2 声（425 Hz，像电话）
    func beep(_ times: Int) {
        let sr = playFormat.sampleRate
        let on = Int(0.16 * sr), off = Int(0.11 * sr)
        let total = max(1, times) * (on + off)
        guard let buf = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(total)), let d = buf.floatChannelData else { return }
        for i in 0..<total {
            let k = i % (on + off)
            guard k < on else { d[0][i] = 0; continue }
            let fade = min(1, Double(k) / (0.005 * sr), Double(on - k) / (0.02 * sr))
            d[0][i] = Float(sin(2 * Double.pi * 425 * Double(k) / sr) * 0.25 * fade)
        }
        buf.frameLength = AVAudioFrameCount(total)
        schedule(buf, started: {}, done: {}, interrupt: true)
    }

    /// 273 深聊在想的「嘀」：1 kHz、70 毫秒，响度是「嘟」的三分之一（-10 dB 左右，比说话声小一半以上）；
    /// 排在正在放的后面，不顶掉别的声音
    func tick() {
        let sr = playFormat.sampleRate
        let n = Int(0.07 * sr)
        guard let buf = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(n)), let d = buf.floatChannelData else { return }
        for k in 0..<n {
            let fade = min(1, Double(k) / (0.005 * sr), Double(n - k) / (0.03 * sr))
            d[0][k] = Float(sin(2 * Double.pi * 1000 * Double(k) / sr) * 0.08 * fade)
        }
        buf.frameLength = AVAudioFrameCount(n)
        schedule(buf, started: {}, done: {}, interrupt: false)
    }

    /// mp3 → 放的格式。坏的回 nil
    private func decode(_ data: Data) -> AVAudioPCMBuffer? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("yiye-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            try data.write(to: url, options: .atomic)
            let f = try AVAudioFile(forReading: url)
            guard let raw = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { return nil }
            try f.read(into: raw)
            return Ear.convert(raw, to: playFormat)
        } catch {
            return nil
        }
    }

    /// 放一段 mp3（顶掉正在放的）。放不了（坏的）返回 false
    func play(_ data: Data, started: @escaping @Sendable () -> Void, done: @escaping @Sendable () -> Void) -> Bool {
        guard let buf = decode(data) else { return false }
        schedule(buf, started: started, done: done, interrupt: true)
        return true
    }

    /// 117：回答的下一句，排在正在放的后面
    func enqueue(_ data: Data, started: @escaping @Sendable () -> Void, done: @escaping @Sendable () -> Void) -> Bool {
        guard let buf = decode(data) else { return false }
        schedule(buf, started: started, done: done, interrupt: false)
        return true
    }

    /// 117 插嘴：全停，排着的也不要了。他正说着：不压门槛
    func stopPlaying() {
        lock.lock()
        playGen += 1
        queued = 0
        mutedUntil = 0
        lock.unlock()
        player.stop()
        synth.stopSpeaking(at: .immediate)
    }

    /// 用苹果的中文嗓子念一句（只给不是固定的话用：大管家配的声音坏了时的回答字）。合成出不来声音就直接让系统念
    func speak(_ words: String, voice: AVSpeechSynthesisVoice?, started: @escaping @Sendable () -> Void, done: @escaping @Sendable () -> Void) {
        let u = AVSpeechUtterance(string: words)
        u.voice = voice
        let box = Collect()
        let fmt = playFormat
        synth.write(u) { [weak self] b in
            guard let pcm = b as? AVAudioPCMBuffer else { return }
            if pcm.frameLength == 0 {
                guard box.finish() else { return }
                let all = box.items.compactMap { Ear.convert($0, to: fmt) }
                guard let self else { return done() }
                if let one = Ear.join(all, fmt) {
                    self.schedule(one, started: started, done: done, interrupt: true)
                } else {
                    self.sayDirect(words, voice: voice)
                    started()
                    done()
                }
            } else {
                box.add(pcm)
            }
        }
    }

    private func sayDirect(_ words: String, voice: AVSpeechSynthesisVoice?) {
        let u = AVSpeechUtterance(string: words)
        u.voice = voice
        backup.speak(u)
    }

    /// interrupt：顶掉正在放的（叮、念的一句、老的一整段）；不顶：排在后面（回答的下一句）
    private func schedule(_ buf: AVAudioPCMBuffer, started: @escaping @Sendable () -> Void, done: @escaping @Sendable () -> Void, interrupt: Bool) {
        lock.lock()
        guard running else { lock.unlock(); return done() }
        if interrupt {
            playGen += 1
            queued = 0
        }
        queued += 1
        let g = playGen
        lock.unlock()
        if interrupt { player.stop() }
        player.scheduleBuffer(buf, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            if self.playGen == g {                      // 被顶掉、被插嘴停掉的那几段不算放完
                self.queued = max(0, self.queued - 1)
                if self.queued == 0 { self.mutedUntil = ProcessInfo.processInfo.systemUptime + 0.3 }
            }
            self.lock.unlock()
            done()
        }
        if !engine.isRunning { try? engine.start() }
        if !player.isPlaying { player.play() }
        started()
    }

    // ---------------------------------------------------------------- 小工具
    static func convert(_ b: AVAudioPCMBuffer, to fmt: AVAudioFormat) -> AVAudioPCMBuffer? {
        if b.format == fmt { return b }
        guard let conv = AVAudioConverter(from: b.format, to: fmt) else { return nil }
        let cap = AVAudioFrameCount(Double(b.frameLength) * fmt.sampleRate / b.format.sampleRate) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: cap) else { return nil }
        let fed = Once()
        var err: NSError?
        conv.convert(to: out, error: &err) { _, status in
            if fed.take() {
                status.pointee = .haveData
                return b
            }
            status.pointee = .endOfStream
            return nil
        }
        return err == nil && out.frameLength > 0 ? out : nil
    }

    static func join(_ bs: [AVAudioPCMBuffer], _ fmt: AVAudioFormat) -> AVAudioPCMBuffer? {
        let total = bs.reduce(0) { $0 + $1.frameLength }
        guard total > 0, let out = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: total), let d = out.floatChannelData else { return nil }
        var at = 0
        for b in bs {
            guard let s = b.floatChannelData else { continue }
            memcpy(d[0] + at, s[0], Int(b.frameLength) * MemoryLayout<Float>.size)
            at += Int(b.frameLength)
        }
        out.frameLength = AVAudioFrameCount(at)
        return out
    }

    private final class Collect: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var items: [AVAudioPCMBuffer] = []
        private var done = false
        func add(_ b: AVAudioPCMBuffer) { lock.lock(); items.append(b); lock.unlock() }
        func finish() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
    }
}
