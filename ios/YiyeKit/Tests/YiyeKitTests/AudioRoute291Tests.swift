import Foundation
import XCTest

/// 291：每处 .playAndRecord 都走 AudioRoute（带蓝牙三件套 + defaultToSpeaker），没有一处强行外放
final class AudioRoute291Tests: XCTestCase {
    private func read(_ rel: String) throws -> String {
        let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: ios.appendingPathComponent(rel), encoding: .utf8)
    }

    func testAudioRouteHasAllOptions() throws {
        let s = try read("Yiye/Store/AudioRoute.swift")
        for k in [".defaultToSpeaker", ".allowBluetoothHFP", ".allowBluetoothA2DP", ".bluetoothHighQualityRecording"] {
            XCTAssertTrue(s.contains(k), k)
        }
    }

    func testEveryPlayAndRecordUsesAudioRoute() throws {
        for f in ["Yiye/Store/Voice.swift", "Yiye/Store/Shutong.swift", "Yiye/Store/Companion.swift"] {
            for line in try read(f).split(separator: "\n") where line.contains("setCategory(.playAndRecord") {
                XCTAssertTrue(line.contains("AudioRoute.options"), "\(f): \(line)")
            }
        }
    }

    func testNoForcedSpeaker() throws {
        for f in ["Voice", "Shutong", "Companion", "ShutongTalk", "AudioRoute"] {
            let s = try read("Yiye/Store/\(f).swift")
            let code = s.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("///") }.joined()
            XCTAssertFalse(code.contains("overrideOutputAudioPort"), f)
        }
    }
}
