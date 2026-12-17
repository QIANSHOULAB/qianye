import Foundation

// 448（Song 12-17「专门向我汇报的不做到便签里面，是另外一个分类」）：哪些便签算汇报。
// 只是现有文件夹上的一个视图：不搬、不改名。app 的首页列表、汇报页、小书童都照这里认。
public enum ReportRule {
    /// 汇报类文件夹。以后加一个只改这一行
    public static let folders = ["进展", "流程周评"]

    /// 这个文件夹里的便签是「只是汇报」
    public static func isReportFolder(_ name: String?) -> Bool {
        guard let n = name?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return folders.contains(n)
    }

    /// 这个文件夹归汇报页管（汇报类 + 项目待办）：里面的便签不进「全部」，小书童不碰
    public static func isHandled(folder: String?) -> Bool {
        isReportFolder(folder) || folder?.trimmingCharacters(in: .whitespacesAndNewlines) == Todo.folder
    }

    /// 这条便签不进「全部」。flagged = 看板信里带了 report: true
    public static func hidden(folder: String?, flagged: Bool) -> Bool { flagged || isHandled(folder: folder) }

    /// 超过几天的汇报折进「更早的」
    public static let recentDays = 7

    public static func isOlder(_ at: Date, now: Date) -> Bool {
        now.timeIntervalSince(at) > Double(recentDays) * 86_400
    }

    /// 页面上每一条写的日期和时间：「12-17 19:44」，手机当地时间
    public static func stamp(_ at: Date, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: at)
    }
}
