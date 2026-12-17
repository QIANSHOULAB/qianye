import Foundation

// 442：便签里的「陪聊」文件夹清掉（Song 12-17 07:09「不用送，我不想搞得像在学习那样」；438 起大管家不再往里送，里面只剩一条训练手册，
// 是大管家用「看板」送进来的）。只动大管家送来的（看板认得的）那几条，进废纸篓（不硬删）；他自己写的、挪进去的便签一条不碰。
// 文件夹里再没有别的（没扔的）便签才跟着没；有他自己的就留着。只做一次。

public enum PeiliaoCleanup {
    public static let folderName = "陪聊"

    public struct Item: Equatable, Sendable {
        public var id: UUID
        public var folder: String?
        /// 是不是大管家用看板送来的（BoardDesk.owns）
        public var fromButler: Bool
        public var trashed: Bool

        public init(id: UUID, folder: String?, fromButler: Bool, trashed: Bool) {
            self.id = id; self.folder = folder; self.fromButler = fromButler; self.trashed = trashed
        }
    }

    public struct Plan: Equatable, Sendable {
        /// 要进废纸篓的
        public var trash: [UUID]
        /// 清完以后文件夹是空的：把文件夹也拿掉
        public var dropFolder: Bool
    }

    /// items 是所有便签；folderExists：手机上有没有这个文件夹
    public static func plan(items: [Item], folderExists: Bool) -> Plan {
        guard folderExists else { return Plan(trash: [], dropFolder: false) }
        let inside = items.filter { ($0.folder ?? "").trimmingCharacters(in: .whitespaces) == folderName }
        let out = inside.filter { $0.fromButler && !$0.trashed }.map(\.id)
        let stays = inside.filter { !$0.trashed && !(out.contains($0.id)) }
        return Plan(trash: out, dropFolder: stays.isEmpty)
    }
}
