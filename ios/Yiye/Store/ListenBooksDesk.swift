import Foundation
import YiyeKit

/// 508：听力里「书」那一栏背后的活：书架怎么来、每本停在哪、正在放的那本书的队。
/// 队跟着书走，不跟着页走：翻到书架、翻到别的书、切到新闻、整个听力关了，都不换队（规则在 YiyeKit 的 ListenBooks）。
/// 谁在用：PlaylistScreen（UI/ListenViews.swift）、BookShelfPage / BookPage（UI/ListenBookViews.swift）、收信（AppModel.addDelivery）
extension AppModel {
    /// 这些笔记里是书的，排成书架（刚听过、刚来新段的在前）
    func bookShelf(_ notes: [Note]) -> [ListenBook<UUID>] {
        ListenBooks.shelf(notes.compactMap { n in
            BookTag.decode(n.book).map { BookPart(id: n.id, at: n.createdAt, tag: $0, heard: n.heardAt) }
        }, places: settings.listenBooks)
    }

    /// 这本书停在哪段
    func resumePart(_ book: ListenBook<UUID>) -> UUID? {
        ListenBooks.resume(book, place: settings.listenBooks[book.id], inherited: settings.listenLast[ListenCategory.book.id]) { $0.uuidString }
    }

    /// 这本书能放的段（有录音的），照章、段排
    func bookTracks(_ book: ListenBook<UUID>, _ byID: [UUID: Note]) -> [Track] {
        book.ids.compactMap { byID[$0].flatMap { track($0) } }
    }

    /// 停着的那段在能放的里面排第几；它还没录音，就从它后头第一段有录音的开始
    func startIndex(_ book: ListenBook<UUID>, _ tracks: [Track]) -> Int {
        guard let id = resumePart(book), let at = book.ids.firstIndex(of: id) else { return 0 }
        let after = Set(book.ids[at...])
        return tracks.firstIndex { after.contains($0.note) } ?? 0
    }

    /// 书架上的播放键：正在放这本就停、停着就接着；没在放，从上次那段开始
    func playBook(_ book: ListenBook<UUID>, _ tracks: [Track]) {
        let player = AudioPlayback.shared
        if player.playlist, player.track?.day == book.key {
            player.playing ? player.pause() : player.resume()
            return
        }
        guard !tracks.isEmpty else { return }
        player.play(tracks, from: startIndex(book, tracks), store: attachments)
    }

    /// 换到一篇开始放：记下听到哪（新闻、书各记各的；书再一本记一条），队顺便排一遍
    func nowOn(_ id: UUID) {
        guard let n = note(id), ListenRule.inPlaylist(kind: n.kind, inListen: n.inListen, trashed: n.trashed) else { return }
        settings.listenLast = ListenCategories.remember(id.uuidString, in: ListenCategory.of(bookTag: n.book), into: settings.listenLast)
        guard let tag = BookTag.decode(n.book) else { return }
        settings.listenBooks[tag.id] = BookPlace(note: id.uuidString, at: Date())
        refreshQueue()
    }

    /// 一本书放到最后一段停住了：下回后头来了新的，从新的接着
    func bookEnded(_ id: UUID) {
        guard let tag = note(id).flatMap({ BookTag.decode($0.book) }) else { return }
        settings.listenBooks[tag.id]?.ended = true
    }

    /// 稿子有来有走：照正在放的那篇属于谁（哪本书 / 新闻）重排它的队，正在放的那篇不动
    func refreshQueue() {
        let player = AudioPlayback.shared
        guard player.playlist, let cur = player.track else { return }
        let notes = listenNotes()
        let byID = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard cur.day.hasPrefix("book:") else {
            let news = notes.filter { $0.book.isEmpty }.map { (id: $0.id, at: $0.createdAt) }
            player.refresh(ListenDays.flat(ListenDays.group(news)).compactMap { byID[$0].flatMap { track($0) } })
            return
        }
        guard let book = bookShelf(notes).first(where: { $0.key == cur.day }) else { return }
        let live = bookTracks(book, byID)
        // 正在放的这段刚被重配的顶掉：它先占着原来的位置，放完接下一段
        var successor: UUID?
        if let tag = note(cur.note).flatMap({ BookTag.decode($0.book) }) {
            successor = book.parts.first { ListenBooks.sameSpot($0.tag, tag) }?.id
        }
        let tracks = Dictionary(live.map { ($0.note, $0) }, uniquingKeysWith: { a, _ in a })
        player.refresh(ListenBooks.queue(live.map(\.note), playing: cur.note, successor: successor).compactMap { id in
            guard id == cur.note else { return tracks[id] }
            return tracks[id].flatMap { $0.path == cur.path ? $0 : nil } ?? cur
        })
    }
}
