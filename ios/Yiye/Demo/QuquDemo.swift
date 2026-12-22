import Foundation
import YiyeKit

/// 503 斗蛐蛐的截图用：两份编的牌面（刚上场、打了三个月）。数字全是编的，只在 -YiyeDemo 下用
enum QuquDemo {
    private static func day(_ offset: Int) -> String {
        String(ISOTime.string(Date().addingTimeInterval(Double(offset) * 86400)).prefix(10))
    }

    private static let cast: [(id: String, name: String, short: String, kind: String, line: String, weak: String)] = [
        ("dictator", "独裁者手册", "独", "book", "国家不会做决定，做决定的是一个想保住椅子的人。", "把人人都当成会算账的。真信一套东西的人、被手下哄着的人，它看不见。"),
        ("megapolitics", "主权个人三部曲", "主", "book", "先看动手划不划算，再看谁付得起这笔钱。", "方向常对，日子常错。"),
        ("elephant", "脑中的大象", "象", "book", "嘴上那句是说给别人听的，真原因他自己都不一定知道。", "谁都怀疑，有时候人家真没藏着。"),
        ("mises", "人的行为", "人", "book", "别听他要什么，看他为它放弃了什么。", "算得清代价，算不清人会赌气。"),
        ("believer", "狂热分子", "狂", "book", "有些人不算账，他们在逃离自己。", "把演戏当真信，喊得最凶的不少在领工资。"),
        ("song", "你", "你", "you", "哪本好使用哪本，再加上你自己喂的卡。", ""),
        ("word", "场面话", "场", "control", "他怎么说，就会怎么做。", "发言人说的，常常连发言人都不信。"),
        ("naked", "裸眼", "裸", "control", "不戴任何眼镜，看见什么说什么。", ""),
        ("still", "永远押现状", "照", "control", "明天跟今天一样。", "天真塌下来那回，赔个精光。"),
    ]

    private static func duel(_ a: Int, _ b: Int, _ tie: Int = 0) -> QuquDuel {
        QuquDuel(a: QuquSide(name: "看好处的", win: a), b: QuquSide(name: "信大词的", win: b), tie: tie)
    }

    /// 刚上场：题押下去了，一道没判，只赔了买卖差价（照 502 开场那天的样子编的，题目那么长也是照它）
    static func fresh() -> QuquBoard {
        let players = cast.map { QuquPlayer(id: $0.id, name: $0.name, short: $0.short, kind: $0.kind, line: $0.line, weak: $0.weak.isEmpty ? nil : $0.weak, chips: $0.id == "word" ? 997 : 996) }
        let vs = ["dictator": 8, "megapolitics": 11, "elephant": 7, "mises": 7, "believer": 5, "song": 6, "word": 7, "naked": 8, "still": 10]
        let bets = cast.map { bet($0.id, vs[$0.id] ?? 10, "两边都说过完年再谈，几天里谁也不想先低头。", 0, price: 12) }
        let qs = [QuquQuestion(id: "iran-mar", title: "新加坡时间2月1号下午1点前，美国会不会正式宣布结束或暂停对伊朗的海上封锁？", how: "白宫、五角大楼或总统本人公开说停了才算，只放几条船过去不算。", topic: "美伊", due: day(9), price: 12,
                               path: path([19, 22, 16, 14, 12, 12], from: -30),
                               table: [QuquSeat(who: "两头传话的中间人、卡塔尔首相等", says: "双方都有诚意，日期还没定下来，等过完年", wants: "桌子别散，散了就没人来找他", hurts: "油轮绕路", will: "接着传话")], bets: bets),
                  QuquQuestion(id: "ua-jun", title: "新加坡时间4月1号清晨前，俄罗斯和乌克兰会不会开始全面停火，并连续守住至少10天？", topic: "俄乌", due: day(125), price: 15, bets: bets)]
        return QuquBoard(rev: "d0", at: ISOTime.string(Date()), open: qs.count, duel: duel(0, 0), players: players, questions: qs, cards: cards(fresh: true))
    }

    /// 打了三个月
    static func months() -> QuquBoard {
        //                     现在   落袋   注   跟裸眼   跟盘口
        let score: [String: (Int, Int, Int, String, String)] = [
            "dictator": (1140, 1085, 48, "up", "up"), "song": (1080, 1062, 48, "up", "even"), "elephant": (1045, 1060, 47, "even", "even"),
            "naked": (1010, 1004, 48, "even", "even"), "mises": (960, 978, 46, "down", "even"), "believer": (930, 955, 41, "down", "down"),
            "megapolitics": (870, 902, 48, "down", "down"), "word": (810, 846, 48, "down", "down"), "still": (690, 742, 48, "down", "down"),
        ]
        var players = cast.map { c -> QuquPlayer in
            let s = score[c.id] ?? (1000, 1000, 0, "early", "early")
            return QuquPlayer(id: c.id, name: c.name, short: c.short, kind: c.kind, line: c.line, weak: c.weak.isEmpty ? nil : c.weak,
                              chips: s.0, sure: s.1, n: s.2, eye: s.3, house: s.4, checked: c.id == "dictator")
        }
        players.sort { $0.chips > $1.chips }
        if let i = players.firstIndex(where: { $0.id == "dictator" }) {
            players[i].best = "委内瑞拉年底前换人？盘口说 41，它说 12：发得出饷就倒不了。"
            players[i].worst = "以色列提前大选？它押头儿不敢，头儿偏偏敢了。"
        }
        if let i = players.firstIndex(where: { $0.id == "megapolitics" }) {
            players[i].best = "红海商船改道再拖三个月？便宜的飞机耗得起贵的船。"
            players[i].worst = "北约今年有人退出？又说早了。"
            players[i].past = QuquPast(total: 12, dir: 7, time: 2, void: 2, items: [
                QuquPastItem(say: "九十年代会来一场大萧条", year: "1991", due: "2000", dir: "no", time: "no", note: "来的是互联网和十年牛市。"),
                QuquPastItem(say: "苏联会散", year: "1987", due: "2000", dir: "yes", time: "yes", note: "四年后就散了。"),
                QuquPastItem(say: "钱会变成电脑里的一串密码，谁也没收不了", year: "1997", due: "2025", dir: "yes", time: "half", note: "比特币 2009 年来的，没收不了只对了一半。"),
                QuquPastItem(say: "民族国家会像教会一样退场", year: "1997", due: "", dir: "void", time: "void", note: "没给日子，判不了。"),
            ])
        }
        let qs = [bibi, iran, ukraine, france, shutdown, talks]
        return QuquBoard(rev: "d90", at: ISOTime.string(Date()), settled: 48, open: 4, next: day(5), duel: duel(31, 17, 2),
                         players: players, questions: qs, cards: cards(fresh: false))
    }

    static func log() -> QuquLog {
        var l = QuquLog()
        l.moves.base = ["dictator": 1, "song": 0, "elephant": 2, "naked": 3, "mises": 4, "believer": 5, "megapolitics": 6, "word": 7, "still": 8]
        l.say("封锁不会一刀切解除，会先给几条船开口子，两边都说自己赢了", rid: "s1", qid: "iran-mar", card: nil, at: ISOTime.string(Date()))
        l.receipt("s1")
        l.letter(QuquLetter(id: "l1", rid: "s1", state: "done", note: "记成你亲手押的：36 → 30。只开口子不算「解除」，判卷的只认文书。", at: ISOTime.string(Date())))
        return l
    }

    // ---------------------------------------------------------------- 题
    private static func path(_ vs: [Int], from: Int) -> [QuquPoint] {
        vs.enumerated().map { QuquPoint(d: day(from + $0.offset * (-from) / max(1, vs.count - 1)), v: $0.element) }
    }

    private static func bet(_ p: String, _ v: Int, _ why: String, _ at: Int = -46, price: Int, by: String? = nil, cards: [QuquPush] = []) -> QuquBet {
        QuquBet(p: p, v: v, why: why, at: day(at), price: price, by: by, cards: cards)
    }

    /// 挤成一坨的那道
    private static let iran = QuquQuestion(
        id: "iran-mar", title: "美国解除对伊朗的封锁？", how: "白宫或财政部发文写明解除，才算；口头说松一松不算。", topic: "美伊", pair: "ua-jun", due: day(34), price: 64,
        path: path([41, 44, 43, 50, 56, 61, 58, 66, 71, 67, 62, 64], from: -46),
        table: [
            QuquSeat(who: "特朗普", says: "不用签协议了，要的是彻底了结", wants: "油价别再烫手，收场得像赢", hurts: "加油站的价钱，中期选举前每涨一毛都算他头上。", will: "先放几条船过去，开发布会说这是他逼出来的。"),
            QuquSeat(who: "伊朗当家的", says: "封锁是侵略，我们有权反击", wants: "熬到美国人先烦", hurts: "卫队的饷还发得出，疼的是老百姓，老百姓说了不算。", will: "嘴上越来越凶，手上越来越慢。"),
            QuquSeat(who: "以色列看守总理", says: "没催着打", wants: "仗还在，椅子就还热着", hurts: "官司排着队等他下台。", will: "哪天快谈成了，哪天边境就出事。"),
        ],
        bets: [
            bet("song", 30, "封锁不会一刀切解除，会先给几条船开口子，两边都说自己赢了。", -1, price: 64, by: "song", cards: [QuquPush(id: "face-tax", push: -8), QuquPush(id: "big-words", push: -4)]),
            bet("song", 36, "两边都撑得难受，但面子还没标好价。", price: 41, cards: [QuquPush(id: "face-tax", push: -8)]),
            bet("dictator", 28, "卫队的饷还发得出，疼的人说了不算。", price: 41),
            bet("megapolitics", 26, "没人肯掏钱给这份停火当保人，签了也是中场休息。", price: 41),
            bet("elephant", 33, "他说要彻底了结，是说给选民听的。真急的人不开发布会。", price: 41),
            bet("mises", 35, "看他放弃了什么：到今天一条船都没撤。", price: 41),
            bet("believer", 22, "让步等于承认死掉的人白死了。", price: 41),
            bet("word", 74, "两边都公开说想谈，时间表也给了。", price: 41),
            bet("naked", 38, "谈判在推进，但一个月内走完全部手续偏紧。", price: 41),
            bet("still", 10, "明天跟今天一样。", price: 41),
        ])

    /// 分得很开的那道
    private static let bibi = QuquQuestion(
        id: "bibi", title: "内塔尼亚胡这周末还是总理？", how: "到期那天他还坐着就算，看守的也算。", topic: "以色列", due: day(3), price: 70,
        path: path([55, 58, 52, 49, 57, 63, 66, 72, 70], from: -46),
        table: [QuquSeat(who: "内塔尼亚胡", says: "国家打仗的时候不能换司机", wants: "坐在椅子上，官司就进不了门", hurts: "两个小党一走，他就没了多数。", will: "拖到最后一天，再给小党加钱。"),
                QuquSeat(who: "宗教小党", says: "为了犹太人的传统", wants: "学生不用当兵，学校照样领钱")],
        bets: [bet("dictator", 88, "四样倒台的灯一样没亮。", price: 55), bet("song", 81, "椅子就是他的律师。", price: 55, cards: [QuquPush(id: "election-clock", push: 5)]),
               bet("elephant", 71, "说是为国家，不肯下台的理由是法院。", price: 55), bet("mises", 58, "小党要价一天比一天高。", price: 55),
               bet("megapolitics", 44, "靠借来的钱养着的联盟，散得快。", price: 55), bet("believer", 32, "真信的那批人已经不听他的了。", price: 55),
               bet("word", 18, "反对党、最高法院都公开说他该走了。", price: 55), bet("naked", 64, "短期内换人需要好几步。", price: 55), bet("still", 97, "明天跟今天一样。", price: 55)])

    private static let ukraine = QuquQuestion(
        id: "ua-jun", title: "俄乌停火？", topic: "俄乌", due: day(125), price: 31, stale: true, path: path([26, 28, 35, 33, 30, 31], from: -30),
        bets: [bet("dictator", 18, "打输会丢椅子，两边都不敢先停。", price: 26), bet("song", 24, "没有保人。", price: 26), bet("elephant", 12, "", price: 26),
               bet("mises", 33, "", price: 26), bet("megapolitics", 16, "", price: 26), bet("believer", 9, "", price: 26), bet("word", 55, "", price: 26), bet("naked", 27, "", price: 26), bet("still", 10, "", price: 26)])

    private static let france = QuquQuestion(
        id: "fr27", title: "勒庞那一派第一轮拿到三成五以上？", topic: "法国", due: day(140), price: 47, path: path([45, 46, 47], from: -20),
        bets: [bet("dictator", 52, "", price: 45), bet("song", 61, "", price: 45), bet("elephant", 58, "", price: 45), bet("mises", 49, "", price: 45),
               bet("megapolitics", 66, "", price: 45), bet("believer", 70, "", price: 45), bet("word", 31, "", price: 45), bet("naked", 46, "", price: 45), bet("still", 90, "", price: 45)])

    /// 判完的
    private static let shutdown = QuquQuestion(
        id: "shutdown", title: "美国政府关门？", how: "到期那天联邦机构有停摆就算。", topic: "美国", due: day(-4), price: 12, path: path([38, 44, 52, 40, 29, 21, 12], from: -40),
        table: [QuquSeat(who: "两党的头儿", says: "为了美国人民，绝不让步", wants: "让对面背这口锅")],
        bets: [bet("dictator", 15, "关门疼的是选民，十二月没人想背。", price: 38), bet("song", 20, "喊得越响，签得越晚，但会签。", price: 38), bet("elephant", 22, "", price: 38),
               bet("mises", 30, "", price: 38), bet("megapolitics", 55, "欠债的迟早关门。", price: 38), bet("believer", 48, "", price: 38),
               bet("word", 72, "两边都说绝不让步。", price: 38), bet("naked", 35, "", price: 38), bet("still", 10, "", price: 38)],
        state: "no", done: day(-4), note: "圣诞节前最后一天签的。绝不让步的那帮人，让步让得比谁都快，因为机票订好了。")

    private static let talks = QuquQuestion(
        id: "tariff", title: "中美签新的关税协议？", topic: "中美", due: day(-9), price: 81, path: path([60, 72, 81], from: -30),
        bets: [bet("dictator", 74, "", price: 60), bet("song", 70, "", price: 60), bet("word", 85, "", price: 60), bet("believer", 40, "", price: 60), bet("still", 10, "", price: 60)],
        state: "yes", done: day(-9), note: "签了，两边各自发了一份不一样的新闻稿。")

    // ---------------------------------------------------------------- 卡
    private static func cards(fresh: Bool) -> [QuquCard] {
        let all = [
            QuquCard(id: "election-clock", name: "选举钟", say: "代价大的动作排在选举后，甜头排在选举前。", when: "期限前后有选举的题", push: "选举前「会动手」往下推，选举后头几个月往上推", wrong: "代价大的动作偏偏在投票前三个月里做了", from: "10-28", used: 14, net: 62, state: "up"),
            QuquCard(id: "face-tax", name: "面子税", say: "该停的仗会停，但要多拖一截，拖的那截是面子。", when: "两边都撑得难受的仗、封锁、罢工、谈判，问哪天前收场", push: "近的日子往「还没停」推，远的日子往「停了」推", wrong: "两边一松口，三十天里就签了", from: "10-28", used: 11, net: 41, state: "up"),
            QuquCard(id: "empty-tin", name: "空罐子", say: "害怕某种人的票，在那种人最少的地方投得最响。", when: "哪个地方会倒向反移民的党", push: "移民少、日子往下走的地方，往上推", wrong: "移民多、经济好的地方反而涨得更凶", from: "10-29", used: 6, net: -18, state: "down"),
            QuquCard(id: "party", name: "押党不押人", say: "押一个党能赢，别押它的某一个人。", when: "问的是某个人当选、上台", push: "这个人往下推", wrong: "只看推得准不准", from: "10-29", on: false, used: 3, net: -5, state: "down"),
            QuquCard(id: "big-words", name: "大词不算数", say: "拿人民、祖国当理由的，去看他那圈人得了什么。", when: "官方给的理由很高尚，跟好处又对不上", push: "往「照好处走」的那一头推", wrong: "看好处的长期赢不了信大词的", from: "12-22", used: 2, state: "wait"),
        ]
        guard fresh else { return all }
        return all.map { c in var c = c; c.used = 0; c.net = nil; c.state = "wait"; c.on = true; return c }
    }
}
