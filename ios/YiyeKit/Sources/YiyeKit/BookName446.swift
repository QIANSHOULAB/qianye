import Foundation

// 446（Song 12-17，书那页六行全是同一个书名）：书名在手机上怎么显示。只改显示，电脑送来的原样存着。
public enum BookName {
    /// 去掉末尾括号里的 ISBN（10 或 13 位数字，ISBN-10 末位可能是 X）和「 : 」前面多的空格：
    /// 「Being You : A New Science of Consciousness (9780571337736)」→「Being You: A New Science of Consciousness」
    public static func clean(_ title: String) -> String {
        var s = title
        if let r = s.range(of: #"\s*[(（]\s*(?:\d{13}|\d{9}[\dXx])\s*[)）]\s*$"#, options: .regularExpression) {
            s.removeSubrange(r)
        }
        s = s.replacingOccurrences(of: #"\s+:\s"#, with: ": ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespaces)
    }
}
