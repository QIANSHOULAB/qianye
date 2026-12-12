import SwiftUI
import UIKit
import YiyeKit

// 388 翻译 · 两张列表：翻过的（能搜、点开回到那次、左滑删），车间方言库（能看、改、删、自己加）。长相照废纸篓那页。

// ---------------------------------------------------------------- 翻过的
struct TransHistoryPage: View {
    @Environment(AppModel.self) private var app
    @State private var asked = ""

    private var t: Lang { app.lang }

    var body: some View {
        let d = TransDesk.shared
        let found = d.book.search(asked)
        VStack(spacing: 0) {
            TransListBar(title: t.t("trans.history"))
            if d.book.entries.isEmpty {
                TransEmpty(symbol: "clock", text: t.t("trans.history.empty"))
            } else {
                SearchField(text: $asked, placeholder: t.t("trans.history.search"))
                if found.isEmpty {
                    TransEmpty(symbol: "magnifyingglass", text: t.t("trans.history.none"))
                } else {
                    List(found) { e in
                        Button { d.look(e) } label: { TransEntryRow(entry: e) }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(Color(Ink.rule))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) { d.remove(e) } label: { Label(t.t("trans.delete"), systemImage: "trash") }
                                    .tint(.red)
                            }
                            .accessibilityIdentifier("trans.entry")
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .scrollDismissesKeyboard(.immediately)
                }
            }
        }
    }
}

/// 一条：照片带小图；文字上面原文头一句、下面译文头一句
private struct TransEntryRow: View {
    let entry: TransEntry
    @Environment(AppModel.self) private var app

    var body: some View {
        let undone = entry.reply.text.isEmpty
        HStack(spacing: 12) {
            if entry.isPhoto {
                Group {
                    if let i = TransDesk.shared.thumb(entry) { Image(uiImage: i).resizable().scaledToFill() } else { Color(Ink.btnPressed) }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(undone ? app.lang.t("trans.history.undone") : entry.headline)
                    .font(.system(size: 17))
                    .foregroundStyle(Color(undone ? Ink.text3 : Ink.text))
                if !second.isEmpty {
                    Text(second).font(.system(size: 13)).foregroundStyle(Color(Ink.text2))
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Text(When.short(entry.at, app.lang)).font(.system(size: 13)).foregroundStyle(Color(Ink.text3))
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private var second: String {
        let s = entry.isPhoto ? entry.source : entry.reply.text
        return s.split(whereSeparator: \.isNewline).map { String($0).trimmed }.first { !$0.isEmpty } ?? ""
    }
}

// ---------------------------------------------------------------- 车间方言库
struct TransDialectPage: View {
    @Environment(AppModel.self) private var app
    @State private var asked = ""
    @State private var editing: Draft?

    /// 正在改的那条；old 没有 = 新加
    struct Draft: Identifiable {
        let id = UUID()
        var old: DialectWord?
    }

    private var t: Lang { app.lang }

    var body: some View {
        let d = TransDesk.shared
        let words = found(d.dialect.shown)
        VStack(spacing: 0) {
            TransListBar(title: t.t("trans.dialect"), add: { editing = Draft() })
            if d.dialect.words.isEmpty {
                TransEmpty(symbol: "character.book.closed", text: t.t("trans.dialect.empty"))
            } else {
                if d.dialect.words.count > 8 { SearchField(text: $asked, placeholder: t.t("trans.dialect.search")) }
                List(words) { w in
                    Button { editing = Draft(old: w) } label: { row(w) }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(Color(Ink.rule))
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { d.removeWord(w) } label: { Label(t.t("trans.delete"), systemImage: "trash") }
                                .tint(.red)
                        }
                        .accessibilityIdentifier("trans.word")
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.immediately)
            }
        }
        .sheet(item: $editing) { TransWordSheet(old: $0.old) }
    }

    private func found(_ all: [DialectWord]) -> [DialectWord] {
        let q = asked.trimmed.lowercased()
        return q.isEmpty ? all : all.filter { ($0.from + "\n" + $0.to + "\n" + $0.note).lowercased().contains(q) }
    }

    private func row(_ w: DialectWord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(w.from).foregroundStyle(Color(Ink.text))
                Spacer(minLength: 8)
                Text(w.to).foregroundStyle(Color(Ink.text2)).multilineTextAlignment(.trailing)
            }
            .font(.system(size: 17))
            if !w.note.isEmpty { Text(w.note).font(.system(size: 13)).foregroundStyle(Color(Ink.text3)) }
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// 改一条、加一条：三个框
private struct TransWordSheet: View {
    let old: DialectWord?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var from = ""
    @State private var to = ""
    @State private var note = ""
    @FocusState private var first: Bool

    private var t: Lang { app.lang }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(t.t("common.cancel")) { dismiss() }.buttonStyle(PlainTextButtonStyle(color: Ink.text2))
                Spacer()
                BarTitle(text: t.t(old == nil ? "trans.dialect.add" : "trans.dialect.edit"))
                Spacer()
                Button(t.t("common.done")) { TransDesk.shared.saveWord(old, from, to, note); dismiss() }
                    .buttonStyle(PlainTextButtonStyle())
                    .disabled(from.trimmed.isEmpty || to.trimmed.isEmpty)
                    .opacity(from.trimmed.isEmpty || to.trimmed.isEmpty ? 0.4 : 1)
                    .accessibilityIdentifier("trans.word.save")
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            VStack(spacing: 0) {
                field(t.t("trans.dialect.from"), $from, "trans.word.from").focused($first)
                Rectangle().fill(Color(Ink.rule)).frame(height: 0.5)
                field(t.t("trans.dialect.to"), $to, "trans.word.to")
                Rectangle().fill(Color(Ink.rule)).frame(height: 0.5)
                field(t.t("trans.dialect.note"), $note, "trans.word.note")
            }
            .padding(.horizontal, 20)
            Spacer(minLength: 0)
        }
        .background(PaperBackground().ignoresSafeArea())
        .presentationDetents([.height(260), .medium])
        .onAppear {
            from = old?.from ?? ""
            to = old?.to ?? ""
            note = old?.note ?? ""
            if old == nil { first = true }
        }
    }

    private func field(_ hint: String, _ text: Binding<String>, _ id: String) -> some View {
        TextField(hint, text: text)
            .font(.system(size: 17))
            .foregroundStyle(Color(Ink.text))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .frame(minHeight: 52)
            .accessibilityIdentifier(id)
    }
}

// ---------------------------------------------------------------- 共用的两小块
/// 列表页顶上那条：返回、名字、（加一条）
private struct TransListBar: View {
    let title: String
    var add: (() -> Void)?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SmartBar(centerInset: 64) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(Ink.accent)).hit44()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(app.lang.t("bots.back"))
            .accessibilityIdentifier("trans.back")
        } center: {
            BarTitle(text: title)
        } right: {
            if let add {
                Button(action: add) { Image(systemName: "plus") }
                    .buttonStyle(SmartButtonStyle())
                    .accessibilityLabel(app.lang.t("trans.dialect.add"))
                    .accessibilityIdentifier("trans.word.add")
            }
        }
    }
}

private struct TransEmpty: View {
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(Color(Ink.text3))
            Text(text)
                .font(.system(size: 16))
                .foregroundStyle(Color(Ink.text3))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
