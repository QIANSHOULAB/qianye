import SwiftUI

/// 状态用颜色和形状说、不写字（487 起，489 加样子；Song 12-19）。全 App 的小点只在这儿画。
/// done 浅绿实心点（做好了 / 收到了）、working 冷色实心点慢慢一明一暗（开了「减弱动态效果」就不动）、
/// queued 冷色空心圈（排着、停着）、none 灰色空心圈（没做 / 还没到）、stuck 紫色实心小方块（卡住，形状也不一样）。
enum StateKind: Equatable {
    case done, working, queued, none, stuck

    var color: UIColor {
        switch self {
        case .done: return Ink.ok
        case .working, .queued: return Ink.cool
        case .none: return Ink.text3
        case .stuck: return Ink.stuck
        }
    }
}

/// 一个小点（bar = 摆不下时细条里的一截，颜色照旧）。谁在用：StateDot（下面）、简写资料章名下面那一排（UI/BookViews.swift）
struct StateShape: View {
    let kind: StateKind
    var bar = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        if kind == .working && !still && ProcessInfo.processInfo.environment["YIYE_PROBE489"] == nil {
            // 只有这一个在动，别的不重画
            mark.phaseAnimator([false, true]) { dot, dim in dot.opacity(dim ? 0.3 : 1) } animation: { _ in .easeInOut(duration: 0.9) }
        } else {
            mark
        }
    }

    @ViewBuilder private var mark: some View {
        let color = Color(kind.color)
        if bar {
            switch kind {
            case .done, .working: Capsule().fill(color).frame(height: 4)
            case .queued, .none: Capsule().strokeBorder(color, lineWidth: 1).frame(height: 4)
            case .stuck: Rectangle().fill(color).frame(height: 8)
            }
        } else {
            switch kind {
            case .done, .working: Circle().fill(color).frame(width: 8, height: 8)
            case .queued, .none: Circle().strokeBorder(color, lineWidth: 1.5).frame(width: 8, height: 8)
            case .stuck: RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 8, height: 8)
            }
        }
    }
}

/// 发没发成功：灰色空心圈 = 还没到（在寄、没回执、没网）；浅绿实心点 = 大管家收到了。
/// 点一下冒一行小字，两三秒自己收掉；灰圈点一下还顺手再寄一回（again）。
/// 谁在用：回话气泡（UI/ReplyViews.swift）、汇报页那一行和答过的卡（UI/ReportViews.swift）。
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
            StateShape(kind: done ? .done : .none)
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
