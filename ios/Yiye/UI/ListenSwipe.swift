// 446（Song 12-17「我好像不能删除」）：听力里往右划扔——一行扔一条，组的小标题扔一整组。
// 跟便签列表的右滑（ListScreen 的 NoteListSwipe）一个样：纸条跟手指走、左边露红底加垃圾桶和「扔」、过了半宽轻震、松手飞出去。
// 听力页是 ScrollView 不是 List，那一套搬不过来，所以这里单写；过没过线、垃圾桶放哪照用 YiyeKit 的 SwipeTrash。
// 谁在用：ListenViews.swift 的 PlaylistScreen（行、组标题）。扔了干什么它不管（onTrash）。
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import YiyeKit

extension View {
    /// compact：矮的地方（组标题），垃圾桶和字排成一横
    func swipeToTrash(_ label: String, compact: Bool = false, onTrash: @escaping () -> Void) -> some View {
        modifier(SwipeToTrash(label: label, compact: compact, onTrash: onTrash))
    }
}

private struct SwipeToTrash: ViewModifier {
    let label: String
    let compact: Bool
    let onTrash: () -> Void
    @State private var dx: CGFloat = 0
    @State private var width: CGFloat = 0
    @State private var track = SwipeTrash(width: 1)
    @State private var dragging = false
    @State private var gone = false

    private static let buzz = UIImpactFeedbackGenerator(style: .medium)
    private static let iconW: CGFloat = 64

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .offset(x: dx)
            .background(alignment: .leading) { back }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            .gesture(RightSwipe(onMove: move, onEnd: end))
            .onAppear { dx = 0; gone = false }
    }

    /// 纸条后面露出来的红底：从原来的左边铺到它现在的左边
    private var back: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 2))
        return ZStack(alignment: .leading) {
            Color(uiColor: .systemRed)
            layout {
                Image(systemName: "trash.fill").font(.system(size: compact ? 13 : 18))
                Text(label).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(width: Self.iconW)
            .offset(x: CGFloat(track.iconX(Double(dx), iconWidth: Double(Self.iconW))))
        }
        .frame(width: max(0, dx), alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func move(_ x: CGFloat) {
        guard !gone else { return }
        if !dragging {
            dragging = true
            track = SwipeTrash(width: Double(width))
            Self.buzz.prepare()
        }
        dx = max(0, x)
        if track.move(Double(dx)) != .none {
            Self.buzz.impactOccurred()
            Self.buzz.prepare()
        }
    }

    /// x 是 nil = 被系统打断了：弹回去
    private func end(_ x: CGFloat?) {
        guard dragging, !gone else { return }
        dragging = false
        guard let x, track.release(Double(max(0, x))) else {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { dx = 0 }
            return
        }
        gone = true
        withAnimation(.easeIn(duration: 0.18)) {
            dx = width + 40
        } completion: {
            withAnimation(.easeOut(duration: 0.25)) { onTrash() }
            // 这一行收起以后把纸条放回原位：撤销回来时看得见
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { dx = 0; gone = false }
        }
    }
}

/// 只认往右、横比竖多、走过 12 点的拖。往下往上、往左一露头就让开，上下滚、点播放、点「文」照旧
private struct RightSwipe: UIGestureRecognizerRepresentable {
    var onMove: (CGFloat) -> Void
    var onEnd: (CGFloat?) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> RightSwipeRecognizer {
        let g = RightSwipeRecognizer()
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ g: RightSwipeRecognizer, context: Context) {
        switch g.state {
        case .began, .changed: onMove(g.dx)
        case .ended: onEnd(g.dx)
        case .cancelled, .failed: onEnd(nil)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// 上下滚的拖动等这一个先作废（跟 NoteListSwipe 一个办法），划纸条的时候整页不跟着晃
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }
}

private final class RightSwipeRecognizer: UIGestureRecognizer {
    private var finger: UITouch?
    /// 按在窗口里的哪儿（用窗口坐标：纸条自己在跟着手指挪）
    private var from = CGPoint.zero
    private(set) var dx: CGFloat = 0

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        if let finger {
            for t in touches where t !== finger { ignore(t, for: event) }
            return
        }
        guard let t = touches.first else { return }
        finger = t
        from = t.location(in: nil)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let finger, touches.contains(finger) else { return }
        let p = finger.location(in: nil)
        let x = p.x - from.x, y = p.y - from.y
        switch state {
        case .possible:
            if x >= 12, x > abs(y) {
                dx = x
                state = .began
            } else if x <= -4 || (abs(y) >= 4 && abs(y) >= x) {
                state = .failed
            }
        case .began, .changed:
            dx = x
            state = .changed
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        guard let finger, touches.contains(finger) else { return }
        state = state == .possible ? .failed : .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        guard let finger, touches.contains(finger) else { return }
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        finger = nil
        dx = 0
    }
}
