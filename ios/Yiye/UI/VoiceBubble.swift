import SwiftUI
import YiyeKit

/// 485：他发的语音条。点一下放，长按看大管家听成了什么（平时不显示）
struct VoiceBubble: View {
    let clip: VoiceClip485
    /// 大管家还不认语音条
    let deaf: Bool
    let resend: () -> Void
    @Environment(AppModel.self) private var app
    @State private var showHeard = false

    private var t: Lang { app.lang }
    /// 越长的条越宽，跟微信一个意思
    private var width: CGFloat { min(230, 80 + CGFloat(clip.secs) * 5) }

    var body: some View {
        let playing = VoiceBar.shared.playing == clip.file
        VStack(alignment: .trailing, spacing: 3) {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Text(clip.label).font(.system(size: 16).monospacedDigit())
                Image(systemName: "wave.3.left")
                    .font(.system(size: 15, weight: .semibold))
                    .symbolEffect(.variableColor.iterative, isActive: playing)
            }
            .foregroundStyle(Color(Ink.text))
            .padding(.horizontal, 12)
            .frame(width: width, height: 40)
            .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(Ink.accent).opacity(0.16)) }
            .contentShape(Rectangle())
            .onTapGesture { VoiceBar.shared.toggle(clip.file) }
            .onLongPressGesture(minimumDuration: 0.4) { withAnimation(.easeOut(duration: 0.15)) { showHeard.toggle() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(t.t("voice.bar")) \(clip.label)")
            .accessibilityIdentifier("voice.bar")
            .accessibilityValue(playing ? "playing" : "")
            if clip.ears == "sensevoice" { small(t.t("voice.local")) }
            if showHeard {
                Text(clip.heard ?? t.t("voice.noHeard"))
                    .font(.system(size: 14))
                    .foregroundStyle(Color(Ink.text2))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(Ink.text3).opacity(0.10)) }
                    .accessibilityIdentifier("voice.heard")
            }
            if deaf {
                small(t.t("voice.deaf"))
                Button(t.t("voice.resend"), action: resend)
                    .buttonStyle(PlainTextButtonStyle())
                    .font(.system(size: 13))
            }
        }
    }

    private func small(_ s: String) -> some View {
        Text(s).font(.system(size: 12)).foregroundStyle(Color(Ink.text3))
    }
}
