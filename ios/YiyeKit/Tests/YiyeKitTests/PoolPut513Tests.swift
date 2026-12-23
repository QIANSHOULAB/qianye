import CryptoKit
import Foundation
import XCTest
@testable import YiyeKit

/// 513 认知化粪池传书：信的字段一个不差；三片一片一片走、重复的回执不多走；丢了重来；没回执 2 分钟再寄；信箱里同时最多一封；
/// 掌机、老大管家；PDF 多寄一封字；杀掉重开接着；切片拼回来还是原样
final class PoolPut513Tests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ id: String = "r1", _ name: String = "a.epub", parts: Int = 3) -> PoolPutItem {
        var x = PoolPutItem(id: id, name: name, file: "f")
        x.prepared(size: parts * PoolPut.partBytes, sha: "ab")
        return x
    }

    private func reply(_ json: String) throws -> PoolReply { try JSONDecoder().decode(PoolReply.self, from: Data(json.utf8)) }
    private func part(_ n: Int, _ state: String) throws -> PoolReply {
        try reply(#"{"do":"put","rid":"r1","part":\#(n),"state":"\#(state)"}"#)
    }

    private func wire(_ e: MailEnvelope) throws -> (data: [String: Any], files: [String: Any]?) {
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: try e.encoded()) as? [String: Any])
        return (try XCTUnwrap(all["data"] as? [String: Any]), all["files"] as? [String: Any])
    }

    func testLetters() throws {
        var x = item()
        x.book = "seeing"
        let env = MailEnvelope.poolPut(.part(id: "m1", x, at: "t", app: "v"), files: ["book": Data([1, 2])])
        let (d, f) = try wire(env)
        XCTAssertEqual(d["ask"] as? String, "pool")
        XCTAssertEqual(d["do"] as? String, "put")
        XCTAssertEqual(d["rid"] as? String, "r1")
        XCTAssertEqual(d["name"] as? String, "a.epub")
        XCTAssertEqual(d["size"] as? Int, 3 * PoolPut.partBytes)
        XCTAssertEqual(d["sha"] as? String, "ab")
        XCTAssertEqual(d["part"] as? Int, 1)
        XCTAssertEqual(d["parts"] as? Int, 3)
        XCTAssertEqual(d["book"] as? String, "seeing")
        XCTAssertNil(d["text"])
        XCTAssertNil(d["drop"])
        XCTAssertEqual(f?["book"] as? String, Data([1, 2]).base64EncodedString())
        XCTAssertEqual(try MailEnvelope.decode(env.encoded()), env)

        let w = try wire(.poolPut(.words(id: "m2", x, at: "t", app: "v"))).data
        XCTAssertEqual(w["text"] as? Bool, true)
        XCTAssertEqual(w["sha"] as? String, "ab")
        XCTAssertNil(w["part"])
        let dr = try wire(.poolPut(.drop(id: "m3", rid: "r1", at: "t", app: "v"))).data
        XCTAssertEqual(dr["drop"] as? Bool, true)
        XCTAssertNil(dr["sha"])
    }

    func testThreeParts() throws {
        var x = item()
        XCTAssertFalse(x.moving)
        for n in 1...2 {
            x.sending(at: now)
            XCTAssertTrue(x.moving)
            XCTAssertFalse(x.receipt(try part(n, "part")))
            XCTAssertFalse(x.receipt(try part(n, "part")))      // 同一张回执来两回
            XCTAssertEqual(x.next, n + 1)
        }
        XCTAssertEqual(x.progress, 2.0 / 3, accuracy: 0.001)
        x.sending(at: now)
        XCTAssertTrue(x.receipt(try part(3, "saved")))
        XCTAssertEqual(x.phase, .done)
        XCTAssertFalse(x.receipt(try part(3, "saved")))
    }

    func testRestartAndBad() throws {
        var x = item()
        x.next = 3
        x.receipt(try part(3, "restart"))
        XCTAssertEqual(x.next, 1)
        XCTAssertNil(x.sentAt)
        x.receipt(try reply(#"{"do":"put","rid":"r1","part":1,"state":"bad","why":"不认这种文件"}"#))
        XCTAssertEqual(x.phase, .bad)
        XCTAssertEqual(x.why, "不认这种文件")
        XCTAssertNil(PoolPutItem.pick([x], now: now, deskOn: true))
    }

    func testOneLetterAtATime() throws {
        var a = item("r1"), b = item("r2")
        XCTAssertNil(PoolPutItem.pick([a, b], now: now, deskOn: false))
        XCTAssertEqual(PoolPutItem.pick([a, b], now: now, deskOn: true)?.id, "r1")
        a.sending(at: now)
        XCTAssertNil(PoolPutItem.pick([a, b], now: now.addingTimeInterval(119), deskOn: true))
        XCTAssertEqual(PoolPutItem.pick([a, b], now: now.addingTimeInterval(121), deskOn: true)?.id, "r2")     // 头一本没动静，别堵着后面的
        b.sending(at: now.addingTimeInterval(121))
        XCTAssertEqual(PoolPutItem.pick([a, b], now: now.addingTimeInterval(300), deskOn: true)?.id, "r1")
        XCTAssertEqual(a.next, 1)
    }

    func testOldButlerAndHandheld() throws {
        var x = item()
        x.sending(at: now)
        x.sending(at: now)
        XCTAssertFalse(x.old)
        x.sending(at: now)
        XCTAssertTrue(x.old)
        x.receipt(try part(1, "part"))
        XCTAssertFalse(x.old)

        x.sending(at: now)
        x.refused(deskOnly: true)
        XCTAssertFalse(x.old)
        XCTAssertNil(PoolPutItem.pick([x], now: now, deskOn: true))
        x.deskCame()
        XCTAssertEqual(PoolPutItem.pick([x], now: now, deskOn: true)?.next, 2)
        x.refused(deskOnly: false)
        XCTAssertTrue(x.old)
        x.sending(at: now)
        x.notSent()
        XCTAssertNil(x.sentAt)
    }

    func testPDFSendsItsWords() throws {
        var x = item("r1", "B.PDF", parts: 1)
        x.sending(at: now)
        XCTAssertTrue(x.receipt(try part(1, "dup")))
        XCTAssertEqual(x.phase, .words)
        XCTAssertTrue(x.landed)
        XCTAssertNil(PoolPutItem.pick([x], now: now, deskOn: true))
        x.wordsReady = true
        XCTAssertNotNil(PoolPutItem.pick([x], now: now, deskOn: true))
        XCTAssertFalse(x.receipt(try reply(#"{"do":"put","rid":"r1","text":true,"state":"saved"}"#)))
        XCTAssertEqual(x.phase, .done)
        XCTAssertTrue(PoolPut.worthSending(pages: [String(repeating: "字", count: 300)]))
        XCTAssertFalse(PoolPut.worthSending(pages: Array(repeating: " 12 ", count: 400)))
    }

    func testGoesOnAfterARelaunch() throws {
        var x = item()
        x.sending(at: now)
        x.receipt(try part(1, "part"))
        x.sending(at: now)
        let back = try JSONDecoder().decode([PoolPutItem].self, from: JSONEncoder().encode([x]))
        XCTAssertEqual(PoolPutItem.pick(back, now: now.addingTimeInterval(130), deskOn: true)?.next, 2)
    }

    func testSlices() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: u) }
        let all = Data((0..<2500).map { UInt8($0 % 251) })
        try all.write(to: u)
        let got = try (1...3).map { try PoolPut.slice(u, part: $0, bytes: 1000) }
        XCTAssertEqual(got.map(\.count), [1000, 1000, 500])
        XCTAssertEqual(got.reduce(Data(), +), all)
        XCTAssertEqual(try PoolPut.sha(of: u), SHA256.hash(data: all).map { String(format: "%02x", $0) }.joined())
        XCTAssertEqual(PoolPut.parts(of: 1), 1)
        XCTAssertEqual(PoolPut.parts(of: PoolPut.partBytes), 1)
        XCTAssertEqual(PoolPut.parts(of: PoolPut.partBytes + 1), 2)
        // 一片加密、装信封以后，备用信箱也装得下
        XCTAssertLessThan(PoolPut.partBytes * 4 / 3 + 4096, FbChunk.maxRaw)
    }
}
