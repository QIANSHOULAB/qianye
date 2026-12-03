import Foundation

/// 335：聊天页上换档位。只列 Opus（低 → 最高），选的随每句话带给大管家（写成「Opus 最高」），不改合伙人人设里的档位。
public enum BotGear {
    public static let efforts = ["低", "中", "高", "超高", "最高"]
    /// 什么都没选、也不知道它自己是几档时
    public static let fallback = "Opus 高"

    public static func pick(_ effort: String) -> String { "Opus \(effort)" }

    /// 「Opus 最高」→「最高」；不是 Opus 的（老合伙人是 Sonnet 中）→ nil
    public static func effort(of gear: String?) -> String? {
        let s = (gear ?? "").trimmingCharacters(in: .whitespaces)
        guard s.lowercased().hasPrefix("opus") else { return nil }
        let e = s.dropFirst(4).trimmingCharacters(in: .whitespaces)
        return efforts.contains(e) ? e : nil
    }

    /// 超高、最高回得慢、费额度：菜单上提示一句
    public static func slow(_ effort: String) -> Bool { effort == "超高" || effort == "最高" }
}
