import XCTest
@testable import YiyeKit

/// 442：听力只剩新闻、书；便签里的「陪聊」文件夹只清大管家送的那一条
final class Cleanup442Tests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID(), d = UUID()

    func testOnlyTheButlersNoteIsTrashedAndTheFolderGoes() {
        let p = PeiliaoCleanup.plan(items: [
            .init(id: a, folder: "陪聊", fromButler: true, trashed: false),     // 训练手册
            .init(id: b, folder: "资料", fromButler: true, trashed: false),     // 别的文件夹：不碰
            .init(id: c, folder: nil, fromButler: false, trashed: false),
        ], folderExists: true)
        XCTAssertEqual(p.trash, [a])
        XCTAssertTrue(p.dropFolder)
    }

    func testHisOwnNoteInTheFolderIsNeverTouchedAndKeepsTheFolder() {
        let p = PeiliaoCleanup.plan(items: [
            .init(id: a, folder: "陪聊", fromButler: true, trashed: false),
            .init(id: b, folder: "陪聊", fromButler: false, trashed: false),    // 他自己写的
        ], folderExists: true)
        XCTAssertEqual(p.trash, [a])
        XCTAssertFalse(p.dropFolder)
    }

    func testAlreadyTrashedOrNoFolderDoesNothing() {
        let t = PeiliaoCleanup.plan(items: [.init(id: a, folder: "陪聊", fromButler: true, trashed: true)], folderExists: true)
        XCTAssertEqual(t.trash, [])
        XCTAssertTrue(t.dropFolder)                                            // 只剩废纸篓里的：文件夹拿掉
        let n = PeiliaoCleanup.plan(items: [.init(id: a, folder: "陪聊", fromButler: true, trashed: false)], folderExists: false)
        XCTAssertEqual(n, PeiliaoCleanup.Plan(trash: [], dropFolder: false))
    }

    func testFolderNameWithSpaces() {
        let p = PeiliaoCleanup.plan(items: [.init(id: d, folder: " 陪聊 ", fromButler: true, trashed: false)], folderExists: true)
        XCTAssertEqual(p.trash, [d])
    }

    // ---------------------------------------------------------------- 听力只剩两类
    func testListenHasNewsAndBooksOnly() {
        XCTAssertEqual(ListenCategory.all.map(\.id), ["news", "book"])
        XCTAssertNil(ListenCategory.named("chat"))                              // 老手机存着的「陪聊」：当没有
        XCTAssertEqual(ListenCategory.of(bookTag: ""), .news)
        XCTAssertEqual(ListenCategory.of(bookTag: "{\"id\":\"b1\"}"), .book)
    }

    func testOpeningFallsBackWhenSavedChatIsGone() {
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "chat", counts: ["news": 3]), .news)
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "chat", counts: [:]), .news)
        XCTAssertEqual(ListenCategories.opening(start: nil, saved: "chat", counts: ["book": 2]), .book)
    }
}
