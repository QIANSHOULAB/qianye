import SwiftUI
import YiyeKit

/// 426：聊天输入栏左边的话筒。点一下就开始听，说完停 3 秒自己收、自己发（send）；按住说照旧：按住、松手，字放进输入框（hold）看一眼再发。
/// 点和按在松手时分：按下 0.3 秒还没松就算按住（那时才开始录）；再短就是点一下。正在听的时候点一下：马上收、照样发。
struct TalkMic: View {
    /// 按住说认出来的字怎么放：不给就放小书童自己的输入框
    var hold: ((String) -> Void)?
    /// 点一下说完了：认出的字放进输入框并发出去
    let send: (String) -> Void
    @Environment(AppModel.self) private var app
    @State private var down = false
    @State private var held = false
    @State private var pending: Task<Void, Never>?

    var body: some View {
        let s = ShutongModel.shared
        let tap = TapTalk.shared
        let on = s.recording || tap.listening
        Image(systemName: on ? "mic.fill" : ((s.hearing || tap.busy) ? "ellipsis" : "mic"))
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(Color(on ? Ink.danger : Ink.text2))
            .frame(width: 44, height: 44)
            .background { Circle().fill(Color(Ink.btnPressed).opacity(on ? 1 : 0)) }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !down else { return }
                    down = true
                    held = false
                    if tap.listening { return }                       // 在听：松手就算点一下，收
                    pending = Task {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        guard !Task.isCancelled, down else { return }
                        held = true
                        s.startRecording(into: hold)
                    }
                }
                .onEnded { _ in
                    down = false
                    pending?.cancel(); pending = nil
                    if held { held = false; s.stopRecording() } else { tap.tap(send: send) }
                })
            .accessibilityLabel(app.lang.t("talk.mic"))
            .accessibilityIdentifier("talk.mic")
            .accessibilityValue(tap.listening ? "listening" : "")
    }

    /// 输入框里的提示字
    static func placeholder(_ t: Lang, idle: String) -> String {
        let s = ShutongModel.shared
        if TapTalk.shared.listening { return t.t("talk.listening") }
        return s.recording ? t.t("shutong.hold") : (s.hearing ? t.t("shutong.hearing") : idle)
    }
}
