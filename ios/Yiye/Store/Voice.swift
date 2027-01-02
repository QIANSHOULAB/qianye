import AVFoundation
import MediaPlayer
import Speech
import UIKit
import YiyeKit

/// 录一段：话筒 → 一边写 .m4a，一边喂给手机本机的 SpeechAnalyzer 转字（iOS 26 新接口，不上传）。
/// 认字用 SpeechTranscriber；这台手机没有它（或不认这个语言）就退到 DictationTranscriber。认不了也照样录音。
@MainActor @Observable
final class VoiceRecorder {
    enum Phase: Equatable { case idle, preparing, recording, finishing, denied, failed(String) }

    var phase: Phase = .idle
    /// 定稿的一段段
    var finals: [String] = []
    /// 还在变的那一段
    var volatile = ""
    /// 最近一串音量（0…1），画跳动的竖条
    var levels: [Float] = Array(repeating: 0, count: 28)
    var elapsed: TimeInterval = 0
    /// 一句状态：第一次下载语音模型、这回只录音……
    var note: String?

    var text: String { TransHeard.pick(heard)?.text ?? VoiceText.join(finals + [volatile]) }

    /// 403 翻译：同一段话另一种语言也听一遍（中英两路），每路带着把握，听把握大的那路。「录一段」不用，照旧一路
    private struct Ear { var lang = "", finals: [String] = [], volatile = "", sum = 0.0, count = 0, now: (sum: Double, count: Int) = (0, 0) }
    private var ears: [Ear] = []
    private var heard: [TransHeard] {
        ears.map { e in
            let n = e.count + e.now.count
            return TransHeard(lang: e.lang, text: VoiceText.join(e.finals + [e.volatile]), sure: n > 0 ? (e.sum + e.now.sum) / Double(n) : nil)
        }
    }

    let url = FileManager.default.temporaryDirectory.appendingPathComponent("yiye-rec-\(UUID().uuidString).m4a")

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var sink: TapSink?
    @ObservationIgnored private var analyzer: SpeechAnalyzer?
    @ObservationIgnored private var feed: AsyncStream<AnalyzerInput>.Continuation?
    @ObservationIgnored private var analyzeTask: Task<CMTime?, Never>?
    @ObservationIgnored private var resultsTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var startedAt: Date?

    /// 截图用：摆一个录到一半的样子
    func fake(text: [String], seconds: TimeInterval) {
        finals = text
        elapsed = seconds
        levels = (0..<28).map { i in Float(0.25 + 0.55 * abs(sin(Double(i) * 0.7))) }
        phase = .recording
    }

    func start(languageID: String, also: String? = nil, t: Lang) async {
        guard phase == .idle else { return }
        phase = .preparing
        guard await AVAudioApplication.requestRecordPermission() else { phase = .denied; return }
        let auth = await withCheckedContinuation { (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }

        // 认字的模块（不行就只录音）
        var modules: [any SpeechModule] = []
        var format: AVAudioFormat?
        if auth == .authorized || auth == .notDetermined {
            if let m = await Self.makeModule(Locale(identifier: languageID), sure: also != nil) {
                do {
                    modules = [m]
                    try await fetch(modules, t)
                    if let also, let m2 = await Self.makeModule(Locale(identifier: also), sure: true) {
                        do {
                            try await fetch([m2], t)
                            modules.append(m2)
                        } catch { note = nil }                        // 第二种语言的包没下来：先听一种
                    }
                    format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules)
                    if format == nil, modules.count > 1 {
                        modules.removeLast()
                        format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules)
                    }
                    if modules.count > 1, let also { ears = [Ear(lang: languageID), Ear(lang: also)] }
                } catch {
                    modules = []
                    note = t.f("voice.noModel", error.localizedDescription)
                }
            } else {
                note = t.t("voice.noLang")
            }
        } else {
            note = t.t("voice.noSpeech")
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: AudioRoute.options())
            try session.setActive(true)
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let inFormat = input.outputFormat(forBus: 0)
            let file = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: inFormat.sampleRate,
                AVNumberOfChannelsKey: inFormat.channelCount,
                AVEncoderBitRateKey: 64_000,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)

            var cont: AsyncStream<AnalyzerInput>.Continuation?
            if !modules.isEmpty, let format {
                let (stream, c) = AsyncStream<AnalyzerInput>.makeStream()
                cont = c
                let analyzer = SpeechAnalyzer(modules: modules)
                self.analyzer = analyzer
                analyzeTask = Task {
                    let last = try? await analyzer.analyzeSequence(stream)
                    return last
                }
                let two = modules.count > 1
                resultsTasks = modules.enumerated().map { k, m in Task { [weak self] in await self?.collect(m, ear: two ? k : nil) } }
            }
            feed = cont
            let sink = TapSink(file: file, from: inFormat, to: cont == nil ? nil : format, feed: cont) { [weak self] v in
                Task { @MainActor in self?.push(level: v) }
            }
            self.sink = sink
            input.installTap(onBus: 0, bufferSize: 4096, format: inFormat) { buf, _ in sink.handle(buf) }
            engine.prepare()
            try engine.start()
            self.engine = engine
            startedAt = Date()
            phase = .recording
            clockTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard let self, let s = self.startedAt else { return }
                    self.elapsed = Date().timeIntervalSince(s)
                }
            }
        } catch {
            stopAudio()
            phase = .failed(error.localizedDescription)
        }
    }

    /// 说完了：停话筒、等最后一段字定稿，交出录音文件和字
    func finish() async -> (url: URL, text: String, seconds: TimeInterval)? {
        guard phase == .recording else { return nil }
        phase = .finishing
        let seconds = elapsed
        stopAudio()
        feed?.finish()
        feed = nil
        if let analyzer, let analyzeTask {
            let last = await analyzeTask.value
            if let last { try? await analyzer.finalizeAndFinish(through: last) } else { await analyzer.cancelAndFinishNow() }
            for r in resultsTasks { await r.value }
        }
        volatile = ""
        phase = .idle
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard !ears.isEmpty else { return (url, VoiceText.join(finals), seconds) }
        if let best = TransHeard.pick(heard) { return (url, best.text, seconds) }
        // 两路一起听什么都没交出来：拿录音照老办法一种一种再听一遍
        for e in ears { if let s = await Self.reread(url, e.lang), !s.trimmed.isEmpty { return (url, s, seconds) } }
        return (url, "", seconds)
    }

    private func fetch(_ m: [any SpeechModule], _ t: Lang) async throws {
        guard let req = try await AssetInventory.assetInstallationRequest(supporting: m) else { return }
        note = t.t("voice.model")
        try await req.downloadAndInstall()
        note = nil
    }

    /// 录好的一段从头再听一遍（只听一种语言）
    private static func reread(_ url: URL, _ lang: String) async -> String? {
        guard let m = await makeModule(Locale(identifier: lang)), let file = try? AVAudioFile(forReading: url) else { return nil }
        let analyzer = SpeechAnalyzer(modules: [m])
        let words = Task { () -> String in
            var out: [String] = []
            do {
                if let m = m as? SpeechTranscriber { for try await r in m.results where r.isFinal { out.append(String(r.text.characters)) } }
                if let m = m as? DictationTranscriber { for try await r in m.results where r.isFinal { out.append(String(r.text.characters)) } }
            } catch {}
            return VoiceText.join(out)
        }
        do {
            if let last = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: last) } else { await analyzer.cancelAndFinishNow() }
        } catch { await analyzer.cancelAndFinishNow() }
        return await words.value
    }

    /// 不要了：停下、删掉录音
    func cancel() {
        stopAudio()
        feed?.finish()
        feed = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        resultsTasks.forEach { $0.cancel() }
        try? FileManager.default.removeItem(at: url)
        phase = .idle
    }

    private func stopAudio() {
        clockTask?.cancel()
        clockTask = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        sink = nil   // AVAudioFile 跟着释放，文件写完
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func push(level v: Float) {
        guard phase == .recording else { return }
        levels.removeFirst()
        levels.append(v)
    }

    private func got(_ words: AttributedString, final: Bool, ear: Int?) {
        let s = String(words.characters)
        if let k = ear {
            guard ears.indices.contains(k) else { return }
            var c = (sum: 0.0, count: 0)
            for r in words.runs { if let p = r.transcriptionConfidence { let n = words[r.range].characters.count; c.sum += p * Double(n); c.count += n } }
            if final { ears[k].finals.append(s); ears[k].volatile = ""; ears[k].sum += c.sum; ears[k].count += c.count; ears[k].now = (0, 0) } else { ears[k].volatile = s; ears[k].now = c }
            return
        }
        if final { finals.append(s); volatile = "" } else { volatile = s }
    }

    private func collect(_ module: any SpeechModule, ear: Int?) async {
        do {
            if let m = module as? SpeechTranscriber {
                for try await r in m.results { got(r.text, final: r.isFinal, ear: ear) }
            } else if let m = module as? DictationTranscriber {
                for try await r in m.results { got(r.text, final: r.isFinal, ear: ear) }
            }
        } catch {
            if ear == nil { note = error.localizedDescription }
        }
    }

    /// 先用 SpeechTranscriber（新、长段落好），没有就用 DictationTranscriber
    /// sure：每个字带上把握多大（中英两路一起听，靠它挑）
    static func makeModule(_ locale: Locale, sure: Bool = false) async -> (any SpeechModule)? {
        if SpeechTranscriber.isAvailable, let loc = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            if sure { return SpeechTranscriber(locale: loc, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [.transcriptionConfidence]) }
            return SpeechTranscriber(locale: loc, preset: .progressiveTranscription)
        }
        if let loc = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            if sure { return DictationTranscriber(locale: loc, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: [.transcriptionConfidence]) }
            return DictationTranscriber(locale: loc, preset: .progressiveLongDictation)
        }
        return nil
    }
}

/// 话筒回调在音频线程上跑：写文件、算音量、转成认字要的格式喂进去。不碰主线程的东西
final class TapSink: @unchecked Sendable {
    private let file: AVAudioFile
    private let converter: AVAudioConverter?
    private let outFormat: AVAudioFormat?
    private let feed: AsyncStream<AnalyzerInput>.Continuation?
    private let onLevel: @Sendable (Float) -> Void

    init(file: AVAudioFile, from: AVAudioFormat, to: AVAudioFormat?, feed: AsyncStream<AnalyzerInput>.Continuation?, onLevel: @escaping @Sendable (Float) -> Void) {
        self.file = file
        self.outFormat = to
        self.converter = to.flatMap { AVAudioConverter(from: from, to: $0) }
        self.feed = feed
        self.onLevel = onLevel
    }

    func handle(_ buffer: AVAudioPCMBuffer) {
        try? file.write(from: buffer)
        if let ch = buffer.floatChannelData?[0], buffer.frameLength > 0 {
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += ch[i] * ch[i] }
            let rms = sqrt(sum / Float(buffer.frameLength))
            let db = 20 * log10(max(rms, 1e-6))
            onLevel(min(1, max(0, (db + 55) / 45)))
        }
        guard let converter, let outFormat, let feed else { return }
        let cap = AVAudioFrameCount(Double(buffer.frameLength) * outFormat.sampleRate / buffer.format.sampleRate) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: cap) else { return }
        var given = false
        var err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return buffer
        }
        if err == nil, out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
    }
}

/// 一篇能放的：哪条笔记、哪段录音、标题、每句表
struct Track: Equatable {
    var note: UUID
    var path: String
    var title: String
    /// 922：每句的时间表用到了才解（列表上百篇，要用的只有正在放、打开原文的那一篇）
    private let sheet: MarkSheet
    var marks: [ListenMark] { sheet.marks }
    /// 144：哪天的（"yyyy-MM-dd"，笔记的 createdAt）；写字页那条用不着
    var day: String = ""

    init(note: UUID, path: String, title: String, marks: [ListenMark], day: String = "") {
        self.init(note: note, path: path, title: title, sheet: MarkSheet(marks), day: day)
    }

    init(note: UUID, path: String, title: String, sheet: MarkSheet, day: String = "") {
        self.note = note; self.path = path; self.title = title; self.sheet = sheet; self.day = day
    }
}

/// 922：一段录音的每句时间表：存着笔记里那串 JSON 原文，头一回要用才解，解过就留着。比两张一不一样，比原文就行，不用解开
final class MarkSheet: Equatable {
    let raw: String
    let path: String
    private var done: [ListenMark]?

    init(raw: String, path: String) { self.raw = raw; self.path = path }
    init(_ marks: [ListenMark]) { raw = ""; path = ""; done = marks }

    var marks: [ListenMark] {
        if let done { return done }
        let m = Listen.decode(raw)[path] ?? []
        done = m
        return m
    }

    static func == (a: MarkSheet, b: MarkSheet) -> Bool {
        if a === b { return true }
        return a.raw.isEmpty && b.raw.isEmpty ? a.marks == b.marks : a.raw == b.raw && a.path == b.path
    }
}

/// 放录音：同一时间只放一段。
/// 写字页的播放条：放一遍就停。听力播放列表：每篇放几遍（1/2/3/5/一直），放够了自动下一篇；倍速；原文里能锁住一句反复听。
/// 锁屏、耳机按键也能控制（反复听英语用）
/// 521：听力列表里每一段各记放到第几秒，下回从哪儿放到它都从那一句接着（规则在 YiyeKit 的 ListenSpot521，存取在 ListenSpots）
/// 922：开会话、开文件、起播、暂停、挪位置全排在 Ear.queue 那条后台队列上（跟耳朵开、放会话排一条队，不会撞），主线程只改样子：
/// 点一下马上变成「在放」，声音开好了跟上来。开着的时候（opening）点停、点哪句都先记在 playing、position 上，开好了照着来
@MainActor @Observable
final class AudioPlayback {
    static let shared = AudioPlayback()

    var current: String?
    var playing = false
    var position: TimeInterval = 0 { didSet { refreshSentence() } }
    var duration: TimeInterval = 0
    var rate: Float = 1 { didSet { let r = rate; onAudio { $0.rate = r }; nowPlaying() } }

    /// 播放列表（写字页那条只放一篇的，列表里就它一个）
    var queue: [Track] = [] { didSet { refreshSentence() } }
    var index = 0 { didSet { refreshSentence() } }
    /// 列表模式：每篇放几遍（0 = 一直放）
    var repeatTarget = 3
    /// 这篇已经放完几遍
    var passes = 0
    var playlist = false
    /// 单句循环：锁在哪一句（nil = 不锁）
    var locked: Int?
    /// 🔁（112 整串循环，144 挑哪几天）：开着就只在亮着的那几天里转，最后一篇放完回亮着的第一篇
    var loop = ListenLoop()
    /// 一篇第一次完整放完一遍（112：记 heardAt）
    @ObservationIgnored var onHeard: ((UUID) -> Void)?
    /// 508：听力列表里换到一篇开始放 / 放到队尾停了。记「听到哪」、排队都挂在这上面，跟哪一页开着没关系
    @ObservationIgnored var onTrack: ((UUID) -> Void)?
    @ObservationIgnored var onEnded: ((UUID) -> Void)?
    /// 508：放到队尾停住了（再点播放，后头来了新的段就接新的）
    @ObservationIgnored private var ended = false

    var track: Track? { queue.indices.contains(index) ? queue[index] : nil }

    /// 521：每段停在哪（AppModel 开张时给；没给就不记）
    @ObservationIgnored var spots: ListenSpots?
    /// 521：position 现在说的是哪一篇。换段时 queue 先换了，记的时候认它；写字页那条、录音换掉了的：nil，不记
    @ObservationIgnored private var spotTrack: Track?
    /// 521：装上时摆在第几秒。还停在这儿（没放、没拖）就不记，免得越退越靠前
    @ObservationIgnored private var untouched: TimeInterval = 0
    /// 521：这回是接着放的：上回记的秒数。开好知道真时长了，再判一次是不是快放完了
    @ObservationIgnored private var fromSpot: TimeInterval?
    @ObservationIgnored private var keptAt = Date.distantPast
    var marks: [ListenMark] { track?.marks ?? [] }
    /// 354：正在放第几句。存下来、只在换句的时候才变：原文页每行都读它，以前它是 position 算出来的，
    /// 一秒 20 次的进度刷新把整页每一行都重算一遍，滑着滑着就卡
    private(set) var sentence: Int?
    private func refreshSentence() {
        let s = Listen.index(at: position, in: marks)
        if s != sentence { sentence = s }
    }

    @ObservationIgnored private var player: AVAudioPlayer?
    /// 922：正在后台开这一篇（player 还是 nil）；gate：第几回开的，轮到时已经换了别的、停了就不开（不然会盖掉录音、同传刚开的会话）；inFlight：后台还有几件活没干完，没干完别去问它放到哪了
    @ObservationIgnored private var opening = false
    @ObservationIgnored private let gate = Gate()
    /// 还没开好就点了停：不开了，这一篇先搁着，点接着放再开
    @ObservationIgnored private var parked = false
    /// 手里有没有一篇（在放、停着、正在开、搁着）
    private var holding: Bool { player != nil || opening || parked }
    @ObservationIgnored private var inFlight = 0
    @ObservationIgnored private var store: AttachmentStore?
    @ObservationIgnored private var tick: Task<Void, Never>?
    @ObservationIgnored private var durations: [String: TimeInterval] = [:]
    @ObservationIgnored private var remoteReady = false
    @ObservationIgnored private let delegate = PlayerDelegate()

    /// 文件换过了（重新念的），时长别用老的
    func forget(_ name: String) {
        for k in durations.keys where k.hasSuffix(name) { durations[k] = nil }
        // 521：录音换了，老的秒数作废。手里正拿着它：不再记；停着的话把老的那份放掉，再点开新录音、从头
        spots?.forget(recording: name)
        guard let t = spotTrack, (t.path as NSString).lastPathComponent == name else { return }
        spotTrack = nil
        guard !playing, holding else { return }
        _ = gate.next()
        opening = false
        onAudio { $0.stop() }
        player = nil
        parked = true
        locked = nil
        passes = 0
        position = 0
        nowPlaying()
    }

    /// 521：把手里这段放到哪记下来。点停、拖、跳句、换段、退到后台、正在放时每 5 秒
    func keepSpot() {
        guard let t = spotTrack, position != untouched else { return }
        keptAt = Date()
        spots?.keep(t, at: position, duration: duration)
    }

    /// 521：笔记真删了
    func dropSpot(_ note: UUID) {
        if spotTrack?.note == note { spotTrack = nil }
        spots?.forget(note)
    }

    /// 列表里一行多长：量过的直接回；没量过先回 0，后台量好了 measured 加一，列表跟着重画（922：以前一行一个，在主线程上开文件量）
    private(set) var measured = 0
    @ObservationIgnored private var measuring: Set<String> = []
    private static let ruler = DispatchQueue(label: "lab.qianshou.yiye.ruler", qos: .userInitiated)

    func length(_ rel: String, store: AttachmentStore) -> TimeInterval {
        if let d = durations[rel] { return d }
        guard measuring.insert(rel).inserted else { return 0 }
        let url = store.url(rel)
        AudioPlayback.ruler.async {
            let d = (try? AVAudioPlayer(contentsOf: url))?.duration ?? 0
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.measuring.remove(rel)
                    if self.durations[rel] == nil { self.durations[rel] = d }
                    if self.measuring.isEmpty { self.measured += 1 }        // 一屏十来行一起量，量完一起画
                }
            }
        }
        return 0
    }

    func duration(_ rel: String, store: AttachmentStore) -> TimeInterval {
        if let d = durations[rel] { return d }
        let d = (try? AVAudioPlayer(contentsOf: store.url(rel)))?.duration ?? 0
        durations[rel] = d
        return d
    }

    /// 写字页播放条上的那个钮：没在放这段就从头放（放一遍），在放就暂停 / 接着放
    func toggle(_ rel: String, store: AttachmentStore, note: UUID? = nil, marks: [ListenMark] = [], title: String = "") {
        if current == rel, holding { playing ? pause() : resume(); return }
        playlist = false
        queue = [Track(note: note ?? UUID(), path: rel, title: title, marks: marks)]
        index = 0
        load(store: store, play: true)
    }

    /// 听力播放列表：从第 i 篇开始
    func play(_ tracks: [Track], from i: Int, store: AttachmentStore) {
        guard tracks.indices.contains(i) else { return }
        playlist = true
        queue = tracks
        index = i
        load(store: store, play: true)
    }

    /// time = nil：听力列表里问「这段上回到哪」（521，就这一处问），写字页那条从头
    private func load(store: AttachmentStore, at time: TimeInterval? = nil, play: Bool) {
        tick?.cancel()
        keepSpot()                                          // 521：换段之前，手上这段先记下
        self.store = store
        guard let t = track else { stop(); return }
        HangCrumbs.shared.did("点了播放")
        let old = player
        player = nil
        opening = true
        parked = false
        let mine = gate.next(), gate = self.gate
        current = t.path
        duration = durations[t.path] ?? 0
        spotTrack = playlist ? t : nil
        let saved = time == nil && playlist ? spots?.spot(t.note) : nil
        position = max(0, time ?? ListenSpotRule.start(saved, path: t.path, marks: saved == nil ? [] : t.marks))
        fromSpot = position > 0 ? saved?.t : nil
        untouched = position
        keptAt = Date()
        passes = 0
        locked = nil
        ended = false
        playing = play
        setUpRemote()
        nowPlaying()
        let url = store.url(t.path), hands = delegate
        hands.onFinish = { [weak self] p in self?.finishedOnce(p) }
        AudioPlayback.behind({
            old?.stop()
            return gate.holds(mine) ? AudioPlayback.open(url, hands) : nil
        }, then: { [weak self] p in self?.opened(p, t, mine) })
    }

    /// 在后台队列上：开会话、开文件、备好
    nonisolated private static func open(_ url: URL, _ hands: PlayerDelegate) -> AVAudioPlayer? {
        do {
            try AudioRoute.listen()
            let p = try AVAudioPlayer(contentsOf: url)
            p.enableRate = true
            p.delegate = hands
            p.prepareToPlay()
            return p
        } catch { return nil }
    }

    /// 开好了（回到主线程）：照这会儿的样子来——他可能已经点了停、点了别的句
    private func opened(_ p: AVAudioPlayer?, _ t: Track, _ mine: Int) {
        guard gate.holds(mine) else {                         // 又换了一篇、停了：这份不要了
            if let p { AudioPlayback.behind({ p.stop() }, then: {}) }
            return
        }
        opening = false
        guard let p else {
            // 这篇放不了：列表里就跳下一篇
            if playlist, index + 1 < queue.count, let store { index += 1; load(store: store, play: playing) } else { stop() }
            return
        }
        player = p
        duration = p.duration
        durations[t.path] = p.duration
        var at = max(0, min(position, p.duration))
        let r = rate, go = playing, still = position == untouched
        if let last = fromSpot, ListenSpotRule.finished(last, duration: p.duration) {       // 521：快放完了的当放完，从头
            at = 0
            spots?.forget(t.note)
        }
        fromSpot = nil
        position = at
        if still { untouched = at }
        onAudio {
            $0.rate = r
            if at > 0 { $0.currentTime = at }
            if go { $0.play() }
        }
        nowPlaying()
        startTick()
        if playlist { onTrack?(t.note) }
    }

    /// 922：慢活放到后台队列上做，做完回主线程。App 在后台（锁屏）时当场做完：没有界面可卡，
    /// 一篇放完接下一篇中间也不能空着，空着系统会把 App 停掉
    private static func behind<T>(_ job: @escaping () -> T, then: @escaping @MainActor (T) -> Void) {
        if UIApplication.shared.applicationState == .background { then(Ear.queue.sync(execute: job)); return }
        Ear.queue.async {
            let r = job()
            DispatchQueue.main.async { MainActor.assumeIsolated { then(r) } }
        }
    }

    /// 对正在放的那一份动手（起、停、挪、倍速），按先后排队
    private func onAudio(_ f: @escaping (AVAudioPlayer) -> Void) {
        guard let p = player else { return }
        inFlight += 1
        AudioPlayback.behind({ f(p) }, then: { [weak self] in self?.inFlight -= 1 })
    }

    /// 挪到第几秒
    private func move(to t: TimeInterval) {
        position = max(0, t)
        let at = position
        onAudio { $0.currentTime = at }
        untouched = -1                                      // 521：他自己挪的（拖、跳句、回开头），记下
        fromSpot = nil
        keepSpot()
    }

    func pause() {
        if opening { _ = gate.next(); opening = false; parked = true }
        onAudio { $0.pause() }
        playing = false
        nowPlaying()
        keepSpot()
    }

    func resume() {
        guard holding else {
            // 录过一段语音以后播放器整个放掉了（stop），列表和那一行还在：从记着的那句重新开，不然这一行点了没反应
            if playlist, track != nil, let store { load(store: store, play: true) }
            return
        }
        // 508：一本书放完最后一段停住了，后头又来了新的段：接新的，不把放完的那段再来一遍
        if ended, playlist, let day = track?.day, day.hasPrefix("book:"), index + 1 < queue.count { nextTrack(); if playing { return } }
        if parked, let store {                              // 刚才没等开好就停了：从停的地方开
            let i = locked
            load(store: store, at: position, play: true)
            locked = i
            return
        }
        HangCrumbs.shared.did("点了播放")
        ended = false
        playing = true
        nowPlaying()
        guard !opening else { return }                      // 还在开：开好了自己放
        onAudio { $0.play() }
        startTick()
    }

    func seek(_ rel: String, to fraction: Double, store: AttachmentStore) {
        guard current == rel, holding else { return }
        move(to: max(0, min(1, fraction)) * duration)
        if locked != nil { locked = sentence }
        nowPlaying()
    }

    /// 跳到第 i 句；单句循环开着就锁到这句
    func jump(to i: Int) {
        guard marks.indices.contains(i) else { return }
        guard holding else {                                 // 同上：播放器放掉了，从这句开
            if playlist, let store { load(store: store, at: marks[i].t, play: true) }
            return
        }
        move(to: marks[i].t)
        if locked != nil { locked = i }
        if !playing { resume() } else { nowPlaying() }
    }

    /// 单句循环开关：开就锁在正在放的这句
    func toggleSentenceLoop() {
        locked = locked == nil ? (sentence ?? 0) : nil
    }

    /// 222：卡片上点「单句循环」：跳到第 i 句锁住；本来就锁着它：解开
    func loopSentence(_ i: Int) {
        if locked == i { locked = nil; return }
        guard marks.indices.contains(i) else { return }
        jump(to: i)
        locked = i
    }

    func nextTrack() {
        // 144：🔁 开着时下一篇也只在亮着的那几天里找（到底回亮着的第一篇）
        guard let store, let next = loop.next(after: index, dayOf: queue.map(\.day)) else { return }
        index = next
        load(store: store, play: true)
    }

    /// 144：列表变了（来了新稿子、清掉了旧的）：换上新的队，正在放的那篇不动
    func refresh(_ tracks: [Track]) {
        guard playlist, let cur = track, queue != tracks, let i = tracks.firstIndex(where: { $0.note == cur.note && $0.path == cur.path }) else { return }
        queue = tracks
        index = i
    }

    /// 446：扔掉了几篇：从队里拿掉。正在放的那篇在里面：接着放队里下一段（停着的就停在下一段开头），没有下一段就停
    func drop(_ notes: Set<UUID>) {
        guard let cur = track else { return }
        let kept = queue.filter { !notes.contains($0.note) }
        if !notes.contains(cur.note) {
            guard kept.count != queue.count, let i = kept.firstIndex(where: { $0.note == cur.note && $0.path == cur.path }) else { return }
            queue = kept
            index = i
            return
        }
        let before = queue[..<index].filter { !notes.contains($0.note) }.count       // 它后面头一段在 kept 里排第几
        if playlist, let store, let next = loop.next(after: before - 1, dayOf: kept.map(\.day)) {
            let was = playing
            queue = kept
            index = next
            load(store: store, play: was)
        } else {
            stop()
            playlist = false
            queue = []
            index = 0
        }
    }

    func previousTrack() {
        guard let store else { return }
        if position > 3 || index == 0 { move(to: 0); passes = 0; if !playing { resume() }; nowPlaying(); return }
        index -= 1
        load(store: store, play: true)
    }

    func nextSentence() {
        guard !marks.isEmpty else { return }
        let i = (locked ?? sentence ?? -1) + 1
        if marks.indices.contains(i) { jump(to: i) }
    }

    func previousSentence() {
        guard !marks.isEmpty else { return }
        let cur = locked ?? sentence ?? 0
        let i = position - marks[cur].t < 1.0 ? max(0, cur - 1) : cur
        jump(to: i)
    }

    func stop() {
        keepSpot()                                          // 521：position 清成 0 之前记
        spotTrack = nil
        tick?.cancel()
        _ = gate.next()
        opening = false
        parked = false
        onAudio { $0.stop() }
        player = nil
        current = nil
        playing = false
        position = 0
        locked = nil
        passes = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// 放完一遍：列表模式按遍数重来或下一篇；写字页那条放完就停
    private func finishedOnce(_ who: AVAudioPlayer) {
        guard let store, let p = player, p === who else { return }      // 刚换掉的那篇的尾巴不算
        passes += 1
        if passes == 1, let t = track { onHeard?(t.note) }
        if let t = spotTrack { spots?.forget(t.note) }     // 521：放完一遍就忘了，再点从头
        if playlist, repeatTarget == 0 || passes < repeatTarget {
            position = 0
            untouched = 0
            onAudio { $0.currentTime = 0; $0.play() }
            nowPlaying()
            return
        }
        if playlist, let next = loop.next(after: index, dayOf: queue.map(\.day)) {
            spotTrack = nil                                 // 521：放完的这篇别再记
            index = next
            load(store: store, play: true)
            return
        }
        playing = false
        move(to: 0)
        nowPlaying()
        if playlist, let t = track { ended = true; onEnded?(t.note) }
    }

    private func startTick() {
        tick?.cancel()
        tick = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard let self else { return }
                if self.inFlight > 0 { continue }                     // 922：后台正在动它，这会儿问放到哪了要等
                guard let p = self.player else { return }
                // 单句循环：到这句结尾就回到这句开头
                if let i = self.locked, self.playing {
                    let span = Listen.span(i, in: self.marks, duration: p.duration)
                    if p.currentTime >= span.end - 0.03 || !p.isPlaying {
                        self.position = span.start
                        self.onAudio { $0.currentTime = span.start; if !$0.isPlaying { $0.play() } }
                        continue
                    }
                }
                self.position = p.currentTime
                if self.playing, Date().timeIntervalSince(self.keptAt) >= ListenSpotRule.every { self.keepSpot() }
                if !self.playing && !p.isPlaying { return }
            }
        }
    }

    // ---------------------------------------------------------------- 锁屏、耳机
    private func nowPlaying() {
        guard holding else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: (track?.title).flatMap { $0.isEmpty ? nil : $0 } ?? "ONE",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? Double(rate) : 0.0,
        ]
    }

    private func setUpRemote() {
        guard !remoteReady else { return }
        remoteReady = true
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { if self?.playing == true { self?.pause() } else { self?.resume() } }
            return .success
        }
        // 耳机按两下 / 锁屏的下一首：列表里跳下一篇；只有一篇时跳下一句
        c.nextTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { guard let self else { return }; if self.queue.count > 1 { self.nextTrack() } else { self.nextSentence() } }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { guard let self else { return }; if self.queue.count > 1 { self.previousTrack() } else { self.previousSentence() } }
            return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated {
                guard let self, self.holding else { return }
                self.move(to: e.positionTime)
                self.nowPlaying()
            }
            return .success
        }
    }
}

/// 922：第几回开的。主线程上发号，后台队列上轮到时问一声还作不作数
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func next() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
    func holds(_ k: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return n == k }
}

/// AVAudioPlayer 放完的回调（在别的线程来）转回主线程
final class PlayerDelegate: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
    var onFinish: (@MainActor (AVAudioPlayer) -> Void)?
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let f = onFinish
        Task { @MainActor in f?(player) }
    }
}
