import Foundation
import UserNotifications
import YiyeKit

/// 484：点本地通知进来。以前靠「一打开就弹小书童」顺带进去，那个拿掉了，点了哪条就照哪条的 link 走
final class NoticeTap: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticeTap()

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let s = response.notification.request.content.userInfo["link"] as? String, let url = URL(string: s) {
            Task { @MainActor in AppModel.shared.openLink(url) }
        }
        done()
    }
}

/// 158：大管家的话来了、一叶笺在后台醒着（放听力、陪玩开着）：弹一条本地通知。第一次来的时候问一次通知权限
enum ButlerNotice {
    /// 484：link = 点这条通知去哪（yiye://…）；没有就只是打开 ONE，停在他平常的那页
    static func post(title: String, body: String, id: String, link: String? = nil) {
        let c = UNUserNotificationCenter.current()
        c.getNotificationSettings { s in
            if s.authorizationStatus == .notDetermined {
                c.requestAuthorization(options: [.alert, .sound]) { ok, _ in if ok { add(c, title, body, id, link) } }
            } else if s.authorizationStatus == .authorized || s.authorizationStatus == .provisional {
                add(c, title, body, id, link)
            }
        }
    }

    /// 小书童的话：点通知进小书童，翻到那一句
    static func scribe(_ id: String) -> String {
        var u = URLComponents(string: "\(YiyeLink.scheme)://shutong")
        u?.queryItems = [URLQueryItem(name: "id", value: id)]
        return u?.string ?? "\(YiyeLink.scheme)://shutong"
    }

    private static func add(_ c: UNUserNotificationCenter, _ title: String, _ body: String, _ id: String, _ link: String?) {
        let n = UNMutableNotificationContent()
        n.title = title
        n.body = body
        n.sound = .default
        if let link { n.userInfo = ["link": link] }
        c.add(UNNotificationRequest(identifier: id, content: n, trigger: nil))
    }
}
