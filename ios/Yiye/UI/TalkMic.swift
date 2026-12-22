import SwiftUI
import YiyeKit

/// 426：聊天输入栏左边的话筒。点一下就开始听，说完停 3 秒自己收、自己发（send）；按住说照旧：按住、松手，字放进输入框（hold）看一眼再发。
/// 点和按在松手时分：按下 0.3 秒还没松就算按住（那时才开始录）；再短就是点一下。正在听的时候点一下：马上收、照样发。
/// 485：给了 clip 的（小书童、合伙人、群）发语音条，不转字：按住说松手就发、往上滑取消；点一下说完停 3 秒发的也是语音条。
struct TalkMic: View {
    /// 485：语音条怎么发。给了它，下面两个（转字的老路，认知化粪池还在用）就不用了
    var clip: ((VoiceClip485) -> Void)?
    /// 487：一页上不止一个话筒时（答题卡一张一个）认得是按的哪个
    var owner = ""
    /// 按住说认出来的字怎么放：不给就放小书童自己的输入框
    var hold: ((String) -> Void)?
    /// 点一下说完了：认出的字放进输入框并发出去
    var send: (String) -> Void = { _ in }
    /// 在听的时候话筒什么颜色（503 斗蛐蛐那一页不用红）
    var live: UIColor = Ink.danger
    var idle: UIColor = Ink.text2
    @Environment(AppModel.self) private var app
    @State private var down = false
    @State private var held = false
    @State private var pending: Task<Void, Never>?
    /// 手指还在上面（在列表里可能被滚动抢走，那时收不到 onEnded）
    @GestureState private var touching = false

    var body: some View {
        let s = ShutongModel.shared
        let tap = TapTalk.shared
        let bar = VoiceBar.shared
        let mine = bar.owner == owner
        let on = mine && (s.recording || bar.recording || tap.listening)
        Image(systemName: mine && bar.cancelling ? "trash.fill" : on ? "mic.fill" : (mine && (s.hearing || tap.busy) ? "ellipsis" : "mic"))
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(Color(on ? live : idle))
            .frame(width: 44, height: 44)
            .background { Circle().fill(Color(Ink.btnPressed).opacity(on ? 1 : 0)) }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($touching) { _, on, _ in on = true }
                .onChanged { g in
                    if held, clip != nil { bar.cancelling = g.translation.height < -60 }       // 485：往上滑 = 不发了
                    guard !down else { return }
                    down = true
                    held = false
                    if tap.listening { return }                       // 在听：松手就算点一下，收
                    bar.owner = owner
                    pending = Task {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        guard !Task.isCancelled, down else { return }
                        held = true
                        if clip != nil { bar.holdStart() } else { s.startRecording(into: hold) }
                    }
                }
                .onEnded { _ in
                    down = false
                    pending?.cancel(); pending = nil
                    if held {
                        held = false
                        if let clip { bar.holdEnd(send: clip) } else { s.stopRecording() }
                    } else if let clip { tap.tap(clip: clip) } else { tap.tap(send: send) }
                })
            .onChange(of: touching) { _, still in
                guard !still, down else { return }                    // 手势被抢走：录着的不发
                down = false
                pending?.cancel(); pending = nil
                guard held else { return }
                held = false
                if clip != nil { bar.cancelling = true; bar.holdEnd { _ in } } else { s.stopRecording() }
            }
            .accessibilityLabel(app.lang.t("talk.mic"))
            .accessibilityIdentifier("talk.mic")
            .accessibilityValue(mine && tap.listening ? "listening" : "")
    }

    /// 输入框里的提示字
    static func placeholder(_ t: Lang, idle: String, owner: String = "") -> String {
        let s = ShutongModel.shared
        if VoiceBar.shared.owner != owner { return idle }
        if VoiceBar.shared.recording { return t.t(VoiceBar.shared.cancelling ? "voice.cancel" : "voice.release") }
        if TapTalk.shared.listening { return t.t("talk.listening") }
        return s.recording ? t.t("shutong.hold") : (s.hearing ? t.t("shutong.hearing") : idle)
    }
}

/// 话筒、输入框、发送键这一条：合伙人和群的聊天窗底下、汇报页的回话栏（487）同一个零件
struct TalkBar: View {
    @Binding var text: String
    let idle: String
    var typing: FocusState<Bool>.Binding
    var owner = ""
    let inputID: String
    let sendID: String
    let send: () -> Void
    let clip: (VoiceClip485) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        let canSend = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        HStack(alignment: .bottom, spacing: 8) {
            // 485：按住说、松手发语音条；点一下说完停 3 秒自己发，也是语音条
            TalkMic(clip: clip, owner: owner)
            TextField(TalkMic.placeholder(t, idle: idle, owner: owner), text: $text, axis: .vertical)
                .font(.system(size: 17))
                .lineLimit(1...5)
                .focused(typing)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(Ink.paper)) }
                .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color(Ink.paperEdge), lineWidth: 0.75) }
                .accessibilityIdentifier(inputID)
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Color(canSend ? Ink.accent : Ink.text3))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel(t.t("shutong.send"))
            .accessibilityIdentifier(sendID)
        }
    }
}

/// 输入栏的底（跟聊天窗一样的那条）
struct TalkBarBack: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                ZStack(alignment: .top) {
                    LinearGradient(colors: [Color(Ink.barTop), Color(Ink.barBottom)], startPoint: .top, endPoint: .bottom)
                    Rectangle().fill(Color(Ink.barLine)).frame(height: 0.5)
                }
                .ignoresSafeArea(edges: .bottom)
            }
    }
}
