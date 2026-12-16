import XCTest
@testable import YiyeKit

// 432：听力第三类「陪聊」：大管家送来时放在「陪聊」文件夹；书的标比文件夹优先；别的照旧是新闻
final class ListenCategory432Tests: XCTestCase {
    func testChatByFolder() {
        XCTAssertEqual(ListenCategory.of(bookTag: "", folder: "陪聊"), .chat)
        XCTAssertEqual(ListenCategory.of(bookTag: "", folder: " 陪聊 "), .chat)
        XCTAssertEqual(ListenCategory.of(bookTag: "", folder: "英语"), .news)              // 每天的简讯
        XCTAssertEqual(ListenCategory.of(bookTag: "", folder: nil), .news)
        XCTAssertEqual(ListenCategory.of(bookTag: "{\"id\":\"b1\"}", folder: "陪聊"), .book)   // 书的标优先
        XCTAssertEqual(ListenCategory.of(bookTag: ""), .news)                               // 老的写法不变
        XCTAssertEqual(ListenCategory.chatFolder, "陪聊")
    }

    func testThreeTabsInOrder() {
        XCTAssertEqual(ListenCategory.all.map(\.id), ["news", "book", "chat"])
        XCTAssertEqual(ListenCategory.named("chat"), .chat)
        XCTAssertEqual(ListenCategory.chat.titleKey, "listen.cat.chat")
    }

    func testOpeningRemembersChat() {
        // 上次停在陪聊、陪聊里还有东西：回到陪聊
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "chat", counts: ["news": 3, "chat": 1]), .chat)
        // 陪聊空了：去第一个有东西的类
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "chat", counts: ["news": 3]), .news)
        // 只有陪聊有东西：停在陪聊
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: nil, counts: ["chat": 2]), .chat)
        // 每类各记一条
        var m = ListenCategories.remember("n1", in: .news, into: [:])
        m = ListenCategories.remember("c1", in: .chat, into: m)
        XCTAssertEqual(m, ["news": "n1", "chat": "c1"])
    }

    func testChatAndNewsDoNotMix() {
        let items: [(id: String, book: String, folder: String?)] = [
            ("n1", "", "英语"), ("c1", "", "陪聊"), ("b1", "{\"id\":\"b\"}", "书"), ("n2", "", nil), ("c2", "", "陪聊")]
        let of = { (x: (id: String, book: String, folder: String?)) in ListenCategory.of(bookTag: x.book, folder: x.folder) }
        XCTAssertEqual(items.filter { of($0) == .news }.map(\.id), ["n1", "n2"])
        XCTAssertEqual(items.filter { of($0) == .chat }.map(\.id), ["c1", "c2"])
        XCTAssertEqual(items.filter { of($0) == .book }.map(\.id), ["b1"])
    }
}
