import SwiftUI
import YiyeKit

// 513 认知化粪池传书的样子：「传书」的入口（大标题右边；点一本还没放的书，下面是「从手机传这本」）、传着的那几行、文件选择器。
// 状态只用颜色和一圈进度（Song 12-19「改成用颜色来区分」）：浅绿 = 在电脑上了，冷色一圈 = 传着，灰圈 = 排着，灰点 = 没成。
// 只有要他动手的才出一句小字。状态在 Store/PoolPutDesk.swift；书脊从底下往上填那一笔在 PoolViews.swift 的 PoolSpine。

/// 「传书」/「从手机传这本」
struct PoolPutButton: View {
    /// 给书架上哪一本传；nil = 随便传，能多选
    let book: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { PoolPutDesk.shared.pick(for: book) } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold))
                Text(app.lang.t(book == nil ? "pool.put" : "pool.put.here")).font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(PoolInk.cool)
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(Capsule().fill(PoolInk.cool.opacity(0.13)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(book == nil ? "pool.put" : "pool.put.here")
    }
}

/// 传着的一行：左边一圈，右边文件名；要他动手的才多一句
struct PoolPutRow: View {
    let item: PoolPutItem
    let paired: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 10) {
            PoolPutRing(item: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: (item.name as NSString).deletingPathExtension)
                    .font(.system(size: 14))
                    .foregroundStyle(item.phase == .bad ? PoolInk.text3 : PoolInk.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let line {
                    Text(verbatim: line)
                        .font(.system(size: 12))
                        .foregroundStyle(PoolInk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(PoolInk.raised))
        .accessibilityElement(children: .combine)
        .accessibilityValue(item.landed ? "done" : item.phase == .bad ? "bad" : item.moving ? "sending" : "waiting")
    }

    private var line: String? {
        if item.phase == .bad { return item.why.isEmpty ? app.lang.t("book.badKind") : item.why }
        if item.landed { return nil }
        if !paired { return app.lang.t("pool.line.noPair") }
        return item.old ? app.lang.t("pool.tag.old") : nil
    }
}

/// 一圈：灰底，冷色走到哪是传到哪；成了变浅绿实心，没成一个灰点
private struct PoolPutRing: View {
    let item: PoolPutItem

    var body: some View {
        ZStack {
            if item.landed {
                Circle().fill(Color(Ink.ok)).frame(width: 10, height: 10)
            } else if item.phase == .bad {
                Circle().fill(PoolInk.text3).frame(width: 10, height: 10)
            } else {
                Circle().stroke(PoolInk.text3.opacity(0.6), lineWidth: 2)
                if item.moving {
                    Circle()
                        .trim(from: 0, to: max(0.06, item.progress))
                        .stroke(PoolInk.cool, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
        }
        .frame(width: 16, height: 16)
        .animation(.easeOut(duration: 0.4), value: item.progress)
    }
}

/// 系统的文件选择器（挂在书架那一页上）
struct PoolPutPicker: ViewModifier {
    @Bindable private var put = PoolPutDesk.shared

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $put.picking, allowedContentTypes: [.item], allowsMultipleSelection: put.target == nil) { r in
            if case .success(let urls) = r { put.add(urls) }
        }
    }
}
