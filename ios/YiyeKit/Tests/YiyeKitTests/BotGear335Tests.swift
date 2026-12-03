import XCTest
@testable import YiyeKit

/// 335：聊天页换档位只认 Opus；选的随这句带走
final class BotGear335Tests: XCTestCase {
    func testOnlyOpus() {
        XCTAssertEqual(BotGear.efforts, ["低", "中", "高", "超高", "最高"])
        XCTAssertEqual(BotGear.pick("最高"), "Opus 最高")
        XCTAssertEqual(BotGear.effort(of: "Opus 高"), "高")
        XCTAssertEqual(BotGear.effort(of: "opus 超高"), "超高")
        XCTAssertNil(BotGear.effort(of: "Sonnet 中"))
        XCTAssertNil(BotGear.effort(of: nil))
        XCTAssertNil(BotGear.effort(of: "Opus 乱写"))
    }

    func testSlowOnes() {
        XCTAssertTrue(BotGear.slow("最高") && BotGear.slow("超高"))
        XCTAssertFalse(BotGear.slow("高") || BotGear.slow("低"))
    }

    func testAskCarriesGear() throws {
        let a = BotAsk("chat", id: "b1", gear: "Opus 最高", text: "在吗")
        let j = String(data: try JSONEncoder().encode(a), encoding: .utf8) ?? ""
        XCTAssertTrue(j.contains("\"gear\":\"Opus 最高\""), j)
        var s = ShutongAsk(mode: "chat", notes: [], folders: [], autoFolders: 0)
        s.gear = "Opus 低"
        let k = String(data: try JSONEncoder().encode(s), encoding: .utf8) ?? ""
        XCTAssertTrue(k.contains("\"gear\":\"Opus 低\""), k)
    }
}
