import Foundation
import Network
import UIKit
import YiyeKit

// 388：ONE 直连 Claude 的那根线。app 里没有 Anthropic 的钥匙，只有一张通行证（cid）：头一回问大管家要（信箱 ask=ai），
// 存钥匙串；中转站不认了就扔掉，再要一张。现在只有翻译用。别的功能要直接问大脑，也走这一份，别再抄一遍。
// 通行证不写日志、不进诊断、不进截图。

/// 通行证放钥匙串，「歇到几点」放 UserDefaults
struct PhonePassBox: ClaudePassBox {
    static let account = "ai-cid"
    private static let restKey = "yiye.aiRestUntil"

    func pass() -> String? {
        guard let d = Keychain.read(PhonePassBox.account) else { return nil }
        let s = String(decoding: d, as: UTF8.self)
        return s.isEmpty ? nil : s
    }

    func keep(pass: String?) {
        if let pass, !pass.isEmpty { Keychain.write(Data(pass.utf8), PhonePassBox.account) } else { Keychain.delete(PhonePassBox.account) }
    }

    func restUntil() -> Date { Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: PhonePassBox.restKey)) }
    func keep(restUntil: Date) { UserDefaults.standard.set(max(0, restUntil.timeIntervalSince1970), forKey: PhonePassBox.restKey) }
}

@MainActor
final class ClaudeLine {
    static let shared = ClaudeLine()
    weak var app: AppModel?

    private let box = PhonePassBox()
    private var made: (base: URL, relay: ClaudeRelay)?
    /// 寄出去要通行证的那几封
    private(set) var waitingIDs: Set<String> = []
    private var replies: [String: ButlerResult] = [:]
    private var asking = false
    private var lastWhy: Error?
    /// 大管家说关着、撤了：这之前不再问它
    private var refusedUntil = Date.distantPast

    private func relay() throws -> ClaudeRelay {
        guard let base = app?.butler.pairing?.relayURL else { throw TransError.away }
        if let m = made, m.base == base { return m.relay }
        let r = ClaudeRelay(base: base, box: box)
        made = (base, r)
        return r
    }

    /// 走一趟：没有通行证先要一张；中途说不认了，换一张再来一回。额度用完的 30 分钟里不敲它
    func run<T: Sendable>(_ work: @escaping @Sendable (ClaudeRelay) async throws -> T) async throws -> T {
        let r = try relay()
        if r.resting { throw ClaudeRelayError.quota }
        if !r.hasPass { try await getPass(r) }
        do {
            return try await work(r)
        } catch ClaudeRelayError.pass {
            try await getPass(r)
            return try await work(r)
        }
    }

    /// 页面一打开先热一下：要通行证、取模型表（缓存 10 分钟），头一条就不用等这两步
    func warm(_ section: String) {
        guard app?.demo == nil else { return }
        Task { _ = try? await self.run { try await $0.conf(section) } }
    }

    private func getPass(_ r: ClaudeRelay) async throws {
        if !asking {
            asking = true
            Task {
                await self.askButler(r)
                self.asking = false
            }
        }
        while asking { try await Task.sleep(nanoseconds: 100_000_000) }
        guard r.hasPass else { throw lastWhy ?? ClaudeRelayError.pass }
    }

    /// 寄一封 ask=ai，最多等 20 秒。大管家不在线：马上算没要到（信也撤回来）
    private func askButler(_ r: ClaudeRelay) async {
        lastWhy = nil
        guard let app, Date() >= refusedUntil else { lastWhy = ClaudeRelayError.pass; return }
        let id = UUID().uuidString
        waitingIDs.insert(id)
        defer { waitingIDs.remove(id); replies[id] = nil }
        switch await app.butler.sendTrans(.aiPass(id: id, at: ISOTime.string(Date()), app: ButlerService.appVersion)) {
        case .sent(true): break
        case .sent(false), .noPair: lastWhy = TransError.away; return
        case .failed(let why): lastWhy = NetSense.shared.online ? ClaudeRelayError.other(why) : ClaudeRelayError.offline; return
        }
        let end = Date().addingTimeInterval(20)
        while Date() < end {
            if let a = replies[id] {
                if !r.hasPass { lastWhy = ClaudeRelayError.other("大管家没给通行证（\((a.why ?? a.error ?? "").prefix(40))）") }
                return
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        lastWhy = TransError.late
    }

    /// 大管家回的 stage=ai。晚到的也收下：下一回就不用再要
    func answer(_ r: ButlerResult) {
        guard r.stage == "ai" || (waitingIDs.contains(r.id) && r.stage != "got") else { return }     // 老大管家不认识 ask=ai：回的没有 stage
        if r.ok, let cid = r.cid, !cid.isEmpty, let line = try? relay() {
            line.adopt(pass: cid)
            refusedUntil = .distantPast
        } else if ["off", "revoked"].contains(r.why ?? r.error ?? "") {
            refusedUntil = Date().addingTimeInterval(6 * 3600)
        }
        if waitingIDs.contains(r.id) { replies[r.id] = r }
    }
}

/// 手机现在有没有网
@MainActor
final class NetSense {
    static let shared = NetSense()
    private(set) var online = true
    private var monitor: NWPathMonitor?

    /// 截图、UI 测试里装有网、没网
    func pretend(_ on: Bool) { online = on }

    func start() {
        guard monitor == nil else { return }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { p in
            let ok = p.status == .satisfied
            Task { @MainActor in NetSense.shared.online = ok }
        }
        m.start(queue: DispatchQueue(label: "lab.qianshou.yiye.net", qos: .utility))
        monitor = m
    }
}

/// 切出去以后系统还给半分钟：手上那件接着干完
@MainActor
final class BackgroundHold {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
