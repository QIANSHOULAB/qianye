import SwiftUI

/// 发没发成功，用颜色说、不写字（487，Song 12-19）。两种样子：灰色空心圈 = 还没到（在寄、没回执、没网）；
/// 浅绿实心点 = 大管家收到了。点一下冒一行小字，两三秒自己收掉；灰圈点一下还顺手再寄一回（again）。
/// 谁在用：回话气泡（UI/ReplyViews.swift）、汇报页那一行和答过的卡（UI/ReportViews.swift）；489 的简写资料接着用这个。
struct StateDot: View {
    let done: Bool
    /// 旁白念的
    let label: String
    /// 点一下冒出来的那行
    let line: () -> String
    var again: (() -> Void)?
    @State private var shown = ""
    @State private var hide: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 2) {
            if !shown.isEmpty {
                Text(shown)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(Ink.text3))
                    .multilineTextAlignment(.trailing)
                    .transition(.opacity)
                    .accessibilityIdentifier("state.line")
            }
            dot
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
                .onTapGesture { tap() }
                .accessibilityElement()
                .accessibilityLabel(label)
                .accessibilityValue(done ? "done" : "waiting")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("state.dot")
        }
    }

    @ViewBuilder private var dot: some View {
        if done {
            Circle().fill(Color(Ink.ok)).frame(width: 8, height: 8)
        } else {
            Circle().strokeBorder(Color(Ink.text3), lineWidth: 1.5).frame(width: 8, height: 8)
        }
    }

    private func tap() {
        let text = line()                       // 先拿字（用的是上回寄的时间），再寄
        if !done { again?() }
        hide?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { shown = text }
        hide = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { shown = "" }
        }
    }
}
