import SwiftUI
import YiyeKit

// 467 认知化粪池里「它自己越变越准」露在外面的几样：回答上方一行小字（归到哪类，点一下改）、它顶回来时的两个小按钮
// （按我的 / 你说得对）、回答底下一排五颗小星、他夸一句后那行「记下了」、书架最底下一行这个月的统计、右上角「…」里的把握档位。
// 全是冷色、一行的小东西，不做卡片。状态在 Store/PoolTasteDesk.swift，规则在 YiyeKit PoolTaste467.swift。

/// 回答上方那行小字。点它弹出五类加「哪类都不沾」，点一个就寄；最上面一行是它当时的理由
struct PoolTagLine: View {
    let turn: PoolTurn
    let tag: PoolTag
    let shelf: PoolShelf?
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        let d = PoolDesk.shared
        let name = PoolTasteText.name(tag.cat, shelf: shelf, t)
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                if let why = tag.why, !why.isEmpty {
                    Section { Text(verbatim: t.f("pool.tag.why", why)) }
                }
                Section(t.t("pool.tag.pick")) {
                    ForEach(PoolTasteText.cats(shelf), id: \.id) { c in
                        Button { d.recat(turn.rid, to: c.id) } label: {
                            if c.id == tag.cat { Label(c.name, systemImage: "checkmark") } else { Text(verbatim: c.name) }
                        }
                    }
                    Button { d.recat(turn.rid, to: "none") } label: {
                        if tag.cat == "none" { Label(t.t("pool.tag.none"), systemImage: "checkmark") } else { Text(t.t("pool.tag.none")) }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(verbatim: t.f("pool.tag", name) + (tag.unsure ? (t.isZh ? "？" : "?") : ""))
                    if tag.waiting {
                        Text(verbatim: "· " + t.t("pool.tag.waiting")).foregroundStyle(PoolInk.text3)
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PoolInk.cool.opacity(tag.unsure || tag.waiting ? 0.5 : 0.85))
                .contentShape(Rectangle())
            }
            .disabled(tag.waiting || tag.push != nil)
            .accessibilityLabel(t.f("pool.tag.a11y", name))
            .accessibilityIdentifier("pool.tag")
            if let push = tag.push {
                Text(verbatim: push)
                    .font(.system(size: 13))
                    .foregroundStyle(PoolInk.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("pool.push")
                HStack(spacing: 8) {
                    Button(t.t("pool.tag.mine")) { d.settle(turn.rid, insist: true) }
                        .buttonStyle(PoolMiniStyle())
                        .accessibilityIdentifier("pool.mine")
                    Button(t.t("pool.tag.yours")) { d.settle(turn.rid, insist: false) }
                        .buttonStyle(PoolMiniStyle())
                        .accessibilityIdentifier("pool.yours")
                }
            } else if let note = tag.note, !note.isEmpty {
                Text(verbatim: note)
                    .font(.system(size: 12))
                    .foregroundStyle(PoolInk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if tag.old {
                Text(t.t("pool.tag.old"))
                    .font(.system(size: 12))
                    .foregroundStyle(PoolInk.text3)
            }
        }
    }
}

/// 一排五颗小星：点了就寄，再点改分
struct PoolStars: View {
    let turn: PoolTurn
    @Environment(AppModel.self) private var app

    var body: some View {
        let n = turn.starsShown
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { i in
                Button { PoolDesk.shared.rate(turn.rid, stars: i) } label: {
                    Image(systemName: i <= n ? "star.fill" : "star")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(i <= n ? PoolInk.cool : PoolInk.text3)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.lang.f("pool.stars", i))
            }
        }
        .padding(.leading, -6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.lang.t("pool.rate"))
        .accessibilityValue(n > 0 ? app.lang.f("pool.stars", n) : "")
        .accessibilityIdentifier("pool.stars")
    }
}

/// 他接着说的话底下那行：「记下了：…」
struct PoolAck: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "arrow.turn.down.right").font(.system(size: 10, weight: .semibold))
            Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13))
        .foregroundStyle(PoolInk.cool.opacity(0.85))
        .accessibilityIdentifier("pool.ack")
    }
}

/// 书架最底下一行：这个月判了几问、你改几回、它顶回去几回、你认了几回
struct PoolStatsLine: View {
    let stats: PoolStats
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        let s = stats
        Text(verbatim: s.fixed == 0 ? t.f("pool.stats.clean", s.judged) : t.f("pool.stats", s.judged, s.fixed, s.pushed, s.pushedKept))
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(PoolInk.text3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .accessibilityIdentifier("pool.stats")
    }
}

/// 右上角「…」：小字的把握档位（松 / 中 / 严），这一页自己的设置
struct PoolGradeMenu: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let t = app.lang
        let d = PoolDesk.shared
        let now = d.grade
        Menu {
            Section(t.t("pool.grade.title")) {
                ForEach(PoolGrade.allCases, id: \.rawValue) { g in
                    Button { d.setGrade(g) } label: {
                        let name = t.t(g == .loose ? "pool.grade.loose" : (g == .mid ? "pool.grade.mid" : "pool.grade.strict"))
                        if g.rawValue == now { Label(name, systemImage: "checkmark") } else { Text(name) }
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(PoolInk.text2)
                .frame(width: 36, height: 36)
                .background(Circle().fill(PoolInk.card))
        }
        .accessibilityLabel(t.t("pool.more"))
        .accessibilityIdentifier("pool.more")
    }
}

struct PoolMiniStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(PoolInk.cool)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().stroke(PoolInk.cool.opacity(configuration.isPressed ? 0.7 : 0.35), lineWidth: 1))
    }
}

@MainActor
enum PoolTasteText {
    /// 能挑的五类（「还没归类」那层放的是书，不收问题）
    static func cats(_ shelf: PoolShelf?) -> [PoolCat] { (shelf?.cats ?? []).filter { !$0.isLoose } }

    static func name(_ cat: String, shelf: PoolShelf?, _ t: Lang) -> String {
        cat == "none" ? t.t("pool.tag.none") : (shelf?.cat(cat)?.name ?? cat)
    }
}
