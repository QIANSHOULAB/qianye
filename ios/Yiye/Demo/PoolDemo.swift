import Foundation
import YiyeKit

/// 463 认知化粪池的截图、界面测试用：一份假书架（照 464 书架底稿摘的）和几串问过的。只在 -YiyeDemo 下用
enum PoolDemo {
    static func shelf(zh: Bool) -> PoolShelf {
        zh ? zhShelf : enShelf
    }

    private static func b(_ id: String, _ title: String, _ state: String = "none", map: String = "no", ch: Int = 0, why: String = "") -> PoolBook {
        PoolBook(id: id, title: title, state: state, why: why, map: map, chapters: ch)
    }

    private static func tl(_ id: String, _ name: String, from: [String], watch: String, walk: String = "", when: String = "", demo: String = "", note: String = "") -> PoolTool {
        PoolTool(id: id, name: name, from: from, watch: watch, walk: walk, when: when, demo: demo, note: note)
    }

    private static let zhShelf = PoolShelf(
        rev: "demo1", folder: #"F:\songchengmin\认知化粪池\书"#,
        cats: [
            PoolCat(id: "power", name: "国家与权力", line: "谁在收钱，凭什么收，为什么收得上来。",
                    books: [b("seeing", "国家的视角", "ok", map: "done", ch: 10), b("dictator", "独裁者手册", "ok", map: "doing"),
                            b("anatomy", "国家解剖学"), b("ethics", "自由的伦理", "bad", why: "这台电脑还读不了 PDF，换 EPUB 最省事"),
                            b("collective", "集体行动的逻辑", "ok", map: "done", ch: 6), b("sovereign", "主权个人"), b("reckoning", "大清算"),
                            b("action", "人的行为"), b("bleed", "血流成河")],
                    tools: [tl("1", "看得清税", from: ["seeing"], watch: "这张表、这个指标、这条流程，是为了让谁在远处看得清？",
                               walk: "先找那个坐在远处、需要一眼看完的人。再看他为了看得清，把一团乱麻的现实削成了哪几个能数的格子。然后去找被削掉的东西，那些写不进表格、只在老手手上的土办法，看是谁在暗中用它们把窟窿补上。最后看格子一旦变成考核，底下的人怎么开始对着格子表演。",
                               when: "公司推新系统、新报表；政府搞统一规划；任何「标准化」让干活的人骂娘的时刻。",
                               demo: "医院要求医生每个病人填满二十项结构化病历。院长的屏幕从此整整齐齐，医生看病人的时间被屏幕吃掉一半，真正的判断写在科室微信群里。整齐是给院长看的，病是在群里治的。"),
                            tl("2", "数关键的那几个人", from: ["dictator"], watch: "这个头儿缺了谁就坐不稳？"),
                            tl("3", "这钱能不能不给", from: ["anatomy", "ethics"], watch: "这笔钱是换来的，还是收来的？"),
                            tl("4", "人多的一方为什么输", from: ["collective"], watch: "明明受害的人多得多，为什么没人出头？",
                               walk: "把好处和成本摊到每个人头上算。小团伙每人能分一大块，值得花钱花时间去争；大群体每人只亏几块钱，出头的人成本自己扛、好处大家分，所以人人等别人上。",
                               when: "合租屋没人去找房东谈；小区公共事务烂着；某个离谱的行业保护政策长命百岁。",
                               demo: "一栋楼三十户都嫌电梯慢。写投诉信要花一晚上，电梯修好了三十户一起快。于是三十户人各自在电梯里叹了三年气。"),
                            tl("5", "暴力的账本", from: ["sovereign", "reckoning"], watch: "眼下的技术让抢和守哪一边变便宜了？"),
                            tl("6", "只看他放弃了什么", from: ["action"], watch: "他为了这个选择，实际扔掉了什么？")]),
            PoolCat(id: "risk", name: "随机性与风险", line: "这是本事还是骰子，乱子来了谁赚谁赔，出主意的人疼不疼。",
                    books: [b("fooled", "随机漫步的傻瓜", "ok", map: "done", ch: 14), b("antifragile", "反脆弱", "ok", map: "done", ch: 25),
                            b("skin", "非对称风险")],
                    tools: [tl("7", "重跑一千遍", from: ["fooled"], watch: "这个结果是本事，还是骰子？"),
                            tl("8", "画损益的形状", from: ["antifragile"], watch: "乱子来的时候，这东西是赚还是赔？"),
                            tl("9", "他错了疼不疼", from: ["skin"], watch: "给你出主意的人，错了要不要自己掏钱？")]),
            PoolCat(id: "motive", name: "人性的隐藏动机", line: "嘴上的理由和真正的理由之间，隔着什么。",
                    books: [b("elephant", "脑中的大象", "ok", map: "doing"), b("presentation", "日常生活中的自我呈现"),
                            b("believer", "狂热分子", "ok", map: "done", ch: 18), b("gene", "自私的基因")],
                    tools: [tl("10", "找那头大象", from: ["elephant"], watch: "这件事花的钱、花的力气，跟它嘴上说的目的对得上吗？"),
                            tl("11", "他在给谁演", from: ["presentation"], watch: "这一幕的观众是谁，后台在哪？"),
                            tl("12", "他在逃离什么", from: ["believer"], watch: "他这么投入，是想要什么，还是想甩掉什么？"),
                            tl("13", "换成基因来记账", from: ["gene"], watch: "这件事对他的基因划不划算？")]),
            PoolCat(id: "defy", name: "不服从的文学", line: "别人递过来的感动、规矩和敬畏，先别接。",
                    books: [b("lightness", "不能承受的生命之轻", "ok", map: "done", ch: 7), b("farm", "动物农场", "ok", map: "done", ch: 10),
                            b("innocents", "傻子出国记"), b("silence", "天堂沉默了半小时"), b("river", "我有平安如江河"),
                            b("geese", "载满鹅的火车"), b("jianghu", "不服从的江湖"), b("lee", "李敖回忆录")],
                    tools: [tl("14", "第二滴眼泪", from: ["lightness"], watch: "让我感动的这一下，是事情本身，还是我在欣赏自己的感动？"),
                            tl("15", "墙上的字被谁改过", from: ["farm"], watch: "今天的规矩，昨天是不是这么写的？"),
                            tl("16", "傻子的眼睛", from: ["innocents"], watch: "人人都说该肃然起敬的东西，用外乡人的眼睛看是什么样？")]),
            PoolCat(id: "body", name: "身体", line: "这具身体是给哪种日子造的。",
                    books: [b("primal", "新进化饮食", "ok", map: "done", ch: 12)],
                    tools: [tl("17", "身体不认匀速", from: ["primal"], watch: "我给身体的信号，是它被造出来时见过的那种吗？",
                               note: "书里不少结论在营养学界有争议，适合当提问的角度，别当医嘱。")]),
            PoolCat(id: "loose", name: "还没归类", books: [b("x1", "黑天鹅", "ok", map: "no")]),
        ],
        fights: [
            PoolFight(a: "4", b: "12", text: "一边说人人都精，所以大群体组织不起来；一边说失意的人成群结队往运动里跳，根本不算账。分界在参与者还想不想要自己这条命：日子过得下去的人算账，受不了自己的人不算。"),
            PoolFight(a: "10", b: "11", text: "一边说真实动机藏在后面，嘴上那套是伪装；一边说后台那张脸也只是换了一批观众的另一场戏。拿前者去骂人虚伪，会被后者驳倒。"),
            PoolFight(a: "8", b: "5", text: "一边信小的、分散的、经得起折腾的东西；一边押一个宏大的方向性预测。用第 5 把的时候记得拿第 7 把审它：书里的预言重跑一千遍，中了多少。"),
        ])

    private static let enShelf = PoolShelf(
        rev: "demo1", folder: #"F:\songchengmin\认知化粪池\书"#,
        cats: [
            PoolCat(id: "power", name: "State & Power", line: "Who collects, by what right, and why it works.",
                    books: [b("seeing", "Seeing Like a State", "ok", map: "done", ch: 10), b("dictator", "The Dictator's Handbook", "ok", map: "doing"),
                            b("anatomy", "Anatomy of the State"), b("ethics", "The Ethics of Liberty", "bad", why: "This PC can't read PDFs yet. EPUB is easiest."),
                            b("collective", "The Logic of Collective Action", "ok", map: "done", ch: 6), b("sovereign", "The Sovereign Individual"),
                            b("action", "Human Action")],
                    tools: [tl("1", "The legibility tax", from: ["seeing"], watch: "Who is this form, this metric, this process making things legible for, from far away?",
                               walk: "Find the person far away who needs it all on one screen. See which countable boxes the mess got trimmed into. Then go find what got trimmed off, the old hands' tricks that never fit a form, and who is quietly using them to patch the holes.",
                               when: "A new system, a new report, a big plan, any \"standardization\" that makes the people doing the work swear.",
                               demo: "Doctors must fill twenty structured fields per patient. The director's dashboard is spotless; the real calls happen in the ward group chat."),
                            tl("2", "Count the few who matter", from: ["dictator"], watch: "Who does the boss fall without?"),
                            tl("3", "Could you say no?", from: ["anatomy", "ethics"], watch: "Was this money traded for, or taken?"),
                            tl("4", "Why the many lose", from: ["collective"], watch: "So many people hurt, so why does nobody step up?"),
                            tl("5", "The ledger of force", from: ["sovereign"], watch: "Does today's tech make grabbing or guarding cheaper?"),
                            tl("6", "Watch what he gave up", from: ["action"], watch: "What did this choice actually throw away?")]),
            PoolCat(id: "risk", name: "Chance & Risk", line: "Skill or dice, who wins in the chaos, and does the adviser bleed.",
                    books: [b("fooled", "Fooled by Randomness", "ok", map: "done", ch: 14), b("antifragile", "Antifragile", "ok", map: "done", ch: 25),
                            b("skin", "Skin in the Game")],
                    tools: [tl("7", "Rerun it a thousand times", from: ["fooled"], watch: "Is this result skill, or dice?"),
                            tl("8", "Draw the payoff", from: ["antifragile"], watch: "When chaos hits, does this gain or lose?"),
                            tl("9", "Does being wrong hurt him?", from: ["skin"], watch: "If the advice is wrong, who pays?")]),
            PoolCat(id: "motive", name: "Hidden Motives", line: "What sits between the stated reason and the real one.",
                    books: [b("elephant", "The Elephant in the Brain", "ok", map: "doing"), b("presentation", "The Presentation of Self"),
                            b("believer", "The True Believer", "ok", map: "done", ch: 18), b("gene", "The Selfish Gene")],
                    tools: [tl("10", "Find the elephant", from: ["elephant"], watch: "Does the money spent match the reason given?"),
                            tl("11", "Who's the audience?", from: ["presentation"], watch: "Who is this scene for, and where's backstage?"),
                            tl("12", "What is he running from?", from: ["believer"], watch: "Is he chasing something, or shaking something off?"),
                            tl("13", "Keep the books in genes", from: ["gene"], watch: "Does this pay off for his genes?")]),
            PoolCat(id: "defy", name: "Books That Don't Obey", line: "Whatever awe, rules or tears you're handed, don't take them yet.",
                    books: [b("lightness", "The Unbearable Lightness of Being", "ok", map: "done", ch: 7), b("farm", "Animal Farm", "ok", map: "done", ch: 10),
                            b("innocents", "The Innocents Abroad")],
                    tools: [tl("14", "The second tear", from: ["lightness"], watch: "Am I moved by the thing, or by myself being moved?"),
                            tl("15", "Who edited the wall?", from: ["farm"], watch: "Did today's rule read the same yesterday?"),
                            tl("16", "The rube's eyes", from: ["innocents"], watch: "What does the sacred thing look like to an outsider?")]),
            PoolCat(id: "body", name: "The Body", line: "What kind of life this body was built for.",
                    books: [b("primal", "The New Evolution Diet", "ok", map: "done", ch: 12)],
                    tools: [tl("17", "The body hates a steady pace", from: ["primal"], watch: "Is the signal I give my body one it was built to expect?",
                               note: "Plenty here is disputed in nutrition science. Use it as a question, not a prescription.")]),
        ],
        fights: [
            PoolFight(a: "4", b: "12", text: "One says everyone does the math, so big groups never organize; the other says the desperate pour into movements without counting. The line: whether people still want the life they have."),
            PoolFight(a: "10", b: "11", text: "One says the real motive hides behind the excuse; the other says backstage is just another show. Call someone a hypocrite with the first and the second will take you apart."),
        ])

    static func log(zh: Bool, now: Date) -> PoolLog {
        var l = PoolLog()
        let iso = { (m: Double) in ISOTime.string(now.addingTimeInterval(-m * 60)) }
        // 最早的一串：答完了，存过
        let a1 = zh ? "老板非要每天交日报，可没人看，他图什么？" : "My boss wants a daily report nobody reads. Why?"
        l.ask(thread: nil, newThread: "t1", rid: "r1", text: a1, cat: "power", book: nil, at: iso(180))
        var d = ButlerDelivery(id: "l1", kind: Pool.ask, title: zh ? "日报是给谁看的" : "Who the report is for",
                               text: zh ? answerZh : answerEn, audio: nil, marks: nil, at: iso(150))
        d.rid = "r1"; d.thread = "t1"; d.state = "done"
        d.cat = "power"; d.sure = 82; d.catwhy = zh ? "卡在谁要在远处看得清" : "It's about who needs to see from far away"
        d.trail = [PoolTrail(book: zh ? "国家的视角" : "Seeing Like a State", chapter: zh ? "第一章 自然与空间" : "1. Nature and Space"),
                   PoolTrail(book: zh ? "国家的视角" : "Seeing Like a State", chapter: zh ? "第九章 薄的简化与实践知识" : "9. Thin Simplifications"),
                   PoolTrail(book: zh ? "独裁者手册" : "The Dictator's Handbook", chapter: zh ? "第一章 政治的规则" : "1. The Rules of Politics")]
        d.miss = []
        l.letter(d)
        l.rate("r1", stars: 4, req: "s1")
        l.tasteAcked("r1", .rate)
        // 467：接着夸了一句，记下了
        l.ask(thread: "t1", newThread: "t1", rid: "r1b", text: zh ? "「整齐是给院长看的」那种说法再多来点" : "More of that 'neat is for the boss' kind of line",
              cat: nil, book: nil, at: iso(140))
        var n = ButlerDelivery(id: "l1b", kind: Pool.ask, text: "", audio: nil, marks: nil, at: iso(139))
        n.rid = "r1b"; n.thread = "t1"; n.state = "noted"; n.kind3 = "like"; n.about = "r1"; n.last = true
        n.note = zh ? "记下了：把一件正经事说成给谁演的戏，这种拆法" : "Noted: calling the serious thing a show for someone"
        l.letter(n)
        // 第二串：在翻
        let a2 = zh ? "币圈那些晒收益的，到底是本事还是运气？" : "The crypto guys posting gains: skill or luck?"
        l.ask(thread: nil, newThread: "t2", rid: "r2", text: a2, cat: "risk", book: "fooled", at: iso(12))
        var r = ButlerDelivery(id: "l2", kind: Pool.ask, text: "", audio: nil, marks: nil, at: iso(5))
        r.rid = "r2"; r.thread = "t2"; r.state = "reading"; r.note = zh ? "在翻《随机漫步的傻瓜》第三章" : "Reading Fooled by Randomness, chapter 3"
        l.letter(r)
        // 第三串：刚问，排着
        let a3 = zh ? "房东突然说要涨三成房租，我该怎么想这件事？" : "My landlord wants 30% more rent. How should I think about it?"
        l.ask(thread: nil, newThread: "t3", rid: "r3", text: a3, cat: nil, book: nil, at: iso(1))
        l.receipt(PoolReply(op: "ask", rid: "r3", thread: "t3", state: "queued", ahead: 1))
        // 第一串点小点：答回来还没看
        if let i = l.threads.firstIndex(where: { $0.id == "t1" }) { l.threads[i].unread = true }
        return l
    }

    /// 467 截图：大脑拿不准（小字带问号）
    static func unsure(_ log: PoolLog) -> PoolLog {
        var l = log
        if let i = l.threads.firstIndex(where: { $0.id == "t1" }) {
            l.threads[i].turns.removeAll { $0.rid == "r1b" }
            if let k = l.threads[i].turns.firstIndex(where: { $0.rid == "r1" }) { l.threads[i].turns[k].sure = 55 }
        }
        return l
    }

    /// 467 截图：改了类别，它顶回来了（两个小按钮露着）
    static func pushed(_ log: PoolLog, zh: Bool) -> PoolLog {
        var l = log
        if let i = l.threads.firstIndex(where: { $0.id == "t1" }) { l.threads[i].turns.removeAll { $0.rid == "r1b" } }   // 截图要看到回答上方那行
        l.recat("r1", to: "motive", req: "q1")
        var d = ButlerDelivery(id: "l1c", kind: Pool.ask, text: "", audio: nil, marks: nil)
        d.rid = "r1"; d.thread = "t1"; d.state = "recat"; d.verdict = "push"; d.cat = "power"
        d.note = zh ? "这问卡在谁要在远处看得清、谁定格子，是权力那类的事；你说的「他图什么」是表层" :
            "This one is about who needs the view from afar and who draws the boxes. Power. 'What's he after' is the surface."
        l.letter(d)
        return l
    }

    private static let answerZh = """
    先别问他图什么，问这份日报是让谁在远处看得清。日报真正的读者多半不是你老板，是他上面那个人，或者他自己将来要拿去汇报的那一页。没人看不等于没用：它存在的那一刻，你老板就能说「我的人每天都在报」。

    再看被日报削掉了什么。你每天真正干的事，卡在哪、靠谁帮了一把、哪件事其实是你临时救的火，这些写不进三行字。日报越整齐，这些越看不见。

    最后看格子变成考核以后会发生什么。日报一旦开始被拿来比较，大家就会对着日报干活：挑好写的事做，把难的拆成看起来每天都有进展的小块。到那一步，日报记录的就不是工作，是表演。

    所以他图的可能就是一件事：在他头上的人问起时，手里有东西。你要算的是这份东西对他值多少，你每天花在上面的十分钟值多少。
    """

    private static let answerEn = """
    Skip "what's he after" and ask who the report makes things legible for, from far away. The real reader is probably not your boss but whoever sits above him, or the slide he'll show later. Unread is not useless: the moment it exists, he can say his people report daily.

    Then look at what got trimmed off. What you actually did, where it stuck, who helped, which fire you quietly put out: none of that fits in three lines. The neater the report, the less of it shows.

    And once the boxes become a score, people start working for the boxes: picking easy-to-write tasks, slicing hard ones into daily-looking progress. At that point the report records a performance, not the work.
    """
}
