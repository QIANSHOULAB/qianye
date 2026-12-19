import SwiftUI
import YiyeKit

/// 487 回话栏发出去的话（一条一个气泡，尾巴上一个小点），和写字页底下那一摞。账在 Store/ReplyDesk.swift。
/// 谁在用：写字页（EditorScreen）、汇报页的答题卡和答过的卡（ReportViews）。
struct ReplyThread: View {
    /// 便签 UUID / 卡号
    let key: String

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ForEach(ReplyDesk.shared.book.messages(key)) { m in ReplyRow(msg: m) }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct ReplyRow: View {
    let msg: ReplyMsg
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .bottom, spacing: 0) {
                Spacer(minLength: 32)
                if let clip = msg.voice {
                    VoiceBubble(clip: clip, deaf: false, resend: {})
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(msg.text)
                        .font(.system(size: 16))
                        .foregroundStyle(Color(Ink.text))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(Ink.accent).opacity(0.16)) }
                        .accessibilityIdentifier("reply.bubble")
                }
                StateDot(done: msg.delivered,
                         label: msg.delivered ? t.f("reply.got", ReplyDesk.clock(msg.gotAt)) : t.t("reply.pending"),
                         line: { msg.delivered ? t.f("reply.butlerGot", ReplyDesk.clock(msg.gotAt)) : t.f("reply.resent", ReplyDesk.clock(msg.at)) },
                         again: { ReplyDesk.shared.resend(msg.rid) })
            }
            if let done = msg.done, !done.isEmpty {
                Text(done)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(Ink.text2))
                    .multilineTextAlignment(.trailing)
                    .padding(.trailing, 24)
                    .accessibilityIdentifier("reply.answer")
            }
        }
    }
}

/// 写字页底下回话栏上面那一摞：多高占多高，最多 220，超过了自己滚、停在最新一条
struct ReplyStack: View {
    let key: String
    @State private var height: CGFloat = 0

    var body: some View {
        if !ReplyDesk.shared.book.messages(key).isEmpty {
            ScrollView {
                ReplyThread(key: key)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .defaultScrollAnchor(.bottom)
            .frame(height: min(height, 220))
        }
    }
}
